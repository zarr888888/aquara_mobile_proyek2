import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:image_picker/image_picker.dart';
import '../services/api_result.dart';
import '../services/api_service.dart';
import '../services/omni_search.dart';
import '../services/session_service.dart';
import '../widgets/forum_post_card.dart';
import '../widgets/session_boundary.dart';
import '../widgets/visitor_access.dart';
import '../widgets/profile_identity.dart';
import 'forum_comments_screen.dart';
import '../widgets/home_services.dart';

class ForumScreen extends StatelessWidget {
  const ForumScreen({super.key, this.api, this.mine = false, this.clock})
    : _target = null;

  const ForumScreen.post({
    super.key,
    required ApiService this.api,
    required int id,
    required Map<String, dynamic> post,
    required SessionSnapshot owner,
  }) : _target = (id: id, post: post, owner: owner),
       mine = false,
       clock = null;

  final ApiService? api;
  final bool mine;
  final DateTime Function()? clock;
  final _ForumTarget? _target;
  @override
  Widget build(BuildContext context) => SessionBoundary(
    api: api,
    private: mine,
    builder: (_) => _ForumScreenContent(
      api: api,
      mine: mine,
      clock: clock,
      target: _target,
    ),
  );
}

typedef _ForumTarget = ({
  int id,
  Map<String, dynamic> post,
  SessionSnapshot owner,
});

class _ForumScreenContent extends StatefulWidget {
  const _ForumScreenContent({
    this.api,
    required this.mine,
    this.clock,
    this.target,
  });
  final ApiService? api;
  final bool mine;
  final DateTime Function()? clock;
  final _ForumTarget? target;
  @override
  State<_ForumScreenContent> createState() => _ForumScreenState();
}

