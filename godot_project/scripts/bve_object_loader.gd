extends RefCounted

const BveIO = preload("res://scripts/bve_io.gd")

static var _mesh_cache: Dictionary = {}
static var _tex_cache: Dictionary = {}


static func clear_caches() -> void:
	_mesh_cache.clear()
	_tex_cache.clear()


static func load_object(abs_path: String) -> ArrayMesh:
	if abs_path == "" or not FileAccess.file_exists(abs_path):
		return null
	if _mesh_cache.has(abs_path):
		return _mesh_cache[abs_path] as ArrayMesh
	var low: String = abs_path.to_lower()
	var mesh: ArrayMesh = null
	if low.ends_with(".b3d"):
		mesh = _load_b3d(abs_path)
	elif low.ends_with(".csv"):
		mesh = _load_csv(abs_path)
	elif low.ends_with(".animated"):
		mesh = _load_animated_static(abs_path)
	_mesh_cache[abs_path] = mesh
	return mesh


static func _load_animated_static(abs_path: String) -> ArrayMesh:
	var text: String = BveIO.read_text_bve(abs_path)
	if text == "":
		return null
	var base_dir: String = abs_path.get_base_dir()
	var lines: PackedStringArray = text.split("\n")
	var in_obj: bool = false
	var state_rel: String = ""
	for raw in lines:
		var line: String = BveIO.strip_comment(raw)
		if line == "":
			continue
		if line.begins_with("["):
			if in_obj and state_rel != "":
				break
			in_obj = (line.to_lower() == "[object]")
			continue
		if in_obj:
			var eq: int = line.find("=")
			if eq > 0:
				var k: String = line.substr(0, eq).strip_edges().to_lower()
				var v: String = line.substr(eq + 1).strip_edges()
				if k == "states":
					var first: String = v.split(",")[0].strip_edges()
					if first != "":
						state_rel = first
						break
	if state_rel == "":
		return null
	var target: String = BveIO.resolve_ci(base_dir, state_rel)
	if target == "" or target == abs_path:
		return null
	return load_object(target)


static func _new_builder() -> Dictionary:
	return {
		"verts": [],
		"norms": [],
		"uvs": [],
		"faces": [],
		"tex": "",
		"use_key": false,
		"key_color": Color(0, 0, 1),
		"color": Color(1, 1, 1, 1),
		"emissive": Color(0, 0, 0),
	}


static func _commit_builder(b: Dictionary, base_dir: String, mesh: ArrayMesh) -> void:
	var faces: Array = b["faces"] as Array
	if faces.is_empty():
		return
	var verts: Array = b["verts"] as Array
	var norms: Array = b["norms"] as Array
	var uvs: Array = b["uvs"] as Array
	var st: SurfaceTool = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	var col: Color = b["color"] as Color
	var mat: StandardMaterial3D = _make_material(base_dir, str(b["tex"]), bool(b["use_key"]), b["key_color"] as Color, col, b["emissive"] as Color)
	st.set_material(mat)

	var tri_count: int = 0
	for f_raw in faces:
		var idxs: Array = f_raw as Array
		if idxs.size() < 3:
			continue
		var i0: int = int(idxs[0])
		if i0 < 0 or i0 >= verts.size():
			continue
		for k in range(1, idxs.size() - 1):
			var i1: int = int(idxs[k])
			var i2: int = int(idxs[k + 1])
			if i1 < 0 or i1 >= verts.size() or i2 < 0 or i2 >= verts.size():
				continue
			for vi in [i0, i1, i2]:
				var uv_val: Vector2 = uvs[vi] as Vector2 if vi < uvs.size() else Vector2.ZERO
				var nm_val: Vector3 = norms[vi] as Vector3 if vi < norms.size() else Vector3.ZERO
				st.set_uv(uv_val)
				if nm_val.length_squared() > 0.001:
					st.set_normal(nm_val.normalized())
				st.add_vertex(verts[vi] as Vector3)
			tri_count += 1

	if tri_count > 0:
		var has_norms: bool = false
		for nv in norms:
			if (nv as Vector3).length_squared() > 0.001:
				has_norms = true
				break
		if not has_norms:
			st.generate_normals()
		st.commit(mesh)


