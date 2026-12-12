import 'dart:async';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';

import '../services/api_result.dart';
import '../services/api_service.dart';
import '../services/national_news_api.dart';

class NationalNewsTab extends StatefulWidget {
  const NationalNewsTab({super.key, required this.api, required this.card});

  final ApiService api;
  final Widget Function(NationalNewsArticle, VoidCallback) card;

  @override
  State<NationalNewsTab> createState() => _NationalNewsTabState();
}

class _NationalNewsTabState extends State<NationalNewsTab>
    with AutomaticKeepAliveClientMixin {
  static final _kkpNews = Uri.https('www.kkp.go.id', '/news.html');
  NationalNewsSnapshot? _snapshot;
  bool _loading = false;
  bool _failed = false;
  Timer? _cooldown;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  @override
  void dispose() {
    _cooldown?.cancel();
    super.dispose();
  }

  Future<void> _reload() async {
    if (_loading || _cooldown != null) return;
    setState(() => _loading = true);
    final result = await widget.api.fetchBeritaNasional();
    if (!mounted) return;
    setState(() {
      _loading = false;
      _failed = !result.isSuccess;
      if (result.isSuccess) _snapshot = result.data;
      final failure = result.failure;
      if (failure?.kind == ApiErrorKind.rateLimited) {
        _cooldown = Timer(
          failure?.retryAfter ?? const Duration(seconds: 30),
          () {
            setState(() => _cooldown = null);
          },
        );
      }
    });
  }

  Future<void> _open(Uri url) async {
    try {
      if (await launchUrl(url, mode: LaunchMode.externalApplication)) return;
    } catch (_) {
      // Show the same safe message if the platform cannot launch a handler.
    }
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text('Gagal membuka browser')));
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final snapshot = _snapshot;
    final rows = snapshot?.articles ?? [];
    final reload = TextButton.icon(
      onPressed: _loading || _cooldown != null ? null : _reload,
      icon: const Icon(Icons.refresh),
      label: Text(
        _cooldown != null ? 'Tunggu sebelum memuat ulang' : 'Muat ulang',
      ),
    );
    if (rows.isEmpty) {
      if (_loading && snapshot == null) {
        return const Center(child: CircularProgressIndicator());
      }
      return Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                _failed
                    ? 'Berita tidak dapat dimuat.'
                    : 'Belum ada berita tersimpan.',
                textAlign: TextAlign.center,
              ),
              reload,
              TextButton(
                onPressed: () => _open(_kkpNews),
                child: const Text('Buka Berita Resmi KKP'),
              ),
            ],
          ),
        ),
      );
    }
    final showPrevious = _failed || snapshot!.isStale;
    return Column(
      children: [
        if (showPrevious)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: Text(
              'Menampilkan berita terakhir\nSinkronisasi: ${DateFormat('dd MMM yyyy, HH:mm').format(snapshot!.lastSyncedAt!.toLocal())}',
              textAlign: TextAlign.center,
            ),
          ),
        Align(alignment: Alignment.centerRight, child: reload),
        if (_loading) const LinearProgressIndicator(),
        Expanded(
          child: ListView.builder(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            itemCount: rows.length,
            itemBuilder: (context, i) =>
                widget.card(rows[i], () => _open(rows[i].articleUrl)),
          ),
        ),
      ],
    );
  }
}
