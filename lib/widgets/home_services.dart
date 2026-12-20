import 'package:flutter/material.dart';
import '../services/api_service.dart';
import 'omni_results.dart';
import 'session_boundary.dart';

enum ServiceGroup { primary, secondary, additional, emergency }

enum ServiceCategory {
  cultivation('Budidaya & Analisa Usaha'),
  trade('Pasar & Perdagangan'),
  marine('Nelayan & Kelautan'),
  community('Komunitas & Konsultasi'),
  information('Berita & Informasi Dinas'),
  emergency('Laporan & Kedaruratan');

  const ServiceCategory(this.label);
  final String label;
}

const serviceCategories = <String, ServiceCategory>{
  'perizinan': ServiceCategory.marine,
  'analysis': ServiceCategory.cultivation,
  'fish': ServiceCategory.cultivation,
  'commodities': ServiceCategory.cultivation,
  'market': ServiceCategory.trade,
  'prices': ServiceCategory.trade,
  'orders': ServiceCategory.trade,
  'external-info-cuaca': ServiceCategory.marine,
  'external-info-tpi': ServiceCategory.marine,
  'external-info-kkp': ServiceCategory.marine,
  'forum': ServiceCategory.community,
  'my-forum': ServiceCategory.community,
  'consultation': ServiceCategory.community,
  'photo': ServiceCategory.community,
  'news': ServiceCategory.information,
  'department': ServiceCategory.information,
  'sos': ServiceCategory.emergency,
};

const serviceDescriptions = <String, String>{
  'perizinan': 'Panduan KUSUKA, SIPI/SIKPI, asuransi dan perlindungan nelayan.',
  'analysis':
      'Estimasi usaha berdasarkan input dan asumsi, bukan jaminan keuntungan.',
  'fish': 'Jelajahi katalog ikan dan informasi komoditas.',
  'commodities': 'Lihat seluruh komoditas yang tersedia.',
  'market': 'Cari produk dan bahan baku yang tersedia di pasar.',
  'prices': 'Lihat informasi harga pasar komoditas.',
  'orders':
      'Lihat pengajuan grosir dan status pembayaran yang dicatat penjual.',
  'external-info-cuaca': 'Prakiraan maritim Karangsong dan Eretan.',
  'external-info-tpi':
      'Cari tempat pelelangan ikan dan lihat titik yang terverifikasi.',
  'external-info-kkp': 'Pilihan informasi resmi dari Diskanla dan KKP.',
  'forum': 'Diskusi dan berbagi pengalaman dengan komunitas.',
  'my-forum': 'Temukan posting komunitas milikmu.',
  'consultation': 'Temukan kanal konsultasi yang tersedia.',
  'photo': 'Analisis foto ikan, bukan pengganti diagnosis ahli.',
  'news': 'Baca berita dan wawasan perikanan.',
  'department': 'Informasi dan pengumuman dinas.',
  'sos': 'Buka formulir laporan; tidak mengirim otomatis.',
};

const _serviceAliases = <String, String>{
  'perizinan': 'izin kapal e-kusuka bpjs pendampingan diskanla',
  'analysis': 'analisis kalkulator panen usaha',
  'orders': 'pesanan pre-order preorder grosir tonase',
  'market': 'pasar ikan tawar laut olahan',
  'photo': 'dr fisho kamera ai penyakit',
  'sos': 'darurat laporan bahari',
  'department': 'diskanla dinas informasi',
};

Map<ServiceCategory, List<HomeService>> groupedServices(
  Iterable<HomeService> services,
  String query,
) {
  final words = query.trim().toLowerCase().split(RegExp(r'\s+'));
  final seen = <String>{};
  final result = <ServiceCategory, List<HomeService>>{};
  for (final category in ServiceCategory.values) {
    final matches = services.where((s) {
      if (serviceCategories[s.id] != category || seen.contains(s.id)) {
        return false;
      }
      final text =
          '${s.label} ${category.label} ${serviceDescriptions[s.id] ?? ''} ${_serviceAliases[s.id] ?? ''}'
              .toLowerCase();
      if (!words.every(text.contains)) return false;
      seen.add(s.id);
      return true;
    }).toList()..sort((a, b) => a.order.compareTo(b.order));
    if (matches.isNotEmpty) result[category] = matches;
  }
  return result;
}

