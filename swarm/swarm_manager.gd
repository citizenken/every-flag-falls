class_name SwarmManager
extends Node2D

@export_group("Base")
@export var context: SwarmContext
@export var sw: float

@onready var multi_mesh_instance: MultiMeshInstance2D = $MultiMeshInstance2D
@onready var front_maker: Marker2D = $FrontMaker

var swarm_members: Array[SwarmMember]
var squads: Array[Squad]
var state: SwarmState
var frames_since_last_dispatch: int = 0
var click_position: Vector2
var pressed: bool

class SwarmState extends RefCounted:
	var swarm_width: float
	var target_y: float
	var time: float = 0.0
	var front_actual: float
	var front_offset: float
	var attacking_obstacles: Dictionary[int, Array]

class Squad extends RefCounted:
	var id: int
	var members: Array[SwarmMember]
	var lane_range: Vector2
	var color: Color
	var dispatched_member_count: int
	var last_dispatched: int
	var dispatched: Array[SwarmMember]

	func all_dispatched() -> bool:
		return !members.any(func(m: SwarmMember): return m.member_state == SwarmMember.State.IN_SWARM)

func _ready():
	assert(context.swarm_count % context.group_count == 0, "Size doesn't divide evenly by group swarm_count")

	state = SwarmState.new()
	var world_rect: Rect2 = get_viewport().get_canvas_transform().affine_inverse() * get_viewport().get_visible_rect()
	state.swarm_width = world_rect.size.x/2

	multi_mesh_instance.multimesh.instance_count = context.swarm_count

	var lanes = get_lanes(context.group_count + 1)
	for i in context.group_count:
		var squad = Squad.new()
		squad.id = i
		squad.lane_range = Vector2(lanes[i], lanes[i +1])
		squad.color = Color(randf(), randf(), randf())
		squads.append(squad)

	var squad_index = 0
	for i in range(context.swarm_count):
		var si: int = squad_index % squads.size()
		var squad = squads[si]
		var swarm_member = SwarmMember.new(i, squad, context, state)
		squad.members.append(swarm_member)
		swarm_members.append(swarm_member)
		multi_mesh_instance.multimesh.set_instance_color(i, squad.color)
		animate_member(swarm_member, SwarmMember.Action.RUN)
		squad_index += 1

func _input(event: InputEvent) -> void:
	if event.is_action_pressed("dispatch") or pressed:
		pressed = true
		if frames_since_last_dispatch == 0:
			if event is InputEventMouseButton:
				# Cast mouse click from viewport position to world position
				click_position = get_global_mouse_position()
				dispatch_squad(click_position)

	if event.is_action_released("dispatch"):
		pressed = false
		frames_since_last_dispatch = 0
		click_position = Vector2.INF

func _physics_process(delta: float) -> void:
	if swarm_members.is_empty():
		return

	if Input.is_action_pressed("dispatch"):
		if frames_since_last_dispatch == 60:
			#print(click_position)
			dispatch_squad(click_position)
			frames_since_last_dispatch = 0
		else:
			click_position.y += context.speed
			frames_since_last_dispatch += 1

	state.time += delta

	state.swarm_width = lerpf(state.swarm_width, context.swarm_width, 1.0 - exp(-6.0 * delta))
	state.target_y -= context.speed * delta

	for member in swarm_members:
		member.update_position(delta)
		multi_mesh_instance.multimesh.set_instance_transform_2d(member.id, Transform2D(0.0, member.position))
		var obstacle = is_on_obstacle(member.position)
		var s := member.member_state

		if obstacle:
			if s == SwarmMember.State.DISPATCHED:
				member.member_state = SwarmMember.State.DISPATCHED_ATTACKING
				obstacle.attackers.dispatched += 1
				member.attacking_obstacle = obstacle.get_instance_id()
			if s == SwarmMember.State.IN_SWARM:
				member.member_state = SwarmMember.State.SWARM_ATTACKING
				obstacle.attackers.swarm += 1

	state.front_actual = state.target_y
	front_maker.global_position.y = state.target_y

func obstacle_destroyed(dispatched_attackers: Array[SwarmMember]):
	for member in dispatched_attackers:
		_release(member)

func _release(member: SwarmMember) -> void:
	if member.attacking_obstacle != -1:
		var idx: int = state.attacking_obstacles[member.attacking_obstacle].find(member)
		state.attacking_obstacles[member.attacking_obstacle].pop_at(idx)

	member.attacking_obstacle = -1
	member.start_return()
	animate_member(member, SwarmMember.Action.RUN)

func is_on_obstacle(member_position: Vector2) -> Obstacle:
	var obstacle: Obstacle

	for obstacle_id in ObstacleManager.visible_obstacles:
		var o := ObstacleManager.visible_obstacles[obstacle_id]
		var local_pos: Vector2 = o.to_local(multi_mesh_instance.to_global(member_position))
		# 2. Convert local pixel position into integer tile grid coordinates
		var cell_coords: Vector2i = o.local_to_map(local_pos)
		# 3. Any source ID other than -1 means a tile is placed in that cell
		if o.get_cell_source_id(cell_coords) != -1:
			obstacle = o
			break

	return obstacle

func animate_member(member: SwarmMember, action: SwarmMember.Action):
	member.set_instance_action(action)
	multi_mesh_instance.multimesh.set_instance_custom_data(member.id, Color(
		member.action_data.layer,
		member.action_data.frames,
		member.action_data.phase,
		member.action_data.speed,
		))

func get_lanes(count: int) -> Array[float]:
	var points: Array[float] = []
	if count <= 1:
		points.append(0.0)
		return points

	for i in range(count):
		var t: float = float(i) / (count - 1)
		points.append(lerpf(-1.0, 1.0, t))
	return points

func dispatch_squad(dispatch_pos: Vector2):
	var squad := get_closest_squad(dispatch_pos)
	var obstacle = is_on_obstacle(dispatch_pos)

	if obstacle:
		state.attacking_obstacles[obstacle.id()] = []
		obstacle.destroyed.connect(obstacle_destroyed)

	if not squad:
		return

	var count_to_dispatch: int = ceili(context.dispatch_percentage * squad.members.size())
	var sent := 0

	for swarm_member in squad.members:
		if sent >= count_to_dispatch:
			break

		if swarm_member.member_state == SwarmMember.State.IN_SWARM:
			swarm_member.dispatch(to_local(dispatch_pos))
			if obstacle:
				## Remove from existing list if assigned one
				#if swarm_member.attacking_obstacle != -1:
				#	var idx: int = state.attacking_obstacles[swarm_member.attacking_obstacle].find(swarm_member)
				#	state.attacking_obstacles[swarm_member.attacking_obstacle].pop_at(idx)
				swarm_member.attacking_obstacle = obstacle.id()
				obstacle.dispatched_attackers.append(swarm_member)
			sent += 1

func get_closest_squad(click_pos: Vector2) -> Squad:
	var closest_x: float = INF
	var closeset_squad: Squad

	for s in squads:
		var min_width := state.swarm_width * s.lane_range.x
		var max_width := state.swarm_width * s.lane_range.y
		var squad_middle := lerpf(min_width, max_width, 0.5)
		var dist_squared := Vector2(click_position.x, 0.0).distance_squared_to(Vector2(squad_middle, 0.0))

		if s.all_dispatched():
			continue

		if not s.all_dispatched() \
			and dist_squared < closest_x:
				closest_x = dist_squared
				closeset_squad = s

	if not closeset_squad:
		return null

	return closeset_squad
