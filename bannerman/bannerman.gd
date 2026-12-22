class_name BannerMan
extends CharacterBody2D

@export var swarm_front: Marker2D
@export var strafe_speed := 425.0
@export var strafe_smoothing := 18.0
@export var base_gap := 350.0       ## Normal distance ahead of the front (px)
@export var brake_gap := 150.0      ## Gap he drifts toward while holding "slow"
@export var gap_smoothing := 6.0    ## How fast the gap changes (higher = snappier)
@export var chase_gain := 12.0      ## Correction strength (px/s of speed per px of error)
@export var max_chase_speed := 1500.0
@export var max_turn := deg_to_rad(35.0)   ## How far he leans into a full strafe
@export var turn_smoothing := 14.0
@export_range(0.0, 1.0) var tilt_cancel := 0.4   ## 0 = banner follows the body fully, 1 = ignores the tilt
@export var swing_gain := 2.0
@export var swing_stiffness := 60.0   ## lower = lazier, slower swings
@export var swing_damping := 8.0      ## lower = more overshoot and wobble
@export var max_swing := 0.6          ## radians


@onready var body: AnimatedSprite2D = $Body
@onready var banner: Sprite2D = $Body/Banner

var current_gap: float
var wind := 1.0
var swing := 0.0
var swing_vel := 0.0
var prev_vx := 0.0
var banner_lean := 0.0

func _ready() -> void:
	current_gap = base_gap

func _physics_process(delta: float) -> void:
	# The gap he wants right now
	var goal_gap := brake_gap if Input.is_action_pressed("slow") else base_gap
	current_gap = lerpf(current_gap, goal_gap, 1.0 - exp(-gap_smoothing * delta))

	# Y: close the distance to a point `current_gap` ahead of the front
	var goal_y := swarm_front.global_position.y - current_gap
	var vy := clampf((goal_y - global_position.y) * chase_gain, -max_chase_speed, max_chase_speed)

	# X: plain steering
	var steer := Input.get_axis("left", "right")
	var vx := lerpf(velocity.x, steer * strafe_speed, 1.0 - exp(-strafe_smoothing * delta))

	velocity = Vector2(vx, vy)
	move_and_slide()

	var target_angle := (velocity.x / strafe_speed) * max_turn   # 0 = facing straight up
	body.rotation = lerp_angle(body.rotation, target_angle, 1.0 - exp(-turn_smoothing * delta))

	var lean_goal := velocity.x / strafe_speed   # -1..1: where he's actually moving sideways
	banner_lean = lerpf(banner_lean, lean_goal, 1.0 - exp(-4.0 * delta))
	banner.material.set_shader_parameter("lean", banner_lean)
	banner.material.set_shader_parameter("wind", wind)
