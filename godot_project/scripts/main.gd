extends Node3D

const ObjLoader = preload("res://addons_bridge/obj_loader.gd")
const BveIO = preload("res://scripts/bve_io.gd")
const BveTrain = preload("res://scripts/bve_train_parser.gd")
const BveObj = preload("res://scripts/bve_object_loader.gd")
const BveRoute = preload("res://scripts/bve_route_parser.gd")

const DEMO_SEGMENTS: int = 16
const SEGMENT_LENGTH: float = 25.0
const CHUNK_SIZE: float = 100.0
const START_Z: float = 25.0
const CAM_NAMES: PackedStringArray = ["CAB", "CHASE", "BOGIE", "FRONT"]

const MAT_TEXTURES: Dictionary = {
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

const MAT_COLORS: Dictionary = {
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

var opt_route_path: String = ""
var opt_train_path: String = ""
var opt_view_distance: float = 600.0
var opt_cabin_fov: float = 65.0
var opt_show_touch: bool = true

var use_real_route: bool = false
var route_data: Dictionary = {}
var train_data: Dictionary = {}
var panel_data: Dictionary = {}
var track_frames: Array = []
var stations: Array = []
var route_chunks: Dictionary = {}
var world_root: Node3D
var train_root: Node3D
var cam: Camera3D

var hud_layer: CanvasLayer
var panel_root: Control
var panel_needles: Array = []
var panel_enabled: bool = true
var loading_overlay: PanelContainer
var loading_label: Label
var log_panel: PanelContainer
var log_label: Label
var lbl_title: Label
var lbl_speed: Label
var lbl_notch: Label
var lbl_pressure: Label
var lbl_station: Label
var lbl_dist: Label
var btn_cam_ref: Button
var btn_panel_ref: Button

var max_power: int = 4
var max_brake: int = 8
var max_speed_ms: float = 27.78
var min_s: float = 0.0
var max_s: float = 386.0
var cab_offset: Vector3 = Vector3(0.0, 2.72, 9.85)
var bc_kpa: float = 0.0
var mr_kpa: float = 840.0
var bp_kpa: float = 490.0

var notch: int = 0
var speed_ms: float = 0.0
var train_s: float = START_Z
var cam_mode: int = 1
var orbit_yaw: float = -0.45
var orbit_pitch: float = 0.22
var is_dragging: bool = false
var chunk_timer: float = 0.0
var is_ready_to_drive: bool = false
var log_lines: PackedStringArray = PackedStringArray()


func _ready() -> void:
	_read_app_settings()
	_setup_environment(Color(0.76, 0.84, 0.92), 0.0022)
	_setup_camera()
	_build_hud()
	_show_loading("Initializing Nusantara Rail Sim v0.3.0...")
	call_deferred("_boot_simulation")


func _read_app_settings() -> void:
	var s: Node = get_node_or_null("/root/AppSettings")
	if s == null:
		Engine.max_fps = 60
		return
	s.call("apply_settings")
	opt_route_path = str(s.get("selected_route"))
	opt_train_path = str(s.get("selected_train"))
	opt_view_distance = float(s.get("view_distance"))
	opt_cabin_fov = float(s.get("cabin_fov"))
	opt_show_touch = bool(s.get("show_touch_controls"))


func _boot_simulation() -> void:
	_log("Start v0.3.0 | route=" + (opt_route_path.get_file() if opt_route_path != "" else "DEMO"))
	_log("train=" + (opt_train_path.get_file() if opt_train_path != "" else "DEMO"))

	# 1. Load train.dat + panel2.cfg
	train_data = BveTrain.parse_train_dat(opt_train_path)
	if bool(train_data["ok"]):
		max_power = int(train_data["power_notches"])
		max_brake = int(train_data["brake_notches"])
		max_speed_ms = float(train_data["max_speed_ms"])
		cab_offset = train_data["cab_pos"] as Vector3
		mr_kpa = float(train_data["mr_max_kpa"]) * 0.96
		bp_kpa = float(train_data["bp_normal_kpa"])
		_log("train.dat OK: P%d/B%d %dcars" % [max_power, max_brake, int(train_data["num_cars"])])
		panel_data = BveTrain.parse_panel2(opt_train_path)
		if bool(panel_data["ok"]):
			_build_panel2_overlay()
			cam_mode = 0
			_log("panel2.cfg OK (%d needles)" % (panel_data["needles"] as Array).size())
		else:
			_log("panel2.cfg missing/unsupported")
	else:
		_log("Using built-in Demo KRL physics")

	await get_tree().process_frame

	# 2. Load real route or Demo track
	world_root = Node3D.new()
	world_root.name = "World"
	add_child(world_root)

	if opt_route_path != "" and FileAccess.file_exists(opt_route_path):
		_show_loading("Parsing route: " + opt_route_path.get_file() + " ...")
		await get_tree().process_frame
		route_data = BveRoute.parse_route(opt_route_path)
		if bool(route_data["ok"]):
			use_real_route = true
			track_frames = route_data["track_frames"] as Array
			stations = route_data["stations"] as Array
			max_s = maxf(100.0, float(route_data["max_pos"]))
			train_s = 0.0
			_apply_route_fog()
			_show_loading("Building route objects & chunks...")
			await get_tree().process_frame
			_build_real_route_world()
		else:
			var errs: Array = route_data["errors"] as Array
			_log("Route parse failed: " + (str(errs[0]) if not errs.is_empty() else "unknown"))
			_build_demo_world()
	else:
		_build_demo_world()

	_build_train()
	_update_train_transform()
	_update_chunk_visibility(true)
	btn_cam_ref.text = "CAM: " + CAM_NAMES[cam_mode]
	if lbl_title != null:
		lbl_title.text = "NRS v0.3.0 | " + (opt_route_path.get_file() if use_real_route else "DEMO TRACK")
	_hide_loading()
	is_ready_to_drive = true
	_update_camera(1.0)
	_update_hud()
	_refresh_log_text()


func _setup_environment(fog_col: Color, fog_den: float) -> void:
	var env: Environment = Environment.new()
	env.background_mode = Environment.BG_SKY
	var sky_mat: ProceduralSkyMaterial = ProceduralSkyMaterial.new()
	sky_mat.sky_top_color = Color(0.32, 0.56, 0.86)
	sky_mat.sky_horizon_color = Color(0.78, 0.86, 0.94)
	sky_mat.ground_bottom_color = Color(0.24, 0.30, 0.22)
	sky_mat.ground_horizon_color = Color(0.62, 0.68, 0.58)
	var sky: Sky = Sky.new()
	sky.sky_material = sky_mat
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.86, 0.88, 0.92)
	env.ambient_light_energy = 0.60
	env.fog_enabled = true
	env.fog_light_color = fog_col
	env.fog_density = fog_den

	var world_env: WorldEnvironment = WorldEnvironment.new()
	world_env.name = "WorldEnv"
	world_env.environment = env
	add_child(world_env)

	var sun: DirectionalLight3D = DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-42.0, 35.0, 0.0)
	sun.light_color = Color(1.0, 0.96, 0.88)
	sun.light_energy = 1.15
	sun.shadow_enabled = false
	add_child(sun)


