import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:slug_watcher/models/sync_snapshot.dart';
import 'package:slug_watcher/services/remote_sync_store.dart';
import 'package:slug_watcher/services/sync_config.dart';

class _DiscoveredGist {
  const _DiscoveredGist({
    required this.id,
    this.username,
  });

  final String id;
  final String? username;
}

class GitHubGistSyncStore implements RemoteSyncStore {
  GitHubGistSyncStore({
    required SyncConfigStore configStore,
    http.Client? httpClient,
  })  : _configStore = configStore,
        _httpClient = httpClient ?? http.Client();

  static const String fileName = 'slug_watcher_sync.json';
  static const String gistDescription = 'Slug Watcher Sync Data';
  static const String _apiBase = 'https://api.github.com';
  static const int _maxDiscoveryPages = 5;
  static const Duration _requestTimeout = Duration(seconds: 20);

  final SyncConfigStore _configStore;
  final http.Client _httpClient;

  @override
  SyncProviderType get providerType => SyncProviderType.githubGist;

  @override
  Future<bool> isConfigured() async {
    final String? token = await _configStore.loadGitHubToken();
    return token != null && token.trim().isNotEmpty;
  }

  Future<GitHubSyncMetadata> connect({
    required String token,
    String? preferredGistId,
  }) async {
    final String cleanToken = token.trim();
    if (cleanToken.isEmpty) {
      throw const RemoteSyncException(
        'Enter a GitHub personal access token.',
        isAuthError: true,
      );
    }

    final String? cleanGistId = _normalizeOptional(preferredGistId);
    String? resolvedGistId;
    String? resolvedUsername;

    if (cleanGistId != null) {
      final http.Response response = await _send(
        () => _httpClient.get(
          Uri.parse('$_apiBase/gists/$cleanGistId'),
          headers: _headers(cleanToken),
        ),
        token: cleanToken,
      );
      if (response.statusCode == 404) {
        throw const RemoteSyncException(
          'That Gist ID was not found or your token cannot access it.',
        );
      }
      _throwIfError(response, token: cleanToken);
      final Map<String, dynamic> decoded = _decodeObject(response.body);
      resolvedGistId =
          _normalizeOptional(decoded['id'] as String?) ?? cleanGistId;
      resolvedUsername = _extractOwnerLogin(decoded);
    } else {
      final _DiscoveredGist? discovered = await _discoverGist(cleanToken);
      resolvedGistId = discovered?.id;
      resolvedUsername = discovered?.username;
    }

    resolvedUsername ??= await _fetchUsernameBestEffort(cleanToken);

    await _configStore.saveGitHubToken(cleanToken);
    final GitHubSyncMetadata metadata = GitHubSyncMetadata(
      gistId: resolvedGistId,
      username: resolvedUsername,
    );
    await _configStore.saveGitHubMetadata(metadata);
    return metadata;
  }

  Future<void> disconnect() async {
    await _configStore.clearGitHubToken();
    await _configStore.clearGitHubMetadata();
  }

  @override
  Future<RemoteSyncFetchResult> fetchSnapshot() async {
    final String token = await _requireToken();
    final GitHubSyncMetadata metadata = await _configStore.loadGitHubMetadata();
    String? gistId = _normalizeOptional(metadata.gistId);

    if (gistId != null) {
      final http.Response response = await _send(
        () => _httpClient.get(
          Uri.parse('$_apiBase/gists/$gistId'),
          headers: _headers(token),
        ),
        token: token,
      );

      if (response.statusCode == 200) {
        return _parseGistResponse(response.body, gistId, metadata);
      }
      if (response.statusCode != 404) {
        _throwIfError(response, token: token);
      }
    }

    final _DiscoveredGist? discovered = await _discoverGist(token);
    if (discovered == null) {
      return const RemoteSyncFetchResult(snapshot: null, locationId: null);
    }

    final GitHubSyncMetadata updatedMetadata = GitHubSyncMetadata(
      gistId: discovered.id,
      username: discovered.username ?? metadata.username,
    );
    await _configStore.saveGitHubMetadata(updatedMetadata);

    final http.Response gistResponse = await _send(
      () => _httpClient.get(
        Uri.parse('$_apiBase/gists/${discovered.id}'),
        headers: _headers(token),
      ),
      token: token,
    );
    _throwIfError(gistResponse, token: token);
    return _parseGistResponse(
      gistResponse.body,
      discovered.id,
      updatedMetadata,
    );
  }

