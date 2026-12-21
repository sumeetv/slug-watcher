import 'package:slug_watcher/models/sync_snapshot.dart';
import 'package:slug_watcher/models/tracked_source.dart';
import 'package:slug_watcher/services/github_gist_sync_store.dart';
import 'package:slug_watcher/services/remote_sync_store.dart';
import 'package:slug_watcher/services/sync_config.dart';
import 'package:slug_watcher/services/sync_merger.dart';

enum SyncPhase {
  idle,
  unconfigured,
  syncing,
  synced,
  offline,
  error,
}

class SyncStatus {
  const SyncStatus({
    required this.label,
    required this.lastSyncedAt,
    this.phase = SyncPhase.idle,
    this.provider = SyncProviderType.none,
    this.detail,
    this.hasPendingChanges = false,
  });

  final String label;
  final DateTime? lastSyncedAt;
  final SyncPhase phase;
  final SyncProviderType provider;
  final String? detail;
  final bool hasPendingChanges;
}

class SyncOutcome {
  SyncOutcome({
    required this.status,
    List<TrackedSource>? mergedRecords,
    List<TrackedSource>? remoteRecords,
    this.localChanged = false,
    this.remoteChanged = false,
  })  : mergedRecords = mergedRecords == null
            ? null
            : List<TrackedSource>.unmodifiable(mergedRecords),
        remoteRecords = remoteRecords == null
            ? null
            : List<TrackedSource>.unmodifiable(remoteRecords);

  final SyncStatus status;
  final List<TrackedSource>? mergedRecords;
  final List<TrackedSource>? remoteRecords;
  final bool localChanged;
  final bool remoteChanged;
}

abstract class SyncService {
  Future<SyncProviderType> getActiveProvider();
  Future<void> setActiveProvider(SyncProviderType provider);
  Future<SyncStatus> loadStatus();
  Future<SyncOutcome> syncNow(List<TrackedSource> localRecords);
  Future<GitHubSyncMetadata> connectGitHub({
    required String token,
    String? gistId,
  });
  Future<void> disconnectGitHub();
  Future<GitHubSyncMetadata> getGitHubMetadata();
}

class CloudSyncService implements SyncService {
  CloudSyncService({
    required SyncConfigStore configStore,
    required GitHubGistSyncStore githubStore,
    required RemoteSyncStore googleDriveStore,
    DateTime Function()? clock,
  })  : _configStore = configStore,
        _githubStore = githubStore,
        _googleDriveStore = googleDriveStore,
        _clock = clock ?? DateTime.now;

  final SyncConfigStore _configStore;
  final GitHubGistSyncStore _githubStore;
  final RemoteSyncStore _googleDriveStore;
  final DateTime Function() _clock;

  @override
  Future<SyncProviderType> getActiveProvider() {
    return _configStore.loadActiveProvider();
  }

  @override
  Future<void> setActiveProvider(SyncProviderType provider) async {
    await _configStore.saveActiveProvider(provider);
    if (provider == SyncProviderType.none) {
      await _configStore.saveLastSyncedAt(null);
    }
  }

  @override
  Future<SyncStatus> loadStatus() async {
    final SyncProviderType provider = await _configStore.loadActiveProvider();
    final DateTime? lastSyncedAt = await _configStore.loadLastSyncedAt();

    switch (provider) {
      case SyncProviderType.none:
        return const SyncStatus(
          label: 'Multi-device sync not set up',
          lastSyncedAt: null,
          phase: SyncPhase.unconfigured,
          provider: SyncProviderType.none,
          detail: 'Connect GitHub Gist or Google Drive to sync across devices.',
        );
      case SyncProviderType.githubGist:
        final bool configured = await _githubStore.isConfigured();
        final GitHubSyncMetadata metadata =
            await _configStore.loadGitHubMetadata();
        if (!configured) {
          return const SyncStatus(
            label: 'GitHub token missing',
            lastSyncedAt: null,
            phase: SyncPhase.unconfigured,
            provider: SyncProviderType.githubGist,
            detail: 'Reconnect GitHub Gist to resume syncing.',
          );
        }
        return SyncStatus(
          label: lastSyncedAt == null
              ? 'GitHub Gist ready'
              : 'Synced via GitHub Gist',
          lastSyncedAt: lastSyncedAt,
          phase: lastSyncedAt == null ? SyncPhase.idle : SyncPhase.synced,
          provider: SyncProviderType.githubGist,
          detail: _formatGitHubDetail(metadata),
        );
      case SyncProviderType.googleDrive:
        return SyncStatus(
          label: lastSyncedAt == null
              ? 'Google Drive ready'
              : 'Synced via Google Drive',
          lastSyncedAt: lastSyncedAt,
          phase: lastSyncedAt == null ? SyncPhase.idle : SyncPhase.synced,
          provider: SyncProviderType.googleDrive,
          detail: 'Using private appDataFolder backup.',
        );
    }
  }