func _apply_route_fog() -> void:
	var we: WorldEnvironment = get_node_or_null("WorldEnv") as WorldEnvironment
	if we == null or we.environment == null:
		return
	var fg: Dictionary = route_data["fog"] as Dictionary
	we.environment.fog_light_color = fg["color"] as Color
	var f_end: float = maxf(250.0, float(fg["end"]))
	we.environment.fog_density = clampf(2.4 / f_end, 0.0008, 0.006)


func _get_chunk(s_pos: float) -> Node3D:
	var cid: int = int(floor(s_pos / CHUNK_SIZE))
	if route_chunks.has(cid):
		return route_chunks[cid] as Node3D
	var n: Node3D = Node3D.new()
	n.name = "Chunk_%d" % cid
	world_root.add_child(n)
	route_chunks[cid] = n
	return n


func _build_real_route_world() -> void:
	var obj_root: String = str(route_data["object_root"])
	var structs: Dictionary = route_data["structures"] as Dictionary
	var rail_dict: Dictionary = structs["rail"] as Dictionary
	var free_dict: Dictionary = structs["freeobj"] as Dictionary
	var pole_dict: Dictionary = structs["pole"] as Dictionary
	var walll_dict: Dictionary = structs["walll"] as Dictionary
	var wallr_dict: Dictionary = structs["wallr"] as Dictionary
	var formr_dict: Dictionary = structs["formr"] as Dictionary
	var forml_dict: Dictionary = structs["forml"] as Dictionary
	var rail_events: Array = route_data["rail_events"] as Array
	var freeobjs: Array = route_data["freeobjs"] as Array
	var poles: Array = route_data["poles"] as Array
	var walls: Array = route_data["walls"] as Array
	var forms: Array = route_data["forms"] as Array

	# Large ground plane so terrain never looks void
	var ground: MeshInstance3D = MeshInstance3D.new()
	var plane: PlaneMesh = PlaneMesh.new()
	plane.size = Vector2(max_s * 1.5 + 1000.0, max_s * 1.5 + 1000.0)
	var g_mat: StandardMaterial3D = StandardMaterial3D.new()
	g_mat.albedo_color = Color(0.28, 0.36, 0.24)
	g_mat.roughness = 0.96
	plane.material = g_mat
	ground.mesh = plane
	ground.position = Vector3(0.0, -0.55, max_s * 0.5)
	world_root.add_child(ground)

	# Track fallback mesh (demo track_25m.obj) if Structure.Rail is missing
	var fallback_rail: Mesh = ObjLoader.load_mesh("res://assets/models/track_25m.obj", MAT_TEXTURES, MAT_COLORS)
	var loaded_objs: int = 0
	var missing_objs: int = 0
	var missing_samples: PackedStringArray = PackedStringArray()

	# Determine rail 0 type across segments
	rail_events.sort_custom(_sort_ev_s)
	var cur_rail0_type: int = 0
	var re_idx: int = 0
	var seg_step: float = 25.0
	var n_segs: int = int(ceil(max_s / seg_step))
	for i in range(n_segs):
		var s_pos: float = float(i) * seg_step
		while re_idx < rail_events.size() and float((rail_events[re_idx] as Dictionary)["s"]) <= s_pos:
			var ev: Dictionary = rail_events[re_idx] as Dictionary
			if int(ev["rail"]) == 0 and ev.has("type"):
				cur_rail0_type = int(ev["type"])
			re_idx += 1
		var m: Mesh = fallback_rail
		if rail_dict.has(cur_rail0_type):
			var rel_r: String = str(rail_dict[cur_rail0_type])
			var abs_r: String = BveIO.resolve_ci(obj_root, rel_r)
			var rm: ArrayMesh = BveObj.load_object(abs_r)
			if rm != null:
				m = rm
				loaded_objs += 1
			else:
				missing_objs += 1
				if missing_samples.size() < 5:
					missing_samples.append("Rail(%d): %s" % [cur_rail0_type, rel_r])
		if m != null:
			var fr: Dictionary = BveRoute.sample_frame(track_frames, s_pos)
			var mi: MeshInstance3D = MeshInstance3D.new()
			mi.mesh = m
			mi.transform = Transform3D(fr["basis"] as Basis, fr["pos"] as Vector3)
			_get_chunk(s_pos).add_child(mi)

	# Free objects (buildings, trees, signals, bridges, platforms)
	var max_free: int = mini(freeobjs.size(), 3000)
	for fi in range(max_free):
		var fo: Dictionary = freeobjs[fi] as Dictionary
		var o_idx: int = int(fo["idx"])
		if not free_dict.has(o_idx):
			continue
		var rel_f: String = str(free_dict[o_idx])
		var abs_f: String = BveIO.resolve_ci(obj_root, rel_f)
		var fm: ArrayMesh = BveObj.load_object(abs_f)
		if fm == null:
			missing_objs += 1
			if missing_samples.size() < 5:
				missing_samples.append("FreeObj(%d): %s" % [o_idx, rel_f])
			continue
		loaded_objs += 1
		var fs: float = float(fo["s"])
		var ffr: Dictionary = BveRoute.sample_frame(track_frames, fs)
		var f_basis: Basis = ffr["basis"] as Basis
		var off: Vector3 = (ffr["right"] as Vector3) * float(fo["dx"]) + (ffr["up"] as Vector3) * float(fo["dy"])
		var yaw_r: float = deg_to_rad(-float(fo["yaw"]))
		var pitch_r: float = deg_to_rad(float(fo["pitch"]))
		var roll_r: float = deg_to_rad(-float(fo["roll"]))
		var obj_basis: Basis = f_basis * Basis.from_euler(Vector3(pitch_r, yaw_r, roll_r))
		var fmi: MeshInstance3D = MeshInstance3D.new()
		fmi.mesh = fm
		fmi.transform = Transform3D(obj_basis, (ffr["pos"] as Vector3) + off)
		_get_chunk(fs).add_child(fmi)

	# Simple walls (rail 0)
	walls.sort_custom(_sort_ev_s)
	var wall_on: bool = false
	var wall_dir: int = 0
	var wall_idx_num: int = 0
	var wi: int = 0
	for s_i in range(n_segs):
		var ws: float = float(s_i) * seg_step
		while wi < walls.size() and float((walls[wi] as Dictionary)["s"]) <= ws:
			var wev: Dictionary = walls[wi] as Dictionary
			if int(wev["rail"]) == 0:
				if bool(wev.get("end", false)):
					wall_on = false
				else:
					wall_on = true
					wall_dir = int(wev["dir"])
					wall_idx_num = int(wev["idx"])
			wi += 1
		if wall_on:
			var w_fr: Dictionary = BveRoute.sample_frame(track_frames, ws)
			if wall_dir <= 0 and walll_dict.has(wall_idx_num):
				_spawn_struct_at(obj_root, str(walll_dict[wall_idx_num]), w_fr, ws)
			if wall_dir >= 0 and wallr_dict.has(wall_idx_num):
				_spawn_struct_at(obj_root, str(wallr_dict[wall_idx_num]), w_fr, ws)

	# Simple platforms (Form)
	forms.sort_custom(_sort_ev_s)
	for fm_ev_raw in forms:
		var fm_ev: Dictionary = fm_ev_raw as Dictionary
		if int(fm_ev["rail"]) != 0:
			continue
		var fm_s: float = float(fm_ev["s"])
		var fm_fr: Dictionary = BveRoute.sample_frame(track_frames, fm_s)
		var fm_d: int = int(fm_ev["dir"])
		var fm_id: int = int(fm_ev["form_idx"])
		if fm_d <= 0 and forml_dict.has(fm_id):
			_spawn_struct_at(obj_root, str(forml_dict[fm_id]), fm_fr, fm_s)
		if fm_d >= 0 and formr_dict.has(fm_id):
			_spawn_struct_at(obj_root, str(formr_dict[fm_id]), fm_fr, fm_s)

	# Simple catenary poles
	poles.sort_custom(_sort_ev_s)
	var pole_on: bool = false
	var pole_int: float = 25.0
	var pole_idx_num: int = 0
	var pi_idx: int = 0
	var next_pole_s: float = 0.0
	var p_s: float = 0.0
	while p_s < max_s:
		while pi_idx < poles.size() and float((poles[pi_idx] as Dictionary)["s"]) <= p_s:
			var pev: Dictionary = poles[pi_idx] as Dictionary
			if int(pev["rail"]) == 0:
				if bool(pev.get("end", false)):
					pole_on = false
				else:
					pole_on = true
					pole_int = maxf(10.0, float(pev["interval"]))
					pole_idx_num = int(pev["idx"])
					next_pole_s = p_s
			pi_idx += 1
		if pole_on and p_s >= next_pole_s and pole_dict.has(pole_idx_num):
			var p_fr: Dictionary = BveRoute.sample_frame(track_frames, p_s)
			_spawn_struct_at(obj_root, str(pole_dict[pole_idx_num]), p_fr, p_s)
			next_pole_s = p_s + pole_int
		p_s += 25.0

	_log("Route OK: %.2f km | %d sta | %d chunks" % [max_s * 0.001, stations.size(), route_chunks.size()])
	_log("Meshes loaded=%d missing=%d" % [loaded_objs, missing_objs])
	for ms in missing_samples:
		_log("MISS " + ms)


