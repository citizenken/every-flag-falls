class_name SwarmManager
extends Node2D

@export_group("Base")
@export var context: SwarmContext
#@export var sw: float
@export var path_map_layer: TileMapLayer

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
	var dispatched_points: Array[DispatchPoint]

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

	func get_squad_positions(state: SwarmState) -> Vector3:
		var min_width := state.swarm_width * lane_range.x
		var max_width := state.swarm_width * lane_range.y
		var squad_middle := lerpf(min_width, max_width, 0.5)
		return Vector3(min_width, max_width, squad_middle)

class BeamHit extends RefCounted:
	var member: SwarmMember
	var dist_sq_from_gun: float   # squared distance from the gun to the nearest point on the beam

class DispatchPoint extends RefCounted:
	var point: Vector2
	var members: Array[SwarmMember]

	func get_present_members() -> Array[SwarmMember]:
		return members.filter(
			func(m: SwarmMember):
				return m.member_state == SwarmMember.State.DISPATCHED_REACHED or m.member_state == SwarmMember.State.DISPATCHED_ATTACKING
				)

	func get_present_member() -> SwarmMember:
		return get_present_members().pick_random()

func _ready():
	assert(context.swarm_count % context.group_count == 0, "Size doesn't divide evenly by group swarm_count")

	state = SwarmState.new()
	#var world_rect: Rect2 = get_viewport().get_canvas_transform().affine_inverse() * get_viewport().get_visible_rect()
	var used_rect: Rect2i = path_map_layer.get_used_rect()
	var tile_width: int = path_map_layer.tile_set.tile_size.x
	var width_in_pixels: float = used_rect.size.x * tile_width

	state.swarm_width = width_in_pixels/2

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
		multi_mesh_instance.multimesh.set_instance_color(i, Color(1.0, 1.0, 1.0))
		#multi_mesh_instance.multimesh.set_instance_color(i, squad.color)
		animate_member(swarm_member)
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

	var target_width := get_swarm_width()

	state.swarm_width = lerpf(state.swarm_width, target_width, 1.0 - exp(-1.0 * delta))
	state.target_y -= context.speed * delta

	for member in swarm_members:
		if member.member_state == SwarmMember.State.DEAD:
			multi_mesh_instance.multimesh.set_instance_color(member.id, Color(1.0, 0.0, 0.0))   # debug tint

		member.update_position(delta)
		multi_mesh_instance.multimesh.set_instance_transform_2d(member.id, Transform2D(0.0, member.position))

		# I think this has to live here, since this is the node and member is not
		#if is_getting_hit(member.position):
		#	member.member_state = SwarmMember.State.DEAD
		#	# temp death logic
		#	multi_mesh_instance.multimesh.set_instance_color(member.id, Color(1.0, 0.0, 0.0))
		#	#var xform := multi_mesh_instance.multimesh.get_instance_transform_2d(member.id)
		#	#xform.x = Vector2.ZERO
		#	#xform.y = Vector2.ZERO
		#	#multi_mesh_instance.multimesh.set_instance_transform_2d(member.id, xform)
		#	continue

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

		animate_member(member)

	for point in state.dispatched_points:
		point.get_present_members()

	state.front_actual = state.target_y
	front_maker.global_position.y = state.target_y

func obstacle_destroyed(dispatched_attackers: Array[SwarmMember]):
	for member in dispatched_attackers:
		_release(member)

func _release(member: SwarmMember) -> void:
	if member.attacking_obstacle != -1:
		var idx: int
		if state.attacking_obstacles.has(member.attacking_obstacle):
			idx = state.attacking_obstacles[member.attacking_obstacle].find(member)
		if state.attacking_obstacles.has(member.attacking_obstacle):
			state.attacking_obstacles.get(member.attacking_obstacle).pop_at(idx)

	member.attacking_obstacle = -1
	if member.member_state == SwarmMember.State.DEAD:
		return
	member.start_return()
	animate_member(member)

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

func shoot(gun_pos: Vector2, beam_end_world: Vector2, weapon: Weapon) -> void:
	# Members live in this node's local space, so move the beam into it
	var beam_start := to_local(gun_pos)
	var beam_end := to_local(beam_end_world)
	var hit_radius_sq := weapon.width * weapon.width
	var beam_bounds := Rect2(beam_start, Vector2.ZERO).expand(beam_end).grow(weapon.width)   # cheap early-out

	var beam_hits: Array[BeamHit] = []
	for member in swarm_members:
		if member.hp <= 0.0 or not beam_bounds.has_point(member.position):
			continue
		var closest_on_beam := Geometry2D.get_closest_point_to_segment(member.position, beam_start, beam_end)
		if member.position.distance_squared_to(closest_on_beam) <= hit_radius_sq:
			var hit := BeamHit.new()
			hit.member = member
			hit.dist_sq_from_gun = beam_start.distance_squared_to(closest_on_beam)
			beam_hits.append(hit)

	beam_hits.sort_custom(func(first: BeamHit, second: BeamHit) -> bool:
		return first.dist_sq_from_gun < second.dist_sq_from_gun)   # nearest the gun first

	var damage_left := weapon.damage
	var hits_to_apply := mini(weapon.pierce, beam_hits.size())
	for hit in beam_hits.slice(0, hits_to_apply):
		hit.member.take_damage(damage_left)
		damage_left *= weapon.falloff


func is_getting_hit(local_pos: Vector2) -> bool:
	var global_pos := to_global(local_pos)

	for i in ObstacleManager.visible_enemies:
		var enemy := ObstacleManager.visible_enemies[i]
		if enemy.is_hitting_position(global_pos):
			var hit_probability := 0.5
			return randf() < hit_probability

	return false

func animate_member(member: SwarmMember):
	#member.set_instance_action(action)
	if member.action_data and !member.action_data.animated:
		member.action_data.animated = true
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
	var dispatch_point: DispatchPoint = DispatchPoint.new()
	dispatch_point.point = dispatch_pos
	state.dispatched_points.append(dispatch_point)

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
			dispatch_point.members.append(swarm_member)
			swarm_member.dispatch_point = dispatch_point
			sent += 1

func get_closest_squad(click_pos: Vector2) -> Squad:
	var closest_x: float = INF
	var closeset_squad: Squad

	for s in squads:
		var squad_middle := s.get_squad_positions(state).z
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

func get_swarm_width() -> float:
	var local_pos: Vector2 = path_map_layer.to_local(front_maker.global_position)
	# 2. Convert local pixel position into integer tile grid coordinates
	var cell_coords: Vector2i = path_map_layer.local_to_map(local_pos)
	# 3. Any source ID other than -1 means a tile is placed in that cell
	#print(path_map_layer.get_cell_source_id(cell_coords))

	var row_cells: Array[Vector2i] = []
	for cell in path_map_layer.get_used_cells():
		if cell.x == cell_coords.x:
			row_cells.append(cell)

	return row_cells.size() * path_map_layer.tile_set.tile_size.x

func get_swarm_front() -> Line2D:
	var line := Line2D.new()
	# create a line with 40 points
	for k in 41:
		var lane := lerpf(-1.0, 1.0, k / 40.0)
		var y: float = state.target_y + SwarmMember.goal_offset(lane, 0.0, context, state)
		line.add_point(Vector2(state.swarm_width * lane, y))
	return line
