import '../widgets/samudera_theme.dart';
import '../widgets/reference_list_builder.dart';
import '../services/api_result.dart';
import '../widgets/session_boundary.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import '../services/api_service.dart';

class CatalogScreen extends StatelessWidget {
  const CatalogScreen({super.key, this.api});
  final ApiService? api;

  @override
  Widget build(BuildContext context) => SessionBoundary(
    api: api,
    private: false,
    builder: (_) => _CatalogScreenContent(api: api),
  );
}

class _CatalogScreenContent extends StatefulWidget {
  const _CatalogScreenContent({this.api});
  final ApiService? api;

  @override
  State<_CatalogScreenContent> createState() => _CatalogScreenState();
}

class _CatalogScreenState extends State<_CatalogScreenContent>
    with SessionOwnedState<_CatalogScreenContent> {
  late final ApiService _apiService = widget.api ?? ApiService();
  @override
  get stateSession => _apiService.session;
  Future<ApiResult<List<dynamic>>> _loadFishTypes() async {
    try {
      final owner = await _apiService.session.snapshot();
      if (!sessionActive || owner.revision != _apiService.session.revision) {
        return ApiResult.failure(
          ApiFailure(kind: ApiErrorKind.staleSession, message: 'Sesi berubah.'),
        );
      }
      return _apiService.fetchFishTypes(expectedSession: owner);
    } catch (_) {
      return ApiResult.failure(
        ApiFailure(
          kind: ApiErrorKind.session,
          message: 'Data tidak dapat dimuat. Silakan coba kembali.',
        ),
      );
    }
  }

  late final Future<ApiResult<List<dynamic>>> _fishList;

  @override
  void initState() {
    super.initState();
    _fishList = _loadFishTypes();
  }

  String formatRupiah(double number) {
    final formatter = NumberFormat.currency(
      locale: 'id_ID',
      symbol: 'Rp ',
      decimalDigits: 0,
    );
    return formatter.format(number);
  }

  // --- FUNGSI POPUP DETAIL (KEMBALI LAGI!) ---
  void _showFishDetail(Map<String, dynamic> fish) {
    showModalBottomSheet(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      isScrollControlled: true,
      builder: (context) {
        return Padding(
          padding: const EdgeInsets.all(25),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 50,
                  height: 5,
                  decoration: BoxDecoration(
                    color: Colors.grey[300],
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
              ),
              const SizedBox(height: 20),

              Text(
                fish['name'],
                style: GoogleFonts.poppins(
                  fontSize: 22,
                  fontWeight: FontWeight.bold,
                  color: const Color(0xFF009FE3),
                ),
              ),
              const Divider(),
              const SizedBox(height: 10),

              _buildDetailRow(
                Icons.calendar_today,
                "Masa Panen",
                "${fish['harvest_duration_days']} Hari",
              ),
              _buildDetailRow(
                Icons.restaurant,
                "FCR (Rasio Pakan)",
                "${fish['fcr_ratio']}",
              ),
              _buildDetailRow(
                Icons.favorite,
                "Survival Rate (SR)",
                "${fish['survival_rate']}%",
              ),
              _buildDetailRow(
                Icons.waves,
                "Kepadatan Max",
                "${fish['standard_density_per_m2']} ekor/m²",
              ),

              const SizedBox(height: 20),
              Container(
                padding: const EdgeInsets.all(15),
                decoration: BoxDecoration(
                  color: SamuderaColors.orange.withOpacity(0.1),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Row(
                  children: [
                    const Icon(
                      Icons.monetization_on,
                      color: SamuderaColors.orange,
                    ),
                    const SizedBox(width: 15),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          "Harga Jual Pasar",
                          style: GoogleFonts.poppins(
                            fontSize: 12,
                            color: Colors.black54,
                          ),
                        ),
                        Text(
                          formatRupiah(
                            double.parse(
                              fish['market_price_per_kg'].toString(),
                            ),
                          ),
                          style: GoogleFonts.poppins(
                            fontSize: 18,
                            fontWeight: FontWeight.bold,
                            color: SamuderaColors.orange,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 30),
            ],
          ),
        );
      },
    );
  }

  Widget _buildDetailRow(IconData icon, String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          Icon(icon, size: 20, color: Colors.grey[600]),
          const SizedBox(width: 15),
          Expanded(
            child: Text(
              label,
              style: GoogleFonts.poppins(color: Colors.grey[800]),
            ),
          ),
          Text(value, style: GoogleFonts.poppins(fontWeight: FontWeight.bold)),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF8F9FA),
      appBar: AppBar(
        title: Text(
          "Katalog Ikan",
          style: GoogleFonts.poppins(
            fontWeight: FontWeight.bold,
            color: Colors.white,
          ),
        ),
        backgroundColor: SamuderaColors.blue,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back, color: Colors.white),
          onPressed: () => Navigator.pop(context),
        ),
      ),
      body: _buildEncyclopedia(),
    );
  }

  Widget _buildEncyclopedia() {
    return ReferenceListBuilder(
      future: _fishList,
      retry: _loadFishTypes,
      builder: (context, snapshot) {
        final fishList = snapshot.data!;
        if (fishList.isEmpty) {
          return const Center(child: Text("Belum ada data jenis ikan."));
        }

        return LayoutBuilder(
          builder: (context, constraints) {
            const spacing = 15.0;
            final scaler = MediaQuery.textScalerOf(context);
            final columns = scaler.scale(_FishCard.nameSize) > 21 ? 1 : 2;
            final cardWidth =
                (constraints.maxWidth - (columns + 1) * spacing) / columns;
            return GridView.builder(
              padding: const EdgeInsets.all(spacing),
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: columns,
                crossAxisSpacing: spacing,
                mainAxisSpacing: spacing,
                mainAxisExtent: cardWidth + _FishCard.panelHeight(scaler),
              ),
              itemCount: fishList.length,
              itemBuilder: (context, index) {
                final fish = fishList[index];
                return _FishCard(
                  fish: fish,
                  onTap: () => _showFishDetail(fish),
                );
              },
            );
          },
        );
      },
    );
  }
}

