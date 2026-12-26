extends RefCounted

const CP932_PATH: String = "res://assets/cp932.bin"
const CP932_EXPECTED_SIZE: int = 23192

static var _dir_cache: Dictionary = {}
static var _resolve_cache: Dictionary = {}
static var _cp932_loaded: bool = false
static var _cp932_table: PackedByteArray = PackedByteArray()


static func clear_caches() -> void:
_dir_cache.clear()
_resolve_cache.clear()


static func _ensure_cp932() -> bool:
if _cp932_loaded:
return _cp932_table.size() == CP932_EXPECTED_SIZE
_cp932_loaded = true
if not FileAccess.file_exists(CP932_PATH):
push_warning("BveIO: missing " + CP932_PATH + ", falling back to ASCII")
return false
var f: FileAccess = FileAccess.open(CP932_PATH, FileAccess.READ)
if f == null:
return false
_cp932_table = f.get_buffer(f.get_length())
f.close()
if _cp932_table.size() != CP932_EXPECTED_SIZE:
push_warning("BveIO: invalid cp932.bin size: " + str(_cp932_table.size()))
_cp932_table = PackedByteArray()
return false
return true


static func normalize_rel(raw: String) -> String:
var s: String = raw.strip_edges()
if s.length() >= 2 and s.begins_with("\"") and s.ends_with("\""):
s = s.substr(1, s.length() - 2).strip_edges()
s = s.replace("\\", "/")
while s.begins_with("./"):
s = s.substr(2)
while s.begins_with("/"):
s = s.substr(1)
while "//" in s:
s = s.replace("//", "/")
return s


static func _get_dir_map(dir_path: String) -> Dictionary:
if _dir_cache.has(dir_path):
return _dir_cache[dir_path] as Dictionary
var map: Dictionary = {}
var d: DirAccess = DirAccess.open(dir_path)
if d != null:
d.list_dir_begin()
var entry: String = d.get_next()
while entry != "":
if entry != "." and entry != "..":
map[entry.to_lower()] = entry
entry = d.get_next()
d.list_dir_end()
_dir_cache[dir_path] = map
return map


static func resolve_ci(base_dir: String, rel_path: String) -> String:
if base_dir == "" or rel_path == "":
return ""
var norm: String = normalize_rel(rel_path)
if norm == "":
return ""
var cache_key: String = base_dir + "|" + norm.to_lower()
if _resolve_cache.has(cache_key):
return str(_resolve_cache[cache_key])

var direct: String = base_dir.path_join(norm)
if FileAccess.file_exists(direct) or DirAccess.dir_exists_absolute(direct):
_resolve_cache[cache_key] = direct
return direct

var parts: PackedStringArray = norm.split("/", false)
var cur: String = base_dir
for part in parts:
if part == ".":
continue
if part == "..":
cur = cur.get_base_dir()
continue
var exact_try: String = cur.path_join(part)
if FileAccess.file_exists(exact_try) or DirAccess.dir_exists_absolute(exact_try):
cur = exact_try
continue
var map: Dictionary = _get_dir_map(cur)
var key: String = part.to_lower()
if map.has(key):
cur = cur.path_join(str(map[key]))
else:
_resolve_cache[cache_key] = ""
return ""
_resolve_cache[cache_key] = cur
return cur


static func find_child_dir_ci(parent_dir: String, target_name: String) -> String:
if parent_dir == "":
return ""
var direct: String = parent_dir.path_join(target_name)
if DirAccess.dir_exists_absolute(direct):
return direct
var map: Dictionary = _get_dir_map(parent_dir)
var key: String = target_name.to_lower()
if map.has(key):
var full: String = parent_dir.path_join(str(map[key]))
if DirAccess.dir_exists_absolute(full):
return full
return ""


static func find_object_root(route_file_path: String) -> String:
var cur: String = route_file_path.get_base_dir()
for _i in range(6):
if cur == "" or cur == "/":
break
var found: String = find_child_dir_ci(cur, "Object")
if found != "":
return found
var next_dir: String = cur.get_base_dir()
if next_dir == cur:
break
cur = next_dir
return route_file_path.get_base_dir()


static func decode_cp932(body: PackedByteArray) -> String:
var has_tbl: bool = _ensure_cp932()
var n: int = body.size()
var out: PackedByteArray = PackedByteArray()
out.resize(n * 3 + 4)
var w: int = 0
var i: int = 0
while i < n:
var b: int = body[i]
if b == 13:
if i + 1 < n and body[i + 1] == 10:
i += 1
out[w] = 10
w += 1
i += 1
continue
if b < 128:
out[w] = b
w += 1
i += 1
continue
if not has_tbl:
out[w] = 63
w += 1
i += 1
continue
var is_lead: bool = (b >= 129 and b <= 159) or (b >= 224 and b <= 252)
var cp: int = 63
if is_lead and i + 1 < n:
var tr: int = body[i + 1]
if tr >= 64 and tr <= 252 and tr != 127:
var lidx: int = (b - 129) if b <= 159 else (b - 224 + 31)
var off: int = 512 + (lidx * 189 + (tr - 64)) * 2
var mapped: int = _cp932_table.decode_u16(off)
if mapped != 0:
cp = mapped
i += 2
else:
i += 1
else:
var sb: int = _cp932_table.decode_u16(b * 2)
if sb != 0:
cp = sb
i += 1
if cp < 128:
out[w] = cp
w += 1
elif cp < 2048:
out[w] = 192 | (cp >> 6)
out[w + 1] = 128 | (cp & 63)
w += 2
else:
out[w] = 224 | (cp >> 12)
out[w + 1] = 128 | ((cp >> 6) & 63)
out[w + 2] = 128 | (cp & 63)
w += 3
out.resize(w)
return out.get_string_from_utf8()


