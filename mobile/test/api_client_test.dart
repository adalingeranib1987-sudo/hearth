import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:hearth/core/network/api_client.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  group('ApiClient', () {
    test('returns 503 BACKEND_UNCONFIGURED when baseUrl is empty', () async {
      final client = ApiClient(
        baseUrl: '',
        tokenProvider: () async => 'jwt',
      );

      await expectLater(
        () => client.postJson('/livekit-token', {'roomId': 'r1'}),
        throwsA(
          isA<HearthApiException>()
              .having((e) => e.statusCode, 'statusCode', 503)
              .having((e) => e.code, 'code', 'BACKEND_UNCONFIGURED'),
        ),
      );
    });

    test('returns 401 UNAUTHORIZED when token is absent and auth required', () async {
      final client = ApiClient(
        baseUrl: 'https://example.supabase.co/functions/v1',
        tokenProvider: () async => null,
      );

      await expectLater(
        () => client.postJson('/livekit-token', {'roomId': 'r1'}),
        throwsA(
          isA<HearthApiException>()
              .having((e) => e.statusCode, 'statusCode', 401)
              .having((e) => e.code, 'code', 'UNAUTHORIZED'),
        ),
      );
    });

    test('injects Bearer JWT and apikey header and parses JSON response', () async {
      http.Request? captured;
      final mockClient = MockClient((request) async {
        captured = request;
        return http.Response(
          jsonEncode({'ok': true, 'roomName': 'hearth-123'}),
          200,
          headers: {'content-type': 'application/json'},
        );
      });

      final client = ApiClient(
        baseUrl: 'https://example.supabase.co/functions/v1/',
        anonKey: 'anon_public',
        tokenProvider: () async => 'test_jwt_token',
        httpClient: mockClient,
      );

      final result = await client.postJson('/livekit-token', {'roomId': '123'});

      expect(result['ok'], isTrue);
      expect(result['roomName'], 'hearth-123');
      expect(
        captured?.url.toString(),
        'https://example.supabase.co/functions/v1/livekit-token',
      );
      expect(captured?.headers['Authorization'], 'Bearer test_jwt_token');
      expect(captured?.headers['apikey'], 'anon_public');
      expect(captured?.headers['Content-Type'], 'application/json');
    });

    test('parses structured 403 error envelope', () async {
      final mockClient = MockClient((_) async {
        return http.Response(
          jsonEncode({
            'error': {
              'code': 'NOT_COMMUNITY_MEMBER',
              'message': 'Active community membership is required.',
              'requestId': 'req_abc123',
            },
          }),
          403,
        );
      });

      final client = ApiClient(
        baseUrl: 'https://example.supabase.co/functions/v1',
        tokenProvider: () async => 'jwt',
        httpClient: mockClient,
      );

      await expectLater(
        () => client.postJson('/livekit-token', {'roomId': '123'}),
        throwsA(
          isA<HearthApiException>()
              .having((e) => e.statusCode, 'statusCode', 403)
              .having((e) => e.isForbidden, 'isForbidden', isTrue)
              .having((e) => e.code, 'code', 'NOT_COMMUNITY_MEMBER')
              .having((e) => e.requestId, 'requestId', 'req_abc123')
              .having(
                (e) => e.message,
                'message',
                'Active community membership is required.',
              ),
        ),
      );
    });

    test('parses 503 unconfigured LiveKit envelope cleanly', () async {
      final mockClient = MockClient((_) async {
        return http.Response(
          jsonEncode({
            'error': {
              'code': 'LIVEKIT_UNCONFIGURED',
              'message': 'LiveKit server credentials are missing.',
            },
          }),
          503,
        );
      });

      final client = ApiClient(
        baseUrl: 'https://example.supabase.co/functions/v1',
        tokenProvider: () async => 'jwt',
        httpClient: mockClient,
      );

      await expectLater(
        () => client.postJson('/livekit-token', {'roomId': '123'}),
        throwsA(
          isA<HearthApiException>()
              .having((e) => e.isServiceUnavailable, 'is503', isTrue)
              .having((e) => e.code, 'code', 'LIVEKIT_UNCONFIGURED'),
        ),
      );
    });
  });
}
