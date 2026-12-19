extends CharacterBody2D


const SPEED = 500.0
const STRAFE_SPEED := 425.0
const SMOOTHING := 18.0  # high = near-instant snaps; lower = softer lurches

# [speed multiplier, weight]: mostly running, with surges and stumbles mixed in
const STATES := [
	[1.0, 5.0],   # steady
	[1.25, 2.0],  # surge
	#[0.6, 2.0],   # stumble
	#[0.35, 1.0],  # near stall
]

var target_speed := SPEED
var current_speed := SPEED
var retarget_timer := 0.0

func _pick_multiplier() -> float:
	var total := 0.0
	for s in STATES:
		total += s[1]
	var roll := randf() * total
	for s in STATES:
		roll -= s[1]
		if roll <= 0.0:
			return s[0]
	return 1.0

func _physics_process(delta: float) -> void:
	retarget_timer -= delta
	if retarget_timer <= 0.0:
		target_speed = SPEED * _pick_multiplier()
		retarget_timer = randf_range(1.0, 2.0)

	current_speed = lerpf(current_speed, target_speed, 1.0 - exp(-SMOOTHING * delta))

	var steer := Input.get_axis("left", "right")
	var braking := Input.is_action_pressed("slow")
	var run := current_speed * (0.5 if braking else 1.0)

	velocity = Vector2(steer * STRAFE_SPEED, -run)
	move_and_slide()
