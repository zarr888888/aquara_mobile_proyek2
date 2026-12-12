import 'dart:async';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:geocoding/geocoding.dart' show Placemark;
import 'package:image_picker/image_picker.dart';
import 'package:latlong2/latlong.dart';
import '../models/sos_report.dart';
import '../services/api_result.dart';
import '../services/api_service.dart';
import '../services/session_service.dart';
import '../services/sos_address.dart';
import '../services/sos_api.dart';
import '../widgets/session_boundary.dart';
import '../widgets/profile_cooldown_state.dart';
import '../widgets/tpi_map.dart' show foregroundPosition, LocationNotice;

enum SosPage { form, history, detail }

enum _AddressStatus { idle, searching, estimated, unavailable }

class SosScreen extends StatelessWidget {
  const SosScreen({
    super.key,
    this.api,
    this.page = SosPage.form,
    this.id,
    this.pickPhoto,
    this.clock,
    this.initialPhoto,
    this.photoOwner,
    this.locate = foregroundPosition,
    this.lookupPlacemarks = sosDevicePlacemarks,
  });
  final ApiService? api;
  final SosPage page;
  final int? id;
  final Future<XFile?> Function(ImageSource)? pickPhoto;
  final DateTime Function()? clock;
  final SosPhoto? initialPhoto;
  final SessionSnapshot? photoOwner;
  final Future<LatLng> Function() locate;
  final Future<List<Placemark>> Function(LatLng) lookupPlacemarks;

  @override
  Widget build(BuildContext context) => SessionBoundary(
    api: api,
    builder: (_) => _SosContent(
      api: api ?? ApiService(),
      page: page,
      id: id,
      picker: pickPhoto,
      clock: clock,
      initialPhoto: initialPhoto,
      photoOwner: photoOwner,
      locate: locate,
      lookupPlacemarks: lookupPlacemarks,
    ),
  );
}

class _SosContent extends StatefulWidget {
  const _SosContent({
    required this.api,
    required this.page,
    this.id,
    this.picker,
    this.clock,
    this.initialPhoto,
    this.photoOwner,
    required this.locate,
    required this.lookupPlacemarks,
  });
  final ApiService api;
  final SosPage page;
  final int? id;
  final Future<XFile?> Function(ImageSource)? picker;
  final DateTime Function()? clock;
  final SosPhoto? initialPhoto;
  final SessionSnapshot? photoOwner;
  final Future<LatLng> Function() locate;
  final Future<List<Placemark>> Function(LatLng) lookupPlacemarks;
  @override
  State<_SosContent> createState() => _SosState();
}

