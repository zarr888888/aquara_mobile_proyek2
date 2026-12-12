import 'dart:typed_data';

import 'package:intl/intl.dart';

import '../models/order_receipt.dart';

enum ThermalPaper {
  mm58(58, 32),
  mm80(80, 48);

  const ThermalPaper(this.mm, this.columns);
  final int mm, columns;
}

class ThermalReceipt {
  const ThermalReceipt();

  List<String> lines(OrderReceipt order, ThermalPaper paper) {
    final width = paper.columns;
    final date = DateTime.tryParse(order.createdAt ?? '');
    String money(int value) =>
        'Rp ${NumberFormat.decimalPattern('id_ID').format(value)}';
    return [
      ..._wrap('Pesanan ${order.kind} #${order.id}', width),
      ..._wrap(
        'Tanggal: ${date == null ? 'Tidak tersedia' : DateFormat('dd/MM/yyyy').format(date)}',
        width,
      ),
      '-' * width,
      ..._wrap(receiptText(order.product) ?? 'Produk tidak tersedia', width),
      ..._wrap(
        'Jumlah: ${receiptText(order.quantity) ?? 'Tidak tersedia'}',
        width,
      ),
      if (order.kind != 'Grosir') ...[
        if (order.unitPrice case final price?)
          ..._wrap('Harga satuan: ${money(price)}', width),
        if (order.total case final amount?)
          ..._wrap('Total: ${money(amount)}', width),
      ],
      if (order.kind == 'Grosir')
        ..._wrap('Nominal sesuai kesepakatan.', width),
      '-' * width,
      ..._wrap(
        'Pesanan: ${order.cancelled
            ? 'Batal'
            : order.confirmed
            ? 'Dikonfirmasi penjual'
            : 'Belum dikonfirmasi'}',
        width,
      ),
      if (receiptText(order.paymentStatus) case final status?)
        ..._wrap(
          'Pembayaran: ${order.paid
              ? 'Lunas tercatat'
              : status == 'Lunas'
              ? 'Tidak tercatat lunas'
              : status}',
          width,
        ),
    ];
  }

  Uint8List encode(OrderReceipt order, ThermalPaper paper) => _encode(
    order.paid ? 'Struk Pesanan' : 'Nota Pesanan',
    lines(order, paper),
  );

  Uint8List testPage(ThermalPaper paper) => _encode('Cetak Tes', [
    'Kertas ${paper.mm} mm',
    '-' * paper.columns,
    'Contoh: Ikan 2 kg',
    'Contoh total: Rp 25.000',
  ]);

  Uint8List _encode(String title, List<String> lines) => Uint8List.fromList([
    0x1b, 0x40, // Initialize.
    0x1b, 0x61, 1, // Center heading.
    ...'SAMUDERA\n$title\n'.codeUnits,
    0x1b, 0x61, 0,
    ...'${lines.join('\n')}\n\n\n'.codeUnits,
  ]);

  List<String> _wrap(String text, int width) {
    // Printable ASCII is common to ESC/POS code pages. Never emit control
    // bytes from order data, and keep quantities/amounts separate from names.
    final safe = text
        .replaceAll(RegExp(r'\s+'), ' ')
        .replaceAll(RegExp(r'[^ -~]', unicode: true), '?')
        .trim();
    final result = <String>[];
    var line = '';
    for (var word in safe.split(' ')) {
      if (line.isNotEmpty && line.length + 1 + word.length > width) {
        result.add(line);
        line = '';
      }
      while (word.length > width) {
        result.add(word.substring(0, width));
        word = word.substring(width);
      }
      line = line.isEmpty ? word : '$line $word';
    }
    if (line.isNotEmpty) result.add(line);
    return result;
  }
}
