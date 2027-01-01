import 'dart:convert';

import 'package:crypto/crypto.dart';

enum InputType {
  text,
  voice;

  static InputType? tryParse(String value) {
    for (final type in values) {
      if (type.name == value.trim().toLowerCase()) return type;
    }
    return null;
  }
}

/// One day's statement, independent of where it is stored.
///
/// Timestamps are UTC epoch milliseconds. A record with [deletedAt] set is a
/// tombstone: it holds no text and only tells other devices about the deletion.
class JournalRecord {
  const JournalRecord({
    required this.id,
    required this.entryDate,
    required this.statement,
    required this.inputType,
    required this.createdAt,
    required this.updatedAt,
    this.deletedAt,
  });

  final String id;
  final String entryDate;
  final String statement;
  final InputType inputType;
  final int createdAt;
  final int updatedAt;
  final int? deletedAt;

  bool get isDeleted => deletedAt != null;

  /// Identifies the content regardless of its timestamps, so that two copies
  /// of the same statement are never mistaken for a conflict.
  String get fingerprint => sha256
      .convert(
        utf8.encode(
          isDeleted
              ? jsonEncode([entryDate, 'deleted'])
              : jsonEncode([entryDate, statement, inputType.name]),
        ),
      )
      .toString();

  JournalRecord copyWith({
    String? statement,
    InputType? inputType,
    int? createdAt,
    int? updatedAt,
  }) => JournalRecord(
    id: id,
    entryDate: entryDate,
    statement: statement ?? this.statement,
    inputType: inputType ?? this.inputType,
    createdAt: createdAt ?? this.createdAt,
    updatedAt: updatedAt ?? this.updatedAt,
    deletedAt: deletedAt,
  );

  JournalRecord asTombstone(int now) => JournalRecord(
    id: id,
    entryDate: entryDate,
    statement: '',
    inputType: inputType,
    createdAt: createdAt,
    updatedAt: now > updatedAt ? now : updatedAt + 1,
    deletedAt: now,
  );

  Map<String, Object?> toJson() => {
    'id': id,
    'entry_date': entryDate,
    'statement': statement,
    'input_type': inputType.name,
    'created_at': createdAt,
    'updated_at': updatedAt,
    'deleted_at': deletedAt,
  };

  @override
  bool operator ==(Object other) =>
      other is JournalRecord &&
      jsonEncode(other.toJson()) == jsonEncode(toJson());

  @override
  int get hashCode => Object.hash(id, updatedAt, statement);

  @override
  String toString() => 'JournalRecord($id, $entryDate, deleted: $isDeleted)';
}
