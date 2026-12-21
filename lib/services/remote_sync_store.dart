import 'package:slug_watcher/models/sync_snapshot.dart';
import 'package:slug_watcher/services/sync_config.dart';

class RemoteSyncFetchResult {
  const RemoteSyncFetchResult({
    required this.snapshot,
    this.locationId,
  });

  final SyncSnapshot? snapshot;
  final String? locationId;
}

class RemoteSyncException implements Exception {
  const RemoteSyncException(
    this.userMessage, {
    this.isAuthError = false,
    this.isOffline = false,
  });

  final String userMessage;
  final bool isAuthError;
  final bool isOffline;

  @override
  String toString() => userMessage;
}

abstract class RemoteSyncStore {
  SyncProviderType get providerType;

  Future<bool> isConfigured();

  Future<RemoteSyncFetchResult> fetchSnapshot();

  Future<String> pushSnapshot(
    SyncSnapshot snapshot, {
    String? existingLocationId,
  });
}
