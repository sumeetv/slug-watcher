import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:slug_watcher/models/sync_snapshot.dart';
import 'package:slug_watcher/models/tracked_source.dart';
import 'package:slug_watcher/services/auth_service.dart';
import 'package:slug_watcher/services/google_drive_sync_store.dart';
import 'package:slug_watcher/services/remote_sync_store.dart';

import 'test_helpers/fake_auth_service.dart';

void main() {
  SyncSnapshot sampleSnapshot() {
    return SyncSnapshot(
      updatedAt: DateTime.utc(2026, 12, 20, 12),
      sources: <TrackedSource>[
        TrackedSource(
          id: 'drive-1',
          name: 'Drive Story',
          url: 'https://example.com/drive',
          currentChapter: '8',
          lastReadDate: DateTime(2026, 12, 20),
          updatedAt: DateTime.utc(2026, 12, 20, 12),
        ),
      ],
    );
  }

  group('GoogleDriveSyncStore', () {
    test('returns null snapshot when appDataFolder has no sync file', () async {
      final FakeAuthService auth = FakeAuthService(
        initialState: const AuthState(isSignedIn: true, label: 'Signed in'),
      );
      final GoogleDriveSyncStore store = GoogleDriveSyncStore(
        authService: auth,
        httpClient: MockClient((http.Request request) async {
          expect(request.url.queryParameters['spaces'], 'appDataFolder');
          return http.Response('{"files":[]}', 200);
        }),
      );

      final RemoteSyncFetchResult result = await store.fetchSnapshot();
      expect(result.snapshot, isNull);
      expect(result.locationId, isNull);
    });

    test('downloads existing file via alt=media', () async {
      final FakeAuthService auth = FakeAuthService(
        initialState: const AuthState(isSignedIn: true, label: 'Signed in'),
      );
      final GoogleDriveSyncStore store = GoogleDriveSyncStore(
        authService: auth,
        httpClient: MockClient((http.Request request) async {
          if (request.url.path == '/drive/v3/files') {
            return http.Response(
              jsonEncode(<String, dynamic>{
                'files': <Map<String, dynamic>>[
                  <String, dynamic>{'id': 'file-123'},
                ],
              }),
              200,
            );
          }
          if (request.url.path == '/drive/v3/files/file-123' &&
              request.url.queryParameters['alt'] == 'media') {
            return http.Response(sampleSnapshot().toEncodedJson(), 200);
          }
          return http.Response('Not Found', 404);
        }),
      );

      final RemoteSyncFetchResult result = await store.fetchSnapshot();
      expect(result.locationId, 'file-123');
      expect(result.snapshot?.sources.single.id, 'drive-1');
    });

    test('creates multipart file on first push and patches on updates',
        () async {
      final FakeAuthService auth = FakeAuthService(
        initialState: const AuthState(isSignedIn: true, label: 'Signed in'),
      );
      String? capturedContentType;
      String? capturedBody;
      String? patchPath;

      final GoogleDriveSyncStore store = GoogleDriveSyncStore(
        authService: auth,
        httpClient: MockClient((http.Request request) async {
          if (request.method == 'POST' &&
              request.url.queryParameters['uploadType'] == 'multipart') {
            capturedContentType = request.headers['content-type'];
            capturedBody = request.body;
            return http.Response('{"id":"new-drive-file"}', 200);
          }
          if (request.method == 'PATCH' &&
              request.url.queryParameters['uploadType'] == 'media') {
            patchPath = request.url.path;
            return http.Response('{"id":"new-drive-file"}', 200);
          }
          return http.Response('Unexpected', 500);
        }),
      );

      final String createdId = await store.pushSnapshot(sampleSnapshot());
      expect(createdId, 'new-drive-file');
      expect(capturedContentType, contains('multipart/related'));
      expect(capturedBody, contains('"appDataFolder"'));
      expect(capturedBody, contains(GoogleDriveSyncStore.fileName));

      final String patchedId = await store.pushSnapshot(
        sampleSnapshot(),
        existingLocationId: createdId,
      );
      expect(patchedId, 'new-drive-file');
      expect(patchPath, '/upload/drive/v3/files/new-drive-file');
    });

    test('maps 403 insufficient scope to clear re-consent guidance', () async {
      final FakeAuthService auth = FakeAuthService(
        initialState: const AuthState(isSignedIn: true, label: 'Signed in'),
      );
      final GoogleDriveSyncStore store = GoogleDriveSyncStore(
        authService: auth,
        httpClient: MockClient((http.Request _) async {
          return http.Response(
            '{"error":{"message":"Request had insufficient authentication scopes."}}',
            403,
          );
        }),
      );

      await expectLater(
        store.fetchSnapshot(),
        throwsA(
          isA<RemoteSyncException>()
              .having((RemoteSyncException e) => e.isAuthError, 'isAuthError',
                  isTrue)
              .having(
                (RemoteSyncException e) => e.userMessage,
                'message',
                contains('Sign out and sign in again'),
              ),
        ),
      );
    });
  });
}
