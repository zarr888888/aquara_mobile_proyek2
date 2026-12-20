import 'package:intl/intl.dart';

import 'market_order.dart';
import 'pre_order.dart';

const offPlatformPayment =
    'Pembayaran dilakukan langsung kepada penjual di luar SAMUDERA.';

String? receiptText(Object? value) =>
    value is String && value.trim().isNotEmpty ? value.trim() : null;

class OrderReceipt {
  OrderReceipt.retail(Map<String, dynamic> row, String quantity)
    : this(
        kind: 'Eceran',
        id: row['id'] as int,
        product: row['nama_ikan'] as String,
        quantity: '$quantity ${row['satuan_jual']}',
        paymentStatus: row['status_bayar'] as String,
        createdAt: receiptText(row['created_at']),
        confirmed: row['confirmed_at'] != null,
        buyer: receiptText(row['buyer_name']),
        seller: receiptText(row['seller_name']),
        unitPrice: row['harga_satuan'] as int,
        total: row['total_harga'] as int,
      );

  OrderReceipt.wholesale(PreOrder order)
    : this(
        kind: 'Grosir',
        id: order.id,
        product: order.productName ?? 'Produk #${order.pasarId}',
        quantity: '${order.tonnage} ton',
        paymentStatus: order.paymentStatus,
        createdAt: order.createdAt,
        pickupDate: order.pickupDate,
        confirmed: order.confirmedAt != null,
        buyer: order.buyerName,
        seller: order.sellerName,
      );

  OrderReceipt({
    required this.kind,
    required this.id,
    required this.product,
    required this.quantity,
    required this.paymentStatus,
    required this.confirmed,
    this.createdAt,
    this.pickupDate,
    this.buyer,
    this.seller,
    this.unitPrice,
    this.total,
  });

  final String kind, product, quantity, paymentStatus;
  final int id;
  final bool confirmed;
  final String? createdAt, pickupDate, buyer, seller;
  final int? unitPrice, total;

  bool get cancelled => marketCancelled(paymentStatus);
  bool get paid => !cancelled && paymentStatus == marketPaid;
  String get title => paid ? 'Struk Pesanan' : 'Bukti Pesanan';
  String get fileName => 'SAMUDERA-$kind-$id.pdf';

  String _date(String? value) {
    final parsed = value == null ? null : DateTime.tryParse(value);
    return parsed == null
        ? 'Tidak tersedia'
        : DateFormat('dd/MM/yyyy').format(parsed);
  }

  String _rupiah(int value) => NumberFormat.currency(
    locale: 'id_ID',
    symbol: 'Rp ',
    decimalDigits: 0,
  ).format(value);

  List<String> get lines => [
    'SAMUDERA',
    title,
    'Pesanan $kind #$id',
    'Tanggal pesanan: ${_date(createdAt)}',
    'Pembeli: ${receiptText(buyer) ?? 'Tidak tersedia'}',
    'Penjual: ${receiptText(seller) ?? 'Tidak tersedia'}',
    'Produk: $product',
    'Jumlah: $quantity',
    if (pickupDate != null) 'Pengambilan: ${_date(pickupDate)}',
    if (unitPrice case final price?) 'Harga satuan: ${_rupiah(price)}',
    if (total case final amount?) 'Total: ${_rupiah(amount)}',
    if (kind == 'Grosir' && total == null)
      'Nominal sesuai kesepakatan dengan penjual.',
    'Status pesanan: ${cancelled
        ? 'Batal'
        : confirmed
        ? 'Dikonfirmasi penjual'
        : 'Belum dikonfirmasi penjual'}',
    'Status pembayaran: ${paid ? 'Lunas tercatat' : marketPaymentLabel(paymentStatus)}',
    offPlatformPayment,
  ];
}
