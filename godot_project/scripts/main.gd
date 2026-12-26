extends Node3D

const ObjLoader = preload("res://addons_bridge/obj_loader.gd")

const TRACK_SEGMENTS := 16
const SEGMENT_LENGTH := 25.0
const MIN_Z := 12.0
const MAX_Z := 386.0
const START_Z := 25.0
const MAX_SPEED_MS := 27.78
const MAX_POWER_NOTCH := 4
const MAX_BRAKE_NOTCH := 8

const MAT_TEXTURES := {
	"ballast": "res://assets/textures/ballast.png",
	"sleeper": "res://assets/textures/sleeper.png",
	"rail": "res://assets/textures/rail.png",
	"pole": "res://assets/textures/pole.png",
	"body": "res://assets/textures/body.png",
	"stripe": "res://assets/textures/stripe.png",
	"window": "res://assets/textures/window.png",
	"roof": "res://assets/textures/roof.png",
	"bogie": "res://assets/textures/bogie.png",
}

const MAT_COLORS := {
	"ballast": Color(0.46, 0.44, 0.41),
	"sleeper": Color(0.60, 0.59, 0.56),
	"rail": Color(0.38, 0.36, 0.35),
	"pole": Color(0.51, 0.53, 0.56),
	"body": Color(0.84, 0.86, 0.88),
	"stripe": Color(0.77, 0.14, 0.17),
	"window": Color(0.15, 0.20, 0.27),
	"roof": Color(0.57, 0.58, 0.60),
	"bogie": Color(0.20, 0.21, 0.23),
}

const CAM_NAMES := ["CHASE", "KABIN", "BOGIE", "DEPAN"]

var train_root: Node3D
var cam: Camera3D
var lbl_speed: Label
var lbl_notch: Label
var lbl_dist: Label
var btn_cam_ref: Button
var lbl_info: Label
var left_ctrl_ref: HBoxContainer
var right_ctrl_ref: HBoxContainer

var notch := 0
var speed_ms := 0.0
var train_z := START_Z
var cam_mode := 0
var orbit_yaw := -0.45
var orbit_pitch := 0.22
var is_dragging := false

var opt_view_distance: float = 450.0
var opt_cabin_fov: float = 65.0
var opt_show_touch: bool = true


func _ready() -> void:
	_read_app_settings()
	_setup_environment()
	_build_world()
	_build_train()
	_setup_camera()
	_build_hud()
	_update_camera(1.0)
	_update_hud()


func _read_app_settings() -> void:
	var s: Node = get_node_or_null("/root/AppSettings")
	if s == null:
		Engine.max_fps = 60
		return
	s.call("apply_settings")
	opt_view_distance = float(s.get("view_distance"))
	opt_cabin_fov = float(s.get("cabin_fov"))
	opt_show_touch = bool(s.get("show_touch_controls"))


func _setup_environment() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY

	var sky_mat := ProceduralSkyMaterial.new()
	sky_mat.sky_top_color = Color(0.32, 0.56, 0.86)
	sky_mat.sky_horizon_color = Color(0.78, 0.86, 0.94)
	sky_mat.ground_bottom_color = Color(0.24, 0.30, 0.22)
	sky_mat.ground_horizon_color = Color(0.62, 0.68, 0.58)
	var sky := Sky.new()
	sky.sky_material = sky_mat
	env.sky = sky

	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.86, 0.88, 0.92)
	env.ambient_light_energy = 0.55
	env.fog_enabled = true
	env.fog_light_color = Color(0.76, 0.84, 0.92)
	env.fog_density = 0.0028

	var world_env := WorldEnvironment.new()
	world_env.environment = env
	add_child(world_env)

	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-42.0, 35.0, 0.0)
	sun.light_color = Color(1.0, 0.96, 0.88)
	sun.light_energy = 1.15
	sun.shadow_enabled = false
	add_child(sun)


