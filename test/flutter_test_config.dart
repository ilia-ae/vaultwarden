// Runs before every test file (package:flutter_test convention).
import 'dart:async';

import 'package:vault_approver/ui/kit/motion.dart';

/// Decorative motion off (§13 A10): every widget test sees views at rest,
/// so layout and pixel checks do not depend on how far an entrance has
/// run, and no ambient loop keeps `pumpAndSettle` waiting. The motion
/// tests switch it back on for themselves.
Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  Motion.enabled = false;
  await testMain();
}
