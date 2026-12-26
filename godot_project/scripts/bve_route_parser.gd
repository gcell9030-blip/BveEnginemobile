extends RefCounted

const BveIO = preload("res://scripts/bve_io.gd")


static func _split_csv_route_line(raw: String) -> PackedStringArray:
var out: PackedStringArray = PackedStringArray()
var s: String = raw.strip_edges()
if s == "" or s.begins_with(";"):
return out
var buf: String = ""
var in_q: bool = false
var n: int = s.length()
for i in range(n):
var ch: String = s.substr(i, 1)
if ch == "\"":
in_q = not in_q
buf += ch
elif ch == "," and not in_q:
var cell: String = buf.strip_edges()
if cell.begins_with(";"):
return out
if cell != "":
out.append(cell)
buf = ""
else:
buf += ch
var last_cell: String = buf.strip_edges()
if not last_cell.begins_with(";") and last_cell != "":
out.append(last_cell)
return out


static func _strip_inline_semi(s: String) -> String:
var idx: int = s.find(";")
if idx >= 0:
return s.substr(0, idx).strip_edges()
return s.strip_edges()


static func _parse_dir_val(s: String, fallback: int = 0) -> int:
var t: String = s.strip_edges().to_lower()
if t == "l" or t == "left":
return -1
if t == "r" or t == "right":
return 1
return BveIO.to_int(t, fallback)


static func _apply_macros(line: String, subs: Dictionary) -> String:
if not line.contains("$"):
return line
var cur: String = line
var _pass: int = 0
while _pass < 16 and cur.contains("$"):
var changed: bool = false
var low: String = cur.to_lower()
var search_from: int = 0
while true:
var sub_pos: int = low.find("$sub(", search_from)
if sub_pos < 0:
break
var close_p: int = cur.find(")", sub_pos + 5)
if close_p <= sub_pos + 5:
break
var key: String = cur.substr(sub_pos + 5, close_p - sub_pos - 5).strip_edges().to_lower()
if subs.has(key):
var rep: String = str(subs[key])
cur = cur.substr(0, sub_pos) + rep + cur.substr(close_p + 1)
changed = true
break
search_from = close_p + 1
low = cur.to_lower()
var chr_from: int = 0
while true:
var chr_pos: int = low.find("$chr(", chr_from)
if chr_pos < 0:
break
var close_c: int = cur.find(")", chr_pos + 5)
if close_c <= chr_pos + 5:
break
var code_str: String = cur.substr(chr_pos + 5, close_c - chr_pos - 5).strip_edges()
if code_str.is_valid_int():
var code_v: int = code_str.to_int()
if code_v >= 0 and code_v <= 65535:
cur = cur.substr(0, chr_pos) + String.chr(code_v) + cur.substr(close_c + 1)
changed = true
break
chr_from = close_c + 1
if not changed:
break
_pass += 1
return cur


static func _try_parse_sub_def(line: String, subs: Dictionary) -> bool:
var trimmed: String = line.strip_edges()
var low: String = trimmed.to_lower()
if not low.begins_with("$sub"):
return false
var rest: String = trimmed.substr(4).strip_edges()
if not rest.begins_with("("):
return false
var close_p: int = rest.find(")")
if close_p < 1:
return false
var after: String = rest.substr(close_p + 1).strip_edges()
if not after.begins_with("="):
return false
var key: String = rest.substr(1, close_p - 1).strip_edges().to_lower()
var val_raw: String = after.substr(1).strip_edges()
subs[key] = _apply_macros(val_raw, subs)
return true


static func _shift_pos_prefix(raw_line: String, offset: float) -> String:
if absf(offset) < 0.0001:
return raw_line
var s: String = raw_line.strip_edges()
if s == "" or s.begins_with(";"):
return raw_line
var comma: int = s.find(",")
var first_tok: String = s if comma < 0 else s.substr(0, comma)
var ft: String = first_tok.strip_edges()
if ft.is_valid_float() or ft.is_valid_int():
var nv: float = ft.to_float() + offset
if comma < 0:
return str(nv)
return str(nv) + s.substr(comma)
return raw_line


