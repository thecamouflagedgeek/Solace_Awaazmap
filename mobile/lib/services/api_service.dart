import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

import '../config/api_config.dart';

class ApiException implements Exception {
  const ApiException(this.statusCode, {this.code});
  final int? statusCode;
  final String? code;
}

class ApiService {
  ApiService({
    Dio? client,
    this.accessToken,
    Duration receiveTimeout = const Duration(seconds: 5),
  }) : _client =
           client ??
           Dio(
             BaseOptions(
               baseUrl: ApiConfig.baseUrl,
               connectTimeout: const Duration(seconds: 5),
               receiveTimeout: receiveTimeout,
               contentType: Headers.jsonContentType,
               responseType: ResponseType.json,
             ),
           );

  final Dio _client;
  final Future<String?> Function()? accessToken;

  Future<T> request<T>(
    String method,
    String path, {
    Object? data,
    Map<String, dynamic>? query,
    Duration? connectTimeout,
    Duration? receiveTimeout,
  }) async {
    try {
      final token = await accessToken?.call();
      final response = await _client.request<T>(
        '${ApiConfig.apiPrefix}$path',
        data: data,
        queryParameters: query,
        options: Options(
          method: method,
          connectTimeout: connectTimeout,
          receiveTimeout: receiveTimeout,
          headers: {if (token != null) 'Authorization': 'Bearer $token'},
        ),
      );
      if (kDebugMode) debugPrint('API $method: ${response.statusCode}');
      final body = response.data;
      if (body == null) throw ApiException(response.statusCode);
      return body;
    } on DioException catch (error) {
      final status = error.response?.statusCode;
      if (kDebugMode) {
        debugPrint(
          'API $method $path failed: ${status ?? error.type.name} '
          '(${_client.options.baseUrl})',
        );
      }
      final detail = switch (error.response?.data) {
        {'detail': {'code': final String code}} => code,
        _ => null,
      };
      throw ApiException(
        status,
        code:
            detail ??
            switch (error.type) {
              DioExceptionType.connectionTimeout => 'connection_timeout',
              DioExceptionType.connectionError => 'connection_error',
              DioExceptionType.receiveTimeout => 'receive_timeout',
              _ => null,
            },
      );
    }
  }

  void close() => _client.close(force: true);

  Future<bool> healthy() async {
    final body = await request<Map<String, dynamic>>('GET', '/health');
    return body['status'] == 'ok' && body['service'] == 'awaazmap';
  }
}
