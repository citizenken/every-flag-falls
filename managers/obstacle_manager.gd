extends Node

var visible_obstacles: Dictionary[int, Obstacle] = {}

# Called when the node enters the scene tree for the first time.
func register(obstacle: Obstacle):
	visible_obstacles[obstacle.get_instance_id()] = obstacle

func unregister(obstacle: Obstacle):
	visible_obstacles.erase(obstacle.get_instance_id())
