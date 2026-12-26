extends Node3D

const ObjLoader = preload("res://addons_bridge/obj_loader.gd")
const BveIO = preload("res://scripts/bve_io.gd")
const BveTrain = preload("res://scripts/bve_train_parser.gd")
const BveObj = preload("res://scripts/bve_object_loader.gd")
const BveRoute = preload("res://scripts/bve_route_parser.gd")
const PANEL_KEY_SHADER = preload("res://scripts/shaders/bve_panel_key.gdshader")

const DEMO_SEGMENTS: int = 16
const SEGMENT_LENGTH: float = 25.0
const CHUNK_SIZE: float = 100.0
const MAX_CHUNKS_PER_TICK: int = 2
const MAX_VISUAL_CARS: int = 16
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
var ext_data: Dictionary = {}
var panel_data: Dictionary = {}
var panel_anim_data: Dictionary = {}
var track_frames: Array = []
var stations: Array = []
var route_chunks: Dictionary = {}
var chunk_specs: Dictionary = {}
var rail_states: Dictionary = {}
var fallback_rail_mesh: Mesh = null
var obj_root_path: String = ""
var world_root: Node3D
var train_root: Node3D
var train_cars: Array = []
var cab_3d_node: MeshInstance3D = null
var has_cab_3d: bool = false
var cam: Camera3D

var hud_layer: CanvasLayer
var panel_root: Control
var panel_needles: Array = []
var panel_lamps: Array = []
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
_show_loading("Initializing Nusantara Rail Sim v0.3.1...")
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
_log("Start v0.3.1 | route=" + (opt_route_path.get_file() if opt_route_path != "" else "DEMO"))
_log("train=" + (opt_train_path.get_file() if opt_train_path != "" else "DEMO"))

train_data = BveTrain.parse_train_dat(opt_train_path)
if bool(train_data["ok"]):
max_power = int(train_data["power_notches"])
max_brake = int(train_data["brake_notches"])
max_speed_ms = float(train_data["max_speed_ms"])
cab_offset = train_data["cab_pos"] as Vector3
mr_kpa = float(train_data["mr_max_kpa"]) * 0.96
bp_kpa = float(train_data["bp_normal_kpa"])
ext_data = BveTrain.parse_extensions_cfg(opt_train_path, float(train_data["car_length"]))
_log("train.dat OK: P%d/B%d %dcars ext=%s" % [max_power, max_brake, int(train_data["num_cars"]), str(bool(ext_data["ok"]))])

panel_anim_data = BveTrain.parse_panel_animated(opt_train_path)
panel_data = BveTrain.parse_panel2(opt_train_path)
if bool(panel_data["ok"]):
_build_panel2_overlay()
cam_mode = 0
_log("panel2.cfg OK (%d needles, %d lamps)" % [(panel_data["needles"] as Array).size(), (panel_data["pilot_lamps"] as Array).size()])
elif bool(panel_anim_data["ok"]):
cam_mode = 0
_log("panel.animated found (3D cab)")
else:
_log("No panel2.cfg or panel.animated")
else:
_log("Using built-in Demo KRL physics")

await get_tree().process_frame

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
_show_loading("Indexing chunks (lazy streaming)...")
await get_tree().process_frame
_index_real_route_chunks()
else:
var errs: Array = route_data["errors"] as Array
_log("Route parse failed: " + (str(errs[0]) if not errs.is_empty() else "unknown"))
_build_demo_world()
else:
_build_demo_world()

_show_loading("Building train consist & initial chunk...")
await get_tree().process_frame
_build_train()
_update_train_transform()
_update_chunk_visibility(true)
_update_panel_visibility()
btn_cam_ref.text = "CAM: " + CAM_NAMES[cam_mode]
if lbl_title != null:
lbl_title.text = "NRS v0.3.1 | " + (opt_route_path.get_file() if use_real_route else "DEMO TRACK")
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


func _push_chunk_spec(s_pos: float, spec: Dictionary) -> void:
var cid: int = int(floor(s_pos / CHUNK_SIZE))
if not chunk_specs.has(cid):
chunk_specs[cid] = []
(chunk_specs[cid] as Array).append(spec)


func _build_rail_track_map(rail_events: Array) -> void:
rail_states.clear()
rail_states[0] = []
for ev_raw in rail_events:
var ev: Dictionary = ev_raw as Dictionary
var r_id: int = int(ev["rail"])
if not rail_states.has(r_id):
rail_states[r_id] = []
(rail_states[r_id] as Array).append(ev)


