extends Control

const BveIO = preload("res://scripts/bve_io.gd")
const BveTrain = preload("res://scripts/bve_train_parser.gd")
const BveRoute = preload("res://scripts/bve_route_parser.gd")

const MAX_ROUTES: int = 300
const MAX_SCAN_DEPTH: int = 3

var cfg_route_dir: String = "/storage/25D1-0E00/OpenBve/Railway/Route"
var cfg_train_dir: String = "/storage/25D1-0E00/OpenBve/train"
var cfg_selected_route: String = ""
var cfg_selected_train: String = ""
var cfg_resolution_scale: float = 1.0
var cfg_fps_limit: int = 60
var cfg_view_distance: float = 600.0
var cfg_show_touch: bool = true
var cfg_cabin_fov: float = 65.0
var cfg_master_volume: float = 1.0

var tabs: TabContainer
var status_label: Label
var route_list: ItemList
var train_list: ItemList
var route_info_label: Label
var train_info_label: Label
var summary_label: Label
var diag_label: Label

var route_paths: PackedStringArray = PackedStringArray()
var train_paths: PackedStringArray = PackedStringArray()

var route_dir_edit: LineEdit
var train_dir_edit: LineEdit
var res_opt: OptionButton
var fps_opt: OptionButton
var dist_opt: OptionButton
var touch_check: CheckBox
var fov_slider: HSlider
var fov_val_label: Label
var vol_slider: HSlider
var vol_val_label: Label

var nav_home_btn: Button
var nav_select_btn: Button
var nav_options_btn: Button


func _ready() -> void:
	var fallback: Label = get_node_or_null("FallbackLabel") as Label
	if fallback != null:
		fallback.visible = false
	_pull_from_settings()
	_build_ui()
	_load_options_ui()
	_update_summary()
	_show_tab(0)
	status_label.text = "Menu ready. Scanning addon folders..."
	call_deferred("_refresh_lists")


func _get_settings() -> Node:
	return get_node_or_null("/root/AppSettings")


func _pull_from_settings() -> void:
	var s: Node = _get_settings()
	if s == null:
		return
	cfg_route_dir = str(s.get("route_dir"))
	cfg_train_dir = str(s.get("train_dir"))
	cfg_selected_route = str(s.get("selected_route"))
	cfg_selected_train = str(s.get("selected_train"))
	cfg_resolution_scale = float(s.get("resolution_scale"))
	cfg_fps_limit = int(s.get("fps_limit"))
	cfg_view_distance = float(s.get("view_distance"))
	cfg_show_touch = bool(s.get("show_touch_controls"))
	cfg_cabin_fov = float(s.get("cabin_fov"))
	cfg_master_volume = float(s.get("master_volume"))


func _push_and_save(apply_now: bool) -> void:
	var s: Node = _get_settings()
	if s == null:
		return
	s.set("route_dir", cfg_route_dir)
	s.set("train_dir", cfg_train_dir)
	s.set("selected_route", cfg_selected_route)
	s.set("selected_train", cfg_selected_train)
	s.set("resolution_scale", cfg_resolution_scale)
	s.set("fps_limit", cfg_fps_limit)
	s.set("view_distance", cfg_view_distance)
	s.set("show_touch_controls", cfg_show_touch)
	s.set("cabin_fov", cfg_cabin_fov)
	s.set("master_volume", cfg_master_volume)
	s.call("save_settings")
	if apply_now:
		s.call("apply_settings")