func _spawn_struct_at(obj_root: String, rel_path: String, fr: Dictionary, s_pos: float) -> void:
	var abs_p: String = BveIO.resolve_ci(obj_root, rel_path)
	var m: ArrayMesh = BveObj.load_object(abs_p)
	if m == null:
		return
	var mi: MeshInstance3D = MeshInstance3D.new()
	mi.mesh = m
	mi.transform = Transform3D(fr["basis"] as Basis, fr["pos"] as Vector3)
	_get_chunk(s_pos).add_child(mi)


func _build_demo_world() -> void:
	use_real_route = false
	min_s = 12.0
	max_s = 386.0
	train_s = START_Z
	track_frames = []
	stations = [{"s": 365.0, "name": "Demo End Stop"}]

	var ground: MeshInstance3D = MeshInstance3D.new()
	var plane: PlaneMesh = PlaneMesh.new()
	plane.size = Vector2(220.0, 520.0)
	var g_mat: StandardMaterial3D = StandardMaterial3D.new()
	g_mat.albedo_color = Color(0.27, 0.38, 0.23)
	g_mat.roughness = 0.95
	plane.material = g_mat
	ground.mesh = plane
	ground.position = Vector3(0.0, -0.50, DEMO_SEGMENTS * SEGMENT_LENGTH * 0.5)
	world_root.add_child(ground)

	var track_mesh: Mesh = ObjLoader.load_mesh("res://assets/models/track_25m.obj", MAT_TEXTURES, MAT_COLORS)
	var pole_mesh: Mesh = ObjLoader.load_mesh("res://assets/models/catenary_pole.obj", MAT_TEXTURES, MAT_COLORS)

	for i in range(DEMO_SEGMENTS):
		var seg: MeshInstance3D = MeshInstance3D.new()
		seg.mesh = track_mesh
		seg.position = Vector3(0.0, 0.0, float(i) * SEGMENT_LENGTH)
		world_root.add_child(seg)

		var pole: MeshInstance3D = MeshInstance3D.new()
		pole.mesh = pole_mesh
		pole.position = Vector3(0.0, 0.0, float(i) * SEGMENT_LENGTH)
		world_root.add_child(pole)

	var last_pole: MeshInstance3D = MeshInstance3D.new()
	last_pole.mesh = pole_mesh
	last_pole.position = Vector3(0.0, 0.0, float(DEMO_SEGMENTS) * SEGMENT_LENGTH)
	world_root.add_child(last_pole)

	var wire: MeshInstance3D = MeshInstance3D.new()
	var wire_box: BoxMesh = BoxMesh.new()
	wire_box.size = Vector3(0.04, 0.04, float(DEMO_SEGMENTS) * SEGMENT_LENGTH)
	var w_mat: StandardMaterial3D = StandardMaterial3D.new()
	w_mat.albedo_color = Color(0.16, 0.16, 0.18)
	wire_box.material = w_mat
	wire.mesh = wire_box
	wire.position = Vector3(0.0, 4.92, float(DEMO_SEGMENTS) * SEGMENT_LENGTH * 0.5)
	world_root.add_child(wire)

	var buf: MeshInstance3D = MeshInstance3D.new()
	var buf_box: BoxMesh = BoxMesh.new()
	buf_box.size = Vector3(2.4, 0.9, 0.4)
	var b_mat: StandardMaterial3D = StandardMaterial3D.new()
	b_mat.albedo_color = Color(0.76, 0.16, 0.16)
	buf_box.material = b_mat
	buf.mesh = buf_box
	buf.position = Vector3(0.0, 0.45, float(DEMO_SEGMENTS) * SEGMENT_LENGTH - 0.3)
	world_root.add_child(buf)


