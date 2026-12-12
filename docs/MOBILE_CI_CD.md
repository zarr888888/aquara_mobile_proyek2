# CI/CD SAMUDERA Mobile

Workflow: `.github/workflows/flutter-ci.yml` di repo `C:/laragon/www/aquara_mobile`.
Push ke `main` tetap memicu build Android, tetapi tidak mengirim Telegram.
Dispatch manual punya pilihan `android`, `ios`, dan `both`. Biarkan
`send_telegram` mati untuk pratinjau tanpa jaringan atau kredensial Telegram.
Dispatch di GitHub memerlukan workflow yang terdaftar pada default branch.

## Android

- Ketiga APK tetap dibuat dengan `--split-per-abi`: `armeabi-v7a`, `arm64-v8a`,
  `x86_64`. Signing, konfigurasi Firebase, dan `SAMUDERA_API_URL` release tidak berubah.
- `aapt2` membaca package, `versionName`, `versionCode`, `minSdkVersion`, dan ABI dari
  APK. Suffix `b` adalah **versionCode APK per ABI**, bukan angka setelah `+`
  di pubspec. Contoh: `SAMUDERA-v1.1.0-b2002-Android7.0plus-arm64-v8a.apk`
  untuk versionCode `2002` dan minimum API `24`. Mapping OS yang belum dikenal
  menggagalkan langkah; tidak menebak atau memakai targetSdk sebagai minimum.
- Ketiga APK harus lolos verifikasi signature dengan sertifikat dan public key
  yang sama sebelum disalin. GitHub mengunggah masing-masing APK dengan nama itu;
  attachment dan caption Telegram memakai nama yang sama. Caption berisi versi,
  build, minimum Android/API, ABI, dan SHA commit penuh.
- Android dry-run selalu berjalan. Pengiriman sungguhan hanya untuk dispatch
  manual dengan opt-in, memakai konfigurasi Telegram yang sudah ada. Pengiriman
  menolak paket di atas 50 MB sebelum mengirim apa pun; artifact GitHub sudah
  tersedia. Tidak ada retry otomatis atau redirect.

### Gate sebelum distribusi

Bandingkan SHA-256 sertifikat dan public key log CI dengan signer dari APK release
SAMUDERA yang benar dan fingerprint signing lokal. Verifikasi package terlebih
dahulu. Jangan menyimpulkan kecocokan historis dari APK debug/aplikasi lain atau
dari perbedaan byte file keystore. Dua salinan keystore pernah masuk riwayat Git;
pemetaan identitas kunci historis masih belum selesai. Tahan push/release dan
biarkan opt-in Telegram mati sampai pemilik signing mengonfirmasi identitas serta
menangani paparan historis. Jangan menyalin password, private key, atau nilai secrets
ke log, dokumen, atau artifact.

## iOS: verifikasi tanpa signing, bukan distribusi

- Job `verify-ios` hanya manual, pada `macos-15`, dengan CocoaPods dan Xcode runner.
  Xcode project existing menargetkan iOS 13.0 dan belum punya Podfile di Git.
  Metadata plugin yang terkunci menetapkan Firebase Core/Messaging **iOS 15.0**;
  Google Sign-In, image picker, dan WKWebView tercatat **13.0**; Keychain storage
  dan sharing **12.0**; geolocator dan local notifications **11.0**.
  Geocoding mencatat **8.0** pada podspec dan **12.0** pada Swift Package.
  Bootstrap menaikkan deployment target ke 15.0 dan menyiapkan CocoaPods hanya di
  checkout runner, bukan mengubah konfigurasi native yang tersimpan dalam Git.
- Job menjalankan `flutter build ios --release --no-codesign`. Hasilnya
  `SAMUDERA-v<VERSI>-b<BUILD>-iOS<MINIMUM>plus-UNSIGNED.app.zip`. Nama dihitung dari
  `Info.plist` hasil build; arsip ini bukan IPA dan bukan bukti siap dipasang.
- Audit runtime sebelum TestFlight: bundle ID existing `com.aquara.app.aquaraMobile`
  perlu dicocokkan dengan App ID; nama tampilan masih Aquara Mobile. Siapkan
  konfigurasi Firebase iOS yang sesuai, OAuth client iOS dan URL scheme Google,
  APNs/entitlement Push Notifications (dan background remote notifications jika
  dibutuhkan), Keychain bila konfigurasi membutuhkannya, serta purpose string
  kamera/foto. Izin lokasi saat dipakai sudah ada. Printing Bluetooth yang saat ini
  memakai channel Android belum memiliki implementasi native iOS. Validasi
  login, push, GPS, gambar, WKWebView, dan penyimpanan sesi di perangkat.
- TestFlight memerlukan Apple Developer Team, App Store Connect app, build number
  unik, signing distribusi dan provisioning yang sah, konfigurasi ekspor, serta
  pemeriksaan kebijakan/privasi dan approval rilis. Tidak ada upload otomatis.
  Setelah IPA diekspor dan signature diperiksa secara terpisah oleh pemilik signing,
  gunakan `mobile_artifacts.py ios --source <signed.ipa> --output <directory>` untuk
  `SAMUDERA-v<VERSI>-b<BUILD>-iOS<MINIMUM>plus.ipa`. Perintah penamaan tidak
  memverifikasi signature dan tidak mengubah isi IPA.

## Validasi lokal

Jalankan dari root repo: `python -B .github/scripts/test_mobile_ci.py`.
Tes mencakup metadata split, ketidaksesuaian signer, nama IPA, bootstrap iOS
pada salinan konfigurasi native, dan dry-run Telegram tanpa koneksi. Validasi lokal Windows tidak menggantikan eksekusi
workflow bertanda tangan maupun kompilasi Xcode pada runner macOS.