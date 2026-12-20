import 'dart:async';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../services/api_result.dart';
import '../services/api_service.dart';
import '../services/session_service.dart';
import '../services/usage_history_api.dart';
import '../widgets/session_boundary.dart';

const _blue = Color(0xFF009FE3);

Widget historyAction(VoidCallback open) => TextButton.icon(
  onPressed: open,
  style: TextButton.styleFrom(foregroundColor: Colors.white),
  icon: const Icon(Icons.history),
  label: const Text('Riwayat'),
);

class UsageHistoryScreen extends StatelessWidget {
  const UsageHistoryScreen({
    super.key,
    required this.api,
    required this.kind,
    this.id,
  });
  final ApiService api;
  final UsageHistory kind;
  final int? id;

  @override
  Widget build(BuildContext context) => SessionBoundary(
    api: api,
    builder: (_) => _HistoryContent(api: api, kind: kind, id: id),
  );
}

class _HistoryContent extends StatefulWidget {
  const _HistoryContent({required this.api, required this.kind, this.id});
  final ApiService api;
  final UsageHistory kind;
  final int? id;

  @override
  State<_HistoryContent> createState() => _HistoryContentState();
}

class _HistoryContentState extends State<_HistoryContent>
    with SessionOwnedState<_HistoryContent>, WidgetsBindingObserver {
  @override
  SessionService get stateSession => widget.api.session;
  final _items = <int, HistoryItem>{};
  SessionSnapshot? _owner;
  ApiFailure? _failure;
  bool _busy = false;
  bool _more = false;
  int _page = 0;
  DateTime? _retryAt;
  Timer? _cooldown;
  int _generation = 0;
  StreamSubscription<int>? _sessionChanges;
  bool get _photo => widget.kind == UsageHistory.photo;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _sessionChanges = stateSession.changes.listen((_) {
      if (!sessionActive) {
        _owner = null;
        _items.clear();
        _cooldown?.cancel();
      }
    });
    unawaited(_load(reset: true));
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _cooldown?.cancel();
    _sessionChanges?.cancel();
    _items.clear();
    _owner = null;
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed &&
        ModalRoute.of(context)?.isCurrent == true) {
      unawaited(_load(reset: true));
    }
  }

  Future<void> _load({required bool reset}) async {
    if (!sessionActive || _busy || _retryAt != null) return;
    final page = reset ? 1 : _page + 1;
    final id = widget.id;
    setState(() {
      _busy = true;
      _failure = null;
      if (reset) {
        _items.clear();
        _page = 0;
        _more = false;
        _generation++;
      }
    });
    try {
      final owner = await stateSession.snapshot();
      if (!sessionActive || !stateSession.owns(owner)) return;
      final result = id == null
          ? await widget.api.usageHistory(widget.kind, owner, page)
          : await widget.api.usageDetail(widget.kind, owner, id);
      if (!sessionActive || !stateSession.owns(owner)) return;
      setState(() {
        _owner = owner;
        _failure = result.failure;
        final failure = result.failure;
        if (failure?.kind == ApiErrorKind.rateLimited) {
          final wait = failure?.retryAfter ?? const Duration(seconds: 15);
          _retryAt = DateTime.now().add(wait);
          _cooldown = Timer(wait, () => setState(() => _retryAt = null));
        }
        final data = result.data;
        if (data is HistoryPage) {
          for (final item in data.items) {
            _items[item['id'] as int] = item;
          }
          _more = data.hasMore;
          _page = page;
        } else if (id != null && data is HistoryItem) {
          _items[id] = data;
        }
      });
    } catch (_) {
      if (sessionActive) {
        setState(
          () => _failure = ApiFailure(
            kind: ApiErrorKind.session,
            message: 'Riwayat tidak dapat dimuat.',
          ),
        );
      }
    } finally {
      if (sessionActive) setState(() => _busy = false);
    }
  }

  String _text(Object? value) =>
      value is String && value.trim().isNotEmpty ? value : 'Tidak tersedia';
  String _date(HistoryItem item) {
    final date = DateTime.tryParse('${item['created_at']}');
    return date == null
        ? 'Tanggal tidak tersedia'
        : DateFormat('dd/MM/yyyy HH:mm').format(date.toLocal());
  }

  String _number(Object? value, String unit, {int? decimals}) {
    if (value is! num || !value.isFinite) return 'Tidak tersedia';
    if (unit == 'Rp') {
      return NumberFormat.currency(
        locale: 'id_ID',
        symbol: 'Rp ',
        decimalDigits: 0,
      ).format(value);
    }
    final number = decimals == null
        ? NumberFormat('###,##0.################', 'id_ID').format(value)
        : NumberFormat.decimalPatternDigits(
            locale: 'id_ID',
            decimalDigits: decimals,
          ).format(value);
    return unit.isEmpty ? number : '$number $unit';
  }

  Future<void> _open(int id) async {
    if (!sessionActive || _owner == null || !stateSession.owns(_owner!)) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) =>
            UsageHistoryScreen(api: widget.api, kind: widget.kind, id: id),
      ),
    );
    if (sessionActive) await _load(reset: true);
  }

  Widget _image(HistoryItem item, {required bool thumbnail}) => _HistoryPhoto(
    key: ValueKey('${item['id']}:$_generation'),
    api: widget.api,
    owner: _owner!,
    id: item['id'] as int,
    supported: item['has_photo'] == true,
    thumbnail: thumbnail,
  );

  Widget _card(HistoryItem item) => Card(
    child: ListTile(
      onTap: () => _open(item['id'] as int),
      leading: _photo
          ? _image(item, thumbnail: true)
          : const Icon(Icons.calculate_outlined),
      trailing: const Icon(Icons.chevron_right),
      title: Text(
        _photo ? _text(item['disease_detected']) : _text(item['commodity']),
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
      ),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            _photo
                ? 'Air: ${_text(item['water_quality_status'])}'
                : 'Keuntungan: ${_number(item['profit'], 'Rp')}\nPanen: ${_number(item['harvest_kg'], 'kg', decimals: 1)}',
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
          Text(_date(item)),
        ],
      ),
    ),
  );

  Widget _section(String label, List<Widget> children) => Card(
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          ...children,
        ],
      ),
    ),
  );

  Widget _field(String label, String value) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: const TextStyle(fontWeight: FontWeight.w600)),
        Text(value),
      ],
    ),
  );

  List<Widget> _detail(HistoryItem item) {
    if (_photo) {
      return [
        _image(item, thumbnail: false),
        _section('Hasil Analisis Foto', [
          _field('Waktu analisis', _date(item)),
          _field('Dugaan penyakit ikan', _text(item['disease_detected'])),
          _field('Kualitas air kolam', _text(item['water_quality_status'])),
          _field('Saran / rekomendasi', _text(item['solution'])),
          const Text(
            'Hasil AI merupakan estimasi berdasarkan foto, bukan diagnosis pasti.',
          ),
        ]),
      ];
    }
    final snapshot = item['snapshot'] as Map;
    Map group(String name) =>
        snapshot[name] is Map ? snapshot[name] as Map : const {};
    final inputs = group('inputs'),
        assumptions = group('assumptions'),
        results = group('results');
    final density = switch (results['density_status']) {
      'ideal' => 'IDEAL',
      'dense' => 'CUKUP PADAT',
      'high_risk' => 'BERISIKO TINGGI',
      _ => 'Tidak tersedia',
    };
    Widget number(
      Map source,
      String key,
      String label,
      String unit, {
      int? decimals,
    }) => _field(label, _number(source[key], unit, decimals: decimals));
    return [
      _section(_text(item['commodity']), [
        _field('Waktu perhitungan', _date(item)),
        const Text('Estimasi pribadi berdasarkan perhitungan saat itu.'),
      ]),
      _section('Hasil Analisa', [
        number(results, 'profit', 'Estimasi Keuntungan Bersih', 'Rp'),
        number(results, 'capital', 'Total Modal', 'Rp'),
        number(results, 'revenue', 'Estimasi Omzet', 'Rp'),
        number(results, 'feed_cost', 'Biaya Pakan', 'Rp'),
        number(results, 'seed_cost', 'Biaya Bibit', 'Rp'),
        number(results, 'harvest_kg', 'Estimasi Panen', 'kg', decimals: 1),
        number(results, 'feed_kg', 'Total Pakan', 'kg', decimals: 1),
        _field(
          'Kepadatan',
          '$density · ${_number(results['density'], 'ekor/m²', decimals: 0)}',
        ),
      ]),
      _section('Parameter Input', [
        number(inputs, 'area_m2', 'Luas Kolam', 'm²'),
        number(inputs, 'seed_count', 'Jumlah Bibit', 'ekor'),
        number(inputs, 'seed_price', 'Harga Bibit per Ekor', 'Rp'),
        number(inputs, 'operating_cost', 'Biaya Operasional', 'Rp'),
      ]),
      _section('Asumsi Perhitungan', [
        number(assumptions, 'fcr', 'FCR', ''),
        number(assumptions, 'survival_pct', 'SR', '%'),
        number(assumptions, 'feed_price_per_kg', 'Harga Pakan per kg', 'Rp'),
        number(assumptions, 'sale_price_per_kg', 'Harga Jual per kg', 'Rp'),
        number(assumptions, 'standard_density', 'Standar Kepadatan', 'ekor/m²'),
        number(assumptions, 'weight_per_fish_kg', 'Berat Panen per Ekor', 'kg'),
      ]),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final id = widget.id;
    final failure = _failure;
    final unavailable = id != null && failure?.kind == ApiErrorKind.notFound;
    return Scaffold(
      appBar: AppBar(
        backgroundColor: _blue,
        foregroundColor: Colors.white,
        title: Text(
          id == null
              ? widget.kind.title
              : 'Detail ${_photo ? 'Analisis Foto' : 'Analisa Usaha'}',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        actions: [
          IconButton(
            tooltip: 'Muat ulang',
            icon: const Icon(Icons.refresh),
            onPressed: _busy || _retryAt != null
                ? null
                : () => _load(reset: true),
          ),
        ],
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 700),
          child: RefreshIndicator(
            onRefresh: () => _load(reset: true),
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.all(16),
              children: [
                if (_items.isEmpty && !_busy && failure == null)
                  const Center(child: Text('Belum ada riwayat.')),
                if (id != null && _items[id] != null) ..._detail(_items[id]!),
                if (id == null) ..._items.values.map(_card),
                if (_busy)
                  const Center(
                    child: Padding(
                      padding: EdgeInsets.all(16),
                      child: CircularProgressIndicator(),
                    ),
                  ),
                if (failure != null) ...[
                  Text(
                    unavailable
                        ? 'Riwayat analisis ini sudah tidak tersedia.'
                        : _retryAt != null
                        ? 'Terlalu banyak permintaan. Coba kembali setelah jeda.'
                        : 'Riwayat tidak dapat dimuat. Periksa koneksi Anda.',
                  ),
                  if (!unavailable)
                    TextButton(
                      onPressed: _busy || _retryAt != null
                          ? null
                          : () => _load(reset: _items.isEmpty),
                      child: const Text('Coba lagi'),
                    ),
                ],
                if (_more && failure == null && !_busy)
                  OutlinedButton(
                    onPressed: () => _load(reset: false),
                    child: const Text('Muat lagi'),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _HistoryPhoto extends StatefulWidget {
  const _HistoryPhoto({
    super.key,
    required this.api,
    required this.owner,
    required this.id,
    required this.supported,
    required this.thumbnail,
  });
  final ApiService api;
  final SessionSnapshot owner;
  final int id;
  final bool supported;
  final bool thumbnail;

  @override
  State<_HistoryPhoto> createState() => _HistoryPhotoState();
}

class _HistoryPhotoState extends State<_HistoryPhoto> {
  MemoryImage? _image;

  @override
  void initState() {
    super.initState();
    if (widget.supported) unawaited(_load());
  }

  Future<void> _load() async {
    final result = await widget.api.usagePhoto(
      widget.owner,
      widget.id,
      widget.thumbnail,
    );
    final bytes = result.data;
    if (mounted &&
        widget.api.session.owns(widget.owner) &&
        bytes != null &&
        bytes.isNotEmpty) {
      setState(() => _image = MemoryImage(bytes));
    }
  }

  @override
  void dispose() {
    _image?.evict();
    _image = null;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final image = widget.api.session.owns(widget.owner) ? _image : null;
    Widget placeholder() => Center(
      child: widget.thumbnail
          ? const Icon(
              Icons.image_not_supported_outlined,
              semanticLabel: 'Foto tidak tersedia',
            )
          : const Text('Foto tidak tersedia'),
    );
    return ClipRRect(
      borderRadius: BorderRadius.circular(10),
      child: SizedBox(
        width: widget.thumbnail ? 48 : double.infinity,
        height: widget.thumbnail ? 48 : 220,
        child: ColoredBox(
          color: Theme.of(context).colorScheme.surfaceContainerHighest,
          child: image == null
              ? placeholder()
              : Image(
                  image: image,
                  fit: widget.thumbnail ? BoxFit.cover : BoxFit.contain,
                  semanticLabel: 'Foto yang dianalisis',
                  errorBuilder: (_, _, _) => placeholder(),
                ),
        ),
      ),
    );
  }
}
