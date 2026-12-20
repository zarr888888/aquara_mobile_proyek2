import 'package:flutter/material.dart';

import '../services/ai_analysis_api.dart';
import '../services/api_result.dart';
import '../services/api_service.dart';
import '../services/session_service.dart';
import '../services/usage_history_api.dart';
import '../widgets/session_boundary.dart';
import 'usage_history_screen.dart';

class FishoSubmissionsScreen extends StatelessWidget {
  const FishoSubmissionsScreen({super.key, required this.api});
  final ApiService api;

  @override
  Widget build(BuildContext context) =>
      SessionBoundary(api: api, builder: (_) => _Submissions(api));
}

class _Submissions extends StatefulWidget {
  const _Submissions(this.api);
  final ApiService api;

  @override
  State<_Submissions> createState() => _SubmissionsState();
}

class _SubmissionsState extends State<_Submissions>
    with SessionOwnedState<_Submissions> {
  @override
  SessionService get stateSession => widget.api.session;
  final _items = <String, AiSubmission>{};
  ApiFailure? _error;
  DateTime? _retryAt;
  int _page = 0;
  bool _hasMore = false;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _items.clear();
    super.dispose();
  }

  Future<void> _load({bool more = false}) async {
    if (!sessionActive ||
        _busy ||
        (_retryAt?.isAfter(DateTime.now()) ?? false)) {
      return;
    }
    final page = more ? _page + 1 : 1;
    setState(() => _busy = true);
    try {
      final owner = await stateSession.snapshot();
      if (!sessionActive || !stateSession.owns(owner)) return;
      final result = await widget.api.aiSubmissions(owner, page);
      if (!sessionActive || !stateSession.owns(owner)) return;
      setState(() {
        _error = result.failure;
        _retryAt = null;
        if (_error?.kind == ApiErrorKind.rateLimited) {
          _retryAt =
              _error?.retryAt ??
              DateTime.now().add(
                _error?.retryAfter ?? const Duration(seconds: 15),
              );
        }
        if (result.data case final data?) {
          if (!more) _items.clear();
          for (final item in data.items) {
            _items[item.requestId] = item;
          }
          _hasMore = data.hasMore;
          _page = page;
        }
      });
    } finally {
      if (sessionActive) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Status Analisis'),
      actions: [
        IconButton(
          tooltip: 'Muat ulang',
          onPressed: _busy ? null : () => _load(),
          icon: const Icon(Icons.refresh),
        ),
      ],
    ),
    body: !sessionActive
        ? const SizedBox.shrink()
        : RefreshIndicator(
            onRefresh: _load,
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              children: [
                if (_busy) const LinearProgressIndicator(),
                if (_error case final failure?)
                  ListTile(
                    title: Text(failure.message),
                    subtitle: _retryAt != null
                        ? Text(
                            'Coba lagi setelah ${TimeOfDay.fromDateTime(_retryAt!.toLocal()).format(context)}.',
                          )
                        : null,
                  ),
                if (!_busy && _error == null && _items.isEmpty)
                  const ListTile(
                    title: Text('Belum ada pengiriman analisis foto.'),
                  ),
                for (final item in _items.values)
                  ListTile(
                    title: Text(switch (item.status) {
                      AiSubmissionStatus.queued => 'Menunggu Dr. Fisho AI',
                      AiSubmissionStatus.processing =>
                        'Dr. Fisho AI sedang menganalisis',
                      AiSubmissionStatus.completed => 'Selesai — buka hasil',
                      AiSubmissionStatus.failed => 'Analisis gagal',
                      AiSubmissionStatus.unavailable =>
                        'Hasil tidak lagi tersedia',
                    }),
                    subtitle: Text(
                      MaterialLocalizations.of(
                        context,
                      ).formatShortDate(item.createdAt.toLocal()),
                    ),
                    onTap: item.consultationId == null
                        ? null
                        : () {
                            if (!sessionActive) return;
                            Navigator.of(context).push(
                              MaterialPageRoute<void>(
                                builder: (_) => UsageHistoryScreen(
                                  api: widget.api,
                                  kind: UsageHistory.photo,
                                  id: item.consultationId,
                                ),
                              ),
                            );
                          },
                  ),
                if (_hasMore)
                  TextButton(
                    onPressed: _busy ? null : () => _load(more: true),
                    child: const Text('Muat lebih banyak'),
                  ),
              ],
            ),
          ),
  );
}
