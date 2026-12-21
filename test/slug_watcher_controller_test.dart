import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:slug_watcher/controllers/slug_watcher_controller.dart';
import 'package:slug_watcher/models/tracked_source.dart';
import 'package:slug_watcher/services/in_memory_source_repository.dart';
import 'package:slug_watcher/services/sync_config.dart';
import 'package:slug_watcher/services/sync_service.dart';

import 'test_helpers/fake_auth_service.dart';

class _ControlledSyncService implements SyncService {
  _ControlledSyncService({
    SyncProviderType provider = SyncProviderType.githubGist,
  }) : _provider = provider;

  SyncProviderType _provider;
  GitHubSyncMetadata _metadata = const GitHubSyncMetadata();
  int syncCalls = 0;
  Future<SyncOutcome> Function(List<TrackedSource> localRecords)? onSync;

  @override
  Future<SyncProviderType> getActiveProvider() async => _provider;

  @override
  Future<void> setActiveProvider(SyncProviderType provider) async {
    _provider = provider;
  }

  @override
  Future<SyncStatus> loadStatus() async {
    return SyncStatus(
      label: _provider == SyncProviderType.none ? 'Not configured' : 'Ready',
      lastSyncedAt: null,
      phase: _provider == SyncProviderType.none
          ? SyncPhase.unconfigured
          : SyncPhase.idle,
      provider: _provider,
    );
  }

  @override
  Future<SyncOutcome> syncNow(List<TrackedSource> localRecords) async {
    syncCalls += 1;
    if (onSync != null) {
      return onSync!(localRecords);
    }
    return SyncOutcome(
      status: SyncStatus(
        label: 'Synced',
        lastSyncedAt: DateTime.utc(2026, 12, 20),
        phase: SyncPhase.synced,
        provider: _provider,
      ),
      mergedRecords: localRecords,
      remoteRecords: localRecords,
    );
  }

  @override
  Future<GitHubSyncMetadata> connectGitHub({
    required String token,
    String? gistId,
  }) async {
    _provider = SyncProviderType.githubGist;
    _metadata = GitHubSyncMetadata(gistId: gistId ?? 'gist-1', username: 'me');
    return _metadata;
  }

  @override
  Future<void> disconnectGitHub() async {
    _provider = SyncProviderType.none;
    _metadata = const GitHubSyncMetadata();
  }

  @override
  Future<GitHubSyncMetadata> getGitHubMetadata() async => _metadata;
}

