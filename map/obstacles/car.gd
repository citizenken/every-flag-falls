@tool
class_name Car
extends Obstacle

@export_range(1,7) var car_pattern := 1 :
	set(val):
		car_pattern = val
		if is_node_ready():
			set_car()

# Called when the node enters the scene tree for the first time.
func _ready() -> void:
	super()
	print(car_pattern)
	set_car()

func set_car():
	clear()
	var pattern := tile_set.get_pattern(car_pattern)
	set_pattern(Vector2(0,0), pattern)
