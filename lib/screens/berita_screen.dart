import '../widgets/samudera_theme.dart';
import '../widgets/feature_tabs.dart';
import '../widgets/reference_list_builder.dart';
import '../services/api_result.dart';
import '../services/session_service.dart';
import '../widgets/session_boundary.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import '../services/api_service.dart';
import '../services/national_news_api.dart';
import '../widgets/national_news_tab.dart';
import 'berita_detail_screen.dart';
import '../widgets/home_services.dart';

class BeritaScreen extends StatelessWidget {
  const BeritaScreen({super.key, this.api});
  final ApiService? api;

  @override
  Widget build(BuildContext context) => SessionBoundary(
    api: api,
    private: false,
    builder: (_) => _BeritaScreenContent(api: api),
  );
}

class _BeritaScreenContent extends StatefulWidget {
  const _BeritaScreenContent({this.api});
  final ApiService? api;

  @override
  _BeritaScreenState createState() => _BeritaScreenState();
}

class _BeritaScreenState extends State<_BeritaScreenContent>
    with
        SingleTickerProviderStateMixin,
        SessionOwnedState<_BeritaScreenContent> {
  late TabController _tabController;
  late final ApiService _apiService = widget.api ?? ApiService();
  @override
  get stateSession => _apiService.session;
  Future<ApiResult<List<dynamic>>> _loadReference(
    Future<ApiResult<List<dynamic>>> Function({
      required SessionSnapshot expectedSession,
    })
    fetch,
  ) async {
    try {
      final owner = await _apiService.session.snapshot();
      if (!sessionActive || owner.revision != _apiService.session.revision) {
        return ApiResult.failure(
          ApiFailure(kind: ApiErrorKind.staleSession, message: 'Sesi berubah.'),
        );
      }
      return fetch(expectedSession: owner);
    } catch (_) {
      return ApiResult.failure(
        ApiFailure(
          kind: ApiErrorKind.session,
          message: 'Data tidak dapat dimuat. Silakan coba kembali.',
        ),
      );
    }
  }

  late Future<ApiResult<List<dynamic>>> _postsFuture;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
    _postsFuture = _loadReference(_apiService.fetchPosts);
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  String formatTanggal(String dateString) {
    try {
      DateTime dt = DateTime.parse(dateString);
      return DateFormat('dd MMM yyyy').format(dt);
    } catch (e) {
      return '-';
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.grey[100],
      appBar: AppBar(
        actions: [ContentSearchAction(api: _apiService)],
        title: Text(
          'Berita & Informasi',
          style: GoogleFonts.poppins(
            fontWeight: FontWeight.bold,
            color: Colors.white,
          ),
        ),
        backgroundColor: const Color(0xFF009FE3),
        elevation: 0,
        bottom: FeatureTabs(
          controller: _tabController,
          labels: const ['Info Diskanla', 'Kementerian & Umum'],
        ),
      ),
      body: TabBarView(
        controller: _tabController,
        children: [
          ReferenceListBuilder(
            future: _postsFuture,
            retry: () => _loadReference(_apiService.fetchPosts),
            builder: (context, snapshot) =>
                _buildBeritaList(Future.value(snapshot.data!)),
          ),
          NationalNewsTab(
            api: _apiService,
            card: (article, open) => _buildBeritaCard(
              context,
              article.title,
              'Baca berita selengkapnya di website resmi...',
              article.publishedAt == null
                  ? '-'
                  : formatTanggal(
                      article.publishedAt!.toLocal().toIso8601String(),
                    ),
              article.imageUrl?.toString() ?? '',
              article: article,
              openSource: open,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBeritaList(Future<List<dynamic>> sumberData) {
    return FutureBuilder<List<dynamic>>(
      future: sumberData,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Center(
            child: CircularProgressIndicator(color: Color(0xFF009FE3)),
          );
        } else if (snapshot.hasError) {
          return Center(
            child: Text("Gagal memuat berita.", style: GoogleFonts.poppins()),
          );
        } else if (!snapshot.hasData || snapshot.data!.isEmpty) {
          return Center(
            child: Text(
              "Belum ada berita hari ini.",
              style: GoogleFonts.poppins(),
            ),
          );
        }

        return ListView.builder(
          padding: const EdgeInsets.all(16),
          itemCount: snapshot.data!.length,
          itemBuilder: (context, index) {
            var berita = snapshot.data![index];

            String judul = berita['title'] ?? 'Tanpa Judul';
            return _buildBeritaCard(
              context,
              judul,
              berita['content'] ?? '',
              berita['created_at'] != null
                  ? formatTanggal(berita['created_at'])
                  : '-',
              berita['image_url'] ?? '',
            );
          },
        );
      },
    );
  }

  Widget _buildBeritaCard(
    BuildContext context,
    String title,
    String content,
    String date,
    String imageUrl, {
    NationalNewsArticle? article,
    VoidCallback? openSource,
  }) {
    final placeholder = article == null
        ? _buildPlaceholderImage()
        : const SizedBox(
            key: Key('national-news-image-fallback'),
            height: 180,
            width: double.infinity,
            child: ColoredBox(
              color: Color(0xFF00A5D5),
              child: Padding(
                padding: EdgeInsets.symmetric(horizontal: 12),
                child: Center(
                  child: Text(
                    'Kementerian & Umum',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 30,
                      fontWeight: FontWeight.w300,
                    ),
                  ),
                ),
              ),
            ),
          );
    return InkWell(
      onTap:
          openSource ??
          () {
            Navigator.push(
              context,
              MaterialPageRoute(
                builder: (context) => BeritaDetailScreen(
                  api: _apiService,
                  title: title,
                  content: content,
                  date: date,
                  imageUrl: imageUrl,
                ),
              ),
            );
          },
      child: Container(
        margin: const EdgeInsets.only(bottom: 20),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(16),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withOpacity(0.05),
              blurRadius: 10,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              imageUrl.isNotEmpty
                  ? Image.network(
                      imageUrl,
                      height: 180,
                      width: double.infinity,
                      fit: BoxFit.cover,
                      cacheWidth: article == null ? null : 1000,
                      frameBuilder: article == null
                          ? null
                          : (context, child, frame, _) =>
                                frame == null ? placeholder : child,
                      errorBuilder: (context, error, stackTrace) => placeholder,
                    )
                  : placeholder,

              Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Icon(
                          Icons.calendar_today,
                          size: 14,
                          color: Colors.grey,
                        ),
                        const SizedBox(width: 6),
                        Text(
                          date,
                          style: GoogleFonts.poppins(
                            fontSize: 12,
                            color: Colors.grey[600],
                          ),
                        ),
                        if (article != null) ...[
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              article.publisher,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: GoogleFonts.poppins(
                                fontSize: 12,
                                color: Colors.grey[600],
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 10),
                    Text(
                      title,
                      style: GoogleFonts.poppins(
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                        color: Colors.black87,
                      ),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 8),
                    Text(
                      content,
                      style: GoogleFonts.poppins(
                        fontSize: 13,
                        color: Colors.grey[600],
                      ),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 16),
                    Align(
                      alignment: Alignment.centerRight,
                      child: Text(
                        article == null
                            ? "Baca Selengkapnya >>"
                            : article.viaGoogleNews
                            ? 'Buka di Google News'
                            : 'Buka Sumber >>',
                        style: GoogleFonts.poppins(
                          fontSize: 13,
                          fontWeight: FontWeight.bold,
                          color: const Color(0xFF009FE3),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildPlaceholderImage() {
    return Container(
      height: 180,
      width: double.infinity,
      color: SamuderaColors.blue,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(Icons.image_outlined, size: 50, color: SamuderaColors.blue),
          Text(
            "Memuat foto...",
            style: GoogleFonts.poppins(
              color: SamuderaColors.blue,
              fontSize: 12,
            ),
          ),
        ],
      ),
    );
  }
}
