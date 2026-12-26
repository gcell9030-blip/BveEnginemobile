extends Control

var status_label: Label
var route_list: ItemList
var train_list: ItemList
var route_info_label: Label
var train_info_label: Label
var summary_label: Label

var route_paths: PackedStringArray = []
var train_paths: PackedStringArray = []

var tab_home: Control
var tab_select: Control
var tab_options: Control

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

func _ready() -> void:
_build_ui()
_load_options_ui()
_refresh_lists()
_update_summary()
_show_tab("home")

func _build_ui() -> void:
var bg := ColorRect.new()
bg.color = Color(0.09, 0.11, 0.14, 1.0)
bg.set_anchors_preset(Control.PRESET_FULL_RECT)
add_child(bg)

var root := VBoxContainer.new()
root.set_anchors_preset(Control.PRESET_FULL_RECT)
root.add_theme_constant_override("separation", 10)
root.offset_left = 20
root.offset_top = 16
root.offset_right = -20
root.offset_bottom = -16
add_child(root)

# Header
var header := HBoxContainer.new()
header.add_theme_constant_override("separation", 16)
root.add_child(header)

var title_box := VBoxContainer.new()
title_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
header.add_child(title_box)

var title := Label.new()
title.text = "NUSANTARA RAIL SIM"
title.add_theme_font_size_override("font_size", 28)
title.add_theme_color_override("font_color", Color(0.95, 0.97, 1.0))
title_box.add_child(title)

var subtitle := Label.new()
subtitle.text = "v0.2 • OpenBVE-Compatible Mobile Engine (1067 mm)"
subtitle.add_theme_font_size_override("font_size", 14)
subtitle.add_theme_color_override("font_color", Color(0.65, 0.72, 0.80))
title_box.add_child(subtitle)

# Nav buttons
var nav := HBoxContainer.new()
nav.add_theme_constant_override("separation", 8)
header.add_child(nav)
nav.add_child(_make_btn("Play", func(): _show_tab("home"), 100))
nav.add_child(_make_btn("Route & Train", func(): _show_tab("select"), 140))
nav.add_child(_make_btn("Options", func(): _show_tab("options"), 110))
nav.add_child(_make_btn("Quit", func(): get_tree().quit(), 90))

# Body container
var body := PanelContainer.new()
body.size_flags_vertical = Control.SIZE_EXPAND_FILL
root.add_child(body)

var margin := MarginContainer.new()
margin.add_theme_constant_override("margin_left", 16)
margin.add_theme_constant_override("margin_right", 16)
margin.add_theme_constant_override("margin_top", 14)
margin.add_theme_constant_override("margin_bottom", 14)
body.add_child(margin)

var stack := Control.new()
stack.size_flags_horizontal = Control.SIZE_EXPAND_FILL
stack.size_flags_vertical = Control.SIZE_EXPAND_FILL
margin.add_child(stack)

tab_home = _build_home_tab()
tab_select = _build_select_tab()
tab_options = _build_options_tab()
for t in [tab_home, tab_select, tab_options]:
t.set_anchors_preset(Control.PRESET_FULL_RECT)
stack.add_child(t)

# Status bar
status_label = Label.new()
status_label.text = "Ready."
status_label.add_theme_font_size_override("font_size", 13)
status_label.add_theme_color_override("font_color", Color(0.70, 0.85, 0.72))
root.add_child(status_label)

func _build_home_tab() -> Control:
var box := VBoxContainer.new()
box.add_theme_constant_override("separation", 16)

var welcome := Label.new()
welcome.text = "Get Started"
welcome.add_theme_font_size_override("font_size", 22)
box.add_child(welcome)

summary_label = Label.new()
summary_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
summary_label.add_theme_font_size_override("font_size", 16)
summary_label.add_theme_color_override("font_color", Color(0.86, 0.90, 0.95))
box.add_child(summary_label)

