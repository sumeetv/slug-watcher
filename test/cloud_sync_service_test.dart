import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:slug_watcher/controllers/slug_watcher_controller.dart';
import 'package:slug_watcher/models/tracked_source.dart';
import 'package:slug_watcher/services/github_gist_sync_store.dart';
import 'package:slug_watcher/services/google_drive_sync_store.dart';
import 'package:slug_watcher/services/in_memory_source_repository.dart';
import 'package:slug_watcher/services/sync_config.dart';
import 'package:slug_watcher/services/sync_service.dart';

import 'test_helpers/fake_auth_service.dart';

class _FakeGitHubCloud {
  String? gistId;
  String? content;
  int nextId = 1;

  http.Client createClient() {
    return MockClient((http.Request request) async {
      if (request.method == 'GET' && request.url.path == '/gists') {
        if (gistId == null) {
          return http.Response('[]', 200);
        }
        return http.Response(
          jsonEncode(<Map<String, dynamic>>[
            <String, dynamic>{
              'id': gistId,
              'owner': <String, dynamic>{'login': 'sumeetv'},
              'files': <String, dynamic>{
                GitHubGistSyncStore.fileName: <String, dynamic>{},
              },
            },
          ]),
          200,
        );
      }
      if (request.method == 'GET' && request.url.path == '/gists/$gistId') {
        return http.Response(
          jsonEncode(<String, dynamic>{
            'id': gistId,
            'owner': <String, dynamic>{'login': 'sumeetv'},
            'files': <String, dynamic>{
              GitHubGistSyncStore.fileName: <String, dynamic>{
                'content': content,
              },
            },
          }),
          200,
        );
      }
      if (request.method == 'POST' && request.url.path == '/gists') {
        final Map<String, dynamic> body =
            jsonDecode(request.body) as Map<String, dynamic>;
        gistId = 'gist-${nextId++}';
        final Map<String, dynamic> files =
            body['files'] as Map<String, dynamic>;
        content = (files[GitHubGistSyncStore.fileName]
            as Map<String, dynamic>)['content'] as String?;
        return http.Response(
          jsonEncode(<String, dynamic>{
            'id': gistId,
            'owner': <String, dynamic>{'login': 'sumeetv'},
          }),
          201,
        );
      }
      if (request.method == 'PATCH' && request.url.path == '/gists/$gistId') {
        final Map<String, dynamic> body =
            jsonDecode(request.body) as Map<String, dynamic>;
        final Map<String, dynamic> files =
            body['files'] as Map<String, dynamic>;
        content = (files[GitHubGistSyncStore.fileName]
            as Map<String, dynamic>)['content'] as String?;
        return http.Response(jsonEncode(<String, dynamic>{'id': gistId}), 200);
      }
      if (request.url.path == '/user') {
        return http.Response('{"login":"sumeetv"}', 200);
      }
      return http.Response('Not Found', 404);
    });
  }
}

void main() {
  SlugWatcherController buildDevice({
    required _FakeGitHubCloud cloud,
    List<TrackedSource>? initialSources,
  }) {
    final InMemorySyncConfigStore configStore = InMemorySyncConfigStore();
    final FakeAuthService authService = FakeAuthService();
    return SlugWatcherController(
      repository: InMemorySourceRepository(initialSources: initialSources),
      authService: authService,
      syncService: CloudSyncService(
        configStore: configStore,
        githubStore: GitHubGistSyncStore(
          configStore: configStore,
          httpClient: cloud.createClient(),
        ),
        googleDriveStore: GoogleDriveSyncStore(
          authService: authService,
          httpClient: cloud.createClient(),
        ),
      ),
    );
  }

  test('two-device simulation converges across upload, pull, edit, and delete',
      () async {
    final _FakeGitHubCloud cloud = _FakeGitHubCloud();

    final SlugWatcherController android = buildDevice(
      cloud: cloud,
      initialSources: <TrackedSource>[
        TrackedSource(
          id: 'legacy-android-1',
          name: 'Existing Story',
          url: 'https://example.com/existing',
          currentChapter: '42',
          lastReadDate: DateTime(2026, 3, 1),
        ),
      ],
    );
    final SlugWatcherController ipad = buildDevice(cloud: cloud);

    await android.initialize();
    await ipad.initialize();

    await android.connectGitHubSync(token: 'shared-token');
    expect(android.syncStatus?.phase, SyncPhase.synced);

    await ipad.connectGitHubSync(token: 'shared-token');
    expect(ipad.sources.map((TrackedSource s) => s.id), <String>[
      'legacy-android-1',
    ]);
    expect(ipad.sources.single.currentChapter, '42');

    // Update chapter on iPad and add a new story on Android before syncing.
    await ipad.updateChapter('legacy-android-1', '43');
    await android.addSource(
      name: 'Android New',
      url: 'https://example.com/new',
      currentChapter: '1',
    );
    await android.syncNow();
    await ipad.syncNow();
    await android.syncNow();

    expect(android.sources.length, 2);
    expect(ipad.sources.length, 2);
    expect(
      android.sources
          .firstWhere((TrackedSource s) => s.id == 'legacy-android-1')
          .currentChapter,
      '43',
    );
    expect(
      ipad.sources.any((TrackedSource s) => s.name == 'Android New'),
      isTrue,
    );

    // Delete on Android and confirm tombstone propagates to iPad.
    await android.deleteSource('legacy-android-1');
    await android.syncNow();
    await ipad.syncNow();

    expect(
      android.sources.any((TrackedSource s) => s.id == 'legacy-android-1'),
      isFalse,
    );
    expect(
      ipad.sources.any((TrackedSource s) => s.id == 'legacy-android-1'),
      isFalse,
    );
    expect(ipad.sources.single.name, 'Android New');
  });
}