static func _make_material(base_dir: String, tex_rel: String, use_key: bool, key_color: Color, col: Color, emissive: Color) -> StandardMaterial3D:
	var mat: StandardMaterial3D = StandardMaterial3D.new()
	mat.albedo_color = col
	mat.roughness = 0.85
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	if emissive.r > 0.01 or emissive.g > 0.01 or emissive.b > 0.01:
		mat.emission_enabled = true
		mat.emission = emissive
	if col.a < 0.99:
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	if tex_rel != "":
		var resolved: String = BveIO.resolve_ci(base_dir, tex_rel)
		if resolved != "":
			var tkey: String = resolved + ("|k:" + key_color.to_html(false) if use_key else "|n")
			var tex: Texture2D = null
			if _tex_cache.has(tkey):
				tex = _tex_cache[tkey] as Texture2D
			else:
				var img: Image = BveIO.load_image_with_key(resolved, use_key, key_color, 1024)
				if img != null:
					tex = ImageTexture.create_from_image(img)
				_tex_cache[tkey] = tex
			if tex != null:
				mat.albedo_texture = tex
				mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
				if use_key:
					mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
					mat.alpha_scissor_threshold = 0.5
	return mat


static func _add_cube(b: Dictionary, hx: float, hy: float, hz: float) -> void:
	var verts: Array = b["verts"] as Array
	var norms: Array = b["norms"] as Array
	var uvs: Array = b["uvs"] as Array
	var faces: Array = b["faces"] as Array
	var base: int = verts.size()
	var pts: Array = [
		Vector3(hx, hy, -hz), Vector3(-hx, hy, -hz), Vector3(-hx, -hy, -hz), Vector3(hx, -hy, -hz),
		Vector3(hx, hy, hz), Vector3(-hx, hy, hz), Vector3(-hx, -hy, hz), Vector3(hx, -hy, hz),
	]
	for p in pts:
		verts.append(p)
		norms.append(Vector3.ZERO)
		uvs.append(Vector2.ZERO)
	var quads: Array = [
		[0, 1, 2, 3], [5, 4, 7, 6], [4, 0, 3, 7],
		[1, 5, 6, 2], [4, 5, 1, 0], [3, 2, 6, 7],
	]
	for q in quads:
		faces.append([base + int(q[0]), base + int(q[1]), base + int(q[2]), base + int(q[3])])


static func _add_cylinder(b: Dictionary, segs: int, r1: float, r2: float, h: float) -> void:
	var n: int = maxi(3, mini(segs, 24))
	var verts: Array = b["verts"] as Array
	var norms: Array = b["norms"] as Array
	var uvs: Array = b["uvs"] as Array
	var faces: Array = b["faces"] as Array
	var base: int = verts.size()
	var hh: float = h * 0.5
	for i in range(n):
		var ang: float = TAU * float(i) / float(n)
		var ca: float = cos(ang)
		var sa: float = sin(ang)
		verts.append(Vector3(-ca * r1, hh, sa * r1))
		norms.append(Vector3(-ca, 0.0, sa))
		uvs.append(Vector2(float(i) / float(n), 0.0))
		verts.append(Vector3(-ca * r2, -hh, sa * r2))
		norms.append(Vector3(-ca, 0.0, sa))
		uvs.append(Vector2(float(i) / float(n), 1.0))
	for i in range(n):
		var j: int = (i + 1) % n
		var t0: int = base + i * 2
		var b0: int = t0 + 1
		var t1: int = base + j * 2
		var b1: int = t1 + 1
		faces.append([t0, t1, b1, b0])