func _build_world() -> void:
	var ground := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(220.0, 520.0)
	var g_mat := StandardMaterial3D.new()
	g_mat.albedo_color = Color(0.27, 0.38, 0.23)
	g_mat.roughness = 0.95
	plane.material = g_mat
	ground.mesh = plane
	ground.position = Vector3(0.0, -0.50, TRACK_SEGMENTS * SEGMENT_LENGTH * 0.5)
	add_child(ground)

	var track_mesh := ObjLoader.load_mesh("res://assets/models/track_25m.obj", MAT_TEXTURES, MAT_COLORS)
	var pole_mesh := ObjLoader.load_mesh("res://assets/models/catenary_pole.obj", MAT_TEXTURES, MAT_COLORS)

	var world_root := Node3D.new()
	world_root.name = "World"
	add_child(world_root)

	for i in range(TRACK_SEGMENTS):
		var seg := MeshInstance3D.new()
		seg.mesh = track_mesh
		seg.position = Vector3(0.0, 0.0, i * SEGMENT_LENGTH)
		world_root.add_child(seg)

		var pole := MeshInstance3D.new()
		pole.mesh = pole_mesh
		pole.position = Vector3(0.0, 0.0, i * SEGMENT_LENGTH)
		world_root.add_child(pole)

	var last_pole := MeshInstance3D.new()
	last_pole.mesh = pole_mesh
	last_pole.position = Vector3(0.0, 0.0, TRACK_SEGMENTS * SEGMENT_LENGTH)
	world_root.add_child(last_pole)

	var wire := MeshInstance3D.new()
	var wire_box := BoxMesh.new()
	wire_box.size = Vector3(0.04, 0.04, TRACK_SEGMENTS * SEGMENT_LENGTH)
	var w_mat := StandardMaterial3D.new()
	w_mat.albedo_color = Color(0.16, 0.16, 0.18)
	wire_box.material = w_mat
	wire.mesh = wire_box
	wire.position = Vector3(0.0, 4.92, TRACK_SEGMENTS * SEGMENT_LENGTH * 0.5)
	world_root.add_child(wire)

	var buf := MeshInstance3D.new()
	var buf_box := BoxMesh.new()
	buf_box.size = Vector3(2.4, 0.9, 0.4)
	var b_mat := StandardMaterial3D.new()
	b_mat.albedo_color = Color(0.76, 0.16, 0.16)
	buf_box.material = b_mat
	buf.mesh = buf_box
	buf.position = Vector3(0.0, 0.45, TRACK_SEGMENTS * SEGMENT_LENGTH - 0.3)
	world_root.add_child(buf)


func _build_train() -> void:
	train_root = Node3D.new()
	train_root.name = "KRL_Unit"
	train_root.position = Vector3(0.0, 0.0, train_z)
	add_child(train_root)

	var car_mesh := ObjLoader.load_mesh("res://assets/models/krl_carbody.obj", MAT_TEXTURES, MAT_COLORS)
	var bogie_mesh := ObjLoader.load_mesh("res://assets/models/bogie_basic.obj", MAT_TEXTURES, MAT_COLORS)

	var body := MeshInstance3D.new()
	body.name = "Carbody"
	body.mesh = car_mesh
	train_root.add_child(body)

	var bogie_front := MeshInstance3D.new()
	bogie_front.name = "BogieFront"
	bogie_front.mesh = bogie_mesh
	bogie_front.position = Vector3(0.0, 0.0, 6.9)
	train_root.add_child(bogie_front)

	var bogie_rear := MeshInstance3D.new()
	bogie_rear.name = "BogieRear"
	bogie_rear.mesh = bogie_mesh
	bogie_rear.position = Vector3(0.0, 0.0, -6.9)
	train_root.add_child(bogie_rear)


func _setup_camera() -> void:
	cam = Camera3D.new()
	cam.fov = 62.0
	cam.near = 0.2
	cam.far = clampf(opt_view_distance, 200.0, 2000.0)
	add_child(cam)
	cam.make_current()


