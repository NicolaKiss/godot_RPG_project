
extends CharacterBody3D

@export_group("References")
@onready var body: Node3D = $body
@onready var cam_base: Node3D = $cam_base
@onready var animation_tree: AnimationTree = $"body/player_character_2ND(ALTER_ACTIONS_import)/AnimationTree"
@onready var playback = animation_tree.get("parameters/playback")

# State Machine Matching Your Flowchart
enum State { LOCOMOTION, SPRINT, DODGE, JUMP, FALL, LANDED, ATK, BLOCK }
var current_state: State = State.LOCOMOTION

@export_group("Movement Settings")
@export var walk_speed: float = 5.0
@export var run_speed: float = 10.0
@export var sprint_speed: float = 16.0
@export var dodge_speed: float = 22.0
@export var acceleration: float = 40.0 # High value for responsive action game feel
@export var jump_velocity: float = 5.5
@export var body_rotation_speed: float = 12.0
@export var blend_speed: float = 10.0

@export_group("Player Stats")
@export var max_health: float = 100.0
@onready var current_health: float = max_health
@export var damage_received: float = 4.5

signal update_health_ui(current_health: float)

# Runtime Tracking
var current_speed: float = 0.0
var target_speed: float = 0.0
var current_blend_position: float = 0.0
var _last_move_dir := Vector3.BACK
const GRAVITY: float = -22.0 # Snappier action game gravity

func _ready() -> void:
	current_speed = 0.0
	target_speed = 0.0

func _physics_process(delta: float) -> void:
	# 1. Query the actual playing animation to synchronize state
	var current_anim = playback.get_current_node() if playback else ""
	
	# 2. Industry Standard Animation Lockouts (Forces code to wait for animations to clear)
	var is_locked_in_action = current_anim in ["player_Land", "player_Dodge", "player_Roll", "combat", "power_slash", "parry", "counter_atk"]
	
	handle_states(current_anim, is_locked_in_action)
	handle_movement(delta, is_locked_in_action)
	update_animations(delta)
	move_and_slide()

# --- 1. STATE MANAGEMENT ---
func handle_states(current_anim: String, is_locked: bool) -> void:
	# A. If locked in a heavy animation (like landing, dodging, or attacking), do not process inputs
	if is_locked:
		if current_anim == "player_Land":
			current_state = State.LANDED
		return 

	# B. Ground vs Air Checks
	if is_on_floor():
		# Automatically transition out of aerial states or landing states once animations clear
		if current_state == State.FALL or current_state == State.JUMP or current_state == State.LANDED:
			current_state = State.LOCOMOTION
	else:
		# Air Flowchart logic: Only move to fall if explicitly descending or running off a ledge
		if velocity.y < 0.0:
			current_state = State.FALL

	# C. Input Parsing (Only available if not locked out by an action animation)
	var is_moving = Input.get_vector("D", "A", "S", "W").length() > 0.1

	# Combat Inputs (Block / Parry / Counter)
	if Input.is_action_pressed("BLOCK") and is_on_floor():
		current_state = State.BLOCK
		if Input.is_action_just_pressed("ATK"):
			# Counter attack sequence from block state
			playback.travel("counter_atk")
			return
		return
	elif current_state == State.BLOCK:
		current_state = State.LOCOMOTION

	# Attack Parsing (Light ATK, Air ATK, Heavy ATK)
	if Input.is_action_just_pressed("ATK"):
		if not is_on_floor():
			playback.travel("jump_atk") # From your Jump ATK box
		else:
			current_state = State.ATK
		return

	# Dodge & Roll Parsing (Sekiro Dash vs Roll based on your chart rules)
	if Input.is_action_just_pressed("DODGE") and is_on_floor():
		current_state = State.DODGE
		if Input.is_action_pressed("SPRINT"):
			playback.travel("player_Roll")
		else:
			playback.travel("player_Dodge")
		return

	# Jump Parsing
	if Input.is_action_just_pressed("JUMP") and is_on_floor():
		velocity.y = jump_velocity
		current_state = State.JUMP
		return

	# Sprint/Locomotion Toggle
	if Input.is_action_pressed("SPRINT") and is_on_floor() and is_moving:
		current_state = State.SPRINT
	elif current_state == State.SPRINT:
		current_state = State.LOCOMOTION