var note := Label.new()
note.text = "Note: Route & Train selection is active and saved. Starting launches the 3D Demo Scene while full OpenBVE .csv/.rw & panel2.cfg rendering is being integrated for v0.3. Press Android Back or ESC during driving to return here."
note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
note.add_theme_font_size_override("font_size", 13)
note.add_theme_color_override("font_color", Color(0.66, 0.72, 0.78))
box.add_child(note)

var spacer := Control.new()
spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
box.add_child(spacer)

var actions := HBoxContainer.new()
actions.add_theme_constant_override("separation", 12)
box.add_child(actions)

var start_btn := _make_btn("START (3D DEMO)", _on_start_pressed, 220)
start_btn.custom_minimum_size.y = 52
start_btn.modulate = Color(0.45, 1.0, 0.55)
actions.add_child(start_btn)

var pick_btn := _make_btn("Select Route & Train", func(): _show_tab("select"), 200)
pick_btn.custom_minimum_size.y = 52
actions.add_child(pick_btn)

return box

func _build_select_tab() -> Control:
var outer := VBoxContainer.new()
outer.add_theme_constant_override("separation", 10)

var top := HBoxContainer.new()
top.add_theme_constant_override("separation", 10)
outer.add_child(top)

var lbl := Label.new()
lbl.text = "Route & Train Selection"
lbl.add_theme_font_size_override("font_size", 20)
lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
top.add_child(lbl)

top.add_child(_make_btn("Refresh Folders", _refresh_lists, 150))

var cols := HBoxContainer.new()
cols.size_flags_vertical = Control.SIZE_EXPAND_FILL
cols.add_theme_constant_override("separation", 14)
outer.add_child(cols)

# Routes column
var rcol := VBoxContainer.new()
rcol.size_flags_horizontal = Control.SIZE_EXPAND_FILL
rcol.add_theme_constant_override("separation", 6)
cols.add_child(rcol)

var rtitle := Label.new()
rtitle.text = "Routes (.csv / .rw)"
rtitle.add_theme_font_size_override("font_size", 16)
rcol.add_child(rtitle)

route_list = ItemList.new()
route_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
route_list.item_selected.connect(_on_route_selected)
rcol.add_child(route_list)

route_info_label = Label.new()
route_info_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
route_info_label.add_theme_font_size_override("font_size", 12)
route_info_label.add_theme_color_override("font_color", Color(0.75, 0.80, 0.85))
rcol.add_child(route_info_label)

# Trains column
var tcol := VBoxContainer.new()
tcol.size_flags_horizontal = Control.SIZE_EXPAND_FILL
tcol.add_theme_constant_override("separation", 6)
cols.add_child(tcol)

var ttitle := Label.new()
ttitle.text = "Trains (train.dat)"
ttitle.add_theme_font_size_override("font_size", 16)
tcol.add_child(ttitle)

train_list = ItemList.new()
train_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
train_list.item_selected.connect(_on_train_selected)
tcol.add_child(train_list)

train_info_label = Label.new()
train_info_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
train_info_label.add_theme_font_size_override("font_size", 12)
train_info_label.add_theme_color_override("font_color", Color(0.75, 0.80, 0.85))
tcol.add_child(train_info_label)

return outer

func _build_options_tab() -> Control:
var scroll := ScrollContainer.new()
scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL

var box := VBoxContainer.new()
box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
box.add_theme_constant_override("separation", 12)
scroll.add_child(box)

var title := Label.new()
title.text = "Options"
title.add_theme_font_size_override("font_size", 22)
box.add_child(title)

# Directories
box.add_child(_section_label("Directories"))
route_dir_edit = LineEdit.new()
route_dir_edit.placeholder_text = "/storage/25D1-0E00/OpenBve/Railway/Route"
box.add_child(_row("Route Folder", route_dir_edit))

train_dir_edit = LineEdit.new()
train_dir_edit.placeholder_text = "/storage/25D1-0E00/OpenBve/train"
box.add_child(_row("Train Folder", train_dir_edit))

# Graphics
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

