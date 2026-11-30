import 'package:flutter/material.dart';
import 'app_colors.dart';

/// Katisha typography system.
///
/// Uses the platform's native UI font (Roboto on Android, San Francisco on
/// iOS). The app used to route every style through Google Fonts, which fetched
/// Inter from the network on first launch and cached it on disk: slow first
/// paint, a network dependency before any text could render, and an extra
/// failure mode offline. The platform font is just as legible and free.
///
/// Katisha is light-theme only, so every style is a fixed light-surface token
/// and the text foregrounds are stable for the app's lifetime.
abstract final class AppTypography {
  // ── Display ──────────────────────────────────
  static final TextStyle displayLarge = _style(32, FontWeight.w700);
  static final TextStyle displayMedium = _style(28, FontWeight.w700);
  static final TextStyle displaySmall = _style(24, FontWeight.w600);

  // ── Headlines ────────────────────────────────
  static final TextStyle headlineLarge = _style(22, FontWeight.w700);
  static final TextStyle headlineMedium = _style(20, FontWeight.w600);
  static final TextStyle headlineSmall = _style(18, FontWeight.w600);

  // ── Titles ───────────────────────────────────
  static final TextStyle titleLarge = _style(18, FontWeight.w600);
  static final TextStyle titleMedium = _style(16, FontWeight.w600);
  static final TextStyle titleSmall = _style(14, FontWeight.w600);

  // ── Body ─────────────────────────────────────
  static final TextStyle bodyLarge = _style(16, FontWeight.w400);
  static final TextStyle bodyMedium = _style(14, FontWeight.w400);
  static final TextStyle bodySmall = _style(12, FontWeight.w400);

  // ── Labels ───────────────────────────────────
  static final TextStyle labelLarge = _style(14, FontWeight.w500);
  static final TextStyle labelMedium = _style(12, FontWeight.w500);
  static final TextStyle labelSmall = _style(10, FontWeight.w500);

  // ── Button ───────────────────────────────────
  static final TextStyle buttonLarge =
      _style(16, FontWeight.w600, AppColors.white);
  static final TextStyle buttonMedium =
      _style(14, FontWeight.w600, AppColors.white);
  static final TextStyle buttonSmall =
      _style(12, FontWeight.w600, AppColors.white);

  static TextStyle _style(
    double size,
    FontWeight weight, [
    Color? color,
  ]) {
    return TextStyle(
      fontSize: size,
      fontWeight: weight,
      color: color ?? AppColors.text,
    );
  }
}
