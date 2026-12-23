extends Node2D

# Спрайты змейки
@export var head_tex: Texture2D = preload("res://assets/snake/snake_head.png")
@export var straight_tex: Texture2D = preload("res://assets/snake/snake_tail_straight.png")
@export var turned_tex: Texture2D = preload("res://assets/snake/snake_tail_turned.png")

# Спрайты поля и еды
@export var apple_tex: Texture2D = preload("res://assets/field/apple.png")
@export var grass_1_tex: Texture2D = preload("res://assets/field/grass_1.png")
@export var grass_2_tex: Texture2D = preload("res://assets/field/grass_2.png")

# Пиксельный шрифт
@export var custom_font: Font = preload("res://assets/fonts/XYZKonpyutaALTFixed-Regular.ttf")

const TILE_SIZE := 8
const GRID_SIZE := Vector2i(20, 15) # 160x120 пикселей
const MOVE_INTERVAL := 0.14

@onready var field_container: Node2D = $FieldContainer
@onready var snake_container: Node2D = $SnakeContainer
@onready var cam: Camera2D = $Camera2D

var mute_button: TextureButton
var apple: Sprite2D
var snake_sprites: Array[Sprite2D] = []

var ui_layer: CanvasLayer
var score_label: Label
var game_over_panel: Control
var game_over_label: Label

var sfx_player: AudioStreamPlayer
var music_player: AudioStreamPlayer
var music_playback: AudioStreamGeneratorPlayback
var music_phase := 0.0
var music_time := 0.0
var is_muted := false

const MELODY_NOTES := [
	261.63, 329.63, 392.00, 329.63,
	293.66, 349.23, 440.00, 349.23,
	261.63, 329.63, 392.00, 523.25,
	493.88, 392.00, 329.63, 293.66
]
const NOTE_DURATION := 0.22

var body: Array[Vector2i] = []
var direction := Vector2i.RIGHT
var next_direction := Vector2i.RIGHT
var move_timer := 0.0
var anim_time := 0.0
var eat_pulse_timer := 0.0
var shake_strength := 0.0
var base_cam_pos := Vector2.ZERO

var score := 0
var high_score := 0

var is_game_over := false
var restart_cooldown := 0.0

func _ready() -> void:
	RenderingServer.set_default_clear_color(Color(0.11, 0.14, 0.18))
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	position = Vector2.ZERO

	field_container.position = Vector2.ZERO
	field_container.z_index = 0
	field_container.modulate = Color(0.68, 0.68, 0.68, 1.0)
	
	snake_container.position = Vector2.ZERO
	snake_container.z_index = 2

	apple = Sprite2D.new()
	apple.texture = apple_tex
	apple.z_index = 1
	field_container.add_child(apple)

	base_cam_pos = Vector2(GRID_SIZE * TILE_SIZE) / 2.0 - Vector2(TILE_SIZE / 2.0, TILE_SIZE / 2.0)
	if cam:
		cam.position = base_cam_pos
		cam.zoom = Vector2(3.5, 3.5)
		cam.ignore_rotation = true
		cam.make_current()

	setup_audio()
	setup_ui()
	setup_mute_button()
	draw_field()
	reset_game()

func setup_mute_button() -> void:
	mute_button = find_child("VolumeButton", true, false) as TextureButton
	if not mute_button:
		return
	
	mute_button.focus_mode = Control.FOCUS_NONE
	mute_button.pivot_offset = mute_button.size / 2.0
	mute_button.set_meta("base_scale", mute_button.scale)
	
	mute_button.button_down.connect(_on_mute_button_down)
	mute_button.button_up.connect(_on_mute_button_up)
	mute_button.pressed.connect(_on_mute_button_pressed)

func _on_mute_button_down() -> void:
	mute_button.pivot_offset = mute_button.size / 2.0
	var base: Vector2 = mute_button.get_meta("base_scale", Vector2.ONE)
	var tween := create_tween()
	tween.tween_property(mute_button, "scale", base * 0.82, 0.06).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)

func _on_mute_button_up() -> void:
	var base: Vector2 = mute_button.get_meta("base_scale", Vector2.ONE)
	var tween := create_tween()
	tween.tween_property(mute_button, "scale", base, 0.1).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)

func _on_mute_button_pressed() -> void:
	is_muted = not is_muted
	AudioServer.set_bus_mute(0, is_muted)
	mute_button.modulate = Color(0.45, 0.45, 0.45, 1.0) if is_muted else Color.WHITE

