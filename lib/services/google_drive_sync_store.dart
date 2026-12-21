import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:slug_watcher/models/sync_snapshot.dart';
import 'package:slug_watcher/services/auth_service.dart';
import 'package:slug_watcher/services/remote_sync_store.dart';
import 'package:slug_watcher/services/sync_config.dart';

class GoogleDriveSyncStore implements RemoteSyncStore {
  GoogleDriveSyncStore({
    required AuthService authService,
    http.Client? httpClient,
  })  : _authService = authService,
        _httpClient = httpClient ?? http.Client();

  static const String fileName = 'slug_watcher_sync.json';
  static const String _filesBaseUrl =
      'https://www.googleapis.com/drive/v3/files';
  static const String _uploadBaseUrl =
      'https://www.googleapis.com/upload/drive/v3/files';
  static const Duration _requestTimeout = Duration(seconds: 20);

  final AuthService _authService;
  final http.Client _httpClient;

  @override
  SyncProviderType get providerType => SyncProviderType.googleDrive;

  @override
  Future<bool> isConfigured() async {
    final Map<String, String>? headers = await _authService.getAuthHeaders();
    return headers != null && headers.isNotEmpty;
  }

  @override
  Future<RemoteSyncFetchResult> fetchSnapshot() async {
    final Map<String, String> authHeaders = await _requireHeaders();
    final String? fileId = await _findSyncFileId(authHeaders);
    if (fileId == null) {
      return const RemoteSyncFetchResult(snapshot: null, locationId: null);
    }

    final http.Response response = await _send(
      () => _httpClient.get(
        Uri.parse('$_filesBaseUrl/$fileId?alt=media'),
        headers: authHeaders,
      ),
    );
    if (response.statusCode == 404) {
      return const RemoteSyncFetchResult(snapshot: null, locationId: null);
    }
    _throwIfError(response);

    if (response.body.trim().isEmpty) {
      return RemoteSyncFetchResult(snapshot: null, locationId: fileId);
    }

    try {
      final SyncSnapshot snapshot = SyncSnapshot.parseEncoded(response.body);
      return RemoteSyncFetchResult(snapshot: snapshot, locationId: fileId);
    } on FormatException {
      throw const RemoteSyncException(
        'Sync file in Google Drive is corrupted or invalid JSON.',
      );
    } on TypeError {
      throw const RemoteSyncException(
        'Sync file in Google Drive is corrupted or invalid JSON.',
      );
    }
  }

  @override
  Future<String> pushSnapshot(
    SyncSnapshot snapshot, {
    String? existingLocationId,
  }) async {
    final Map<String, String> authHeaders = await _requireHeaders();
    final String encoded = snapshot.toEncodedJson();

    final String? fileId = _normalizeOptional(existingLocationId);
    if (fileId != null) {
      final http.Response patchResponse = await _send(
        () => _httpClient.patch(
          Uri.parse('$_uploadBaseUrl/$fileId?uploadType=media'),
          headers: <String, String>{
            ...authHeaders,
            'Content-Type': 'application/json; charset=UTF-8',
          },
          body: encoded,
        ),
      );
      if (patchResponse.statusCode == 200) {
        return fileId;
      }
      if (patchResponse.statusCode != 404) {
        _throwIfError(patchResponse);
      }
    }

    final String boundary =
        'slug_watcher_boundary_${DateTime.now().microsecondsSinceEpoch}';
    final String metadataJson = jsonEncode(<String, dynamic>{
      'name': fileName,
      'parents': const <String>['appDataFolder'],
    });
    final String multipartBody = '--$boundary\r\n'
        'Content-Type: application/json; charset=UTF-8\r\n'
        '\r\n'
        '$metadataJson\r\n'
        '--$boundary\r\n'
        'Content-Type: application/json; charset=UTF-8\r\n'
        '\r\n'
        '$encoded\r\n'
        '--$boundary--\r\n';

    final http.Response createResponse = await _send(
      () => _httpClient.post(
        Uri.parse('$_uploadBaseUrl?uploadType=multipart'),
        headers: <String, String>{
          ...authHeaders,
          'Content-Type': 'multipart/related; boundary=$boundary',
        },
        body: multipartBody,
      ),
    );
    _throwIfError(createResponse, acceptedStatuses: const <int>{200, 201});

    final dynamic decoded = jsonDecode(createResponse.body);
    if (decoded is! Map<String, dynamic>) {
      throw const RemoteSyncException(
        'Unexpected response received from Google Drive.',
      );
    }
    final String? createdId = _normalizeOptional(decoded['id'] as String?);
    if (createdId == null) {
      throw const RemoteSyncException(
        'Google Drive created a sync file without returning its ID.',
      );
    }
    return createdId;
  }