# Controls & Audio
box.add_child(_section_label("Controls & Audio"))
touch_check = CheckBox.new()
touch_check.text = "Show On-Screen Touch Controls"
box.add_child(touch_check)

var fov_box := HBoxContainer.new()
fov_slider = HSlider.new()
fov_slider.min_value = 45.0
fov_slider.max_value = 90.0
fov_slider.step = 1.0
fov_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
fov_val_label = Label.new()
fov_val_label.custom_minimum_size.x = 56
fov_slider.value_changed.connect(func(v): fov_val_label.text = "%d°" % int(v))
fov_box.add_child(fov_slider)
fov_box.add_child(fov_val_label)
box.add_child(_row("Cabin FOV", fov_box))

var vol_box := HBoxContainer.new()
vol_slider = HSlider.new()
vol_slider.min_value = 0.0
vol_slider.max_value = 1.0
vol_slider.step = 0.05
vol_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
vol_val_label = Label.new()
vol_val_label.custom_minimum_size.x = 56
vol_slider.value_changed.connect(func(v): vol_val_label.text = "%d%%" % int(round(v * 100.0)))
vol_box.add_child(vol_slider)
vol_box.add_child(vol_val_label)
box.add_child(_row("Master Volume", vol_box))

var btn_row := HBoxContainer.new()
btn_row.add_theme_constant_override("separation", 10)
btn_row.add_child(_make_btn("Save & Apply", _save_options_ui, 160))
btn_row.add_child(_make_btn("Check Access & Rescan", _check_and_rescan, 200))
box.add_child(btn_row)

var perm_note := Label.new()
perm_note.text = "Android 11+: If folders look empty, enable 'All files access' for Nusantara Rail Sim in Android App Info > Permissions."
perm_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
perm_note.add_theme_font_size_override("font_size", 12)
perm_note.add_theme_color_override("font_color", Color(0.85, 0.78, 0.55))
box.add_child(perm_note)

return scroll

func _show_tab(tab_name: String) -> void:
tab_home.visible = (tab_name == "home")
tab_select.visible = (tab_name == "select")
tab_options.visible = (tab_name == "options")

func _load_options_ui() -> void:
route_dir_edit.text = AppSettings.route_dir
train_dir_edit.text = AppSettings.train_dir
res_opt.selected = 0 if AppSettings.resolution_scale <= 0.55 else (1 if AppSettings.resolution_scale <= 0.8 else 2)
fps_opt.selected = 0 if AppSettings.fps_limit == 30 else (1 if AppSettings.fps_limit == 60 else 2)
if AppSettings.view_distance <= 350.0:
dist_opt.selected = 0
elif AppSettings.view_distance <= 700.0:
dist_opt.selected = 1
elif AppSettings.view_distance <= 1100.0:
dist_opt.selected = 2
else:
dist_opt.selected = 3
touch_check.button_pressed = AppSettings.show_touch_controls
fov_slider.value = AppSettings.cabin_fov
fov_val_label.text = "%d°" % int(AppSettings.cabin_fov)
vol_slider.value = AppSettings.master_volume
vol_val_label.text = "%d%%" % int(round(AppSettings.master_volume * 100.0))

func _save_options_ui() -> void:
AppSettings.route_dir = route_dir_edit.text.strip_edges()
AppSettings.train_dir = train_dir_edit.text.strip_edges()
AppSettings.resolution_scale = [0.5, 0.75, 1.0][res_opt.selected]
AppSettings.fps_limit = [30, 60, 0][fps_opt.selected]
AppSettings.view_distance = [300.0, 600.0, 1000.0, 1500.0][dist_opt.selected]
AppSettings.show_touch_controls = touch_check.button_pressed
AppSettings.cabin_fov = fov_slider.value
AppSettings.master_volume = vol_slider.value
AppSettings.save_settings()
AppSettings.apply_settings()
status_label.text = "Options saved and applied."

func _check_and_rescan() -> void:
_save_options_ui()
_refresh_lists()

func _refresh_lists() -> void:
route_list.clear()
train_list.clear()
route_paths.clear()
train_paths.clear()

