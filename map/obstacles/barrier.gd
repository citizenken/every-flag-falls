@tool
class_name Barrier
extends Obstacle

@export var pattern_repeats: int :
	set(val):
		pattern_repeats = val
		clear()
		build_barrier()


var start_cell: Vector2 = Vector2(0.0, 0.0)

# Called when the node enters the scene tree for the first time.
func _ready() -> void:
	super()
	build_barrier()

func build_barrier():
	var pattern: TileMapPattern = tile_set.get_pattern(0) # Your 2 -> 1 -> 2 pattern
	var pattern_width: int = pattern.get_size().x
	var total_width: int = 2 + (pattern_repeats * pattern_width) # Left cap + interior + Right cap

	# 1. Collect all cells for the full barrier (including both end-cap columns)
	var all_cells: Array[Vector2i] = []
	for x in range(total_width):
		all_cells.append(Vector2i(start_cell.x + x, start_cell.y))
		all_cells.append(Vector2i(start_cell.x + x, start_cell.y + 1))


	# 2. Run the terrain solver first so Godot places the proper barrier end caps
	set_cells_terrain_connect(all_cells, 0, 0)

	# 3. Overwrite ONLY the interior columns with your 2 -> 1 -> 2 pattern
	for i in range(pattern_repeats):
		var pos := Vector2i(start_cell.x + 1 + (i * pattern_width), start_cell.y)
		set_pattern(pos, pattern)