func _build_train() -> void:
	train_root = Node3D.new()
	train_root.name = "KRL_Unit"
	add_child(train_root)

	var car_mesh: Mesh = ObjLoader.load_mesh("res://assets/models/krl_carbody.obj", MAT_TEXTURES, MAT_COLORS)
	var bogie_mesh: Mesh = ObjLoader.load_mesh("res://assets/models/bogie_basic.obj", MAT_TEXTURES, MAT_COLORS)

	var body: MeshInstance3D = MeshInstance3D.new()
	body.name = "Carbody"
	body.mesh = car_mesh
	train_root.add_child(body)

	var bogie_front: MeshInstance3D = MeshInstance3D.new()
	bogie_front.name = "BogieFront"
	bogie_front.mesh = bogie_mesh
	bogie_front.position = Vector3(0.0, 0.0, 6.9)
	train_root.add_child(bogie_front)

	var bogie_rear: MeshInstance3D = MeshInstance3D.new()
	bogie_rear.name = "BogieRear"
	bogie_rear.mesh = bogie_mesh
	bogie_rear.position = Vector3(0.0, 0.0, -6.9)
	train_root.add_child(bogie_rear)


func _setup_camera() -> void:
	cam = Camera3D.new()
	cam.fov = 62.0
	cam.near = 0.2
	cam.far = clampf(opt_view_distance, 250.0, 2200.0)
	add_child(cam)
	cam.make_current()