func setup_audio() -> void:
	sfx_player = AudioStreamPlayer.new()
	var sfx_gen := AudioStreamGenerator.new()
	sfx_gen.mix_rate = 22050.0
	sfx_gen.buffer_length = 0.3
	sfx_player.stream = sfx_gen
	sfx_player.volume_db = -8.0
	add_child(sfx_player)

	music_player = AudioStreamPlayer.new()
	var mus_gen := AudioStreamGenerator.new()
	mus_gen.mix_rate = 22050.0
	mus_gen.buffer_length = 0.1
	music_player.stream = mus_gen
	music_player.volume_db = -18.0
	add_child(music_player)
	music_player.play()
	music_playback = music_player.get_stream_playback() as AudioStreamGeneratorPlayback

func update_music() -> void:
	if not music_playback or is_muted or is_game_over:
		return
	var frames_available := music_playback.get_frames_available()
	var sample_rate := 22050.0

	for i in frames_available:
		music_time += 1.0 / sample_rate
		var note_idx := int(music_time / NOTE_DURATION) % MELODY_NOTES.size()
		var note_pos := fmod(music_time, NOTE_DURATION) / NOTE_DURATION
		var freq: float = MELODY_NOTES[note_idx]

		var sample := 0.0
		if freq > 0.0:
			music_phase = fmod(music_phase + freq / sample_rate, 1.0)
			var env := clampf(1.0 - note_pos * 0.75, 0.0, 1.0)
			sample = (1.0 if music_phase < 0.35 else -1.0) * env * 0.25

		music_playback.push_frame(Vector2(sample, sample))

func play_retro_sound(freq_start: float, freq_end: float, duration: float) -> void:
	if is_muted:
		return
	sfx_player.play()
	var playback := sfx_player.get_stream_playback() as AudioStreamGeneratorPlayback
	if not playback:
		return
	playback.clear_buffer()

	var sample_rate := 22050.0
	var total_samples := int(sample_rate * duration)
	var phase := 0.0

	for i in total_samples:
		var t := float(i) / float(total_samples)
		var freq := lerpf(freq_start, freq_end, t)
		phase = fmod(phase + freq / sample_rate, 1.0)
		var wave := (1.0 if phase < 0.5 else -1.0) * (1.0 - t) * 0.4
		playback.push_frame(Vector2(wave, wave))

func setup_ui() -> void:
	ui_layer = CanvasLayer.new()
	add_child(ui_layer)

	score_label = Label.new()
	score_label.position = Vector2(20, 16)
	score_label.focus_mode = Control.FOCUS_NONE
	apply_font_style(score_label, 24, Color.WHITE)
	ui_layer.add_child(score_label)

	game_over_panel = Control.new()
	game_over_panel.set_anchors_preset(Control.PRESET_FULL_RECT)
	game_over_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	game_over_panel.visible = false
	ui_layer.add_child(game_over_panel)

	var dim_bg := ColorRect.new()
	dim_bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	dim_bg.color = Color(0, 0, 0, 0.65)
	game_over_panel.add_child(dim_bg)

	game_over_label = Label.new()
	game_over_label.set_anchors_preset(Control.PRESET_CENTER)
	game_over_label.grow_horizontal = Control.GROW_DIRECTION_BOTH
	game_over_label.grow_vertical = Control.GROW_DIRECTION_BOTH
	game_over_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	apply_font_style(game_over_label, 28, Color(1.0, 0.35, 0.35))
	game_over_panel.add_child(game_over_label)

func apply_font_style(label: Label, size: int, color: Color) -> void:
	label.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	if custom_font:
		label.add_theme_font_override("font", custom_font)
	label.add_theme_font_size_override("font_size", size)
	label.add_theme_color_override("font_color", color)
	label.add_theme_color_override("font_outline_color", Color.BLACK)
	label.add_theme_constant_override("outline_size", 6)

func update_score_ui(animate: bool = false) -> void:
	score_label.text = "SCORE: %d   BEST: %d" % [score, high_score]
	if animate:
		score_label.pivot_offset = score_label.size / 2.0
		var tween := create_tween()
		tween.tween_property(score_label, "scale", Vector2(1.22, 1.22), 0.08).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		tween.tween_property(score_label, "scale", Vector2.ONE, 0.14).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)