func _sample_rail_state(rail_id: int, s_pos: float) -> Dictionary:
if rail_id == 0:
var r0_type: int = 0
var r0_evs: Array = rail_states.get(0, []) as Array
for ev_raw in r0_evs:
var ev: Dictionary = ev_raw as Dictionary
if float(ev["s"]) > s_pos:
break
if ev.has("type"):
r0_type = int(ev["type"])
return {"active": true, "x": 0.0, "y": 0.0, "type": r0_type}
if not rail_states.has(rail_id):
return {"active": false, "x": 0.0, "y": 0.0, "type": 0}
var evs: Array = rail_states[rail_id] as Array
var active: bool = false
var cur_type: int = 0
var prev_pos_s: float = -1.0
var prev_x: float = 0.0
var prev_y: float = 0.0
var next_pos_s: float = -1.0
var next_x: float = 0.0
var next_y: float = 0.0
var found_next: bool = false

for ev_raw in evs:
var ev: Dictionary = ev_raw as Dictionary
var es: float = float(ev["s"])
var kind: String = str(ev["kind"])
if es <= s_pos:
if kind == "type":
cur_type = int(ev["type"])
elif kind == "end":
active = false
prev_pos_s = -1.0
elif kind == "pos":
active = true
prev_pos_s = es
prev_x = float(ev["x"])
prev_y = float(ev["y"])
if ev.has("type"):
cur_type = int(ev["type"])
else:
if kind == "pos" and active:
next_pos_s = es
next_x = float(ev["x"])
next_y = float(ev["y"])
found_next = true
break
elif kind == "end":
break

if not active:
return {"active": false, "x": 0.0, "y": 0.0, "type": cur_type}
var out_x: float = prev_x
var out_y: float = prev_y
if found_next and next_pos_s > prev_pos_s + 0.001 and prev_pos_s >= 0.0:
var t: float = clampf((s_pos - prev_pos_s) / (next_pos_s - prev_pos_s), 0.0, 1.0)
out_x = lerpf(prev_x, next_x, t)
out_y = lerpf(prev_y, next_y, t)
return {"active": true, "x": out_x, "y": out_y, "type": cur_type}


func _index_real_route_chunks() -> void:
chunk_specs.clear()
obj_root_path = str(route_data["object_root"])
var structs: Dictionary = route_data["structures"] as Dictionary
var rail_dict: Dictionary = structs["rail"] as Dictionary
var free_dict: Dictionary = structs["freeobj"] as Dictionary
var pole_dict: Dictionary = structs["pole"] as Dictionary
var walll_dict: Dictionary = structs["walll"] as Dictionary
var wallr_dict: Dictionary = structs["wallr"] as Dictionary
var dikel_dict: Dictionary = structs["dikel"] as Dictionary
var diker_dict: Dictionary = structs["diker"] as Dictionary
var forml_dict: Dictionary = structs["forml"] as Dictionary
var formr_dict: Dictionary = structs["formr"] as Dictionary
var roofl_dict: Dictionary = structs["roofl"] as Dictionary
var roofr_dict: Dictionary = structs["roofr"] as Dictionary
var rail_events: Array = route_data["rail_events"] as Array
var freeobjs: Array = route_data["freeobjs"] as Array
var poles: Array = route_data["poles"] as Array
var walls: Array = route_data["walls"] as Array
var dikes: Array = route_data["dikes"] as Array
var forms: Array = route_data["forms"] as Array

_build_rail_track_map(rail_events)

var ground: MeshInstance3D = MeshInstance3D.new()
var plane: PlaneMesh = PlaneMesh.new()
var gsize: float = minf(max_s * 1.6 + 1500.0, 120000.0)
plane.size = Vector2(gsize, gsize)
var g_mat: StandardMaterial3D = StandardMaterial3D.new()
g_mat.albedo_color = Color(0.28, 0.36, 0.24)
g_mat.roughness = 0.96
plane.material = g_mat
ground.mesh = plane
ground.position = Vector3(0.0, -0.55, max_s * 0.5)
world_root.add_child(ground)

fallback_rail_mesh = ObjLoader.load_mesh("res://assets/models/track_25m.obj", MAT_TEXTURES, MAT_COLORS)

