import 'package:flutter_test/flutter_test.dart';
import 'package:slug_watcher/models/tracked_source.dart';
import 'package:slug_watcher/services/sync_merger.dart';

void main() {
  TrackedSource buildSource({
    required String id,
    required String name,
    String chapter = '1',
    DateTime? lastReadDate,
    DateTime? updatedAt,
    DateTime? deletedAt,
  }) {
    return TrackedSource(
      id: id,
      name: name,
      url: 'https://example.com/$id',
      currentChapter: chapter,
      lastReadDate: lastReadDate ?? DateTime(2026, 3, 1),
      updatedAt: updatedAt,
      deletedAt: deletedAt,
    );
  }

  group('SyncMerger', () {
    test('uploads legacy Android sources to an empty remote', () {
      final List<TrackedSource> local = <TrackedSource>[
        buildSource(id: 'legacy-1', name: 'Old Android Bookmark', chapter: '9'),
      ];

      final SyncMergeResult result = SyncMerger.merge(
        local,
        const <TrackedSource>[],
        now: DateTime.utc(2026, 12, 20),
      );

      expect(result.merged.length, 1);
      expect(result.merged.single.id, 'legacy-1');
      expect(result.localChanged, isFalse);
      expect(result.remoteChanged, isTrue);
    });

    test('pulls remote sources to a fresh iPad', () {
      final List<TrackedSource> remote = <TrackedSource>[
        buildSource(
          id: 'a',
          name: 'Story A',
          chapter: '12',
          updatedAt: DateTime.utc(2026, 12, 20, 10),
        ),
      ];

      final SyncMergeResult result = SyncMerger.merge(
        const <TrackedSource>[],
        remote,
        now: DateTime.utc(2026, 12, 20, 11),
      );

      expect(result.merged.single.currentChapter, '12');
      expect(result.localChanged, isTrue);
      expect(result.remoteChanged, isFalse);
    });

    test('combines concurrent offline edits on different sources', () {
      final TrackedSource localEdit = buildSource(
        id: 's1',
        name: 'Story 1',
        chapter: '20',
        updatedAt: DateTime.utc(2026, 12, 20, 10),
      );
      final TrackedSource remoteEdit = buildSource(
        id: 's2',
        name: 'Story 2',
        chapter: '30',
        updatedAt: DateTime.utc(2026, 12, 20, 11),
      );

      final SyncMergeResult result = SyncMerger.merge(
        <TrackedSource>[localEdit],
        <TrackedSource>[remoteEdit],
      );

      expect(result.merged.map((TrackedSource s) => s.id).toSet(), <String>{
        's1',
        's2',
      });
      expect(result.localChanged, isTrue);
      expect(result.remoteChanged, isTrue);
    });

    test('resolves same-source conflict by latest revision timestamp', () {
      final TrackedSource older = buildSource(
        id: 's1',
        name: 'Story 1',
        chapter: '10',
        updatedAt: DateTime.utc(2026, 12, 20, 9),
      );
      final TrackedSource newer = buildSource(
        id: 's1',
        name: 'Story 1',
        chapter: '11',
        updatedAt: DateTime.utc(2026, 12, 20, 12),
      );

      final SyncMergeResult result = SyncMerger.merge(
        <TrackedSource>[older],
        <TrackedSource>[newer],
      );

      expect(result.merged.single.currentChapter, '11');
      expect(result.localChanged, isTrue);
      expect(result.remoteChanged, isFalse);
    });

    test('propagates deletion tombstones and handles legacy deletions', () {
      final TrackedSource legacy = buildSource(id: 's1', name: 'Story 1');
      final TrackedSource deleted = buildSource(
        id: 's1',
        name: 'Story 1',
        updatedAt: DateTime.utc(2026, 12, 20, 12),
        deletedAt: DateTime.utc(2026, 12, 20, 12),
      );

      final SyncMergeResult result = SyncMerger.merge(
        <TrackedSource>[legacy],
        <TrackedSource>[deleted],
        now: DateTime.utc(2026, 12, 21),
      );

      expect(result.merged.single.isDeleted, isTrue);
      expect(result.localChanged, isTrue);
      expect(result.remoteChanged, isFalse);
    });

    test('newer edit resurrects a deleted tombstone', () {
      final TrackedSource deleted = buildSource(
        id: 's1',
        name: 'Story 1',
        updatedAt: DateTime.utc(2026, 12, 20, 10),
        deletedAt: DateTime.utc(2026, 12, 20, 10),
      );
      final TrackedSource revived = buildSource(
        id: 's1',
        name: 'Story 1',
        chapter: '15',
        updatedAt: DateTime.utc(2026, 12, 20, 11),
      );

      final SyncMergeResult result = SyncMerger.merge(
        <TrackedSource>[deleted],
        <TrackedSource>[revived],
      );

      expect(result.merged.single.isDeleted, isFalse);
      expect(result.merged.single.currentChapter, '15');
    });

    test('tie-breaker favors tombstone deterministically', () {
      final DateTime timestamp = DateTime.utc(2026, 12, 20, 12);
      final TrackedSource active = buildSource(
        id: 's1',
        name: 'Story 1',
        updatedAt: timestamp,
      );
      final TrackedSource deleted = buildSource(
        id: 's1',
        name: 'Story 1',
        updatedAt: timestamp,
        deletedAt: timestamp,
      );

      final SyncMergeResult a = SyncMerger.merge(
        <TrackedSource>[active],
        <TrackedSource>[deleted],
      );
      final SyncMergeResult b = SyncMerger.merge(
        <TrackedSource>[deleted],
        <TrackedSource>[active],
      );

      expect(a.merged.single.isDeleted, isTrue);
      expect(b.merged.single.isDeleted, isTrue);
    });

    test('prunes expired tombstones when now is provided', () {
      final TrackedSource oldDeleted = buildSource(
        id: 'old',
        name: 'Old',
        updatedAt: DateTime.utc(2026, 1, 1),
        deletedAt: DateTime.utc(2026, 1, 1),
      );
      final TrackedSource recentDeleted = buildSource(
        id: 'recent',
        name: 'Recent',
        updatedAt: DateTime.utc(2026, 12, 1),
        deletedAt: DateTime.utc(2026, 12, 1),
      );

      final SyncMergeResult result = SyncMerger.merge(
        <TrackedSource>[oldDeleted, recentDeleted],
        <TrackedSource>[oldDeleted, recentDeleted],
        now: DateTime.utc(2026, 12, 20),
      );

      expect(result.merged.map((TrackedSource s) => s.id), <String>['recent']);
      expect(result.localChanged, isTrue);
      expect(result.remoteChanged, isTrue);
    });

    test('reports no changes when local and remote already match', () {
      final TrackedSource item = buildSource(
        id: 's1',
        name: 'Story 1',
        updatedAt: DateTime.utc(2026, 12, 20, 12),
      );

      final SyncMergeResult result = SyncMerger.merge(
        <TrackedSource>[item],
        <TrackedSource>[item],
        now: DateTime.utc(2026, 12, 20, 13),
      );

      expect(result.localChanged, isFalse);
      expect(result.remoteChanged, isFalse);
    });
  });
}
