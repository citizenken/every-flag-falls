extends Node2D
## Debug overlay: yellow = aim shape, white = measured front, red = front-most member

@onready var swarm: SwarmManager = get_parent()

func _process(_delta: float) -> void:
	queue_redraw()

func _draw() -> void:
	var state := swarm.state
	var w: float = state.swarm_width

	# Aim: where a member at lane_depth = 0 is trying to be, across the width
	var pts := PackedVector2Array()
	for k in 41:
		var lane := lerpf(-1.0, 1.0, k / 40.0)
		var y: float = state.target_y + SwarmMember.goal_offset(lane, 0.0, swarm.context, state)
		pts.append(Vector2(w * lane, y))
	draw_polyline(pts, Color.YELLOW, 3.0)

	# Measured front (the number the overrun rule uses)
	draw_line(Vector2(-w, state.front_actual), Vector2(w, state.front_actual), Color.WHITE, 3.0)

	# Front-most member
	if not swarm.swarm_members.is_empty():
		var best: Vector2 = swarm.swarm_members[0].position
		for m in swarm.swarm_members:
			if m.position.y < best.y:
				best = m.position
		draw_circle(best, 6.0, Color.RED)
