import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:slug_watcher/models/sync_snapshot.dart';
import 'package:slug_watcher/models/tracked_source.dart';
import 'package:slug_watcher/services/github_gist_sync_store.dart';
import 'package:slug_watcher/services/remote_sync_store.dart';
import 'package:slug_watcher/services/sync_config.dart';

void main() {
  SyncSnapshot sampleSnapshot() {
    return SyncSnapshot(
      updatedAt: DateTime.utc(2026, 12, 20, 12),
      sources: <TrackedSource>[
        TrackedSource(
          id: 's1',
          name: 'Story One',
          url: 'https://example.com/1',
          currentChapter: '42',
          lastReadDate: DateTime(2026, 12, 20),
          updatedAt: DateTime.utc(2026, 12, 20, 12),
        ),
      ],
    );
  }

  group('GitHubGistSyncStore', () {
    test('connect validates minimal Gists-only PAT even when /user returns 403',
        () async {
      final InMemorySyncConfigStore configStore = InMemorySyncConfigStore();
      final MockClient client = MockClient((http.Request request) async {
        if (request.url.path == '/gists') {
          return http.Response(
            jsonEncode(<Map<String, dynamic>>[
              <String, dynamic>{
                'id': 'gist-existing',
                'owner': <String, dynamic>{'login': 'reader'},
                'files': <String, dynamic>{
                  GitHubGistSyncStore.fileName: <String, dynamic>{},
                },
              },
            ]),
            200,
          );
        }
        if (request.url.path == '/user') {
          return http.Response('{"message":"Forbidden"}', 403);
        }
        return http.Response('Not Found', 404);
      });

      final GitHubGistSyncStore store = GitHubGistSyncStore(
        configStore: configStore,
        httpClient: client,
      );

      final GitHubSyncMetadata metadata =
          await store.connect(token: 'github_pat_secret_123');

      expect(metadata.gistId, 'gist-existing');
      expect(metadata.username, 'reader');
      expect(await configStore.loadGitHubToken(), 'github_pat_secret_123');
    });

    test('pushSnapshot creates secret gist when none exists and patches later',
        () async {
      final InMemorySyncConfigStore configStore = InMemorySyncConfigStore(
        githubToken: 'token-abc',
      );
      String? lastMethod;
      bool? createdPublicFlag;

      final MockClient client = MockClient((http.Request request) async {
        lastMethod = request.method;
        if (request.method == 'POST' && request.url.path == '/gists') {
          final Map<String, dynamic> body =
              jsonDecode(request.body) as Map<String, dynamic>;
          createdPublicFlag = body['public'] as bool?;
          return http.Response(
            jsonEncode(<String, dynamic>{
              'id': 'created-gist-1',
              'owner': <String, dynamic>{'login': 'sumeetv'},
            }),
            201,
          );
        }
        if (request.method == 'PATCH' &&
            request.url.path == '/gists/created-gist-1') {
          return http.Response('{"id":"created-gist-1"}', 200);
        }
        return http.Response('Unexpected', 500);
      });

      final GitHubGistSyncStore store = GitHubGistSyncStore(
        configStore: configStore,
        httpClient: client,
      );

      final String createdId = await store.pushSnapshot(sampleSnapshot());
      expect(createdId, 'created-gist-1');
      expect(lastMethod, 'POST');
      expect(createdPublicFlag, isFalse);

      final String patchedId = await store.pushSnapshot(
        sampleSnapshot(),
        existingLocationId: createdId,
      );
      expect(patchedId, 'created-gist-1');
      expect(lastMethod, 'PATCH');
    });

    test('fetchSnapshot recovers via discovery when cached gist returns 404',
        () async {
      final InMemorySyncConfigStore configStore = InMemorySyncConfigStore(
        githubToken: 'token-abc',
        githubMetadata: const GitHubSyncMetadata(gistId: 'deleted-gist'),
      );

      final MockClient client = MockClient((http.Request request) async {
        if (request.url.path == '/gists/deleted-gist') {
          return http.Response('Not Found', 404);
        }
        if (request.url.path == '/gists') {
          return http.Response(
            jsonEncode(<Map<String, dynamic>>[
              <String, dynamic>{
                'id': 'recovered-gist',
                'owner': <String, dynamic>{'login': 'sumeetv'},
                'files': <String, dynamic>{
                  GitHubGistSyncStore.fileName: <String, dynamic>{},
                },
              },
            ]),
            200,
          );
        }
        if (request.url.path == '/gists/recovered-gist') {
          return http.Response(
            jsonEncode(<String, dynamic>{
              'id': 'recovered-gist',
              'owner': <String, dynamic>{'login': 'sumeetv'},
              'files': <String, dynamic>{
                GitHubGistSyncStore.fileName: <String, dynamic>{
                  'content': sampleSnapshot().toEncodedJson(),
                },
              },
            }),
            200,
          );
        }
        return http.Response('Not Found', 404);
      });

      final GitHubGistSyncStore store = GitHubGistSyncStore(
        configStore: configStore,
        httpClient: client,
      );

      final RemoteSyncFetchResult result = await store.fetchSnapshot();
      expect(result.locationId, 'recovered-gist');
      expect(result.snapshot?.sources.single.id, 's1');
      expect((await configStore.loadGitHubMetadata()).gistId, 'recovered-gist');
    });

    test('auth and offline errors never leak the token', () async {
      const String secretToken = 'github_pat_SUPER_SECRET_VALUE';
      final InMemorySyncConfigStore configStore = InMemorySyncConfigStore(
        githubToken: secretToken,
      );

      final GitHubGistSyncStore unauthorizedStore = GitHubGistSyncStore(
        configStore: configStore,
        httpClient: MockClient((http.Request _) async {
          return http.Response('Bad credentials $secretToken', 401);
        }),
      );

      await expectLater(
        unauthorizedStore.fetchSnapshot(),
        throwsA(
          isA<RemoteSyncException>()
              .having((RemoteSyncException e) => e.isAuthError, 'isAuthError',
                  isTrue)
              .having(
                (RemoteSyncException e) => e.userMessage.contains(secretToken),
                'leaksToken',
                isFalse,
              ),
        ),
      );

      final GitHubGistSyncStore offlineStore = GitHubGistSyncStore(
        configStore: configStore,
        httpClient: MockClient((http.Request _) async {
          throw http.ClientException('Connection refused $secretToken');
        }),
      );

      await expectLater(
        offlineStore.fetchSnapshot(),
        throwsA(
          isA<RemoteSyncException>()
              .having(
                  (RemoteSyncException e) => e.isOffline, 'isOffline', isTrue)
              .having(
                (RemoteSyncException e) => e.userMessage.contains(secretToken),
                'leaksToken',
                isFalse,
              ),
        ),
      );
    });
  });
}
