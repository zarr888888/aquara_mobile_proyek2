import '../services/usage_history_api.dart';
import 'usage_history_screen.dart';
import '../widgets/samudera_theme.dart';
import '../widgets/session_boundary.dart';
import 'dart:async';
import '../models/app_notification.dart';
import '../services/api_result.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../services/api_service.dart';
import '../services/omni_search.dart';
import 'package:intl/intl.dart';
import '../widgets/content_destination.dart';
import 'pre_order_screen.dart';
import 'retail_screen.dart';

class NotifikasiScreen extends StatelessWidget {
  const NotifikasiScreen({super.key, this.api, this.onUnreadChanged});
  final ApiService? api;
  final ValueChanged<int>? onUnreadChanged;
  @override
  Widget build(BuildContext context) => SessionBoundary(
    api: api,
    private: true,
    builder: (_) =>
        _NotifikasiScreenContent(api: api, onUnreadChanged: onUnreadChanged),
  );
}

class _NotifikasiScreenContent extends StatefulWidget {
  const _NotifikasiScreenContent({this.api, this.onUnreadChanged});
  final ApiService? api;
  final ValueChanged<int>? onUnreadChanged;
  @override
  State<_NotifikasiScreenContent> createState() => _NotifikasiScreenState();
}

class _NotifikasiScreenState extends State<_NotifikasiScreenContent>
    with WidgetsBindingObserver, SessionOwnedState<_NotifikasiScreenContent> {
  List<AppNotification> _items = [];
  bool _loading = false;
  bool _opening = false;
  int? _unread;
  int _page = 1;
  bool _more = false;
  String? _error;
  int _wait = 0;
  bool _serverWait = false;
  Timer? _timer;
  late final _api = widget.api ?? ApiService();
  @override
  get stateSession => _api.session;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _load();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(_load());
  }

  bool get _blocked => _loading || _opening || _wait > 0;

  void _failure(ApiFailure failure) {
    _error = switch (failure.kind) {
      ApiErrorKind.forbidden ||
      ApiErrorKind.notFound => 'Akses atau data notifikasi tidak tersedia.',
      _ => failure.message,
    };
    if (failure.kind == ApiErrorKind.rateLimited) {
      _serverWait = failure.retryAfter != null;
      _wait = (failure.retryAfter ?? const Duration(seconds: 60)).inSeconds;
      _timer?.cancel();
      if (_wait > 0) {
        _timer = Timer.periodic(const Duration(seconds: 1), (timer) {
          if (!sessionActive) {
            timer.cancel();
            return;
          }
          setState(() {
            if (_wait > 0) _wait--;
          });
          if (_wait == 0) timer.cancel();
        });
      }
    }
  }

  Future<void> _load({bool append = false}) async {
    if (!sessionActive || _blocked) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final owner = await _api.session.snapshot();
      if (!sessionActive || !_api.session.owns(owner)) return;
      final page = append ? _page + 1 : 1;
      final result = await _api.notificationPage(
        expectedSession: owner,
        page: page,
      );
      if (!sessionActive || !_api.session.owns(owner)) return;
      setState(() {
        if (result.isSuccess) {
          final data = result.data!;
          _items = append
              ? {
                  for (final n in [..._items, ...data.items]) n.id: n,
                }.values.toList()
              : data.items;
          _page = page;
          _more = data.more;
          _unread = data.count;
        } else {
          _failure(result.failure!);
        }
      });
      if (result.isSuccess) widget.onUnreadChanged?.call(_unread!);
    } catch (_) {
      if (sessionActive) {
        setState(
          () => _error = 'Notifikasi tidak dapat dimuat. Silakan coba kembali.',
        );
      }
    } finally {
      if (sessionActive) setState(() => _loading = false);
    }
  }

  Future<void> _readAll() async {
    if (!sessionActive || _blocked) return;
    setState(() {
      _opening = true;
      _error = null;
    });
    var refresh = false;
    try {
      final owner = await _api.session.snapshot();
      if (!sessionActive || !_api.session.owns(owner)) return;
      final result = await _api.readAllNotifications(owner);
      if (!sessionActive || !_api.session.owns(owner)) return;
      if (result.isSuccess) {
        setState(() {
          _unread = result.data!;
          _items = _items.map((item) => item.asRead()).toList();
        });
        widget.onUnreadChanged?.call(_unread!);
        refresh = _unread! > 0;
      } else {
        setState(() => _failure(result.failure!));
      }
    } catch (_) {
      if (sessionActive) {
        setState(
          () =>
              _error = 'Status baca belum terkonfirmasi. Silakan coba kembali.',
        );
      }
    } finally {
      if (sessionActive) setState(() => _opening = false);
    }
    if (refresh) await _load();
  }

  Future<void> _open(AppNotification item) async {
    if (!sessionActive || _blocked) return;
    setState(() {
      _opening = true;
      _error = null;
    });
    try {
      final owner = await _api.session.snapshot();
      if (!sessionActive || !_api.session.owns(owner)) return;
      if (!item.isRead) {
        final result = await _api.readOneNotification(item.id, owner);
        if (!sessionActive || !_api.session.owns(owner)) return;
        setState(() {
          if (result.isSuccess) {
            _unread = result.data!;
            _items = _items
                .map((n) => n.id == item.id ? n.asRead() : n)
                .toList();
          } else {
            _failure(result.failure!);
          }
        });
        // Keep failure visible; the user can retry manually, never automatically.
        if (!result.isSuccess) return;
        widget.onUnreadChanged?.call(_unread!);
      }
      if (!sessionActive || !_api.session.owns(owner)) return;
      if (!mounted || ModalRoute.of(context)?.isCurrent != true) return;
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => SessionBoundary(
            api: _api,
            builder: (_) => _api.session.owns(owner)
                ? _NotificationDetail(api: _api, item: item)
                : const SizedBox.shrink(),
          ),
        ),
      );
    } catch (_) {
      if (sessionActive) {
        setState(
          () => _error =
              'Notifikasi tidak dapat dibuka. Periksa status sebelum mencoba kembali.',
        );
      }
    } finally {
      if (sessionActive) setState(() => _opening = false);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    _items = [];
    super.dispose();
  }

  IconData _getIcon(String type) {
    if (type == 'moderasi_pasar' ||
        type == 'moderasi_forum' ||
        type == 'moderasi_konsultasi_ai') {
      return Icons.gavel_outlined;
    }
    if (type == 'pasar') return Icons.storefront_outlined;
    if (type == 'forum') return Icons.forum_outlined;
    if (type.startsWith('pesanan_')) return Icons.receipt_long_outlined;
    if (type == 'sos_bahari') return Icons.sos;
    return Icons.notifications_none;
  }

  Color _getColor(String type) {
    if (type == 'pasar') return SamuderaColors.orange;
    if (type == 'forum') return SamuderaColors.blue;
    return SamuderaColors.blue;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(
          "Notifikasi",
          style: GoogleFonts.poppins(
            fontWeight: FontWeight.bold,
            color: Colors.white,
          ),
        ),
        backgroundColor: const Color(0xFF009FE3),
        elevation: 0,
        actions: [
          IconButton(
            tooltip: 'Muat ulang',
            onPressed: _blocked ? null : _load,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: Column(
        children: [
          if (_unread != null)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Wrap(
                alignment: WrapAlignment.center,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text('$_unread notifikasi belum dibaca'),
                  TextButton(
                    onPressed: _blocked || _unread == 0 ? null : _readAll,
                    child: const Text('Tandai semua sudah dibaca'),
                  ),
                ],
              ),
            ),
          if (_error != null)
            Padding(padding: const EdgeInsets.all(16), child: Text(_error!)),
          if (_wait > 0)
            Padding(
              padding: const EdgeInsets.all(16),
              child: Text(
                _serverWait
                    ? 'Tunggu $_wait detik sebelum mencoba kembali.'
                    : 'Jeda lokal $_wait detik. Server tidak memberikan waktu reset kuota.',
              ),
            ),
          Expanded(
            child: Builder(
              builder: (context) {
                if (_loading && _items.isEmpty) {
                  return const Center(child: CircularProgressIndicator());
                }
                if (_items.isEmpty) {
                  return Center(
                    child: Text(
                      _error == null
                          ? 'Belum ada notifikasi.'
                          : 'Gunakan Muat ulang untuk mencoba kembali.',
                      style: GoogleFonts.poppins(),
                    ),
                  );
                }

                return ListView.builder(
                  padding: const EdgeInsets.all(20),
                  itemCount: _items.length + (_more ? 1 : 0),
                  itemBuilder: (context, index) {
                    if (index == _items.length) {
                      return TextButton(
                        onPressed: _blocked ? null : () => _load(append: true),
                        child: const Text('Muat lagi'),
                      );
                    }
                    final n = _items[index];

                    return InkWell(
                      key: ValueKey('notification-${n.id}'),
                      onTap: _blocked ? null : () => _open(n),
                      child: Container(
                        margin: const EdgeInsets.only(bottom: 12),
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          color: n.isRead
                              ? Theme.of(context).colorScheme.surface
                              : Theme.of(context).colorScheme.primaryContainer,
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(color: Colors.grey.shade100),
                        ),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            CircleAvatar(
                              backgroundColor: _getColor(
                                n.type,
                              ).withValues(alpha: 0.1),
                              child: Icon(
                                _getIcon(n.type),
                                color: _getColor(n.type),
                              ),
                            ),
                            const SizedBox(width: 16),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    n.title,
                                    style: GoogleFonts.poppins(
                                      fontWeight: FontWeight.bold,
                                      fontSize: 14,
                                    ),
                                  ),
                                  Text(
                                    n.message,
                                    maxLines: 3,
                                    overflow: TextOverflow.ellipsis,
                                    style: GoogleFonts.poppins(
                                      fontSize: 12,
                                      color: Theme.of(
                                        context,
                                      ).colorScheme.onSurface,
                                    ),
                                  ),
                                  const SizedBox(height: 8),
                                  Text(
                                    _notificationDate(n),
                                    style: TextStyle(
                                      fontSize: 10,
                                      color: Theme.of(
                                        context,
                                      ).colorScheme.onSurfaceVariant,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

String _notificationDate(AppNotification item) => item.createdAt == null
    ? 'Tanggal tidak tersedia'
    : DateFormat('dd MMM yyyy, HH:mm').format(item.createdAt!.toLocal());

class _NotificationDetail extends StatefulWidget {
  const _NotificationDetail({required this.api, required this.item});
  final ApiService api;
  final AppNotification item;

  @override
  State<_NotificationDetail> createState() => _NotificationDetailState();
}

class _NotificationDetailState extends State<_NotificationDetail>
    with SessionOwnedState<_NotificationDetail> {
  @override
  get stateSession => widget.api.session;

  bool _busy = false;
  bool _unavailable = false;
  String? _error;
  Timer? _cooldown;

  Future<void> _check(ContentKind kind, int id) async {
    if (!sessionActive || _busy || _cooldown != null || _unavailable) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final owner = await stateSession.snapshot();
      if (!sessionActive || !stateSession.owns(owner)) return;
      final result = await widget.api.contentDetail(kind, id, owner);
      if (!sessionActive || !stateSession.owns(owner)) return;
      if (!result.isSuccess) {
        final failure = result.failure!;
        setState(() {
          _unavailable =
              failure.kind == ApiErrorKind.notFound ||
              failure.kind == ApiErrorKind.forbidden;
          if (!_unavailable) _error = failure.message;
          if (failure.kind == ApiErrorKind.rateLimited) {
            final wait = failure.retryAfter ?? const Duration(seconds: 60);
            _error =
                'Coba lagi dalam ${wait.inSeconds} detik${failure.retryAfter == null ? ' (jeda lokal)' : ''}.';
            _cooldown = Timer(
              wait,
              () => setState(() {
                _cooldown = null;
                _error = null;
              }),
            );
          }
        });
      } else if (mounted && ModalRoute.of(context)?.isCurrent == true) {
        final api = widget.api;
        await Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) =>
                contentDestination(api, kind, id, result.data!, owner),
          ),
        );
      }
    } catch (_) {
      if (sessionActive) {
        setState(() => _error = 'Konten gagal dimuat. Silakan coba kembali.');
      }
    } finally {
      if (sessionActive) setState(() => _busy = false);
    }
  }

  @override
  void dispose() {
    _cooldown?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    final kind = switch (item.type) {
      'pasar' => ContentKind.pasar,
      'forum' => ContentKind.forum,
      _ => null,
    };
    final id = item.referenceId;
    final isOrder =
        item.type == 'pesanan_eceran' || item.type == 'pesanan_grosir';
    return Scaffold(
      appBar: AppBar(title: const Text('Detail Notifikasi')),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Text(item.title, style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 8),
          Text(_notificationDate(item)),
          const SizedBox(height: 16),
          SelectableText(item.message),
          if (item.type == 'moderasi_konsultasi_ai') ...[
            const SizedBox(height: 16),
            FilledButton(
              onPressed: () {
                if (!sessionActive) return;
                Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => UsageHistoryScreen(
                      api: widget.api,
                      kind: UsageHistory.photo,
                    ),
                  ),
                );
              },
              child: const Text('Buka Riwayat Analisis Foto'),
            ),
          ],
          if (isOrder && id != null && id > 0) ...[
            const SizedBox(height: 16),
            FilledButton(
              onPressed: () {
                if (!sessionActive) return;
                Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => item.type == 'pesanan_eceran'
                        ? RetailScreen(api: widget.api, orderId: id)
                        : PreOrderScreen(
                            api: widget.api,
                            view: PreOrderView.detail,
                            id: id,
                          ),
                  ),
                );
              },
              child: const Text('Lihat Pesanan'),
            ),
          ],
          if (kind != null) ...[
            const SizedBox(height: 16),
            if (_unavailable || id == null)
              const Text('Konten tidak tersedia.')
            else
              FilledButton(
                onPressed: _busy || _cooldown != null
                    ? null
                    : () => _check(kind, id),
                child: const Text('Cek Sekarang'),
              ),
            if (_busy) const LinearProgressIndicator(),
            if (_error != null) Text(_error!),
          ],
        ],
      ),
    );
  }
}