static func _expand_route_file(file_path: String, out_lines: PackedStringArray, subs: Dictionary, visited: Array, depth: int, pos_offset: float) -> void:
if depth > 10 or file_path == "" or not FileAccess.file_exists(file_path):
return
var norm_fp: String = file_path.to_lower()
if visited.has(norm_fp):
return
var text: String = BveIO.read_text_bve(file_path)
if text == "":
return
visited.append(norm_fp)
var base_dir: String = file_path.get_base_dir()
var lines: PackedStringArray = text.split("\n")
for raw in lines:
var trimmed: String = raw.strip_edges()
if trimmed == "" or trimmed.begins_with(";"):
continue
if _try_parse_sub_def(trimmed, subs):
continue
var expanded_line: String = _apply_macros(trimmed, subs)
var low_ex: String = expanded_line.to_lower()
if low_ex.begins_with("$include"):
var after_inc: String = expanded_line.substr(8).strip_edges()
if after_inc.begins_with("("):
var close_p: int = after_inc.find(")")
if close_p > 1:
var inc_body: String = after_inc.substr(1, close_p - 1).strip_edges()
var inc_parts: PackedStringArray = inc_body.split(";")
var inc_rel: String = inc_parts[0].strip_edges()
var inc_off: float = BveIO.to_float(inc_parts[1], 0.0) if inc_parts.size() >= 2 else 0.0
var inc_abs: String = BveIO.resolve_ci(base_dir, inc_rel)
if inc_abs != "":
_expand_route_file(inc_abs, out_lines, subs, visited, depth + 1, pos_offset + inc_off)
continue
out_lines.append(_shift_pos_prefix(expanded_line, pos_offset))
visited.erase(norm_fp)


static func quick_preview(route_path: String) -> Dictionary:
var info: Dictionary = {"ok": false, "stations": 0, "max_pos": 0.0, "gauge_mm": 1067.0, "lines": 0}
if route_path == "" or not FileAccess.file_exists(route_path):
return info
var text: String = BveIO.read_text_bve(route_path)
if text == "":
return info
var lines: PackedStringArray = text.split("\n")
info["ok"] = true
info["lines"] = lines.size()
var st_cnt: int = 0
var max_p: float = 0.0
for raw in lines:
var l: String = raw.strip_edges()
if l == "" or l.begins_with(";"):
continue
var low: String = l.to_lower()
if low.contains(".sta ") or low.contains(".sta("):
st_cnt += 1
var first_tok: String = l.split(",")[0].strip_edges()
if first_tok.is_valid_float() or first_tok.is_valid_int():
var val: float = first_tok.to_float()
if val > max_p and val < 500000.0:
max_p = val
info["stations"] = st_cnt
info["max_pos"] = max_p
return info


static func parse_route(route_path: String) -> Dictionary:
var out: Dictionary = {
"ok": false,
"path": route_path,
"name": route_path.get_file(),
"object_root": "",
"gauge_m": 1.067,
"max_pos": 0.0,
"structures": {
"rail": {}, "ground": {}, "walll": {}, "wallr": {},
"dikel": {}, "diker": {}, "freeobj": {}, "pole": {},
"forml": {}, "formr": {}, "roofl": {}, "roofr": {},
},
"rail_events": [],
"curve_events": [],
"pitch_events": [],
"height_events": [],
"freeobjs": [],
"stations": [],
"stops": [],
"walls": [],
"dikes": [],
"poles": [],
"forms": [],
"fog": {"enabled": true, "start": 100.0, "end": 650.0, "color": Color(0.76, 0.84, 0.92)},
"errors": [],
"track_frames": [],
"macro_count": 0,
}
if route_path == "" or not FileAccess.file_exists(route_path):
(out["errors"] as Array).append("Route file not found")
return out

var obj_root: String = BveIO.find_object_root(route_path)
out["object_root"] = obj_root

var expanded: PackedStringArray = PackedStringArray()
var subs: Dictionary = {}
var visited: Array = []
_expand_route_file(route_path, expanded, subs, visited, 0, 0.0)
out["macro_count"] = subs.size()
if expanded.is_empty():
(out["errors"] as Array).append("Route file empty or unreadable")
return out