/// Presentation only: callbacks retain the existing destination/session guards.
class HomeService {
  const HomeService.perizinan({required VoidCallback onTap})
    : this(
        id: 'perizinan',
        label: 'Perizinan',
        asset: 'assets/icons/services/perizinan.png',
        group: ServiceGroup.additional,
        order: 4,
        requiresSession: false,
        onOpen: null,
        onTap: onTap,
      );
  const HomeService({
    required this.id,
    required this.label,
    required this.group,
    required this.order,
    required this.onTap,
    this.onOpen,
    this.asset,
    this.icon = Icons.apps,
    this.badge,
    this.requiresSession = true,
  });
  final String id;
  final String label;
  final ServiceGroup group;
  final int order;
  final String? asset;
  final IconData icon;
  final String? badge;
  final bool requiresSession;
  final VoidCallback onTap;
  final Future<void> Function(BuildContext)? onOpen;
}

class ServiceGrid extends StatelessWidget {
  const ServiceGrid({
    super.key,
    required this.services,
    this.usePastels = false,
  });
  final List<HomeService> services;
  final bool usePastels;

  static const _maxColumns = 4;
  static const _maxTileWidth = 100.0;
  static const _spacing = 8.0;

  @override
  Widget build(BuildContext context) => Align(
    alignment: AlignmentDirectional.topStart,
    child: ConstrainedBox(
      constraints: const BoxConstraints(
        maxWidth: _maxColumns * _maxTileWidth + (_maxColumns - 1) * _spacing,
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          // Budget about 5¼ em for a word, not the whole label. Longer
          // labels wrap naturally, including when system text size increases.
          final em = MediaQuery.textScalerOf(
            context,
          ).scale(ServiceTile._fontSize);
          final minTileWidth = (em * 5.25 + ServiceTile._horizontalPadding * 2)
              .clamp(ServiceIconFrame.size, double.infinity);
          final available = constraints.maxWidth;
          final columns = ((available + _spacing) / (minTileWidth + _spacing))
              .floor()
              .clamp(1, _maxColumns);
          // At large text sizes a tile may exceed the normal cap as needed.
          final width = (available - (columns - 1) * _spacing) / columns;
          return Wrap(
            spacing: _spacing,
            runSpacing: 12,
            children: [
              for (final service in services)
                SizedBox(
                  width: width,
                  child: ServiceTile(service: service, usePastel: usePastels),
                ),
            ],
          );
        },
      ),
    ),
  );
}

class ServiceIconFrame extends StatelessWidget {
  const ServiceIconFrame({
    super.key,
    required this.service,
    this.usePastel = false,
  });

  static const size = 64.0;
  final HomeService service;
  final bool usePastel;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final lightFill =
        (usePastel
            ? switch (service.id) {
                'analysis' => const Color(0xFFE1F5F5),
                'market' => const Color(0xFFFFF1DB),
                'fish' => const Color(0xFFE2F2FC),
                'forum' => const Color(0xFFEDE9FA),
                _ => null,
              }
            : null) ??
        const Color(0xFFEAF0F5);
    final dark = colors.brightness == Brightness.dark;
    final fill = dark
        ? Color.alphaBlend(lightFill.withValues(alpha: .22), colors.surface)
        : lightFill;
    return Container(
      width: size,
      height: size,
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: fill,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: dark
              ? colors.outlineVariant
              : Color.alphaBlend(colors.primary.withValues(alpha: .13), fill),
        ),
      ),
      child: ExcludeSemantics(
        child: service.asset == null
            ? Icon(service.icon, size: 28, color: colors.primary)
            : Image.asset(service.asset!, fit: BoxFit.contain),
      ),
    );
  }
}