func spawn_eat_particles(world_pos: Vector2) -> void:
	var colors := [Color(1.0, 0.25, 0.25), Color(1.0, 0.85, 0.2), Color(0.4, 0.95, 0.35)]
	for i in 12:
		var p := ColorRect.new()
		p.size = Vector2(2, 2)
		p.position = world_pos - Vector2(1, 1)
		p.color = colors[i % colors.size()]
		p.z_index = 5
		add_child(p)
		
		var angle := randf() * TAU
		var dist := randf_range(8.0, 22.0)
		var target := p.position + Vector2(cos(angle), sin(angle)) * dist
		
		var tween := create_tween().set_parallel(true)
		tween.tween_property(p, "position", target, 0.32).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		tween.tween_property(p, "modulate:a", 0.0, 0.32)
		tween.chain().tween_callback(p.queue_free)

func trigger_game_over() -> void:
	is_game_over = true
	restart_cooldown = 0.35
	shake_strength = 4.5
	if music_playback:
		music_playback.clear_buffer()
	play_retro_sound(280.0, 75.0, 0.28)
	
	snake_container.modulate = Color(2.2, 2.2, 2.2, 1.0)
	var flash_tween := create_tween()
	flash_tween.tween_property(snake_container, "modulate", Color.WHITE, 0.25)
	
	game_over_label.text = "GAME OVER\n\nSCORE: %d\n\nCLICK OR PRESS ANY KEY" % score
	game_over_panel.visible = true
	game_over_panel.modulate.a = 0.0
	var ui_tween := create_tween()
	ui_tween.tween_property(game_over_panel, "modulate:a", 1.0, 0.22)

func reset_game() -> void:
	is_game_over = false
	game_over_panel.visible = false
	music_time = 0.0
	music_phase = 0.0
	eat_pulse_timer = 0.0
	snake_container.modulate = Color.WHITE

	body = [
		Vector2i(10, 7),
		Vector2i(9, 7),
		Vector2i(8, 7)
	]
	direction = Vector2i.RIGHT
	next_direction = Vector2i.RIGHT
	move_timer = 0.0
	score = 0
	update_score_ui(false)
	spawn_apple()
	draw_snake()

func _input(event: InputEvent) -> void:
	if not is_game_over or restart_cooldown > 0.0:
		return

	if (event is InputEventKey and event.pressed and not event.echo) \
	or (event is InputEventMouseButton and event.pressed):
		if mute_button and event is InputEventMouseButton:
			var local_mouse := mute_button.get_local_mouse_position()
			if Rect2(Vector2.ZERO, mute_button.size).has_point(local_mouse):
				return
		reset_game()
		get_viewport().set_input_as_handled()

func draw_field() -> void:
	var border := ColorRect.new()
	var half := TILE_SIZE / 2.0
	border.position = Vector2(-half - 2, -half - 2)
	border.size = Vector2(GRID_SIZE * TILE_SIZE) + Vector2(4, 4)
	border.color = Color(0.06, 0.16, 0.09)
	border.z_index = -1
	field_container.add_child(border)

	for x in GRID_SIZE.x:
		for y in GRID_SIZE.y:
			var tile := Sprite2D.new()
			tile.position = Vector2(x * TILE_SIZE, y * TILE_SIZE)
			tile.texture = grass_1_tex if (x + y) % 2 == 0 else grass_2_tex
			field_container.add_child(tile)

func _process(delta: float) -> void:
	anim_time += delta
	update_music()

	# Живая анимация яблока (дыхание и покачивание)
	var apple_pulse := 1.0 + sin(anim_time * 6.0) * 0.12
	apple.scale = Vector2(apple_pulse, apple_pulse)
	apple.rotation = sin(anim_time * 3.5) * 0.12

	# Тряска камеры при столкновении
	if cam:
		if shake_strength > 0.05:
			shake_strength = lerpf(shake_strength, 0.0, delta * 14.0)
			cam.position = base_cam_pos + Vector2(randf_range(-shake_strength, shake_strength), randf_range(-shake_strength, shake_strength))
		else:
			cam.position = base_cam_pos

	if is_game_over:
		if restart_cooldown > 0.0:
			restart_cooldown -= delta
		return

	# Волна проглатывания по телу змейки
	if eat_pulse_timer > 0.0:
		eat_pulse_timer = maxf(0.0, eat_pulse_timer - delta)
		update_snake_wave()

	var old_next := next_direction
	if (Input.is_key_pressed(KEY_UP) or Input.is_key_pressed(KEY_W)) and direction != Vector2i.DOWN:
		next_direction = Vector2i.UP
	elif (Input.is_key_pressed(KEY_DOWN) or Input.is_key_pressed(KEY_S)) and direction != Vector2i.UP:
		next_direction = Vector2i.DOWN
	elif (Input.is_key_pressed(KEY_LEFT) or Input.is_key_pressed(KEY_A)) and direction != Vector2i.RIGHT:
		next_direction = Vector2i.LEFT
	elif (Input.is_key_pressed(KEY_RIGHT) or Input.is_key_pressed(KEY_D)) and direction != Vector2i.LEFT:
		next_direction = Vector2i.RIGHT

	if next_direction != old_next:
		play_retro_sound(220.0, 310.0, 0.03)

	move_timer += delta
	if move_timer >= MOVE_INTERVAL:
		move_timer -= MOVE_INTERVAL
		step()
		if not is_game_over:
			draw_snake()

