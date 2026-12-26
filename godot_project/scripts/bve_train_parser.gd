extends RefCounted

const BveIO = preload("res://scripts/bve_io.gd")


static func parse_train_dat(train_dir: String) -> Dictionary:
var result: Dictionary = {
"ok": false,
"name": train_dir.get_file(),
"path": "",
"power_notches": 4,
"brake_notches": 8,
"handle_type": 0,
"car_length": 20.0,
"num_cars": 8,
"motor_cars": 4,
"trailer_cars": 4,
"cab_pos": Vector3(0.0, 2.72, 9.5),
"accel_curves": [],
"decel_service": 1.05,
"decel_eb": 1.45,
"drag_coeff": 0.0005,
"rolling_resist": 0.015,
"max_speed_ms": 27.78,
"bc_service_kpa": 392.0,
"bc_eb_kpa": 440.0,
"mr_min_kpa": 784.0,
"mr_max_kpa": 882.0,
"bp_normal_kpa": 490.0,
"has_panel2": false,
"has_panel_animated": false,
"has_extensions": false,
}
if train_dir == "":
return result
var td_path: String = BveIO.resolve_ci(train_dir, "train.dat")
if td_path == "":
return result
result["has_panel2"] = (BveIO.resolve_ci(train_dir, "panel2.cfg") != "")
result["has_panel_animated"] = (BveIO.resolve_ci(train_dir, "panel.animated") != "")
result["has_extensions"] = (BveIO.resolve_ci(train_dir, "extensions.cfg") != "")

var text: String = BveIO.read_text_bve(td_path)
if text == "":
return result

result["ok"] = true
result["path"] = td_path
var lines: PackedStringArray = text.split("\n")
var section: String = ""
var sec_vals: Array = []
var sections: Dictionary = {}

for raw_line in lines:
var line: String = BveIO.strip_comment(raw_line)
if line == "":
continue
if line.begins_with("#"):
if section != "":
sections[section] = sec_vals
section = line.to_upper()
sec_vals = []
else:
if section != "":
sec_vals.append(line)
if section != "":
sections[section] = sec_vals

if sections.has("#HANDLE"):
var h: Array = sections["#HANDLE"] as Array
if h.size() >= 1:
result["handle_type"] = BveIO.to_int(str(h[0]), 0)
if h.size() >= 2:
result["power_notches"] = maxi(1, BveIO.to_int(str(h[1]), 4))
if h.size() >= 3:
result["brake_notches"] = maxi(1, BveIO.to_int(str(h[2]), 8))

if sections.has("#CAR"):
var c: Array = sections["#CAR"] as Array
var m_cars: int = 4
var t_cars: int = 4
if c.size() >= 2:
m_cars = maxi(0, BveIO.to_int(str(c[1]), 4))
if c.size() >= 4:
t_cars = maxi(0, BveIO.to_int(str(c[3]), 4))
if c.size() >= 5:
var cl: float = BveIO.to_float(str(c[4]), 20.0)
if cl >= 5.0 and cl <= 35.0:
result["car_length"] = cl
result["motor_cars"] = m_cars
result["trailer_cars"] = t_cars
result["num_cars"] = maxi(1, m_cars + t_cars)

if sections.has("#CAB"):
var cb: Array = sections["#CAB"] as Array
if cb.size() >= 3:
var cx: float = BveIO.to_float(str(cb[0]), 0.0) * 0.001
var cy: float = BveIO.to_float(str(cb[1]), 2600.0) * 0.001
var cz: float = BveIO.to_float(str(cb[2]), 9000.0) * 0.001
result["cab_pos"] = Vector3(-cx, clampf(cy, 1.2, 4.5), cz)

if sections.has("#PERFORMANCE"):
var p: Array = sections["#PERFORMANCE"] as Array
if p.size() >= 1:
var dec_kmh: float = BveIO.to_float(str(p[0]), 3.8)
if dec_kmh > 0.2:
result["decel_service"] = dec_kmh / 3.6
result["decel_eb"] = (dec_kmh * 1.4) / 3.6
if p.size() >= 3:
result["rolling_resist"] = clampf(BveIO.to_float(str(p[2]), 0.015), 0.001, 0.2)
if p.size() >= 4:
result["drag_coeff"] = clampf(BveIO.to_float(str(p[3]), 0.0005), 0.0, 0.01)