static func _transform_builder(b: Dictionary, xf: Transform3D) -> void:
	var verts: Array = b["verts"] as Array
	var norms: Array = b["norms"] as Array
	for i in range(verts.size()):
		verts[i] = xf * (verts[i] as Vector3)
		var nv: Vector3 = norms[i] as Vector3
		if nv.length_squared() > 0.001:
			norms[i] = (xf.basis * nv).normalized()


static func _scale_builder(b: Dictionary, sx: float, sy: float, sz: float) -> void:
	var verts: Array = b["verts"] as Array
	for i in range(verts.size()):
		var v: Vector3 = verts[i] as Vector3
		verts[i] = Vector3(v.x * sx, v.y * sy, v.z * sz)


static func _load_b3d(abs_path: String) -> ArrayMesh:
	var text: String = BveIO.read_text_bve(abs_path)
	if text == "":
		return null
	var base_dir: String = abs_path.get_base_dir()
	var mesh: ArrayMesh = ArrayMesh.new()
	var b: Dictionary = _new_builder()
	var has_b: bool = false
	var lines: PackedStringArray = text.split("\n")
	for raw in lines:
		var line: String = BveIO.strip_comment(raw)
		if line == "":
			continue
		var low: String = line.to_lower()
		if low == "[meshbuilder]":
			if has_b:
				_commit_builder(b, base_dir, mesh)
			b = _new_builder()
			has_b = true
			continue
		if low == "[texture]":
			continue
		if not has_b:
			b = _new_builder()
			has_b = true
		var sp: int = line.find(" ")
		var cmd: String = low if sp < 0 else line.substr(0, sp).to_lower()
		var arg_str: String = "" if sp < 0 else line.substr(sp + 1).strip_edges()
		var args: PackedStringArray = arg_str.split(",") if arg_str != "" else PackedStringArray()
		_apply_obj_cmd(b, cmd, args, arg_str)
	if has_b:
		_commit_builder(b, base_dir, mesh)
	return mesh if mesh.get_surface_count() > 0 else null


static func _load_csv(abs_path: String) -> ArrayMesh:
	var text: String = BveIO.read_text_bve(abs_path)
	if text == "":
		return null
	var base_dir: String = abs_path.get_base_dir()
	var mesh: ArrayMesh = ArrayMesh.new()
	var b: Dictionary = _new_builder()
	var has_b: bool = false
	var lines: PackedStringArray = text.split("\n")
	for raw in lines:
		var line: String = BveIO.strip_comment(raw)
		if line == "":
			continue
		var parts: PackedStringArray = line.split(",")
		var cmd: String = parts[0].strip_edges().to_lower()
		if cmd == "createmeshbuilder":
			if has_b:
				_commit_builder(b, base_dir, mesh)
			b = _new_builder()
			has_b = true
			continue
		if not has_b:
			b = _new_builder()
			has_b = true
		var args: PackedStringArray = PackedStringArray()
		for i in range(1, parts.size()):
			args.append(parts[i].strip_edges())
		var arg_str: String = ""
		var comma: int = line.find(",")
		if comma >= 0:
			arg_str = line.substr(comma + 1).strip_edges()
		_apply_obj_cmd(b, cmd, args, arg_str)
	if has_b:
		_commit_builder(b, base_dir, mesh)
	return mesh if mesh.get_surface_count() > 0 else null