func _build_ui() -> void:
	var root: VBoxContainer = VBoxContainer.new()
	root.name = "UIRoot"
	root.anchor_left = 0.0
	root.anchor_top = 0.0
	root.anchor_right = 1.0
	root.anchor_bottom = 1.0
	root.offset_left = 20.0
	root.offset_top = 14.0
	root.offset_right = -20.0
	root.offset_bottom = -14.0
	root.add_theme_constant_override("separation", 10)
	add_child(root)

	var header: HBoxContainer = HBoxContainer.new()
	header.add_theme_constant_override("separation", 14)
	root.add_child(header)

	var title_box: VBoxContainer = VBoxContainer.new()
	title_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(title_box)

	var title: Label = Label.new()
	title.text = "NUSANTARA RAIL SIM"
	title.add_theme_font_size_override("font_size", 26)
	title.add_theme_color_override("font_color", Color(0.95, 0.97, 1.0))
	title_box.add_child(title)

	var subtitle: Label = Label.new()
	subtitle.text = "v0.3.1 - CP932, Lazy Chunks, Multi-Rail & Consist Engine"
	subtitle.add_theme_font_size_override("font_size", 13)
	subtitle.add_theme_color_override("font_color", Color(0.65, 0.72, 0.80))
	title_box.add_child(subtitle)

	var nav: HBoxContainer = HBoxContainer.new()
	nav.add_theme_constant_override("separation", 8)
	header.add_child(nav)

	nav_home_btn = _make_btn("Play", Color(0.18, 0.36, 0.58), 96, 44)
	nav_home_btn.pressed.connect(_on_nav_home)
	nav.add_child(nav_home_btn)

	nav_select_btn = _make_btn("Route & Train", Color(0.20, 0.25, 0.33), 146, 44)
	nav_select_btn.pressed.connect(_on_nav_select)
	nav.add_child(nav_select_btn)

	nav_options_btn = _make_btn("Options", Color(0.20, 0.25, 0.33), 108, 44)
	nav_options_btn.pressed.connect(_on_nav_options)
	nav.add_child(nav_options_btn)

	var quit_btn: Button = _make_btn("Quit", Color(0.48, 0.19, 0.20), 86, 44)
	quit_btn.pressed.connect(_on_quit_pressed)
	nav.add_child(quit_btn)

	var body: PanelContainer = PanelContainer.new()
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var body_style: StyleBoxFlat = StyleBoxFlat.new()
	body_style.bg_color = Color(0.12, 0.15, 0.20, 0.96)
	body_style.border_width_left = 1
	body_style.border_width_top = 1
	body_style.border_width_right = 1
	body_style.border_width_bottom = 1
	body_style.border_color = Color(0.25, 0.30, 0.38, 1.0)
	body_style.corner_radius_top_left = 10
	body_style.corner_radius_top_right = 10
	body_style.corner_radius_bottom_left = 10
	body_style.corner_radius_bottom_right = 10
	body_style.content_margin_left = 18.0
	body_style.content_margin_right = 18.0
	body_style.content_margin_top = 14.0
	body_style.content_margin_bottom = 14.0
	body.add_theme_stylebox_override("panel", body_style)
	root.add_child(body)

	tabs = TabContainer.new()
	tabs.tabs_visible = false
	tabs.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tabs.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var empty_style: StyleBoxEmpty = StyleBoxEmpty.new()
	tabs.add_theme_stylebox_override("panel", empty_style)
	body.add_child(tabs)

	tabs.add_child(_build_home_tab())
	tabs.add_child(_build_select_tab())
	tabs.add_child(_build_options_tab())

	status_label = Label.new()
	status_label.text = "Ready."
	status_label.add_theme_font_size_override("font_size", 13)
	status_label.add_theme_color_override("font_color", Color(0.72, 0.88, 0.74))
	root.add_child(status_label)


