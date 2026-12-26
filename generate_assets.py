import math
import os
import struct
import zlib

BASE = os.path.dirname(os.path.abspath(__file__))
DIR_TARGETS = [
    (
        os.path.join(BASE, "assets", "models"),
        os.path.join(BASE, "assets", "textures"),
    ),
    (
        os.path.join(BASE, "godot_project", "assets", "models"),
        os.path.join(BASE, "godot_project", "assets", "textures"),
    ),
]
DIR_B3D = os.path.join(BASE, "assets", "openbve_test")
for dm, dt in DIR_TARGETS:
    os.makedirs(dm, exist_ok=True)
    os.makedirs(dt, exist_ok=True)
os.makedirs(DIR_B3D, exist_ok=True)


def write_png(path, rgb, w=64, h=64):
    raw = bytearray()
    for y in range(h):
        raw.append(0)
        for x in range(w):
            shade = 0 if ((x // 8 + y // 8) % 2 == 0) else -6
            raw.extend((
                max(0, min(255, rgb[0] + shade)),
                max(0, min(255, rgb[1] + shade)),
                max(0, min(255, rgb[2] + shade)),
            ))

    def chunk(tag, data):
        return (
            struct.pack(">I", len(data))
            + tag
            + data
            + struct.pack(">I", zlib.crc32(tag + data) & 0xFFFFFFFF)
        )

    ihdr = struct.pack(">IIBBBBB", w, h, 8, 2, 0, 0, 0)
    png = (
        b"\x89PNG\r\n\x1a\n"
        + chunk(b"IHDR", ihdr)
        + chunk(b"IDAT", zlib.compress(bytes(raw), 6))
        + chunk(b"IEND", b"")
    )
    with open(path, "wb") as f:
        f.write(png)


MATS = {
    "ballast": ("ballast.png", (118, 112, 104)),
    "sleeper": ("sleeper.png", (152, 150, 144)),
    "rail": ("rail.png", (98, 92, 88)),
    "pole": ("pole.png", (130, 136, 142)),
    "body": ("body.png", (215, 220, 224)),
    "stripe": ("stripe.png", (196, 36, 44)),
    "window": ("window.png", (38, 52, 68)),
    "roof": ("roof.png", (145, 148, 152)),
    "bogie": ("bogie.png", (52, 54, 58)),
}

for _, (fname, rgb) in MATS.items():
    for _, dt in DIR_TARGETS:
        write_png(os.path.join(dt, fname), rgb)
    write_png(os.path.join(DIR_B3D, fname), rgb)


class Mesh:
    def __init__(self):
        self.verts = []
        self.uvs = []
        self.faces = []

    def _poly(self, pts, uvs, mat):
        base = len(self.verts)
        self.verts.extend(pts)
        self.uvs.extend(uvs)
        self.faces.append((list(range(base, base + len(pts))), mat))

    def add_box(self, cx, cy, cz, sx, sy, sz, mat):
        hx, hy, hz = sx / 2.0, sy / 2.0, sz / 2.0
        x0, x1 = cx - hx, cx + hx
        y0, y1 = cy - hy, cy + hy
        z0, z1 = cz - hz, cz + hz
        uv = [(0.0, 0.0), (1.0, 0.0), (1.0, 1.0), (0.0, 1.0)]
        self._poly([(x0, y1, z0), (x0, y1, z1), (x1, y1, z1), (x1, y1, z0)], uv, mat)
        self._poly([(x0, y0, z1), (x0, y0, z0), (x1, y0, z0), (x1, y0, z1)], uv, mat)
        self._poly([(x0, y0, z1), (x1, y0, z1), (x1, y1, z1), (x0, y1, z1)], uv, mat)
        self._poly([(x1, y0, z0), (x0, y0, z0), (x0, y1, z0), (x1, y1, z0)], uv, mat)
        self._poly([(x1, y0, z1), (x1, y0, z0), (x1, y1, z0), (x1, y1, z1)], uv, mat)
        self._poly([(x0, y0, z0), (x0, y0, z1), (x0, y1, z1), (x0, y1, z0)], uv, mat)

    def add_wheel_x(self, cx, cy, cz, radius, width, mat, segs=12):
        x0, x1 = cx - width / 2.0, cx + width / 2.0
        uv4 = [(0.0, 0.0), (1.0, 0.0), (1.0, 1.0), (0.0, 1.0)]
        uv3 = [(0.5, 0.5), (1.0, 0.5), (0.5, 1.0)]
        for i in range(segs):
            a0 = 2.0 * math.pi * i / segs
            a1 = 2.0 * math.pi * (i + 1) / segs
            y0, z0 = cy + radius * math.cos(a0), cz + radius * math.sin(a0)
            y1, z1 = cy + radius * math.cos(a1), cz + radius * math.sin(a1)
            self._poly([(x0, y0, z0), (x0, y1, z1), (x1, y1, z1), (x1, y0, z0)], uv4, mat)
            self._poly([(x1, cy, cz), (x1, y0, z0), (x1, y1, z1)], uv3, mat)
            self._poly([(x0, cy, cz), (x0, y1, z1), (x0, y0, z0)], uv3, mat)

    def save_obj(self, name, out_dir):
        obj_path = os.path.join(out_dir, f"{name}.obj")
        mtl_name = f"{name}.mtl"
        mtl_path = os.path.join(out_dir, mtl_name)
        used = sorted({m for _, m in self.faces})

        with open(mtl_path, "w", encoding="utf-8") as fm:
            for m in used:
                tex, (r, g, b) = MATS[m]
                fm.write(f"newmtl {m}\n")
                fm.write(f"Kd {r/255:.3f} {g/255:.3f} {b/255:.3f}\n")
                fm.write(f"map_Kd ../textures/{tex}\n\n")

        with open(obj_path, "w", encoding="utf-8") as fo:
            fo.write(f"# Starter asset: {name}\n")
            fo.write(f"mtllib {mtl_name}\n")
            for vx, vy, vz in self.verts:
                fo.write(f"v {vx:.4f} {vy:.4f} {vz:.4f}\n")
            for u, v in self.uvs:
                fo.write(f"vt {u:.3f} {v:.3f}\n")
            for m in used:
                fo.write(f"usemtl {m}\n")
                for idxs, fm_name in self.faces:
                    if fm_name == m:
                        toks = " ".join(f"{i+1}/{i+1}" for i in idxs)
                        fo.write(f"f {toks}\n")

    def save_b3d(self, name):
        b3d_path = os.path.join(DIR_B3D, f"{name}.b3d")
        used = sorted({m for _, m in self.faces})
        with open(b3d_path, "w", encoding="utf-8") as f:
            for m in used:
                tex, _ = MATS[m]
                local_verts, local_uvs, local_faces = [], [], []
                for idxs, fm_name in self.faces:
                    if fm_name != m:
                        continue
                    base = len(local_verts)
                    for i in idxs:
                        local_verts.append(self.verts[i])
                        u, v = self.uvs[i]
                        local_uvs.append((u, 1.0 - v))
                    local_faces.append(list(range(base, base + len(idxs))))

                f.write("[MeshBuilder]\n")
                for vx, vy, vz in local_verts:
                    f.write(f"Vertex {vx:.4f}, {vy:.4f}, {vz:.4f}\n")
                for face in local_faces:
                    f.write("Face2 " + ", ".join(str(i) for i in face) + "\n")
                f.write("[Texture]\n")
                f.write(f"Load {tex}\n")
                for idx, (u, v) in enumerate(local_uvs):
                    f.write(f"Coordinates {idx}, {u:.3f}, {v:.3f}\n")
                f.write("\n")


def export_all(name, mesh):
    for dm, _ in DIR_TARGETS:
        mesh.save_obj(name, dm)
    mesh.save_b3d(name)


# 1) Track 25m - 1067 mm Cape gauge (rail head top = Y=0.0)
track = Mesh()
rail_offset = 1.067 / 2.0 + 0.065 / 2.0
track.add_box(0.0, -0.35, 12.5, 3.4, 0.30, 25.0, "ballast")
for i in range(40):
    z = 0.3125 + i * 0.625
    track.add_box(0.0, -0.22, z, 2.0, 0.16, 0.24, "sleeper")
track.add_box(-rail_offset, -0.07, 12.5, 0.065, 0.14, 25.0, "rail")
track.add_box(rail_offset, -0.07, 12.5, 0.065, 0.14, 25.0, "rail")
export_all("track_25m", track)

# 2) Catenary Pole (LAA mast + cantilever arm, wire height Y=5.0)
pole = Mesh()
pole.add_box(-2.3, 3.0, 0.0, 0.25, 7.0, 0.25, "pole")
pole.add_box(-0.9, 5.4, 0.0, 3.0, 0.12, 0.12, "pole")
pole.add_box(-1.4, 6.05, 0.0, 1.9, 0.08, 0.08, "pole")
pole.add_box(0.0, 5.15, 0.0, 0.08, 0.50, 0.08, "pole")
export_all("catenary_pole", pole)

# 3) KRL / Commuter Carbody (19.5 m x 2.95 m, bottom Y=1.15)
car = Mesh()
car.add_box(0.0, 2.40, 0.0, 2.95, 2.50, 19.5, "body")
car.add_box(-1.486, 2.00, 0.0, 0.02, 0.30, 19.4, "stripe")
car.add_box(1.486, 2.00, 0.0, 0.02, 0.30, 19.4, "stripe")
car.add_box(-1.486, 2.75, 0.0, 0.02, 0.72, 18.4, "window")
car.add_box(1.486, 2.75, 0.0, 0.02, 0.72, 18.4, "window")
car.add_box(0.0, 2.75, 9.761, 2.50, 0.85, 0.02, "window")
car.add_box(0.0, 2.75, -9.761, 2.50, 0.85, 0.02, "window")
car.add_box(0.0, 3.84, -4.2, 1.70, 0.38, 3.20, "roof")
car.add_box(0.0, 3.84, 4.2, 1.70, 0.38, 3.20, "roof")
export_all("krl_carbody", car)

# 4) Separate Bogie (860 mm wheel diameter -> radius 0.43 m, bolster top Y=1.15)
bogie = Mesh()
for z in (-1.05, 1.05):
    bogie.add_wheel_x(-rail_offset, 0.43, z, 0.43, 0.13, "bogie", segs=12)
    bogie.add_wheel_x(rail_offset, 0.43, z, 0.43, 0.13, "bogie", segs=12)
    bogie.add_box(0.0, 0.43, z, 1.45, 0.12, 0.12, "bogie")
bogie.add_box(-0.85, 0.45, 0.0, 0.16, 0.35, 2.60, "bogie")
bogie.add_box(0.85, 0.45, 0.0, 0.16, 0.35, 2.60, "bogie")
bogie.add_box(0.0, 0.825, 0.0, 2.00, 0.65, 0.60, "bogie")
export_all("bogie_basic", bogie)

print("Selesai generate aset di:", BASE)