func step() -> void:
	direction = next_direction
	var new_head := body[0] + direction

	if new_head.x < 0 or new_head.x >= GRID_SIZE.x \
	or new_head.y < 0 or new_head.y >= GRID_SIZE.y \
	or new_head in body:
		trigger_game_over()
		return

	body.insert(0, new_head)

	if new_head == Vector2i(apple.position / TILE_SIZE):
		score += 1
		if score > high_score:
			high_score = score
		update_score_ui(true)
		play_retro_sound(520.0, 980.0, 0.11)
		spawn_eat_particles(apple.position)
		eat_pulse_timer = 0.25
		spawn_apple()
	else:
		body.pop_back()

func spawn_apple() -> void:
	var pos := Vector2i(randi() % GRID_SIZE.x, randi() % GRID_SIZE.y)
	while pos in body:
		pos = Vector2i(randi() % GRID_SIZE.x, randi() % GRID_SIZE.y)
	apple.position = Vector2(pos * TILE_SIZE)
	apple.scale = Vector2(0.1, 0.1)

func update_snake_wave() -> void:
	var wave_progress := 1.0 - (eat_pulse_timer / 0.25)
	for i in body.size():
		if i < snake_sprites.size() and snake_sprites[i].visible:
			var dist := absf(float(i) - wave_progress * float(body.size()))
			var bulge := clampf(1.0 - dist * 0.45, 0.0, 1.0) * 0.28
			snake_sprites[i].scale = Vector2(1.0 + bulge, 1.0 + bulge)

func draw_snake() -> void:
	while snake_sprites.size() < body.size():
		var s := Sprite2D.new()
		snake_container.add_child(s)
		snake_sprites.append(s)

	for i in range(body.size(), snake_sprites.size()):
		snake_sprites[i].visible = false

	for i in body.size():
		var sprite := snake_sprites[i]
		sprite.visible = true
		sprite.position = Vector2(body[i] * TILE_SIZE)

		if eat_pulse_timer <= 0.0:
			sprite.scale = Vector2.ONE

		if i == 0:
			sprite.texture = head_tex
			sprite.rotation = get_dir_angle(direction)
		elif i == body.size() - 1:
			var to_prev := body[i - 1] - body[i]
			sprite.texture = straight_tex
			sprite.rotation = get_dir_angle(to_prev)
		else:
			var to_prev := body[i - 1] - body[i]
			var to_next := body[i + 1] - body[i]
			if to_prev.x == to_next.x or to_prev.y == to_next.y:
				sprite.texture = straight_tex
				sprite.rotation = get_dir_angle(to_prev)
			else:
				sprite.texture = turned_tex
				sprite.rotation = get_corner_angle(to_prev, to_next)

func get_dir_angle(dir: Vector2i) -> float:
	match dir:
		Vector2i.UP: return 0.0
		Vector2i.RIGHT: return PI / 2.0
		Vector2i.DOWN: return PI
		Vector2i.LEFT: return -PI / 2.0
	return 0.0

func get_corner_angle(d1: Vector2i, d2: Vector2i) -> float:
	var dirs := [d1, d2]
	if Vector2i.DOWN in dirs and Vector2i.RIGHT in dirs:
		return 0.0
	elif Vector2i.DOWN in dirs and Vector2i.LEFT in dirs:
		return PI / 2.0
	elif Vector2i.UP in dirs and Vector2i.LEFT in dirs:
		return PI
	elif Vector2i.UP in dirs and Vector2i.RIGHT in dirs:
		return -PI / 2.0
	return 0.0