var current_ns: String = ""
var current_pos: float = 0.0
var max_pos: float = 0.0
var active_rail_types: Dictionary = {0: 0}
var rail_events: Array = out["rail_events"] as Array
var curve_events: Array = out["curve_events"] as Array
var pitch_events: Array = out["pitch_events"] as Array
var height_events: Array = out["height_events"] as Array
var freeobjs: Array = out["freeobjs"] as Array
var stations: Array = out["stations"] as Array
var stops: Array = out["stops"] as Array
var walls: Array = out["walls"] as Array
var dikes: Array = out["dikes"] as Array
var poles: Array = out["poles"] as Array
var forms: Array = out["forms"] as Array
var structs: Dictionary = out["structures"] as Dictionary

for raw in expanded:
var tokens: PackedStringArray = _split_csv_route_line(raw)
for tok_idx in range(tokens.size()):
var tok: String = tokens[tok_idx].strip_edges()
if tok == "":
continue
var tok_norm: String = tok.replace("\t", " ")
var low_tok: String = tok_norm.to_lower()
if low_tok.begins_with("with "):
current_ns = tok_norm.substr(5).strip_edges().to_lower()
continue
if tok.is_valid_float() or tok.is_valid_int():
var pv: float = tok.to_float()
if pv >= 0.0 and pv < 500000.0:
current_pos = pv
if pv > max_pos:
max_pos = pv
continue

var cmd_tok: String = tok_norm
if cmd_tok.begins_with("."):
cmd_tok = current_ns + cmd_tok

var cmd_full: String = ""
var arg_str: String = ""
var sp: int = cmd_tok.find(" ")
if sp >= 0:
cmd_full = cmd_tok.substr(0, sp).strip_edges()
arg_str = cmd_tok.substr(sp + 1).strip_edges()
else:
cmd_full = cmd_tok.strip_edges()

var cmd_name: String = cmd_full.to_lower()
var paren_arg: String = ""
var p_open: int = cmd_full.find("(")
if p_open >= 0:
var p_close: int = cmd_full.find(")", p_open)
cmd_name = cmd_full.substr(0, p_open).strip_edges().to_lower()
if p_close > p_open:
paren_arg = cmd_full.substr(p_open + 1, p_close - p_open - 1).strip_edges()

var args: PackedStringArray = PackedStringArray()
if cmd_name.begins_with("track.") or cmd_name == "route.gauge":
if paren_arg != "":
for pa in paren_arg.split(";"):
args.append(pa.strip_edges())
if arg_str != "":
for aa in arg_str.split(";"):
args.append(aa.strip_edges())
if arg_str == "" and paren_arg != "":
arg_str = paren_arg

