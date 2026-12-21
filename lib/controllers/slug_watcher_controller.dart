import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:slug_watcher/models/sync_snapshot.dart';
import 'package:slug_watcher/models/tracked_source.dart';
import 'package:slug_watcher/services/auth_service.dart';
import 'package:slug_watcher/services/source_repository.dart';
import 'package:slug_watcher/services/sync_config.dart';
import 'package:slug_watcher/services/sync_merger.dart';
import 'package:slug_watcher/services/sync_service.dart';

class SlugWatcherController extends ChangeNotifier {
  SlugWatcherController({
    required SourceRepository repository,
    required AuthService authService,
    required SyncService syncService,
  })  : _repository = repository,
        _authService = authService,
        _syncService = syncService;

  final SourceRepository _repository;
  final AuthService _authService;
  final SyncService _syncService;
  final Random _random = Random.secure();

  final List<TrackedSource> _records = <TrackedSource>[];
  bool _isLoading = true;
  bool _isAuthBusy = false;
  bool _isSyncing = false;
  bool _syncRequestedWhileBusy = false;
  Future<void>? _activeSyncFuture;
  AuthState? _authState;
  SyncStatus? _syncStatus;
  SyncProviderType _activeSyncProvider = SyncProviderType.none;
  GitHubSyncMetadata _githubMetadata = const GitHubSyncMetadata();

  bool get isLoading => _isLoading;
  bool get isAuthBusy => _isAuthBusy;
  bool get isSyncing => _isSyncing;
  List<TrackedSource> get sources => List<TrackedSource>.unmodifiable(
        _sortSources(_records.where((TrackedSource s) => !s.isDeleted)),
      );
  AuthState? get authState => _authState;
  SyncStatus? get syncStatus => _syncStatus;
  SyncProviderType get activeSyncProvider => _activeSyncProvider;
  GitHubSyncMetadata get githubMetadata => _githubMetadata;

  Future<void> initialize() async {
    _isLoading = true;
    notifyListeners();

    final List<dynamic> results = await Future.wait<dynamic>(<Future<dynamic>>[
      _repository.loadSources(),
      _authService.loadState(),
      _syncService.loadStatus(),
      _syncService.getActiveProvider(),
      _syncService.getGitHubMetadata(),
    ]);

    _records
      ..clear()
      ..addAll(_sortSources(results[0] as List<TrackedSource>));
    _authState = results[1] as AuthState;
    _syncStatus = results[2] as SyncStatus;
    _activeSyncProvider = results[3] as SyncProviderType;
    _githubMetadata = results[4] as GitHubSyncMetadata;
    _isLoading = false;
    notifyListeners();

    if (_activeSyncProvider != SyncProviderType.none) {
      unawaited(syncNow());
    }
  }

  void onAppResumed() {
    if (_isLoading) {
      return;
    }
    unawaited(_syncIfConfigured());
  }

  Future<void> syncNow() {
    if (_activeSyncProvider == SyncProviderType.none) {
      return Future<void>.value();
    }
    if (_isSyncing) {
      _syncRequestedWhileBusy = true;
      return _activeSyncFuture ?? Future<void>.value();
    }

    final Future<void> future = _performSyncLoop();
    _activeSyncFuture = future;
    return future;
  }

  Future<void> signInWithGoogle() async {
    await _runAuthAction(_authService.signIn);
    if (_authState?.isSignedIn == true) {
      await _syncService.setActiveProvider(SyncProviderType.googleDrive);
      _activeSyncProvider = await _syncService.getActiveProvider();
      _syncStatus = await _syncService.loadStatus();
      notifyListeners();
      if (_activeSyncProvider == SyncProviderType.googleDrive) {
        unawaited(syncNow());
      }
    }
  }