func _build_panel2_overlay() -> void:
	var day_path: String = str(panel_data["day_image"])
	var tc: Color = panel_data["transparent_color"] as Color
	var img: Image = BveIO.load_image_with_key(day_path, true, tc, 1280)
	if img == null:
		return
	var tex: ImageTexture = ImageTexture.create_from_image(img)
	var tex_w: float = float(img.get_width())
	var tex_h: float = float(img.get_height())
	var vp_size: Vector2 = get_viewport().get_visible_rect().size
	if vp_size.x < 10.0 or vp_size.y < 10.0:
		vp_size = Vector2(1280.0, 720.0)

	panel_root = Control.new()
	panel_root.name = "Panel2Overlay"
	panel_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel_root.anchor_left = 0.0
	panel_root.anchor_top = 0.0
	panel_root.anchor_right = 1.0
	panel_root.anchor_bottom = 1.0
	hud_layer.add_child(panel_root)
	hud_layer.move_child(panel_root, 0)

	# Fit bottom-aligned maintaining aspect ratio relative to panel width
	var draw_w: float = vp_size.x
	var scale_f: float = draw_w / maxf(1.0, float(panel_data["resolution"]))
	var draw_h: float = tex_h * (draw_w / maxf(1.0, tex_w))
	var panel_left: float = (vp_size.x - draw_w) * 0.5
	var panel_top: float = vp_size.y - draw_h

	var bg: TextureRect = TextureRect.new()
	bg.texture = tex
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bg.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	bg.position = Vector2(panel_left, panel_top)
	bg.size = Vector2(draw_w, draw_h)
	panel_root.add_child(bg)

	var src_to_draw_x: float = draw_w / maxf(1.0, tex_w)
	var src_to_draw_y: float = draw_h / maxf(1.0, tex_h)
	var needles: Array = panel_data["needles"] as Array
	for n_raw in needles:
		var nd: Dictionary = n_raw as Dictionary
		var n_img_path: String = str(nd["day_image"])
		if n_img_path == "":
			continue
		var n_img: Image = BveIO.load_image_with_key(n_img_path, true, nd["transparent_color"] as Color, 512)
		if n_img == null:
			continue
		var n_tex: ImageTexture = ImageTexture.create_from_image(n_img)
		var nw: float = float(n_img.get_width()) * scale_f
		var nh: float = float(n_img.get_height()) * scale_f
		var loc: Vector2 = nd["location"] as Vector2
		var orig: Vector2 = nd["origin"] as Vector2
		var piv: Vector2 = Vector2(nw * 0.5, nh * 0.5)
		if bool(nd["has_origin"]):
			piv = Vector2(orig.x * scale_f, orig.y * scale_f)
		var tr: TextureRect = TextureRect.new()
		tr.texture = n_tex
		tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
		tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		tr.size = Vector2(nw, nh)
		tr.pivot_offset = piv
		var cx: float = panel_left + loc.x * src_to_draw_x
		var cy: float = panel_top + loc.y * src_to_draw_y
		tr.position = Vector2(cx - piv.x, cy - piv.y)
		panel_root.add_child(tr)
		panel_needles.append({"node": tr, "data": nd})


