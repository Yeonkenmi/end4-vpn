# VPN Settings untuk end4 (illogical-impulse)

Status: tahap 1 (desain), menunggu persetujuan. Prototipe ada di `prototype/` dan memakai data palsu.

Lihat prototipe: `prototype/run.sh list` (nama tampilan lain ada di komentar skrip).

## 1. Tujuan

- Tile **VPN** di quick toggles sidebar kanan, sejajar dengan Internet dan Bluetooth.
- Klik ikon tile: connect/disconnect profil terakhir. Klik badan tile atau klik kanan: buka dialog VPN. Ini perilaku bawaan tile lebar end4.
- Di dialog: impor config, pilih profil, connect, disconnect, hapus.
- Warna, font, dan animasi ikut tema end4.

Di luar versi 1: VLESS/VMess/Trojan, kill switch, split tunnel per aplikasi, style "classic" dan panel "waffle".

## 2. Tech stack

| Bagian | Pilihan | Alasan |
|---|---|---|
| UI | QML (Qt 6) + Quickshell 0.3.2 | Sama dengan end4, jadi widget dan temanya bisa dipakai langsung |
| State | Singleton QML `Vpn.qml` | Pola yang sama dengan `services/Network.qml` |
| Mesin VPN | NetworkManager lewat `nmcli` | Sudah aktif, dan user sudah punya izin mengatur koneksi |
| WireGuard | Bawaan NetworkManager | Tidak perlu paket tambahan |
| OpenVPN | `networkmanager-openvpn` | Perlu dipasang dari repo `extra` |
| Impor config | Python 3, pustaka standar saja | Deteksi format dan validasi lebih mudah dites daripada bash |
| Pilih file | `kdialog` | Sudah terpasang |
| Pasang/copot | `install.sh`, `uninstall.sh`, file patch | Mudah dipasang ulang setelah update dots |

## 3. Lokasi

Sumber: repo ini
Target: `~/.config/quickshell/ii`

```
vpn-settings-end4/
├── PLAN.md
├── install.sh / uninstall.sh
├── src/                          # file baru, disalin ke ii/
│   ├── services/Vpn.qml
│   ├── scripts/vpn/import.py
│   └── modules/
│       ├── common/models/quickToggles/VpnToggle.qml
│       └── ii/sidebarRight/
│           ├── quickToggles/androidStyle/AndroidVpnToggle.qml
│           └── vpn/
│               ├── VpnDialog.qml
│               ├── VpnProfileItem.qml
│               └── VpnImportView.qml
├── patches/                      # perubahan ke file bawaan end4
└── tests/                        # tes import.py dengan config palsu
```

File **disalin, bukan di-symlink**. Folder proyek ada di disk data yang di-automount. Kalau disk itu gagal mount, symlink akan putus dan shell bisa gagal dimuat.

File bawaan yang perlu dipatch, semuanya di `modules/ii/sidebarRight/`:

| File | Perubahan |
|---|---|
| `quickToggles/AbstractQuickPanel.qml` | sinyal `openVpnDialog` |
| `quickToggles/AndroidQuickPanel.qml` | daftarkan tipe `vpn`, teruskan sinyal |
| `quickToggles/androidStyle/AndroidToggleDelegateChooser.qml` | pilihan tile `vpn` |
| `SidebarRightContent.qml` | buka dan tutup dialog VPN |

## 4. Alur

```
Tile / Dialog  ->  Vpn.qml  ->  nmcli / import.py  ->  NetworkManager
      ^                                                      |
      └──────────── status baru <── nmcli monitor ───────────┘
```

Status selalu dibaca dari NetworkManager, jadi tile tetap benar kalau VPN diubah dari terminal.

## 5. Desain

### Tile

| Status | Ikon | Teks | Warna |
|---|---|---|---|
| Belum ada profil | `vpn_key_off` | Not set up | mati; klik membuka dialog |
| Mati | `vpn_key` | Not connected | mati |
| Menghubungkan | `vpn_key_alert` | Connecting... | mati |
| Gagal | `vpn_key_alert` | Connection failed | mati |
| Aktif | `vpn_key` | nama profil | aktif |

Teks memakai bahasa Inggris lewat `Translation.tr`, sama seperti tile lain.

Lebar bawaan 2 kolom. Dua baris yang ada sudah penuh, jadi tile ini masuk baris ketiga. Ukuran dan posisi bisa diubah lewat tombol pensil.

### Dialog

Gambar: `prototype/shots/overview-dark.png` dan `overview-light.png`.

Setiap profil punya sakelar nyala/mati. Klik barisnya untuk membuka opsi "Only use for the VPN's own network" dan Delete (dengan konfirmasi).

**Tambah** punya dua jalur: pilih file `.ovpn`/`.conf`, atau tempel isi config. Setelah itu isi nama profil. Kolom username/password hanya muncul kalau config memintanya.

Komponen end4 yang dipakai: `WindowDialog`, `DialogListItem`, `DialogButton`, `MaterialTextField`, `MaterialTextArea`, `MaterialSymbol`. Semua warna dari `Appearance`, tanpa hex.

## 6. Aturan penting

- **Rute internet:** NetworkManager bisa mengalihkan semua trafik ke VPN. VPN lab biasanya hanya butuh rute tertentu. Impor harus menyediakan opsi "hanya jaringan VPN" (`never-default`), dan hasil rutenya dites.
- **Tidak menyala sendiri:** set `autoconnect no` pada setiap profil yang diimpor.
- **Rahasia:** config yang ditempel hanya lewat file sementara berizin 600 di `$XDG_RUNTIME_DIR`, lalu dihapus. Kunci dan password tidak ditulis ke log atau argumen perintah.
- **Config tidak tepercaya:** tolak `.ovpn` yang memuat direktif penjalan skrip, misalnya `up`, `down`, atau `plugin`.
- **VPN manual:** `openvpn` yang dijalankan dari terminal tidak dikelola tile ini. Tampilkan peringatan kalau ada, jangan dimatikan otomatis.
- **Tailscale:** tidak disentuh.
- **Tile Internet:** `Network.qml` mengambil nama dari koneksi aktif pertama. Pastikan nama Wi-Fi tidak berubah menjadi nama VPN.

## 7. Tahapan

| # | Tahap | Selesai jika |
|---|---|---|
| 0 | Persiapan: git, plugin OpenVPN, backup file end4 | Satu profil bisa up/down lewat `nmcli`, rutenya benar |
| 1 | Desain: tile dan dialog dengan data palsu | Tampilan disetujui di tema terang dan gelap |
| 2 | Backend: `Vpn.qml`, `import.py`, tes | Impor, connect, disconnect, hapus berhasil |
| 3 | Integrasi: UI memakai data asli, patch end4 | Semua jalan dari sidebar, termasuk saat gagal |
| 4 | Installer: pasang, copot, cek versi file | Pasang lalu copot mengembalikan file asli persis |

`install.sh` harus berhenti tanpa mengubah apa pun kalau patch tidak cocok, misalnya setelah update end4.

## 8. Keputusan terbuka

- Rute bawaan untuk profil baru. Usulan: OpenVPN "hanya jaringan VPN", WireGuard mengikuti `AllowedIPs`.
- Satu VPN aktif dalam satu waktu, atau boleh beberapa. Usulan: satu.
