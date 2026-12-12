import '../models/order_receipt.dart';
import '../widgets/order_receipt_actions.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../models/market_order.dart';
import '../services/api_service.dart';
import '../services/api_result.dart';
import '../services/retail_api.dart';
import '../widgets/session_boundary.dart';
import '../widgets/profile_cooldown_state.dart';
import '../widgets/market_order_widgets.dart';
import '../models/pasar_item.dart';

class RetailScreen extends StatelessWidget {
  const RetailScreen({
    super.key,
    required this.api,
    this.product,
    this.orderId,
    this.onChanged,
  }) : assert(product == null || orderId == null);

  final ApiService api;
  final Map<String, dynamic>? product;
  final int? orderId;
  final ValueChanged<RetailRow>? onChanged;
  @override
  Widget build(BuildContext context) => SessionBoundary(
    api: api,
    builder: (_) => _Retail(api, product, orderId, onChanged),
  );
}

class _Retail extends StatefulWidget {
  const _Retail(this.api, this.product, this.orderId, this.onChanged);
  final ApiService api;
  final Map<String, dynamic>? product;
  final int? orderId;
  final ValueChanged<RetailRow>? onChanged;
  @override
  State<_Retail> createState() => _RetailState();
}

enum _RetailAction { confirm, markPaid }

