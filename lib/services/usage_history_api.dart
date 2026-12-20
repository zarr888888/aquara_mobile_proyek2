import 'dart:convert';
import 'dart:typed_data';

import 'analysis_history_page.dart';
import 'api_result.dart';
import 'auth_service.dart';
import 'session_service.dart';

enum UsageHistory {
  business('business-analysis-histories', 'Riwayat Analisa Usaha'),
  photo('ai-consultations', 'Riwayat Analisis Foto');

  const UsageHistory(this.path, this.title);
  final String path;
  final String title;
}

typedef HistoryItem = Map<String, dynamic>;
typedef HistoryPage = AnalysisHistoryPage<HistoryItem>;

mixin UsageHistoryApi on AuthService {
  Future<ApiResult<HistoryPage>> usageHistory(
    UsageHistory kind,
    SessionSnapshot owner,
    int page,
  ) => _historyRequest(
    'GET',
    kind.path,
    owner,
    query: {'page': '$page'},
    parse: (body) => parseAnalysisHistoryPage(body, _historyItem),
  );

  Future<ApiResult<HistoryItem>> usageDetail(
    UsageHistory kind,
    SessionSnapshot owner,
    int id,
  ) => _historyRequest(
    'GET',
    '${kind.path}/$id',
    owner,
    parse: (body) {
      final item = _historyItem(body['data']);
      if (item['id'] != id ||
          (kind == UsageHistory.business && item['snapshot'] is! Map)) {
        throw const FormatException();
      }
      return item;
    },
  );

  Future<ApiResult<HistoryItem>> saveBusinessHistory(
    SessionSnapshot owner,
    Map<String, Object?> payload,
  ) => _historyRequest(
    'POST',
    UsageHistory.business.path,
    owner,
    body: payload,
    parse: (body) => _historyItem(body['data']),
  );

  Future<ApiResult<Uint8List>> usagePhoto(
    SessionSnapshot owner,
    int id,
    bool thumbnail,
  ) => _historyRequest(
    'GET',
    '${UsageHistory.photo.path}/$id/photo',
    owner,
    query: {'thumbnail': thumbnail ? '1' : '0'},
    parse: (body) {
      final data = body['data'];
      if (data is! Map ||
          !['image/jpeg', 'image/png'].contains(data['mime']) ||
          data['base64'] is! String) {
        throw const FormatException();
      }
      return base64Decode(data['base64'] as String);
    },
  );

  HistoryItem _historyItem(Object? value) {
    if (value is! Map<String, dynamic> ||
        value['id'] is! int ||
        (value['id'] as int) < 1) {
      throw const FormatException();
    }
    return value;
  }

  Future<ApiResult<T>> _historyRequest<T>(
    String method,
    String path,
    SessionSnapshot owner, {
    Map<String, String>? query,
    Map<String, Object?>? body,
    required T Function(Map<String, dynamic>) parse,
  }) async {
    final result = await authClient.request(
      method,
      path,
      expectedSession: owner,
      query: query,
      body: body,
    );
    if (!result.isSuccess) {
      return ApiResult.failure(result.failure!, statusCode: result.statusCode);
    }
    try {
      final envelope = result.data;
      if (envelope is! Map<String, dynamic> || envelope['success'] != true) {
        throw const FormatException();
      }
      return ApiResult.success(
        data: parse(envelope),
        statusCode: result.statusCode,
      );
    } on FormatException {
      return ApiResult.failure(
        ApiFailure(
          kind: ApiErrorKind.invalidResponse,
          message: 'Respons riwayat tidak valid.',
        ),
      );
    }
  }
}