  Future<void> signOutFromGoogle() async {
    await _runAuthAction(_authService.signOut);
    if (_activeSyncProvider == SyncProviderType.googleDrive) {
      await _syncService.setActiveProvider(SyncProviderType.none);
      _activeSyncProvider = await _syncService.getActiveProvider();
      _syncStatus = await _syncService.loadStatus();
      notifyListeners();
    }
  }

  Future<GitHubSyncMetadata> connectGitHubSync({
    required String token,
    String? gistId,
  }) async {
    final GitHubSyncMetadata metadata = await _syncService.connectGitHub(
      token: token,
      gistId: gistId,
    );
    _githubMetadata = metadata;
    _activeSyncProvider = await _syncService.getActiveProvider();
    _syncStatus = await _syncService.loadStatus();
    notifyListeners();

    await syncNow();
    return _githubMetadata;
  }

  Future<void> disconnectGitHubSync() async {
    await _syncService.disconnectGitHub();
    _githubMetadata = await _syncService.getGitHubMetadata();
    _activeSyncProvider = await _syncService.getActiveProvider();
    _syncStatus = await _syncService.loadStatus();
    notifyListeners();
  }

  Future<void> addSource({
    required String name,
    required String url,
    required String currentChapter,
    DateTime? lastReadDate,
  }) async {
    final DateTime nowUtc = DateTime.now().toUtc();
    _records.add(
      TrackedSource(
        id: _generateId(nowUtc),
        name: name.trim(),
        url: url.trim(),
        currentChapter: currentChapter.trim(),
        lastReadDate: _normalizeDate(lastReadDate ?? DateTime.now()),
        updatedAt: nowUtc,
      ),
    );
    await _persistRecords();
    unawaited(_syncIfConfigured());
  }

  Future<void> updateChapter(String id, String currentChapter) async {
    final DateTime nowUtc = DateTime.now().toUtc();
    final bool updated = await _replaceSource(
      id,
      (TrackedSource source) => source.copyWith(
        currentChapter: currentChapter.trim(),
        lastReadDate: _normalizeDate(DateTime.now()),
        updatedAt: nowUtc,
        clearDeletedAt: true,
      ),
    );
    if (updated) {
      unawaited(_syncIfConfigured());
    }
  }

  Future<void> updateUrl(String id, String url) async {
    final DateTime nowUtc = DateTime.now().toUtc();
    final bool updated = await _replaceSource(
      id,
      (TrackedSource source) => source.copyWith(
        url: url.trim(),
        updatedAt: nowUtc,
        clearDeletedAt: true,
      ),
    );
    if (updated) {
      unawaited(_syncIfConfigured());
    }
  }

  Future<void> updateLastReadDate(String id, DateTime date) async {
    final DateTime nowUtc = DateTime.now().toUtc();
    final bool updated = await _replaceSource(
      id,
      (TrackedSource source) => source.copyWith(
        lastReadDate: _normalizeDate(date),
        updatedAt: nowUtc,
        clearDeletedAt: true,
      ),
    );
    if (updated) {
      unawaited(_syncIfConfigured());
    }
  }

  Future<void> deleteSource(String id) async {
    final DateTime nowUtc = DateTime.now().toUtc();
    final bool updated = await _replaceSource(
      id,
      (TrackedSource source) => source.copyWith(
        updatedAt: nowUtc,
        deletedAt: nowUtc,
      ),
    );
    if (updated) {
      unawaited(_syncIfConfigured());
    }
  }

  String exportBackupJson() {
    return SyncSnapshot(
      updatedAt: DateTime.now().toUtc(),
      sources: _records,
    ).toEncodedJson(pretty: true);
  }

  Future<int> importBackupJson(String rawJson) async {
    final SyncSnapshot snapshot = SyncSnapshot.parseEncoded(rawJson);
    final SyncMergeResult mergeResult = SyncMerger.merge(
      _records,
      snapshot.sources,
      now: DateTime.now().toUtc(),
    );

    if (mergeResult.localChanged) {
      _records
        ..clear()
        ..addAll(mergeResult.merged);
      await _persistRecords();
    }

    unawaited(_syncIfConfigured());
    return snapshot.sources.where((TrackedSource s) => !s.isDeleted).length;
  }

