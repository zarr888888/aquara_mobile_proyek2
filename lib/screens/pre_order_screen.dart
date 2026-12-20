import '../models/order_receipt.dart';
import '../widgets/order_receipt_actions.dart';
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/intl.dart';
import '../models/pasar_item.dart';
import '../models/market_order.dart';
import '../models/pre_order.dart';
import '../services/api_result.dart';
import '../services/api_service.dart';
import '../services/session_service.dart';
import '../widgets/session_boundary.dart';
import '../widgets/profile_cooldown_state.dart';
import '../widgets/market_order_widgets.dart';

enum PreOrderView { form, history, detail }

/// Each entry (including direct detail navigation) has its own lazy session guard.
class PreOrderScreen extends StatelessWidget {
  const PreOrderScreen({
    super.key,
    this.api,
    this.view = PreOrderView.form,
    this.id,
    this.clock,
    this.onChanged,
  });
  final ApiService? api;
  final PreOrderView view;
  final int? id;
  final DateTime Function()? clock;
  final ValueChanged<PreOrder>? onChanged;

  @override
  Widget build(BuildContext context) => SessionBoundary(
    api: api,
    builder: (_) => _OrderContent(
      api: api ?? ApiService(),
      view: view,
      id: id,
      clock: clock,
      onChanged: onChanged,
    ),
  );
}

class _OrderContent extends StatefulWidget {
  const _OrderContent({
    required this.api,
    required this.view,
    this.id,
    this.clock,
    this.onChanged,
  });
  final ApiService api;
  final PreOrderView view;
  final int? id;
  final DateTime Function()? clock;
  final ValueChanged<PreOrder>? onChanged;
  @override
  State<_OrderContent> createState() => _OrderState();
}

