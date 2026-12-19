extends Node2D

# =============================================================================
# SWARM MANAGER: overview
# =============================================================================
# This script moves a crowd of followers around a leader (the Bannerman) and
# draws them all with a single MultiMesh.
#
# The idea, in short:
#   1. Every follower owns a "slot": a spot in the crowd, stored as a fraction
#      (x: -1..1 across the crowd, y: 0..1 from the front to the back).
#   2. The current formation (width and depth) turns that fraction into a real
#      offset from the leader. Changing formation reshapes the whole crowd.
#   3. Each frame, a follower steers toward its slot (a spring), plus extras:
#      its mood, its pocket's drift, its own wandering, and crowd-wide shoves.
#   4. The result is written into the MultiMesh so it gets drawn.
#
# Per-follower data lives in parallel arrays: index i in every array below
# refers to the same follower. Keep them all the same length.
#
# Coordinates: the level scrolls bottom to top, so UP is -y. A follower with a
# larger y than the leader is BEHIND him, and one with a smaller y is AHEAD.
# =============================================================================


# -----------------------------------------------------------------------------
# TUNING VALUES (exports show up in the Inspector; ## comments are tooltips)
# -----------------------------------------------------------------------------

@export_group("Swarm")
@export var count: int = 100
@export var max_speed: float = 700.0  ## Above the leader's top speed so followers can catch up
@export_range(0.0, 20.0, 0.1) var seek_gain: float = 2.5  ## Lower = looser mob that frays and drifts from the leader
@export_range(0.0, 30.0, 0.1) var accel: float = 8.0  ## Higher = snappier velocity changes
@export_range(0.0, 20.0, 0.1) var spread_smoothing: float = 4.0  ## How fast the formation reshapes
@export var speed_mult_range := Vector2(0.6, 1.15)  ## Per-follower base speed: stragglers and front-runners
@export_range(0.2, 3.0, 0.05) var depth_bias: float = 1.0  ## >1 dense front with a trailing tail, <1 clusters toward the back
@export_range(0.0, 1.0, 0.01) var leader_follow: float = 0.0  ## Copies the leader's velocity. 0 = pure lag (current look), 1 = moves in lockstep with the leader

@export_group("Visibility")
@export_range(0.0, 400.0, 5.0) var max_lead: float = 60.0  ## How far ahead of the leader a follower may get. Keeps the path readable. 0 = never ahead.

@export_group("Individual Chaos")
@export_range(0.0, 600.0, 5.0) var wander_force: float = 260.0  ## Per-follower meandering (px/s of extra velocity)
@export_range(0.0, 10.0, 0.1) var wander_rate: float = 1.8  ## How fast each follower changes heading
@export_range(0.0, 0.8, 0.01) var lean_amount: float = 0.35  ## Sprite tilt from lateral velocity
@export_range(0.0, 0.3, 0.01) var tremble: float = 0.08  ## Fast rotational shake

@export_group("Pockets")
# A "pocket" is a vertical strip of the crowd (left to right). Every follower
# in a strip drifts together, which makes the crowd clump and gap instead of
# spreading evenly.
@export_range(1, 16) var group_count: int = 6  ## Side-by-side clumps that move together
@export_range(0.0, 400.0, 5.0) var group_amplitude: float = 140.0  ## How far a clump drifts as a unit
@export_range(0.0, 5.0, 0.05) var group_rate: float = 0.8  ## How fast clumps change direction

@export_group("Crowd Surges")
# Every so often the WHOLE crowd gets shoved in one direction, then the shove
# fades out. Each follower reacts at its own strength (see push_sens below).
@export var push_interval := Vector2(1.2, 3.5)  ## Seconds between crowd-wide shoves
@export_range(0.0, 1000.0, 10.0) var push_strength: float = 450.0
@export_range(0.5, 10.0, 0.1) var push_decay: float = 3.0  ## Higher = shorter shoves

