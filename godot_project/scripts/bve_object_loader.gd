extends RefCounted

const BveIO = preload("res://scripts/bve_io.gd")
const COLOR_KEY_SHADER = preload("res://scripts/shaders/bve_color_key.gdshader")

static var _mesh_cache: Dictionary = {}
static var _tex_cache: Dictionary = {}
static var _tex_alpha_cache: Dictionary = {}


static func clear_caches() -> void:
_mesh_cache.clear()
_tex_cache.clear()
_tex_alpha_cache.clear()


static func load_object(abs_path: String, max_dim: int = 512) -> ArrayMesh:
if abs_path == "" or not FileAccess.file_exists(abs_path):
return null
var ckey: String = abs_path + "|" + str(max_dim)
if _mesh_cache.has(ckey):
return _mesh_cache[ckey] as ArrayMesh
var low: String = abs_path.to_lower()
var mesh: ArrayMesh = null
if low.ends_with(".b3d"):
mesh = _load_b3d(abs_path, max_dim)
elif low.ends_with(".csv"):
mesh = _load_csv(abs_path, max_dim)
elif low.ends_with(".animated"):
mesh = _load_animated_static(abs_path, max_dim, 0)
_mesh_cache[ckey] = mesh
return mesh


static func _merge_mesh_into(dst: ArrayMesh, src: ArrayMesh, xf: Transform3D) -> void:
if src == null:
return
var is_ident: bool = xf.is_equal_approx(Transform3D.IDENTITY)
var sc: int = src.get_surface_count()
for si in range(sc):
var arr: Array = src.surface_get_arrays(si)
if arr.is_empty() or arr[Mesh.ARRAY_VERTEX] == null:
continue
if not is_ident:
var vs: PackedVector3Array = (arr[Mesh.ARRAY_VERTEX] as PackedVector3Array).duplicate()
for vi in range(vs.size()):
vs[vi] = xf * vs[vi]
arr[Mesh.ARRAY_VERTEX] = vs
if arr.size() > Mesh.ARRAY_NORMAL and arr[Mesh.ARRAY_NORMAL] != null:
var ns: PackedVector3Array = (arr[Mesh.ARRAY_NORMAL] as PackedVector3Array).duplicate()
var nb: Basis = xf.basis
for ni in range(ns.size()):
if ns[ni].length_squared() > 0.0001:
ns[ni] = (nb * ns[ni]).normalized()
arr[Mesh.ARRAY_NORMAL] = ns
var out_idx: int = dst.get_surface_count()
dst.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
var mat: Material = src.surface_get_material(si)
if mat != null:
dst.surface_set_material(out_idx, mat)


static func _parse_vec3_csv(s: String, fallback: Vector3) -> Vector3:
var parts: PackedStringArray = s.split(",")
if parts.size() >= 3:
return Vector3(
BveIO.to_float(parts[0], fallback.x),
BveIO.to_float(parts[1], fallback.y),
BveIO.to_float(parts[2], fallback.z)
)
return fallback


static func _load_animated_static(abs_path: String, max_dim: int, depth: int) -> ArrayMesh:
if depth > 4:
return null
var text: String = BveIO.read_text_bve(abs_path)
if text == "":
return null
var base_dir: String = abs_path.get_base_dir()
var lines: PackedStringArray = text.split("\n")
var merged: ArrayMesh = ArrayMesh.new()
var cur_sec: String = ""
var cur_kv: Dictionary = {}
var inc_files: PackedStringArray = PackedStringArray()

for raw in lines:
var line: String = BveIO.strip_comment(raw)
if line == "":
continue
if line.begins_with("[") and line.ends_with("]"):
_flush_animated_section(merged, base_dir, abs_path, cur_sec, cur_kv, inc_files, max_dim, depth)
cur_sec = line.substr(1, line.length() - 2).strip_edges().to_lower()
cur_kv = {}
inc_files = PackedStringArray()
continue
var eq: int = line.find("=")
if eq > 0:
var k: String = line.substr(0, eq).strip_edges().to_lower()
var v: String = line.substr(eq + 1).strip_edges()
cur_kv[k] = v
elif cur_sec == "include":
inc_files.append(line.strip_edges())
_flush_animated_section(merged, base_dir, abs_path, cur_sec, cur_kv, inc_files, max_dim, depth)
return merged if merged.get_surface_count() > 0 else null


