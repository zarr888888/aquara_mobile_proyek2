import 'dart:async';

import 'package:aquara_mobile/models/order_receipt.dart';
import 'package:aquara_mobile/services/api_service.dart';
import 'package:aquara_mobile/services/session_service.dart';
import 'package:aquara_mobile/services/thermal_printer.dart';
import 'package:aquara_mobile/services/thermal_receipt.dart';
import 'package:aquara_mobile/widgets/thermal_print_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'services/fake_token_store.dart';

final retail = OrderReceipt.retail({
  'id': 72,
  'nama_ikan': 'Bandeng premium ${'x' * 70}\x1b\n segar',
  'satuan_jual': 'kg',
  'status_bayar': 'Belum Bayar',
  'harga_satuan': 30000,
  'total_harga': 32145,
  'confirmed_at': '2026-12-01',
  'created_at': '2026-12-01T08:00:00Z',
}, '1,25');

class FakePrinter implements ThermalPrinter {
  List<PairedPrinter> devices = [const PairedPrinter('test-id', 'Printer Uji')];
  PrinterFailure? listError;
  Completer<void>? job;
  final sends = <String>[];
  final payloads = <String>[];
  int cancellations = 0;

  @override
  Future<List<PairedPrinter>> paired() async {
    if (listError case final error?) throw error;
    return devices;
  }

  @override
  Future<void> send(String address, Uint8List bytes) async {
    sends.add(address);
    payloads.add(String.fromCharCodes(bytes));
    await job?.future;
  }

  @override
  Future<void> cancel() async {
    cancellations++;
    job?.completeError(const PrinterFailure('cancelled'));
  }
}

