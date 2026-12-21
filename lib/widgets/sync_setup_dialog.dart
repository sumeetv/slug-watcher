import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:slug_watcher/controllers/slug_watcher_controller.dart';
import 'package:slug_watcher/services/remote_sync_store.dart';
import 'package:slug_watcher/services/sync_config.dart';

class SyncSetupDialog extends StatefulWidget {
  const SyncSetupDialog({
    super.key,
    required this.controller,
  });

  final SlugWatcherController controller;

  @override
  State<SyncSetupDialog> createState() => _SyncSetupDialogState();
}

class _SyncSetupDialogState extends State<SyncSetupDialog> {
  late int _selectedTab;
  final TextEditingController _tokenController = TextEditingController();
  final TextEditingController _gistIdController = TextEditingController();
  bool _obscureToken = true;
  bool _isConnecting = false;
  String? _errorMessage;
  String? _feedbackMessage;

  @override
  void initState() {
    super.initState();
    _selectedTab =
        widget.controller.activeSyncProvider == SyncProviderType.googleDrive
            ? 1
            : 0;
  }

  @override
  void dispose() {
    _tokenController.dispose();
    _gistIdController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return AnimatedBuilder(
      animation: widget.controller,
      builder: (BuildContext context, Widget? child) {
        return AlertDialog(
          title: Row(
            children: <Widget>[
              const Expanded(child: Text('Multi-device sync')),
              IconButton(
                onPressed: () => Navigator.of(context).pop(),
                tooltip: 'Close',
                icon: const Icon(Icons.close),
              ),
            ],
          ),
          content: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  SegmentedButton<int>(
                    segments: const <ButtonSegment<int>>[
                      ButtonSegment<int>(
                        value: 0,
                        icon: Icon(Icons.code),
                        label: Text('GitHub Gist'),
                      ),
                      ButtonSegment<int>(
                        value: 1,
                        icon: Icon(Icons.cloud_outlined),
                        label: Text('Google Drive'),
                      ),
                    ],
                    selected: <int>{_selectedTab},
                    onSelectionChanged: (Set<int> selection) {
                      setState(() {
                        _selectedTab = selection.first;
                        _errorMessage = null;
                        _feedbackMessage = null;
                      });
                    },
                  ),
                  const SizedBox(height: 16),
                  if (_selectedTab == 0)
                    _buildGitHubSection(theme)
                  else
                    _buildGoogleDriveSection(theme),
                  if (_errorMessage != null) ...<Widget>[
                    const SizedBox(height: 12),
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: theme.colorScheme.errorContainer,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Text(
                        _errorMessage!,
                        style: TextStyle(
                          color: theme.colorScheme.onErrorContainer,
                        ),
                      ),
                    ),
                  ],
                  if (_feedbackMessage != null) ...<Widget>[
                    const SizedBox(height: 12),
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: theme.colorScheme.secondaryContainer,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Text(
                        _feedbackMessage!,
                        style: TextStyle(
                          color: theme.colorScheme.onSecondaryContainer,
                        ),
                      ),
                    ),
                  ],
                  const Divider(height: 28),
                  Text(
                    'Manual backup',
                    style: theme.textTheme.titleSmall,
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Copy your bookmarks as JSON or merge a backup from another device.',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: <Widget>[
                      OutlinedButton.icon(
                        onPressed: _copyBackupJson,
                        icon: const Icon(Icons.copy_all_outlined),
                        label: const Text('Copy backup JSON'),
                      ),
                      OutlinedButton.icon(
                        onPressed: _openImportDialog,
                        icon: const Icon(Icons.download_outlined),
                        label: const Text('Import backup JSON'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildGitHubSection(ThemeData theme) {
    final bool isConnected =
        widget.controller.activeSyncProvider == SyncProviderType.githubGist;
    final GitHubSyncMetadata metadata = widget.controller.githubMetadata;

    if (isConnected) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Icon(
                Icons.check_circle_outline,
                color: theme.colorScheme.primary,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  metadata.username != null
                      ? 'Connected as @${metadata.username}'
                      : 'Connected to GitHub Gist',
                  style: theme.textTheme.titleSmall,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            'Bookmarks sync to a secret gist named slug_watcher_sync.json.',
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          if (metadata.gistId != null) ...<Widget>[
            const SizedBox(height: 12),
            InputDecorator(
              decoration: const InputDecoration(
                labelText: 'Gist ID',
                border: OutlineInputBorder(),
                isDense: true,
              ),
              child: Row(
                children: <Widget>[
                  Expanded(
                    child: SelectableText(
                      metadata.gistId!,
                      style: theme.textTheme.bodySmall,
                    ),
                  ),
                  IconButton(
                    onPressed: () => _copyGistId(metadata.gistId!),
                    tooltip: 'Copy Gist ID',
                    icon: const Icon(Icons.copy, size: 18),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: <Widget>[
              FilledButton.icon(
                onPressed: widget.controller.isSyncing
                    ? null
                    : widget.controller.syncNow,
                icon: const Icon(Icons.sync),
                label: Text(
                  widget.controller.isSyncing ? 'Syncing...' : 'Sync now',
                ),
              ),
              OutlinedButton.icon(
                onPressed: _disconnectGitHub,
                icon: const Icon(Icons.link_off),
                label: const Text('Disconnect'),
              ),
            ],
          ),
        ],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Text(
          'Recommended: works on Android, iPad, and Web with no OAuth console setup.',
          style: theme.textTheme.bodyMedium?.copyWith(
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          '1. On GitHub, open Settings → Developer settings → Fine-grained tokens.\n'
          '2. Under User permissions, set Gists to Read and write (no repo access needed).\n'
          '3. Paste the token below. It is stored securely on this device.',
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _tokenController,
          obscureText: _obscureToken,
          autocorrect: false,
          enableSuggestions: false,
          decoration: InputDecoration(
            labelText: 'GitHub personal access token',
            border: const OutlineInputBorder(),
            suffixIcon: IconButton(
              onPressed: () {
                setState(() {
                  _obscureToken = !_obscureToken;
                });
              },
              tooltip: _obscureToken ? 'Show token' : 'Hide token',
              icon: Icon(
                _obscureToken ? Icons.visibility : Icons.visibility_off,
              ),
            ),
          ),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _gistIdController,
          autocorrect: false,
          enableSuggestions: false,
          decoration: const InputDecoration(
            labelText: 'Gist ID (optional)',
            helperText: 'Leave blank to auto-discover or create a secret gist.',
            border: OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 12),
        FilledButton.icon(
          onPressed: _isConnecting ? null : _connectGitHub,
          icon: _isConnecting
              ? SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: theme.colorScheme.onPrimary,
                  ),
                )
              : const Icon(Icons.link),
          label: Text(_isConnecting ? 'Connecting...' : 'Connect & sync'),
        ),
      ],
    );
  }

  Widget _buildGoogleDriveSection(ThemeData theme) {
    final bool isSignedIn = widget.controller.authState?.isSignedIn == true;
    final bool isBusy = widget.controller.isAuthBusy;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(
          'Stores bookmarks in your private Google Drive appDataFolder.',
          style: theme.textTheme.bodyMedium,
        ),
        const SizedBox(height: 8),
        Text(
          widget.controller.authState?.label ?? 'Loading account status...',
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: <Widget>[
            FilledButton.icon(
              onPressed: isBusy
                  ? null
                  : () async {
                      setState(() {
                        _errorMessage = null;
                        _feedbackMessage = null;
                      });
                      if (isSignedIn) {
                        await widget.controller.signOutFromGoogle();
                      } else {
                        await widget.controller.signInWithGoogle();
                      }
                    },
              icon: isBusy
                  ? SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: theme.colorScheme.onPrimary,
                      ),
                    )
                  : Icon(
                      isSignedIn ? Icons.logout_rounded : Icons.login_rounded,
                    ),
              label: Text(
                isSignedIn ? 'Sign out' : 'Sign in with Google',
              ),
            ),
            if (isSignedIn)
              OutlinedButton.icon(
                onPressed: widget.controller.isSyncing
                    ? null
                    : widget.controller.syncNow,
                icon: const Icon(Icons.sync),
                label: const Text('Sync now'),
              ),
          ],
        ),
        const SizedBox(height: 8),
        Text(
          'Note: On iPad/iOS, Google Drive requires an iOS OAuth client ID in ios/Runner/GoogleSignIn.local.xcconfig (or GOOGLE_IOS_CLIENT_ID).',
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    );
  }

  Future<void> _connectGitHub() async {
    final String token = _tokenController.text.trim();
    if (token.isEmpty) {
      setState(() {
        _errorMessage = 'Enter a GitHub personal access token.';
        _feedbackMessage = null;
      });
      return;
    }

    setState(() {
      _isConnecting = true;
      _errorMessage = null;
      _feedbackMessage = null;
    });

    try {
      await widget.controller.connectGitHubSync(
        token: token,
        gistId: _gistIdController.text.trim().isEmpty
            ? null
            : _gistIdController.text.trim(),
      );
      _tokenController.clear();
      if (!mounted) {
        return;
      }
      setState(() {
        _feedbackMessage = 'Connected and synced via GitHub Gist.';
      });
    } on RemoteSyncException catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        _errorMessage = error.userMessage;
      });
    } catch (_) {
      if (!mounted) {
        return;
      }
      setState(() {
        _errorMessage = 'Unable to connect to GitHub right now.';
      });
    } finally {
      if (mounted) {
        setState(() {
          _isConnecting = false;
        });
      }
    }
  }

  Future<void> _disconnectGitHub() async {
    await widget.controller.disconnectGitHubSync();
    if (!mounted) {
      return;
    }
    setState(() {
      _errorMessage = null;
      _feedbackMessage = 'Disconnected GitHub Gist sync.';
    });
  }

  Future<void> _copyGistId(String gistId) async {
    await Clipboard.setData(ClipboardData(text: gistId));
    if (!mounted) {
      return;
    }
    setState(() {
      _feedbackMessage = 'Gist ID copied to clipboard.';
      _errorMessage = null;
    });
  }

  Future<void> _copyBackupJson() async {
    final String encoded = widget.controller.exportBackupJson();
    await Clipboard.setData(ClipboardData(text: encoded));
    if (!mounted) {
      return;
    }
    setState(() {
      _feedbackMessage = 'Backup JSON copied to clipboard.';
      _errorMessage = null;
    });
  }

  Future<void> _openImportDialog() async {
    final int? importedCount = await showDialog<int>(
      context: context,
      builder: (BuildContext context) => _ImportBackupDialog(
        controller: widget.controller,
      ),
    );
    if (importedCount != null && mounted) {
      setState(() {
        _errorMessage = null;
        _feedbackMessage =
            'Merged $importedCount ${importedCount == 1 ? 'source' : 'sources'} from backup.';
      });
    }
  }
}

class _ImportBackupDialog extends StatefulWidget {
  const _ImportBackupDialog({required this.controller});

  final SlugWatcherController controller;

  @override
  State<_ImportBackupDialog> createState() => _ImportBackupDialogState();
}

class _ImportBackupDialogState extends State<_ImportBackupDialog> {
  final TextEditingController _jsonController = TextEditingController();
  String? _errorText;
  bool _isImporting = false;

  @override
  void dispose() {
    _jsonController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Import backup JSON'),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 460),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            TextField(
              controller: _jsonController,
              maxLines: 8,
              decoration: InputDecoration(
                hintText: 'Paste exported Slug Watcher JSON here...',
                border: const OutlineInputBorder(),
                errorText: _errorText,
              ),
            ),
          ],
        ),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: _isImporting ? null : () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _isImporting ? null : _submit,
          child: Text(_isImporting ? 'Importing...' : 'Import & merge'),
        ),
      ],
    );
  }

  Future<void> _submit() async {
    final String raw = _jsonController.text.trim();
    if (raw.isEmpty) {
      setState(() {
        _errorText = 'Paste backup JSON before importing.';
      });
      return;
    }

    setState(() {
      _isImporting = true;
      _errorText = null;
    });

    try {
      final int count = await widget.controller.importBackupJson(raw);
      if (!mounted) {
        return;
      }
      Navigator.of(context).pop(count);
    } on FormatException {
      if (!mounted) {
        return;
      }
      setState(() {
        _errorText = 'Invalid backup JSON format.';
        _isImporting = false;
      });
    } on TypeError {
      if (!mounted) {
        return;
      }
      setState(() {
        _errorText = 'Backup JSON is missing required source fields.';
        _isImporting = false;
      });
    }
  }
}
