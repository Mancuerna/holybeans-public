import 'package:flutter_test/flutter_test.dart';

import 'helpers/bag_source_flow.dart';
import 'helpers/repeat_purchase_flow.dart';
import 'helpers/test_database.dart';

void main() {
  testWidgets('freeze and correct a brew across two bags', (tester) async {
    final db = memoryDatabase();
    addTearDown(db.close);
    await exerciseBagSources(tester, db);
  });
  testWidgets(
    'a repeat purchase starts from the coffee details and keeps both balances',
    (tester) async {
      final db = memoryDatabase();
      addTearDown(db.close);
      await exerciseRepeatPurchase(tester, db);
    },
  );
}
