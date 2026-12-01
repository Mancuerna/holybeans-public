import 'package:patrol/patrol.dart';

import '../test/helpers/pour_alert_flow.dart';

void main() {
  patrolTest(
    'two pour targets sound from a folded water plan',
    ($) => exercisePourAlerts($.tester),
  );
}
