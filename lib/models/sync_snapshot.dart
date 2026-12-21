import 'dart:convert';

import 'package:slug_watcher/models/tracked_source.dart';

class SyncSnapshot {
  SyncSnapshot({
    this.schemaVersion = currentSchemaVersion,
    required DateTime updatedAt,
    required List<TrackedSource> sources,
  })  : updatedAt = updatedAt.toUtc(),
        sources = List<TrackedSource>.unmodifiable(sources);

  static const int currentSchemaVersion = 1;

  final int schemaVersion;
  final DateTime updatedAt;
  final List<TrackedSource> sources;

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'schemaVersion': schemaVersion,
      'updatedAt': updatedAt.toUtc().toIso8601String(),
      'sources': sources
          .map((TrackedSource source) => source.toJson())
          .toList(growable: false),
    };
  }

  String toEncodedJson({bool pretty = false}) {
    if (pretty) {
      return const JsonEncoder.withIndent('  ').convert(toJson());
    }
    return jsonEncode(toJson());
  }

  factory SyncSnapshot.fromJson(Map<String, dynamic> json) {
    final Object? rawSources = json['sources'];
    if (rawSources is! List<dynamic>) {
      throw const FormatException('Snapshot JSON is missing a sources list.');
    }

    final int schemaVersion =
        (json['schemaVersion'] as num?)?.toInt() ?? currentSchemaVersion;
    final String? rawUpdatedAt = json['updatedAt'] as String?;
    final DateTime updatedAt = rawUpdatedAt == null
        ? DateTime.fromMillisecondsSinceEpoch(0, isUtc: true)
        : DateTime.parse(rawUpdatedAt).toUtc();

    return SyncSnapshot(
      schemaVersion: schemaVersion,
      updatedAt: updatedAt,
      sources: rawSources
          .map(
            (dynamic item) =>
                TrackedSource.fromJson(item as Map<String, dynamic>),
          )
          .toList(growable: false),
    );
  }

  factory SyncSnapshot.parseEncoded(String rawJson) {
    final dynamic decoded = jsonDecode(rawJson);
    if (decoded is Map<String, dynamic>) {
      return SyncSnapshot.fromJson(decoded);
    }
    if (decoded is List<dynamic>) {
      return SyncSnapshot(
        schemaVersion: currentSchemaVersion,
        updatedAt: DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
        sources: decoded
            .map(
              (dynamic item) =>
                  TrackedSource.fromJson(item as Map<String, dynamic>),
            )
            .toList(growable: false),
      );
    }
    throw const FormatException(
      'Backup JSON must be a snapshot object or a list of sources.',
    );
  }
}