@export_group("Formations")
# Each formation is a Vector3 packing three numbers:
#   x = half-width of the crowd (px, left and right of the leader)
#   y = depth of the FRONT edge (px behind the leader; negative = ahead of him)
#   z = depth of the BACK edge (px behind the leader)
## x = half-width, y = min depth, z = max depth. Negative depth = ahead of the leader.
@export var formation_normal := Vector3(250.0, -60.0, 170.0)
@export var formation_rally := Vector3(90.0, -20.0, 100.0)    ## Tight around the banner
@export var formation_charge := Vector3(400.0, -50.0, 280.0)  ## Wide and deep, an explosion outward without burying the path ahead


# -----------------------------------------------------------------------------
# MOODS
# -----------------------------------------------------------------------------
# Each follower is always in one mood, and re-rolls it when its mood timer ends.
# A mood nudges where the follower wants to be and how fast it moves.
#
# Fields, in order:
#   [0] depth shift  : extra y offset from the slot (negative = further forward)
#   [1] speed mult   : multiplies the follower's top speed (also scales wander)
#   [2] weight       : how likely this mood is to be picked (bigger = likelier)
#   [3] min duration : seconds the mood lasts, lower bound
#   [4] max duration : seconds the mood lasts, upper bound
const MOODS := [
	[0.0, 1.0, 5.0, 0.8, 2.5],      # running with the pack
	[-60.0, 1.35, 2.5, 0.4, 1.2],   # rushing up level with the leader
	[180.0, 0.7, 2.0, 1.0, 3.0],    # lagging behind
	[0.0, 0.12, 1.0, 0.2, 0.6],     # stumbling
]


# -----------------------------------------------------------------------------
# NODES AND STATE
# -----------------------------------------------------------------------------

@onready var multi_mesh_instance_2d: MultiMeshInstance2D = $MultiMeshInstance2D
@onready var bannerman: CharacterBody2D = $"../Bannerman"

# Per-follower data (parallel arrays, index i = follower i)
var positions := PackedVector2Array()
var velocities := PackedVector2Array()
var slots_norm := PackedVector2Array()  # x in [-1, 1], y in [0, 1]
var speed_mult := PackedFloat32Array()  # this follower's personal speed factor
var push_sens := PackedFloat32Array()   # how strongly each follower reacts to shoves
var mood := PackedInt32Array()          # index into MOODS
var mood_timer := PackedFloat32Array()  # seconds left until the next mood roll

# Per-pocket data (one entry per group, not per follower)
var group_drift := PackedVector2Array()

# Crowd-wide state
var formation: Vector3         # current, smoothed
var formation_target: Vector3  # what the formation is easing toward
var crowd_push := Vector2.ZERO # the current shove (velocity added to everyone)
var push_timer := 1.0          # seconds until the next shove
var time := 0.0                # running clock, used to sample noise
var noise := FastNoiseLite.new()


# -----------------------------------------------------------------------------
# SETUP
# -----------------------------------------------------------------------------

func _ready() -> void:
	# Start in the normal formation, with no transition.
	formation = formation_normal
	formation_target = formation_normal

	# Noise gives smooth, random-looking values that change gradually over time.
	# We use it for wander, pocket drift, and tremble.
	noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	noise.frequency = 1.0  # we sample in our own units
	noise.fractal_type = FastNoiseLite.FRACTAL_FBM
	noise.fractal_octaves = 2
	noise.seed = randi()

	# One drift vector per pocket.
	group_drift.resize(group_count)

	var mm := multi_mesh_instance_2d.multimesh
	mm.instance_count = count

	# Positions are kept in this node's local space, so convert the leader once.
	var leader := to_local(bannerman.global_position)
	for i in count:
		# Fill every per-follower array. Order matters here: _slot_offset(i)
		# reads slots_norm[i], so the slot has to be added before positions.
		slots_norm.append(_random_slot())
		velocities.append(Vector2.ZERO)
		speed_mult.append(randf_range(speed_mult_range.x, speed_mult_range.y))
		push_sens.append(randf_range(0.3, 1.2))
		mood.append(_pick_mood())
		mood_timer.append(randf_range(0.0, 2.0))  # staggered so moods don't all change at once
		positions.append(leader + _slot_offset(i))  # start already in formation

		# Random tint per follower, and the starting transform.
		mm.set_instance_color(i, Color(randf(), randf(), randf()))
		mm.set_instance_transform_2d(i, Transform2D(PI, positions[i]))