func _build_hud() -> void:
	hud_layer = CanvasLayer.new()
	add_child(hud_layer)

	var info_panel: PanelContainer = PanelContainer.new()
	info_panel.position = Vector2(18.0, 14.0)
	var style: StyleBoxFlat = StyleBoxFlat.new()
	style.bg_color = Color(0.08, 0.11, 0.16, 0.78)
	style.corner_radius_top_left = 10
	style.corner_radius_top_right = 10
	style.corner_radius_bottom_left = 10
	style.corner_radius_bottom_right = 10
	style.content_margin_left = 14.0
	style.content_margin_right = 14.0
	style.content_margin_top = 8.0
	style.content_margin_bottom = 8.0
	info_panel.add_theme_stylebox_override("panel", style)
	hud_layer.add_child(info_panel)

	var vbox: VBoxContainer = VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 2)
	info_panel.add_child(vbox)

	lbl_title = Label.new()
	lbl_title.text = "NRS v0.3.0"
	lbl_title.add_theme_font_size_override("font_size", 13)
	lbl_title.add_theme_color_override("font_color", Color(0.75, 0.85, 0.98))
	vbox.add_child(lbl_title)

	lbl_speed = Label.new()
	lbl_speed.add_theme_font_size_override("font_size", 30)
	lbl_speed.add_theme_color_override("font_color", Color.WHITE)
	vbox.add_child(lbl_speed)

	lbl_notch = Label.new()
	lbl_notch.add_theme_font_size_override("font_size", 18)
	vbox.add_child(lbl_notch)

	lbl_pressure = Label.new()
	lbl_pressure.add_theme_font_size_override("font_size", 12)
	lbl_pressure.add_theme_color_override("font_color", Color(0.78, 0.88, 0.98))
	vbox.add_child(lbl_pressure)

	lbl_station = Label.new()
	lbl_station.add_theme_font_size_override("font_size", 13)
	lbl_station.add_theme_color_override("font_color", Color(1.0, 0.90, 0.55))
	vbox.add_child(lbl_station)

	lbl_dist = Label.new()
	lbl_dist.add_theme_font_size_override("font_size", 13)
	lbl_dist.add_theme_color_override("font_color", Color(0.86, 0.88, 0.90))
	vbox.add_child(lbl_dist)

	# Top right buttons
	var top_right: HBoxContainer = HBoxContainer.new()
	top_right.anchor_left = 1.0
	top_right.anchor_right = 1.0
	top_right.offset_left = -520.0
	top_right.offset_right = -18.0
	top_right.offset_top = 14.0
	top_right.offset_bottom = 66.0
	top_right.alignment = BoxContainer.ALIGNMENT_END
	top_right.add_theme_constant_override("separation", 8)
	hud_layer.add_child(top_right)

	var btn_log: Button = _make_button("LOG", Color(0.28, 0.30, 0.38))
	btn_log.custom_minimum_size = Vector2(68.0, 48.0)
	btn_log.pressed.connect(_toggle_log)
	top_right.add_child(btn_log)

	btn_panel_ref = _make_button("PANEL", Color(0.24, 0.34, 0.48))
	btn_panel_ref.custom_minimum_size = Vector2(82.0, 48.0)
	btn_panel_ref.pressed.connect(_toggle_panel)
	top_right.add_child(btn_panel_ref)

	var btn_menu: Button = _make_button("MENU", Color(0.24, 0.28, 0.36))
	btn_menu.custom_minimum_size = Vector2(82.0, 48.0)
	btn_menu.pressed.connect(_back_to_menu)
	top_right.add_child(btn_menu)

	btn_cam_ref = _make_button("CAM: CHASE", Color(0.18, 0.36, 0.58))
	btn_cam_ref.custom_minimum_size = Vector2(130.0, 48.0)
	btn_cam_ref.pressed.connect(_cycle_camera)
	top_right.add_child(btn_cam_ref)

	var btn_reset: Button = _make_button("RESET", Color(0.32, 0.34, 0.40))
	btn_reset.custom_minimum_size = Vector2(80.0, 48.0)
	btn_reset.pressed.connect(_reset_train)
	top_right.add_child(btn_reset)

	# Left touch controls
	var left_ctrl: HBoxContainer = HBoxContainer.new()
	left_ctrl.anchor_top = 1.0
	left_ctrl.anchor_bottom = 1.0
	left_ctrl.offset_left = 18.0
	left_ctrl.offset_right = 270.0
	left_ctrl.offset_top = -84.0
	left_ctrl.offset_bottom = -16.0
	left_ctrl.add_theme_constant_override("separation", 10)
	left_ctrl.visible = opt_show_touch
	hud_layer.add_child(left_ctrl)

	var btn_p_up: Button = _make_button("GAS +", Color(0.12, 0.52, 0.28))
	btn_p_up.custom_minimum_size = Vector2(118.0, 66.0)
	btn_p_up.pressed.connect(_gas_up)
	left_ctrl.add_child(btn_p_up)

	var btn_n: Button = _make_button("NETRAL", Color(0.32, 0.36, 0.42))
	btn_n.custom_minimum_size = Vector2(112.0, 66.0)
	btn_n.pressed.connect(_set_neutral)
	left_ctrl.add_child(btn_n)

	# Right touch controls
	var right_ctrl: HBoxContainer = HBoxContainer.new()
	right_ctrl.anchor_left = 1.0
	right_ctrl.anchor_right = 1.0
	right_ctrl.anchor_top = 1.0
	right_ctrl.anchor_bottom = 1.0
	right_ctrl.offset_left = -266.0
	right_ctrl.offset_right = -18.0
	right_ctrl.offset_top = -84.0
	right_ctrl.offset_bottom = -16.0
	right_ctrl.add_theme_constant_override("separation", 10)
	right_ctrl.visible = opt_show_touch
	hud_layer.add_child(right_ctrl)

	var btn_b_up: Button = _make_button("REM -", Color(0.70, 0.38, 0.12))
	btn_b_up.custom_minimum_size = Vector2(118.0, 66.0)
	btn_b_up.pressed.connect(_brake_step)
	right_ctrl.add_child(btn_b_up)

	var btn_eb: Button = _make_button("EB", Color(0.72, 0.14, 0.16))
	btn_eb.custom_minimum_size = Vector2(112.0, 66.0)
	btn_eb.pressed.connect(_set_eb)
	right_ctrl.add_child(btn_eb)

	# Log drawer
	log_panel = PanelContainer.new()
	log_panel.anchor_left = 1.0
	log_panel.anchor_right = 1.0
	log_panel.offset_left = -460.0
	log_panel.offset_right = -18.0
	log_panel.offset_top = 74.0
	log_panel.offset_bottom = 290.0
	log_panel.visible = false
	var ls: StyleBoxFlat = style.duplicate() as StyleBoxFlat
	ls.bg_color = Color(0.05, 0.07, 0.10, 0.90)
	log_panel.add_theme_stylebox_override("panel", ls)
	hud_layer.add_child(log_panel)

	log_label = Label.new()
	log_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	log_label.add_theme_font_size_override("font_size", 11)
	log_label.add_theme_color_override("font_color", Color(0.84, 0.92, 0.84))
	log_panel.add_child(log_label)

	# Loading overlay
	loading_overlay = PanelContainer.new()
	loading_overlay.anchor_left = 0.0
	loading_overlay.anchor_top = 0.0
	loading_overlay.anchor_right = 1.0
	loading_overlay.anchor_bottom = 1.0
	var ov_s: StyleBoxFlat = StyleBoxFlat.new()
	ov_s.bg_color = Color(0.08, 0.10, 0.14, 0.92)
	loading_overlay.add_theme_stylebox_override("panel", ov_s)
	hud_layer.add_child(loading_overlay)

	loading_label = Label.new()
	loading_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	loading_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	loading_label.add_theme_font_size_override("font_size", 22)
	loading_label.text = "Loading..."
	loading_overlay.add_child(loading_label)


func _show_loading(msg: String) -> void:
	if loading_overlay != null:
		loading_overlay.visible = true
	if loading_label != null:
		loading_label.text = msg


func _hide_loading() -> void:
	if loading_overlay != null:
		loading_overlay.visible = false


func _log(msg: String) -> void:
	log_lines.append(msg)
	if log_lines.size() > 14:
		log_lines.remove_at(0)
	_refresh_log_text()


func _refresh_log_text() -> void:
	if log_label != null:
		log_label.text = "\n".join(log_lines)


func _toggle_log() -> void:
	if log_panel != null:
		log_panel.visible = not log_panel.visible


func _toggle_panel() -> void:
	panel_enabled = not panel_enabled
	_update_panel_visibility()


func _update_panel_visibility() -> void:
	if panel_root != null:
		panel_root.visible = panel_enabled and (cam_mode == 0)


func _make_button(text: String, bg: Color) -> Button:
	var btn: Button = Button.new()
	btn.text = text
	btn.add_theme_font_size_override("font_size", 16)
	btn.add_theme_color_override("font_color", Color.WHITE)
	var s: StyleBoxFlat = StyleBoxFlat.new()
	s.bg_color = Color(bg.r, bg.g, bg.b, 0.88)
	s.corner_radius_top_left = 10
	s.corner_radius_top_right = 10
	s.corner_radius_bottom_left = 10
	s.corner_radius_bottom_right = 10
	btn.add_theme_stylebox_override("normal", s)
	var s_press: StyleBoxFlat = s.duplicate() as StyleBoxFlat
	s_press.bg_color = bg.lightened(0.18)
	btn.add_theme_stylebox_override("pressed", s_press)
	btn.add_theme_stylebox_override("hover", s)
	return btn


