import 'package:flutter/material.dart';
import 'package:slug_watcher/services/auth_service.dart';
import 'package:slug_watcher/services/sync_config.dart';
import 'package:slug_watcher/services/sync_service.dart';

class StatusPanel extends StatelessWidget {
  const StatusPanel({
    super.key,
    required this.authState,
    required this.syncStatus,
    required this.activeProvider,
    required this.isAuthBusy,
    required this.isSyncing,
    this.onAuthAction,
    this.onSyncNow,
    this.onOpenSyncSetup,
  });

  final AuthState? authState;
  final SyncStatus? syncStatus;
  final SyncProviderType activeProvider;
  final bool isAuthBusy;
  final bool isSyncing;
  final VoidCallback? onAuthAction;
  final VoidCallback? onSyncNow;
  final VoidCallback? onOpenSyncSetup;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final bool isSignedIn = authState?.isSignedIn == true;
    final bool isSyncConfigured = activeProvider != SyncProviderType.none;
    final String authButtonLabel = isSignedIn ? 'Sign out' : 'Sign in';
    final IconData authButtonIcon =
        isSignedIn ? Icons.logout_rounded : Icons.login_rounded;

    final String syncDetail = _buildSyncSubtitle(syncStatus);

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                Expanded(
                  child: Text(
                    'Status',
                    style: theme.textTheme.titleMedium,
                  ),
                ),
                Chip(
                  visualDensity: VisualDensity.compact,
                  label: Text(_providerLabel(activeProvider)),
                ),
              ],
            ),
            const SizedBox(height: 12),
            _StatusRow(
              iconWidget: _buildSyncIcon(theme, syncStatus?.phase, isSyncing),
              label: 'Sync',
              value: syncStatus?.label ?? 'Loading sync status...',
              detail: syncDetail.isEmpty ? null : syncDetail,
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: <Widget>[
                if (isSyncConfigured)
                  FilledButton.icon(
                    onPressed: isSyncing ? null : onSyncNow,
                    icon: isSyncing
                        ? SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: theme.colorScheme.onPrimary,
                            ),
                          )
                        : const Icon(Icons.sync),
                    label: Text(isSyncing ? 'Syncing...' : 'Sync now'),
                  )
                else
                  FilledButton.icon(
                    onPressed: onOpenSyncSetup,
                    icon: const Icon(Icons.sync),
                    label: const Text('Set up sync'),
                  ),
                if (isSyncConfigured)
                  OutlinedButton.icon(
                    onPressed: onOpenSyncSetup,
                    icon: const Icon(Icons.settings_outlined),
                    label: const Text('Sync settings'),
                  ),
              ],
            ),
            const Divider(height: 24),
            _StatusRow(
              iconWidget: Icon(
                isSignedIn ? Icons.verified_user : Icons.lock_outline,
                size: 20,
                color: theme.colorScheme.primary,
              ),
              label: 'Account',
              value: authState?.label ?? 'Loading account status...',
            ),
            const SizedBox(height: 12),
            Align(
              alignment: Alignment.centerLeft,
              child: OutlinedButton.icon(
                onPressed:
                    authState == null || isAuthBusy ? null : onAuthAction,
                icon: isAuthBusy
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : Icon(authButtonIcon),
                label: Text(authButtonLabel),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSyncIcon(ThemeData theme, SyncPhase? phase, bool busy) {
    if (busy || phase == SyncPhase.syncing) {
      return const SizedBox(
        width: 20,
        height: 20,
        child: CircularProgressIndicator(strokeWidth: 2),
      );
    }

    switch (phase) {
      case SyncPhase.synced:
        return Icon(
          Icons.cloud_done_outlined,
          size: 20,
          color: theme.colorScheme.primary,
        );
      case SyncPhase.offline:
        return Icon(
          Icons.cloud_off_outlined,
          size: 20,
          color: theme.colorScheme.secondary,
        );
      case SyncPhase.error:
        return Icon(
          Icons.error_outline,
          size: 20,
          color: theme.colorScheme.error,
        );
      case SyncPhase.idle:
      case SyncPhase.unconfigured:
      case SyncPhase.syncing:
      case null:
        return Icon(
          Icons.cloud_outlined,
          size: 20,
          color: theme.colorScheme.primary,
        );
    }
  }

  String _providerLabel(SyncProviderType provider) {
    switch (provider) {
      case SyncProviderType.githubGist:
        return 'GitHub Gist';
      case SyncProviderType.googleDrive:
        return 'Google Drive';
      case SyncProviderType.none:
        return 'Local only';
    }
  }

  String _buildSyncSubtitle(SyncStatus? status) {
    if (status == null) {
      return '';
    }
    final List<String> lines = <String>[];
    if (status.detail != null && status.detail!.trim().isNotEmpty) {
      lines.add(status.detail!.trim());
    }
    if (status.lastSyncedAt != null) {
      lines.add('Last synced ${_formatTimestamp(status.lastSyncedAt!)}');
    }
    return lines.join('\n');
  }

  String _formatTimestamp(DateTime timestamp) {
    final DateTime local = timestamp.toLocal();
    final String month = local.month.toString().padLeft(2, '0');
    final String day = local.day.toString().padLeft(2, '0');
    final String hour = local.hour.toString().padLeft(2, '0');
    final String minute = local.minute.toString().padLeft(2, '0');
    return '${local.year}-$month-$day $hour:$minute';
  }
}

class _StatusRow extends StatelessWidget {
  const _StatusRow({
    required this.iconWidget,
    required this.label,
    required this.value,
    this.detail,
  });

  final Widget iconWidget;
  final String label;
  final String value;
  final String? detail;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.only(top: 2),
          child: iconWidget,
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(label, style: theme.textTheme.labelLarge),
              Text(value, style: theme.textTheme.bodyMedium),
              if (detail != null) ...<Widget>[
                const SizedBox(height: 2),
                Text(
                  detail!,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}
