extends Node

var visible_obstacles: Dictionary[int, Obstacle] = {}
var visible_enemies: Dictionary[int, Enemy] = {}

# Called when the node enters the scene tree for the first time.
func register(obstacle: Obstacle):
	visible_obstacles[obstacle.get_instance_id()] = obstacle

func unregister(obstacle: Obstacle):
	visible_obstacles.erase(obstacle.get_instance_id())

func register_enemy(enemy: Enemy):
	visible_enemies[enemy.get_instance_id()] = enemy

func unregister_enemy(enemy: Enemy):
	visible_obstacles.erase(enemy.get_instance_id())