static func read_text_bve(file_path: String) -> String:
if file_path == "" or not FileAccess.file_exists(file_path):
return ""
var f: FileAccess = FileAccess.open(file_path, FileAccess.READ)
if f == null:
return ""
var data: PackedByteArray = f.get_buffer(f.get_length())
f.close()
var n: int = data.size()
if n == 0:
return ""
# UTF-16 LE BOM
if n >= 2 and data[0] == 255 and data[1] == 254:
var sliced16: PackedByteArray = data.slice(2, n)
return sliced16.get_string_from_utf16().replace("\r\n", "\n").replace("\r", "\n")
# UTF-16 BE BOM
if n >= 2 and data[0] == 254 and data[1] == 255:
var body_be: PackedByteArray = data.slice(2, n)
var swapped: PackedByteArray = PackedByteArray()
var pairs: int = body_be.size() / 2
swapped.resize(pairs * 2)
for p in range(pairs):
swapped[p * 2] = body_be[p * 2 + 1]
swapped[p * 2 + 1] = body_be[p * 2]
return swapped.get_string_from_utf16().replace("\r\n", "\n").replace("\r", "\n")
# UTF-8 BOM
if n >= 3 and data[0] == 239 and data[1] == 187 and data[2] == 191:
var body8: PackedByteArray = data.slice(3, n)
return body8.get_string_from_utf8().replace("\r\n", "\n").replace("\r", "\n")
# Valid UTF-8 without BOM
var out_utf8: String = data.get_string_from_utf8()
if out_utf8 != "" and not out_utf8.contains(String.chr(65533)):
return out_utf8.replace("\r\n", "\n").replace("\r", "\n")
# Fallback to CP932 (Shift-JIS)
return decode_cp932(data)


static func check_dir_access(dir_path: String) -> Dictionary:
var info: Dictionary = {
"path": dir_path,
"exists": false,
"opened": false,
"error_code": -1,
"error_text": "",
"entries": 0,
}
if dir_path.strip_edges() == "":
info["error_text"] = "Empty path"
return info
info["exists"] = DirAccess.dir_exists_absolute(dir_path)
var d: DirAccess = DirAccess.open(dir_path)
if d == null:
var err: int = DirAccess.get_open_error()
info["error_code"] = err
info["error_text"] = error_string(err)
return info
info["opened"] = true
info["error_code"] = OK
info["error_text"] = "OK"
d.list_dir_begin()
var cnt: int = 0
var e: String = d.get_next()
while e != "":
if e != "." and e != "..":
cnt += 1
e = d.get_next()
d.list_dir_end()
info["entries"] = cnt
return info


static func strip_comment(line: String) -> String:
var semi: int = line.find(";")
if semi >= 0:
return line.substr(0, semi).strip_edges()
return line.strip_edges()


static func to_float(s: String, fallback: float = 0.0) -> float:
var t: String = s.strip_edges()
if t == "":
return fallback
if t.is_valid_float() or t.is_valid_int():
return t.to_float()
return fallback


static func to_int(s: String, fallback: int = 0) -> int:
var t: String = s.strip_edges()
if t == "":
return fallback
if t.is_valid_int():
return t.to_int()
if t.is_valid_float():
return int(round(t.to_float()))
return fallback


static func parse_hex_color(raw_str: String, fallback: Color = Color(0, 0, 1)) -> Color:
return parse_color_bve(raw_str, fallback)


static func parse_color_bve(raw_str: String, fallback: Color = Color(0, 0, 1)) -> Color:
var s: String = raw_str.strip_edges()
var semi: int = s.find(";")
if semi >= 0:
s = s.substr(0, semi).strip_edges()
if s.length() >= 2 and s.begins_with("\"") and s.ends_with("\""):
s = s.substr(1, s.length() - 2).strip_edges()
if s == "":
return fallback
if s.contains(","):
var parts: PackedStringArray = s.split(",")
if parts.size() >= 3:
var r: float = clampf(to_float(parts[0], fallback.r * 255.0) / 255.0, 0.0, 1.0)
var g: float = clampf(to_float(parts[1], fallback.g * 255.0) / 255.0, 0.0, 1.0)
var b: float = clampf(to_float(parts[2], fallback.b * 255.0) / 255.0, 0.0, 1.0)
return Color(r, g, b, 1.0)
return fallback
var h: String = s.trim_prefix("#")
if h.length() == 6 or h.length() == 3:
return Color.from_string("#" + h, fallback)
return fallback


static func load_image_fast(abs_path: String, max_dim: int = 512, gen_mipmaps: bool = false) -> Image:
if abs_path == "" or not FileAccess.file_exists(abs_path):
return null
var img: Image = Image.load_from_file(abs_path)
if img == null or img.is_empty():
return null
var w: int = img.get_width()
var h: int = img.get_height()
if max_dim > 0 and (w > max_dim or h > max_dim):
var scale_f: float = float(max_dim) / float(maxi(w, h))
img.resize(maxi(1, int(round(float(w) * scale_f))), maxi(1, int(round(float(h) * scale_f))), Image.INTERPOLATE_BILINEAR)
if gen_mipmaps and not img.has_mipmaps():
img.generate_mipmaps()
return img


static func load_image_with_key(abs_path: String, _use_key: bool, _key_color: Color, max_dim: int = 1024) -> Image:
return load_image_fast(abs_path, max_dim, false)