func _back_to_menu() -> void:
	BveObj.clear_caches()
	BveIO.clear_caches()
	get_tree().change_scene_to_file("res://scenes/main_menu.tscn")


func _gas_up() -> void:
	_step_notch(1)


func _brake_step() -> void:
	_step_notch(-1)


func _set_neutral() -> void:
	notch = 0
	_update_hud()


func _set_eb() -> void:
	notch = -max_brake
	_update_hud()


func _step_notch(delta: int) -> void:
	notch = clampi(notch + delta, -max_brake, max_power)
	_update_hud()


func _cycle_camera() -> void:
	cam_mode = (cam_mode + 1) % CAM_NAMES.size()
	btn_cam_ref.text = "CAM: " + CAM_NAMES[cam_mode]
	_update_panel_visibility()
	_update_camera(1.0)


func _set_camera(m: int) -> void:
	cam_mode = clampi(m, 0, CAM_NAMES.size() - 1)
	btn_cam_ref.text = "CAM: " + CAM_NAMES[cam_mode]
	_update_panel_visibility()
	_update_camera(1.0)


func _reset_train() -> void:
	train_s = 0.0 if use_real_route else START_Z
	speed_ms = 0.0
	notch = 0
	_update_train_transform()
	_update_chunk_visibility(true)
	_update_hud()


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey:
		var kev: InputEventKey = event as InputEventKey
		if kev.pressed and not kev.echo:
			match kev.keycode:
				KEY_W, KEY_UP, KEY_Z:
					_step_notch(1)
				KEY_S, KEY_DOWN, KEY_Q:
					_step_notch(-1)
				KEY_N, KEY_A:
					_set_neutral()
				KEY_SPACE, KEY_SLASH:
					_set_eb()
				KEY_C:
					_cycle_camera()
				KEY_F1:
					_set_camera(0)
				KEY_F2:
					_set_camera(1)
				KEY_F3:
					_set_camera(2)
				KEY_F4:
					_set_camera(3)
				KEY_R:
					_reset_train()
	elif event is InputEventScreenTouch:
		is_dragging = (event as InputEventScreenTouch).pressed
	elif event is InputEventScreenDrag and cam_mode == 1:
		var drag: InputEventScreenDrag = event as InputEventScreenDrag
		orbit_yaw -= drag.relative.x * 0.005
		orbit_pitch = clampf(orbit_pitch + drag.relative.y * 0.004, 0.06, 0.85)
	elif event is InputEventMouseButton:
		var mb: InputEventMouseButton = event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT:
			is_dragging = mb.pressed
	elif event is InputEventMouseMotion and is_dragging and cam_mode == 1:
		var mm: InputEventMouseMotion = event as InputEventMouseMotion
		orbit_yaw -= mm.relative.x * 0.005
		orbit_pitch = clampf(orbit_pitch + mm.relative.y * 0.004, 0.06, 0.85)


func _physics_process(delta: float) -> void:
	if not is_ready_to_drive:
		return
	var accel: float = 0.0
	var slope_pitch: float = 0.0
	if use_real_route and not track_frames.is_empty():
		var fr: Dictionary = BveRoute.sample_frame(track_frames, train_s)
		slope_pitch = float(fr["pitch"])

	if notch > 0:
		if bool(train_data.get("ok", false)):
			accel = BveTrain.compute_power_accel(train_data, notch, speed_ms)
		else:
			accel = (float(notch) / float(max_power)) * 0.95
	elif notch < 0:
		var b_ratio: float = float(-notch) / float(max_brake)
		var dec_srv: float = float(train_data.get("decel_service", 1.10))
		var dec_eb: float = float(train_data.get("decel_eb", 1.45))
		accel = -(dec_eb if notch == -max_brake else (b_ratio * dec_srv))

	# Slope gravity + gentle rolling/aero drag
	var drag_c: float = float(train_data.get("drag_coeff", 0.0005))
	var resist: float = 0.03 + speed_ms * speed_ms * drag_c
	var grav: float = -9.81 * slope_pitch
	if speed_ms <= 0.01 and notch <= 0:
		accel = 0.0
	else:
		accel += grav - resist

	speed_ms = clampf(speed_ms + accel * delta, 0.0, max_speed_ms)
	train_s += speed_ms * delta
	if train_s >= max_s:
		train_s = max_s
		speed_ms = 0.0
		notch = -max_brake
	elif train_s < min_s:
		train_s = min_s
		speed_ms = 0.0

	# Simulated air brake pressures
	var bc_target: float = 0.0
	var bp_normal: float = float(train_data.get("bp_normal_kpa", 490.0))
	var bc_srv: float = float(train_data.get("bc_service_kpa", 392.0))
	var bc_eb: float = float(train_data.get("bc_eb_kpa", 440.0))
	if notch == -max_brake:
		bc_target = bc_eb
	elif notch < 0:
		bc_target = bc_srv * (float(-notch) / float(max_brake))
	bc_kpa = lerpf(bc_kpa, bc_target, clampf(delta * 4.0, 0.0, 1.0))
	var mr_max: float = float(train_data.get("mr_max_kpa", 882.0))
	var mr_min: float = float(train_data.get("mr_min_kpa", 784.0))
	mr_kpa = clampf(mr_kpa + (delta * 8.0 if bc_target < 10.0 else -delta * 2.5), mr_min, mr_max)
	bp_kpa = clampf(bp_normal - (bc_kpa * 0.38), 0.0, bp_normal)

	_update_train_transform()
	_update_camera(delta)
	_update_panel_needles()
	_update_hud()

	chunk_timer += delta
	if chunk_timer >= 0.35:
		chunk_timer = 0.0
		_update_chunk_visibility(false)