class _SosState extends State<_SosContent>
    with
        SessionOwnedState<_SosContent>,
        WidgetsBindingObserver,
        ProfileCooldownState<_SosContent> {
  @override
  SessionService get stateSession => widget.api.session;
  @override
  DateTime profileNow() => widget.clock?.call() ?? DateTime.now();
  final _description = TextEditingController();
  final _title = TextEditingController();
  final _location = TextEditingController();
  bool _declared = false;
  bool _gps = false;
  bool _gpsPending = false;
  int _gpsRequest = 0;
  LatLng? _position;
  String? _gpsError;
  _AddressStatus _addressStatus = _AddressStatus.idle;
  bool _automaticLocation = false;
  int _locationEdits = 0;
  final _comment = TextEditingController();
  int _rating = 0;
  bool _reviewNeedsRefresh = false;
  SosReview? _savedReview;
  String _type = sosTypes.first;
  SosPhoto? _photo;
  List<SosReport>? _history;
  SosReport? _detail;
  ApiFailure? _failure;
  bool _busy = false;
  bool _uncertain = false;
  bool _checked = false;
  bool _sent = false;
  bool _opening = false;
  int _operation = 0;
  StreamSubscription<int>? _subscription;

  @override
  void initState() {
    super.initState();
    openProfileCooldown();
    if (widget.page == SosPage.form &&
        widget.photoOwner != null &&
        widget.photoOwner!.isAuthenticated &&
        stateSession.owns(widget.photoOwner!)) {
      _photo = widget.initialPhoto;
    }
    _subscription = stateSession.changes.listen((_) {
      if (!sessionActive) {
        _operation++;
        _description.clear();
        _title.clear();
        _location.clear();
        _clearGpsDraft();
        _comment.clear();
        _savedReview = null;
        _photo = null;
        _history = null;
        _detail = null;
        _failure = null;
      }
    });
    if (widget.page != SosPage.form) _load();
  }

  bool _valid(SessionSnapshot owner, int operation) =>
      sessionActive && stateSession.owns(owner) && operation == _operation;

  String _coordinateText(double lat, double lng) =>
      '${lat.toStringAsFixed(6)}, ${lng.toStringAsFixed(6)}';

  void _clearGpsDraft() {
    _gpsRequest++;
    _gps = false;
    _gpsPending = false;
    _position = null;
    _gpsError = null;
    _addressStatus = _AddressStatus.idle;
    if (_automaticLocation) _location.clear();
    _automaticLocation = false;
  }

  bool _currentGpsRequest(int request) =>
      sessionActive &&
      !_sent &&
      _gps &&
      request == _gpsRequest &&
      ModalRoute.of(context)?.isActive != false;

  Future<void> _useGps(bool enabled) async {
    if (!sessionActive || _busy || _sent || _gps == enabled) return;
    if (!enabled) {
      setState(_clearGpsDraft);
      return;
    }
    final request = ++_gpsRequest;
    setState(() {
      _gps = true;
      _gpsPending = true;
      _gpsError = null;
    });
    final LatLng position;
    try {
      position = await widget.locate().timeout(const Duration(seconds: 30));
      if (!_currentGpsRequest(request)) return;
      if (!position.latitude.isFinite ||
          !position.longitude.isFinite ||
          position.latitude.abs() > 90 ||
          position.longitude.abs() > 180) {
        throw const LocationNotice('Koordinat GPS tidak valid.');
      }
    } catch (error) {
      if (!_currentGpsRequest(request)) return;
      setState(() {
        _gps = false;
        _gpsPending = false;
        _gpsError =
            '${error is LocationNotice ? error.message : 'Lokasi GPS tidak dapat diperoleh.'} Anda tetap bisa mengisi lokasi manual.';
      });
      return;
    }
    final editsAtStart = _locationEdits;
    final wasEmpty = _location.text.isEmpty;
    setState(() {
      _position = position;
      _gpsPending = false;
      _addressStatus = _AddressStatus.searching;
    });

    String? address;
    try {
      final placemarks = await widget
          .lookupPlacemarks(position)
          .timeout(const Duration(seconds: 10));
      address = sosAddressFromPlacemarks(placemarks);
    } catch (_) {
      // Coordinate capture remains valid if the device geocoder fails.
    }
    if (!_currentGpsRequest(request)) return;
    setState(() {
      if (address == null) {
        _addressStatus = _AddressStatus.unavailable;
      } else if (wasEmpty &&
          _locationEdits == editsAtStart &&
          _location.text.isEmpty) {
        _location.text = address;
        _automaticLocation = true;
        _addressStatus = _AddressStatus.estimated;
      } else {
        _addressStatus = _AddressStatus.idle;
      }
    });
  }

  Future<void> _choosePhoto() async {
    if (_busy || _sent || !sessionActive) return;
    final source = await showModalBottomSheet<ImageSource>(
      context: context,
      builder: (sheet) => SafeArea(
        child: Wrap(
          children: [
            ListTile(
              leading: const Icon(Icons.photo_camera_outlined),
              title: const Text('Kamera'),
              onTap: () => Navigator.pop(sheet, ImageSource.camera),
            ),
            ListTile(
              leading: const Icon(Icons.photo_library_outlined),
              title: const Text('Galeri'),
              onTap: () => Navigator.pop(sheet, ImageSource.gallery),
            ),
          ],
        ),
      ),
    );
    if (source != null && sessionActive) await _pick(source);
  }

  Future<void> _load() async {
    if (_busy || profileWait > 0 || !sessionActive) return;
    final operation = ++_operation;
    setState(() {
      _busy = true;
      _failure = null;
    });
    final owner = await stateSession.snapshot();
    if (!_valid(owner, operation)) return;
    if (widget.page == SosPage.detail) {
      final result = await widget.api.sosDetail(
        widget.id ?? 0,
        expectedSession: owner,
      );
      if (!_valid(owner, operation)) return;
      setState(() {
        _detail = result.data;
        if (result.isSuccess) {
          _savedReview = result.data?.review;
          _reviewNeedsRefresh = false;
        }
        _finish(result.failure);
      });
    } else {
      final result = await widget.api.sosHistory(expectedSession: owner);
      if (!_valid(owner, operation)) return;
      setState(() {
        _history = result.data;
        _finish(result.failure);
      });
    }
  }

  void _finish(ApiFailure? failure) {
    _busy = false;
    _failure = failure;
    if (failure != null) recordProfileFailure(failure);
  }

  Future<void> _submitReview() async {
    final report = _detail;
    if (_busy ||
        profileWait > 0 ||
        !sessionActive ||
        _reviewNeedsRefresh ||
        _savedReview != null ||
        report?.status != 'Selesai' ||
        _rating < 1) {
      return;
    }
    final operation = ++_operation;
    setState(() {
      _busy = true;
      _failure = null;
    });
    final owner = await stateSession.snapshot();
    if (!_valid(owner, operation)) return;
    final result = await widget.api.sendSosReview(
      report!.id,
      expectedSession: owner,
      rating: _rating,
      comment: _comment.text,
    );
    if (!_valid(owner, operation)) return;
    setState(() {
      _finish(result.failure);
      if (result.isSuccess) {
        _savedReview = result.data;
        _comment.clear();
      } else {
        _reviewNeedsRefresh = true;
      }
    });
  }

  Future<void> _pick(ImageSource source) async {
    if (_busy || _sent || !sessionActive) return;
    final operation = ++_operation;
    setState(() => _busy = true);
    final owner = await stateSession.snapshot();
    if (!_valid(owner, operation)) return;
    try {
      final file =
          await (widget.picker?.call(source) ??
              ImagePicker().pickImage(source: source));
      if (!_valid(owner, operation)) return;
      final photo = file == null ? null : await SosPhoto.read(file);
      if (!_valid(owner, operation)) return;
      setState(() {
        if (photo != null) _photo = photo;
        _finish(null);
      });
    } catch (_) {
      if (!_valid(owner, operation)) return;
      setState(
        () => _finish(
          ApiFailure(
            kind: ApiErrorKind.validation,
            message:
                'Foto tidak dapat dipilih. Gunakan JPEG/PNG maksimal 2048 KB.',
          ),
        ),
      );
    }
  }

  Future<void> _submit() async {
    if (_busy ||
        _gpsPending ||
        !_declared ||
        _sent ||
        profileWait > 0 ||
        !sessionActive ||
        (_uncertain && !_checked)) {
      return;
    }
    final errors = <String, List<String>>{
      if (_title.text.trim().isEmpty || _title.text.trim().runes.length > 150)
        'judul': ['Judul wajib diisi, maksimal 150 karakter.'],
      if (_description.text.trim().isEmpty ||
          _description.text.trim().runes.length > 5000)
        'deskripsi': ['Deskripsi wajib diisi, maksimal 5000 karakter.'],
      if (_location.text.trim().runes.length > sosLocationMaxLength)
        'lokasi_manual': ['Lokasi maksimal 500 karakter.'],
    };
    if (errors.isNotEmpty) {
      setState(
        () => _failure = ApiFailure(
          kind: ApiErrorKind.validation,
          message: 'Periksa isian laporan.',
          fieldErrors: errors,
        ),
      );
      return;
    }
    FocusManager.instance.primaryFocus?.unfocus();
    final operation = ++_operation;
    final manualLocation = _location.text;
    final position = _position;
    setState(() => _busy = true);
    final owner = await stateSession.snapshot();
    if (!_valid(owner, operation)) return;
    final result = await widget.api.sendSos(
      expectedSession: owner,
      type: _type,
      description: _description.text,
      title: _title.text,
      manualLocation: manualLocation,
      coordinates: position == null
          ? null
          : (latitude: position.latitude, longitude: position.longitude),
      photo: _photo,
    );
    if (!_valid(owner, operation)) return;
    setState(() {
      _finish(result.failure);
      if (result.isSuccess) {
        _sent = true;
        _detail = result.data;
        _photo = null;
        _description.clear();
        _title.clear();
        _clearGpsDraft();
        _location.clear();
        _uncertain = false;
      } else {
        _uncertain =
            const [
              ApiErrorKind.timeout,
              ApiErrorKind.network,
              ApiErrorKind.invalidResponse,
            ].contains(result.failure!.kind) ||
            (result.failure!.kind == ApiErrorKind.server &&
                result.statusCode != 503);
        _checked = false;
        if (result.statusCode == 503) {
          _failure = ApiFailure(
            kind: ApiErrorKind.server,
            message:
                'Upload gagal; laporan tidak dibuat. Draft tetap tersedia. Silakan kirim ulang secara manual.',
          );
        }
      }
    });
  }

  Future<void> _open(SosPage page, [int? id]) async {
    if (!sessionActive || _opening) return;
    _opening = true;
    final operation = _operation;
    final owner = await stateSession.snapshot();
    if (!mounted || !_valid(owner, operation)) {
      _opening = false;
      return;
    }
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => SosScreen(
          api: widget.api,
          page: page,
          id: id,
          pickPhoto: widget.picker,
          clock: widget.clock,
          locate: widget.locate,
          lookupPlacemarks: widget.lookupPlacemarks,
        ),
      ),
    );
    _opening = false;
    if (!_valid(owner, operation)) return;
    if (_uncertain) setState(() => _checked = true);
  }

  @override
  void dispose() {
    _operation++;
    _subscription?.cancel();
    _description.dispose();
    _title.dispose();
    _location.dispose();
    _position = null;
    _gpsRequest++;
    _comment.dispose();
    _savedReview = null;
    _photo = null;
    _history = null;
    _detail = null;
    super.dispose();
  }

  String _time(DateTime? value) {
    if (value == null) return 'Waktu tidak tersedia';
    final local = value.toLocal();
    final labels = MaterialLocalizations.of(context);
    return '${labels.formatMediumDate(local)} · ${labels.formatTimeOfDay(TimeOfDay.fromDateTime(local), alwaysUse24HourFormat: true)}';
  }

  Widget _report(SosReport report) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      if (report.hasPrivatePhoto)
        _SosEvidencePhoto(
          key: ValueKey('report-photo-${report.id}'),
          api: widget.api,
          report: report.id,
        )
      else if (report.photo != null)
        ClipRRect(
          borderRadius: BorderRadius.circular(16),
          child: Image.network(
            report.photo!,
            semanticLabel: 'Foto laporan SOS',
            height: 200,
            width: double.infinity,
            fit: BoxFit.cover,
            errorBuilder: (_, _, _) => const Text('Foto tidak tersedia'),
          ),
        ),
      _panel(
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              report.displayTitle,
              style: Theme.of(context).textTheme.titleLarge,
            ),
            if (report.title != null) Text('Kategori: ${report.type}'),
            Text('ID Laporan: #${report.id}'),
            Text('Waktu laporan: ${_time(report.createdAt)}'),
            if (report.manualLocation != null)
              Text('Lokasi kejadian: ${report.manualLocation}'),
            if (report.coordinates case (
              latitude: final lat,
              longitude: final lng,
            ))
              Text('Koordinat GPS: ${_coordinateText(lat, lng)}'),
            Text(
              'Status: ${sosStatusLabel(report.status)}',
              style: Theme.of(context).textTheme.titleMedium,
            ),
          ],
        ),
      ),
      _heading('Deskripsi Laporan'),
      _panel(SelectableText(report.description)),
    ],
  );

  Widget _heading(String label) => Padding(
    padding: const EdgeInsets.only(top: 20, bottom: 6),
    child: Text(label, style: Theme.of(context).textTheme.titleLarge),
  );

  Widget _panel(Widget child, {bool current = false}) => Card(
    margin: const EdgeInsets.symmetric(vertical: 6),
    color: current ? Theme.of(context).colorScheme.primaryContainer : null,
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: SizedBox(width: double.infinity, child: child),
    ),
  );

  Widget _formSection(String title, List<Widget> children) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      _heading(title),
      _panel(
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: children,
        ),
      ),
    ],
  );

  Widget _stage(
    String status,
    DateTime? at, {
    String? note,
    Widget? photo,
    bool current = false,
    bool received = false,
  }) => _panel(
    Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(switch (status) {
              'Selesai' => Icons.check_circle_outline,
              'Diproses' => Icons.build_circle_outlined,
              _ => Icons.schedule,
            }),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                '${sosStatusLabel(status)}${current ? ' · Status terkini' : ''}',
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        Text(at == null ? 'Waktu perubahan tidak tercatat.' : _time(at)),
        if (received) const Text('Laporan diterima oleh sistem.'),
        if (note != null && note.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: SelectableText(note),
          ),
        ?photo,
      ],
    ),
    current: current,
  );

  Widget _timeline(SosReport report) {
    final events = report.events ?? const <SosStatusEvent>[];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _heading('Status Laporan'),
        if (report.createdAt != null)
          _stage(
            'Pending',
            report.createdAt,
            received: true,
            current: events.isEmpty && report.status == 'Pending',
          ),
        for (final event in events)
          _stage(
            event.status,
            event.at,
            note: event.note,
            current: event == events.last && event.status == report.status,
            photo: event.hasEvidence
                ? _SosEvidencePhoto(
                    key: ValueKey(event.id),
                    api: widget.api,
                    report: report.id,
                    event: event.id,
                  )
                : null,
          ),
        if ((events.isEmpty &&
                (report.status != 'Pending' || report.createdAt == null)) ||
            (events.isNotEmpty && events.last.status != report.status))
          _stage(report.status, null, current: true),
      ],
    );
  }

  Widget _review(SosReport report) {
    final saved = _savedReview;
    final disabled = _busy || profileWait > 0 || _reviewNeedsRefresh;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _heading('Ulasan Laporan'),
        _panel(
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (saved != null) ...[
                Text(
                  '${saved.rating} dari 5 bintang',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                Wrap(
                  children: List.generate(
                    5,
                    (i) => Icon(
                      i < saved.rating ? Icons.star : Icons.star_border,
                      color: Theme.of(context).colorScheme.primary,
                    ),
                  ),
                ),
                if (saved.comment != null) SelectableText(saved.comment!),
              ] else if (report.status != 'Selesai')
                const Text('Ulasan dapat dikirim setelah laporan selesai.')
              else if (report.events == null)
                const Text('Ulasan belum didukung oleh server ini.')
              else ...[
                const Text(
                  'Pilih 1–5 bintang. Ulasan hanya dapat dikirim sekali.',
                ),
                Wrap(
                  children: List.generate(
                    5,
                    (i) => IconButton(
                      tooltip: '${i + 1} bintang',
                      isSelected: i < _rating,
                      icon: const Icon(Icons.star_border),
                      selectedIcon: const Icon(Icons.star),
                      onPressed: disabled
                          ? null
                          : () => setState(() => _rating = i + 1),
                    ),
                  ),
                ),
                TextField(
                  controller: _comment,
                  minLines: 2,
                  maxLines: 4,
                  maxLength: 2000,
                  enabled: !disabled,
                  decoration: const InputDecoration(
                    labelText: 'Komentar (opsional)',
                  ),
                ),
                if (_reviewNeedsRefresh)
                  const Text(
                    'Muat ulang detail untuk memeriksa apakah ulasan sudah tersimpan.',
                  ),
                FilledButton(
                  onPressed: disabled || _rating == 0 ? null : _submitReview,
                  child: const Text('Kirim ulasan'),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final form = widget.page == SosPage.form;
    return Scaffold(
      appBar: AppBar(
        title: Text(switch (widget.page) {
          SosPage.form => 'SOS Bahari',
          SosPage.history => 'Riwayat Saya',
          SosPage.detail => 'Detail SOS',
        }),
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640),
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                if (form) ...[
                  const Text(
                    'Fitur ini mengirim laporan kepada dinas. Tidak menjamin respons instan dan bukan pengganti layanan tanggap darurat.',
                  ),
                  OutlinedButton.icon(
                    onPressed: _busy ? null : () => _open(SosPage.history),
                    icon: const Icon(Icons.history),
                    label: const Text('Riwayat Saya'),
                  ),
                ],
                if (!form && _busy)
                  const Center(child: CircularProgressIndicator()),
                if (!form && _failure != null) ...[
                  Text(_failure!.message),
                  for (final key in const ['jenis_sos', 'deskripsi', 'foto'])
                    if (_failure!.fieldErrors.containsKey(key))
                      Text('$key: ${_failure!.fieldErrors[key]!.join(' ')}'),
                ],
                if (!form && profileWait > 0) Text(profileWaitMessage),
                if (form && !_sent)
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Card(
                        color: Theme.of(context).colorScheme.primaryContainer,
                        clipBehavior: Clip.antiAlias,
                        child: const ExpansionTile(
                          leading: Icon(Icons.lightbulb_outline),
                          title: Text('Petunjuk Pengisian'),
                          childrenPadding: EdgeInsets.fromLTRB(16, 0, 16, 16),
                          children: [
                            Text(
                              'Jelaskan apa yang terjadi, di mana, dan kapan. Jika menyertakan foto, gunakan foto asli yang jelas dan relevan.',
                            ),
                          ],
                        ),
                      ),
                      _formSection('Detail Laporan', [
                        TextField(
                          key: const Key('sos-title'),
                          controller: _title,
                          enabled: !_busy,
                          maxLength: 150,
                          decoration: InputDecoration(
                            labelText: 'Judul Laporan',
                            hintText: 'Ikan mati mendadak di tambak',
                            errorText: _failure?.fieldErrors['judul']?.join(
                              ' ',
                            ),
                            errorMaxLines: 3,
                          ),
                        ),
                        const SizedBox(height: 8),
                        DropdownButtonFormField<String>(
                          initialValue: _type,
                          isExpanded: true,
                          decoration: const InputDecoration(
                            labelText: 'Kategori',
                          ),
                          items: [
                            for (final type in sosTypes)
                              DropdownMenuItem(value: type, child: Text(type)),
                          ],
                          onChanged: _busy
                              ? null
                              : (value) => setState(() => _type = value!),
                        ),
                      ]),
                      _formSection('Lokasi Kejadian', [
                        SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          title: const Text('Gunakan GPS'),
                          value: _gps,
                          onChanged: _busy ? null : _useGps,
                        ),
                        if (_gpsPending) const LinearProgressIndicator(),
                        if (_gpsPending) const Text('Mengambil koordinat…'),
                        if (_gpsError != null) Text(_gpsError!),
                        if (_position case final position?)
                          Text(
                            'Koordinat GPS: ${_coordinateText(position.latitude, position.longitude)}',
                          ),
                        if (_addressStatus == _AddressStatus.searching ||
                            _addressStatus == _AddressStatus.unavailable)
                          Semantics(
                            liveRegion: true,
                            child: Text(
                              _addressStatus == _AddressStatus.searching
                                  ? 'Mencari alamat…'
                                  : 'Alamat tidak ditemukan. Anda bisa mengisi lokasi secara manual.',
                            ),
                          ),
                        const SizedBox(height: 8),
                        TextField(
                          key: const Key('sos-location'),
                          controller: _location,
                          enabled: !_busy,
                          minLines: 2,
                          maxLines: 4,
                          maxLength: sosLocationMaxLength,
                          onChanged: (_) {
                            _locationEdits++;
                            _automaticLocation = false;
                          },
                          decoration: InputDecoration(
                            labelText: 'Lokasi manual (opsional)',
                            hintText: 'Alamat atau penanda lokasi kejadian',
                            errorText: _failure?.fieldErrors['lokasi_manual']
                                ?.join(' '),
                            errorMaxLines: 3,
                          ),
                        ),
                        if (_addressStatus == _AddressStatus.estimated)
                          Semantics(
                            liveRegion: true,
                            child: const Text(
                              'Alamat dari GPS hanya perkiraan. Periksa dan koreksi bila perlu.',
                            ),
                          ),
                      ]),
                      _formSection('Bukti & Deskripsi', [
                        Text(
                          'Foto Bukti',
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        const SizedBox(height: 8),
                        if (_photo == null)
                          OutlinedButton(
                            onPressed: _busy ? null : _choosePhoto,
                            child: const Padding(
                              padding: EdgeInsets.symmetric(vertical: 20),
                              child: Column(
                                children: [
                                  Icon(Icons.add_a_photo_outlined),
                                  SizedBox(height: 6),
                                  Text(
                                    'Pilih foto',
                                    textAlign: TextAlign.center,
                                  ),
                                ],
                              ),
                            ),
                          ),
                        if (_photo != null) ...[
                          ClipRRect(
                            borderRadius: BorderRadius.circular(12),
                            child: Image.memory(
                              _photo!.bytes,
                              semanticLabel: 'Preview foto laporan SOS',
                              height: 160,
                              fit: BoxFit.contain,
                              errorBuilder: (_, _, _) =>
                                  const Text('Preview tidak tersedia'),
                            ),
                          ),
                          Wrap(
                            children: [
                              TextButton(
                                onPressed: _busy ? null : _choosePhoto,
                                child: const Text('Ganti foto'),
                              ),
                              TextButton(
                                onPressed: _busy
                                    ? null
                                    : () => setState(() {
                                        MemoryImage(_photo!.bytes).evict();
                                        _photo = null;
                                      }),
                                child: const Text('Hapus foto'),
                              ),
                            ],
                          ),
                        ],
                        const Text(
                          'Foto opsional: JPEG/PNG, maksimal 2048 KB.',
                        ),
                        const SizedBox(height: 16),
                        TextField(
                          key: const Key('sos-description'),
                          controller: _description,
                          enabled: !_busy,
                          minLines: 3,
                          maxLines: 8,
                          decoration: InputDecoration(
                            labelText: 'Detail Kejadian',
                            hintText:
                                'Jelaskan kronologi kejadian secara rinci',
                            helperText: 'Wajib, maksimal 5000 karakter',
                            helperMaxLines: 3,
                            errorText: _failure?.fieldErrors['deskripsi']?.join(
                              ' ',
                            ),
                            errorMaxLines: 4,
                          ),
                        ),
                      ]),
                      _formSection('Privasi', [
                        const ListTile(
                          contentPadding: EdgeInsets.zero,
                          leading: Icon(Icons.lock_outline),
                          title: Text(
                            'Laporan ini tidak ditampilkan ke publik.',
                          ),
                        ),
                      ]),
                      CheckboxListTile(
                        contentPadding: EdgeInsets.zero,
                        controlAffinity: ListTileControlAffinity.leading,
                        title: const Text(
                          'Saya menyatakan bahwa informasi yang saya kirim benar dan dapat dipertanggungjawabkan.',
                        ),
                        value: _declared,
                        onChanged: _busy
                            ? null
                            : (value) =>
                                  setState(() => _declared = value ?? false),
                      ),
                      if (_uncertain)
                        const Text(
                          'Hasil pengiriman belum diketahui. Periksa riwayat sebelum memilih kirim ulang. Laporan yang belum terlihat bukan jaminan pengiriman sebelumnya tidak diproses; mengirim ulang dapat membuat laporan ganda.',
                        ),
                      if (_busy) const LinearProgressIndicator(),
                      if (_failure != null) ...[
                        Text(_failure!.message),
                        for (final key in const [
                          'jenis_sos',
                          'deskripsi',
                          'foto',
                          'latitude',
                          'longitude',
                        ])
                          if (_failure!.fieldErrors.containsKey(key))
                            Text(
                              '$key: ${_failure!.fieldErrors[key]!.join(' ')}',
                            ),
                      ],
                      if (profileWait > 0) Text(profileWaitMessage),
                      FilledButton(
                        onPressed:
                            _busy ||
                                _gpsPending ||
                                !_declared ||
                                profileWait > 0 ||
                                (_uncertain && !_checked)
                            ? null
                            : _submit,
                        child: Text(
                          _uncertain
                              ? 'Kirim ulang dengan risiko duplikat'
                              : 'Kirim laporan',
                        ),
                      ),
                    ],
                  ),
                if (_sent) ...[
                  const Text('Laporan berhasil dikirim.'),
                  Text('ID Laporan: #${_detail!.id}'),
                  FilledButton(
                    onPressed: () => _open(SosPage.detail, _detail!.id),
                    child: const Text('Lihat detail status'),
                  ),
                ],
                if (!form) ...[
                  TextButton(
                    onPressed: _busy || profileWait > 0 ? null : _load,
                    child: const Text('Muat ulang'),
                  ),
                  if (widget.page == SosPage.history &&
                      !_busy &&
                      _failure == null &&
                      _history?.isEmpty == true)
                    const Text('Belum ada laporan.'),
                  if (widget.page == SosPage.history)
                    for (final report in _history ?? <SosReport>[])
                      Card(
                        child: ListTile(
                          title: Text(report.displayTitle),
                          subtitle: Text(
                            '${report.title == null ? '' : '${report.type}\n'}${_time(report.createdAt)}\nStatus: ${sosStatusLabel(report.status)}',
                          ),
                          trailing: const Icon(Icons.chevron_right),
                          onTap: () => _open(SosPage.detail, report.id),
                        ),
                      ),
                  if (widget.page == SosPage.detail && _detail != null) ...[
                    _report(_detail!),
                    _timeline(_detail!),
                    _review(_detail!),
                  ],
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _SosEvidencePhoto extends StatefulWidget {
  const _SosEvidencePhoto({
    super.key,
    required this.api,
    required this.report,
    this.event,
  });
  final ApiService api;
  final int report;
  final int? event;

  @override
  State<_SosEvidencePhoto> createState() => _SosEvidencePhotoState();
}

class _SosEvidencePhotoState extends State<_SosEvidencePhoto>
    with SessionOwnedState<_SosEvidencePhoto> {
  @override
  SessionService get stateSession => widget.api.session;
  MemoryImage? _photo;
  bool _loading = false;
  String? _error;
  DateTime? _retryAt;
  Timer? _retryTimer;

  Future<void> _load() async {
    if (!sessionActive ||
        _loading ||
        (_retryAt?.isAfter(DateTime.now()) ?? false)) {
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    final owner = await stateSession.snapshot();
    if (!sessionActive || !stateSession.owns(owner)) return;
    final event = widget.event;
    final result = event == null
        ? await widget.api.sosReportPhoto(widget.report, expectedSession: owner)
        : await widget.api.sosEvidence(
            widget.report,
            event,
            expectedSession: owner,
          );
    if (!sessionActive || !stateSession.owns(owner)) return;
    setState(() {
      _loading = false;
      final Uint8List? bytes = result.data;
      if (bytes != null) _photo = MemoryImage(bytes);
      if (result.failure != null) {
        _error = result.failure!.message;
        final wait = result.failure!.retryAfter;
        _retryAt = wait == null ? null : DateTime.now().add(wait);
        _retryTimer?.cancel();
        if (wait != null) {
          _retryTimer = Timer(wait, () => setState(() => _retryAt = null));
        }
      }
    });
  }

  @override
  void dispose() {
    _retryTimer?.cancel();
    _photo?.evict();
    _photo = null;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!sessionActive) return const SizedBox.shrink();
    if (_photo != null) {
      return Padding(
        padding: const EdgeInsets.only(top: 12),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: Image(
            image: _photo!,
            semanticLabel: widget.event == null
                ? 'Foto laporan SOS'
                : 'Foto tindak lanjut Dinas',
            width: double.infinity,
            fit: BoxFit.contain,
            errorBuilder: (_, _, _) =>
                const Text('Foto tidak dapat ditampilkan.'),
          ),
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (_error != null) Text(_error!),
        TextButton.icon(
          onPressed: _loading || _retryAt != null ? null : _load,
          icon: const Icon(Icons.photo_outlined),
          label: Text(
            _loading
                ? 'Memuat foto…'
                : widget.event == null
                ? 'Lihat foto laporan'
                : 'Lihat foto tindak lanjut',
          ),
        ),
      ],
    );
  }
}