void main() {
  group('SlugWatcherController', () {
    test('loads sources sorted by last read date', () async {
      final SlugWatcherController controller = SlugWatcherController(
        repository: InMemorySourceRepository(
          initialSources: <TrackedSource>[
            TrackedSource(
              id: 'older',
              name: 'Older',
              url: 'https://example.com/older',
              currentChapter: '1',
              lastReadDate: DateTime(2026, 3, 1),
            ),
            TrackedSource(
              id: 'newer',
              name: 'Newer',
              url: 'https://example.com/newer',
              currentChapter: '5',
              lastReadDate: DateTime(2026, 3, 5),
            ),
          ],
        ),
        authService: FakeAuthService(),
        syncService: StubDriveSyncService(),
      );

      await controller.initialize();

      expect(
        controller.sources.map((TrackedSource source) => source.id),
        <String>['newer', 'older'],
      );
    });

    test('updating chapter refreshes the last read date', () async {
      final SlugWatcherController controller = SlugWatcherController(
        repository: InMemorySourceRepository(
          initialSources: <TrackedSource>[
            TrackedSource(
              id: 'source-1',
              name: 'Story',
              url: 'https://example.com/story',
              currentChapter: '5',
              lastReadDate: DateTime(2026, 3, 1),
            ),
          ],
        ),
        authService: FakeAuthService(),
        syncService: StubDriveSyncService(),
      );

      await controller.initialize();
      await controller.updateChapter('source-1', '6');

      expect(controller.sources.single.currentChapter, '6');
      expect(
        controller.sources.single.lastReadDate,
        DateTime(DateTime.now().year, DateTime.now().month, DateTime.now().day),
      );
      expect(controller.sources.single.updatedAt, isNotNull);
    });

    test('deletes sources via tombstones hidden from sources getter', () async {
      final InMemorySourceRepository repository = InMemorySourceRepository(
        initialSources: <TrackedSource>[
          TrackedSource(
            id: 'source-1',
            name: 'Story',
            url: 'https://example.com/story',
            currentChapter: '5',
            lastReadDate: DateTime(2026, 3, 1),
          ),
        ],
      );
      final SlugWatcherController controller = SlugWatcherController(
        repository: repository,
        authService: FakeAuthService(),
        syncService: StubDriveSyncService(),
      );

      await controller.initialize();
      await controller.deleteSource('source-1');

      expect(controller.sources, isEmpty);
      final List<TrackedSource> persisted = await repository.loadSources();
      expect(persisted.length, 1);
      expect(persisted.single.isDeleted, isTrue);
    });

    test('updates auth state when signing in and out', () async {
      final FakeAuthService authService = FakeAuthService();
      final SlugWatcherController controller = SlugWatcherController(
        repository: InMemorySourceRepository(),
        authService: authService,
        syncService: StubDriveSyncService(),
      );

      await controller.initialize();
      await controller.signInWithGoogle();

      expect(controller.authState?.isSignedIn, isTrue);
      expect(controller.authState?.label, 'Signed in as Reader');
      expect(authService.signInCallCount, 1);
      expect(controller.isAuthBusy, isFalse);

      await controller.signOutFromGoogle();

      expect(controller.authState?.isSignedIn, isFalse);
      expect(authService.signOutCallCount, 1);
      expect(controller.isAuthBusy, isFalse);
    });

    test('preserves edits made while sync is in flight and re-syncs', () async {
      final _ControlledSyncService syncService = _ControlledSyncService();
      final Completer<SyncOutcome> firstSyncCompleter =
          Completer<SyncOutcome>();
      final TrackedSource initial = TrackedSource(
        id: 's1',
        name: 'Story',
        url: 'https://example.com/story',
        currentChapter: '1',
        lastReadDate: DateTime(2026, 12, 1),
        updatedAt: DateTime.utc(2026, 12, 1),
      );

      syncService.onSync = (List<TrackedSource> localRecords) async {
        if (syncService.syncCalls == 1) {
          return firstSyncCompleter.future;
        }
        return SyncOutcome(
          status: SyncStatus(
            label: 'Synced',
            lastSyncedAt: DateTime.utc(2026, 12, 20, 12),
            phase: SyncPhase.synced,
            provider: SyncProviderType.githubGist,
          ),
          mergedRecords: localRecords,
          remoteRecords: localRecords,
        );
      };

      final SlugWatcherController controller = SlugWatcherController(
        repository: InMemorySourceRepository(initialSources: <TrackedSource>[
          initial,
        ]),
        authService: FakeAuthService(),
        syncService: syncService,
      );

      await controller.initialize();
      // First sync is triggered automatically by initialize(); edit while it's in flight.
      await controller.updateChapter('s1', '2');

      firstSyncCompleter.complete(
        SyncOutcome(
          status: SyncStatus(
            label: 'Synced',
            lastSyncedAt: DateTime.utc(2026, 12, 20, 11),
            phase: SyncPhase.synced,
            provider: SyncProviderType.githubGist,
          ),
          mergedRecords: <TrackedSource>[initial],
          remoteRecords: <TrackedSource>[initial],
        ),
      );

      await controller.syncNow();

      expect(controller.sources.single.currentChapter, '2');
      expect(syncService.syncCalls, greaterThanOrEqualTo(2));
    });

    test('exports and imports backup JSON safely', () async {
      final SlugWatcherController sourceController = SlugWatcherController(
        repository: InMemorySourceRepository(
          initialSources: <TrackedSource>[
            TrackedSource(
              id: 's1',
              name: 'Exported Story',
              url: 'https://example.com/exported',
              currentChapter: '99',
              lastReadDate: DateTime(2026, 12, 20),
              updatedAt: DateTime.utc(2026, 12, 20, 10),
            ),
          ],
        ),
        authService: FakeAuthService(),
        syncService: StubDriveSyncService(),
      );
      final SlugWatcherController targetController = SlugWatcherController(
        repository: InMemorySourceRepository(),
        authService: FakeAuthService(),
        syncService: StubDriveSyncService(),
      );

      await sourceController.initialize();
      await targetController.initialize();

      final String exported = sourceController.exportBackupJson();
      final int importedCount =
          await targetController.importBackupJson(exported);

      expect(importedCount, 1);
      expect(targetController.sources.single.name, 'Exported Story');
      expect(targetController.sources.single.currentChapter, '99');
    });
  });
}