class _ForumScreenState extends State<_ForumScreenContent>
    with SessionOwnedState<_ForumScreenContent>, WidgetsBindingObserver {
  late final ApiService _api = widget.api ?? ApiService();
  @override
  SessionService get stateSession => _api.session;
  SessionSnapshot? _owner;
  List<dynamic> _posts = [];
  bool _loading = true, _busy = false, _uncertain = false;
  bool _unavailable = false;
  bool get _single => widget.target != null;
  String? _message;
  DateTime? _retryAt;
  bool _localWait = false;
  Timer? _timer;
  bool _foreground = true;
  StreamSubscription<int>? _subscription;
  final _updates = ValueNotifier<int>(0);
  final _draft = TextEditingController();
  File? _image;
  int _page = 0, _lastPage = 1, _readGeneration = 0;
  DateTime _now() => (widget.clock ?? DateTime.now)();
  bool get _active =>
      sessionActive && _owner != null && stateSession.matches(_owner!);
  int get _remaining {
    final ms = _retryAt?.difference(_now()).inMilliseconds ?? 0;
    return ms > 0 ? (ms / 1000).ceil() : 0;
  }

  bool get _blocked => !_active || _busy || _remaining > 0 || _uncertain;
  bool _owns(Map item) {
    final id = int.tryParse(stateSession.metadata['user_id'] ?? '');
    return id != null && id > 0 && item['user_id'] == id;
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _subscription = stateSession.changes.listen((_) {
      if (!sessionActive) {
        _timer?.cancel();
        _posts.clear();
        _draft.clear();
        _image = null;
        _message = null;
        _updates.value++;
      }
    });
    _open();
  }

  Future<void> _open() async {
    final target = widget.target;
    final owner = await stateSession.snapshot();
    if (!sessionActive || !stateSession.matches(owner)) return;
    _owner = owner;
    if (target != null) {
      if (stateSession.matches(target.owner)) {
        setState(() {
          _posts = [Map<String, dynamic>.of(target.post)];
          _loading = false;
        });
      } else {
        await _refresh();
      }
      return;
    }
    await _refresh();
  }

  void _paint() {
    if (!_active) return;
    setState(() {});
    _updates.value++;
  }

  void _failure(ApiFailure failure, {bool mutation = false}) {
    if (_single &&
        (failure.kind == ApiErrorKind.forbidden ||
            failure.kind == ApiErrorKind.notFound)) {
      _unavailable = true;
      _posts.clear();
      _message = null;
      return;
    }
    _message = switch (failure.kind) {
      ApiErrorKind.forbidden ||
      ApiErrorKind.notFound => 'Akses atau data Forum tidak tersedia.',
      ApiErrorKind.validation =>
        '${failure.message} Periksa isi teks atau gambar. Draft tetap tersedia.',
      _ => failure.message,
    };
    if (mutation &&
        {
          ApiErrorKind.timeout,
          ApiErrorKind.network,
          ApiErrorKind.invalidResponse,
        }.contains(failure.kind)) {
      _uncertain = true;
      _message = _single
          ? 'Hasil aksi belum dapat dipastikan. Muat ulang postingan sebelum mengulang.'
          : 'Hasil aksi belum dapat dipastikan. Periksa ulang daftar sebelum mengulang.';
    }
    if (failure.kind == ApiErrorKind.rateLimited) {
      _localWait = failure.retryAt == null && failure.retryAfter == null;
      _retryAt =
          failure.retryAt ??
          _now().add(failure.retryAfter ?? const Duration(seconds: 60));
      _startTimer();
    }
  }

  void _startTimer() {
    _timer?.cancel();
    if (_remaining == 0 || !_active || !_foreground) return;
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (_remaining == 0 || !_active) _timer?.cancel();
      _paint();
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    _timer?.cancel();
    if (state == AppLifecycleState.resumed) {
      _paint();
      _startTimer();
    }
  }

  Future<bool> _refresh({bool afterMutation = false}) {
    if (!_active || _remaining > 0 || _unavailable) return Future.value(false);
    if (_single) return _readTarget(afterMutation);
    return _read(afterMutation);
  }

  Future<bool> _readTarget(bool afterMutation) async {
    final generation = ++_readGeneration;
    _loading = true;
    _paint();
    final result = await _api.contentDetail(
      ContentKind.forum,
      widget.target!.id,
      _owner!,
    );
    if (!_active || generation != _readGeneration) return false;
    _loading = false;
    if (result.isSuccess) {
      _posts = [result.data!];
      _message = null;
      _uncertain = false;
    } else {
      _failure(result.failure!);
      if (afterMutation && !_unavailable) {
        _uncertain = true;
        _message =
            'Aksi sudah berhasil, tetapi postingan belum diperbarui. Muat ulang postingan; jangan ulangi aksi. $_message';
      }
    }
    _paint();
    return result.isSuccess;
  }

  Future<bool> _read(bool afterMutation, {bool more = false}) async {
    if (!_active ||
        _remaining > 0 ||
        (more && (_loading || _page >= _lastPage))) {
      return false;
    }
    final generation = ++_readGeneration;
    _loading = true;
    _paint();
    final result = await _api.fetchForumPage(
      expectedSession: _owner!,
      mine: widget.mine,
      page: more ? _page + 1 : 1,
    );
    if (!_active || generation != _readGeneration) return false;
    _loading = false;
    if (result.isSuccess) {
      final data = result.data!;
      _posts = <int, Map<String, dynamic>>{
        if (more)
          for (final p in _posts) p['id'] as int: p,
        for (final p in data.items) p['id'] as int: p,
      }.values.toList();
      _page = data.currentPage;
      _lastPage = data.lastPage;
      _uncertain = false;
      _message = afterMutation ? 'Aksi berhasil. Daftar diperbarui.' : null;
    } else {
      _failure(result.failure!);
      if (afterMutation) {
        _message =
            'Aksi sudah berhasil, tetapi daftar belum diperbarui. Muat ulang daftar; jangan ulangi aksi. $_message';
        _uncertain = true;
      }
    }
    _paint();
    return result.isSuccess;
  }

  Future<bool> _mutate(
    Future<ApiResult<Object?>> Function(SessionSnapshot) action, {
    Map<String, dynamic>? likePost,
  }) async {
    if (_blocked || _loading) return false;
    final owner = _owner!;
    _busy = true;
    _message = null;
    _paint();
    final result = await action(owner);
    if (!_active) return false;
    if (result.isSuccess) {
      if (likePost != null) {
        final liked = result.data == 'liked';
        if (likePost['is_liked_by_me'] != liked) {
          final count = likePost['likes_count'] as int;
          likePost['likes_count'] = liked
              ? count + 1
              : (count > 0 ? count - 1 : 0);
          likePost['is_liked_by_me'] = liked;
        }
      }
      await _refresh(afterMutation: true);
    } else {
      _failure(result.failure!, mutation: true);
    }
    if (!_active) return false;
    _busy = false;
    _paint();
    return result.isSuccess;
  }

  Future<void> _delete(
    Map<String, dynamic> item, {
    bool comment = false,
  }) async {
    if (!_owns(item) || _blocked) return;
    final owner = _owner!;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(comment ? 'Hapus Komentar?' : 'Hapus Postingan?'),
        content: const Text('Tindakan ini tidak dapat dibatalkan.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Batal'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Hapus'),
          ),
        ],
      ),
    );
    if (!_active || !stateSession.owns(owner) || confirmed != true) return;
    await _mutate(
      (s) => comment
          ? _api.deleteComment(item['id'], expectedSession: s)
          : _api.deleteForumPost(item['id'], expectedSession: s),
    );
  }

  Future<void> _editor({
    Map<String, dynamic>? post,
    bool comments = false,
  }) async {
    if (!_active || _busy || (!comments && post != null && !_owns(post))) {
      return;
    }
    if (comments) {
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => ForumCommentsScreen(api: _api, postId: post!['id']),
        ),
      );
      if (_active) await _refresh();
      return;
    }
    _draft.text = comments ? '' : post?['content'] ?? '';
    _image = null;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (sheetContext) => ValueListenableBuilder<int>(
        valueListenable: _updates,
        builder: (context, value, child) {
          if (!_active) return const SizedBox.shrink();
          Map<String, dynamic>? current = post;
          if (comments) {
            for (final p in _posts) {
              if (p['id'] == post!['id']) current = p;
            }
          }
          return SafeArea(
            child: Padding(
              padding: EdgeInsets.fromLTRB(
                20,
                20,
                20,
                MediaQuery.viewInsetsOf(context).bottom + 12,
              ),
              child: SizedBox(
                height: MediaQuery.sizeOf(context).height * .65,
                child: ListView(
                  children: [
                    Text(
                      comments
                          ? 'Komentar'
                          : post == null
                          ? 'Buat Topik Baru'
                          : 'Edit Postingan',
                      style: GoogleFonts.poppins(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    if (comments) ...[
                      if ((current!['comments'] as List).isEmpty)
                        const Text('Belum ada komentar.'),
                      for (final c in current['comments'])
                        ListTile(
                          title: ProfileIdentity(
                            api: _api,
                            profile: c['profile'],
                            fallbackName: c['author_name'],
                          ),
                          subtitle: Text(c['content']),
                          trailing: _owns(c)
                              ? IconButton(
                                  tooltip: 'Hapus komentar',
                                  icon: const Icon(Icons.delete_outline),
                                  onPressed: _blocked
                                      ? null
                                      : () => _delete(c, comment: true),
                                )
                              : null,
                          onTap: _blocked
                              ? null
                              : () => _draft.text = '@${c['author_name']} ',
                        ),
                    ],
                    if (_message != null || _remaining > 0) _status(),
                    TextField(
                      controller: _draft,
                      minLines: 3,
                      maxLines: 6,
                      enabled: !_busy,
                      maxLength: !comments && post != null ? null : 5000,
                      decoration: InputDecoration(
                        labelText: comments
                            ? 'Tulis komentar'
                            : 'Apa yang ingin didiskusikan?',
                        border: const OutlineInputBorder(),
                      ),
                    ),
                    if (!comments) ...[
                      if (_image != null)
                        Image.file(
                          _image!,
                          height: 100,
                          errorBuilder: (c, e, s) =>
                              const Icon(Icons.broken_image),
                        )
                      else if (post?['image'] != null)
                        _photo(post!['image'], height: 100),
                      TextButton.icon(
                        onPressed: _blocked
                            ? null
                            : () async {
                                final owner = _owner!;
                                final picked = await ImagePicker().pickImage(
                                  source: ImageSource.gallery,
                                  imageQuality: 70,
                                  maxWidth: 1280,
                                  maxHeight: 1280,
                                );
                                if (!_active ||
                                    !stateSession.owns(owner) ||
                                    !sheetContext.mounted ||
                                    picked == null) {
                                  return;
                                }
                                _image = File(picked.path);
                                _paint();
                              },
                        icon: const Icon(Icons.image),
                        label: const Text('Tambahkan / Ganti Foto'),
                      ),
                      if (_image != null)
                        TextButton(
                          onPressed: _busy
                              ? null
                              : () {
                                  _image = null;
                                  _paint();
                                },
                          child: const Text('Batalkan gambar baru'),
                        ),
                    ],
                    ElevatedButton(
                      onPressed: _blocked || _loading
                          ? null
                          : () async {
                              final ok = await _mutate(
                                (s) => comments
                                    ? _api.storeComment(
                                        post!['id'],
                                        _draft.text,
                                        expectedSession: s,
                                      )
                                    : post == null
                                    ? _api.postForum(
                                        _draft.text,
                                        _image,
                                        expectedSession: s,
                                      )
                                    : _api.updateForumPost(
                                        post['id'],
                                        _draft.text,
                                        _image,
                                        expectedSession: s,
                                      ),
                              );
                              if (!_active || !sheetContext.mounted) return;
                              if (ok) {
                                _draft.clear();
                                _image = null;
                                if (!comments) Navigator.pop(sheetContext);
                              }
                            },
                      child: Text(
                        _busy
                            ? 'Memproses...'
                            : comments
                            ? 'Kirim'
                            : post == null
                            ? 'Posting'
                            : 'Simpan Perubahan',
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
    if (!_active) return;
    _draft.clear();
    _image = null;
  }

  Widget _postCard(Map<String, dynamic> post) => ForumPostCard(
    key: ValueKey('forum-${post['id']}'),
    api: _api,
    post: post,
    onLike: _blocked || _loading
        ? null
        : () => !stateSession.hasSession
              ? VisitorAccess.require(context, _api)
              : _mutate(
                  (s) => _api.toggleLikePost(post['id'], expectedSession: s),
                  likePost: post,
                ),
    onComments: !_active || _busy
        ? null
        : () => _editor(post: post, comments: true),
    trailing: !_single && _owns(post)
        ? PopupMenuButton<String>(
            enabled: !_blocked && !_loading,
            onSelected: (value) {
              if (value == 'edit') {
                _editor(post: post);
              } else {
                _delete(post);
              }
            },
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'edit', child: Text('Edit')),
              PopupMenuItem(value: 'delete', child: Text('Hapus')),
            ],
          )
        : null,
  );

  Widget _status() => Padding(
    padding: const EdgeInsets.all(12),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (_message != null) Text(_message!),
        if (_remaining > 0)
          Text(
            _localWait
                ? 'Jeda lokal $_remaining detik; waktu reset server tidak diketahui.'
                : 'Coba kembali dalam $_remaining detik.',
          ),
        if (!_unavailable)
          TextButton(
            onPressed: _remaining > 0 || _busy || _loading
                ? null
                : () => _refresh(),
            child: Text(
              _single ? 'Muat ulang postingan' : 'Periksa ulang daftar',
            ),
          ),
      ],
    ),
  );
  Widget _photo(String url, {double? height}) => Image.network(
    url,
    height: height,
    fit: BoxFit.contain,
    errorBuilder: (c, e, s) => const Icon(Icons.broken_image),
  );

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(
        _single
            ? 'Posting Forum'
            : (widget.mine ? 'Forum Saya' : 'Forum Komunitas'),
        style: GoogleFonts.poppins(
          fontWeight: FontWeight.bold,
          color: Colors.white,
        ),
      ),
      backgroundColor: const Color(0xFF009FE3),
      foregroundColor: Colors.white,
      actions: _single
          ? null
          : [
              ContentSearchAction(api: _api),
              IconButton(
                tooltip: 'Muat ulang',
                onPressed: _loading || _busy || _remaining > 0
                    ? null
                    : () => _refresh(),
                icon: const Icon(Icons.refresh),
              ),
            ],
    ),
    floatingActionButton: _single || !stateSession.hasSession
        ? null
        : FloatingActionButton(
            onPressed: _blocked || _loading ? null : () => _editor(),
            backgroundColor: const Color(0xFF009FE3),
            child: const Icon(Icons.add, color: Colors.white),
          ),
    body: Column(
      children: [
        if (_message != null || _remaining > 0) _status(),
        if (_loading) const LinearProgressIndicator(),
        Expanded(
          child: _unavailable
              ? const Center(child: Text('Konten tidak tersedia.'))
              : _loading && _posts.isEmpty
              ? const Center(child: CircularProgressIndicator())
              : _posts.isEmpty
              ? Center(
                  child: Text(
                    _message == null
                        ? 'Belum ada diskusi.'
                        : 'Daftar belum tersedia.',
                  ),
                )
              : ListView.builder(
                  padding: const EdgeInsets.only(top: 10, bottom: 88),
                  itemCount: _posts.length + (_page < _lastPage ? 1 : 0),
                  itemBuilder: (context, index) {
                    if (index == _posts.length) {
                      return TextButton(
                        onPressed: _loading || _busy || _remaining > 0
                            ? null
                            : () => _read(false, more: true),
                        child: const Text('Muat posting berikutnya'),
                      );
                    }
                    final post = _posts[index] as Map<String, dynamic>;
                    return _postCard(post);
                  },
                ),
        ),
      ],
    ),
  );
  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _subscription?.cancel();
    _timer?.cancel();
    _posts.clear();
    _draft.dispose();
    _image = null;
    _updates.dispose();
    super.dispose();
  }
}
