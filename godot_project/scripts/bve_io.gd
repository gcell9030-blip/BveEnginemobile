extends RefCounted

# Directory listing cache: dir_path -> Dictionary(lower_name -> exact_name)
static var _dir_cache: Dictionary = {}
static var _resolve_cache: Dictionary = {}


static func clear_caches() -> void:
	_dir_cache.clear()
	_resolve_cache.clear()


static func normalize_rel(raw: String) -> String:
	var s: String = raw.strip_edges()
	if s.length() >= 2 and s.begins_with("\"") and s.ends_with("\""):
		s = s.substr(1, s.length() - 2)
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
	for _i in range(5):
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
	# UTF-8 BOM
	var start: int = 0
	if n >= 3 and data[0] == 239 and data[1] == 187 and data[2] == 191:
		start = 3
	var body: PackedByteArray = data.slice(start, n) if start > 0 else data
	# Preserve ASCII cleanly even if comments contain Shift-JIS bytes
	var out_utf8: String = body.get_string_from_utf8()
	if out_utf8 != "" and not out_utf8.contains(String.chr(65533)):
		return out_utf8.replace("\r\n", "\n").replace("\r", "\n")
	# Byte-safe fallback: keep printable ASCII and whitespace, replace high bytes with '?'
	var clean: PackedByteArray = PackedByteArray()
	clean.resize(body.size())
	var w: int = 0
	for i in range(body.size()):
		var b: int = body[i]
		if b == 13:
			continue
		if b == 10 or b == 9 or (b >= 32 and b <= 126):
			clean[w] = b
		else:
			clean[w] = 63
		w += 1
	clean.resize(w)
	return clean.get_string_from_ascii()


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


static func parse_hex_color(hex_str: String, fallback: Color = Color(0, 0, 1)) -> Color:
	var h: String = hex_str.strip_edges().trim_prefix("#")
	if h.length() == 6:
		return Color.from_string("#" + h, fallback)
	return fallback


static func load_image_with_key(abs_path: String, use_key: bool, key_color: Color, max_dim: int = 1024) -> Image:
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
	if use_key:
		if img.get_format() != Image.FORMAT_RGBA8:
			img.convert(Image.FORMAT_RGBA8)
		var kr: int = int(round(key_color.r * 255.0))
		var kg: int = int(round(key_color.g * 255.0))
		var kb: int = int(round(key_color.b * 255.0))
		var iw: int = img.get_width()
		var ih: int = img.get_height()
		var raw: PackedByteArray = img.get_data()
		var total_bytes: int = raw.size()
		var idx_b: int = 0
		while idx_b + 3 < total_bytes:
			var dr: int = absi(int(raw[idx_b]) - kr)
			var dg: int = absi(int(raw[idx_b + 1]) - kg)
			var db: int = absi(int(raw[idx_b + 2]) - kb)
			if (dr + dg + db) <= 12:
				raw[idx_b + 3] = 0
			idx_b += 4
		img = Image.create_from_data(iw, ih, false, Image.FORMAT_RGBA8, raw)
	return img