void main() {
  const formatter = ThermalReceipt();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  for (final paper in ThermalPaper.values) {
    test(
      '${paper.mm} mm wraps product, preserves official quantity and prices',
      () {
        final lines = formatter.lines(retail, paper);
        expect(
          lines,
          everyElement(hasLength(lessThanOrEqualTo(paper.columns))),
        );
        expect(
          lines,
          containsAll([
            'Pesanan Eceran #72',
            'Tanggal: 01/12/2026',
            '-' * paper.columns,
            'Jumlah: 1,25 kg',
            'Harga satuan: Rp 30.000',
            'Total: Rp 32.145',
            'Pesanan: Dikonfirmasi penjual',
            'Pembayaran: Belum Bayar',
          ]),
        );
        final bytes = formatter.encode(retail, paper);
        expect(bytes.take(5), [27, 64, 27, 97, 1]);
        expect(bytes.where((byte) => byte == 27), hasLength(3));
        expect(String.fromCharCodes(bytes), contains('SAMUDERA\nNota Pesanan'));
        expect(
          String.fromCharCodes(formatter.testPage(paper)),
          contains('Kertas ${paper.mm} mm'),
        );
      },
    );
  }

  test(
    'missing wholesale values do not become a zero total or paid status',
    () {
      final order = OrderReceipt(
        id: 1,
        kind: 'Grosir',
        product: '',
        quantity: '',
        paymentStatus: '',
        confirmed: true,
        createdAt: 'invalid',
      );
      final lines = formatter.lines(order, ThermalPaper.mm58).join('\n');
      expect(lines, contains('Tanggal: Tidak tersedia'));
      expect(lines, contains('Produk tidak tersedia'));
      expect(lines, contains('Jumlah: Tidak tersedia'));
      expect(lines, contains('Nominal sesuai kesepakatan.'));
      for (final invalid in ['Total:', 'Rp ', 'Lunas', 'Pembayaran:']) {
        expect(lines, isNot(contains(invalid)));
      }
    },
  );

  Future<void> open(WidgetTester tester, FakePrinter printer) async {
    await tester.binding.setSurfaceSize(const Size(320, 640));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final api = ApiService(session: SessionService(store: FakeTokenStore()));
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: const TextScaler.linear(1.3)),
          child: child!,
        ),
        home: ThermalPrintScreen(api: api, receipt: retail, printer: printer),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets(
    'selection persists, test sends sample only, rapid taps send once',
    (tester) async {
      final printer = FakePrinter();
      await open(tester, printer);
      expect(find.text('58 mm'), findsOneWidget);
      await tester.tap(find.byType(DropdownButton<String>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Printer Uji (test-id)').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('58 mm'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('80 mm').last);
      await tester.pumpAndSettle();
      await tester.pumpWidget(const SizedBox());
      await open(tester, printer);
      expect(find.text('80 mm'), findsOneWidget);
      expect(find.text('Printer Uji (test-id)'), findsOneWidget);
      printer.job = Completer<void>();
      await tester.ensureVisible(find.text('Cetak Tes'));
      await tester.tap(find.text('Cetak Tes'));
      await tester.tap(find.text('Cetak Tes'));
      await tester.pump();
      expect(printer.sends, ['test-id']);
      expect(printer.payloads.single, contains('Kertas 80 mm'));
      expect(printer.payloads.single, isNot(contains('#72')));
      printer.job!.complete();
      printer.job = null;
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Data struk dikirim ke printer'));
      expect(find.text('Data struk dikirim ke printer'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  for (final code in ['connection', 'timeout']) {
    testWidgets('$code reports failure without retry or success', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({
        'thermal_printer_address': 'test-id',
      });
      final printer = FakePrinter()..job = Completer<void>();
      await open(tester, printer);
      final print = find.text('Kirim struk ke printer');
      await tester.ensureVisible(print);
      await tester.tap(print);
      await tester.pump();
      expect(printer.payloads.single, contains('Pesanan Eceran #72'));
      printer.job!.completeError(PrinterFailure(code));
      await tester.pumpAndSettle();
      expect(find.text(PrinterFailure(code).message), findsOneWidget);
      expect(find.text('Data struk dikirim ke printer'), findsNothing);
      expect(printer.sends, hasLength(1));
    });
  }

  testWidgets('paired list errors and missing pairing block send', (
    tester,
  ) async {
    final printer = FakePrinter()
      ..listError = const PrinterFailure('permission');
    await open(tester, printer);
    for (final code in ['permission', 'off', 'not_paired']) {
      expect(find.text(PrinterFailure(code).message), findsOneWidget);
      await tester.scrollUntilVisible(find.text('Kirim struk ke printer'), 90);
      expect(
        tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
        isNull,
      );
      if (code == 'not_paired') break;
      printer.listError = code == 'permission'
          ? const PrinterFailure('off')
          : null;
      printer.devices = [];
      final reload = find.text('Muat ulang perangkat');
      await tester.ensureVisible(reload);
      await tester.tap(reload);
      await tester.pumpAndSettle();
    }
    expect(printer.sends, isEmpty);
  });

  testWidgets('leaving the screen cancels an in-flight send', (tester) async {
    SharedPreferences.setMockInitialValues({
      'thermal_printer_address': 'test-id',
    });
    final printer = FakePrinter()..job = Completer<void>();
    await open(tester, printer);
    final action = find.text('Kirim struk ke printer');
    await tester.ensureVisible(action);
    await tester.tap(action);
    await tester.pump();
    expect(printer.sends, hasLength(1));
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
    expect(printer.cancellations, 1);
    expect(tester.takeException(), isNull);
  });

  test(
    'channel forwards raw bytes and maps native connection failure',
    () async {
      const channel = MethodChannel('samudera/thermal_printer');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (call) async {
        expect(call.method, 'send');
        expect(call.arguments['address'], 'test-id');
        expect(call.arguments['bytes'], [27, 64]);
        throw PlatformException(code: 'connection');
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      await expectLater(
        const AndroidThermalPrinter().send(
          'test-id',
          Uint8List.fromList([27, 64]),
        ),
        throwsA(
          isA<PrinterFailure>().having((e) => e.code, 'code', 'connection'),
        ),
      );
    },
  );
}
