import 'package:flutter/services.dart';

/// Thin wrapper over the platform haptic engine that respects the user's preference.
abstract final class Haptics {
  static bool enabled = true;

  /// Tab switches, toggles, picker changes.
  static void selection() {
    if (enabled) HapticFeedback.selectionClick();
  }

  /// Button presses and opening sheets.
  static void light() {
    if (enabled) HapticFeedback.lightImpact();
  }

  /// Completing a task, confirming a creation.
  static void medium() {
    if (enabled) HapticFeedback.mediumImpact();
  }

  /// Destructive actions.
  static void heavy() {
    if (enabled) HapticFeedback.heavyImpact();
  }
}
