import 'package:shared_preferences/shared_preferences.dart';
import 'package:slug_watcher/services/secret_storage.dart';

enum SyncProviderType {
  none,
  githubGist,
  googleDrive,
}

class GitHubSyncMetadata {
  const GitHubSyncMetadata({
    this.gistId,
    this.username,
  });

  final String? gistId;
  final String? username;
}

abstract class SyncConfigStore {
  Future<SyncProviderType> loadActiveProvider();
  Future<void> saveActiveProvider(SyncProviderType provider);

  Future<DateTime?> loadLastSyncedAt();
  Future<void> saveLastSyncedAt(DateTime? timestamp);

  Future<String?> loadGitHubToken();
  Future<void> saveGitHubToken(String token);
  Future<void> clearGitHubToken();

  Future<GitHubSyncMetadata> loadGitHubMetadata();
  Future<void> saveGitHubMetadata(GitHubSyncMetadata metadata);
  Future<void> clearGitHubMetadata();
}

class SharedPreferencesSyncConfigStore implements SyncConfigStore {
  SharedPreferencesSyncConfigStore._(this._preferences, this._secretStorage);

  static const String _providerKey = 'sync_provider';
  static const String _lastSyncedAtKey = 'sync_last_synced_at';
  static const String _githubGistIdKey = 'sync_github_gist_id';
  static const String _githubUsernameKey = 'sync_github_username';
  static const String _githubTokenKey = 'github_sync_token';

  final SharedPreferences _preferences;
  final SecretStorage _secretStorage;

  static Future<SharedPreferencesSyncConfigStore> create({
    required SecretStorage secretStorage,
  }) async {
    return SharedPreferencesSyncConfigStore._(
      await SharedPreferences.getInstance(),
      secretStorage,
    );
  }

  @override
  Future<SyncProviderType> loadActiveProvider() async {
    final String? raw = _preferences.getString(_providerKey);
    switch (raw) {
      case 'githubGist':
        return SyncProviderType.githubGist;
      case 'googleDrive':
        return SyncProviderType.googleDrive;
      default:
        return SyncProviderType.none;
    }
  }

  @override
  Future<void> saveActiveProvider(SyncProviderType provider) async {
    await _preferences.setString(_providerKey, provider.name);
  }

  @override
  Future<DateTime?> loadLastSyncedAt() async {
    final String? raw = _preferences.getString(_lastSyncedAtKey);
    if (raw == null || raw.isEmpty) {
      return null;
    }
    return DateTime.tryParse(raw)?.toUtc();
  }

  @override
  Future<void> saveLastSyncedAt(DateTime? timestamp) async {
    if (timestamp == null) {
      await _preferences.remove(_lastSyncedAtKey);
      return;
    }
    await _preferences.setString(
      _lastSyncedAtKey,
      timestamp.toUtc().toIso8601String(),
    );
  }

  @override
  Future<String?> loadGitHubToken() => _secretStorage.read(_githubTokenKey);

  @override
  Future<void> saveGitHubToken(String token) =>
      _secretStorage.write(_githubTokenKey, token.trim());

  @override
  Future<void> clearGitHubToken() => _secretStorage.delete(_githubTokenKey);

  @override
  Future<GitHubSyncMetadata> loadGitHubMetadata() async {
    return GitHubSyncMetadata(
      gistId: _normalizeOptional(_preferences.getString(_githubGistIdKey)),
      username: _normalizeOptional(_preferences.getString(_githubUsernameKey)),
    );
  }

  @override
  Future<void> saveGitHubMetadata(GitHubSyncMetadata metadata) async {
    final String? gistId = _normalizeOptional(metadata.gistId);
    final String? username = _normalizeOptional(metadata.username);

    if (gistId == null) {
      await _preferences.remove(_githubGistIdKey);
    } else {
      await _preferences.setString(_githubGistIdKey, gistId);
    }

    if (username == null) {
      await _preferences.remove(_githubUsernameKey);
    } else {
      await _preferences.setString(_githubUsernameKey, username);
    }
  }

  @override
  Future<void> clearGitHubMetadata() async {
    await _preferences.remove(_githubGistIdKey);
    await _preferences.remove(_githubUsernameKey);
  }

  String? _normalizeOptional(String? value) {
    final String trimmed = value?.trim() ?? '';
    return trimmed.isEmpty ? null : trimmed;
  }
}

class InMemorySyncConfigStore implements SyncConfigStore {
  InMemorySyncConfigStore({
    SyncProviderType activeProvider = SyncProviderType.none,
    DateTime? lastSyncedAt,
    String? githubToken,
    GitHubSyncMetadata githubMetadata = const GitHubSyncMetadata(),
  })  : _activeProvider = activeProvider,
        _lastSyncedAt = lastSyncedAt?.toUtc(),
        _githubToken = githubToken,
        _githubMetadata = githubMetadata;

  SyncProviderType _activeProvider;
  DateTime? _lastSyncedAt;
  String? _githubToken;
  GitHubSyncMetadata _githubMetadata;

  @override
  Future<SyncProviderType> loadActiveProvider() async => _activeProvider;

  @override
  Future<void> saveActiveProvider(SyncProviderType provider) async {
    _activeProvider = provider;
  }

  @override
  Future<DateTime?> loadLastSyncedAt() async => _lastSyncedAt;

  @override
  Future<void> saveLastSyncedAt(DateTime? timestamp) async {
    _lastSyncedAt = timestamp?.toUtc();
  }

  @override
  Future<String?> loadGitHubToken() async => _githubToken;

  @override
  Future<void> saveGitHubToken(String token) async {
    _githubToken = token.trim();
  }

  @override
  Future<void> clearGitHubToken() async {
    _githubToken = null;
  }

  @override
  Future<GitHubSyncMetadata> loadGitHubMetadata() async => _githubMetadata;

  @override
  Future<void> saveGitHubMetadata(GitHubSyncMetadata metadata) async {
    _githubMetadata = metadata;
  }

  @override
  Future<void> clearGitHubMetadata() async {
    _githubMetadata = const GitHubSyncMetadata();
  }
}