  @override
  Future<String> pushSnapshot(
    SyncSnapshot snapshot, {
    String? existingLocationId,
  }) async {
    final String token = await _requireToken();
    final GitHubSyncMetadata metadata = await _configStore.loadGitHubMetadata();
    final String? gistId = _normalizeOptional(existingLocationId) ??
        _normalizeOptional(metadata.gistId);

    final Map<String, dynamic> payload = <String, dynamic>{
      'description': gistDescription,
      'files': <String, dynamic>{
        fileName: <String, dynamic>{
          'content': snapshot.toEncodedJson(pretty: true),
        },
      },
    };

    if (gistId != null) {
      final http.Response response = await _send(
        () => _httpClient.patch(
          Uri.parse('$_apiBase/gists/$gistId'),
          headers: _headers(token, includeJsonContentType: true),
          body: jsonEncode(payload),
        ),
        token: token,
      );
      if (response.statusCode == 200) {
        return gistId;
      }
      if (response.statusCode != 404) {
        _throwIfError(response, token: token);
      }
    }

    payload['public'] = false;
    final http.Response createResponse = await _send(
      () => _httpClient.post(
        Uri.parse('$_apiBase/gists'),
        headers: _headers(token, includeJsonContentType: true),
        body: jsonEncode(payload),
      ),
      token: token,
    );
    _throwIfError(createResponse,
        token: token, acceptedStatuses: const <int>{200, 201});

    final Map<String, dynamic> decoded = _decodeObject(createResponse.body);
    final String? createdId = _normalizeOptional(decoded['id'] as String?);
    if (createdId == null) {
      throw const RemoteSyncException(
        'GitHub created a gist without returning its ID.',
      );
    }

    await _configStore.saveGitHubMetadata(
      GitHubSyncMetadata(
        gistId: createdId,
        username: _extractOwnerLogin(decoded) ?? metadata.username,
      ),
    );
    return createdId;
  }

  Future<_DiscoveredGist?> _discoverGist(String token) async {
    for (int page = 1; page <= _maxDiscoveryPages; page++) {
      final http.Response response = await _send(
        () => _httpClient.get(
          Uri.parse('$_apiBase/gists?per_page=100&page=$page'),
          headers: _headers(token),
        ),
        token: token,
      );
      _throwIfError(response, token: token);

      final dynamic decoded = jsonDecode(response.body);
      if (decoded is! List<dynamic>) {
        throw const RemoteSyncException(
          'Unexpected response from GitHub while searching gists.',
        );
      }

      for (final dynamic item in decoded) {
        if (item is! Map<String, dynamic>) {
          continue;
        }
        final Object? files = item['files'];
        if (files is Map<String, dynamic> && files.containsKey(fileName)) {
          final String? id = _normalizeOptional(item['id'] as String?);
          if (id != null) {
            return _DiscoveredGist(
              id: id,
              username: _extractOwnerLogin(item),
            );
          }
        }
      }

      if (decoded.length < 100) {
        break;
      }
    }
    return null;
  }

  Future<String?> _fetchUsernameBestEffort(String token) async {
    try {
      final http.Response response = await _send(
        () => _httpClient.get(
          Uri.parse('$_apiBase/user'),
          headers: _headers(token),
        ),
        token: token,
      );
      if (response.statusCode != 200) {
        return null;
      }
      final Map<String, dynamic> decoded = _decodeObject(response.body);
      return _normalizeOptional(decoded['login'] as String?);
    } on RemoteSyncException {
      return null;
    } on FormatException {
      return null;
    }
  }

  Future<RemoteSyncFetchResult> _parseGistResponse(
    String body,
    String gistId,
    GitHubSyncMetadata metadata,
  ) async {
    final Map<String, dynamic> decoded = _decodeObject(body);
    final String? ownerLogin = _extractOwnerLogin(decoded);
    if (ownerLogin != null && ownerLogin != metadata.username) {
      await _configStore.saveGitHubMetadata(
        GitHubSyncMetadata(gistId: gistId, username: ownerLogin),
      );
    }

    final Object? files = decoded['files'];
    if (files is! Map<String, dynamic>) {
      return RemoteSyncFetchResult(snapshot: null, locationId: gistId);
    }

    final Object? fileEntry = files[fileName];
    if (fileEntry is! Map<String, dynamic>) {
      return RemoteSyncFetchResult(snapshot: null, locationId: gistId);
    }

    final bool isTruncated = fileEntry['truncated'] == true;
    final String? content = fileEntry['content'] as String?;
    if (isTruncated && (content == null || content.isEmpty)) {
      throw const RemoteSyncException(
        'Sync file in GitHub Gist is too large to read directly.',
      );
    }
    if (content == null || content.trim().isEmpty) {
      return RemoteSyncFetchResult(snapshot: null, locationId: gistId);
    }

    try {
      final SyncSnapshot snapshot = SyncSnapshot.parseEncoded(content);
      return RemoteSyncFetchResult(snapshot: snapshot, locationId: gistId);
    } on FormatException {
      throw const RemoteSyncException(
        'Sync file in GitHub Gist is corrupted or invalid JSON.',
      );
    } on TypeError {
      throw const RemoteSyncException(
        'Sync file in GitHub Gist is corrupted or invalid JSON.',
      );
    }
  }

