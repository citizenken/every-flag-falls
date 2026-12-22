class_name Enemy
extends CharacterBody2D

@export var beam_range := 1000.0
@export var sweep_speed := 2.0

@onready var hit_scan_line: Path2D = $HitScanLine
@onready var hit_scan_raycast: RayCast2D = $HitScanRaycast
@onready var visible_on_screen_notifier_2d: VisibleOnScreenNotifier2D = $VisibleOnScreenNotifier2D
@onready var timer: Timer = $Timer

const SPEED = 300.0
const JUMP_VELOCITY = -400.0

var swarm_manager: SwarmManager
var target_position := Vector2()

func _ready() -> void:
	swarm_manager = get_tree().get_first_node_in_group("swarm_manager")

	hit_scan_line.curve.add_point(Vector2(beam_range, 0.0))
	hit_scan_raycast.target_position = Vector2(beam_range, 0.0)
	ObstacleManager.register_enemy(self)
	#visible_on_screen_notifier_2d.screen_entered.connect(ObstacleManager.register_enemy.bind(self))
	#timer.timeout.connect(pick_target)

var rotation_speed := 10.0
func _physics_process(delta: float) -> void:
	#if visible_on_screen_notifier_2d.is_on_screen():
	if not target_position:
		pick_target()
	var target_angle: float = (target_position - global_position).angle()

	# Smoothly interpolate using exponential decay for frame-rate independence
	global_rotation = lerp_angle(global_rotation, target_angle, 1.0 - exp(-rotation_speed * delta))
	if is_hitting:
		target_position = target_position.move_toward(end_point, sweep_speed * delta)
		if target_position == end_point:   # exact after move_toward, unlike lerp
			var t := start_point
			start_point = end_point
			end_point = t


var is_hitting: bool = false
func is_hitting_position(global_pos: Vector2) -> bool:
	var local_pos := hit_scan_line.to_local(global_pos)
	var distance := local_pos.distance_to(hit_scan_line.curve.get_closest_point(local_pos))

	if not is_hitting:
		is_hitting = distance < 10.0
	return distance < 10.0

var start_point: Vector2
var end_point: Vector2
func pick_target():
	if not timer.is_stopped():
		return

	var closest_squad := swarm_manager.get_closest_squad(global_position)
	var closest_squad_positions = closest_squad.get_squad_positions(swarm_manager.state)

	if not closest_squad:
		return

	var adjacent_squad: SwarmManager.Squad
	# If the position is further right, add the next right squad, else, add the previous squad
	if global_position.x > closest_squad.get_squad_positions(swarm_manager.state).y:
		if swarm_manager.squads.size() >= (closest_squad.id + 1):
			adjacent_squad = swarm_manager.squads[closest_squad.id + 1]
	else:
		if swarm_manager.squads.size() >= (closest_squad.id - 1):
			adjacent_squad = swarm_manager.squads[closest_squad.id - 1]

	var adjacent_squad_position := adjacent_squad.get_squad_positions(swarm_manager.state)

	var min_x: float = closest_squad_positions.x if closest_squad_positions.x < adjacent_squad_position.x else adjacent_squad_position.x
	var max_x: float = closest_squad_positions.y if closest_squad_positions.y > adjacent_squad_position.y else adjacent_squad_position.y

	#target_position.x = randf_range(min_x * 2, max_x * 2)
	target_position.x = min_x
	target_position.y = global_position.y + (beam_range)

	start_point = target_position
	end_point = Vector2(max_x, target_position.y)
	timer.start()

#func _physics_process(delta: float) -> void:
#	# Add the gravity.
#	if not is_on_floor():
#		velocity += get_gravity() * delta
#
#	# Handle jump.
#	if Input.is_action_just_pressed("ui_accept") and is_on_floor():
#		velocity.y = JUMP_VELOCITY
#
#	# Get the input direction and handle the movement/deceleration.
#	# As good practice, you should replace UI actions with custom gameplay actions.
#	var direction := Input.get_axis("ui_left", "ui_right")
#	if direction:
#		velocity.x = direction * SPEED
#	else:
#		velocity.x = move_toward(velocity.x, 0, SPEED)
#
#	move_and_slide()
