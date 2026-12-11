import 'package:dio/dio.dart';

import 'models.dart';
import 'token_store.dart';

class ApiException implements Exception {
  const ApiException({required this.code, required this.message, this.statusCode});

  final String code;
  final String message;
  final int? statusCode;

  @override
  String toString() => 'ApiException($statusCode, $code): $message';
}

class ApiClient {
  ApiClient({required String baseUrl, required TokenStore store})
      : _store = store,
        dio = Dio(
          BaseOptions(
            baseUrl: baseUrl,
            connectTimeout: const Duration(seconds: 10),
            receiveTimeout: const Duration(seconds: 25),
            headers: {'Content-Type': 'application/json'},
          ),
        ) {
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) async {
          if (!options.path.contains('/auth/refresh')) {
            final tokens = await _store.read();
            if (tokens != null) {
              options.headers['Authorization'] = 'Bearer ${tokens.accessToken}';
            }
          }
          handler.next(options);
        },
        onError: (error, handler) async {
          final status = error.response?.statusCode;
          final isRefreshCall = error.requestOptions.path.contains('/auth/refresh');
          if (status != 401 || isRefreshCall || error.requestOptions.extra['retried'] == true) {
            handler.next(error);
            return;
          }
          final current = await _store.read();
          if (current == null) {
            handler.next(error);
            return;
          }
          final sent = error.requestOptions.headers['Authorization'] as String?;
          if (sent != 'Bearer ${current.accessToken}') {
            // 本次请求携带的是旧 token（已被其它请求刷新过）：直接重试，不再刷新。
            final options = error.requestOptions;
            options.extra['retried'] = true;
            options.headers['Authorization'] = 'Bearer ${current.accessToken}';
            try {
              final response = await dio.fetch<dynamic>(options);
              handler.resolve(response);
            } on DioException catch (retryError) {
              handler.next(retryError);
            }
            return;
          }
          final refreshed = await _refresh();
          if (!refreshed) {
            handler.next(error);
            return;
          }
          final options = error.requestOptions;
          options.extra['retried'] = true;
          final tokens = await _store.read();
          if (tokens != null) {
            options.headers['Authorization'] = 'Bearer ${tokens.accessToken}';
          }
          try {
            final response = await dio.fetch<dynamic>(options);
            handler.resolve(response);
          } on DioException catch (retryError) {
            handler.next(retryError);
          }
        },
      ),
    );
  }

  final Dio dio;
  final TokenStore _store;
  Future<bool>? _refreshing;

  Future<bool> _refresh() {
    return _refreshing ??= _doRefresh().whenComplete(() => _refreshing = null);
  }

  Future<bool> _doRefresh() async {
    final tokens = await _store.read();
    if (tokens == null) return false;
    try {
      // 复用同一个 Dio（共享 adapter/拦截器配置），而不是新建实例：
      // 这样测试里替换的 httpClientAdapter 也能拦截刷新请求。
      final response = await dio.post<Map<String, dynamic>>(
        '/api/v1/auth/refresh',
        data: {'refresh_token': tokens.refreshToken},
      );
      final data = response.data;
      if (data == null) {
        await _store.clear();
        return false;
      }
      await _store.save(AuthTokens.fromJson(data));
      return true;
    } on DioException catch (error) {
      final status = error.response?.statusCode;
      // 只有服务端明确拒绝（4xx）才清除本地登录态；网络抖动保留 token，稍后可重试。
      if (status != null && status >= 400 && status < 500) {
        await _store.clear();
      }
      return false;
    } catch (_) {
      await _store.clear();
      return false;
    }
  }

  Future<Map<String, dynamic>> get(String path, {Map<String, dynamic>? query}) async {
    try {
      final response = await dio.get<Map<String, dynamic>>(path, queryParameters: query);
      return response.data ?? <String, dynamic>{};
    } on DioException catch (error) {
      throw toApiException(error);
    }
  }

  Future<Map<String, dynamic>> post(String path, {Object? data}) async {
    try {
      final response = await dio.post<Map<String, dynamic>>(path, data: data);
      return response.data ?? <String, dynamic>{};
    } on DioException catch (error) {
      throw toApiException(error);
    }
  }

  Future<Map<String, dynamic>> put(String path, {Object? data}) async {
    try {
      final response = await dio.put<Map<String, dynamic>>(path, data: data);
      return response.data ?? <String, dynamic>{};
    } on DioException catch (error) {
      throw toApiException(error);
    }
  }

  Future<void> patch(
    String path, {
    Object? data,
    Map<String, String>? headers,
  }) async {
    try {
      await dio.patch<Map<String, dynamic>>(
        path,
        data: data,
        options: Options(headers: headers),
      );
    } on DioException catch (error) {
      throw toApiException(error);
    }
  }

  Future<void> delete(String path) async {
    try {
      await dio.delete<void>(path);
    } on DioException catch (error) {
      throw toApiException(error);
    }
  }
}

ApiException toApiException(Object error) {
  if (error is ApiException) return error;
  if (error is DioException) {
    final data = error.response?.data;
    if (data is Map<String, dynamic>) {
      return ApiException(
        code: data['code'] as String? ?? 'HTTP_ERROR',
        message: data['message'] as String? ?? '请求失败',
        statusCode: error.response?.statusCode,
      );
    }
    return ApiException(
      code: 'NETWORK_ERROR',
      message: error.message ?? '网络异常',
      statusCode: error.response?.statusCode,
    );
  }
  return ApiException(code: 'UNKNOWN', message: error.toString());
}
