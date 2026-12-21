import 'dart:convert';

import 'package:slug_watcher/models/tracked_source.dart';

class SyncMergeResult {
  SyncMergeResult({
    required List<TrackedSource> merged,
    required this.localChanged,
    required this.remoteChanged,
  }) : merged = List<TrackedSource>.unmodifiable(merged);

  final List<TrackedSource> merged;
  final bool localChanged;
  final bool remoteChanged;
}

class SyncMerger {
  const SyncMerger._();

  static const Duration defaultTombstoneRetention = Duration(days: 180);

  static SyncMergeResult merge(
    List<TrackedSource> local,
    List<TrackedSource> remote, {
    DateTime? now,
    Duration tombstoneRetention = defaultTombstoneRetention,
  }) {
    final Map<String, TrackedSource> localMap = _indexById(local);
    final Map<String, TrackedSource> remoteMap = _indexById(remote);
    final Map<String, TrackedSource> mergedMap = <String, TrackedSource>{};

    final Set<String> allIds = <String>{
      ...localMap.keys,
      ...remoteMap.keys,
    };

    final DateTime? cutoff = now?.toUtc().subtract(tombstoneRetention);

    for (final String id in allIds) {
      final TrackedSource? localItem = localMap[id];
      final TrackedSource? remoteItem = remoteMap[id];

      final TrackedSource winner;
      if (localItem != null && remoteItem == null) {
        winner = localItem;
      } else if (localItem == null && remoteItem != null) {
        winner = remoteItem;
      } else {
        winner = _pickWinner(localItem!, remoteItem!);
      }

      if (cutoff != null &&
          winner.isDeleted &&
          winner.deletedAt!.toUtc().isBefore(cutoff)) {
        continue;
      }

      mergedMap[id] = winner;
    }

    final bool localChanged = !_mapsEqual(localMap, mergedMap);
    final bool remoteChanged = !_mapsEqual(remoteMap, mergedMap);

    final List<TrackedSource> sorted = mergedMap.values.toList(growable: true)
      ..sort((TrackedSource a, TrackedSource b) {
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

    return SyncMergeResult(
      merged: sorted,
      localChanged: localChanged,
      remoteChanged: remoteChanged,
    );
  }

  static Map<String, TrackedSource> _indexById(List<TrackedSource> items) {
    final Map<String, TrackedSource> indexed = <String, TrackedSource>{};
    for (final TrackedSource item in items) {
      final TrackedSource? existing = indexed[item.id];
      indexed[item.id] = existing == null ? item : _pickWinner(existing, item);
    }
    return indexed;
  }

  static TrackedSource _pickWinner(TrackedSource a, TrackedSource b) {
    final DateTime aRev = a.effectiveRevisionAt;
    final DateTime bRev = b.effectiveRevisionAt;

    final int byRevision = aRev.compareTo(bRev);
    if (byRevision > 0) {
      return a;
    }
    if (byRevision < 0) {
      return b;
    }

    if (a.isDeleted != b.isDeleted) {
      return a.isDeleted ? a : b;
    }

    final String aCanonical = jsonEncode(a.toJson());
    final String bCanonical = jsonEncode(b.toJson());
    return aCanonical.compareTo(bCanonical) >= 0 ? a : b;
  }

  static bool _mapsEqual(
    Map<String, TrackedSource> left,
    Map<String, TrackedSource> right,
  ) {
    if (left.length != right.length) {
      return false;
    }
    for (final MapEntry<String, TrackedSource> entry in left.entries) {
      final TrackedSource? other = right[entry.key];
      if (other == null || !entry.value.equalsRecord(other)) {
        return false;
      }
    }
    return true;
  }
}