if cmd_name == "route.gauge":
var g_str: String = args[0] if args.size() >= 1 else arg_str
if g_str != "":
var gm: float = BveIO.to_float(g_str, 1067.0)
if gm > 100.0:
out["gauge_m"] = gm * 0.001
elif cmd_name == "structure.rail":
(structs["rail"] as Dictionary)[BveIO.to_int(paren_arg, 0)] = BveIO.normalize_rel(_strip_inline_semi(arg_str))
elif cmd_name == "structure.ground":
(structs["ground"] as Dictionary)[BveIO.to_int(paren_arg, 0)] = BveIO.normalize_rel(_strip_inline_semi(arg_str))
elif cmd_name == "structure.walll":
(structs["walll"] as Dictionary)[BveIO.to_int(paren_arg, 0)] = BveIO.normalize_rel(_strip_inline_semi(arg_str))
elif cmd_name == "structure.wallr":
(structs["wallr"] as Dictionary)[BveIO.to_int(paren_arg, 0)] = BveIO.normalize_rel(_strip_inline_semi(arg_str))
elif cmd_name == "structure.dikel":
(structs["dikel"] as Dictionary)[BveIO.to_int(paren_arg, 0)] = BveIO.normalize_rel(_strip_inline_semi(arg_str))
elif cmd_name == "structure.diker":
(structs["diker"] as Dictionary)[BveIO.to_int(paren_arg, 0)] = BveIO.normalize_rel(_strip_inline_semi(arg_str))
elif cmd_name == "structure.freeobj":
(structs["freeobj"] as Dictionary)[BveIO.to_int(paren_arg, 0)] = BveIO.normalize_rel(_strip_inline_semi(arg_str))
elif cmd_name == "structure.forml":
(structs["forml"] as Dictionary)[BveIO.to_int(paren_arg, 0)] = BveIO.normalize_rel(_strip_inline_semi(arg_str))
elif cmd_name == "structure.formr":
(structs["formr"] as Dictionary)[BveIO.to_int(paren_arg, 0)] = BveIO.normalize_rel(_strip_inline_semi(arg_str))
elif cmd_name == "structure.roofl":
(structs["roofl"] as Dictionary)[BveIO.to_int(paren_arg, 0)] = BveIO.normalize_rel(_strip_inline_semi(arg_str))
elif cmd_name == "structure.roofr":
(structs["roofr"] as Dictionary)[BveIO.to_int(paren_arg, 0)] = BveIO.normalize_rel(_strip_inline_semi(arg_str))
elif cmd_name == "structure.pole":
var pp: PackedStringArray = paren_arg.split(";")
var p_idx: int = BveIO.to_int(pp[1], 0) if pp.size() >= 2 else BveIO.to_int(paren_arg, 0)
(structs["pole"] as Dictionary)[p_idx] = BveIO.normalize_rel(_strip_inline_semi(arg_str))
elif cmd_name == "track.railtype":
var r_idx: int = BveIO.to_int(args[0], 0) if args.size() >= 1 else 0
var r_type: int = BveIO.to_int(args[1], 0) if args.size() >= 2 else 0
active_rail_types[r_idx] = r_type
rail_events.append({"s": current_pos, "rail": r_idx, "kind": "type", "type": r_type})
elif cmd_name == "track.rail" or cmd_name == "track.railstart":
var r_i: int = BveIO.to_int(args[0], 0) if args.size() >= 1 else 0
var rx: float = BveIO.to_float(args[1], 0.0) if args.size() >= 2 else 0.0
var ry: float = BveIO.to_float(args[2], 0.0) if args.size() >= 3 else 0.0
var rt: int = int(active_rail_types.get(r_i, 0))
if args.size() >= 4 and args[3] != "":
rt = BveIO.to_int(args[3], rt)
active_rail_types[r_i] = rt
rail_events.append({"s": current_pos, "rail": r_i, "kind": "pos", "x": rx, "y": ry, "type": rt})
elif cmd_name == "track.railend":
var re_i: int = BveIO.to_int(args[0], 0) if args.size() >= 1 else 0
rail_events.append({"s": current_pos, "rail": re_i, "kind": "end"})
elif cmd_name == "track.curve":
var rad: float = BveIO.to_float(args[0], 0.0) if args.size() >= 1 else 0.0
var cant_mm: float = BveIO.to_float(args[1], 0.0) if args.size() >= 2 else 0.0
curve_events.append({"s": current_pos, "radius": rad, "cant_mm": cant_mm})
elif cmd_name == "track.pitch":
var permille: float = BveIO.to_float(args[0], 0.0) if args.size() >= 1 else 0.0
pitch_events.append({"s": current_pos, "pitch": permille * 0.001})
elif cmd_name == "track.height":
height_events.append({"s": current_pos, "y": BveIO.to_float(args[0], 0.0) if args.size() >= 1 else 0.0})
elif cmd_name == "track.freeobj":
var fr_rail: int = BveIO.to_int(args[0], 0) if args.size() >= 1 else 0
var fr_obj: int = BveIO.to_int(args[1], 0) if args.size() >= 2 else 0
var dx: float = BveIO.to_float(args[2], 0.0) if args.size() >= 3 else 0.0
var dy: float = BveIO.to_float(args[3], 0.0) if args.size() >= 4 else 0.0
var yaw: float = BveIO.to_float(args[4], 0.0) if args.size() >= 5 else 0.0
var ptc: float = BveIO.to_float(args[5], 0.0) if args.size() >= 6 else 0.0
var rll: float = BveIO.to_float(args[6], 0.0) if args.size() >= 7 else 0.0
freeobjs.append({"s": current_pos, "rail": fr_rail, "idx": fr_obj, "dx": dx, "dy": dy, "yaw": yaw, "pitch": ptc, "roll": rll})
elif cmd_name == "track.wall":
var wr_rail: int = BveIO.to_int(args[0], 0) if args.size() >= 1 else 0
var wr_dir: int = _parse_dir_val(args[1], 0) if args.size() >= 2 else 0
var wr_idx: int = BveIO.to_int(args[2], 0) if args.size() >= 3 else 0
walls.append({"s": current_pos, "rail": wr_rail, "dir": wr_dir, "idx": wr_idx})
elif cmd_name == "track.wallend":
walls.append({"s": current_pos, "rail": BveIO.to_int(args[0], 0) if args.size() >= 1 else 0, "end": true})
elif cmd_name == "track.dike":
var dk_rail: int = BveIO.to_int(args[0], 0) if args.size() >= 1 else 0
var dk_dir: int = _parse_dir_val(args[1], 0) if args.size() >= 2 else 0
var dk_idx: int = BveIO.to_int(args[2], 0) if args.size() >= 3 else 0
dikes.append({"s": current_pos, "rail": dk_rail, "dir": dk_dir, "idx": dk_idx})
elif cmd_name == "track.dikeend":
dikes.append({"s": current_pos, "rail": BveIO.to_int(args[0], 0) if args.size() >= 1 else 0, "end": true})
elif cmd_name == "track.pole":
var pl_rail: int = BveIO.to_int(args[0], 0) if args.size() >= 1 else 0
var pl_dir: int = _parse_dir_val(args[1], 0) if args.size() >= 2 else 0
var pl_int: float = BveIO.to_float(args[2], 25.0) if args.size() >= 3 else 25.0
var pl_type: int = BveIO.to_int(args[3], 0) if args.size() >= 4 else 0
poles.append({"s": current_pos, "rail": pl_rail, "dir": pl_dir, "interval": maxf(5.0, pl_int), "idx": pl_type})
elif cmd_name == "track.poleend":
poles.append({"s": current_pos, "rail": BveIO.to_int(args[0], 0) if args.size() >= 1 else 0, "end": true})
elif cmd_name == "track.form":
var fm_rail: int = BveIO.to_int(args[0], 0) if args.size() >= 1 else 0
var fm_dir: int = _parse_dir_val(args[1], 0) if args.size() >= 2 else 0
var fm_idx: int = BveIO.to_int(args[2], 0) if args.size() >= 3 else 0
var rf_idx: int = BveIO.to_int(args[3], -1) if args.size() >= 4 and args[3] != "" else -1
forms.append({"s": current_pos, "rail": fm_rail, "dir": fm_dir, "form_idx": fm_idx, "roof_idx": rf_idx})
elif cmd_name == "track.sta":
var s_name: String = args[0].strip_edges().trim_prefix("\"").trim_suffix("\"") if args.size() >= 1 and args[0] != "" else "Station"
var arr: String = args[1].strip_edges() if args.size() >= 2 else ""
var dep: String = args[2].strip_edges() if args.size() >= 3 else ""
stations.append({"s": current_pos, "name": s_name, "arr": arr, "dep": dep})
elif cmd_name == "track.stop":
stops.append({"s": current_pos})
elif cmd_name == "track.fog":
if args.size() >= 2:
var fog_d: Dictionary = out["fog"] as Dictionary
var f_start: float = BveIO.to_float(args[0], 100.0)
var f_end: float = BveIO.to_float(args[1], 650.0)
fog_d["start"] = f_start
fog_d["end"] = f_end
if args.size() >= 5:
fog_d["color"] = Color(
clampf(BveIO.to_float(args[2], 190.0) / 255.0, 0.0, 1.0),
clampf(BveIO.to_float(args[3], 210.0) / 255.0, 0.0, 1.0),
clampf(BveIO.to_float(args[4], 235.0) / 255.0, 0.0, 1.0)
)