func _build_home_tab() -> Control:
	var box: VBoxContainer = VBoxContainer.new()
	box.name = "Home"
	box.add_theme_constant_override("separation", 14)

	var welcome: Label = Label.new()
	welcome.text = "Ready to Drive"
	welcome.add_theme_font_size_override("font_size", 22)
	box.add_child(welcome)

	summary_label = Label.new()
	summary_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	summary_label.add_theme_font_size_override("font_size", 16)
	summary_label.add_theme_color_override("font_color", Color(0.88, 0.92, 0.96))
	box.add_child(summary_label)

	var note: Label = Label.new()
	note.text = "v0.3.1 adds CP932 decoding, GPU color-key shaders, fixed CSV route parsing ($Sub/$Include), multi-rail rendering, lazy chunk streaming, extensions.cfg multi-car consists, and panel.animated 3D cab loading. If no addon is selected, START launches the built-in 3D Demo Track & KRL. Keys: W/S or Up/Down (notch), N (neutral), Space (EB), F1-F4/C (camera), R (reset), ESC (menu)."
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	note.add_theme_font_size_override("font_size", 13)
	note.add_theme_color_override("font_color", Color(0.68, 0.75, 0.82))
	box.add_child(note)

	var spacer: Control = Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	box.add_child(spacer)

	var actions: HBoxContainer = HBoxContainer.new()
	actions.add_theme_constant_override("separation", 14)
	box.add_child(actions)

	var start_btn: Button = _make_btn("START DRIVE", Color(0.14, 0.56, 0.30), 220, 56)
	start_btn.add_theme_font_size_override("font_size", 18)
	start_btn.pressed.connect(_on_start_pressed)
	actions.add_child(start_btn)

	var pick_btn: Button = _make_btn("Select Route & Train", Color(0.22, 0.34, 0.50), 220, 56)
	pick_btn.add_theme_font_size_override("font_size", 16)
	pick_btn.pressed.connect(_on_nav_select)
	actions.add_child(pick_btn)

	var demo_btn: Button = _make_btn("Reset to Demo", Color(0.32, 0.36, 0.42), 160, 56)
	demo_btn.pressed.connect(_on_clear_selection)
	actions.add_child(demo_btn)

	return box


func _build_select_tab() -> Control:
	var outer: VBoxContainer = VBoxContainer.new()
	outer.name = "Select"
	outer.add_theme_constant_override("separation", 10)

	var top: HBoxContainer = HBoxContainer.new()
	top.add_theme_constant_override("separation", 10)
	outer.add_child(top)

	var lbl: Label = Label.new()
	lbl.text = "Route & Train Selection"
	lbl.add_theme_font_size_override("font_size", 20)
	lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(lbl)

	var refresh_btn: Button = _make_btn("Refresh Folders", Color(0.22, 0.36, 0.54), 160, 40)
	refresh_btn.pressed.connect(_refresh_lists)
	top.add_child(refresh_btn)

	var cols: HBoxContainer = HBoxContainer.new()
	cols.size_flags_vertical = Control.SIZE_EXPAND_FILL
	cols.add_theme_constant_override("separation", 14)
	outer.add_child(cols)

	var rcol: VBoxContainer = VBoxContainer.new()
	rcol.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rcol.add_theme_constant_override("separation", 6)
	cols.add_child(rcol)

	var rtitle: Label = Label.new()
	rtitle.text = "Routes (.csv / .rw)"
	rtitle.add_theme_font_size_override("font_size", 15)
	rcol.add_child(rtitle)

	route_list = ItemList.new()
	route_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	route_list.add_theme_font_size_override("font_size", 15)
	route_list.item_selected.connect(_on_route_selected)
	rcol.add_child(route_list)

	route_info_label = Label.new()
	route_info_label.text = "Selected: (none)"
	route_info_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	route_info_label.add_theme_font_size_override("font_size", 12)
	route_info_label.add_theme_color_override("font_color", Color(0.75, 0.82, 0.88))
	rcol.add_child(route_info_label)

	var tcol: VBoxContainer = VBoxContainer.new()
	tcol.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tcol.add_theme_constant_override("separation", 6)
	cols.add_child(tcol)

	var ttitle: Label = Label.new()
	ttitle.text = "Trains (train.dat)"
	ttitle.add_theme_font_size_override("font_size", 15)
	tcol.add_child(ttitle)

	train_list = ItemList.new()
	train_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	train_list.add_theme_font_size_override("font_size", 15)
	train_list.item_selected.connect(_on_train_selected)
	tcol.add_child(train_list)

	train_info_label = Label.new()
	train_info_label.text = "Selected: (none)"
	train_info_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	train_info_label.add_theme_font_size_override("font_size", 12)
	train_info_label.add_theme_color_override("font_color", Color(0.75, 0.82, 0.88))
	tcol.add_child(train_info_label)

	return outer


