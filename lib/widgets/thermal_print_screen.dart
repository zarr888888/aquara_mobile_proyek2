import 'dart:async';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/order_receipt.dart';
import '../services/api_service.dart';
import '../services/thermal_printer.dart';
import '../services/thermal_receipt.dart';
import 'session_boundary.dart';

class ThermalPrintScreen extends StatefulWidget {
  const ThermalPrintScreen({
    super.key,
    required this.api,
    required this.receipt,
    this.printer = const AndroidThermalPrinter(),
  });

  final ApiService api;
  final OrderReceipt receipt;
  final ThermalPrinter printer;

  @override
  State<ThermalPrintScreen> createState() => _ThermalPrintScreenState();
}

class _ThermalPrintScreenState extends State<ThermalPrintScreen>
    with SessionOwnedState<ThermalPrintScreen> {
  static const _addressKey = 'thermal_printer_address';
  static const _paperKey = 'thermal_printer_paper_mm';
  static const _format = ThermalReceipt();

  @override
  get stateSession => widget.api.session;

  late final StreamSubscription<int> _sessionChanges;
  SharedPreferences? _preferences;
  List<PairedPrinter> _devices = [];
  ThermalPaper _paper = ThermalPaper.mm58;
  String? _address, _deviceMessage, _printMessage, _preferenceMessage;
  bool _loading = false, _sending = false, _saving = false;
  bool get _busy => _loading || _sending || _saving;

  @override
  void initState() {
    super.initState();
    _sessionChanges = stateSession.changes.listen((_) {
      if (!sessionActive) _cancelSend();
    });
    unawaited(_load());
  }

  Future<void> _load() async {
    if (!sessionActive || _busy) return;
    setState(() {
      _loading = true;
      _deviceMessage = null;
      _printMessage = null;
      _devices = [];
    });
    try {
      if (_preferences == null) {
        try {
          final prefs = await SharedPreferences.getInstance();
          if (!sessionActive) return;
          _preferences = prefs;
          _address ??= prefs.getString(_addressKey);
          _paper = prefs.getInt(_paperKey) == 80
              ? ThermalPaper.mm80
              : ThermalPaper.mm58;
          _preferenceMessage = null;
        } catch (_) {
          _preferenceMessage = 'Pilihan printer tidak dapat dimuat.';
        }
      }
      if (!sessionActive) return;
      final devices = await widget.printer.paired();
      if (!sessionActive) return;
      _devices = devices;
      if (devices.isEmpty) {
        _deviceMessage = const PrinterFailure('not_paired').message;
      } else if (_address != null &&
          !devices.any((d) => d.address == _address)) {
        _deviceMessage =
            'Printer tersimpan tidak ditemukan. Pilih perangkat lain atau pasangkan kembali.';
      }
    } on PrinterFailure catch (error) {
      _deviceMessage = error.message;
    } catch (_) {
      _deviceMessage = 'Daftar perangkat Bluetooth tidak dapat dimuat.';
    } finally {
      setState(() => _loading = false);
    }
  }

  Future<void> _select({String? address, ThermalPaper? paper}) async {
    if (!sessionActive || _busy) return;
    setState(() {
      _saving = true;
      _printMessage = null;
      if (address != null) {
        _address = address;
        _deviceMessage = null;
      }
      if (paper != null) _paper = paper;
    });
    try {
      final prefs = _preferences ?? await SharedPreferences.getInstance();
      if (!sessionActive) return;
      _preferences = prefs;
      final saved = address != null
          ? await prefs.setString(_addressKey, address)
          : await prefs.setInt(_paperKey, _paper.mm);
      _preferenceMessage = saved
          ? null
          : 'Pilihan printer tidak dapat disimpan.';
    } catch (_) {
      _preferenceMessage = 'Pilihan printer tidak dapat disimpan.';
    } finally {
      setState(() => _saving = false);
    }
  }

  String? get _selectedAddress =>
      _devices.any((d) => d.address == _address) ? _address : null;

  Future<void> _print({required bool test}) async {
    final address = _selectedAddress;
    if (!sessionActive || _busy || address == null) return;
    setState(() {
      _sending = true;
      _printMessage = null;
    });
    try {
      final bytes = test
          ? _format.testPage(_paper)
          : _format.encode(widget.receipt, _paper);
      await widget.printer.send(address, bytes);
      _printMessage = 'Data struk dikirim ke printer';
    } on PrinterFailure catch (error) {
      _printMessage = error.message;
    } catch (_) {
      _printMessage = 'Data tidak dapat dikirim ke printer.';
    } finally {
      setState(() => _sending = false);
    }
  }

  void _cancelSend() {
    if (!_sending) return;
    _sending = false;
    unawaited(widget.printer.cancel().catchError((Object _) {}));
  }

  @override
  void dispose() {
    _sessionChanges.cancel();
    _cancelSend();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Cetak Struk/Nota')),
    body: ListView(
      padding: const EdgeInsets.all(16),
      children: [
        const Text(
          'Pilih printer thermal Bluetooth Classic (SPP) yang sudah dipasangkan di pengaturan Android.',
        ),
        const SizedBox(height: 12),
        DropdownButton<String>(
          isExpanded: true,
          value: _selectedAddress,
          hint: const Text('Pilih printer'),
          items: [
            for (final device in _devices)
              DropdownMenuItem(
                value: device.address,
                child: Text(
                  '${device.name} (${device.address})',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
          ],
          onChanged: _busy || _devices.isEmpty
              ? null
              : (address) => _select(address: address),
        ),
        OutlinedButton(
          onPressed: _busy ? null : _load,
          child: const Text('Muat ulang perangkat'),
        ),
        if (_deviceMessage case final message?) Text(message),
        const SizedBox(height: 12),
        const Text('Ukuran kertas'),
        DropdownButton<ThermalPaper>(
          isExpanded: true,
          value: _paper,
          items: [
            for (final paper in ThermalPaper.values)
              DropdownMenuItem(value: paper, child: Text('${paper.mm} mm')),
          ],
          onChanged: _busy ? null : (paper) => _select(paper: paper),
        ),
        if (_preferenceMessage case final message?) Text(message),
        const SizedBox(height: 12),
        OutlinedButton(
          onPressed: _busy || _selectedAddress == null
              ? null
              : () => _print(test: true),
          child: const Text('Cetak Tes'),
        ),
        FilledButton(
          onPressed: _busy || _selectedAddress == null
              ? null
              : () => _print(test: false),
          child: const Text('Kirim struk ke printer'),
        ),
        if (_loading || _sending)
          LinearProgressIndicator(
            semanticsLabel: _sending
                ? 'Mengirim data struk'
                : 'Memuat perangkat Bluetooth',
          ),
        if (_printMessage case final message?)
          Semantics(liveRegion: true, child: Text(message)),
      ],
    ),
  );
}