if sections.has("#ACCELERATION"):
var a_lines: Array = sections["#ACCELERATION"] as Array
var curves: Array = []
var max_v2: float = 0.0
for al in a_lines:
var parts: PackedStringArray = str(al).split(",")
if parts.size() >= 4:
var a0_ms: float = BveIO.to_float(parts[0], 2.5) / 3.6
var a1_ms: float = BveIO.to_float(parts[1], 2.0) / 3.6
var v1_ms: float = BveIO.to_float(parts[2], 30.0) / 3.6
var v2_ms: float = BveIO.to_float(parts[3], 60.0) / 3.6
var e_exp: float = 1.0
if parts.size() >= 5:
e_exp = BveIO.to_float(parts[4], 1.0)
if v2_ms > max_v2:
max_v2 = v2_ms
curves.append({
"a0": maxf(0.1, a0_ms),
"a1": maxf(0.05, a1_ms),
"v1": maxf(1.0, v1_ms),
"v2": maxf(2.0, v2_ms),
"e": clampf(e_exp, 0.2, 4.0),
})
result["accel_curves"] = curves
if max_v2 > 20.0:
result["max_speed_ms"] = clampf(max_v2 * 1.15, 27.78, 45.0)

if sections.has("#PRESSURE"):
var pr: Array = sections["#PRESSURE"] as Array
if pr.size() >= 1:
result["bc_service_kpa"] = BveIO.to_float(str(pr[0]), 392.0)
if pr.size() >= 2:
result["bc_eb_kpa"] = BveIO.to_float(str(pr[1]), 440.0)
if pr.size() >= 3:
result["mr_min_kpa"] = BveIO.to_float(str(pr[2]), 784.0)
if pr.size() >= 4:
result["mr_max_kpa"] = BveIO.to_float(str(pr[3]), 882.0)
if pr.size() >= 5:
result["bp_normal_kpa"] = BveIO.to_float(str(pr[4]), 490.0)

return result


static func compute_power_accel(train_data: Dictionary, notch: int, speed_ms: float) -> float:
var max_p: int = int(train_data["power_notches"])
var n_idx: int = clampi(notch, 1, max_p) - 1
var curves: Array = train_data["accel_curves"] as Array
if curves.is_empty():
return (float(n_idx + 1) / float(max_p)) * 0.95
var c: Dictionary = curves[mini(n_idx, curves.size() - 1)] as Dictionary
var a0: float = float(c["a0"])
var a1: float = float(c["a1"])
var v1: float = float(c["v1"])
var v2: float = float(c["v2"])
var e_exp: float = float(c["e"])
if speed_ms <= v1:
var t: float = clampf(speed_ms / v1, 0.0, 1.0)
return lerpf(a0, a1, t)
var ratio: float = v1 / maxf(speed_ms, 0.1)
if speed_ms <= v2:
return maxf(0.05, a1 * ratio)
return maxf(0.02, a1 * (v1 / maxf(v2, 0.1)) * pow(v2 / maxf(speed_ms, 0.1), e_exp))


