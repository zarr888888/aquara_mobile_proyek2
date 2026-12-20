import '../services/usage_history_api.dart';
import 'usage_history_screen.dart';
import 'fisho_submissions_screen.dart';
import '../widgets/samudera_theme.dart';
import '../widgets/session_boundary.dart';
import 'dart:async';
import '../services/ai_analysis_api.dart';
import '../services/api_service.dart';
import '../services/api_result.dart';
import '../services/session_service.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:image_picker/image_picker.dart';

class AiFishoScreen extends StatelessWidget {
  const AiFishoScreen({
    super.key,
    this.api,
    this.pickImage,
    this.clock,
    this.useQueue = true,
  });
  final bool useQueue;
  final DateTime Function()? clock;
  final ApiService? api;
  final Future<XFile?> Function(ImageSource)? pickImage;

  @override
  Widget build(BuildContext context) => SessionBoundary(
    private: true,
    api: api,
    builder: (_) => _AiFishoScreenContent(
      api: api,
      pickImage: pickImage,
      clock: clock,
      useQueue: useQueue,
    ),
  );
}

class _AiFishoScreenContent extends StatefulWidget {
  const _AiFishoScreenContent({
    this.api,
    this.pickImage,
    this.clock,
    required this.useQueue,
  });
  final bool useQueue;
  final DateTime Function()? clock;
  final ApiService? api;
  final Future<XFile?> Function(ImageSource)? pickImage;

  @override
  State<_AiFishoScreenContent> createState() => _AiFishoScreenState();
}