class _FishCard extends StatelessWidget {
  const _FishCard({required this.fish, required this.onTap});

  final Map<String, dynamic> fish;
  final VoidCallback onTap;

  static const nameSize = 14.0;
  static const _actionSize = 12.0;
  static const _lineHeight = 1.3;
  static const _nameLines = 3;
  static const _actionLines = 2;
  static const _padding = 10.0;
  static const _gap = 4.0;

  static double panelHeight(TextScaler scaler) =>
      2 * _padding +
      _gap +
      (scaler.scale(nameSize) * _nameLines +
              scaler.scale(_actionSize) * _actionLines) *
          _lineHeight;

  @override
  Widget build(BuildContext context) {
    final String imageUrl = fish['image_url'] ?? '';
    final String name = fish['name'];

    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(15),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: imageUrl.isEmpty
                  ? const Icon(Icons.image_not_supported_outlined)
                  : Image.network(
                      imageUrl,
                      fit: BoxFit.cover,
                      errorBuilder: (_, _, _) =>
                          const Icon(Icons.broken_image, color: Colors.grey),
                    ),
            ),
            Ink(
              color: SamuderaColors.blue,
              child: Padding(
                padding: const EdgeInsets.all(_padding),
                child: Column(
                  children: [
                    Text(
                      name,
                      textAlign: TextAlign.center,
                      maxLines: _nameLines,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.poppins(
                        color: Colors.white,
                        height: _lineHeight,
                        fontWeight: FontWeight.bold,
                        fontSize: nameSize,
                      ),
                    ),
                    const SizedBox(height: _gap),
                    Text(
                      'Lihat Detail',
                      textAlign: TextAlign.center,
                      maxLines: _actionLines,
                      style: GoogleFonts.poppins(
                        color: Colors.black87,
                        height: _lineHeight,
                        fontWeight: FontWeight.w600,
                        fontSize: _actionSize,
                        decoration: TextDecoration.underline,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
