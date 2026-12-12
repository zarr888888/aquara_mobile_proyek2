import 'package:flutter/foundation.dart' show kDebugMode;
import 'reference_data.dart';

const sosTypes = ['Wabah Penyakit', 'Pencemaran Limbah', 'Cuaca Ekstrem'];
const sosStatuses = ['Pending', 'Diproses', 'Selesai'];

String sosStatusLabel(String status) =>
    status == 'Pending' ? 'Menunggu' : status;

class SosStatusEvent {
  const SosStatusEvent(
    this.id,
    this.status,
    this.at,
    this.note,
    this.hasEvidence,
  );
  final int id;
  final String status;
  final DateTime at;
  final String? note;
  final bool hasEvidence;

  factory SosStatusEvent.parse(Object? raw) {
    if (raw is! Map ||
        raw['id'] is! int ||
        raw['id'] <= 0 ||
        !sosStatuses.contains(raw['status_laporan']) ||
        raw['has_evidence'] is! bool ||
        (raw['catatan'] != null && raw['catatan'] is! String)) {
      throw const FormatException();
    }
    return SosStatusEvent(
      raw['id'],
      raw['status_laporan'],
      _recordedTime(raw['changed_at']),
      raw['catatan'],
      raw['has_evidence'],
    );
  }
}

class SosReview {
  const SosReview(this.rating, this.comment, this.at);
  final int rating;
  final String? comment;
  final DateTime at;

  factory SosReview.parse(Object? raw) {
    if (raw is! Map ||
        raw['rating'] is! int ||
        raw['rating'] < 1 ||
        raw['rating'] > 5 ||
        (raw['komentar'] != null && raw['komentar'] is! String)) {
      throw const FormatException();
    }
    return SosReview(
      raw['rating'],
      raw['komentar'],
      _recordedTime(raw['created_at']),
    );
  }
}

DateTime _recordedTime(Object? raw) {
  final value = raw is String ? DateTime.tryParse(raw) : null;
  if (value == null || !value.isUtc) throw const FormatException();
  return value;
}

String? _sosPhoto(Object? value) {
  const demo =
      kDebugMode &&
      bool.fromEnvironment('SAMUDERA_SOS_DEMO') &&
      String.fromEnvironment('SAMUDERA_API_URL') ==
          'http://127.0.0.1:18746/api';
  const prefix = 'http://127.0.0.1:18746/demo-media/';
  if (demo && value is String && value.startsWith(prefix)) {
    final path = value.substring(prefix.length);
    // Check raw segments before URI normalization; no traversal, escapes,
    // query credentials, or alternate authority are accepted.
    final safe = path
        .split('/')
        .every(
          (s) =>
              s.isNotEmpty &&
              s != '.' &&
              s != '..' &&
              !s.contains(RegExp(r'[^A-Za-z0-9._-]')),
        );
    return safe ? value : null;
  }
  return referenceImage({'image': value});
}

class SosReport {
  const SosReport(
    this.id,
    this.type,
    this.description,
    this.status,
    this.photo,
    this.createdAt, {
    this.events,
    this.review,
    this.title,
    this.manualLocation,
    this.coordinates,
    this.hasPrivatePhoto = false,
  });
  final int id;
  final String type;
  final String description;
  final String status;
  final String? photo;
  final DateTime? createdAt;
  final List<SosStatusEvent>? events;
  final SosReview? review;
  final String? title;
  final String? manualLocation;
  final ({double latitude, double longitude})? coordinates;
  final bool hasPrivatePhoto;

  String get displayTitle => title ?? type;

  factory SosReport.parse(Object? raw) {
    if (raw is! Map ||
        raw['id'] is! int ||
        raw['id'] <= 0 ||
        raw['jenis_sos'] is! String ||
        raw['deskripsi'] is! String ||
        raw['status_laporan'] is! String) {
      throw const FormatException();
    }
    final status = raw['status_laporan'] as String;
    final events = raw['riwayat_status'];
    final lat = raw['latitude'];
    final lng = raw['longitude'];
    String? optionalText(Object? value) =>
        value is String && value.trim().isNotEmpty ? value.trim() : null;
    if (events != null && events is! List) throw const FormatException();
    return SosReport(
      raw['id'],
      raw['jenis_sos'],
      raw['deskripsi'],
      sosStatuses.contains(status) ? status : 'Status belum tersedia',
      _sosPhoto(raw['foto']),
      raw['created_at'] is String ? DateTime.tryParse(raw['created_at']) : null,
      events: events is List
          ? List.unmodifiable(events.map(SosStatusEvent.parse))
          : null,
      review: raw['ulasan'] == null ? null : SosReview.parse(raw['ulasan']),
      title: optionalText(raw['judul']),
      manualLocation: optionalText(raw['lokasi_manual']),
      coordinates:
          lat is num &&
              lng is num &&
              lat.isFinite &&
              lng.isFinite &&
              lat.abs() <= 90 &&
              lng.abs() <= 180
          ? (latitude: lat.toDouble(), longitude: lng.toDouble())
          : null,
      hasPrivatePhoto: raw['has_private_photo'] == true,
    );
  }
}