func _update_train_transform() -> void:
	if train_root == null:
		return
	if use_real_route and not track_frames.is_empty():
		var fr: Dictionary = BveRoute.sample_frame(track_frames, train_s)
		train_root.transform = Transform3D(fr["basis"] as Basis, fr["pos"] as Vector3)
	else:
		train_root.position = Vector3(0.0, 0.0, train_s)
		train_root.rotation = Vector3.ZERO


func _update_chunk_visibility(force_all: bool) -> void:
	if not use_real_route or route_chunks.is_empty():
		return
	var max_dist: float = opt_view_distance + 150.0
	for cid_raw in route_chunks.keys():
		var cid: int = int(cid_raw)
		var chunk_center_s: float = (float(cid) + 0.5) * CHUNK_SIZE
		var vis: bool = absf(chunk_center_s - train_s) <= max_dist
		var cn: Node3D = route_chunks[cid] as Node3D
		if force_all or cn.visible != vis:
			cn.visible = vis


func _update_camera(delta: float) -> void:
	if cam == null or train_root == null:
		return
	var xf: Transform3D = train_root.transform
	var up_v: Vector3 = xf.basis.y.normalized()
	var fwd_v: Vector3 = xf.basis.z.normalized()
	var right_v: Vector3 = xf.basis.x.normalized()
	var base_pos: Vector3 = xf.origin

	var desired_pos: Vector3 = base_pos
	var target: Vector3 = base_pos + up_v * 2.2

	match cam_mode:
		0:
			cam.fov = clampf(opt_cabin_fov, 45.0, 90.0)
			desired_pos = base_pos + right_v * cab_offset.x + up_v * cab_offset.y + fwd_v * cab_offset.z
			target = desired_pos + fwd_v * 35.0 - up_v * 0.35
		1:
			cam.fov = 62.0
			var dist: float = 18.5
			var horiz: float = cos(orbit_pitch) * dist
			var local_off: Vector3 = Vector3(sin(orbit_yaw) * horiz, 2.2 + sin(orbit_pitch) * dist, -cos(orbit_yaw) * horiz)
			desired_pos = base_pos + right_v * (-local_off.x) + up_v * local_off.y + fwd_v * local_off.z
			target = base_pos + up_v * 2.2 + fwd_v * 2.5
		2:
			cam.fov = 62.0
			desired_pos = base_pos + right_v * (-4.2) + up_v * 1.05 + fwd_v * 4.8
			target = base_pos + up_v * 0.65 + fwd_v * 6.9
		3:
			cam.fov = 62.0
			desired_pos = base_pos + right_v * (-5.8) + up_v * 3.3 + fwd_v * 17.5
			target = base_pos + up_v * 2.2 + fwd_v * 2.0

	if cam_mode == 0:
		cam.global_position = desired_pos
	else:
		var t: float = clampf(delta * 8.0, 0.0, 1.0)
		cam.global_position = cam.global_position.lerp(desired_pos, t)
	cam.look_at(target, Vector3.UP)


func _update_panel_needles() -> void:
	if panel_root == null or not panel_root.visible:
		return
	var kmh: float = speed_ms * 3.6
	for item in panel_needles:
		var entry: Dictionary = item as Dictionary
		var node: TextureRect = entry["node"] as TextureRect
		var nd: Dictionary = entry["data"] as Dictionary
		var subj: String = str(nd["subject"])
		var val: float = 0.0
		if subj == "kmph":
			val = kmh
		elif subj == "bc":
			val = bc_kpa
		elif subj == "mr":
			val = mr_kpa
		elif subj == "bp" or subj == "sap" or subj == "er":
			val = bp_kpa
		else:
			continue
		var mn: float = float(nd["min_val"])
		var mx: float = float(nd["max_val"])
		var t: float = clampf((val - mn) / maxf(0.001, mx - mn), 0.0, 1.0)
		var ang: float = lerpf(float(nd["initial_angle"]), float(nd["last_angle"]), t)
		node.rotation = ang


func _update_hud() -> void:
	var kmh: float = speed_ms * 3.6
	lbl_speed.text = "%5.1f km/h" % kmh
	if notch > 0:
		lbl_notch.text = "NOTCH: P%d / %d" % [notch, max_power]
		lbl_notch.add_theme_color_override("font_color", Color(0.45, 0.95, 0.55))
	elif notch == 0:
		lbl_notch.text = "NOTCH: N"
		lbl_notch.add_theme_color_override("font_color", Color(0.92, 0.94, 0.96))
	elif notch == -max_brake:
		lbl_notch.text = "NOTCH: EB"
		lbl_notch.add_theme_color_override("font_color", Color(1.0, 0.35, 0.35))
	else:
		lbl_notch.text = "NOTCH: B%d / %d" % [-notch, max_brake]
		lbl_notch.add_theme_color_override("font_color", Color(1.0, 0.72, 0.36))

	lbl_pressure.text = "BC: %3.0f  MR: %3.0f  BP: %3.0f kPa" % [bc_kpa, mr_kpa, bp_kpa]
	lbl_dist.text = "Dist: %.0f / %.0f m  |  %d FPS" % [train_s - min_s, max_s - min_s, Engine.get_frames_per_second()]

	var next_sta: String = "-"
	for s_raw in stations:
		var sd: Dictionary = s_raw as Dictionary
		var ss: float = float(sd["s"])
		if ss >= train_s - 5.0:
			next_sta = "%s (%.0f m)" % [str(sd["name"]), maxf(0.0, ss - train_s)]
			break
	lbl_station.text = "Next Sta: " + next_sta


static func _sort_ev_s(a: Dictionary, b: Dictionary) -> bool:
	return float(a["s"]) < float(b["s"])