static func parse_extensions_cfg(train_dir: String, default_car_len: float = 20.0) -> Dictionary:
var out: Dictionary = {"ok": false, "path": "", "cars": {}}
if train_dir == "":
return out
var ext_path: String = BveIO.resolve_ci(train_dir, "extensions.cfg")
if ext_path == "":
return out
var text: String = BveIO.read_text_bve(ext_path)
if text == "":
return out
out["path"] = ext_path
var cars: Dictionary = {}
var bogies: Dictionary = {}
var cur_sec: String = ""
for raw in text.split("\n"):
var line: String = BveIO.strip_comment(raw)
if line == "":
continue
if line.begins_with("[") and line.ends_with("]"):
cur_sec = line.substr(1, line.length() - 2).strip_edges().to_lower()
continue
var eq: int = line.find("=")
if eq <= 0:
continue
var k: String = line.substr(0, eq).strip_edges().to_lower()
var v: String = line.substr(eq + 1).strip_edges()
if cur_sec == "exterior":
if k.is_valid_int():
var idx: int = k.to_int()
var car_e: Dictionary = _ensure_car_entry(cars, idx, default_car_len)
car_e["object"] = BveIO.resolve_ci(train_dir, v)
elif cur_sec.begins_with("car") and cur_sec.length() > 3:
var idx_s: String = cur_sec.substr(3)
if idx_s.is_valid_int():
var cidx: int = idx_s.to_int()
var ce: Dictionary = _ensure_car_entry(cars, cidx, default_car_len)
if k == "object":
ce["object"] = BveIO.resolve_ci(train_dir, v)
elif k == "length":
var lv: float = BveIO.to_float(v, default_car_len)
if lv >= 4.0 and lv <= 35.0:
ce["length"] = lv
elif k == "reversed":
var rv: String = v.to_lower()
ce["reversed"] = (rv == "true" or rv == "1" or rv == "yes")
elif k == "axles":
var ap: PackedStringArray = v.split(",")
if ap.size() >= 2:
ce["axle_rear"] = BveIO.to_float(ap[0], -default_car_len * 0.34)
ce["axle_front"] = BveIO.to_float(ap[1], default_car_len * 0.34)
elif cur_sec.begins_with("bogie") and cur_sec.length() > 5:
var bidx_s: String = cur_sec.substr(5)
if bidx_s.is_valid_int():
var bidx: int = bidx_s.to_int()
if not bogies.has(bidx):
bogies[bidx] = {"object": "", "front": "", "rear": ""}
var be: Dictionary = bogies[bidx] as Dictionary
if k == "object":
be["object"] = BveIO.resolve_ci(train_dir, v)
elif k == "front":
be["front"] = BveIO.resolve_ci(train_dir, v)
elif k == "rear":
be["rear"] = BveIO.resolve_ci(train_dir, v)

for bk_raw in bogies.keys():
var bk: int = int(bk_raw)
if cars.has(bk):
var bd: Dictionary = bogies[bk] as Dictionary
var cd: Dictionary = cars[bk] as Dictionary
var bobj: String = str(bd["object"])
cd["bogie_front"] = str(bd["front"]) if str(bd["front"]) != "" else bobj
cd["bogie_rear"] = str(bd["rear"]) if str(bd["rear"]) != "" else bobj

out["cars"] = cars
out["ok"] = not cars.is_empty()
return out


static func _ensure_car_entry(cars: Dictionary, idx: int, default_len: float) -> Dictionary:
if not cars.has(idx):
cars[idx] = {
"index": idx,
"object": "",
"length": default_len,
"reversed": false,
"axle_rear": -default_len * 0.34,
"axle_front": default_len * 0.34,
"bogie_front": "",
"bogie_rear": "",
}
return cars[idx] as Dictionary


static func parse_panel_animated(train_dir: String) -> Dictionary:
var out: Dictionary = {"ok": false, "path": ""}
if train_dir == "":
return out
var p_path: String = BveIO.resolve_ci(train_dir, "panel.animated")
if p_path == "":
return out
out["ok"] = true
out["path"] = p_path
return out


static func parse_panel2(train_dir: String) -> Dictionary:
var out: Dictionary = {
"ok": false,
"path": "",
"resolution": 1024.0,
"left": 0.0,
"right": 1024.0,
"top": 0.0,
"bottom": 768.0,
"day_image": "",
"transparent_color": Color(0.0, 0.0, 1.0),
"needles": [],
"pilot_lamps": [],
}
if train_dir == "":
return out
var p2_path: String = BveIO.resolve_ci(train_dir, "panel2.cfg")
if p2_path == "":
return out
var text: String = BveIO.read_text_bve(p2_path)
if text == "":
return out

out["path"] = p2_path
var lines: PackedStringArray = text.split("\n")
var cur_sec: String = ""
var cur_kv: Dictionary = {}
var needles: Array = []
var lamps: Array = []
var found_this: bool = false

