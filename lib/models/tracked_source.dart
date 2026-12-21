class TrackedSource {
  const TrackedSource({
    required this.id,
    required this.name,
    required this.url,
    required this.currentChapter,
    required this.lastReadDate,
    this.updatedAt,
    this.deletedAt,
  });

  final String id;
  final String name;
  final String url;
  final String currentChapter;
  final DateTime lastReadDate;
  final DateTime? updatedAt;
  final DateTime? deletedAt;

  bool get isDeleted => deletedAt != null;

  DateTime get effectiveUpdatedAt =>
      (updatedAt ?? DateTime.fromMillisecondsSinceEpoch(0, isUtc: true))
          .toUtc();

  DateTime get effectiveRevisionAt {
    final DateTime updated = effectiveUpdatedAt;
    final DateTime? deleted = deletedAt?.toUtc();
    if (deleted != null && deleted.isAfter(updated)) {
      return deleted;
    }
    return updated;
  }

  TrackedSource copyWith({
    String? id,
    String? name,
    String? url,
    String? currentChapter,
    DateTime? lastReadDate,
    DateTime? updatedAt,
    DateTime? deletedAt,
    bool clearDeletedAt = false,
  }) {
    return TrackedSource(
      id: id ?? this.id,
      name: name ?? this.name,
      url: url ?? this.url,
      currentChapter: currentChapter ?? this.currentChapter,
      lastReadDate: lastReadDate ?? this.lastReadDate,
      updatedAt: updatedAt ?? this.updatedAt,
      deletedAt: clearDeletedAt ? null : (deletedAt ?? this.deletedAt),
    );
  }

  bool equalsRecord(TrackedSource other) {
    final DateTime? thisDeleted = deletedAt?.toUtc();
    final DateTime? otherDeleted = other.deletedAt?.toUtc();
    final bool deletedMatches = (thisDeleted == null && otherDeleted == null) ||
        (thisDeleted != null &&
            otherDeleted != null &&
            thisDeleted.isAtSameMomentAs(otherDeleted));

    return id == other.id &&
        name == other.name &&
        url == other.url &&
        currentChapter == other.currentChapter &&
        lastReadDate == other.lastReadDate &&
        effectiveUpdatedAt.isAtSameMomentAs(other.effectiveUpdatedAt) &&
        deletedMatches;
  }

  Map<String, dynamic> toJson() {
    final Map<String, dynamic> json = <String, dynamic>{
      'id': id,
      'name': name,
      'url': url,
      'currentChapter': currentChapter,
      'lastReadDate': lastReadDate.toIso8601String(),
    };
    if (updatedAt != null) {
      json['updatedAt'] = updatedAt!.toUtc().toIso8601String();
    }
    if (deletedAt != null) {
      json['deletedAt'] = deletedAt!.toUtc().toIso8601String();
    }
    return json;
  }

  factory TrackedSource.fromJson(Map<String, dynamic> json) {
    final String? rawUpdatedAt = json['updatedAt'] as String?;
    final String? rawDeletedAt = json['deletedAt'] as String?;

    return TrackedSource(
      id: json['id'] as String,
      name: json['name'] as String,
      url: json['url'] as String,
      currentChapter: json['currentChapter'] as String,
      lastReadDate: DateTime.parse(json['lastReadDate'] as String),
      updatedAt:
          rawUpdatedAt == null ? null : DateTime.parse(rawUpdatedAt).toUtc(),
      deletedAt:
          rawDeletedAt == null ? null : DateTime.parse(rawDeletedAt).toUtc(),
    );
  }
}
