import 'dart:convert';

import 'package:aquara_mobile/models/order_receipt.dart';
import 'package:aquara_mobile/services/api_service.dart';
import 'package:aquara_mobile/services/market_whatsapp.dart';
import 'package:aquara_mobile/services/order_receipt_pdf.dart';
import 'package:aquara_mobile/services/session_service.dart';
import 'package:aquara_mobile/widgets/order_receipt_actions.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'services/fake_token_store.dart';

OrderReceipt sample(String status, {String kind = 'Grosir'}) => OrderReceipt(
  kind: kind,
  id: 8,
  product: 'Bandeng & Kerupuk',
  quantity: '2,50 ton',
  paymentStatus: status,
  confirmed: true,
  createdAt: '2026-12-01T08:00:00Z',
  pickupDate: '2026-12-10',
  buyer: 'Pembeli uji',
  seller: 'Penjual uji',
);

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  test('receipt uses saved amounts, distinguishes DP, Lunas and Batal', () {
    final receipt = OrderReceipt.retail({
      'id': 5,
      'nama_ikan': 'Terasi',
      'satuan_jual': 'kemasan',
      'status_bayar': 'DP',
      'harga_satuan': 3000,
      'total_harga': 45000,
      'harga': 99999,
    }, '15');
    expect(
      receipt.lines,
      containsAll([
        'Bukti Pesanan',
        'Pesanan Eceran #5',
        'Jumlah: 15 kemasan',
        'Harga satuan: Rp 3.000',
        'Total: Rp 45.000',
        'Status pembayaran: Uang muka (DP)',
        offPlatformPayment,
      ]),
    );
    final paid = sample('Lunas');
    expect(
      paid.lines,
      containsAll([
        'Struk Pesanan',
        'Status pembayaran: Lunas tercatat',
        'Nominal sesuai kesepakatan dengan penjual.',
        'Tanggal pesanan: 01/12/2026',
        'Pengambilan: 10/12/2026',
        'Pembeli: Pembeli uji',
        'Penjual: Penjual uji',
      ]),
    );
    expect(paid.lines.join(' '), isNot(contains('Rp 0')));
    expect(
      sample('Batal').lines,
      containsAll(['Bukti Pesanan', 'Status pesanan: Batal']),
    );
    expect(sample('Batal').lines.join(' '), isNot(contains('Lunas tercatat')));
  });

  test('Pasar and receipt normalize the target and preserve a draft only', () {
    final uri = marketWhatsAppUri(
      ' (0812) 3456-7890 ',
      message: 'Pesanan #8 & bandeng',
    )!;
    expect(uri.host, 'wa.me');
    expect(uri.path, '/6281234567890');
    expect(uri.queryParameters['text'], 'Pesanan #8 & bandeng');
    for (final invalid in [
      null,
      '',
      'GL0123456789',
      '123',
      '++++',
      '00000000000',
    ]) {
      expect(marketWhatsAppUri(invalid), isNull);
    }
  });

  testWidgets('buyer actions open thermal setup instead of PDF', (
    tester,
  ) async {
    const channel = MethodChannel('samudera/thermal_printer');
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'paired');
      return <Object>[];
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await tester.binding.setSurfaceSize(const Size(320, 640));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final session = SessionService(store: FakeTokenStore());
    await session.saveIfCurrent(
      'local-test',
      user: {'id': 1, 'name': 'Pembeli uji'},
    );
    final api = ApiService(session: session);
    Future<void> open(String status, String? number) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: OrderReceiptActions(
              api: api,
              receipt: sample(status),
              isBuyer: true,
              enabled: true,
              sellerWhatsApp: number,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    await open('Belum Bayar', '081234567890');
    expect(find.text('Nego via WhatsApp'), findsOneWidget);
    await open('Lunas', '081234567890');
    expect(find.text('Hubungi Penjual via WhatsApp'), findsOneWidget);
    await open('Lunas', null);
    expect(find.text('WhatsApp penjual belum tersedia.'), findsOneWidget);
    await tester.tap(find.text('Cetak Struk/Nota'));
    await tester.pumpAndSettle();
    expect(find.text('58 mm'), findsOneWidget);
    expect(find.text('Cetak Tes'), findsOneWidget);
    expect(find.text('Simpan PDF'), findsNothing);
  });

  testWidgets(
    'exports a single grayscale PDF page for each actual paper width',
    (tester) async {
      for (final paper in ReceiptPaper.values) {
        final bytes = (await tester.runAsync(
          () => buildReceiptPdf(sample('Lunas').lines, paper),
        ))!;
        final text = latin1.decode(bytes);
        expect(text, startsWith('%PDF-1.4'));
        expect(
          text,
          contains('/MediaBox [0 0 ${paper.points.toStringAsFixed(3)} '),
        );
        expect(text, contains('/ColorSpace /DeviceGray'));
        final xref = int.parse(
          RegExp(r'startxref\n(\d+)').firstMatch(text)![1]!,
        );
        expect(text.substring(xref), startsWith('xref\n0 6\n'));
        final offsets = text
            .substring(xref)
            .split('\n')
            .skip(3)
            .take(5)
            .toList();
        for (var i = 0; i < offsets.length; i++) {
          expect(
            text.substring(int.parse(offsets[i].substring(0, 10))),
            startsWith('${i + 1} 0 obj\n'),
          );
        }
      }
    },
  );
}
