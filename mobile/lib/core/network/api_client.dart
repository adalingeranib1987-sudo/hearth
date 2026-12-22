import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

/// Structured API error envelope matching `docs/04-API-SPECIFICATION.md`.
class HearthApiException implements Exception {
  const HearthApiException({
    required this.statusCode,
    required this.code,
    required this.message,
    this.requestId,
  });

  final int statusCode;
  final String code;
  final String message;
  final String? requestId;

  bool get isUnauthorized => statusCode == 401;
  bool get isForbidden => statusCode == 403;
  bool get isRateLimited => statusCode == 429;
  bool get isServiceUnavailable => statusCode == 503;

  factory HearthApiException.fromResponse(int statusCode, String body) {
    try {
      final decoded = jsonDecode(body);
      if (decoded is Map<String, dynamic>) {
        final error = decoded['error'];
        if (error is Map<String, dynamic>) {
          return HearthApiException(
            statusCode: statusCode,
            code: (error['code'] as String?) ?? 'HTTP_$statusCode',
            message: (error['message'] as String?) ?? _fallbackMessage(statusCode),
            requestId: error['requestId'] as String?,
          );
        }
        if (decoded['message'] is String) {
          return HearthApiException(
            statusCode: statusCode,
            code: (decoded['code'] as String?) ?? 'HTTP_$statusCode',
            message: decoded['message'] as String,
          );
        }
      }
    } catch (_) {
      // Non-JSON response body; fall through to friendly default.
    }
    return HearthApiException(
      statusCode: statusCode,
      code: 'HTTP_$statusCode',
      message: _fallbackMessage(statusCode),
    );
  }

  static String _fallbackMessage(int statusCode) {
    return switch (statusCode) {
      400 => 'The request could not be processed. Please review your input.',
      401 => 'Your session has expired. Please sign in again.',
      403 => 'You do not have permission to perform this action.',
      404 => 'The requested resource could not be found.',
      409 => 'This action conflicts with the current state.',
      429 => 'Too many requests. Please wait a moment and try again.',
      503 => 'This service is currently unavailable or not configured yet.',
      _ => 'Something went wrong while contacting the server.',
    };
  }

  @override
  String toString() => 'HearthApiException($statusCode, $code): $message';
}

typedef AccessTokenProvider = Future<String?> Function();

/// Typed HTTP client for Hearth Edge Functions / API endpoints.
class ApiClient {
  ApiClient({
    required this.baseUrl,
    required this.tokenProvider,
    http.Client? httpClient,
    this.anonKey,
    this.timeout = const Duration(seconds: 20),
  }) : _http = httpClient ?? http.Client();

  final String baseUrl;
  final AccessTokenProvider tokenProvider;
  final String? anonKey;
  final Duration timeout;
  final http.Client _http;

  bool get isConfigured => baseUrl.trim().isNotEmpty;

  Future<Map<String, dynamic>> postJson(
    String path,
    Map<String, dynamic> payload, {
    bool requireAuth = true,
  }) async {
    if (!isConfigured) {
      throw const HearthApiException(
        statusCode: 503,
        code: 'BACKEND_UNCONFIGURED',
        message:
            'Backend API endpoint is not configured. Pass SUPABASE_URL and SUPABASE_ANON_KEY via --dart-define.',
      );
    }

    final normalizedBase =
        baseUrl.endsWith('/') ? baseUrl.substring(0, baseUrl.length - 1) : baseUrl;
    final normalizedPath = path.startsWith('/') ? path : '/$path';
    final uri = Uri.parse('$normalizedBase$normalizedPath');

    final headers = <String, String>{
      'Content-Type': 'application/json',
      'Accept': 'application/json',
    };
    if (anonKey != null && anonKey!.isNotEmpty) {
      headers['apikey'] = anonKey!;
    }
    if (requireAuth) {
      final token = await tokenProvider();
      if (token == null || token.isEmpty) {
        throw const HearthApiException(
          statusCode: 401,
          code: 'UNAUTHORIZED',
          message: 'Please sign in to continue.',
        );
      }
      headers['Authorization'] = 'Bearer $token';
    }

    try {
      final response = await _http
          .post(uri, headers: headers, body: jsonEncode(payload))
          .timeout(timeout);

      if (response.statusCode >= 200 && response.statusCode < 300) {
        if (response.body.trim().isEmpty) return <String, dynamic>{};
        final decoded = jsonDecode(response.body);
        if (decoded is Map<String, dynamic>) return decoded;
        return {'data': decoded};
      }

      throw HearthApiException.fromResponse(response.statusCode, response.body);
    } on HearthApiException {
      rethrow;
    } on TimeoutException {
      throw const HearthApiException(
        statusCode: 504,
        code: 'REQUEST_TIMEOUT',
        message: 'The server took too long to respond. Please try again.',
      );
    } on SocketException {
      throw const HearthApiException(
        statusCode: 503,
        code: 'NETWORK_UNAVAILABLE',
        message: 'Unable to reach Hearth right now. Check your connection.',
      );
    } on FormatException {
      throw const HearthApiException(
        statusCode: 502,
        code: 'INVALID_RESPONSE',
        message: 'Received an unexpected response from the server.',
      );
    }
  }
}
