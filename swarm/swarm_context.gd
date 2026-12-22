class_name SwarmContext
extends Resource

@export var swarm_count: int = 10
@export var speed: float = 1000
@export var target_y: float = -1.0
@export var group_count: int
@export var swarm_width: float
@export_range(0.2, 3.0, 0.05) var depth_bias: float = 1.0  ## >1 dense front with a trailing tail, <1 clusters toward the back
@export var min_depth: float = -50
@export var max_depth: float = 300
@export var noise: NoiseTexture2D
## How far the front bulges and sags in wide, slow surges (px)
@export var front_broad: float = 80.0
## How ragged the very edge is (px)
@export var front_fine: float = 25.0
## How far the center pushes ahead of the edges (px)
@export var bulge_amount: float = 100.0
## Higher = narrower, pointier bulge
@export var bulge_power: float = 2.0
@export var dispatch_percentage: float = 0.2
@export var dispatch_speed: float = 700.0          ## px/s toward the click, before per-member variation
@export var dispatch_spread := Vector2(120.0, 80.0)  ## Half-size of the blob at the destination
@export var return_speed := dispatch_speed * 0.8