var seg_step: float = 25.0
var n_segs: int = mini(int(ceil(max_s / seg_step)), 4000)

var rail_ids: Array = rail_states.keys()
rail_ids.sort()
for rid_raw in rail_ids:
var r_id: int = int(rid_raw)
for si in range(n_segs):
var s_pos: float = float(si) * seg_step
var rs0: Dictionary = _sample_rail_state(r_id, s_pos)
if not bool(rs0["active"]):
continue
var rs1: Dictionary = _sample_rail_state(r_id, s_pos + seg_step)
var r_type: int = int(rs0["type"])
var rel_r: String = str(rail_dict.get(r_type, ""))
if rel_r == "" and r_id != 0:
continue
_push_chunk_spec(s_pos, {
"k": "r",
"s": s_pos,
"rel": rel_r,
"x0": float(rs0["x"]),
"y0": float(rs0["y"]),
"x1": float(rs1["x"]) if bool(rs1["active"]) else float(rs0["x"]),
"y1": float(rs1["y"]) if bool(rs1["active"]) else float(rs0["y"]),
"fb": (r_id == 0),
})

var max_free: int = mini(freeobjs.size(), 50000)
for fi in range(max_free):
var fo: Dictionary = freeobjs[fi] as Dictionary
var o_idx: int = int(fo["idx"])
if not free_dict.has(o_idx):
continue
var fs: float = float(fo["s"])
var r_fo: Dictionary = _sample_rail_state(int(fo["rail"]), fs)
_push_chunk_spec(fs, {
"k": "f",
"s": fs,
"rel": str(free_dict[o_idx]),
"dx": float(r_fo["x"]) + float(fo["dx"]),
"dy": float(r_fo["y"]) + float(fo["dy"]),
"yaw": float(fo["yaw"]),
"pitch": float(fo["pitch"]),
"roll": float(fo["roll"]),
})

_index_span_struct(walls, walll_dict, wallr_dict, n_segs, seg_step)
_index_span_struct(dikes, dikel_dict, diker_dict, n_segs, seg_step)

for fm_ev_raw in forms:
var fm_ev: Dictionary = fm_ev_raw as Dictionary
var fm_s: float = float(fm_ev["s"])
var fm_r: int = int(fm_ev["rail"])
var fm_d: int = int(fm_ev["dir"])
var fm_id: int = int(fm_ev["form_idx"])
var rf_id: int = int(fm_ev["roof_idx"])
var r_fm: Dictionary = _sample_rail_state(fm_r, fm_s)
var fdx: float = float(r_fm["x"])
var fdy: float = float(r_fm["y"])
if fm_d <= 0 and forml_dict.has(fm_id):
_push_chunk_spec(fm_s, {"k": "o", "s": fm_s, "rel": str(forml_dict[fm_id]), "dx": fdx, "dy": fdy})
if fm_d >= 0 and formr_dict.has(fm_id):
_push_chunk_spec(fm_s, {"k": "o", "s": fm_s, "rel": str(formr_dict[fm_id]), "dx": fdx, "dy": fdy})
if rf_id >= 0:
if fm_d <= 0 and roofl_dict.has(rf_id):
_push_chunk_spec(fm_s, {"k": "o", "s": fm_s, "rel": str(roofl_dict[rf_id]), "dx": fdx, "dy": fdy})
if fm_d >= 0 and roofr_dict.has(rf_id):
_push_chunk_spec(fm_s, {"k": "o", "s": fm_s, "rel": str(roofr_dict[rf_id]), "dx": fdx, "dy": fdy})

var pole_by_rail: Dictionary = {}
for pv_raw in poles:
var pv: Dictionary = pv_raw as Dictionary
var pr: int = int(pv["rail"])
if not pole_by_rail.has(pr):
pole_by_rail[pr] = []
(pole_by_rail[pr] as Array).append(pv)
for pr_raw in pole_by_rail.keys():
var pr_id: int = int(pr_raw)
var plist: Array = pole_by_rail[pr_id] as Array
var pole_on: bool = false
var pole_int: float = 25.0
var pole_idx_num: int = 0
var pi_idx: int = 0
var next_pole_s: float = 0.0
var p_s: float = 0.0
while p_s < max_s:
while pi_idx < plist.size() and float((plist[pi_idx] as Dictionary)["s"]) <= p_s:
var pev: Dictionary = plist[pi_idx] as Dictionary
if bool(pev.get("end", false)):
pole_on = false
else:
pole_on = true
pole_int = maxf(10.0, float(pev["interval"]))
pole_idx_num = int(pev["idx"])
next_pole_s = p_s
pi_idx += 1
if pole_on and p_s >= next_pole_s and pole_dict.has(pole_idx_num):
var r_pl: Dictionary = _sample_rail_state(pr_id, p_s)
_push_chunk_spec(p_s, {
"k": "o",
"s": p_s,
"rel": str(pole_dict[pole_idx_num]),
"dx": float(r_pl["x"]),
"dy": float(r_pl["y"]),
})
next_pole_s = p_s + pole_int
p_s += 25.0