class _OrderState extends State<_OrderContent>
    with
        SessionOwnedState<_OrderContent>,
        WidgetsBindingObserver,
        ProfileCooldownState<_OrderContent> {
  @override
  SessionService get stateSession => widget.api.session;
  @override
  DateTime profileNow() => widget.clock?.call() ?? DateTime.now();
  final _tonnage = TextEditingController();
  DateTime? _pickupDate;
  bool _pickingDate = false;
  bool _reviewingPayment = false;
  StreamSubscription<int>? _subscription;
  List<PreOrder> _items = [];
  PreOrder? _detail;
  PreOrderPage? _page;
  String? _productName;
  bool _eligible = false;
  bool _busy = false;
  bool _loadingMore = false;
  bool _opening = false;
  bool _sent = false;
  bool _uncertain = false;
  bool _checked = false;
  bool _loaded = false;
  int _operation = 0;
  ApiFailure? _failure;

  @override
  void initState() {
    super.initState();
    openProfileCooldown();
    _subscription = stateSession.changes.listen((_) {
      if (!sessionActive) _clear();
    });
    _load();
  }

  void _clear() {
    _operation++;
    _tonnage.clear();
    _pickupDate = null;
    _items = [];
    _detail = null;
    _page = null;
    _productName = null;
    _eligible = false;
    _failure = null;
  }

  bool _valid(SessionSnapshot owner, int operation) =>
      sessionActive && stateSession.owns(owner) && operation == _operation;

  void _finish(ApiFailure? failure) {
    _busy = false;
    _loadingMore = false;
    _failure = failure;
    if (failure != null) recordProfileFailure(failure);
  }

  Future<void> _load({bool more = false}) async {
    if (!sessionActive ||
        profileWait > 0 ||
        (_busy &&
            !(widget.view == PreOrderView.history && !more && _loadingMore)) ||
        (more && !(_page?.hasNext ?? false))) {
      return;
    }
    final operation = ++_operation;
    final page = more ? _page!.currentPage + 1 : 1;
    setState(() {
      _busy = true;
      _loadingMore = more;
      _failure = null;
    });
    final owner = await stateSession.snapshot();
    if (!_valid(owner, operation)) return;
    if (widget.view == PreOrderView.form) {
      final result = await widget.api.fetchPasar(expectedSession: owner);
      if (!_valid(owner, operation)) return;
      setState(() {
        _eligible = false;
        _productName = null;
        if (result.isSuccess) {
          for (final product in result.data!) {
            if (product['id'] == widget.id &&
                canPreOrderPasar(product, stateSession.metadata['user_id'])) {
              _eligible = true;
              _productName = product['nama_ikan'] as String;
              break;
            }
          }
        }
        _loaded = result.isSuccess;
        _finish(result.failure);
      });
    } else if (widget.view == PreOrderView.history) {
      final result = await widget.api.preOrderHistory(
        expectedSession: owner,
        page: page,
      );
      if (!_valid(owner, operation)) return;
      setState(() {
        if (result.isSuccess) {
          final byId = <int, PreOrder>{
            if (more)
              for (final item in _items) item.id: item,
            for (final item in result.data!.items) item.id: item,
          };
          _items = byId.values.toList();
          _page = result.data;
          _loaded = true;
        }
        _finish(result.failure);
      });
    } else {
      final result = await widget.api.preOrderDetail(
        widget.id ?? 0,
        expectedSession: owner,
      );
      if (!_valid(owner, operation)) return;
      setState(() {
        // Do not keep a previously accessible detail after a denied refresh.
        _detail = result.data;
        _loaded = result.isSuccess;
        _finish(result.failure);
      });
    }
  }

  Future<void> _pickDate() async {
    if (!sessionActive || _busy || _pickingDate || profileWait > 0) return;
    _pickingDate = true;
    FocusManager.instance.primaryFocus?.unfocus();
    // Match Laravel's date-only validation in its configured timezone (UTC).
    final today = DateUtils.dateOnly(profileNow().toUtc());
    final initial = _pickupDate;
    try {
      final date = await showDatePicker(
        context: context,
        firstDate: today,
        lastDate: DateTime(9999, 12, 31),
        initialDate: initial != null && !initial.isBefore(today)
            ? initial
            : today,
        currentDate: today,
        initialEntryMode: DatePickerEntryMode.calendarOnly,
        helpText: 'Pilih tanggal pengambilan',
        cancelText: 'Batal',
        confirmText: 'Pilih',
        builder: (context, child) => Localizations.override(
          context: context,
          locale: const Locale('id'),
          delegates: GlobalMaterialLocalizations.delegates,
          child: child,
        ),
      );
      if (!sessionActive || date == null) return;
      setState(() => _pickupDate = date);
    } finally {
      _pickingDate = false;
    }
  }

  Future<void> _submit() async {
    if (!sessionActive ||
        _busy ||
        _sent ||
        !_eligible ||
        profileWait > 0 ||
        (_uncertain && !_checked)) {
      return;
    }
    final operation = ++_operation;
    setState(() => _busy = true);
    final owner = await stateSession.snapshot();
    if (!_valid(owner, operation)) return;
    final result = await widget.api.createPreOrder(
      expectedSession: owner,
      pasarId: widget.id!,
      tonnage: _tonnage.text,
      pickupDate: _pickupDate?.toIso8601String().substring(0, 10) ?? '',
    );
    if (!_valid(owner, operation)) return;
    setState(() {
      _finish(result.failure);
      if (result.isSuccess) {
        _detail = result.data;
        _sent = true;
        _uncertain = false;
        _tonnage.clear();
        _pickupDate = null;
      } else {
        _uncertain =
            _uncertain ||
            const [
              ApiErrorKind.timeout,
              ApiErrorKind.network,
              ApiErrorKind.invalidResponse,
              ApiErrorKind.server,
            ].contains(result.failure!.kind) ||
            (result.statusCode ?? 0) >= 500;
        _checked = false;
      }
    });
  }

  bool _isSeller(PreOrder order) {
    final viewerId = int.tryParse(stateSession.metadata['user_id'] ?? '');
    return viewerId != null && viewerId != order.userId;
  }

  Future<void> _confirm({bool payment = false}) async {
    final order = _detail;
    if (!sessionActive ||
        _busy ||
        _reviewingPayment ||
        profileWait > 0 ||
        order == null ||
        !_isSeller(order) ||
        !(payment ? order.canMarkPaid && !order.paid : order.canConfirm)) {
      return;
    }
    if (payment) {
      _reviewingPayment = true;
      try {
        if (!await confirmMarketPayment(context)) return;
      } finally {
        _reviewingPayment = false;
      }
      if (!sessionActive || _busy || _detail != order) return;
    }
    final operation = ++_operation;
    setState(() => _busy = true);
    final owner = await stateSession.snapshot();
    if (!_valid(owner, operation)) return;
    final result = payment
        ? await widget.api.markPreOrderPaid(order.id, expectedSession: owner)
        : await widget.api.confirmPreOrder(order.id, expectedSession: owner);
    if (!_valid(owner, operation)) return;
    setState(() {
      if (result.isSuccess ||
          result.statusCode == 403 ||
          result.statusCode == 404) {
        _detail = result.data;
      }
      _finish(result.failure);
    });
    if (result.isSuccess) widget.onChanged?.call(result.data!);
  }

  Future<void> _open(PreOrderView view, [int? id]) async {
    if (!sessionActive || _opening) return;
    _opening = true;
    final owner = await stateSession.snapshot();
    if (!mounted || !sessionActive || !stateSession.owns(owner)) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => PreOrderScreen(
          api: widget.api,
          view: view,
          id: id,
          clock: widget.clock,
          onChanged: (updated) {
            if (!mounted || !sessionActive || !stateSession.owns(owner)) return;
            setState(() {
              _items = [
                for (final item in _items)
                  if (item.id == updated.id) updated else item,
              ];
            });
          },
        ),
      ),
    );
    if (!sessionActive || !stateSession.owns(owner)) return;
    setState(() {
      _opening = false;
      if (_uncertain && view == PreOrderView.history) _checked = true;
    });
  }

  @override
  void dispose() {
    _subscription?.cancel();
    _clear();
    _tonnage.dispose();
    super.dispose();
  }

  Widget _summary(PreOrder order) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        'Pesanan #${order.id}',
        style: Theme.of(context).textTheme.titleLarge,
      ),
      Text(order.productName ?? 'Produk #${order.pasarId}'),
      MarketBuyerInfo(
        isSeller: _isSeller(order),
        wholesale: true,
        buyer: order.buyer,
        contactAction: widget.view == PreOrderView.detail,
      ),
      Text('Tonase: ${order.tonnage} ton'),
      Text('Pengambilan: ${_formatPickup(order)}'),
      Text('Status pembayaran: ${order.statusLabel}'),
      if (marketCancelled(order.paymentStatus))
        const Text('Pesanan batal')
      else if (order.confirmedAt != null)
        const Text('Dikonfirmasi penjual')
      else if (!order.paid)
        const Text('Menunggu konfirmasi penjual'),
      const Text(
        'Pembayaran dilakukan langsung kepada penjual di luar aplikasi.',
      ),
      if (widget.view == PreOrderView.detail)
        OrderReceiptActions(
          api: widget.api,
          receipt: OrderReceipt.wholesale(order),
          isBuyer: !_isSeller(order),
          enabled: !_busy && profileWait == 0,
          sellerWhatsApp: order.sellerWhatsApp,
        ),
      if (widget.view == PreOrderView.detail &&
          _isSeller(order) &&
          order.canConfirm &&
          !marketCancelled(order.paymentStatus) &&
          !order.paid)
        FilledButton(
          onPressed: _busy || profileWait > 0 ? null : _confirm,
          child: const Text('Konfirmasi pesanan'),
        ),
      if (widget.view == PreOrderView.detail &&
          _isSeller(order) &&
          order.canMarkPaid &&
          !order.paid)
        FilledButton.icon(
          onPressed: _busy || profileWait > 0
              ? null
              : () => _confirm(payment: true),
          icon: const Icon(Icons.check_circle_outline),
          label: const Text('Tandai sudah dibayar'),
        ),
    ],
  );

  String _formatPickup(PreOrder order) =>
      DateFormat('dd/MM/yyyy').format(DateTime.parse(order.pickupDate));

  Widget _header() {
    final form = widget.view == PreOrderView.form;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_busy) const LinearProgressIndicator(),
        if (_failure != null)
          Text(_failure!.message, key: const Key('order-error')),
        if (profileWait > 0) Text(profileWaitMessage),
        if (widget.view != PreOrderView.history)
          TextButton(
            onPressed: _opening ? null : () => _open(PreOrderView.history),
            child: const Text('Riwayat pre-order'),
          ),
        if (!form || (!_sent && !_uncertain))
          TextButton(
            onPressed: profileWait > 0 || (_busy && !_loadingMore)
                ? null
                : () => _load(),
            child: const Text('Muat ulang'),
          ),
        if (form) ...[
          Text(
            _productName ?? 'Produk #${widget.id ?? "—"}',
            style: Theme.of(context).textTheme.titleLarge,
          ),
          const Text(
            'Pastikan ketersediaan produk dan cara pembayaran dengan penjual. '
            'Pengajuan ini tidak mencadangkan stok.',
          ),
          if (_loaded && !_eligible)
            const Text(
              'Pengajuan hanya tersedia untuk produk grosir penjual lain.',
            ),
          if (_failure?.fieldErrors['pasar_id'] != null)
            Text(_failure!.fieldErrors['pasar_id']!.first),
          if (!_sent && _eligible) ...[
            TextField(
              key: const Key('order-tonnage'),
              controller: _tonnage,
              enabled: !_busy,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: InputDecoration(
                labelText: 'Tonase (ton)',
                helperText: 'Contoh 2,50. Koma desimal, tanpa pemisah ribuan.',
                helperMaxLines: 3,
                errorMaxLines: 5,
                errorText: _failure?.fieldErrors['total_tonase']?.first,
              ),
            ),
            Semantics(
              button: true,
              child: InkWell(
                key: const Key('order-date'),
                onTap: _busy || profileWait > 0 ? null : _pickDate,
                child: InputDecorator(
                  decoration: InputDecoration(
                    labelText: 'Tanggal pengambilan',
                    suffixIcon: const Icon(Icons.calendar_month_outlined),
                    errorMaxLines: 5,
                    errorText: _failure?.fieldErrors['tgl_pengambilan']?.first,
                  ),
                  child: Text(
                    _pickupDate == null
                        ? 'Pilih dari kalender'
                        : DateFormat('dd/MM/yyyy').format(_pickupDate!),
                  ),
                ),
              ),
            ),
            const Text(marketOrderContactNotice),
            if (_uncertain)
              const Text(
                'Hasil pengiriman belum dapat dipastikan. Periksa riwayat. '
                'Tidak muncul pada satu halaman bukan bukti pengajuan gagal. '
                'Mengirim ulang dapat membuat pesanan ganda.',
              ),
            FilledButton(
              key: const Key('order-submit'),
              onPressed: _busy || profileWait > 0 || (_uncertain && !_checked)
                  ? null
                  : _submit,
              child: Text(
                _uncertain
                    ? 'Kirim ulang dengan risiko duplikat'
                    : 'Kirim pengajuan',
              ),
            ),
          ],
          if (_sent) ...[
            const Text('Pengajuan berhasil dicatat.'),
            _summary(_detail!),
            TextButton(
              onPressed: () => _open(PreOrderView.detail, _detail!.id),
              child: const Text('Lihat detail pesanan'),
            ),
          ],
        ],
        if (widget.view == PreOrderView.history) ...[
          const Text(
            'Lihat pengajuan yang Anda buat dan pesanan yang masuk untuk produk Anda.',
          ),
          if (_loaded && _items.isEmpty) const Text('Belum ada pesanan.'),
        ],
        if (widget.view == PreOrderView.detail && _detail != null)
          _summary(_detail!),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final history = <Object>[
      if (_items.any((order) => !order.paid)) 'Belum lunas',
      ..._items.where((order) => !order.paid),
      if (_items.any((order) => order.paid)) 'Selesai',
      ..._items.where((order) => order.paid),
    ];
    return Scaffold(
      appBar: AppBar(
        title: Text(switch (widget.view) {
          PreOrderView.form => 'Pengajuan pre-order',
          PreOrderView.history => 'Riwayat pesanan',
          PreOrderView.detail => 'Detail pesanan',
        }),
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: ListView.builder(
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              padding: const EdgeInsets.all(16),
              itemCount:
                  2 +
                  (widget.view == PreOrderView.history ? history.length : 0),
              itemBuilder: (context, index) {
                if (index == 0) return _header();
                if (widget.view == PreOrderView.history &&
                    index <= history.length) {
                  final entry = history[index - 1];
                  if (entry is String) {
                    return Padding(
                      padding: const EdgeInsets.only(top: 16, bottom: 6),
                      child: Text(
                        entry,
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                    );
                  }
                  final order = entry as PreOrder;
                  return Card(
                    child: ListTile(
                      key: ValueKey('order-${order.id}'),
                      title: Text(
                        'Pesanan #${order.id} • ${order.productName ?? 'Produk #${order.pasarId}'}',
                      ),
                      subtitle: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (_isSeller(order)) const Text('Pesanan Masuk'),
                          MarketBuyerInfo(
                            isSeller: _isSeller(order),
                            wholesale: true,
                            buyer: order.buyer,
                          ),
                          Text(
                            '${order.tonnage} ton • ${_formatPickup(order)}',
                          ),
                          Text(order.statusLabel),
                        ],
                      ),
                      onTap: () => _open(PreOrderView.detail, order.id),
                    ),
                  );
                }
                return widget.view == PreOrderView.history &&
                        (_page?.hasNext ?? false)
                    ? TextButton(
                        key: const Key('order-more'),
                        onPressed: _busy || profileWait > 0
                            ? null
                            : () => _load(more: true),
                        child: const Text('Muat berikutnya'),
                      )
                    : const SizedBox(height: 24);
              },
            ),
          ),
        ),
      ),
    );
  }
}