class _RetailState extends State<_Retail>
    with
        SessionOwnedState<_Retail>,
        WidgetsBindingObserver,
        ProfileCooldownState<_Retail> {
  @override
  get stateSession => widget.api.session;
  final input = TextEditingController();
  String? unit, message;
  bool busy = false, done = false, _opening = false;
  bool _reviewingPayment = false;
  int page = 1, last = 1;
  List<RetailRow> rows = [];
  bool get detail => widget.orderId != null;
  bool get seller =>
      widget.product != null &&
      ownsPasar(widget.product!, stateSession.metadata['user_id']);
  bool _isOrderSeller(RetailRow row) {
    final viewer = int.tryParse(stateSession.metadata['user_id'] ?? '');
    return viewer == row['seller_id'] && viewer != row['buyer_id'];
  }

  @override
  void initState() {
    super.initState();
    openProfileCooldown();
    unit = widget.product?['satuan_jual'];
    if (widget.product == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (sessionActive) run();
      });
    }
  }

  @override
  void dispose() {
    input.dispose();
    rows = [];
    super.dispose();
  }

  Future<void> run({
    int? next,
    _RetailAction? action,
    bool submit = false,
  }) async {
    if (!sessionActive ||
        busy ||
        _reviewingPayment ||
        profileWait > 0 ||
        (submit && done)) {
      return;
    }
    if (action != null) {
      final row = rows.singleOrNull;
      if (!detail || row == null || !_isOrderSeller(row)) return;
      if (action == _RetailAction.confirm && row['confirmed_at'] != null) {
        return;
      }
      if (action == _RetailAction.markPaid && !_canMarkPaid(row)) return;
    }
    if (action == _RetailAction.markPaid) {
      _reviewingPayment = true;
      try {
        if (!await confirmMarketPayment(context)) return;
      } finally {
        _reviewingPayment = false;
      }
      if (!sessionActive || busy) return;
    }
    setState(() {
      busy = true;
      message = null;
    });
    final owner = await stateSession.snapshot();
    if (!mounted || !sessionActive || !stateSession.owns(owner)) return;
    final p = widget.product;
    ApiFailure? failure;
    if (submit && p != null) {
      final text = input.text.trim().replaceAll(',', '.');
      if (seller) {
        final price = int.tryParse(text);
        if (unit == null || price == null || price < 1 || price > 999999999) {
          setState(() {
            busy = false;
            message = 'Pilih satuan dan isi harga rupiah bulat positif.';
          });
          return;
        }
        final r = await widget.api.retailOffer(owner, p['id'], unit!, price);
        failure = r.failure;
        if (!sessionActive) return;
        if (r.isSuccess) {
          done = true;
          message = 'Penawaran tersimpan.';
        }
      } else {
        if (unit == null || !validRetailQuantity(unit!, text)) {
          setState(() {
            busy = false;
            message = 'Jumlah tidak valid untuk satuan ini.';
          });
          return;
        }
        final r = await widget.api.retailBuy(
          owner,
          p['id'],
          unit!,
          p['harga'],
          text,
        );
        failure = r.failure;
        if (!sessionActive) return;
        if (r.isSuccess) {
          done = true;
          rows = [r.data!];
          message = 'Pesanan tersimpan.';
        } else if (r.statusCode == 409) {
          done = true;
          message = 'Penawaran berubah. Kembali dan muat ulang Pasar.';
        } else if (r.statusCode == null ||
            r.statusCode == 201 ||
            (r.statusCode ?? 0) >= 500) {
          done = true;
          message = 'Hasil belum pasti. Periksa riwayat sebelum memesan lagi.';
        }
      }
    } else if (widget.orderId case final id?) {
      final r = switch (action) {
        _RetailAction.confirm => await widget.api.retailConfirm(owner, id),
        _RetailAction.markPaid => await widget.api.markRetailPaid(owner, id),
        null => await widget.api.retailDetail(owner, id),
      };
      failure = r.failure;
      if (!sessionActive || !stateSession.owns(owner)) return;
      if (r.isSuccess) {
        rows = [r.data!];
        if (action != null) widget.onChanged?.call(r.data!);
      } else if (action == null || r.statusCode == 403 || r.statusCode == 404) {
        rows = [];
      }
    } else {
      final n = next ?? 1;
      final r = await widget.api.retailHistory(owner, n);
      failure = r.failure;
      if (!sessionActive) return;
      if (r.isSuccess) {
        rows = r.data!.rows;
        page = n;
        last = r.data!.last;
      }
    }
    if (!sessionActive) return;
    setState(() {
      busy = false;
      if (failure != null) {
        recordProfileFailure(failure);
        message ??= failure.message;
      }
    });
  }

  bool _canMarkPaid(RetailRow row) =>
      row['can_mark_paid'] == true && row['status_bayar'] != marketPaid;

  Future<void> _openDetail(int id) async {
    if (!sessionActive || busy || _opening) return;
    _opening = true;
    final owner = await stateSession.snapshot();
    try {
      if (!mounted || !sessionActive || !stateSession.owns(owner)) return;
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => RetailScreen(
            api: widget.api,
            orderId: id,
            onChanged: (updated) {
              if (!sessionActive || !stateSession.owns(owner)) return;
              setState(() {
                rows = [
                  for (final row in rows) row['id'] == id ? updated : row,
                ];
              });
            },
          ),
        ),
      );
    } finally {
      _opening = false;
    }
  }

  String _rupiah(int value) => NumberFormat.currency(
    locale: 'id_ID',
    symbol: 'Rp ',
    decimalDigits: 0,
  ).format(value);

  String _quantity(RetailRow row) => (row['jumlah'] as String)
      .replaceFirst(RegExp(r'\.?0+$'), '')
      .replaceFirst('.', ',');

  Widget _summary(RetailRow row) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (!detail && _isOrderSeller(row)) const Text('Pesanan Masuk'),
        MarketBuyerInfo(
          isSeller: _isOrderSeller(row),
          wholesale: false,
          buyer: MarketBuyer.parse(row['buyer']),
          contactAction: detail,
        ),
        Text(
          '${_quantity(row)} ${row['satuan_jual']} · Total ${_rupiah(row['total_harga'])}',
        ),
        if (detail) Text('Harga per satuan: ${_rupiah(row['harga_satuan'])}'),
        Text('Status pembayaran: ${marketPaymentLabel(row['status_bayar'])}'),
        if (marketCancelled(row['status_bayar']))
          const Text('Pesanan batal')
        else if (row['confirmed_at'] != null)
          const Text('Dikonfirmasi penjual')
        else if (row['status_bayar'] != marketPaid)
          const Text('Menunggu konfirmasi penjual'),
      ],
    );
  }

  Widget _row(RetailRow row, bool enabled) {
    final title = 'Pesanan #${row['id']} • ${row['nama_ikan']}';
    if (!detail) {
      return Card(
        child: ListTile(
          key: ValueKey('retail-order-${row['id']}'),
          title: Text(title),
          subtitle: _summary(row),
          trailing: const Icon(Icons.chevron_right),
          onTap: enabled ? () => _openDetail(row['id']) : null,
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 8),
        _summary(row),
        OrderReceiptActions(
          api: widget.api,
          receipt: OrderReceipt.retail(row, _quantity(row)),
          isBuyer: !_isOrderSeller(row),
          enabled: enabled,
          sellerWhatsApp: receiptText(row['seller_whatsapp']),
        ),
        if (_isOrderSeller(row) &&
            row['confirmed_at'] == null &&
            !marketCancelled(row['status_bayar']) &&
            row['status_bayar'] != marketPaid)
          FilledButton(
            onPressed: enabled
                ? () => run(action: _RetailAction.confirm)
                : null,
            child: const Text('Konfirmasi pesanan'),
          ),
        if (_isOrderSeller(row) && _canMarkPaid(row))
          FilledButton.icon(
            onPressed: enabled
                ? () => run(action: _RetailAction.markPaid)
                : null,
            icon: const Icon(Icons.check_circle_outline),
            label: const Text('Tandai sudah dibayar'),
          ),
      ],
    );
  }

  Widget _section(String title) => Padding(
    padding: const EdgeInsets.only(top: 14, bottom: 6),
    child: Text(title, style: Theme.of(context).textTheme.titleMedium),
  );

  @override
  Widget build(BuildContext context) {
    final p = widget.product;
    final enabled = !busy && profileWait == 0;
    final history = p == null && !detail;
    return Scaffold(
      appBar: AppBar(
        title: Text(detail ? 'Detail pesanan eceran' : 'Pesanan eceran'),
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            const Text(
              'Pembayaran dilakukan langsung kepada penjual di luar aplikasi.',
            ),
            if (p != null) ...[
              Text('${p['nama_ikan']}'),
              if (seller)
                DropdownButton<String>(
                  hint: const Text('Pilih satuan jual'),
                  value: unit,
                  items: [
                    for (final u in ['kg', 'ekor', 'kemasan'])
                      DropdownMenuItem(value: u, child: Text(u)),
                  ],
                  onChanged: enabled && !done
                      ? (v) => setState(() => unit = v)
                      : null,
                )
              else
                Text('Rp ${p['harga']} / $unit'),
              TextField(
                controller: input,
                enabled: enabled && !done,
                keyboardType: TextInputType.numberWithOptions(
                  decimal: !seller && unit == 'kg',
                ),
                decoration: InputDecoration(
                  labelText: seller
                      ? 'Harga rupiah per satuan'
                      : 'Jumlah ($unit)',
                  helperText: !seller && unit == 'kg'
                      ? 'Maksimal 3 angka desimal'
                      : null,
                ),
              ),
              if (!seller) const Text(marketOrderContactNotice),
              FilledButton(
                onPressed: enabled && !done ? () => run(submit: true) : null,
                child: Text(
                  seller ? 'Simpan harga dan satuan' : 'Pesan kepada penjual',
                ),
              ),
            ] else
              TextButton(
                onPressed: enabled ? () => run(next: page) : null,
                child: Text(
                  detail ? 'Muat ulang detail' : 'Muat ulang riwayat',
                ),
              ),
            if (busy) const LinearProgressIndicator(),
            if (message != null) Text(message!),
            if (profileWait > 0) Text(profileWaitMessage),
            if (history && !busy && message == null && rows.isEmpty)
              const Text('Belum ada pesanan eceran.'),
            if (history) ...[
              if (rows.any((row) => row['status_bayar'] != marketPaid))
                _section('Belum lunas'),
              for (final row in rows.where(
                (row) => row['status_bayar'] != marketPaid,
              ))
                _row(row, enabled),
              if (rows.any((row) => row['status_bayar'] == marketPaid))
                _section('Selesai'),
              for (final row in rows.where(
                (row) => row['status_bayar'] == marketPaid,
              ))
                _row(row, enabled),
            ] else
              for (final row in rows) _row(row, enabled),
            if (page > 1)
              TextButton(
                onPressed: enabled ? () => run(next: page - 1) : null,
                child: const Text('Sebelumnya'),
              ),
            if (page < last)
              TextButton(
                onPressed: enabled ? () => run(next: page + 1) : null,
                child: const Text('Berikutnya'),
              ),
          ],
        ),
      ),
    );
  }
}
