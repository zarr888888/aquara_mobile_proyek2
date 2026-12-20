class MarketBuyer {
  const MarketBuyer({required this.name, this.whatsapp});

  final String name;
  final String? whatsapp;

  static MarketBuyer? parse(Object? value) {
    if (value is! Map) return null;
    final name = value['name'];
    final phone = value['whatsapp'];
    if (name is! String || name.trim().isEmpty) return null;
    return MarketBuyer(
      name: name.trim(),
      whatsapp: phone is String && RegExp(r'^\+?[0-9]{10,15}$').hasMatch(phone)
          ? phone
          : null,
    );
  }

  Uri? get whatsappUri {
    final phone = whatsapp;
    if (phone == null) return null;
    final digits = phone.replaceFirst('+', '');
    return Uri.https(
      'wa.me',
      digits.startsWith('0') ? '62${digits.substring(1)}' : digits,
    );
  }
}

const marketPaid = 'Lunas';

bool marketCancelled(Object? status) =>
    status is String &&
    const ['batal', 'dibatalkan'].contains(status.trim().toLowerCase());

String marketPaymentLabel(Object? status) => switch (status) {
  marketPaid => 'Sudah dibayar',
  'Belum Bayar' => 'Belum bayar',
  'DP' => 'Uang muka (DP)',
  _ when marketCancelled(status) => 'Tidak tercatat lunas',
  _ => 'Status belum dikenal',
};
