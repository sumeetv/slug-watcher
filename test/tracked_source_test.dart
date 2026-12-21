import 'package:flutter_test/flutter_test.dart';
import 'package:slug_watcher/models/sync_snapshot.dart';
import 'package:slug_watcher/models/tracked_source.dart';

void main() {
  test('TrackedSource serializes and deserializes legacy fields', () {
    final TrackedSource source = TrackedSource(
      id: 'source-1',
      name: 'Example Story',
      url: 'https://example.com/story',
      currentChapter: '17',
      lastReadDate: DateTime(2026, 3, 13),
    );

    final Map<String, dynamic> json = source.toJson();
    expect(json.containsKey('updatedAt'), isFalse);
    expect(json.containsKey('deletedAt'), isFalse);

    final TrackedSource restored = TrackedSource.fromJson(json);

    expect(restored.id, source.id);
    expect(restored.name, source.name);
    expect(restored.url, source.url);
    expect(restored.currentChapter, source.currentChapter);
    expect(restored.lastReadDate, source.lastReadDate);
    expect(restored.updatedAt, isNull);
    expect(restored.deletedAt, isNull);
    expect(restored.isDeleted, isFalse);
    expect(
      restored.effectiveUpdatedAt,
      DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
    );
  });

  test('TrackedSource preserves updatedAt, deletedAt, and clearDeletedAt', () {
    final DateTime updatedAt = DateTime.utc(2026, 12, 20, 10, 30);
    final DateTime deletedAt = DateTime.utc(2026, 12, 20, 12, 0);

    final TrackedSource source = TrackedSource(
      id: 'source-2',
      name: 'Serial',
      url: 'https://example.com/serial',
      currentChapter: '42',
      lastReadDate: DateTime(2026, 12, 20),
      updatedAt: updatedAt,
      deletedAt: deletedAt,
    );

    final TrackedSource restored = TrackedSource.fromJson(source.toJson());
    expect(restored.updatedAt, updatedAt);
    expect(restored.deletedAt, deletedAt);
    expect(restored.isDeleted, isTrue);
    expect(restored.effectiveRevisionAt, deletedAt);

    final TrackedSource revived = restored.copyWith(
      updatedAt: deletedAt.add(const Duration(minutes: 5)),
      clearDeletedAt: true,
    );
    expect(revived.isDeleted, isFalse);
    expect(revived.deletedAt, isNull);
    expect(revived.equalsRecord(restored), isFalse);
  });

  test('SyncSnapshot parses both v1 envelope and legacy JSON list', () {
    final SyncSnapshot envelope = SyncSnapshot(
      updatedAt: DateTime.utc(2026, 12, 20, 9),
      sources: <TrackedSource>[
        TrackedSource(
          id: 's1',
          name: 'Story One',
          url: 'https://example.com/1',
          currentChapter: '10',
          lastReadDate: DateTime(2026, 12, 20),
          updatedAt: DateTime.utc(2026, 12, 20, 8),
        ),
      ],
    );

    final SyncSnapshot parsedEnvelope =
        SyncSnapshot.parseEncoded(envelope.toEncodedJson(pretty: true));
    expect(parsedEnvelope.schemaVersion, SyncSnapshot.currentSchemaVersion);
    expect(parsedEnvelope.sources.single.id, 's1');

    const String legacyList =
        '[{"id":"legacy-1","name":"Legacy","url":"https://example.com/l","currentChapter":"3","lastReadDate":"2026-01-01T00:00:00.000"}]';
    final SyncSnapshot parsedLegacy = SyncSnapshot.parseEncoded(legacyList);
    expect(parsedLegacy.sources.single.id, 'legacy-1');
    expect(parsedLegacy.sources.single.updatedAt, isNull);
  });
}