static func _flush_animated_section(merged: ArrayMesh, base_dir: String, self_path: String, sec: String, kv: Dictionary, inc_files: PackedStringArray, max_dim: int, depth: int) -> void:
if sec == "include":
var ipos_bve: Vector3 = _parse_vec3_csv(str(kv.get("position", "0,0,0")), Vector3.ZERO)
var ixf: Transform3D = Transform3D(Basis.IDENTITY, Vector3(-ipos_bve.x, ipos_bve.y, ipos_bve.z))
for irel in inc_files:
var iabs: String = BveIO.resolve_ci(base_dir, irel)
if iabs == "" or iabs == self_path:
continue
var imesh: ArrayMesh = _load_animated_static(iabs, max_dim, depth + 1) if iabs.to_lower().ends_with(".animated") else load_object(iabs, max_dim)
_merge_mesh_into(merged, imesh, ixf)
return
if sec != "object":
return
var states_raw: String = str(kv.get("states", ""))
if states_raw == "":
return
var first_rel: String = ""
for sp in states_raw.split(","):
var cand: String = sp.strip_edges()
if cand != "" and cand.to_lower() != "null":
first_rel = cand
break
if first_rel == "":
return
var target: String = BveIO.resolve_ci(base_dir, first_rel)
if target == "" or target == self_path:
return
var src: ArrayMesh = _load_animated_static(target, max_dim, depth + 1) if target.to_lower().ends_with(".animated") else load_object(target, max_dim)
if src == null:
return
var pos_bve: Vector3 = _parse_vec3_csv(str(kv.get("position", "0,0,0")), Vector3.ZERO)
var xf_basis: Basis = Basis.IDENTITY
var rot_keys: Array = [
["rotatexdirection", "rotatexfunction"],
["rotateydirection", "rotateyfunction"],
["rotatezdirection", "rotatezfunction"],
]
for rk_raw in rot_keys:
var rk: Array = rk_raw as Array
var dk: String = str(rk[0])
var fk: String = str(rk[1])
if kv.has(dk) and kv.has(fk):
var fn_str: String = str(kv[fk]).strip_edges()
if fn_str.is_valid_float() or fn_str.is_valid_int():
var rad_val: float = fn_str.to_float()
if absf(rad_val) > 0.0001:
var ax_bve: Vector3 = _parse_vec3_csv(str(kv[dk]), Vector3.ZERO)
var ax_gd: Vector3 = Vector3(-ax_bve.x, ax_bve.y, ax_bve.z)
if ax_gd.length_squared() > 0.0001:
xf_basis = Basis(ax_gd.normalized(), -rad_val) * xf_basis
var xf: Transform3D = Transform3D(xf_basis, Vector3(-pos_bve.x, pos_bve.y, pos_bve.z))
_merge_mesh_into(merged, src, xf)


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
"force_gen_normals": false,
}


static func _commit_builder(b: Dictionary, base_dir: String, mesh: ArrayMesh, max_dim: int) -> void:
var faces: Array = b["faces"] as Array
if faces.is_empty():
return
var verts: Array = b["verts"] as Array
var norms: Array = b["norms"] as Array
var uvs: Array = b["uvs"] as Array
var st: SurfaceTool = SurfaceTool.new()
st.begin(Mesh.PRIMITIVE_TRIANGLES)

var col: Color = b["color"] as Color
var mat: Material = _make_material(base_dir, str(b["tex"]), bool(b["use_key"]), b["key_color"] as Color, col, b["emissive"] as Color, max_dim)
st.set_material(mat)

var use_explicit_norms: bool = not bool(b["force_gen_normals"])
if use_explicit_norms:
use_explicit_norms = false
for nv in norms:
if (nv as Vector3).length_squared() > 0.001:
use_explicit_norms = true
break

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
var v0: Vector3 = verts[i0] as Vector3
var v1: Vector3 = verts[i1] as Vector3
var v2: Vector3 = verts[i2] as Vector3
var face_n: Vector3 = (v1 - v0).cross(v2 - v0)
if face_n.length_squared() > 0.0000001:
face_n = face_n.normalized()
else:
face_n = Vector3.UP
for vi in [i0, i1, i2]:
var uv_val: Vector2 = uvs[vi] as Vector2 if vi < uvs.size() else Vector2.ZERO
st.set_uv(uv_val)
if use_explicit_norms:
var nm_val: Vector3 = norms[vi] as Vector3 if vi < norms.size() else Vector3.ZERO
if nm_val.length_squared() > 0.001:
st.set_normal(nm_val.normalized())
else:
st.set_normal(face_n)
st.add_vertex(verts[vi] as Vector3)
tri_count += 1

if tri_count > 0:
if not use_explicit_norms:
st.generate_normals()
st.commit(mesh)


static func _get_texture(resolved: String, max_dim: int) -> Dictionary:
if _tex_cache.has(resolved):
return {
"tex": _tex_cache[resolved] as Texture2D,
"alpha": int(_tex_alpha_cache.get(resolved, Image.ALPHA_NONE)),
}
var img: Image = BveIO.load_image_fast(resolved, max_dim, false)
var tex: Texture2D = null
var amode: int = Image.ALPHA_NONE
if img != null:
amode = img.detect_alpha()
if not img.has_mipmaps():
img.generate_mipmaps()
tex = ImageTexture.create_from_image(img)
_tex_cache[resolved] = tex
_tex_alpha_cache[resolved] = amode
return {"tex": tex, "alpha": amode}


static func _make_material(base_dir: String, tex_rel: String, use_key: bool, key_color: Color, col: Color, emissive: Color, max_dim: int) -> Material:
var tex: Texture2D = null
var amode: int = Image.ALPHA_NONE
if tex_rel != "":
var resolved: String = BveIO.resolve_ci(base_dir, tex_rel)
if resolved != "":
var tinfo: Dictionary = _get_texture(resolved, max_dim)
tex = tinfo["tex"] as Texture2D
amode = int(tinfo["alpha"])

