extends CharacterBody3D

@export_group("References")
@onready var body: Node3D = $body
@onready var cam_base: Node3D = $cam_base
@onready var animation_tree: AnimationTree = $"body/player_character_2ND(ALTER_ACTIONS_import)/AnimationTree"
@onready var playback = animation_tree.get("parameters/playback")

@export_group("Player Stats")
@export var max_health: float = 100.0
@onready var current_health: float = max_health
@export var damage_received: float = 4.5

signal update_health_ui(current_health: float)

# State Machine Definition
enum State { LOCOMOTION, SPRINT, JUMP, FALL, LANDED, ATK }
var current_state: State = State.LOCOMOTION

@export_group("Movement Settings")
@export var run_speed: float = 10.0
@export var sprint_speed: float = 16.0
@export var acceleration: float = 5.0
@export var jump_velocity: float = 4.5
@export var body_rotation_speed: float = 12.0
@export var blend_speed: float = 10.0

# Runtime Variables
var current_speed: float = 10.0
var current_blend_position: float = 0.0
var _last_move_dir := Vector3.BACK

# State Tracking Flags
var is_holding_sprint: bool = false
var can_sprint: bool = true
var can_jump: bool = true
var was_in_air: bool = false
var landed: bool = true

const GRAVITY: float = -9.8

func _ready() -> void:
	current_speed = run_speed

func _physics_process(delta: float) -> void:
	handle_states()
	handle_movement(delta)
	update_animations(delta)
	move_and_slide()

# --- 1. STATE MANAGEMENT ---
func handle_states() -> void:
	# Floor and Air Checks
	if is_on_floor():
		can_jump = true
		if was_in_air:
			current_state = State.LANDED
			landed = true
			was_in_air = false
			can_sprint = true
		elif landed and not is_holding_sprint and current_state != State.ATK:
			current_state = State.LOCOMOTION
	elif not is_on_floor() and current_state != State.FALL:
		can_jump = false
		if current_state != State.JUMP:
			current_state = State.FALL
		was_in_air = true
		landed = false
	print(current_state)
	# Jump Input
	if Input.is_action_just_pressed("JUMP") and is_on_floor():
		velocity.y = jump_velocity
		current_state = State.JUMP
		can_sprint = false
		was_in_air = true
		landed = false

	# Attack Input
	if Input.is_action_just_pressed("ATK"):
		current_state = State.ATK

	# Sprint Input
	if Input.is_action_pressed("SPRINT") and can_sprint and is_on_floor() and current_state != State.ATK:
		is_holding_sprint = true
		current_speed = sprint_speed
		if current_state == State.LOCOMOTION:
			current_state = State.SPRINT
	else:
		is_holding_sprint = false
		if current_state == State.SPRINT:
			current_state = State.LOCOMOTION
		if is_on_floor() and current_state != State.ATK:
			current_speed = run_speed

# --- 2. MOVEMENT & ROTATION ---
func handle_movement(delta: float) -> void:
	# Get camera-relative movement input
	var input_dir := Input.get_vector("D", "A", "S", "W")
	var front := cam_base.global_basis.z
	var right := cam_base.global_basis.x
	var move_dir := (front * input_dir.y + right * input_dir.x)
	move_dir.y = 0.0
	move_dir = move_dir.normalized()

	# Apply horizontal movement while preserving vertical gravity velocity
	var prev_y_velocity = velocity.y
	velocity.y = 0.0
	velocity = velocity.move_toward(move_dir * current_speed, acceleration)
	velocity.y = prev_y_velocity + GRAVITY * delta

	# Smooth character body rotation towards movement direction
	if move_dir.length() > 0.01:
		_last_move_dir = move_dir
		can_sprint = true
	else: 
		can_sprint = false

	var target_angle := Vector3.BACK.signed_angle_to(_last_move_dir, Vector3.UP)
	body.global_rotation.y = lerp_angle(body.global_rotation.y, target_angle, body_rotation_speed * delta)

# --- 3. ANIMATION TREE DRIVER ---
func update_animations(delta: float) -> void:
	# Handle 1D BlendSpace for smooth idle-to-run transitions
	var horizontal_velocity = Vector3(velocity.x, 0, velocity.z)
	var target_blend_position = horizontal_velocity.length() / run_speed
	current_blend_position = lerpf(current_blend_position, target_blend_position, blend_speed * delta)
	
	if not is_holding_sprint:
		animation_tree.set("parameters/LOCOMOTION/blend_position", current_blend_position)
	
	# Drive StateMachine using clean travel calls
	if playback:
		match current_state:
			State.LOCOMOTION:
				playback.travel("LOCOMOTION")
			State.SPRINT:
				playback.travel("player_Sprint")
			State.JUMP:
				if is_holding_sprint and can_sprint:
					playback.travel("player_Run_Jump")
				else:
					playback.travel("player_Jump")
			State.FALL:
				playback.travel("player_Fall")
			State.LANDED:
				playback.travel("player_Land")
			State.ATK:
				playback.travel("combat")

# --- 4. SIGNALS ---
func _on_enemy_player_contact(enemy_dmg: float) -> void:
	current_health = max(0.0, current_health - enemy_dmg)
	update_health_ui.emit(current_health)
