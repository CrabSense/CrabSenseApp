// 2026-12-01 10:18 (+07): gọi máy chủ cho việc kiểm tra hộp.
import 'package:dio/dio.dart';

import '../../../core/constants/api_constants.dart';
import '../../../core/errors/error_mapper.dart';
import '../../../core/network/api_client.dart';
import 'models/box_inspection.dart';

/// Lỗi đã có câu để hiện cho người dùng.
class BoxInspectionError implements Exception {
  const BoxInspectionError(this.message);

  final String message;

  @override
  String toString() => message;
}

class BoxInspectionApi {
  const BoxInspectionApi(this._api);

  final ApiClient _api;

  Future<List<BoxInspection>> list() => _guard(() async {
    final response = await _api.get<dynamic>(ApiConstants.boxInspections);
    return boxInspectionsFrom(response.data);
  });

  Future<void> accept(String id) => _guard(() async {
    await _api.put<dynamic>(ApiConstants.boxInspectionAccept(id));
  });

  Future<void> complete(String id, String resultNote) => _guard(() async {
    await _api.put<dynamic>(
      ApiConstants.boxInspectionComplete(id),
      data: {'resultNote': resultNote},
    );
  });

  /// Ưu tiên câu máy chủ trả về, không có thì dùng câu chung của ứng dụng.
  Future<T> _guard<T>(Future<T> Function() call) async {
    try {
      return await call();
    } on DioException catch (e, st) {
      final body = e.response?.data;
      final message = body is Map ? body['message']?.toString() ?? '' : '';
      throw BoxInspectionError(
        message.isNotEmpty
            ? message
            : ErrorMapper.mapExceptionToFailure(e, st).message,
      );
    } on FormatException catch (e) {
      throw BoxInspectionError(e.message);
    }
  }
}