func _build_options_tab() -> Control:
	var scroll: ScrollContainer = ScrollContainer.new()
	scroll.name = "Options"
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL

	var box: VBoxContainer = VBoxContainer.new()
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.add_theme_constant_override("separation", 10)
	scroll.add_child(box)

	var title: Label = Label.new()
	title.text = "Options & Storage Diagnostics"
	title.add_theme_font_size_override("font_size", 20)
	box.add_child(title)

	box.add_child(_section_label("Directories"))
	route_dir_edit = LineEdit.new()
	route_dir_edit.placeholder_text = "/storage/25D1-0E00/OpenBve/Railway/Route"
	box.add_child(_row("Route Folder", route_dir_edit))

	train_dir_edit = LineEdit.new()
	train_dir_edit.placeholder_text = "/storage/25D1-0E00/OpenBve/train"
	box.add_child(_row("Train Folder", train_dir_edit))

	var dir_btns: HBoxContainer = HBoxContainer.new()
	dir_btns.add_theme_constant_override("separation", 10)
	var sd_btn: Button = _make_btn("Use SD Card Path", Color(0.24, 0.34, 0.46), 170, 38)
	sd_btn.pressed.connect(_on_use_sd_path)
	dir_btns.add_child(sd_btn)
	var app_btn: Button = _make_btn("Use App Folder (No Perm)", Color(0.32, 0.36, 0.44), 215, 38)
	app_btn.pressed.connect(_on_use_app_folder)
	dir_btns.add_child(app_btn)
	box.add_child(dir_btns)

	diag_label = Label.new()
	diag_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	diag_label.add_theme_font_size_override("font_size", 12)
	diag_label.add_theme_color_override("font_color", Color(0.95, 0.85, 0.55))
	diag_label.text = "Access check pending..."
	box.add_child(diag_label)

	box.add_child(_section_label("Graphics & Performance"))
	res_opt = OptionButton.new()
	res_opt.add_item("50% (Fastest)", 0)
	res_opt.add_item("75% (Balanced)", 1)
	res_opt.add_item("100% (Sharp)", 2)
	box.add_child(_row("3D Resolution Scale", res_opt))

	fps_opt = OptionButton.new()
	fps_opt.add_item("30 FPS", 0)
	fps_opt.add_item("60 FPS", 1)
	fps_opt.add_item("Unlimited", 2)
	box.add_child(_row("FPS Limit", fps_opt))

	dist_opt = OptionButton.new()
	dist_opt.add_item("300 m (Short)", 0)
	dist_opt.add_item("600 m (Normal)", 1)
	dist_opt.add_item("1000 m (Far)", 2)
	dist_opt.add_item("1500 m (Very Far)", 3)
	box.add_child(_row("Viewing Distance", dist_opt))

	box.add_child(_section_label("Controls & Audio"))
	touch_check = CheckBox.new()
	touch_check.text = "Show On-Screen Touch Controls"
	box.add_child(touch_check)

	var fov_box: HBoxContainer = HBoxContainer.new()
	fov_slider = HSlider.new()
	fov_slider.min_value = 45.0
	fov_slider.max_value = 90.0
	fov_slider.step = 1.0
	fov_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	fov_val_label = Label.new()
	fov_val_label.custom_minimum_size = Vector2(60.0, 0.0)
	fov_slider.value_changed.connect(_on_fov_changed)
	fov_box.add_child(fov_slider)
	fov_box.add_child(fov_val_label)
	box.add_child(_row("Cabin FOV", fov_box))

	var vol_box: HBoxContainer = HBoxContainer.new()
	vol_slider = HSlider.new()
	vol_slider.min_value = 0.0
	vol_slider.max_value = 1.0
	vol_slider.step = 0.05
	vol_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vol_val_label = Label.new()
	vol_val_label.custom_minimum_size = Vector2(60.0, 0.0)
	vol_slider.value_changed.connect(_on_vol_changed)
	vol_box.add_child(vol_slider)
	vol_box.add_child(vol_val_label)
	box.add_child(_row("Master Volume", vol_box))

	var btn_row: HBoxContainer = HBoxContainer.new()
	btn_row.add_theme_constant_override("separation", 12)
	var save_btn: Button = _make_btn("Save & Apply", Color(0.16, 0.50, 0.28), 170, 44)
	save_btn.pressed.connect(_save_options_ui)
	btn_row.add_child(save_btn)

	var scan_btn: Button = _make_btn("Check Access & Rescan", Color(0.22, 0.36, 0.54), 220, 44)
	scan_btn.pressed.connect(_check_and_rescan)
	btn_row.add_child(scan_btn)
	box.add_child(btn_row)

	var perm_note: Label = Label.new()
	perm_note.text = "Android / Samsung One UI: Open Settings > Apps > (3-dots menu) > Special access > All files access > enable Nusantara Rail Sim. (It does NOT appear in regular App Permissions.)"
	perm_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	perm_note.add_theme_font_size_override("font_size", 12)
	perm_note.add_theme_color_override("font_color", Color(0.88, 0.80, 0.55))
	box.add_child(perm_note)

	return scroll