if max_pos < 25.0:
(out["errors"] as Array).append("No track length found in route")
return out

stations.sort_custom(_sort_by_s)
rail_events.sort_custom(_sort_by_s)
freeobjs.sort_custom(_sort_by_s)
walls.sort_custom(_sort_by_s)
dikes.sort_custom(_sort_by_s)
poles.sort_custom(_sort_by_s)
forms.sort_custom(_sort_by_s)

out["max_pos"] = max_pos
out["track_frames"] = _build_centerline(max_pos, curve_events, pitch_events, float(out["gauge_m"]))
out["ok"] = true
return out


static func _build_centerline(max_pos: float, curve_events: Array, pitch_events: Array, gauge_m: float) -> Array:
var step: float = 25.0
var n_steps: int = int(ceil(max_pos / step)) + 2
var c_idx: int = 0
var p_idx: int = 0
var cur_radius: float = 0.0
var cur_cant_mm: float = 0.0
var cur_pitch: float = 0.0

curve_events.sort_custom(_sort_by_s)
pitch_events.sort_custom(_sort_by_s)

var frames: Array = []
var px: float = 0.0
var py: float = 0.0
var pz: float = 0.0
var heading: float = 0.0

for i in range(n_steps):
var s: float = float(i) * step
while c_idx < curve_events.size() and float((curve_events[c_idx] as Dictionary)["s"]) <= s:
var ce: Dictionary = curve_events[c_idx] as Dictionary
cur_radius = float(ce["radius"])
cur_cant_mm = float(ce["cant_mm"])
c_idx += 1
while p_idx < pitch_events.size() and float((pitch_events[p_idx] as Dictionary)["s"]) <= s:
cur_pitch = float((pitch_events[p_idx] as Dictionary)["pitch"])
p_idx += 1