class _AiFishoScreenState extends State<_AiFishoScreenContent>
    with SessionOwnedState<_AiFishoScreenContent>, WidgetsBindingObserver {
  late final ApiService _api = widget.api ?? ApiService();
  @override
  SessionService get stateSession => _api.session;
  AiImage? _image;
  SessionSnapshot? _imageOwner;
  bool _isLoading = false;
  bool _picking = false;
  bool _attempted = false;
  AiAnalysis? _resultData;
  final _resultHeading = GlobalKey();
  ApiFailure? _failure;
  DateTime? _retryAt;
  Timer? _timer;
  Timer? _poll;
  String? _requestId;
  AiSubmission? _submission;
  bool _checking = false;
  StreamSubscription<int>? _subscription;
  DateTime _now() => (widget.clock ?? DateTime.now)();
  int get _wait {
    final milliseconds = _retryAt?.difference(_now()).inMilliseconds ?? 0;
    return milliseconds <= 0 ? 0 : (milliseconds / 1000).ceil();
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _subscription = stateSession.changes.listen((_) {
      if (!sessionActive) _clear();
    });
  }

  void _clear() {
    _resetSubmission();
    _timer?.cancel();
    _timer = null;
    _image = null;
    _imageOwner = null;
    _resultData = null;
    _failure = null;
    _retryAt = null;
    _isLoading = false;
    _picking = false;
    _attempted = false;
  }

  void _resetSubmission() {
    _poll?.cancel();
    _poll = null;
    _requestId = null;
    _submission = null;
    _checking = false;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) {
      _poll?.cancel();
    } else if (sessionActive) {
      setState(() {});
      if (_submission?.pending == true) unawaited(_checkSubmission());
    }
  }

  @override
  void dispose() {
    _clear();
    _subscription?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  final ImagePicker _picker = ImagePicker();
  final indramayuBlue = const Color(0xFF009FE3);

  Future<void> _pickImage(ImageSource source) async {
    if (!sessionActive || _isLoading || _picking) return;
    final revision = stateSession.revision;
    setState(() => _picking = true);
    try {
      final owner = await stateSession.snapshot();
      if (!sessionActive ||
          owner.revision != revision ||
          !stateSession.owns(owner)) {
        return;
      }
      final pickedFile =
          await (widget.pickImage?.call(source) ??
              _picker.pickImage(
                source: source,
                imageQuality: 70,
                maxWidth: 1280,
                maxHeight: 1280,
              ));
      if (!sessionActive || !stateSession.owns(owner) || pickedFile == null) {
        return;
      }
      setState(() {
        _resetSubmission();
        _image = null;
        _imageOwner = null;
        _resultData = null;
        _failure = null;
        _attempted = false;
      });
      final result = await AiImage.read(
        pickedFile,
        maxBytes: widget.useQueue ? aiQueuedImageMaxBytes : aiImageMaxBytes,
      );
      if (!sessionActive || !stateSession.owns(owner)) return;
      setState(() {
        _image = result.data;
        _imageOwner = result.isSuccess ? owner : null;
        _failure = result.failure;
      });
    } catch (_) {
      if (sessionActive && stateSession.revision == revision) {
        setState(
          () => _failure = ApiFailure(
            kind: ApiErrorKind.validation,
            message: 'Foto tidak dapat dibuka. Silakan pilih kembali.',
          ),
        );
      }
    } finally {
      if (sessionActive && stateSession.revision == revision) {
        setState(() => _picking = false);
      }
    }
  }

  Future<void> _analyzeImage() async {
    final owner = _imageOwner;
    final image = _image;
    if (!sessionActive ||
        _isLoading ||
        _picking ||
        _wait > 0 ||
        _submission != null ||
        image == null ||
        owner == null ||
        !stateSession.owns(owner)) {
      return;
    }

    setState(() {
      _isLoading = true;
      _attempted = true;
      _resultData = null;
      _failure = null;
    });

    try {
      if (widget.useQueue) {
        final id = _requestId ??= newAiRequestId();
        final result = await _api.submitAiImage(image, id, owner);
        if (!sessionActive || !stateSession.owns(owner)) return;
        setState(() => _failure = result.failure);
        if (result.data case final submission?) {
          await _showSubmission(submission, owner);
        } else {
          _setCooldown();
        }
        return;
      }
      final result = await _api.analyzeImage(
        image: image,
        expectedSession: owner,
      );
      if (!sessionActive || !stateSession.owns(owner)) return;
      setState(() {
        _resultData = result.data;
        _failure = result.failure;
      });
      _setCooldown();
    } catch (_) {
      if (sessionActive && stateSession.owns(owner)) {
        setState(
          () => _failure = ApiFailure(
            kind: ApiErrorKind.network,
            message: 'Hasil analisis belum diterima.',
          ),
        );
      }
    } finally {
      if (sessionActive && stateSession.owns(owner)) {
        setState(() => _isLoading = false);
      }
    }
  }

  void _setCooldown() {
    if (_failure?.kind == ApiErrorKind.rateLimited) {
      _retryAt =
          _failure!.retryAt ??
          _now().add(_failure!.retryAfter ?? const Duration(seconds: 60));
      _timer?.cancel();
      _timer = Timer.periodic(const Duration(seconds: 1), (timer) {
        if (!sessionActive || _wait == 0) timer.cancel();
        if (sessionActive) setState(() {});
      });
    }
  }

  Future<void> _checkSubmission() async {
    final id = _requestId;
    final owner = _imageOwner;
    if (!sessionActive ||
        id == null ||
        owner == null ||
        _checking ||
        _isLoading ||
        _wait > 0 ||
        !stateSession.owns(owner)) {
      return;
    }
    _poll?.cancel();
    setState(() => _checking = true);
    try {
      final result = await _api.aiSubmission(id, owner);
      if (!sessionActive || _requestId != id || !stateSession.owns(owner)) {
        return;
      }
      setState(
        () => _failure = result.statusCode == 404 && _submission == null
            ? ApiFailure(
                kind: ApiErrorKind.notFound,
                message:
                    'Permintaan belum ditemukan. Periksa lagi atau kirim ulang foto yang sama.',
              )
            : result.failure,
      );
      if (result.data case final submission?) {
        await _showSubmission(submission, owner);
      } else {
        _setCooldown();
      }
    } finally {
      if (sessionActive && _requestId == id && stateSession.owns(owner)) {
        setState(() => _checking = false);
      }
    }
  }

  Future<void> _showSubmission(
    AiSubmission submission,
    SessionSnapshot owner,
  ) async {
    setState(() => _submission = submission);
    if (submission.pending) {
      _poll?.cancel();
      final lifecycle = WidgetsBinding.instance.lifecycleState;
      if (lifecycle == null || lifecycle == AppLifecycleState.resumed) {
        _poll = Timer(const Duration(seconds: 5), _checkSubmission);
      }
    } else if (submission.consultationId case final id?) {
      final result = await _api.usageDetail(UsageHistory.photo, owner, id);
      if (!sessionActive ||
          _requestId != submission.requestId ||
          !stateSession.owns(owner)) {
        return;
      }
      try {
        final data = result.data;
        setState(() {
          _resultData = data == null ? null : AiAnalysis.parse(data);
          _failure = result.failure;
        });
        if (_resultData != null) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!sessionActive ||
                _requestId != submission.requestId ||
                !stateSession.owns(owner) ||
                ModalRoute.of(context)?.isCurrent != true) {
              return;
            }
            final heading = _resultHeading.currentContext;
            if (heading != null) {
              unawaited(Scrollable.ensureVisible(heading, alignment: 0.1));
            }
          });
        }
      } on FormatException {
        setState(
          () => _failure = ApiFailure(
            kind: ApiErrorKind.invalidResponse,
            message: 'Hasil belum dapat ditampilkan.',
          ),
        );
      }
      _setCooldown();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      appBar: AppBar(
        title: Text(
          "Dr. Fisho AI",
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: GoogleFonts.poppins(
            fontWeight: FontWeight.bold,
            color: Colors.white,
          ),
        ),
        backgroundColor: indramayuBlue,
        actions: [
          if (widget.useQueue)
            IconButton(
              tooltip: 'Status Analisis',
              icon: const Icon(Icons.pending_actions),
              onPressed: () {
                if (!sessionActive) return;
                Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => FishoSubmissionsScreen(api: _api),
                  ),
                );
              },
            ),
          historyAction(() {
            if (!sessionActive) return;
            Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) =>
                    UsageHistoryScreen(api: _api, kind: UsageHistory.photo),
              ),
            );
          }),
        ],
        iconTheme: const IconThemeData(color: Colors.white),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // KOTAK PREVIEW FOTO
            Container(
              height: 250,
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.surface,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(
                  color: indramayuBlue.withAlpha(77),
                  width: 2,
                ),
              ),
              child: _image != null
                  ? ClipRRect(
                      borderRadius: BorderRadius.circular(18),
                      child: Image.memory(
                        _image!.bytes,
                        fit: BoxFit.cover,
                        errorBuilder: (_, error, stack) =>
                            const Center(child: Text('Preview tidak tersedia')),
                      ),
                    )
                  : Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          Icons.camera_alt_outlined,
                          size: 60,
                          color: Colors.grey[400],
                        ),
                        const SizedBox(height: 10),
                        Text(
                          "Belum ada foto yang dipilih",
                          style: GoogleFonts.poppins(color: Colors.grey),
                        ),
                      ],
                    ),
            ),
            const SizedBox(height: 20),

            // TOMBOL KAMERA & GALERI
            Row(
              children: [
                Expanded(
                  child: ElevatedButton.icon(
                    onPressed: _isLoading || _picking
                        ? null
                        : () => _pickImage(ImageSource.camera),
                    icon: const Icon(Icons.camera),
                    label: const Text("Kamera"),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: indramayuBlue,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 15),
                    ),
                  ),
                ),
                const SizedBox(width: 15),
                Expanded(
                  child: ElevatedButton.icon(
                    onPressed: _isLoading || _picking
                        ? null
                        : () => _pickImage(ImageSource.gallery),
                    icon: const Icon(Icons.photo_library),
                    label: const Text("Galeri"),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: SamuderaColors.orange,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 15),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 25),

            if (_submission == null)
              ElevatedButton(
                onPressed:
                    _isLoading ||
                        _checking ||
                        _picking ||
                        _wait > 0 ||
                        _image == null ||
                        _submission != null
                    ? null
                    : _analyzeImage,
                style: ElevatedButton.styleFrom(
                  backgroundColor: SamuderaColors.green,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 18),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(15),
                  ),
                ),
                child: _isLoading
                    ? const CircularProgressIndicator(color: Colors.white)
                    : Text(
                        _attempted
                            ? (widget.useQueue
                                  ? 'KIRIM ULANG FOTO YANG SAMA'
                                  : 'KIRIM ANALISIS BARU')
                            : 'ANALISA SEKARANG',
                        style: GoogleFonts.poppins(
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
              ),
            const SizedBox(height: 30),
            if (_isLoading)
              Text(
                widget.useQueue
                    ? 'Mengunggah foto…'
                    : 'Mengunggah dan menganalisis foto… Menutup layar tidak menjamin pemrosesan server berhenti.',
              ),
            if (_submission?.pending == true && _failure == null)
              Semantics(
                liveRegion: true,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const LinearProgressIndicator(),
                    const SizedBox(height: 12),
                    Text(
                      _submission!.status == AiSubmissionStatus.queued
                          ? 'Foto diterima. Menunggu Dr. Fisho AI memulai analisis…'
                          : 'Dr. Fisho AI sedang menganalisis foto. Mohon tunggu…',
                    ),
                    const Text('Hasil akan tampil otomatis di layar ini.'),
                  ],
                ),
              ),
            if (_submission?.status == AiSubmissionStatus.failed)
              const Text(
                'Analisis gagal. Pilih foto kembali untuk memulai analisis baru.',
              ),
            if (_submission?.status == AiSubmissionStatus.unavailable)
              const Text('Hasil analisis ini tidak lagi tersedia.'),
            if (widget.useQueue &&
                _requestId != null &&
                _resultData == null &&
                _failure != null &&
                (_submission == null ||
                    _submission!.pending ||
                    _submission!.consultationId != null))
              TextButton(
                onPressed: _checking || _isLoading || _picking || _wait > 0
                    ? null
                    : _checkSubmission,
                child: const Text('Periksa status'),
              ),
            if (_failure != null)
              Text(
                _failure!.kind == ApiErrorKind.timeout ||
                        _failure!.kind == ApiErrorKind.network
                    ? widget.useQueue
                          ? (_submission == null
                                ? 'Respons belum diterima. Periksa status atau kirim ulang foto yang sama dengan ID yang sama.'
                                : 'Foto sudah diterima, tetapi status atau hasil belum bisa dimuat. Periksa status lagi.')
                          : 'Hasil belum diterima. Analisis mungkin sudah diproses di server. Periksa Riwayat sebelum mengirim lagi.'
                    : _failure!.message,
                key: const ValueKey('ai-error'),
              ),
            if (_wait > 0)
              Text(
                'Tunggu $_wait detik sebelum mengirim kembali. ${_failure?.retryAfter == null && _failure?.retryAt == null ? "Ini jeda lokal, bukan waktu reset kuota server/provider." : "Mengikuti waktu tunggu server."}',
              ),
            if (!widget.useQueue && _attempted && !_isLoading)
              const Text(
                'Mengirim ulang dapat menghasilkan analisis baru. Tidak ada pengiriman ulang otomatis.',
              ),

            if (_resultData != null)
              Container(
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.surface,
                  borderRadius: BorderRadius.circular(15),
                  border: Border.all(color: indramayuBlue),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Icon(
                          Icons.check_circle,
                          color: SamuderaColors.green,
                          size: 30,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            "Hasil Diagnosa AI",
                            key: _resultHeading,
                            style: GoogleFonts.poppins(
                              fontSize: 18,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const Divider(height: 30, thickness: 1),
                    _buildResultRow("Penyakit:", _resultData!.disease),
                    const SizedBox(height: 10),
                    _buildResultRow("Kualitas Air:", _resultData!.waterQuality),
                    const SizedBox(height: 15),
                    Text(
                      "Solusi Penanganan:",
                      style: GoogleFonts.poppins(
                        fontWeight: FontWeight.bold,
                        color: SamuderaColors.orange,
                      ),
                    ),
                    const SizedBox(height: 5),
                    Text(
                      _resultData!.solution,
                      style: GoogleFonts.poppins(fontSize: 13, height: 1.5),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildResultRow(String title, String? value) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: GoogleFonts.poppins(
            fontWeight: FontWeight.bold,
            color: Colors.grey[700],
            fontSize: 13,
          ),
        ),
        Text(
          value ?? '-',
          style: GoogleFonts.poppins(
            fontSize: 15,
            fontWeight: FontWeight.w600,
            color: indramayuBlue,
          ),
        ),
      ],
    );
  }
}