  Future<void> _performSyncLoop() async {
    const int maxPasses = 3;
    _isSyncing = true;

    try {
      for (int pass = 0; pass < maxPasses; pass++) {
        if (_activeSyncProvider == SyncProviderType.none) {
          break;
        }
        _syncRequestedWhileBusy = false;

        _syncStatus = SyncStatus(
          label: 'Syncing...',
          lastSyncedAt: _syncStatus?.lastSyncedAt,
          phase: SyncPhase.syncing,
          provider: _activeSyncProvider,
          detail: _syncStatus?.detail,
        );
        notifyListeners();

        final List<TrackedSource> localSnapshot =
            List<TrackedSource>.from(_records);
        final SyncOutcome outcome = await _syncService.syncNow(localSnapshot);

        if (outcome.remoteRecords != null) {
          final SyncMergeResult reconcile = SyncMerger.merge(
            _records,
            outcome.remoteRecords!,
            now: DateTime.now().toUtc(),
          );
          if (reconcile.localChanged) {
            _records
              ..clear()
              ..addAll(reconcile.merged);
            await _persistRecords();
          }
          if (reconcile.remoteChanged) {
            _syncRequestedWhileBusy = true;
          }
          _githubMetadata = await _syncService.getGitHubMetadata();
        }

        _syncStatus = outcome.status;
        if (!_syncRequestedWhileBusy ||
            outcome.status.phase != SyncPhase.synced) {
          break;
        }
      }
    } finally {
      _isSyncing = false;
      _syncRequestedWhileBusy = false;
      _activeSyncFuture = null;
      notifyListeners();
    }
  }

  Future<void> _syncIfConfigured() {
    if (_activeSyncProvider == SyncProviderType.none) {
      return Future<void>.value();
    }
    return syncNow();
  }

  Future<void> _runAuthAction(Future<AuthState> Function() action) async {
    if (_isAuthBusy) {
      return;
    }

    _isAuthBusy = true;
    notifyListeners();

    try {
      _authState = await action();
    } finally {
      _isAuthBusy = false;
      notifyListeners();
    }
  }

  Future<bool> _replaceSource(
    String id,
    TrackedSource Function(TrackedSource source) transform,
  ) async {
    final int index = _records.indexWhere(
      (TrackedSource source) => source.id == id && !source.isDeleted,
    );
    if (index == -1) {
      return false;
    }

    _records[index] = transform(_records[index]);
    await _persistRecords();
    return true;
  }

  Future<void> _persistRecords() async {
    final List<TrackedSource> persisted = await _repository.saveSources(
      _sortSources(_records),
    );
    _records
      ..clear()
      ..addAll(persisted);
    notifyListeners();
  }

  List<TrackedSource> _sortSources(Iterable<TrackedSource> sources) {
    final List<TrackedSource> sorted = List<TrackedSource>.from(sources);
    sorted.sort((TrackedSource a, TrackedSource b) {
      final int byDate = b.lastReadDate.compareTo(a.lastReadDate);
      if (byDate != 0) {
        return byDate;
      }
      final int byName = a.name.toLowerCase().compareTo(b.name.toLowerCase());
      if (byName != 0) {
        return byName;
      }
      return a.id.compareTo(b.id);
    });
    return sorted;
  }

  String _generateId(DateTime nowUtc) {
    final StringBuffer buffer = StringBuffer()
      ..write(nowUtc.microsecondsSinceEpoch)
      ..write('-');
    for (int i = 0; i < 4; i++) {
      buffer.write(_random.nextInt(256).toRadixString(16).padLeft(2, '0'));
    }
    return buffer.toString();
  }

  DateTime _normalizeDate(DateTime date) {
    return DateTime(date.year, date.month, date.day);
  }
}