if tex != null and use_key:
var sm: ShaderMaterial = ShaderMaterial.new()
sm.shader = COLOR_KEY_SHADER
sm.set_shader_parameter("albedo_tex", tex)
sm.set_shader_parameter("albedo_color", col)
sm.set_shader_parameter("emissive_color", Vector3(emissive.r, emissive.g, emissive.b))
sm.set_shader_parameter("key_color_srgb", Vector3(key_color.r, key_color.g, key_color.b))
sm.set_shader_parameter("key_threshold", 0.06)
sm.set_shader_parameter("alpha_threshold", 0.5)
sm.set_shader_parameter("roughness_val", 0.85)
return sm

var mat: StandardMaterial3D = StandardMaterial3D.new()
mat.albedo_color = col
mat.roughness = 0.85
mat.cull_mode = BaseMaterial3D.CULL_DISABLED
if emissive.r > 0.01 or emissive.g > 0.01 or emissive.b > 0.01:
mat.emission_enabled = true
mat.emission = emissive
if tex != null:
mat.albedo_texture = tex
mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
if amode == Image.ALPHA_BIT:
mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
mat.alpha_scissor_threshold = 0.5
elif amode == Image.ALPHA_BLEND or col.a < 0.99:
mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
elif col.a < 0.99:
mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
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
var norms: Array = b["norms"] as Array
for i in range(verts.size()):
var v: Vector3 = verts[i] as Vector3
verts[i] = Vector3(v.x * sx, v.y * sy, v.z * sz)
if sx * sy * sz < 0.0:
var nv: Vector3 = norms[i] as Vector3
if nv.length_squared() > 0.001:
norms[i] = Vector3(nv.x * (-1.0 if sx < 0.0 else 1.0), nv.y * (-1.0 if sy < 0.0 else 1.0), nv.z * (-1.0 if sz < 0.0 else 1.0)).normalized()


static func _shear_builder(b: Dictionary, dx: float, dy: float, dz: float, sx: float, sy: float, sz: float, ratio: float) -> void:
var verts: Array = b["verts"] as Array
var d: Vector3 = Vector3(-dx, dy, dz)
var sv: Vector3 = Vector3(-sx, sy, sz)
for i in range(verts.size()):
var v: Vector3 = verts[i] as Vector3
var k: float = d.dot(v) * ratio
verts[i] = v + sv * k


static func _load_b3d(abs_path: String, max_dim: int) -> ArrayMesh:
var text: String = BveIO.read_text_bve(abs_path)
if text == "":
return null
var base_dir: String = abs_path.get_base_dir()
var mesh: ArrayMesh = ArrayMesh.new()
var b: Dictionary = _new_builder()
var has_b: bool = false
var lines: PackedStringArray = text.split("\n")
for raw in lines:
var line: String = BveIO.strip_comment(raw).replace("\t", " ").strip_edges()
if line == "":
continue
var low: String = line.to_lower()
if low == "[meshbuilder]":
if has_b:
_commit_builder(b, base_dir, mesh, max_dim)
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
_commit_builder(b, base_dir, mesh, max_dim)
return mesh if mesh.get_surface_count() > 0 else null


static func _load_csv(abs_path: String, max_dim: int) -> ArrayMesh:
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
_commit_builder(b, base_dir, mesh, max_dim)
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
_commit_builder(b, base_dir, mesh, max_dim)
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
"mirror", "mirrorall":
var mx: float = -1.0 if (args.size() >= 1 and BveIO.to_float(args[0], 0.0) != 0.0) else 1.0
var my: float = -1.0 if (args.size() >= 2 and BveIO.to_float(args[1], 0.0) != 0.0) else 1.0
var mz: float = -1.0 if (args.size() >= 3 and BveIO.to_float(args[2], 0.0) != 0.0) else 1.0
_scale_builder(b, mx, my, mz)
"shear", "shearall":
if args.size() >= 7:
_shear_builder(
b,
BveIO.to_float(args[0], 0.0), BveIO.to_float(args[1], 0.0), BveIO.to_float(args[2], 0.0),
BveIO.to_float(args[3], 0.0), BveIO.to_float(args[4], 0.0), BveIO.to_float(args[5], 0.0),
BveIO.to_float(args[6], 0.0)
)
"rotate", "rotateall":
if args.size() >= 4:
var ax: Vector3 = Vector3(-BveIO.to_float(args[0], 0.0), BveIO.to_float(args[1], 0.0), BveIO.to_float(args[2], 0.0))
var deg: float = BveIO.to_float(args[3], 0.0)
if ax.length_squared() > 0.0001 and absf(deg) > 0.0001:
var rot_b: Basis = Basis(ax.normalized(), deg_to_rad(-deg))
_transform_builder(b, Transform3D(rot_b, Vector3.ZERO))
"generatenormals":
b["force_gen_normals"] = true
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
