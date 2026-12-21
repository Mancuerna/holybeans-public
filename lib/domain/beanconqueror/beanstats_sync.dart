import 'dart:convert';

import 'package:holybeans/domain/beanconqueror/bq_values.dart';

/// Fresh and frozen grams must be reconciled together.
enum BeanstatsField { details, stock, photo }

typedef BeanstatsChoice = (String, BeanstatsField);

/// Only coffee payloads are needed. Brew payloads can contain very large curves.
class BeanstatsSnapshot {
  const BeanstatsSnapshot({
    required this.recordId,
    required this.source,
    required this.local,
    required this.edited,
    required this.portionIds,
    required this.labels,
    required this.remaining,
    required this.frozen,
    required this.cover,
    required this.name,
  });

  final String recordId;
  final Map<String, dynamic> source;
  final Map<BeanstatsField, String> local;
  final Set<BeanstatsField> edited;
  final Map<String, String> portionIds;
  final Map<String, String> labels;
  final double? remaining;
  final double frozen;
  final String? cover;
  final String name;

  static String _details(Map<String, dynamic> row) => jsonEncode([
    for (final key in const [
      'name',
      'roaster',
      'personalNotes',
      'priceAmount',
      'rating',
      'tastingNotes',
      'isDecaf',
      'url',
      'roastLevel',
      'varieties',
      'roastDate',
      'purchaseDate',
      'isArchived',
      'archivedDate',
    ])
      row[key],
  ]);

  BeanstatsChange compare(
    Map<String, dynamic> next,
    double? remainingGrams, {
    required bool hasPhoto,
  }) {
    final oldPhoto = source['imageFile'];
    final newPhoto = next['imageFile'];
    final oldUsed = source['_holyBeansUsed'];
    final stockChanged =
        bqPositive(source['initialWeightGrams']) !=
            bqPositive(next['initialWeightGrams']) ||
        (source['isArchived'] == true) != (next['isArchived'] == true) ||
        jsonEncode(source['freezeEntries']) !=
            jsonEncode(next['freezeEntries']) ||
        (remainingGrams != null &&
            (oldUsed == null
                ? remaining != remainingGrams
                : oldUsed != next['_holyBeansUsed']));
    final changed = {
      if (_details(source) != _details(next)) BeanstatsField.details,
      if (stockChanged) BeanstatsField.stock,
      if (hasPhoto &&
          (newPhoto != oldPhoto ||
              (cover == null && !edited.contains(BeanstatsField.photo))))
        BeanstatsField.photo,
    };
    return BeanstatsChange(
      this,
      changed.difference(edited),
      changed.intersection(edited),
    );
  }
}

class BeanstatsChange {
  const BeanstatsChange(this.before, this.automatic, this.conflicts);
  final BeanstatsSnapshot before;
  final Set<BeanstatsField> automatic;
  final Set<BeanstatsField> conflicts;

  Set<BeanstatsField> selected(String localId, Set<BeanstatsChoice> choices) =>
      {
        ...automatic,
        for (final field in conflicts)
          if (choices.contains((localId, field))) field,
      };
}