# --- 2. MOVEMENT & ROTATION ---
func handle_movement(delta: float, is_locked: bool) -> void:
	# Calculate Input Vector relative to camera
	var input_dir := Input.get_vector("D", "A", "S", "W")
	var front := cam_base.global_basis.z
	var right := cam_base.global_basis.x
	var move_dir := (front * input_dir.y + right * input_dir.x)
	move_dir.y = 0.0
	move_dir = move_dir.normalized()

	# Set Target Speeds based on State
	if is_locked:
		# If dodging, apply immediate burst impulse forward. Otherwise freeze movement for land/attack
		if playback and playback.get_current_node() in ["player_Dodge", "player_Roll"]:
			target_speed = dodge_speed
			move_dir = _last_move_dir # Force dodge direction forward
		else:
			target_speed = 0.0
	else:
		match current_state:
			State.LOCOMOTION:
				# Scale dynamic speed blend between walking and running based on stick tilt
				target_speed = run_speed if input_dir.length() > 0.6 else walk_speed
				if input_dir.length() <= 0.1: target_speed = 0.0
			State.SPRINT:
				target_speed = sprint_speed
			State.BLOCK:
				target_speed = walk_speed * 0.4 # Slow block walk
			_:
				# Preserve airborne momentum
				if not is_on_floor():
					target_speed = run_speed
				else:
					target_speed = 0.0

	# Smooth out translation velocities
	var prev_y_velocity = velocity.y
	velocity.y = 0.0
	
	var current_horizontal = velocity
	var target_horizontal = move_dir * target_speed
	
	current_horizontal = current_horizontal.move_toward(target_horizontal, acceleration * delta)
	velocity = current_horizontal
	
	# Apply Gravity safely
	if not is_on_floor():
		velocity.y = prev_y_velocity + GRAVITY * delta
	else:
		velocity.y = prev_y_velocity # Keeps snapped contact floor calculations flat

	# Turn Character Mesh smoothly toward direction of movement
	if move_dir.length() > 0.01 and current_state != State.BLOCK:
		_last_move_dir = move_dir
		var target_angle := Vector3.BACK.signed_angle_to(_last_move_dir, Vector3.UP)
		body.global_rotation.y = lerp_angle(body.global_rotation.y, target_angle, body_rotation_speed * delta)

# --- 3. ANIMATION TREE DRIVER ---
func update_animations(delta: float) -> void:
	# 1D Blendspace for smooth internal motion transitions (Idle -> Walk -> Run)
	var horizontal_velocity = Vector3(velocity.x, 0, velocity.z)
	var target_blend_position = horizontal_velocity.length() / run_speed
	current_blend_position = lerpf(current_blend_position, target_blend_position, blend_speed * delta)
	animation_tree.set("parameters/LOCOMOTION/blend_position", current_blend_position)
	
	if not playback: return
	
	# Drive the animation nodes cleanly using state mapping
	match current_state:
		State.LOCOMOTION, State.SPRINT:
			if current_state == State.SPRINT:
				playback.travel("player_Sprint")
			else:
				playback.travel("LOCOMOTION")
		State.JUMP:
			playback.travel("player_Jump")
		State.FALL:
			playback.travel("player_Fall")
		State.LANDED:
			playback.travel("player_Land")
		State.ATK:
			playback.travel("combat")
		State.BLOCK:
			playback.travel("block_idle")

# --- 4. SIGNALS ---
func _on_enemy_player_contact(enemy_dmg: float) -> void:
	if current_state == State.BLOCK:
		# Check if the player blocked right at the strike window for a Sekiro Deflect
		playback.travel("parry")
		return
		
	current_health = max(0.0, current_health - enemy_dmg)
	update_health_ui.emit(current_health)
