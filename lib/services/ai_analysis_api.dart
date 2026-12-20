import 'dart:math';
import 'dart:typed_data';
import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';
import 'analysis_history_page.dart';
import 'api_result.dart';
import 'auth_service.dart';
import 'session_service.dart';

const aiImageMaxBytes = 15360 * 1024;
const aiQueuedImageMaxBytes = 6 * 1024 * 1024;
const aiRequestTimeout = Duration(seconds: 180);

/// Only the structured presentation contract is retained, never raw_ai_response.
class AiAnalysis {
  const AiAnalysis(
    this.imagePath,
    this.disease,
    this.waterQuality,
    this.solution,
  );
  final String imagePath;
  final String disease;
  final String waterQuality;
  final String solution;

  factory AiAnalysis.parse(Object? value) {
    if (value is! Map) throw const FormatException();
    String text(String key) {
      final item = value[key];
      if (item is! String || item.trim().isEmpty) {
        throw const FormatException();
      }
      return item;
    }

    return AiAnalysis(
      value.containsKey('image_path') ? text('image_path') : '',
      text('disease_detected'),
      text('water_quality_status'),
      text('solution'),
    );
  }
}

const _submissions = 'ai-analysis-submissions';

String newAiRequestId() {
  final random = Random.secure();
  final bytes = List.generate(16, (_) => random.nextInt(256));
  bytes[6] = (bytes[6] & 15) | 64;
  bytes[8] = (bytes[8] & 63) | 128;
  final hex = bytes.map((i) => i.toRadixString(16).padLeft(2, '0')).join();
  return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-'
      '${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
}

enum AiSubmissionStatus { queued, processing, completed, failed, unavailable }

class AiSubmission {
  const AiSubmission(
    this.requestId,
    this.status,
    this.consultationId,
    this.createdAt,
  );
  final String requestId;
  final AiSubmissionStatus status;
  final int? consultationId;
  final DateTime createdAt;
  bool get pending =>
      status == AiSubmissionStatus.queued ||
      status == AiSubmissionStatus.processing;

  static final uuid = RegExp(r'^[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}$');

  factory AiSubmission.parse(Object? value) {
    if (value is! Map) throw const FormatException();
    final id = value['request_id'];
    final consultation = value['consultation_id'];
    final date = DateTime.tryParse('${value['created_at']}');
    final status = AiSubmissionStatus.values
        .where((s) => s.name == value['status'])
        .firstOrNull;
    if (id is! String ||
        !uuid.hasMatch(id) ||
        date == null ||
        status == null ||
        (status == AiSubmissionStatus.completed
            ? consultation is! int || consultation < 1
            : consultation != null)) {
      throw const FormatException();
    }
    return AiSubmission(id, status, consultation as int?, date);
  }
}

typedef AiSubmissionPage = AnalysisHistoryPage<AiSubmission>;

/// Picked files are read once into session-owned memory. No original is deleted.
class AiImage {
  AiImage._(this.bytes, this.filename);
  final Uint8List bytes;
  final String filename;

  static Future<ApiResult<AiImage>> read(
    XFile file, {
    int maxBytes = aiImageMaxBytes,
  }) async {
    try {
      if (await file.length() > maxBytes) throw const FormatException();
      final bytes = await file.readAsBytes();
      final name = file.name.toLowerCase();
      final jpeg =
          bytes.length >= 3 &&
          bytes[0] == 255 &&
          bytes[1] == 216 &&
          bytes[2] == 255;
      const pngHeader = [137, 80, 78, 71, 13, 10, 26, 10];
      final png =
          bytes.length >= 8 &&
          Iterable.generate(8).every((i) => bytes[i] == pngHeader[i]);
      if (bytes.isEmpty ||
          bytes.length > maxBytes ||
          !((jpeg && RegExp(r'\.jpe?g$').hasMatch(name)) ||
              (png && name.endsWith('.png')))) {
        throw const FormatException();
      }
      return ApiResult.success(
        data: AiImage._(
          Uint8List.fromList(bytes).asUnmodifiableView(),
          png ? 'image.png' : 'image.jpg',
        ),
        statusCode: 200,
      );
    } catch (_) {
      return ApiResult.failure(
        ApiFailure(
          kind: ApiErrorKind.validation,
          message:
              'Foto tidak dapat dibaca atau tidak valid. Gunakan JPEG/JPG/PNG maksimal ${maxBytes ~/ 1024} KB.',
        ),
      );
    }
  }
}

