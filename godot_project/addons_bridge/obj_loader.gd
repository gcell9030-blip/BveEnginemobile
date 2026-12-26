extends RefCounted

## Memuat file .obj + .mtl menjadi ArrayMesh di runtime.
## Mendukung path res:// (dalam APK) maupun path eksternal HP (tahap 2 addon).
static func load_mesh(obj_path: String, fallback_textures: Dictionary = {}, fallback_colors: Dictionary = {}) -> ArrayMesh:
	if FileAccess.file_exists(obj_path):
		var parsed := _parse_obj_file(obj_path, fallback_textures, fallback_colors)
		if parsed != null and parsed.get_surface_count() > 0:
			return parsed

	if ResourceLoader.exists(obj_path):
		var res := load(obj_path)
		if res is ArrayMesh:
			var mesh: ArrayMesh = res.duplicate(true)
			_ensure_materials(mesh, fallback_textures, fallback_colors)
			return mesh

	push_error("ObjLoader: gagal memuat model " + obj_path)
	return ArrayMesh.new()


static func _parse_obj_file(obj_path: String, fallback_textures: Dictionary, fallback_colors: Dictionary) -> ArrayMesh:
	var f := FileAccess.open(obj_path, FileAccess.READ)
	if f == null:
		return null

	var base_dir := obj_path.get_base_dir()
	var verts: Array[Vector3] = []
	var uvs: Array[Vector2] = []
	var mat_defs: Dictionary = {}
	var mat_order: Array[String] = []
	var faces_by_mat: Dictionary = {}
	var current_mat := "default"

	while not f.eof_reached():
		var line := f.get_line().strip_edges()
		if line.is_empty() or line.begins_with("#"):
			continue

		var parts := line.split(" ", false)
		if parts.is_empty():
			continue

		var tag := parts[0]
		if tag == "mtllib" and parts.size() >= 2:
			var mtl_rel := line.substr(6).strip_edges()
			var mtl_path := base_dir.path_join(mtl_rel)
			_parse_mtl_file(mtl_path, mat_defs)
		elif tag == "v" and parts.size() >= 4:
			verts.append(Vector3(parts[1].to_float(), parts[2].to_float(), parts[3].to_float()))
		elif tag == "vt" and parts.size() >= 3:
			uvs.append(Vector2(parts[1].to_float(), 1.0 - parts[2].to_float()))
		elif tag == "usemtl" and parts.size() >= 2:
			current_mat = parts[1]
			if not faces_by_mat.has(current_mat):
				faces_by_mat[current_mat] = []
				mat_order.append(current_mat)
		elif tag == "f" and parts.size() >= 4:
			if not faces_by_mat.has(current_mat):
				faces_by_mat[current_mat] = []
				mat_order.append(current_mat)
			var poly: Array = []
			for i in range(1, parts.size()):
				var tokens := parts[i].split("/")
				var vi := tokens[0].to_int()
				if vi < 0:
					vi = verts.size() + vi
				else:
					vi -= 1
				var ti := -1
				if tokens.size() >= 2 and not tokens[1].is_empty():
					ti = tokens[1].to_int()
					if ti < 0:
						ti = uvs.size() + ti
					else:
						ti -= 1
				poly.append([vi, ti])
			faces_by_mat[current_mat].append(poly)

	f.close()

	var mesh := ArrayMesh.new()
	for m_name in mat_order:
		var polys: Array = faces_by_mat[m_name]
		if polys.is_empty():
			continue
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)

		for poly in polys:
			if poly.size() < 3:
				continue
			for k in range(1, poly.size() - 1):
				var tri: Array = [poly[0], poly[k], poly[k + 1]]
				for idx_pair in tri:
					var vi: int = idx_pair[0]
					var ti: int = idx_pair[1]
					if vi < 0 or vi >= verts.size():
						continue
					if ti >= 0 and ti < uvs.size():
						st.set_uv(uvs[ti])
					else:
						st.set_uv(Vector2.ZERO)
					st.add_vertex(verts[vi])

		st.generate_normals()
		var mat_info: Dictionary = mat_defs.get(m_name, {})
		var mat := _build_material(m_name, mat_info, base_dir, fallback_textures, fallback_colors)
		var surf_idx := mesh.get_surface_count()
		st.commit(mesh)
		if mesh.get_surface_count() > surf_idx:
			mesh.surface_set_name(surf_idx, m_name)
			mesh.surface_set_material(surf_idx, mat)

	return mesh