func _build_hud() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)

	var info_panel := PanelContainer.new()
	info_panel.position = Vector2(18, 16)
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.08, 0.11, 0.16, 0.78)
	style.corner_radius_top_left = 10
	style.corner_radius_top_right = 10
	style.corner_radius_bottom_left = 10
	style.corner_radius_bottom_right = 10
	style.content_margin_left = 14
	style.content_margin_right = 14
	style.content_margin_top = 10
	style.content_margin_bottom = 10
	info_panel.add_theme_stylebox_override("panel", style)
	layer.add_child(info_panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 2)
	info_panel.add_child(vbox)

	var title := Label.new()
	title.text = "NUSANTARA RAIL SIM v0.2.1 (1067 mm)"
	title.add_theme_font_size_override("font_size", 14)
	title.add_theme_color_override("font_color", Color(0.75, 0.85, 0.98))
	vbox.add_child(title)

	lbl_speed = Label.new()
	lbl_speed.add_theme_font_size_override("font_size", 32)
	lbl_speed.add_theme_color_override("font_color", Color.WHITE)
	vbox.add_child(lbl_speed)

	lbl_notch = Label.new()
	lbl_notch.add_theme_font_size_override("font_size", 20)
	vbox.add_child(lbl_notch)

	lbl_dist = Label.new()
	lbl_dist.add_theme_font_size_override("font_size", 16)
	lbl_dist.add_theme_color_override("font_color", Color(0.86, 0.88, 0.90))
	vbox.add_child(lbl_dist)

	lbl_info = Label.new()
	lbl_info.text = "Drag: rotate cam | Key: W/S, N, C, R, ESC"
	lbl_info.add_theme_font_size_override("font_size", 12)
	lbl_info.add_theme_color_override("font_color", Color(0.68, 0.74, 0.80))
	vbox.add_child(lbl_info)

	var top_right := HBoxContainer.new()
	top_right.anchor_left = 1.0
	top_right.anchor_right = 1.0
	top_right.offset_left = -352
	top_right.offset_right = -18
	top_right.offset_top = 16
	top_right.offset_bottom = 70
	top_right.add_theme_constant_override("separation", 10)
	layer.add_child(top_right)

	var btn_menu := _make_button("MENU", Color(0.24, 0.28, 0.36))
	btn_menu.custom_minimum_size = Vector2(92, 52)
	btn_menu.pressed.connect(_back_to_menu)
	top_right.add_child(btn_menu)

	btn_cam_ref = _make_button("CAM: CHASE", Color(0.18, 0.36, 0.58))
	btn_cam_ref.custom_minimum_size = Vector2(138, 52)
	btn_cam_ref.pressed.connect(_cycle_camera)
	top_right.add_child(btn_cam_ref)

	var btn_reset := _make_button("RESET", Color(0.28, 0.30, 0.36))
	btn_reset.custom_minimum_size = Vector2(84, 52)
	btn_reset.pressed.connect(_reset_train)
	top_right.add_child(btn_reset)

	left_ctrl_ref = HBoxContainer.new()
	left_ctrl_ref.anchor_top = 1.0
	left_ctrl_ref.anchor_bottom = 1.0
	left_ctrl_ref.offset_left = 18
	left_ctrl_ref.offset_right = 270
	left_ctrl_ref.offset_top = -88
	left_ctrl_ref.offset_bottom = -18
	left_ctrl_ref.add_theme_constant_override("separation", 12)
	left_ctrl_ref.visible = opt_show_touch
	layer.add_child(left_ctrl_ref)

	var btn_p_up := _make_button("GAS +", Color(0.12, 0.52, 0.28))
	btn_p_up.custom_minimum_size = Vector2(118, 68)
	btn_p_up.pressed.connect(_gas_up)
	left_ctrl_ref.add_child(btn_p_up)

	var btn_n := _make_button("NETRAL", Color(0.32, 0.36, 0.42))
	btn_n.custom_minimum_size = Vector2(112, 68)
	btn_n.pressed.connect(_set_neutral)
	left_ctrl_ref.add_child(btn_n)

	right_ctrl_ref = HBoxContainer.new()
	right_ctrl_ref.anchor_left = 1.0
	right_ctrl_ref.anchor_right = 1.0
	right_ctrl_ref.anchor_top = 1.0
	right_ctrl_ref.anchor_bottom = 1.0
	right_ctrl_ref.offset_left = -270
	right_ctrl_ref.offset_right = -18
	right_ctrl_ref.offset_top = -88
	right_ctrl_ref.offset_bottom = -18
	right_ctrl_ref.add_theme_constant_override("separation", 12)
	right_ctrl_ref.visible = opt_show_touch
	layer.add_child(right_ctrl_ref)

	var btn_b_up := _make_button("REM -", Color(0.70, 0.38, 0.12))
	btn_b_up.custom_minimum_size = Vector2(118, 68)
	btn_b_up.pressed.connect(_brake_step)
	right_ctrl_ref.add_child(btn_b_up)

	var btn_eb := _make_button("EB", Color(0.72, 0.14, 0.16))
	btn_eb.custom_minimum_size = Vector2(112, 68)
	btn_eb.pressed.connect(_set_eb)
	right_ctrl_ref.add_child(btn_eb)


func _make_button(text: String, bg: Color) -> Button:
	var btn := Button.new()
	btn.text = text
	btn.add_theme_font_size_override("font_size", 18)
	btn.add_theme_color_override("font_color", Color.WHITE)
	var s := StyleBoxFlat.new()
	s.bg_color = Color(bg.r, bg.g, bg.b, 0.88)
	s.corner_radius_top_left = 12
	s.corner_radius_top_right = 12
	s.corner_radius_bottom_left = 12
	s.corner_radius_bottom_right = 12
	btn.add_theme_stylebox_override("normal", s)
	var s_press: StyleBoxFlat = s.duplicate() as StyleBoxFlat
	s_press.bg_color = bg.lightened(0.18)
	btn.add_theme_stylebox_override("pressed", s_press)
	btn.add_theme_stylebox_override("hover", s)
	return btn


func _back_to_menu() -> void:
	get_tree().change_scene_to_file("res://scenes/main_menu.tscn")


func _gas_up() -> void:
	_step_notch(1)


func _brake_step() -> void:
	_step_notch(-1)


func _set_neutral() -> void:
	notch = 0
	_update_hud()


func _set_eb() -> void:
	notch = -MAX_BRAKE_NOTCH
	_update_hud()