func _on_nav_home() -> void:
	_show_tab(0)


func _on_nav_select() -> void:
	_show_tab(1)


func _on_nav_options() -> void:
	_show_tab(2)


func _on_quit_pressed() -> void:
	get_tree().quit()


func _on_clear_selection() -> void:
	cfg_selected_route = ""
	cfg_selected_train = ""
	_push_and_save(false)
	route_info_label.text = "Selected: (none)"
	train_info_label.text = "Selected: (none)"
	route_list.deselect_all()
	train_list.deselect_all()
	_update_summary()
	status_label.text = "Cleared selection. START DRIVE will run Demo Track & KRL."


func _on_use_sd_path() -> void:
	route_dir_edit.text = "/storage/25D1-0E00/OpenBve/Railway/Route"
	train_dir_edit.text = "/storage/25D1-0E00/OpenBve/train"
	_check_and_rescan()


func _on_use_app_folder() -> void:
	var s: Node = _get_settings()
	if s == null:
		return
	var root_path: String = str(s.call("get_app_data_openbve_root"))
	var pair: Dictionary = s.call("ensure_folder_pair", root_path) as Dictionary
	route_dir_edit.text = str(pair["route_dir"])
	train_dir_edit.text = str(pair["train_dir"])
	_check_and_rescan()
	status_label.text = "Created app folder (no All files access needed). Copy addons into: " + root_path


func _on_fov_changed(val: float) -> void:
	fov_val_label.text = "%d deg" % int(round(val))


func _on_vol_changed(val: float) -> void:
	vol_val_label.text = "%d%%" % int(round(val * 100.0))


func _show_tab(idx: int) -> void:
	if tabs != null:
		tabs.current_tab = idx
	_set_btn_color(nav_home_btn, Color(0.18, 0.42, 0.68) if idx == 0 else Color(0.20, 0.25, 0.33))
	_set_btn_color(nav_select_btn, Color(0.18, 0.42, 0.68) if idx == 1 else Color(0.20, 0.25, 0.33))
	_set_btn_color(nav_options_btn, Color(0.18, 0.42, 0.68) if idx == 2 else Color(0.20, 0.25, 0.33))


func _load_options_ui() -> void:
	route_dir_edit.text = cfg_route_dir
	train_dir_edit.text = cfg_train_dir

	if cfg_resolution_scale <= 0.55:
		res_opt.selected = 0
	elif cfg_resolution_scale <= 0.80:
		res_opt.selected = 1
	else:
		res_opt.selected = 2

	if cfg_fps_limit == 30:
		fps_opt.selected = 0
	elif cfg_fps_limit == 60:
		fps_opt.selected = 1
	else:
		fps_opt.selected = 2

	if cfg_view_distance <= 350.0:
		dist_opt.selected = 0
	elif cfg_view_distance <= 700.0:
		dist_opt.selected = 1
	elif cfg_view_distance <= 1100.0:
		dist_opt.selected = 2
	else:
		dist_opt.selected = 3

	touch_check.button_pressed = cfg_show_touch
	fov_slider.value = cfg_cabin_fov
	_on_fov_changed(cfg_cabin_fov)
	vol_slider.value = cfg_master_volume
	_on_vol_changed(cfg_master_volume)