# Scan routes (.csv / .rw), up to depth 3
if DirAccess.dir_exists_absolute(AppSettings.route_dir):
_scan_routes(AppSettings.route_dir, 0)
# Scan trains (subfolders containing train.dat)
var tdir := DirAccess.open(AppSettings.train_dir)
if tdir:
tdir.list_dir_begin()
var name := tdir.get_next()
while name != "":
if tdir.current_is_dir() and not name.begins_with("."):
var full := AppSettings.train_dir.path_join(name)
if _has_train_dat(full):
train_paths.append(full)
train_list.add_item(name)
name = tdir.get_next()
tdir.list_dir_end()

# Restore previous selections
for i in range(route_paths.size()):
if route_paths[i] == AppSettings.selected_route:
route_list.select(i)
_on_route_selected(i)
break
for i in range(train_paths.size()):
if train_paths[i] == AppSettings.selected_train:
train_list.select(i)
_on_train_selected(i)
break

status_label.text = "Scanned %d route(s), %d train(s)." % [route_paths.size(), train_paths.size()]
if route_paths.is_empty() and train_paths.is_empty():
status_label.text += " Check folder paths & Android 'All files access' permission."

func _scan_routes(dir_path: String, depth: int) -> void:
if depth > 3:
return
var d := DirAccess.open(dir_path)
if d == null:
return
d.list_dir_begin()
var item := d.get_next()
while item != "":
if not item.begins_with("."):
var full := dir_path.path_join(item)
if d.current_is_dir():
_scan_routes(full, depth + 1)
else:
var low := item.to_lower()
if low.ends_with(".csv") or low.ends_with(".rw"):
var rel := full.trim_prefix(AppSettings.route_dir).trim_prefix("/")
route_paths.append(full)
route_list.add_item(rel)
item = d.get_next()
d.list_dir_end()

func _has_train_dat(folder: String) -> bool:
return FileAccess.file_exists(folder.path_join("train.dat")) or FileAccess.file_exists(folder.path_join("TRAIN.DAT"))

func _on_route_selected(idx: int) -> void:
if idx < 0 or idx >= route_paths.size():
return
AppSettings.selected_route = route_paths[idx]
AppSettings.save_settings()
route_info_label.text = "Selected: " + AppSettings.selected_route
_update_summary()

func _on_train_selected(idx: int) -> void:
if idx < 0 or idx >= train_paths.size():
return
AppSettings.selected_train = train_paths[idx]
AppSettings.save_settings()
train_info_label.text = "Selected: " + AppSettings.selected_train.get_file()
_update_summary()

func _update_summary() -> void:
var rname := AppSettings.selected_route.get_file() if AppSettings.selected_route != "" else "(none — using Demo Track)"
var tname := AppSettings.selected_train.get_file() if AppSettings.selected_train != "" else "(none — using Demo KRL)"
summary_label.text = "Route: %s\nTrain: %s\n\nRoute Folder: %s\nTrain Folder: %s" % [rname, tname, AppSettings.route_dir, AppSettings.train_dir]

func _on_start_pressed() -> void:
AppSettings.apply_settings()
get_tree().change_scene_to_file("res://scenes/main.tscn")

func _make_btn(text: String, cb: Callable, min_w: int = 100) -> Button:
var b := Button.new()
b.text = text
b.custom_minimum_size = Vector2(min_w, 40)
b.pressed.connect(cb)
return b

func _section_label(text: String) -> Label:
var l := Label.new()
l.text = text
l.add_theme_font_size_override("font_size", 16)
l.add_theme_color_override("font_color", Color(0.55, 0.80, 1.0))
return l

func _row(label_text: String, ctrl: Control) -> HBoxContainer:
var h := HBoxContainer.new()
h.add_theme_constant_override("separation", 12)
var l := Label.new()
l.text = label_text
l.custom_minimum_size.x = 200
h.add_child(l)
ctrl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
h.add_child(ctrl)
return h