_log("Indexed: %.2f km | %d rails | %d sta | %d chunks | %d macros" % [
max_s * 0.001, rail_ids.size(), stations.size(), chunk_specs.size(), int(route_data.get("macro_count", 0))
])


func _index_span_struct(ev_list: Array, left_dict: Dictionary, right_dict: Dictionary, n_segs: int, seg_step: float) -> void:
var by_rail: Dictionary = {}
for ev_raw in ev_list:
var ev: Dictionary = ev_raw as Dictionary
var rr: int = int(ev["rail"])
if not by_rail.has(rr):
by_rail[rr] = []
(by_rail[rr] as Array).append(ev)
for rr_raw in by_rail.keys():
var rr_id: int = int(rr_raw)
var rlist: Array = by_rail[rr_id] as Array
var on: bool = false
var sdir: int = 0
var sidx: int = 0
var wi: int = 0
for si in range(n_segs):
var ws: float = float(si) * seg_step
while wi < rlist.size() and float((rlist[wi] as Dictionary)["s"]) <= ws:
var wev: Dictionary = rlist[wi] as Dictionary
if bool(wev.get("end", false)):
on = false
else:
on = true
sdir = int(wev["dir"])
sidx = int(wev["idx"])
wi += 1
if on:
var r_st: Dictionary = _sample_rail_state(rr_id, ws)
var sdx: float = float(r_st["x"])
var sdy: float = float(r_st["y"])
if sdir <= 0 and left_dict.has(sidx):
_push_chunk_spec(ws, {"k": "o", "s": ws, "rel": str(left_dict[sidx]), "dx": sdx, "dy": sdy})
if sdir >= 0 and right_dict.has(sidx):
_push_chunk_spec(ws, {"k": "o", "s": ws, "rel": str(right_dict[sidx]), "dx": sdx, "dy": sdy})


func _instantiate_chunk(cid: int) -> void:
if route_chunks.has(cid) or not chunk_specs.has(cid):
return
var cn: Node3D = Node3D.new()
cn.name = "Chunk_%d" % cid
world_root.add_child(cn)
var specs: Array = chunk_specs[cid] as Array
for sp_raw in specs:
var sp: Dictionary = sp_raw as Dictionary
var kind: String = str(sp["k"])
var s_pos: float = float(sp["s"])
var rel: String = str(sp["rel"])
if kind == "r":
var m: Mesh = null
if rel != "":
var abs_r: String = BveIO.resolve_ci(obj_root_path, rel)
m = BveObj.load_object(abs_r, 512)
if m == null and bool(sp["fb"]):
m = fallback_rail_mesh
if m == null:
continue
var f0: Dictionary = BveRoute.sample_frame(track_frames, s_pos)
var f1: Dictionary = BveRoute.sample_frame(track_frames, s_pos + SEGMENT_LENGTH)
var p0: Vector3 = (f0["pos"] as Vector3) + (f0["right"] as Vector3) * float(sp["x0"]) + (f0["up"] as Vector3) * float(sp["y0"])
var p1: Vector3 = (f1["pos"] as Vector3) + (f1["right"] as Vector3) * float(sp["x1"]) + (f1["up"] as Vector3) * float(sp["y1"])
var seg_fwd: Vector3 = (p1 - p0)
var basis_r: Basis = f0["basis"] as Basis
if seg_fwd.length_squared() > 0.01:
var f_n: Vector3 = seg_fwd.normalized()
var u_ref: Vector3 = f0["up"] as Vector3
var r_n: Vector3 = f_n.cross(u_ref).normalized()
if r_n.length_squared() > 0.01:
var u_n: Vector3 = r_n.cross(f_n).normalized()
basis_r = Basis(r_n, u_n, f_n)
var mi: MeshInstance3D = MeshInstance3D.new()
mi.mesh = m
mi.transform = Transform3D(basis_r, p0)
cn.add_child(mi)
elif kind == "f":
var abs_f: String = BveIO.resolve_ci(obj_root_path, rel)
var fm: ArrayMesh = BveObj.load_object(abs_f, 512)
if fm == null:
continue
var ffr: Dictionary = BveRoute.sample_frame(track_frames, s_pos)
var off: Vector3 = (ffr["right"] as Vector3) * float(sp["dx"]) + (ffr["up"] as Vector3) * float(sp["dy"])
var yaw_r: float = deg_to_rad(-float(sp["yaw"]))
var pitch_r: float = deg_to_rad(float(sp["pitch"]))
var roll_r: float = deg_to_rad(-float(sp["roll"]))
var obj_basis: Basis = (ffr["basis"] as Basis) * Basis.from_euler(Vector3(pitch_r, yaw_r, roll_r))
var fmi: MeshInstance3D = MeshInstance3D.new()
fmi.mesh = fm
fmi.transform = Transform3D(obj_basis, (ffr["pos"] as Vector3) + off)
cn.add_child(fmi)
elif kind == "o":
var abs_o: String = BveIO.resolve_ci(obj_root_path, rel)
var om: ArrayMesh = BveObj.load_object(abs_o, 512)
if om == null:
continue
var ofr: Dictionary = BveRoute.sample_frame(track_frames, s_pos)
var ooff: Vector3 = (ofr["right"] as Vector3) * float(sp["dx"]) + (ofr["up"] as Vector3) * float(sp["dy"])
var omi: MeshInstance3D = MeshInstance3D.new()
omi.mesh = om
omi.transform = Transform3D(ofr["basis"] as Basis, (ofr["pos"] as Vector3) + ooff)
cn.add_child(omi)
route_chunks[cid] = cn