func _save_options_ui() -> void:
	cfg_route_dir = route_dir_edit.text.strip_edges()
	cfg_train_dir = train_dir_edit.text.strip_edges()

	match res_opt.selected:
		0:
			cfg_resolution_scale = 0.5
		1:
			cfg_resolution_scale = 0.75
		_:
			cfg_resolution_scale = 1.0

	match fps_opt.selected:
		0:
			cfg_fps_limit = 30
		1:
			cfg_fps_limit = 60
		_:
			cfg_fps_limit = 0

	match dist_opt.selected:
		0:
			cfg_view_distance = 300.0
		1:
			cfg_view_distance = 600.0
		2:
			cfg_view_distance = 1000.0
		_:
			cfg_view_distance = 1500.0

	cfg_show_touch = touch_check.button_pressed
	cfg_cabin_fov = fov_slider.value
	cfg_master_volume = vol_slider.value
	_push_and_save(true)
	_update_summary()
	status_label.text = "Options saved and applied."


func _check_and_rescan() -> void:
	_save_options_ui()
	BveIO.clear_caches()
	_refresh_lists()


func _refresh_lists() -> void:
	route_list.clear()
	train_list.clear()
	route_paths.clear()
	train_paths.clear()

	var r_info: Dictionary = BveIO.check_dir_access(cfg_route_dir)
	var t_info: Dictionary = BveIO.check_dir_access(cfg_train_dir)
	diag_label.text = "RouteDir: exists=%s open=%s (%s, entries=%d) | TrainDir: exists=%s open=%s (%s, entries=%d)" % [
		str(r_info["exists"]), str(r_info["opened"]), str(r_info["error_text"]), int(r_info["entries"]),
		str(t_info["exists"]), str(t_info["opened"]), str(t_info["error_text"]), int(t_info["entries"]),
	]

	if bool(r_info["opened"]):
		_scan_routes(cfg_route_dir, 0)

	if bool(t_info["opened"]):
		var tdir: DirAccess = DirAccess.open(cfg_train_dir)
		if tdir != null:
			var names: Array = []
			tdir.list_dir_begin()
			var entry_name: String = tdir.get_next()
			while entry_name != "":
				if tdir.current_is_dir() and not entry_name.begins_with("."):
					var full_path: String = cfg_train_dir.path_join(entry_name)
					if BveIO.resolve_ci(full_path, "train.dat") != "":
						names.append(entry_name)
				entry_name = tdir.get_next()
			tdir.list_dir_end()
			names.sort()
			for nm in names:
				var nm_s: String = str(nm)
				train_paths.append(cfg_train_dir.path_join(nm_s))
				train_list.add_item(nm_s)

	for i in range(route_paths.size()):
		if route_paths[i] == cfg_selected_route:
			route_list.select(i)
			_update_route_preview(cfg_selected_route)
			break

	for j in range(train_paths.size()):
		if train_paths[j] == cfg_selected_train:
			train_list.select(j)
			_update_train_preview(cfg_selected_train)
			break

	var msg: String = "Scanned %d route(s), %d train(s)." % [route_paths.size(), train_paths.size()]
	if route_paths.is_empty() and train_paths.is_empty():
		msg += " Enable Settings > Apps > Special access > All files access (see Options tab)."
	status_label.text = msg


func _scan_routes(dir_path: String, depth: int) -> void:
	if depth > MAX_SCAN_DEPTH or route_paths.size() >= MAX_ROUTES:
		return
	var d: DirAccess = DirAccess.open(dir_path)
	if d == null:
		return
	var entries: Array = []
	d.list_dir_begin()
	var item: String = d.get_next()
	while item != "":
		if not item.begins_with("."):
			entries.append({"n": item, "dir": d.current_is_dir()})
		item = d.get_next()
	d.list_dir_end()
	for ent in entries:
		if route_paths.size() >= MAX_ROUTES:
			break
		var ed: Dictionary = ent as Dictionary
		var en: String = str(ed["n"])
		var full_item: String = dir_path.path_join(en)
		if bool(ed["dir"]):
			_scan_routes(full_item, depth + 1)
		else:
			var low: String = en.to_lower()
			if low.ends_with(".csv") or low.ends_with(".rw"):
				var rel: String = full_item.trim_prefix(cfg_route_dir).trim_prefix("/")
				route_paths.append(full_item)
				route_list.add_item(rel)


