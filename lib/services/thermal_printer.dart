import 'package:flutter/services.dart';

class PairedPrinter {
  const PairedPrinter(this.address, this.name);
  final String address, name;
}

class PrinterFailure implements Exception {
  const PrinterFailure(this.code);
  final String code;

  String get message => switch (code) {
    'permission' =>
      'Izin Bluetooth ditolak. Izinkan Perangkat di sekitar di pengaturan Android, lalu coba lagi.',
    'off' =>
      'Bluetooth mati. Nyalakan Bluetooth Android, lalu muat ulang perangkat.',
    'unsupported' => 'Bluetooth Classic tidak tersedia pada perangkat ini.',
    'not_paired' =>
      'Printer belum dipasangkan. Pasangkan di pengaturan Bluetooth Android, lalu muat ulang.',
    'timeout' =>
      'Waktu cetak habis. Periksa apakah struk sudah keluar sebelum mencoba lagi.',
    'connection' =>
      'Koneksi printer gagal atau terputus. Periksa printer dan hasil cetak sebelum mencoba lagi.',
    'busy' => 'Pengiriman ke printer masih berlangsung.',
    _ => 'Data tidak dapat dikirim ke printer.',
  };
}

abstract interface class ThermalPrinter {
  Future<List<PairedPrinter>> paired();
  Future<void> send(String address, Uint8List bytes);
  Future<void> cancel();
}

class AndroidThermalPrinter implements ThermalPrinter {
  const AndroidThermalPrinter();
  static const _channel = MethodChannel('samudera/thermal_printer');

  Future<T?> _call<T>(String method, [Object? args]) async {
    try {
      return await _channel.invokeMethod<T>(method, args);
    } on PlatformException catch (e) {
      throw PrinterFailure(e.code);
    } on MissingPluginException {
      throw const PrinterFailure('unsupported');
    }
  }

  @override
  Future<List<PairedPrinter>> paired() async {
    final devices = await _call<List<Object?>>('paired') ?? [];
    return devices
        .map((device) {
          final row = device as Map<Object?, Object?>;
          return PairedPrinter(row['address'] as String, row['name'] as String);
        })
        .toList(growable: false);
  }

  @override
  Future<void> send(String address, Uint8List bytes) async {
    await _call<void>('send', {'address': address, 'bytes': bytes});
  }

  @override
  Future<void> cancel() async {
    await _call<void>('cancel');
  }
}