func _build_demo_world() -> void:
use_real_route = false
min_s = 12.0
max_s = 386.0
train_s = START_Z
track_frames = []
chunk_specs.clear()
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
train_root.name = "KRL_Consist"
add_child(train_root)
train_cars.clear()
has_cab_3d = false
cab_3d_node = null

var fb_car_mesh: Mesh = ObjLoader.load_mesh("res://assets/models/krl_carbody.obj", MAT_TEXTURES, MAT_COLORS)
var fb_bogie_mesh: Mesh = ObjLoader.load_mesh("res://assets/models/bogie_basic.obj", MAT_TEXTURES, MAT_COLORS)

var has_real_train: bool = bool(train_data.get("ok", false))
var has_ext: bool = bool(ext_data.get("ok", false))
var ext_cars: Dictionary = ext_data.get("cars", {}) as Dictionary
var num_cars: int = 1
if has_real_train and use_real_route:
num_cars = mini(int(train_data.get("num_cars", 1)), MAX_VISUAL_CARS)
if has_ext:
num_cars = mini(maxi(num_cars, ext_cars.size()), MAX_VISUAL_CARS)
var def_len: float = float(train_data.get("car_length", 20.0))
var cum_offset: float = 0.0
var prev_len: float = def_len

for ci in range(num_cars):
var cinfo: Dictionary = ext_cars.get(ci, {}) as Dictionary
var clen: float = float(cinfo.get("length", def_len))
if ci > 0:
cum_offset += (prev_len * 0.5 + clen * 0.5 + 0.4)
prev_len = clen

var car_node: Node3D = Node3D.new()
car_node.name = "Car_%d" % ci
train_root.add_child(car_node)

var c_mesh: Mesh = null
var used_ext_obj: bool = false
var obj_abs: String = str(cinfo.get("object", ""))
if obj_abs != "":
c_mesh = BveObj.load_object(obj_abs, 512)
if c_mesh != null:
used_ext_obj = true
if c_mesh == null:
c_mesh = fb_car_mesh

var body: MeshInstance3D = MeshInstance3D.new()
body.name = "Carbody"
body.mesh = c_mesh
if bool(cinfo.get("reversed", false)):
body.rotation.y = PI
car_node.add_child(body)

