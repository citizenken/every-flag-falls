class_name SwarmMember
extends RefCounted

const COLUMNS_PER_ROW := 6

var id: int
# Position on the X axis, multiply by the swarm width
var lane: float
var position: Vector2
var lane_depth: float
var y_offset: float
var y_offset_speed: float = 0.01
var depth_change_timer: float
var context: SwarmContext
var state: SwarmManager.SwarmState
var action_data: ActionData
var squad: SwarmManager.Squad
var member_state: State:
	set(val):
		if member_state == State.DEAD:
			print("somehow not dead")
			print("new state: ", State.find_key(val))
		member_state = val

var dispatch_target: Vector2
var speed_mult: float = 1.0
var attacking_obstacle: int = -1
var hp: float = 1.0
var dispatch_point: SwarmManager.DispatchPoint

# Action row
enum Action { RUN = 0, DEAD = 1, ATTACK = 2, JUMP = 3}

const ACTION_FRAMES := {
	#Action.IDLE: 4,
	Action.RUN: 6,
	Action.DEAD: 1
	#Action.ATTACK: 5,
	#Action.JUMP: 3, # Added new row at bottom of sheet -> increment Import Vertical to 4
}

enum State {
	IN_SWARM,
	DISPATCHED,
	RETURNING,
	BLOCKED,
	DISPATCHED_ATTACKING,
	DISPATCHED_REACHED,
	SWARM_ATTACKING,
	DEAD
}

class ActionData extends RefCounted:
	var action: Action
	var layer: float
	var frames: float
	var phase: float
	var speed: float
	var animated: bool

func _init(_id: int, _squad: SwarmManager.Squad, _context: SwarmContext, _state: SwarmManager.SwarmState):
	id = _id
	member_state = State.IN_SWARM
	squad = _squad
	context = _context
	state = _state
	# Selects between -1.0 (far left) to 1.0 (far right)
	lane = randf_range(squad.lane_range.x, squad.lane_range.y)
	lane_depth = pow(randf(), context.depth_bias)
	depth_change_timer = randf_range(0.5, 1.5)
	y_offset_speed = randf_range(0.01, 0.05)
	speed_mult = randf_range(0.85, 1.15)  # so the squad doesn't move in lockstep

func update_position(delta: float):
	# Default action, only overwrite based on state
	var action: Action = Action.RUN

	match member_state:
		State.IN_SWARM:
			move_in_swarm(delta)
		State.DISPATCHED:
			move_dispatched(delta)
		State.BLOCKED:
			pass
		State.RETURNING:
			move_returning(delta)
		State.DEAD:
			action = Action.DEAD
		#State.DISPATCHED_ATTACKING:
		#	print("now we're attacking")

	set_instance_action(action)

func start_return() -> void:
	lane_depth = pow(randf(), context.depth_bias) * 0.3  # rejoin in the front rows, so there's no run through the crowd
	if dispatch_point:
		dispatch_point = null
	member_state = State.RETURNING

func move_returning(delta: float) -> void:
	# The slot keeps moving with the tide, so recompute it every frame
	var slot := Vector2(
		state.swarm_width * lane,
		state.target_y + goal_offset(lane, lane_depth, context, state)
	)
	position = position.move_toward(slot, context.return_speed * speed_mult * delta)
	if position.distance_to(slot) < 4.0:
		y_offset = position.y - state.target_y  # move_in_swarm continues from here, no jump
		member_state = State.IN_SWARM

func move_in_swarm(delta: float):
	if depth_change_timer > 0.0:
		depth_change_timer -= delta
	else:
		depth_change_timer = randf_range(1.0, 3.0)
		lane_depth = pow(randf(), context.depth_bias)
		y_offset_speed = randf_range(0.01, 0.02)

	var broad: float = context.noise.noise.get_noise_2d(lane * 1.5, state.time * 0.4) * context.front_broad  # wide, slow surges
	var fine: float = context.noise.noise.get_noise_2d(lane * 6.0, state.time * 1.5) * context.front_fine    # ragged edge
	var front_offset: float = (broad + fine) * (1.0 - lane_depth)  # fades out toward the back
	var bulge: float = (1.0 - pow(absf(lane), context.bulge_power)) * context.bulge_amount * (1.0 - lane_depth)
	var target_y = lerp(context.min_depth, context.max_depth, lane_depth) + front_offset - bulge
	y_offset = lerp(y_offset, target_y, y_offset_speed)
	var origin := Vector2(state.swarm_width * lane, state.target_y + y_offset)
	position = origin

func move_dispatched(delta: float):
	position = position.move_toward(dispatch_target, context.dispatch_speed * speed_mult * delta)

	if position.distance_to(dispatch_target) <= 50:
		member_state = State.DISPATCHED_REACHED

func set_instance_action(action: Action, desync := true, speed := 1.0):
	# Already set and animated the passed action
	if action_data and action_data.action == action and action_data.animated:
		return

	action_data = ActionData.new()
	action_data.action = action
	action_data.layer = float(action * COLUMNS_PER_ROW) # Row 0 -> 0, Row 1 -> 6, Row 2 -> 12
	action_data.frames = float(ACTION_FRAMES[action])
	action_data.phase = randf() * 10.0 if desync else -(Time.get_ticks_msec() / 1000.0)
	action_data.speed = speed

func dispatch(_dispatch_position: Vector2):
	# lane relative to this squad's own range, so the blob stays centered on the click
	var half_range := (squad.lane_range.y - squad.lane_range.x) * 0.5
	var local_x := (lane - (squad.lane_range.x + half_range)) / half_range  # -1 to 1 within the squad
	var offset := Vector2(
		local_x * context.dispatch_spread.x,
		(lane_depth - 0.5) * context.dispatch_spread.y
	)
	dispatch_target = _dispatch_position + offset
	member_state = State.DISPATCHED

func take_damage(damage: float):
	hp -= damage

	if hp <= 0.0:
		member_state = State.DEAD

static func goal_offset(lane: float, lane_depth: float, context: SwarmContext, state: SwarmManager.SwarmState) -> float:
	var broad: float = context.noise.noise.get_noise_2d(lane * 1.5, state.time * 0.4) * context.front_broad
	var fine: float = context.noise.noise.get_noise_2d(lane * 6.0, state.time * 1.5) * context.front_fine
	var front_offset: float = (broad + fine) * (1.0 - lane_depth)
	var bulge: float = (1.0 - pow(absf(lane), context.bulge_power)) * context.bulge_amount * (1.0 - lane_depth)
	return lerpf(context.min_depth, context.max_depth, lane_depth) + front_offset - bulge