mixin AiAnalysisApi on AuthService {
  Future<ApiResult<AiSubmission>> submitAiImage(
    AiImage image,
    String id,
    SessionSnapshot owner,
  ) async => _parseSubmission(
    await authClient.multipart(
      _submissions,
      fields: {'request_id': id},
      expectedSession: owner,
      requestTimeout: const Duration(seconds: 90),
      files: [
        http.MultipartFile.fromBytes(
          'image',
          image.bytes,
          filename: image.filename,
        ),
      ],
    ),
    id,
  );

  Future<ApiResult<AiSubmission>> aiSubmission(
    String id,
    SessionSnapshot owner,
  ) async => _parseSubmission(
    await authClient.request(
      'GET',
      '$_submissions/$id',
      expectedSession: owner,
    ),
    id,
  );

  ApiResult<AiSubmission> _parseSubmission(
    ApiResult<Object?> response,
    String id,
  ) => _parse(response, (body) {
    final value = AiSubmission.parse(body['data']);
    if (value.requestId != id) throw const FormatException();
    return value;
  });

  Future<ApiResult<AiSubmissionPage>> aiSubmissions(
    SessionSnapshot owner,
    int page,
  ) async => _parse(
    await authClient.request(
      'GET',
      _submissions,
      query: {'page': '$page'},
      expectedSession: owner,
    ),
    (body) => parseAnalysisHistoryPage(body, AiSubmission.parse),
  );

  ApiResult<T> _parse<T>(ApiResult<Object?> response, T Function(Map) parse) {
    if (!response.isSuccess) {
      return ApiResult.failure(
        response.failure!,
        statusCode: response.statusCode,
      );
    }
    final body = response.data;
    try {
      if ((response.statusCode != 200 && response.statusCode != 202) ||
          body is! Map ||
          body['success'] != true) {
        throw const FormatException();
      }
      return ApiResult.success(
        data: parse(body),
        statusCode: response.statusCode,
      );
    } on FormatException {
      return ApiResult.failure(
        ApiFailure(
          kind: ApiErrorKind.invalidResponse,
          message: 'Respons analisis tidak valid.',
        ),
        statusCode: response.statusCode,
      );
    }
  }

  Future<ApiResult<AiAnalysis>> analyzeImage({
    required AiImage image,
    required SessionSnapshot expectedSession,
    Duration requestTimeout = aiRequestTimeout,
  }) async {
    if (!session.owns(expectedSession)) {
      return ApiResult.failure(
        ApiFailure(
          kind: expectedSession.isAuthenticated
              ? ApiErrorKind.staleSession
              : ApiErrorKind.unauthenticated,
          message: 'Silakan buka kembali analisis dari sesi aktif.',
        ),
      );
    }
    final result = await authClient.multipart(
      'ai-analyze',
      expectedSession: expectedSession,
      requestTimeout: requestTimeout,
      files: [
        http.MultipartFile.fromBytes(
          'image',
          image.bytes,
          filename: image.filename,
        ),
      ],
    );
    if (!result.isSuccess) {
      return ApiResult.failure(result.failure!, statusCode: result.statusCode);
    }
    try {
      final body = result.data;
      if (result.statusCode != 200 || body is! Map || body['success'] != true) {
        throw const FormatException();
      }
      if (body['data'] is! Map ||
          !(body['data'] as Map).containsKey('image_path')) {
        throw const FormatException();
      }
      return ApiResult.success(
        data: AiAnalysis.parse(body['data']),
        statusCode: 200,
      );
    } on FormatException {
      return ApiResult.failure(
        ApiFailure(
          kind: ApiErrorKind.invalidResponse,
          message:
              'Hasil analisis tidak valid. Tidak ada diagnosis yang dapat ditampilkan.',
        ),
        statusCode: result.statusCode,
      );
    }
  }
}