var bf_abs: String = str(cinfo.get("bogie_front", ""))
var br_abs: String = str(cinfo.get("bogie_rear", ""))
var bf_mesh: Mesh = BveObj.load_object(bf_abs, 512) if bf_abs != "" else (null if used_ext_obj else fb_bogie_mesh)
var br_mesh: Mesh = BveObj.load_object(br_abs, 512) if br_abs != "" else (null if used_ext_obj else fb_bogie_mesh)
var axle_r: float = float(cinfo.get("axle_rear", -clen * 0.34))
var axle_f: float = float(cinfo.get("axle_front", clen * 0.34))
if bf_mesh != null:
var bogie_f: MeshInstance3D = MeshInstance3D.new()
bogie_f.mesh = bf_mesh
bogie_f.position = Vector3(0.0, 0.0, axle_f)
car_node.add_child(bogie_f)
if br_mesh != null:
var bogie_r: MeshInstance3D = MeshInstance3D.new()
bogie_r.mesh = br_mesh
bogie_r.position = Vector3(0.0, 0.0, axle_r)
car_node.add_child(bogie_r)

train_cars.append({"node": car_node, "body": body, "offset_s": cum_offset})

if bool(panel_anim_data.get("ok", false)) and not train_cars.is_empty():
var p_abs: String = str(panel_anim_data["path"])
var cab_mesh: ArrayMesh = BveObj.load_object(p_abs, 1024)
if cab_mesh != null:
var lead_node: Node3D = (train_cars[0] as Dictionary)["node"] as Node3D
cab_3d_node = MeshInstance3D.new()
cab_3d_node.name = "Cab3D"
cab_3d_node.mesh = cab_mesh
lead_node.add_child(cab_3d_node)
has_cab_3d = true
_log("3D cab loaded OK (%d surfaces)" % cab_mesh.get_surface_count())
else:
_log("panel.animated load failed")


func _setup_camera() -> void:
cam = Camera3D.new()
cam.fov = 62.0
cam.near = 0.2
cam.far = clampf(opt_view_distance, 250.0, 2200.0)
add_child(cam)
cam.make_current()


func _make_panel_material(tc: Color) -> ShaderMaterial:
var sm: ShaderMaterial = ShaderMaterial.new()
sm.shader = PANEL_KEY_SHADER
sm.set_shader_parameter("key_color_srgb", Vector3(tc.r, tc.g, tc.b))
sm.set_shader_parameter("key_threshold", 0.06)
return sm


func _build_panel2_overlay() -> void:
var day_path: String = str(panel_data["day_image"])
var tc: Color = panel_data["transparent_color"] as Color
var img: Image = BveIO.load_image_fast(day_path, 1280, false)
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

var draw_w: float = vp_size.x
var draw_h: float = tex_h * (draw_w / maxf(1.0, tex_w))
if draw_h > vp_size.y * 1.15:
draw_h = vp_size.y
draw_w = tex_w * (draw_h / maxf(1.0, tex_h))
var scale_f: float = draw_w / maxf(1.0, float(panel_data["resolution"]))
var panel_left: float = (vp_size.x - draw_w) * 0.5
var panel_top: float = vp_size.y - draw_h

var bg: TextureRect = TextureRect.new()
bg.texture = tex
bg.material = _make_panel_material(tc)
bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
bg.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
bg.position = Vector2(panel_left, panel_top)
bg.size = Vector2(draw_w, draw_h)
panel_root.add_child(bg)

var src_to_draw_x: float = draw_w / maxf(1.0, tex_w)
var src_to_draw_y: float = draw_h / maxf(1.0, tex_h)

panel_lamps.clear()
for lm_raw in (panel_data["pilot_lamps"] as Array):
var lm: Dictionary = lm_raw as Dictionary
var l_img_path: String = str(lm["day_image"])
if l_img_path == "":
continue
var l_img: Image = BveIO.load_image_fast(l_img_path, 512, false)
if l_img == null:
continue
var ltr: TextureRect = TextureRect.new()
ltr.texture = ImageTexture.create_from_image(l_img)
ltr.material = _make_panel_material(lm["transparent_color"] as Color)
ltr.mouse_filter = Control.MOUSE_FILTER_IGNORE
ltr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
var lloc: Vector2 = lm["location"] as Vector2
ltr.position = Vector2(panel_left + lloc.x * src_to_draw_x, panel_top + lloc.y * src_to_draw_y)
ltr.size = Vector2(float(l_img.get_width()) * scale_f, float(l_img.get_height()) * scale_f)
ltr.visible = false
panel_root.add_child(ltr)
panel_lamps.append({"node": ltr, "subject": str(lm["subject"])})