class ServiceTile extends StatelessWidget {
  const ServiceTile({super.key, required this.service, this.usePastel = false});
  final HomeService service;
  final bool usePastel;

  static const _fontSize = 12.0;
  static const _horizontalPadding = 4.0;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        key: ValueKey('service-${service.id}'),
        borderRadius: BorderRadius.circular(18),
        onTap: service.onOpen == null
            ? service.onTap
            : () => service.onOpen!(context),
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: _horizontalPadding,
            vertical: 8,
          ),
          child: Column(
            children: [
              ServiceIconFrame(
                key: ValueKey('service-icon-${service.id}'),
                service: service,
                usePastel: usePastel,
              ),
              const SizedBox(height: 8),
              Text(
                service.label,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: _fontSize,
                  fontWeight: FontWeight.w600,
                ),
              ),
              if (service.badge != null) ...[
                const SizedBox(height: 6),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xFFE8F3D9),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    service.badge!,
                    style: const TextStyle(
                      fontSize: 12,
                      color: Color(0xFF304516),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class ContentSearchAction extends StatelessWidget {
  const ContentSearchAction({super.key, required this.api});
  final ApiService api;
  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: 'Cari konten',
    icon: const Icon(Icons.search),
    onPressed: () {
      if (ModalRoute.of(context)?.isCurrent != true) return;
      Navigator.push(
        context,
        MaterialPageRoute<void>(
          builder: (_) => SessionBoundary(
            api: api,
            private: false,
            builder: (_) => ServiceCatalogScreen(api: api, services: const []),
          ),
        ),
      );
    },
  );
}

class ServiceCatalogScreen extends StatefulWidget {
  const ServiceCatalogScreen({super.key, required this.services, this.api});
  // A login entry must never mount private results, even during a session change.
  const ServiceCatalogScreen.public({super.key, required this.services})
    : api = null;
  final ApiService? api;
  final List<HomeService> services;

  @override
  State<ServiceCatalogScreen> createState() => _ServiceCatalogScreenState();
}

class _ServiceCatalogScreenState extends State<ServiceCatalogScreen> {
  String _query = '';
  final _results = GlobalKey<OmniResultsState>();

  @override
  Widget build(BuildContext context) {
    final groups = groupedServices(widget.services, _query);
    return Scaffold(
      appBar: AppBar(
        title: Text(
          widget.services.isEmpty ? 'Pencarian konten' : 'Semua Layanan',
        ),
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(
                key: const Key('catalog-search'),
                textInputAction: TextInputAction.search,
                onSubmitted: (value) {
                  // The IME can finish editing before onChanged's rebuild.
                  WidgetsBinding.instance.addPostFrameCallback((_) {
                    if (mounted && value == _query) {
                      _results.currentState?.search();
                    }
                  });
                  WidgetsBinding.instance.ensureVisualUpdate();
                },
                decoration: InputDecoration(
                  labelText: widget.services.isEmpty
                      ? 'Cari konten SAMUDERA'
                      : 'Cari layanan SAMUDERA',
                  prefixIcon: const Icon(Icons.search),
                  border: const OutlineInputBorder(),
                ),
                onChanged: (value) => setState(() => _query = value),
              ),
              const SizedBox(height: 24),
              if (widget.api != null)
                OmniResults(key: _results, api: widget.api!, query: _query)
              else
                const Text(guestContentSearchHint),
              if (widget.services.isNotEmpty && groups.isEmpty)
                const Text('Layanan tidak ditemukan.'),
              for (final entry in groups.entries) ...[
                Text(
                  entry.key.label,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 12),
                ServiceGrid(services: entry.value),
                const SizedBox(height: 24),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