for raw in lines:
var line: String = BveIO.strip_comment(raw)
if line == "":
continue
if line.begins_with("[") and line.ends_with("]"):
if cur_sec == "this":
found_this = true
_apply_this_section(out, train_dir, cur_kv)
elif cur_sec == "needle":
needles.append(_parse_needle(train_dir, cur_kv))
elif cur_sec == "pilotlamp":
lamps.append(_parse_lamp(train_dir, cur_kv))
cur_sec = line.substr(1, line.length() - 2).strip_edges().to_lower()
cur_kv = {}
else:
var eq: int = line.find("=")
if eq > 0:
var k: String = line.substr(0, eq).strip_edges().to_lower()
var v: String = line.substr(eq + 1).strip_edges()
cur_kv[k] = v

if cur_sec == "this":
found_this = true
_apply_this_section(out, train_dir, cur_kv)
elif cur_sec == "needle":
needles.append(_parse_needle(train_dir, cur_kv))
elif cur_sec == "pilotlamp":
lamps.append(_parse_lamp(train_dir, cur_kv))

out["needles"] = needles
out["pilot_lamps"] = lamps
out["ok"] = found_this and (str(out["day_image"]) != "")
return out


static func _apply_this_section(out: Dictionary, train_dir: String, kv: Dictionary) -> void:
if kv.has("resolution"):
out["resolution"] = maxf(64.0, BveIO.to_float(str(kv["resolution"]), 1024.0))
if kv.has("left"):
out["left"] = BveIO.to_float(str(kv["left"]), 0.0)
if kv.has("right"):
out["right"] = BveIO.to_float(str(kv["right"]), float(out["resolution"]))
if kv.has("top"):
out["top"] = BveIO.to_float(str(kv["top"]), 0.0)
if kv.has("bottom"):
out["bottom"] = BveIO.to_float(str(kv["bottom"]), 768.0)
if kv.has("transparentcolor"):
out["transparent_color"] = BveIO.parse_color_bve(str(kv["transparentcolor"]), Color(0, 0, 1))
if kv.has("daytimeimage"):
out["day_image"] = BveIO.resolve_ci(train_dir, str(kv["daytimeimage"]))


static func _parse_needle(train_dir: String, kv: Dictionary) -> Dictionary:
var loc: Vector2 = _parse_vec2(str(kv.get("location", "0,0")))
var orig: Vector2 = _parse_vec2(str(kv.get("origin", "0,0")))
var d_img: String = ""
if kv.has("daytimeimage"):
d_img = BveIO.resolve_ci(train_dir, str(kv["daytimeimage"]))
var tc: Color = BveIO.parse_color_bve(str(kv.get("transparentcolor", "#0000FF")), Color(0, 0, 1))
var subj: String = str(kv.get("subject", "")).to_lower()
return {
"subject": subj,
"location": loc,
"origin": orig,
"has_origin": kv.has("origin"),
"day_image": d_img,
"transparent_color": tc,
"radius": BveIO.to_float(str(kv.get("radius", "0")), 0.0),
"min_val": BveIO.to_float(str(kv.get("minimum", "0")), 0.0),
"max_val": BveIO.to_float(str(kv.get("maximum", "120")), 120.0),
"initial_angle": BveIO.to_float(str(kv.get("initialangle", "-2.0")), -2.0),
"last_angle": BveIO.to_float(str(kv.get("lastangle", "2.0")), 2.0),
"layer": BveIO.to_int(str(kv.get("layer", "1")), 1),
}


static func _parse_lamp(train_dir: String, kv: Dictionary) -> Dictionary:
var loc: Vector2 = _parse_vec2(str(kv.get("location", "0,0")))
var d_img: String = ""
if kv.has("daytimeimage"):
d_img = BveIO.resolve_ci(train_dir, str(kv["daytimeimage"]))
return {
"subject": str(kv.get("subject", "")).to_lower(),
"location": loc,
"day_image": d_img,
"transparent_color": BveIO.parse_color_bve(str(kv.get("transparentcolor", "#0000FF")), Color(0, 0, 1)),
"layer": BveIO.to_int(str(kv.get("layer", "1")), 1),
}


static func _parse_vec2(s: String) -> Vector2:
var p: PackedStringArray = s.split(",")
if p.size() >= 2:
return Vector2(BveIO.to_float(p[0], 0.0), BveIO.to_float(p[1], 0.0))
return Vector2.ZERO