panel_needles.clear()
for n_raw in (panel_data["needles"] as Array):
var nd: Dictionary = n_raw as Dictionary
var n_img_path: String = str(nd["day_image"])
if n_img_path == "":
continue
var n_img: Image = BveIO.load_image_fast(n_img_path, 512, false)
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
tr.material = _make_panel_material(nd["transparent_color"] as Color)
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
lbl_title.text = "NRS v0.3.1"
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
var in_cab: bool = (cam_mode == 0)
if panel_root != null:
panel_root.visible = panel_enabled and in_cab
if cab_3d_node != null:
cab_3d_node.visible = panel_enabled and in_cab
if not train_cars.is_empty():
var lead_body: MeshInstance3D = (train_cars[0] as Dictionary)["body"] as MeshInstance3D
if lead_body != null:
lead_body.visible = not in_cab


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
if chunk_timer >= 0.25:
chunk_timer = 0.0
_update_chunk_visibility(false)


func _update_train_transform() -> void:
if train_cars.is_empty():
return
for c_raw in train_cars:
var cd: Dictionary = c_raw as Dictionary
var cn: Node3D = cd["node"] as Node3D
var car_s: float = train_s - float(cd["offset_s"])
if use_real_route and not track_frames.is_empty():
var fr: Dictionary = BveRoute.sample_frame(track_frames, car_s)
cn.transform = Transform3D(fr["basis"] as Basis, fr["pos"] as Vector3)
else:
cn.position = Vector3(0.0, 0.0, car_s)
cn.rotation = Vector3.ZERO


func _update_chunk_visibility(force_sync: bool) -> void:
if not use_real_route or chunk_specs.is_empty():
return
var load_dist: float = opt_view_distance + 150.0
var unload_dist: float = opt_view_distance + 400.0

var to_unload: Array = []
for cid_raw in route_chunks.keys():
var cid: int = int(cid_raw)
var center_s: float = (float(cid) + 0.5) * CHUNK_SIZE
if absf(center_s - train_s) > unload_dist:
to_unload.append(cid)
for u_cid_raw in to_unload:
var u_cid: int = int(u_cid_raw)
var old_n: Node3D = route_chunks[u_cid] as Node3D
if old_n != null:
old_n.queue_free()
route_chunks.erase(u_cid)

var pending: Array = []
for cid_s_raw in chunk_specs.keys():
var cid_s: int = int(cid_s_raw)
if route_chunks.has(cid_s):
continue
var c_dist: float = absf(((float(cid_s) + 0.5) * CHUNK_SIZE) - train_s)
if c_dist <= load_dist:
pending.append({"cid": cid_s, "dist": c_dist})
if pending.is_empty():
return
pending.sort_custom(_sort_chunk_dist)
var limit: int = 12 if force_sync else MAX_CHUNKS_PER_TICK
var count: int = mini(pending.size(), limit)
for idx in range(count):
_instantiate_chunk(int((pending[idx] as Dictionary)["cid"]))


func _update_camera(delta: float) -> void:
if cam == null or train_cars.is_empty():
return
var lead_node: Node3D = (train_cars[0] as Dictionary)["node"] as Node3D
var xf: Transform3D = lead_node.transform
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
cam.look_at(target, up_v if cam_mode == 0 else Vector3.UP)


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
node.rotation = lerpf(float(nd["initial_angle"]), float(nd["last_angle"]), t)
for lm_raw in panel_lamps:
var lentry: Dictionary = lm_raw as Dictionary
var lnode: TextureRect = lentry["node"] as TextureRect
var lsubj: String = str(lentry["subject"])
if lsubj == "door":
lnode.visible = (speed_ms < 0.05)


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
lbl_dist.text = "Dist: %.0f / %.0f m  |  %d FPS  |  %dc/%dch" % [
train_s - min_s, max_s - min_s, Engine.get_frames_per_second(), train_cars.size(), route_chunks.size()
]

var next_sta: String = "-"
for s_raw in stations:
var sd: Dictionary = s_raw as Dictionary
var ss: float = float(sd["s"])
if ss >= train_s - 5.0:
next_sta = "%s (%.0f m)" % [str(sd["name"]), maxf(0.0, ss - train_s)]
break
lbl_station.text = "Next Sta: " + next_sta


static func _sort_chunk_dist(a: Dictionary, b: Dictionary) -> bool:
return float(a["dist"]) < float(b["dist"])
