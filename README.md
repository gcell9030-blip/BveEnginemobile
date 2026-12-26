# Nusantara Rail Sim (v0.1 Prototype)

Prototipe simulator kereta 1.067 mm berbasis **Godot 4.8-stable** (GL Compatibility, ramah GPU Mali-G57 MC2) yang di-*build* otomatis lewat **GitHub Actions** tanpa PC.

## Isi Proyek
* `assets/` — aset mentah `.obj`/`.mtl`, tekstur `.png`, dan tes `.b3d` OpenBVE
* `godot_project/` — proyek Godot 4.8 siap *export* ke APK Android ARM64
* `godot_project/addons_bridge/obj_loader.gd` — loader runtime `.obj`/`.mtl`
* `.github/workflows/build-apk.yml` — auto-build `NusantaraRailSim-debug.apk` tiap `git push` ke `main`

## Kontrol Uji
* **Layar sentuh:** `GAS +`, `NETRAL`, `REM -`, `EB`, `CAM`, `RESET`, geser layar untuk putar kamera
* **Keyboard Bluetooth:** `W`/`Atas` (gas), `S`/`Bawah` (rem), `N` (netral), `Spasi` (EB), `C` (kamera), `R` (reset)

## Cara Ambil APK
1. Buka repo di GitHub → tab **Actions**
2. Pilih run **Build Android APK** paling atas yang centang hijau
3. Unduh artifact **NusantaraRailSim-debug-apk**, ekstrak, lalu install APK-nya di HP