  Future<String> _requireToken() async {
    final String? token = await _configStore.loadGitHubToken();
    if (token == null || token.trim().isEmpty) {
      throw const RemoteSyncException(
        'GitHub sync is not configured. Add a personal access token to sync.',
        isAuthError: true,
      );
    }
    return token.trim();
  }

  Future<http.Response> _send(
    Future<http.Response> Function() request, {
    required String token,
  }) async {
    try {
      return await request().timeout(_requestTimeout);
    } on TimeoutException {
      throw const RemoteSyncException(
        'Unable to reach GitHub right now. Check your connection and try again.',
        isOffline: true,
      );
    } on http.ClientException {
      throw const RemoteSyncException(
        'Unable to reach GitHub right now. Check your connection and try again.',
        isOffline: true,
      );
    } catch (error) {
      final String detail = _sanitize(error.toString(), token);
      if (detail.toLowerCase().contains('socket') ||
          detail.toLowerCase().contains('network') ||
          detail.toLowerCase().contains('failed host lookup')) {
        throw const RemoteSyncException(
          'Unable to reach GitHub right now. Check your connection and try again.',
          isOffline: true,
        );
      }
      throw const RemoteSyncException(
        'GitHub sync request failed. Please try again.',
      );
    }
  }

  void _throwIfError(
    http.Response response, {
    required String token,
    Set<int> acceptedStatuses = const <int>{200},
  }) {
    if (acceptedStatuses.contains(response.statusCode)) {
      return;
    }

    if (response.statusCode == 401) {
      throw const RemoteSyncException(
        'GitHub token is invalid or expired. Reconnect in Sync settings.',
        isAuthError: true,
      );
    }
    if (response.statusCode == 403) {
      final String remaining = response.headers['x-ratelimit-remaining'] ?? '';
      if (remaining == '0') {
        throw const RemoteSyncException(
          'GitHub API rate limit reached. Try again in a few minutes.',
        );
      }
      throw const RemoteSyncException(
        'GitHub token lacks Gists read and write permission.',
        isAuthError: true,
      );
    }
    if (response.statusCode >= 500) {
      throw const RemoteSyncException(
        'GitHub is temporarily unavailable. Try again shortly.',
        isOffline: true,
      );
    }

    final String message = _sanitize(
      'GitHub sync failed (HTTP ${response.statusCode}).',
      token,
    );
    throw RemoteSyncException(message);
  }

  Map<String, String> _headers(
    String token, {
    bool includeJsonContentType = false,
  }) {
    final Map<String, String> headers = <String, String>{
      'Authorization': 'Bearer $token',
      'Accept': 'application/vnd.github+json',
      'X-GitHub-Api-Version': '2022-11-28',
    };
    if (includeJsonContentType) {
      headers['Content-Type'] = 'application/json';
    }
    return headers;
  }

  Map<String, dynamic> _decodeObject(String body) {
    final dynamic decoded = jsonDecode(body);
    if (decoded is! Map<String, dynamic>) {
      throw const RemoteSyncException(
        'Unexpected response received from GitHub.',
      );
    }
    return decoded;
  }

  String? _extractOwnerLogin(Map<String, dynamic> gist) {
    final Object? owner = gist['owner'];
    if (owner is Map<String, dynamic>) {
      return _normalizeOptional(owner['login'] as String?);
    }
    return null;
  }

  String _sanitize(String text, String token) {
    if (token.isEmpty) {
      return text;
    }
    return text.replaceAll(token, '***');
  }

  String? _normalizeOptional(String? value) {
    final String trimmed = value?.trim() ?? '';
    return trimmed.isEmpty ? null : trimmed;
  }
}
