# SAMUDERA Mobile

**Aplikasi layanan publik perikanan dan kelautan untuk masyarakat Indramayu.**

Flutter · Android · Laravel REST API

[Portal SAMUDERA](https://samudera-diskanla.aquara.app/) · [Rilis Android 1.1.3](https://github.com/zarr888888/samudera-downloads/releases/tag/v1.1.3) · [Repositori Admin & Backend](https://github.com/zarr888888/aquara_adminbackend_proyek2)

## Apa yang bisa dilakukan di SAMUDERA?

| Kebutuhan | Fitur |
| --- | --- |
| Persiapan aktivitas pesisir | Prakiraan cuaca maritim untuk Karangsong dan Eretan, serta tautan prakiraan resmi BMKG. |
| Dukungan usaha perikanan | Analisa Usaha, Dr. Fisho AI, katalog ikan, dan pasar produk. |
| Informasi dan komunitas | Berita, informasi dinas, Forum dengan foto, dan notifikasi dalam aplikasi. |
| Layanan lapangan | Gombyang dan pelaporan melalui SOS Bahari. |

BMKG adalah sumber utama cuaca maritim. Jika aplikasi menunjukkan data dari Open-Meteo, data itu adalah **estimasi model**, bukan prakiraan resmi BMKG. Fallback tersebut tidak menyediakan pasang surut di SAMUDERA.

## Instalasi untuk warga

1. Buka [Portal SAMUDERA](https://samudera-diskanla.aquara.app/) dari ponsel Android dan pilih **Android → Unduh aplikasi**.
2. Buka APK yang diunduh dan ikuti petunjuk instalasi Android. Jika sudah memakai versi lama, pasang sebagai pembaruan tanpa menghapus aplikasi lama.
3. Jalankan SAMUDERA. Alur autentikasi yang dilindungi Turnstile memerlukan versi yang mendukung verifikasi tersebut.

**Cakupan rilis:** Android 1.1.3 tersedia untuk publik. iOS dan web warga tidak termasuk rilis ini. Portal unduhan bukan versi web dari aplikasi.

## Struktur kode

| Lokasi | Isi |
| --- | --- |
| `lib/main.dart` | Titik masuk aplikasi. |
| `lib/screens/` | Layar autentikasi, beranda, akun, dan fitur layanan. |
| `lib/widgets/` | Komponen tampilan yang digunakan ulang. |
| `lib/services/` | Klien API, autentikasi, sesi, dan integrasi aplikasi. |
| `lib/models/` | Model data aplikasi. |
| `assets/` | Aset aplikasi, termasuk gambar dan identitas visual. |
| `android/`, `ios/` | Konfigurasi platform. Keberadaan folder platform tidak berarti platform tersebut sudah dirilis. |
| `test/`, `docs/` | Pengujian dan dokumentasi teknis. |

## Pengembangan lokal

Gunakan Flutter SDK yang memenuhi batas versi di `pubspec.yaml`, Android SDK, serta emulator atau perangkat uji. Jika ingin mengikuti sumber kandidat produksi, gunakan branch [`release/production-android-1.1.3`](https://github.com/zarr888888/aquara_mobile_proyek2/tree/release/production-android-1.1.3), bukan mengasumsikan branch default sudah sama dengan APK publik.

Jalankan dari root repositori:

```sh
flutter pub get
flutter analyze
flutter test
```

Untuk uji end-to-end, siapkan backend lokal atau staging yang berwenang dan atur `SAMUDERA_API_URL` ke base URL API lingkungan tersebut. Jangan gunakan akun warga, kredensial produksi, atau APK debug untuk distribusi publik.

**Bacaan teknis:** [Arsitektur](ARCHITECTURE.md) · [Dokumentasi API](docs/API_DOCUMENTATION.md)

## Pelaporan masalah

Sertakan versi aplikasi, versi Android, langkah reproduksi, serta pesan yang muncul. Jangan lampirkan sandi, OTP, token, atau tangkapan layar yang memuat data pribadi.