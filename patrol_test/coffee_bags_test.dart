import 'package:patrol/patrol.dart';

import '../test/helpers/bag_source_flow.dart';
import '../test/helpers/repeat_purchase_flow.dart';
import 'steps/cupping_steps.dart';
import 'support/smoke_support.dart';

void main() {
  patrolTest('freeze bag B and move a frozen brew from A to B', ($) async {
    final db = await openTestDatabase();
    try {
      await clearTestData(db);
      await exerciseBagSources($.tester, db);
    } finally {
      await db.close();
    }
  });
  patrolTest('select and taste both bags of a coffee', ($) async {
    final db = await openTestDatabase();
    try {
      await clearTestData(db);
      await checkCupping($, db);
    } finally {
      await db.close();
    }
  });
  patrolTest('buy a second bag and give away 30 g from it', ($) async {
    final db = await openTestDatabase();
    try {
      await clearTestData(db);
      await exerciseRepeatPurchase($.tester, db);
    } finally {
      await db.close();
    }
  });
}