# -----------------------------------------------------------------------------
# SLOTS: where a follower WANTS to be
# -----------------------------------------------------------------------------

# Returns a fresh random slot: random left-right position, and a random depth
# from the front (0) to the back (1). depth_bias bends the distribution:
# pow(randf(), 2.0) gives more values near 0, so more followers cluster at the front.
func _random_slot() -> Vector2:
	return Vector2(randf_range(-1.0, 1.0), pow(randf(), depth_bias))


# Converts follower i's fractional slot into a real offset from the leader,
# using the CURRENT formation. This is why changing the formation reshapes
# the crowd: the slots stay the same, only the conversion changes.
func _slot_offset(i: int) -> Vector2:
	var s := slots_norm[i]
	# +y is behind the leader, since the level scrolls bottom to top
	return Vector2(
		s.x * formation.x,                       # -1..1 becomes -half-width..+half-width
		lerpf(formation.y, formation.z, s.y)     # 0..1 becomes front depth..back depth
	)


# -----------------------------------------------------------------------------
# MOODS: picking and changing
# -----------------------------------------------------------------------------

# Weighted random pick. Adds up all the weights, rolls a number in that range,
# then walks the list subtracting weights until the roll runs out. Moods with
# bigger weights cover more of the range, so they win more often.
func _pick_mood() -> int:
	var total := 0.0
	for m in MOODS:
		total += m[2]
	var roll := randf() * total
	for idx in MOODS.size():
		roll -= MOODS[idx][2]
		if roll <= 0.0:
			return idx
	return 0  # safety net; floating point rounding could skip past the end


# Gives follower i a new mood and sets how long it lasts.
func _next_mood(i: int) -> void:
	mood[i] = _pick_mood()
	var m: Array = MOODS[mood[i]]
	mood_timer[i] = randf_range(m[3], m[4])
	# Mood changes also reshuffle where the follower wants to be, so the crowd churns
	var s := slots_norm[i]
	slots_norm[i] = Vector2(
		clampf(s.x + randf_range(-0.5, 0.5), -1.0, 1.0),    # slide sideways a bit
		_random_slot().y if randf() < 0.5 else s.y          # half the time, pick a new depth
	)


# -----------------------------------------------------------------------------
# INPUT
# -----------------------------------------------------------------------------

# Sets which formation the crowd is easing toward.
func set_formation(f: Vector3) -> void:
	formation_target = f


# Needs "rally" and "charge" actions in Project Settings > Input Map.
# Note: releasing EITHER key returns to normal, even if the other is still held.
func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("rally"):
		set_formation(formation_rally)
	elif event.is_action_pressed("charge"):
		set_formation(formation_charge)
	elif event.is_action_released("rally") or event.is_action_released("charge"):
		set_formation(formation_normal)


# -----------------------------------------------------------------------------
# MAIN UPDATE (runs every physics frame)
# -----------------------------------------------------------------------------

