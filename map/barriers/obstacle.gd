class_name Obstacle
extends TileMapLayer

signal destroyed(dispatched_attackers: Array[SwarmMember])

@export var hit_points: float
@export var degrade_time: float = 0.1
@export var attacker_power: Dictionary[String, float] = {
	"dispatched": 5.0,
	"swarm": 0.5
}

var visible_on_screen_notifier_2d: VisibleOnScreenNotifier2D
var degrade_timer: Timer
var attackers: Attackers = Attackers.new()
var dispatched_attackers: Array[SwarmMember]

class Attackers extends RefCounted:
	var dispatched: int
	var swarm: int

# Called when the node enters the scene tree for the first time.
func _ready() -> void:
	visible_on_screen_notifier_2d = VisibleOnScreenNotifier2D.new()
	add_child(visible_on_screen_notifier_2d)
	visible_on_screen_notifier_2d.screen_entered.connect(ObstacleManager.register.bind(self))

	degrade_timer = Timer.new()
	add_child(degrade_timer)
	degrade_timer.timeout.connect(func():
		print("finished")
		take_damage())

func _physics_process(_delta: float) -> void:
	if degrade_timer and degrade_timer.is_stopped() and (attackers.dispatched + attackers.swarm) > 0:
		print("started")
		degrade_timer.start(degrade_time)

func take_damage():
	var damage = (attackers.dispatched * attacker_power["dispatched"] + attackers.swarm * attacker_power["swarm"])
	print(damage)
	hit_points -= damage

	if hit_points <= 0:
		ObstacleManager.unregister(self)
		destroyed.emit(dispatched_attackers)
		queue_free()

func id() -> int:
	return get_instance_id()