var cant_rad: float = 0.0
if absf(cur_cant_mm) > 0.1 and gauge_m > 0.2:
cant_rad = atan((cur_cant_mm * 0.001) / gauge_m)
var fwd: Vector3 = Vector3(-sin(heading), cur_pitch, cos(heading)).normalized()
var right: Vector3 = Vector3(-cos(heading), 0.0, -sin(heading)).normalized()
var up: Vector3 = right.cross(fwd).normalized()
var basis: Basis = Basis(right, up, fwd)
if absf(cant_rad) > 0.0005:
basis = basis.rotated(fwd, -cant_rad)
frames.append({
"s": s,
"pos": Vector3(px, py, pz),
"heading": heading,
"pitch": cur_pitch,
"cant": cant_rad,
"basis": basis,
"right": basis.x,
"up": basis.y,
"fwd": basis.z,
})
if absf(cur_radius) > 1.0:
var d_head: float = step / cur_radius
var mid_h: float = heading + d_head * 0.5
px -= sin(mid_h) * step
pz += cos(mid_h) * step
heading += d_head
else:
px -= sin(heading) * step
pz += cos(heading) * step
py += cur_pitch * step
return frames


static func sample_frame(frames: Array, s: float) -> Dictionary:
if frames.is_empty():
return {
"s": s,
"pos": Vector3(0.0, 0.0, s),
"pitch": 0.0,
"right": Vector3(-1.0, 0.0, 0.0),
"up": Vector3.UP,
"fwd": Vector3(0.0, 0.0, 1.0),
"basis": Basis(Vector3(-1.0, 0.0, 0.0), Vector3.UP, Vector3(0.0, 0.0, 1.0)),
}
if s < 0.0:
var f0: Dictionary = frames[0] as Dictionary
var fwd0: Vector3 = f0["fwd"] as Vector3
var pos0: Vector3 = (f0["pos"] as Vector3) + fwd0 * s
return {
"s": s,
"pos": pos0,
"pitch": float(f0["pitch"]),
"right": f0["right"] as Vector3,
"up": f0["up"] as Vector3,
"fwd": fwd0,
"basis": f0["basis"] as Basis,
}
var max_idx: int = frames.size() - 1
var f_idx: float = clampf(s / 25.0, 0.0, float(max_idx))
var i0: int = int(floor(f_idx))
var i1: int = mini(i0 + 1, max_idx)
var t: float = f_idx - float(i0)
var a: Dictionary = frames[i0] as Dictionary
var b: Dictionary = frames[i1] as Dictionary
var pos: Vector3 = (a["pos"] as Vector3).lerp(b["pos"] as Vector3, t)
var fwd: Vector3 = (a["fwd"] as Vector3).lerp(b["fwd"] as Vector3, t).normalized()
var right: Vector3 = (a["right"] as Vector3).lerp(b["right"] as Vector3, t).normalized()
var up: Vector3 = right.cross(fwd).normalized()
return {
"s": s,
"pos": pos,
"pitch": lerpf(float(a["pitch"]), float(b["pitch"]), t),
"right": right,
"up": up,
"fwd": fwd,
"basis": Basis(right, up, fwd),
}


static func _sort_by_s(a: Dictionary, b: Dictionary) -> bool:
return float(a["s"]) < float(b["s"])
