import 'dart:convert';
import 'dart:typed_data';
import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';
import '../models/sos_report.dart';
import 'api_result.dart';
import 'auth_service.dart';
import 'session_service.dart';

/// In-memory, signature-checked upload, following the existing profile upload.
class SosPhoto {
  SosPhoto._(this.bytes, this.filename);
  final Uint8List bytes;
  final String filename;

  static Future<SosPhoto> read(XFile file) async {
    if (await file.length() > 2048 * 1024) throw const FormatException();
    final bytes = await file.readAsBytes();
    final jpeg =
        bytes.length >= 3 &&
        bytes[0] == 255 &&
        bytes[1] == 216 &&
        bytes[2] == 255;
    final png =
        bytes.length >= 8 &&
        bytes.take(8).join(',') == '137,80,78,71,13,10,26,10';
    if (bytes.length > 2048 * 1024 || (!jpeg && !png)) {
      throw const FormatException();
    }
    return SosPhoto._(
      bytes.asUnmodifiableView(),
      png ? 'foto.png' : 'foto.jpg',
    );
  }
}

mixin SosApi on AuthService {
  Future<ApiResult<SosReview>> sendSosReview(
    int id, {
    required SessionSnapshot expectedSession,
    required int rating,
    required String comment,
  }) => _readSosData(
    'POST',
    'lapor-darurat/$id/ulasan',
    expectedSession,
    201,
    SosReview.parse,
    body: {'rating': rating, 'komentar': comment.trim()},
  );

  Future<ApiResult<Uint8List>> sosEvidence(
    int id,
    int event, {
    required SessionSnapshot expectedSession,
  }) => _sosPhotoAt(
    'lapor-darurat/$id/riwayat-status/$event/bukti',
    expectedSession,
  );

  Future<ApiResult<Uint8List>> sosReportPhoto(
    int id, {
    required SessionSnapshot expectedSession,
  }) => _sosPhotoAt('lapor-darurat/$id/foto', expectedSession);

  Future<ApiResult<Uint8List>> _sosPhotoAt(
    String path,
    SessionSnapshot expectedSession,
  ) => _readSosData('GET', path, expectedSession, 200, (raw) {
    if (raw is! Map ||
        !const ['image/jpeg', 'image/png'].contains(raw['mime']) ||
        raw['base64'] is! String ||
        (raw['base64'] as String).length > 2796204) {
      throw const FormatException();
    }
    final bytes = base64Decode(raw['base64'] as String);
    if (bytes.isEmpty || bytes.length > 2048 * 1024) {
      throw const FormatException();
    }
    return bytes;
  });

  Future<ApiResult<T>> _readSosData<T>(
    String method,
    String path,
    SessionSnapshot owner,
    int expectedStatus,
    T Function(Object?) parse, {
    Map<String, Object?>? body,
  }) async {
    final result = await authClient.request(
      method,
      path,
      body: body,
      expectedSession: owner,
    );
    if (!result.isSuccess) {
      return ApiResult.failure(result.failure!, statusCode: result.statusCode);
    }
    final payload = result.data;
    if (result.statusCode == expectedStatus &&
        payload is Map &&
        payload['success'] == true) {
      try {
        return ApiResult.success(
          data: parse(payload['data']),
          statusCode: expectedStatus,
        );
      } on FormatException {
        // Do not expose raw data or retry mutations.
      }
    }
    return ApiResult.failure(
      ApiFailure(
        kind: ApiErrorKind.invalidResponse,
        message: 'Respons tidak valid. Muat ulang detail laporan.',
      ),
      statusCode: result.statusCode,
    );
  }

  ApiResult<T> _invalidSos<T>([int? status]) => ApiResult.failure(
    ApiFailure(
      kind: ApiErrorKind.invalidResponse,
      message:
          'Respons laporan tidak valid. Periksa riwayat sebelum mengirim ulang.',
    ),
    statusCode: status,
  );

  Future<ApiResult<List<SosReport>>> sosHistory({
    required SessionSnapshot expectedSession,
  }) async {
    final result = await authClient.request(
      'GET',
      'lapor-darurat',
      expectedSession: expectedSession,
    );
    if (!result.isSuccess) {
      return ApiResult.failure(result.failure!, statusCode: result.statusCode);
    }
    final body = result.data;
    if (result.statusCode != 200 ||
        body is! Map ||
        body['success'] != true ||
        body['data'] is! List) {
      return _invalidSos(result.statusCode);
    }
    try {
      return ApiResult.success(
        data: List.unmodifiable((body['data'] as List).map(SosReport.parse)),
        statusCode: 200,
      );
    } on FormatException {
      return _invalidSos(result.statusCode);
    }
  }

  Future<ApiResult<SosReport>> sosDetail(
    int id, {
    required SessionSnapshot expectedSession,
  }) async {
    if (id <= 0) {
      return ApiResult.failure(
        ApiFailure(
          kind: ApiErrorKind.invalidRequest,
          message: 'Laporan tidak tersedia.',
        ),
      );
    }
    final result = await authClient.request(
      'GET',
      'lapor-darurat/$id',
      expectedSession: expectedSession,
    );
    final parsed = _report(result, 200);
    if (parsed.isSuccess && parsed.data!.id != id) return _invalidSos(200);
    return parsed;
  }

  Future<ApiResult<SosReport>> sendSos({
    required SessionSnapshot expectedSession,
    required String type,
    required String description,
    String? title,
    String? manualLocation,
    ({double latitude, double longitude})? coordinates,
    SosPhoto? photo,
  }) async {
    final errors = <String, List<String>>{
      if (!sosTypes.contains(type)) 'jenis_sos': ['Pilih jenis laporan.'],
      if (description.trim().isEmpty || description.runes.length > 5000)
        'deskripsi': ['Deskripsi wajib diisi, maksimal 5000 karakter.'],
    };
    if (errors.isNotEmpty) {
      return ApiResult.failure(
        ApiFailure(
          kind: ApiErrorKind.validation,
          message: 'Periksa data laporan.',
          fieldErrors: errors,
        ),
      );
    }
    final fields = {
      'jenis_sos': type,
      'deskripsi': description,
      if (title != null && title.trim().isNotEmpty) 'judul': title.trim(),
      if (manualLocation != null && manualLocation.trim().isNotEmpty)
        'lokasi_manual': manualLocation.trim(),
      if (coordinates != null)
        'latitude': coordinates.latitude.toStringAsFixed(6),
      if (coordinates != null)
        'longitude': coordinates.longitude.toStringAsFixed(6),
    };
    final result = photo == null
        ? await authClient.request(
            'POST',
            'lapor-darurat',
            body: fields,
            expectedSession: expectedSession,
          )
        : await authClient.multipart(
            'lapor-darurat',
            fields: fields,
            files: [
              http.MultipartFile.fromBytes(
                'foto',
                photo.bytes,
                filename: photo.filename,
              ),
            ],
            expectedSession: expectedSession,
          );
    return _report(result, 201);
  }

  ApiResult<SosReport> _report(ApiResult<Object?> result, int status) {
    if (!result.isSuccess) {
      return ApiResult.failure(result.failure!, statusCode: result.statusCode);
    }
    final body = result.data;
    if (result.statusCode != status ||
        body is! Map ||
        body['success'] != true) {
      return _invalidSos(result.statusCode);
    }
    try {
      return ApiResult.success(
        data: SosReport.parse(body['data']),
        statusCode: status,
      );
    } on FormatException {
      return _invalidSos(result.statusCode);
    }
  }
}
