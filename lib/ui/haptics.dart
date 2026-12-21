// The haptics map of DESIGN.md §3.8, in one place: success = Approved ·
// warning = Denied, Deny all, opening a "Denied here before" request ·
// error = approve or biometric failed · selection = tab, picker, segmented.
// None on arrival, fold or unfold.
//
// Flutter exposes impacts only; iOS notification feedback (success /
// warning / error) maps to the nearest impact until a native channel adds
// UINotificationFeedbackGenerator (plan RD-84).
import 'package:flutter/services.dart';

abstract final class Haptics {
  static Future<void> success() => HapticFeedback.mediumImpact();
  static Future<void> warning() => HapticFeedback.heavyImpact();
  static Future<void> error() => HapticFeedback.vibrate();
  static Future<void> selection() => HapticFeedback.selectionClick();
  static Future<void> tap() => HapticFeedback.lightImpact();
}