func _step_notch(delta: int) -> void:
	notch = clampi(notch + delta, -MAX_BRAKE_NOTCH, MAX_POWER_NOTCH)
	_update_hud()


func _cycle_camera() -> void:
	cam_mode = (cam_mode + 1) % CAM_NAMES.size()
	btn_cam_ref.text = "CAM: " + CAM_NAMES[cam_mode]
	_update_camera(1.0)


func _reset_train() -> void:
	train_z = START_Z
	speed_ms = 0.0
	notch = 0
	train_root.position.z = train_z
	_update_hud()


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		match event.keycode:
			KEY_W, KEY_UP:
				_step_notch(1)
			KEY_S, KEY_DOWN:
				_step_notch(-1)
			KEY_N:
				_set_neutral()
			KEY_SPACE:
				_set_eb()
			KEY_C:
				_cycle_camera()
			KEY_R:
				_reset_train()
	elif event is InputEventScreenTouch:
		is_dragging = event.pressed
	elif event is InputEventScreenDrag and cam_mode == 0:
		orbit_yaw -= event.relative.x * 0.005
		orbit_pitch = clampf(orbit_pitch + event.relative.y * 0.004, 0.06, 0.85)
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		is_dragging = event.pressed
	elif event is InputEventMouseMotion and is_dragging and cam_mode == 0:
		orbit_yaw -= event.relative.x * 0.005
		orbit_pitch = clampf(orbit_pitch + event.relative.y * 0.004, 0.06, 0.85)


func _physics_process(delta: float) -> void:
	var accel := 0.0
	if notch > 0:
		accel = (float(notch) / float(MAX_POWER_NOTCH)) * 0.95
	elif notch < 0:
		var b_ratio := float(-notch) / float(MAX_BRAKE_NOTCH)
		var decel := 1.45 if notch == -MAX_BRAKE_NOTCH else b_ratio * 1.15
		accel = -decel
	else:
		accel = -0.055 if speed_ms > 0.01 else 0.0

	speed_ms = clampf(speed_ms + accel * delta, 0.0, MAX_SPEED_MS)
	train_z += speed_ms * delta

	if train_z >= MAX_Z:
		train_z = MAX_Z
		speed_ms = 0.0
		notch = -MAX_BRAKE_NOTCH
	elif train_z < MIN_Z:
		train_z = MIN_Z
		speed_ms = 0.0

	train_root.position.z = train_z
	_update_camera(delta)
	_update_hud()


func _update_camera(delta: float) -> void:
	var target := Vector3(0.0, 2.2, train_z)
	var desired_pos := target

	match cam_mode:
		0:
			cam.fov = 62.0
			var dist := 18.5
			var horiz := cos(orbit_pitch) * dist
			desired_pos = Vector3(
				sin(orbit_yaw) * horiz,
				2.2 + sin(orbit_pitch) * dist,
				train_z - cos(orbit_yaw) * horiz
			)
			target = Vector3(0.0, 2.2, train_z + 2.5)
		1:
			cam.fov = clampf(opt_cabin_fov, 45.0, 90.0)
			desired_pos = Vector3(0.0, 2.72, train_z + 9.85)
			target = Vector3(0.0, 2.35, train_z + 32.0)
		2:
			cam.fov = 62.0
			desired_pos = Vector3(4.2, 1.05, train_z + 4.8)
			target = Vector3(0.0, 0.65, train_z + 6.9)
		3:
			cam.fov = 62.0
			desired_pos = Vector3(5.8, 3.3, train_z + 17.5)
			target = Vector3(0.0, 2.2, train_z + 2.0)

	if cam_mode == 1:
		cam.global_position = desired_pos
	else:
		var t := clampf(delta * 8.0, 0.0, 1.0)
		cam.global_position = cam.global_position.lerp(desired_pos, t)
	cam.look_at(target, Vector3.UP)


func _update_hud() -> void:
	var kmh := speed_ms * 3.6
	lbl_speed.text = "%5.1f km/h" % kmh
	if notch > 0:
		lbl_notch.text = "NOTCH: P%d" % notch
		lbl_notch.add_theme_color_override("font_color", Color(0.45, 0.95, 0.55))
	elif notch == 0:
		lbl_notch.text = "NOTCH: N"
		lbl_notch.add_theme_color_override("font_color", Color(0.92, 0.94, 0.96))
	elif notch == -MAX_BRAKE_NOTCH:
		lbl_notch.text = "NOTCH: EB"
		lbl_notch.add_theme_color_override("font_color", Color(1.0, 0.35, 0.35))
	else:
		lbl_notch.text = "NOTCH: B%d" % (-notch)
		lbl_notch.add_theme_color_override("font_color", Color(1.0, 0.72, 0.36))
	lbl_dist.text = "Jarak: %.1f / %.0f m" % [train_z - START_Z, MAX_Z - START_Z]
