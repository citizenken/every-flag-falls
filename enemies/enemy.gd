class_name Enemy
extends CharacterBody2D

@export var sweep_speed := 2.0
@export var cooldown := 0.0
@export var weapon: Weapon
@export var squad_from: int = 0
@export var squad_to: int = 0

@onready var hit_scan_line: Line2D = $HitScanLine
@onready var hit_scan_raycast: RayCast2D = $HitScanRaycast
@onready var visible_on_screen_notifier_2d: VisibleOnScreenNotifier2D = $VisibleOnScreenNotifier2D
@onready var timer: Timer = $Timer

const SPEED = 300.0
const JUMP_VELOCITY = -400.0

var swarm_manager: SwarmManager
var target_position: Vector2
var target_member: SwarmMember
var has_target := false
var dispatched_member_target: SwarmMember


func _ready() -> void:
	swarm_manager = get_tree().get_first_node_in_group("swarm_manager")

	hit_scan_line.add_point(Vector2(weapon.beam_range, 0.0))
	hit_scan_raycast.target_position = Vector2(weapon.beam_range, 0.0)
	visible_on_screen_notifier_2d.screen_entered.connect(ObstacleManager.register_enemy.bind(self))
	cooldown = weapon.fire_interval

var rotation_speed := 10.0
func _physics_process(delta: float) -> void:
	if not visible_on_screen_notifier_2d.is_on_screen():
		return

	if swarm_manager == null or swarm_manager.squads.is_empty():
		return                            # the manager may not have built its squads yet
	target_position = _aim_point(delta)
	var angle := (target_position - global_position).angle()
	if not aimed:
		global_rotation = angle           # snap on the first valid frame, so there's no initial swing
		aimed = true
	else:
		global_rotation = lerp_angle(global_rotation, angle, 1.0 - exp(-rotation_speed * delta))

	cooldown -= delta
	if cooldown <= 0.0:
		cooldown = weapon.fire_interval
		var beam_end := global_position + Vector2.RIGHT.rotated(global_rotation) * weapon.beam_range
		swarm_manager.shoot(global_position, beam_end, weapon)
		fire_bullet(weapon.fire_interval)

var sweep_t := 0.5
var sweep_dir := 1.0
var aimed := false

func _aim_point(delta: float) -> Vector2:
	if swarm_manager.state.dispatched_points.size() > 0:
		var dispatch_target_point := _aim_at_dispatched_members()
		if dispatch_target_point != Vector2.INF:
			return dispatch_target_point

	var ends := _ends()
	var span := ends.y - ends.x
	if squad_from != squad_to and span > 1.0:
		sweep_t += sweep_dir * sweep_speed * delta / span
		if sweep_t >= 1.0 or sweep_t <= 0.0:
			sweep_t = clampf(sweep_t, 0.0, 1.0)
			sweep_dir = -sweep_dir
	else:
		sweep_t = 0.5                    # single squad: hold on its center
	return Vector2(lerpf(ends.x, ends.y, sweep_t), global_position.y + weapon.beam_range)

func _aim_at_dispatched_members() -> Vector2:
	var closest_point: SwarmManager.DispatchPoint
	var distance_to_closest_point := INF
	for point in swarm_manager.state.dispatched_points:
		# Don't bother changing target until at least 5 ppl are at the point
		if point.get_present_members().size() <= 5:
			continue

		# If the point hasn't been consumed by the mob
		if point.point.y < swarm_manager.state.target_y:
			#var member := point.get_present_member()

			var dist := point.point.distance_to(global_position)
			if dist <= weapon.beam_range and dist < distance_to_closest_point:
				distance_to_closest_point = dist
				closest_point = point

	if not closest_point:
		return Vector2.INF

	if dispatched_member_target and dispatched_member_target.member_state == SwarmMember.State.DEAD:
		dispatched_member_target = null

	if not dispatched_member_target or !dispatched_member_target.dispatch_point == closest_point:
		# Get a new member target if there is a new closest point
		dispatched_member_target = closest_point.get_present_member()

	return dispatched_member_target.position

func _ends() -> Vector2:
	var sm := swarm_manager
	var last := sm.squads.size() - 1
	var a: SwarmManager.Squad = sm.squads[clampi(mini(squad_from, squad_to), 0, last)]
	var b: SwarmManager.Squad = sm.squads[clampi(maxi(squad_from, squad_to), 0, last)]
	var w := sm.state.swarm_width
	return Vector2(
		sm.to_global(Vector2(a.lane_range.x * w, 0.0)).x,
		sm.to_global(Vector2(b.lane_range.y * w, 0.0)).x)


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
	target_position.y = global_position.y + (weapon.beam_range)

	start_point = target_position
	end_point = Vector2(max_x, target_position.y)
	timer.start()
	has_target = true

func fire_bullet(duration: float = 0.25) -> void:
	var mat := hit_scan_line.material as ShaderMaterial
	var tail: float = mat.get_shader_parameter("tail_length")

	mat.set_shader_parameter("progress", 0.0)
	var tween := create_tween()
	tween.tween_property(mat, "shader_parameter/progress", 1.0 + tail, duration)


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