func _on_route_selected(idx: int) -> void:
	if idx < 0 or idx >= route_paths.size():
		return
	cfg_selected_route = route_paths[idx]
	_push_and_save(false)
	_update_route_preview(cfg_selected_route)
	_update_summary()


func _on_train_selected(idx: int) -> void:
	if idx < 0 or idx >= train_paths.size():
		return
	cfg_selected_train = train_paths[idx]
	_push_and_save(false)
	_update_train_preview(cfg_selected_train)
	_update_summary()


func _update_route_preview(rpath: String) -> void:
	var pv: Dictionary = BveRoute.quick_preview(rpath)
	if bool(pv["ok"]):
		var km: float = float(pv["max_pos"]) * 0.001
		route_info_label.text = "%s | ~%.2f km | %d station(s) | %d lines" % [rpath.get_file(), km, int(pv["stations"]), int(pv["lines"])]
	else:
		route_info_label.text = "Selected: " + rpath.get_file() + " (cannot read)"


func _update_train_preview(tpath: String) -> void:
	var td: Dictionary = BveTrain.parse_train_dat(tpath)
	if bool(td["ok"]):
		var p2_txt: String = "panel2.cfg OK" if bool(td["has_panel2"]) else "no panel2.cfg"
		train_info_label.text = "%s | %d car(s) | P%d / B%d | BC %.0f kPa | %s" % [
			tpath.get_file(), int(td["num_cars"]), int(td["power_notches"]), int(td["brake_notches"]), float(td["bc_service_kpa"]), p2_txt
		]
	else:
		train_info_label.text = "Selected: " + tpath.get_file() + " (train.dat unreadable)"


func _update_summary() -> void:
	var rname: String = "(none - built-in Demo Track)"
	if cfg_selected_route != "":
		rname = cfg_selected_route.get_file()
	var tname: String = "(none - built-in Demo KRL)"
	if cfg_selected_train != "":
		tname = cfg_selected_train.get_file()
	summary_label.text = "Route: %s\nTrain: %s\n\nRoute Folder: %s\nTrain Folder: %s" % [rname, tname, cfg_route_dir, cfg_train_dir]


func _on_start_pressed() -> void:
	_push_and_save(true)
	get_tree().change_scene_to_file("res://scenes/main.tscn")


func _make_btn(text: String, bg: Color, min_w: int, min_h: int) -> Button:
	var b: Button = Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(float(min_w), float(min_h))
	b.add_theme_font_size_override("font_size", 15)
	b.add_theme_color_override("font_color", Color.WHITE)
	_set_btn_color(b, bg)
	return b


func _set_btn_color(b: Button, bg: Color) -> void:
	var s: StyleBoxFlat = StyleBoxFlat.new()
	s.bg_color = bg
	s.corner_radius_top_left = 8
	s.corner_radius_top_right = 8
	s.corner_radius_bottom_left = 8
	s.corner_radius_bottom_right = 8
	s.content_margin_left = 10.0
	s.content_margin_right = 10.0
	b.add_theme_stylebox_override("normal", s)
	var sp: StyleBoxFlat = s.duplicate() as StyleBoxFlat
	sp.bg_color = bg.lightened(0.16)
	b.add_theme_stylebox_override("pressed", sp)
	b.add_theme_stylebox_override("hover", sp)


func _section_label(text: String) -> Label:
	var l: Label = Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", 15)
	l.add_theme_color_override("font_color", Color(0.55, 0.80, 1.0))
	return l


func _row(label_text: String, ctrl: Control) -> HBoxContainer:
	var h: HBoxContainer = HBoxContainer.new()
	h.add_theme_constant_override("separation", 12)
	var l: Label = Label.new()
	l.text = label_text
	l.custom_minimum_size = Vector2(190.0, 0.0)
	h.add_child(l)
	ctrl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(ctrl)
	return h