static func _apply_obj_cmd(b: Dictionary, cmd: String, args: PackedStringArray, arg_str: String) -> void:
	match cmd:
		"vertex", "addvertex":
			if args.size() >= 3:
				var vx: float = -BveIO.to_float(args[0], 0.0)
				var vy: float = BveIO.to_float(args[1], 0.0)
				var vz: float = BveIO.to_float(args[2], 0.0)
				(b["verts"] as Array).append(Vector3(vx, vy, vz))
				if args.size() >= 6:
					var nx: float = -BveIO.to_float(args[3], 0.0)
					var ny: float = BveIO.to_float(args[4], 0.0)
					var nz: float = BveIO.to_float(args[5], 0.0)
					(b["norms"] as Array).append(Vector3(nx, ny, nz))
				else:
					(b["norms"] as Array).append(Vector3.ZERO)
				(b["uvs"] as Array).append(Vector2.ZERO)
		"face", "face2", "addface", "addface2":
			if args.size() >= 3:
				var idxs: Array = []
				for a in args:
					if a.strip_edges() != "":
						idxs.append(BveIO.to_int(a, -1))
				if idxs.size() >= 3:
					(b["faces"] as Array).append(idxs)
		"cube":
			if args.size() >= 3:
				_add_cube(b, BveIO.to_float(args[0], 1.0), BveIO.to_float(args[1], 1.0), BveIO.to_float(args[2], 1.0))
		"cylinder":
			if args.size() >= 4:
				_add_cylinder(b, BveIO.to_int(args[0], 8), BveIO.to_float(args[1], 1.0), BveIO.to_float(args[2], 1.0), BveIO.to_float(args[3], 1.0))
		"translate", "translateall":
			if args.size() >= 3:
				var tvec: Vector3 = Vector3(-BveIO.to_float(args[0], 0.0), BveIO.to_float(args[1], 0.0), BveIO.to_float(args[2], 0.0))
				_transform_builder(b, Transform3D(Basis.IDENTITY, tvec))
		"scale", "scaleall":
			if args.size() >= 3:
				_scale_builder(b, BveIO.to_float(args[0], 1.0), BveIO.to_float(args[1], 1.0), BveIO.to_float(args[2], 1.0))
		"rotate", "rotateall":
			if args.size() >= 4:
				var ax: Vector3 = Vector3(-BveIO.to_float(args[0], 0.0), BveIO.to_float(args[1], 0.0), BveIO.to_float(args[2], 0.0))
				var deg: float = BveIO.to_float(args[3], 0.0)
				if ax.length_squared() > 0.0001 and absf(deg) > 0.0001:
					var rot_b: Basis = Basis(ax.normalized(), deg_to_rad(-deg))
					_transform_builder(b, Transform3D(rot_b, Vector3.ZERO))
		"load", "loadtexture":
			var day_t: String = arg_str.split(",")[0].strip_edges() if arg_str != "" else ""
			b["tex"] = day_t
		"coordinates", "settexturecoordinates":
			if args.size() >= 3:
				var ci: int = BveIO.to_int(args[0], -1)
				var uvs: Array = b["uvs"] as Array
				if ci >= 0 and ci < uvs.size():
					uvs[ci] = Vector2(BveIO.to_float(args[1], 0.0), BveIO.to_float(args[2], 0.0))
		"transparent", "setdecaltransparentcolor":
			if args.size() >= 3:
				b["use_key"] = true
				b["key_color"] = Color(
					clampf(BveIO.to_float(args[0], 0.0) / 255.0, 0.0, 1.0),
					clampf(BveIO.to_float(args[1], 0.0) / 255.0, 0.0, 1.0),
					clampf(BveIO.to_float(args[2], 255.0) / 255.0, 0.0, 1.0)
				)
		"color", "setcolor":
			if args.size() >= 3:
				var ca: float = 1.0
				if args.size() >= 4:
					ca = clampf(BveIO.to_float(args[3], 255.0) / 255.0, 0.0, 1.0)
				b["color"] = Color(
					clampf(BveIO.to_float(args[0], 255.0) / 255.0, 0.0, 1.0),
					clampf(BveIO.to_float(args[1], 255.0) / 255.0, 0.0, 1.0),
					clampf(BveIO.to_float(args[2], 255.0) / 255.0, 0.0, 1.0),
					ca
				)
		"emissivecolor", "setemissivecolor":
			if args.size() >= 3:
				b["emissive"] = Color(
					clampf(BveIO.to_float(args[0], 0.0) / 255.0, 0.0, 1.0),
					clampf(BveIO.to_float(args[1], 0.0) / 255.0, 0.0, 1.0),
					clampf(BveIO.to_float(args[2], 0.0) / 255.0, 0.0, 1.0)
				)
