extends Node

const SETTINGS_PATH: String = "user://settings.cfg"
const DEFAULT_ROUTE_DIR: String = "/storage/25D1-0E00/OpenBve/Railway/Route"
const DEFAULT_TRAIN_DIR: String = "/storage/25D1-0E00/OpenBve/train"

var route_dir: String = DEFAULT_ROUTE_DIR
var train_dir: String = DEFAULT_TRAIN_DIR
var selected_route: String = ""
var selected_train: String = ""

var resolution_scale: float = 1.0
var fps_limit: int = 60
var view_distance: float = 600.0
var show_touch_controls: bool = true
var cabin_fov: float = 65.0
var master_volume: float = 1.0


func _ready() -> void:
	load_settings()
	apply_settings()


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_GO_BACK_REQUEST:
		_go_back_if_driving()


func _unhandled_key_input(event: InputEvent) -> void:
	if event is InputEventKey:
		var key_ev: InputEventKey = event as InputEventKey
		if key_ev.pressed and not key_ev.echo and key_ev.keycode == KEY_ESCAPE:
			_go_back_if_driving()


func _go_back_if_driving() -> void:
	var tree: SceneTree = get_tree()
	if tree == null:
		return
	var current: Node = tree.current_scene
	if current != null and current.scene_file_path == "res://scenes/main.tscn":
		tree.change_scene_to_file("res://scenes/main_menu.tscn")


func get_internal_openbve_root() -> String:
	if OS.get_name() == "Android":
		var ext_dir: String = OS.get_system_dir(OS.SYSTEM_DIR_DOCUMENTS)
		if ext_dir != "" and DirAccess.dir_exists_absolute(ext_dir):
			return ext_dir.path_join("OpenBve")
	return OS.get_user_data_dir().path_join("OpenBve")


func get_app_data_openbve_root() -> String:
	return "/storage/emulated/0/Android/data/com.goldencell.nusantararailsim/files/OpenBve"


func ensure_folder_pair(base_root: String) -> Dictionary:
	var r_dir: String = base_root.path_join("Railway/Route")
	var o_dir: String = base_root.path_join("Railway/Object")
	var t_dir: String = base_root.path_join("train")
	DirAccess.make_dir_recursive_absolute(r_dir)
	DirAccess.make_dir_recursive_absolute(o_dir)
	DirAccess.make_dir_recursive_absolute(t_dir)
	return {"route_dir": r_dir, "train_dir": t_dir, "object_dir": o_dir}


func load_settings() -> void:
	var cfg: ConfigFile = ConfigFile.new()
	if cfg.load(SETTINGS_PATH) != OK:
		return
	route_dir = str(cfg.get_value("directories", "route_dir", route_dir))
	train_dir = str(cfg.get_value("directories", "train_dir", train_dir))
	selected_route = str(cfg.get_value("selection", "route", selected_route))
	selected_train = str(cfg.get_value("selection", "train", selected_train))
	resolution_scale = float(cfg.get_value("graphics", "resolution_scale", resolution_scale))
	fps_limit = int(cfg.get_value("graphics", "fps_limit", fps_limit))
	view_distance = float(cfg.get_value("graphics", "view_distance", view_distance))
	show_touch_controls = bool(cfg.get_value("controls", "show_touch_controls", show_touch_controls))
	cabin_fov = float(cfg.get_value("controls", "cabin_fov", cabin_fov))
	master_volume = float(cfg.get_value("audio", "master_volume", master_volume))


func save_settings() -> void:
	var cfg: ConfigFile = ConfigFile.new()
	cfg.set_value("directories", "route_dir", route_dir)
	cfg.set_value("directories", "train_dir", train_dir)
	cfg.set_value("selection", "route", selected_route)
	cfg.set_value("selection", "train", selected_train)
	cfg.set_value("graphics", "resolution_scale", resolution_scale)
	cfg.set_value("graphics", "fps_limit", fps_limit)
	cfg.set_value("graphics", "view_distance", view_distance)
	cfg.set_value("controls", "show_touch_controls", show_touch_controls)
	cfg.set_value("controls", "cabin_fov", cabin_fov)
	cfg.set_value("audio", "master_volume", master_volume)
	cfg.save(SETTINGS_PATH)


func apply_settings() -> void:
	Engine.max_fps = fps_limit
	var vp: Viewport = get_viewport()
	if vp != null:
		vp.scaling_3d_scale = clampf(resolution_scale, 0.5, 1.0)
	var bus_idx: int = AudioServer.get_bus_index("Master")
	if bus_idx >= 0:
		if master_volume <= 0.01:
			AudioServer.set_bus_mute(bus_idx, true)
		else:
			AudioServer.set_bus_mute(bus_idx, false)
			AudioServer.set_bus_volume_db(bus_idx, linear_to_db(clampf(master_volume, 0.01, 1.0)))