static func _parse_mtl_file(mtl_path: String, out_defs: Dictionary) -> void:
	if not FileAccess.file_exists(mtl_path):
		return
	var f := FileAccess.open(mtl_path, FileAccess.READ)
	if f == null:
		return
	var cur := ""
	while not f.eof_reached():
		var line := f.get_line().strip_edges()
		if line.is_empty() or line.begins_with("#"):
			continue
		var parts := line.split(" ", false)
		if parts.is_empty():
			continue
		if parts[0] == "newmtl" and parts.size() >= 2:
			cur = parts[1]
			out_defs[cur] = {}
		elif cur != "" and parts[0] == "Kd" and parts.size() >= 4:
			out_defs[cur]["color"] = Color(parts[1].to_float(), parts[2].to_float(), parts[3].to_float())
		elif cur != "" and parts[0] == "map_Kd" and parts.size() >= 2:
			out_defs[cur]["tex"] = line.substr(6).strip_edges()
	f.close()


static func _build_material(m_name: String, info: Dictionary, base_dir: String, fallback_textures: Dictionary, fallback_colors: Dictionary) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.resource_name = m_name
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.roughness = 0.85
	mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST_WITH_MIPMAPS

	var tex: Texture2D = null
	if info.has("tex"):
		var tex_path := _normalize_res_path(base_dir.path_join(String(info["tex"])))
		tex = _load_texture(tex_path)
	if tex == null and fallback_textures.has(m_name):
		tex = _load_texture(String(fallback_textures[m_name]))

	if tex != null:
		mat.albedo_texture = tex
		mat.albedo_color = Color.WHITE
	elif info.has("color"):
		mat.albedo_color = info["color"]
	elif fallback_colors.has(m_name):
		mat.albedo_color = fallback_colors[m_name]
	else:
		mat.albedo_color = Color(0.82, 0.82, 0.82)

	return mat


static func _normalize_res_path(path: String) -> String:
	var prefix := ""
	var body := path
	if path.begins_with("res://"):
		prefix = "res://"
		body = path.substr(6)
	elif path.begins_with("user://"):
		prefix = "user://"
		body = path.substr(7)
	elif path.begins_with("/"):
		prefix = "/"
		body = path.substr(1)

	var out: Array[String] = []
	for seg in body.split("/", false):
		if seg == ".":
			continue
		elif seg == "..":
			if not out.is_empty():
				out.pop_back()
		else:
			out.append(seg)
	return prefix + "/".join(out)


static func _load_texture(tex_path: String) -> Texture2D:
	if tex_path.begins_with("res://") and ResourceLoader.exists(tex_path):
		var res := load(tex_path)
		if res is Texture2D:
			return res
	if FileAccess.file_exists(tex_path):
		var img := Image.load_from_file(tex_path)
		if img != null and not img.is_empty():
			return ImageTexture.create_from_image(img)
	return null


static func _ensure_materials(mesh: ArrayMesh, fallback_textures: Dictionary, fallback_colors: Dictionary) -> void:
	for i in range(mesh.get_surface_count()):
		var s_name := mesh.surface_get_name(i)
		var existing := mesh.surface_get_material(i)
		if existing is StandardMaterial3D:
			var sm: StandardMaterial3D = existing.duplicate()
			sm.cull_mode = BaseMaterial3D.CULL_DISABLED
			sm.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST_WITH_MIPMAPS
			if sm.albedo_texture == null and fallback_textures.has(s_name):
				var tex := _load_texture(String(fallback_textures[s_name]))
				if tex != null:
					sm.albedo_texture = tex
					sm.albedo_color = Color.WHITE
			mesh.surface_set_material(i, sm)
		else:
			mesh.surface_set_material(i, _build_material(s_name, {}, "", fallback_textures, fallback_colors))