  @override
  Future<SyncOutcome> syncNow(List<TrackedSource> localRecords) async {
    final SyncProviderType provider = await _configStore.loadActiveProvider();
    final DateTime? previousSync = await _configStore.loadLastSyncedAt();
    final RemoteSyncStore? store = _storeFor(provider);

    if (store == null) {
      return SyncOutcome(
        status: const SyncStatus(
          label: 'Multi-device sync not set up',
          lastSyncedAt: null,
          phase: SyncPhase.unconfigured,
          provider: SyncProviderType.none,
          detail: 'Connect GitHub Gist or Google Drive to sync across devices.',
        ),
      );
    }

    final DateTime now = _clock().toUtc();
    try {
      final RemoteSyncFetchResult fetched = await store.fetchSnapshot();
      final List<TrackedSource> remoteSources =
          fetched.snapshot?.sources ?? const <TrackedSource>[];

      final SyncMergeResult mergeResult = SyncMerger.merge(
        localRecords,
        remoteSources,
        now: now,
      );

      final bool shouldPush =
          fetched.snapshot == null || mergeResult.remoteChanged;
      if (shouldPush) {
        await store.pushSnapshot(
          SyncSnapshot(
            updatedAt: now,
            sources: mergeResult.merged,
          ),
          existingLocationId: fetched.locationId,
        );
      }

      await _configStore.saveLastSyncedAt(now);
      final String detail = provider == SyncProviderType.githubGist
          ? _formatGitHubDetail(await _configStore.loadGitHubMetadata())
          : 'Using private appDataFolder backup.';

      return SyncOutcome(
        status: SyncStatus(
          label: provider == SyncProviderType.githubGist
              ? 'Synced via GitHub Gist'
              : 'Synced via Google Drive',
          lastSyncedAt: now,
          phase: SyncPhase.synced,
          provider: provider,
          detail: detail,
        ),
        mergedRecords: mergeResult.merged,
        remoteRecords: mergeResult.merged,
        localChanged: mergeResult.localChanged,
        remoteChanged: mergeResult.remoteChanged,
      );
    } on RemoteSyncException catch (error) {
      return SyncOutcome(
        status: SyncStatus(
          label: error.isOffline
              ? 'Offline — changes saved locally'
              : 'Sync error',
          lastSyncedAt: previousSync,
          phase: error.isOffline ? SyncPhase.offline : SyncPhase.error,
          provider: provider,
          detail: error.userMessage,
          hasPendingChanges: true,
        ),
      );
    } catch (_) {
      return SyncOutcome(
        status: SyncStatus(
          label: 'Sync error',
          lastSyncedAt: previousSync,
          phase: SyncPhase.error,
          provider: provider,
          detail: 'Unable to sync right now. Changes remain saved locally.',
          hasPendingChanges: true,
        ),
      );
    }
  }

  @override
  Future<GitHubSyncMetadata> connectGitHub({
    required String token,
    String? gistId,
  }) async {
    final GitHubSyncMetadata metadata = await _githubStore.connect(
      token: token,
      preferredGistId: gistId,
    );
    await _configStore.saveActiveProvider(SyncProviderType.githubGist);
    await _configStore.saveLastSyncedAt(null);
    return metadata;
  }

  @override
  Future<void> disconnectGitHub() async {
    await _githubStore.disconnect();
    final SyncProviderType active = await _configStore.loadActiveProvider();
    if (active == SyncProviderType.githubGist) {
      await _configStore.saveActiveProvider(SyncProviderType.none);
      await _configStore.saveLastSyncedAt(null);
    }
  }

  @override
  Future<GitHubSyncMetadata> getGitHubMetadata() {
    return _configStore.loadGitHubMetadata();
  }

  RemoteSyncStore? _storeFor(SyncProviderType provider) {
    switch (provider) {
      case SyncProviderType.none:
        return null;
      case SyncProviderType.githubGist:
        return _githubStore;
      case SyncProviderType.googleDrive:
        return _googleDriveStore;
    }
  }

  String _formatGitHubDetail(GitHubSyncMetadata metadata) {
    final List<String> parts = <String>[];
    if (metadata.username != null) {
      parts.add('@${metadata.username}');
    }
    if (metadata.gistId != null) {
      final String id = metadata.gistId!;
      final String shortId = id.length > 8 ? '${id.substring(0, 8)}...' : id;
      parts.add('Gist $shortId');
    } else {
      parts.add('Secret gist will be created on first sync');
    }
    return parts.join(' • ');
  }
}

class StubDriveSyncService implements SyncService {
  @override
  Future<SyncProviderType> getActiveProvider() async => SyncProviderType.none;

  @override
  Future<void> setActiveProvider(SyncProviderType provider) async {}

  @override
  Future<SyncStatus> loadStatus() async {
    return const SyncStatus(
      label: 'Google Drive appDataFolder backup pending setup',
      lastSyncedAt: null,
      phase: SyncPhase.unconfigured,
      provider: SyncProviderType.none,
    );
  }

  @override
  Future<SyncOutcome> syncNow(List<TrackedSource> localRecords) async {
    return SyncOutcome(status: await loadStatus());
  }

  @override
  Future<GitHubSyncMetadata> connectGitHub({
    required String token,
    String? gistId,
  }) async {
    throw const RemoteSyncException('GitHub sync is not enabled.');
  }

  @override
  Future<void> disconnectGitHub() async {}

  @override
  Future<GitHubSyncMetadata> getGitHubMetadata() async {
    return const GitHubSyncMetadata();
  }
}