func _physics_process(delta: float) -> void:
	time += delta

	# --- 1. Crowd-level updates (done once per frame, not per follower) ---

	# Ease the formation toward its target. The "1 - exp(-k * delta)" form is a
	# frame-rate independent smoothing factor: the result is the same whether
	# the game runs at 30 or 144 fps. This pattern appears several times below.
	formation = formation.lerp(formation_target, 1.0 - exp(-spread_smoothing * delta))

	# Crowd-wide shoves: mostly forward, sometimes sideways, decaying quickly
	push_timer -= delta
	if push_timer <= 0.0:
		push_timer = randf_range(push_interval.x, push_interval.y)
		# Vector2.UP rotated by up to ~75 degrees either side, at a random strength.
		crowd_push = Vector2.UP.rotated(randf_range(-1.3, 1.3)) * push_strength * randf_range(0.5, 1.0)
	crowd_push *= exp(-push_decay * delta)  # fade the shove out over time

	# Each side-by-side pocket drifts as a unit. Each pocket reads its own spot
	# in the noise field (g * 50 spreads them apart; + 99 gives y its own lane).
	for g in group_count:
		group_drift[g] = Vector2(
			noise.get_noise_2d(g * 50.0, time * group_rate),
			noise.get_noise_2d(g * 50.0 + 99.0, time * group_rate)
		) * group_amplitude

	# Values reused by every follower this frame.
	var leader := to_local(bannerman.global_position)
	var leader_vel := bannerman.velocity * leader_follow
	var min_y := leader.y - max_lead  # up is -y, so nobody may go above this
	var mm := multi_mesh_instance_2d.multimesh
	var blend := 1.0 - exp(-accel * delta)  # how far velocity moves toward its goal this frame

	# --- 2. Per-follower update ---

	for i in count:
		# Count down this follower's mood and re-roll when it runs out.
		mood_timer[i] -= delta
		if mood_timer[i] <= 0.0:
			_next_mood(i)

		var m: Array = MOODS[mood[i]]
		var s := slots_norm[i]

		# Which pocket is this follower in? Slot x (-1..1) is remapped to 0..1,
		# multiplied by the pocket count, and floored to an index. The clamp
		# keeps x = exactly 1.0 from landing one past the last pocket.
		var g := clampi(int((s.x * 0.5 + 0.5) * group_count), 0, group_count - 1)

		# Wander: each follower meanders along its own noise lane. "lane" is a
		# unique offset per follower (i * 7.31) so they all sample different
		# parts of the noise field. The second sample is offset by 311.7 so
		# x and y wander independently. Scaling by the mood's speed multiplier
		# (capped at 1) makes stumblers wander less, but rushers no more.
		var lane := float(i) * 7.31
		var wander := Vector2(
			noise.get_noise_2d(lane, time * wander_rate),
			noise.get_noise_2d(lane + 311.7, time * wander_rate)
		) * wander_force * minf(m[1], 1.0)

		# Where does this follower want to be? Leader, plus the slot offset,
		# plus the mood's depth shift, plus its pocket's drift.
		var target := leader + _slot_offset(i) + Vector2(0.0, m[0]) + group_drift[g]

		# Speed cap: global max, times personal factor, times mood factor.
		var top_speed: float = max_speed * speed_mult[i] * m[1]

		# The velocity this follower is TRYING to have, built from four parts:
		#   leader_vel                    : optionally copy the leader's movement
		#   (target - pos) * seek_gain    : a spring pulling toward the target,
		#                                   capped at top_speed
		#   wander                        : personal meandering
		#   crowd_push * push_sens[i]     : the shared shove, at personal strength
		var desired := leader_vel \
			+ ((target - positions[i]) * seek_gain).limit_length(top_speed) \
			+ wander + crowd_push * push_sens[i]

		# Move the real velocity part of the way toward the desired one. This
		# smoothing is what makes followers feel like they have momentum.
		velocities[i] = velocities[i].lerp(desired, blend)
		positions[i] += velocities[i] * delta

		# Keep the space ahead of the leader readable: if a follower got too
		# far forward, put it back at the limit and cancel any forward motion.
		if positions[i].y < min_y:
			positions[i].y = min_y
			velocities[i].y = maxf(velocities[i].y, 0.0)

		# Visual flavor: tilt into sideways movement, plus a fast tiny shake.
		# The base rotation of PI turns the sprite 180 degrees; change it if
		# your sprite art faces the other way.
		var lean := clampf(velocities[i].x / max_speed, -1.0, 1.0) * lean_amount
		var shake := noise.get_noise_2d(lane + 77.0, time * 18.0) * tremble

		# Write the result to the MultiMesh so it gets drawn.
		mm.set_instance_transform_2d(i, Transform2D(PI + lean + shake, positions[i]))