  Future<String?> _findSyncFileId(Map<String, String> authHeaders) async {
    final Uri uri = Uri.parse(_filesBaseUrl).replace(
      queryParameters: <String, String>{
        'spaces': 'appDataFolder',
        'q': "name='$fileName' and trashed=false",
        'fields': 'files(id,name,modifiedTime)',
        'orderBy': 'modifiedTime desc',
        'pageSize': '5',
      },
    );

    final http.Response response = await _send(
      () => _httpClient.get(uri, headers: authHeaders),
    );
    _throwIfError(response);

    final dynamic decoded = jsonDecode(response.body);
    if (decoded is! Map<String, dynamic>) {
      throw const RemoteSyncException(
        'Unexpected response while listing Google Drive sync files.',
      );
    }

    final Object? files = decoded['files'];
    if (files is! List<dynamic> || files.isEmpty) {
      return null;
    }

    final dynamic first = files.first;
    if (first is Map<String, dynamic>) {
      return _normalizeOptional(first['id'] as String?);
    }
    return null;
  }

  Future<Map<String, String>> _requireHeaders() async {
    final Map<String, String>? headers = await _authService.getAuthHeaders();
    if (headers == null || headers.isEmpty) {
      throw const RemoteSyncException(
        'Sign in with Google to sync with Drive.',
        isAuthError: true,
      );
    }
    return headers;
  }

  Future<http.Response> _send(Future<http.Response> Function() request) async {
    try {
      return await request().timeout(_requestTimeout);
    } on TimeoutException {
      throw const RemoteSyncException(
        'Unable to reach Google Drive right now. Check your connection and try again.',
        isOffline: true,
      );
    } on http.ClientException {
      throw const RemoteSyncException(
        'Unable to reach Google Drive right now. Check your connection and try again.',
        isOffline: true,
      );
    } catch (_) {
      throw const RemoteSyncException(
        'Google Drive sync request failed. Please try again.',
      );
    }
  }

  void _throwIfError(
    http.Response response, {
    Set<int> acceptedStatuses = const <int>{200},
  }) {
    if (acceptedStatuses.contains(response.statusCode)) {
      return;
    }

    if (response.statusCode == 401) {
      throw const RemoteSyncException(
        'Google session expired. Sign in again to resume Drive sync.',
        isAuthError: true,
      );
    }
    if (response.statusCode == 403) {
      final String bodyLower = response.body.toLowerCase();
      if (bodyLower.contains('insufficient') || bodyLower.contains('scope')) {
        throw const RemoteSyncException(
          'Google Drive permission is missing. Sign out and sign in again to grant appDataFolder access.',
          isAuthError: true,
        );
      }
      throw const RemoteSyncException(
        'Google Drive rejected access. Check that the Drive API is enabled in Google Cloud.',
        isAuthError: true,
      );
    }
    if (response.statusCode >= 500) {
      throw const RemoteSyncException(
        'Google Drive is temporarily unavailable. Try again shortly.',
        isOffline: true,
      );
    }

    throw RemoteSyncException(
      'Google Drive sync failed (HTTP ${response.statusCode}).',
    );
  }

  String? _normalizeOptional(String? value) {
    final String trimmed = value?.trim() ?? '';
    return trimmed.isEmpty ? null : trimmed;
  }
}
