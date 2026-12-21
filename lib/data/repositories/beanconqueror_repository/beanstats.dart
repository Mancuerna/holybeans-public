part of '../beanconqueror_repository.dart';

/// Keep the comparison data with the original bean, so backups and restores
/// carry it too. Never fetch the much larger home brew payloads here.
extension _BeanstatsJournal on BeanconquerorRepository {
  Future<bool> _hasStockAdjustment(String lotId) async {
    final adjustment =
        await (database.select(database.stockAdjustments)
              ..where(
                (row) => row.lotId.equals(lotId) & row.reversedAtMs.isNull(),
              )
              ..limit(1))
            .getSingleOrNull();
    return adjustment != null;
  }

  Future<Map<String, BeanstatsSnapshot>> _beanstatsSnapshots() async {
    final records = database.importRecords;
    final payloads = database.legacyPayloads;
    final coffees = database.coffees;
    final lots = database.coffeeLots;
    final rows =
        await (database.select(records).join([
              innerJoin(
                payloads,
                payloads.importRecordId.equalsExp(records.id),
              ),
              innerJoin(coffees, coffees.id.equalsExp(records.localId)),
              innerJoin(
                lots,
                lots.coffeeId.equalsExp(coffees.id) &
                    (lots.separatePurchase.isNull() |
                        lots.separatePurchase.equals(false)),
              ),
            ])..where(
              records.source.equals('beanstats') &
                  records.kind.equals(BqKind.bean),
            ))
            .get();
    if (rows.isEmpty) return {};
    final portions = <String, List<FrozenPortion>>{};
    for (final p in await (database.select(
      database.frozenPortions,
    )..orderBy([(p) => OrderingTerm.asc(p.rowId)])).get()) {
      portions.putIfAbsent(p.lotId, () => []).add(p);
    }
    final components = <String, List<Map<String, dynamic>>>{};
    for (final c in await (database.select(
      database.coffeeComponents,
    )..orderBy([(c) => OrderingTerm.asc(c.position)])).get()) {
      components
          .putIfAbsent(c.coffeeId, () => [])
          .add(c.toJson()..remove('id'));
    }
    final covers = {
      for (final photo in await (database.select(
        database.coffeePhotos,
      )..where((p) => p.position.equals(0))).get())
        photo.coffeeId: photo.fileName,
    };
    final result = <String, BeanstatsSnapshot>{};
    for (final row in rows) {
      final bean = row.readTable(coffees);
      final lot = row.readTable(lots);
      final frozen = portions[lot.id] ?? const <FrozenPortion>[];
      final record = row.readTable(records);
      final source =
          jsonDecode(row.readTable(payloads).rawJson) as Map<String, dynamic>;
      final sync = source.remove('_holyBeansSync') as Map<String, dynamic>?;
      final cover = covers[bean.id];
      final local = {
        BeanstatsField.details: bqFingerprint(
          jsonEncode([
            bean.name,
            bean.roaster,
            bean.notes,
            bean.paidPriceCents,
            bean.rating,
            bean.roastLevel,
            bean.flavorProfile,
            bean.isDecaf,
            bean.shopUrl,
            bean.archivedAtMs,
            lot.roastDate,
            lot.purchaseDate,
            lot.purchasePriceCents,
            components[bean.id],
          ]),
        ),
        BeanstatsField.stock: bqFingerprint(
          jsonEncode([
            lot.initialGrams,
            lot.remainingGrams,
            lot.overdrawGrams,
            for (final p in frozen) p.toJson()..remove('updatedAtMs'),
          ]),
        ),
        BeanstatsField.photo: cover ?? '',
      };
      final ids = <String, String>{};
      final edited = <BeanstatsField>{};
      if (sync != null) {
        for (final field in BeanstatsField.values) {
          if (local[field] != sync[field.name]) edited.add(field);
        }
        ids.addAll(
          (sync['portions'] as Map<String, dynamic>).cast<String, String>(),
        );
      } else {
        // Older versions inserted portions in snapshot order. Only infer the
        // mapping for the original lot and flag any subsequent edits.
        final old = (source['freezeEntries'] as List<Object?>? ?? [])
            .whereType<Map<String, dynamic>>()
            .toList();
        if (bean.updatedAtMs > record.importedAtMs) {
          edited.add(BeanstatsField.details);
          edited.add(BeanstatsField.photo);
        }
        if (cover != null && source['imageFile'] == null) {
          edited.add(BeanstatsField.photo);
        }
        if (lot.updatedAtMs > record.importedAtMs ||
            frozen.length != old.length ||
            frozen.any((p) => p.updatedAtMs > record.importedAtMs)) {
          edited.add(BeanstatsField.stock);
        }
        if (old.length == frozen.length) {
          for (final (i, p) in frozen.indexed) {
            ids[old[i]['uuid'] as String] = p.id;
          }
        }
      }
      result[bean.id] = BeanstatsSnapshot(
        recordId: record.id,
        source: source,
        local: local,
        edited: edited,
        portionIds: ids,
        labels: {for (final p in frozen) p.id: p.label},
        remaining: lot.remainingGrams,
        needsLotArchive: bean.archivedAtMs != null && lot.archivedAtMs == null,
        frozen: frozen.fold(0.0, (n, p) => n + p.remainingGrams),
        cover: cover,
        name: bean.name,
      );
    }
    return result;
  }

  Future<void> _rememberBeanstats(
    BqImportPlan plan,
    _BqWriter writer,
    Set<BeanstatsChoice> choices,
  ) async {
    if (plan.coffees.isEmpty && plan.changedCoffees.isEmpty) return;
    final after = await _beanstatsSnapshots();
    final changes = {
      for (final c in plan.changedCoffees) c.localId: c.beanstats,
    };
    await database.batch((batch) {
      for (final id in [
        for (final coffee in plan.coffees)
          writer.local(BqKind.bean, coffee.origin.externalId)!,
        ...changes.keys,
      ]) {
        final state = after[id];
        if (state == null) continue;
        final change = changes[id];
        final applied = change?.selected(id, choices);
        final data = {
          ...state.source,
          '_holyBeansSync': {
            for (final field in BeanstatsField.values)
              field.name:
                  change != null &&
                      change.before.edited.contains(field) &&
                      !applied!.contains(field)
                  ? null
                  : state.local[field],
            'portions': {
              ...?change?.before.portionIds,
              ...?writer.portionIds[id],
            },
          },
        };
        batch.update(
          database.legacyPayloads,
          LegacyPayloadsCompanion(rawJson: Value(jsonEncode(data))),
          where: (p) => p.importRecordId.equals(state.recordId),
        );
      }
    });
  }
}
