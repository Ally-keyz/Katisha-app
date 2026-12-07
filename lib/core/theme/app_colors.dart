import 'package:flutter/material.dart';

/// Katisha brand color palette extracted from web CSS custom properties.
/// All hex values match the web frontend exactly.
abstract final class AppColors {
  // ── Primary ──────────────────────────────────
  static const Color primary = Color(0xFF0854AE);
  static const Color primaryDark = Color(0xFF064187);
  static const Color primaryLight = Color(0xFFDBEAFE);

  // ── Info / Secondary ─────────────────────────
  static const Color info = Color(0xFF0075A8);

  // ── Text ─────────────────────────────────────
  static const Color text = Color(0xFF0F172A);
  static const Color textSub = Color(0xFF64748B);
  static const Color textMuted = Color(0xFF94A3B8);

  // ── Backgrounds ──────────────────────────────
  static const Color white = Color(0xFFFFFFFF);
  static const Color background = Color(0xFFFFFFFF);
  static const Color surface = Color(0xFFF8FAFC);
  static const Color surfaceVariant = Color(0xFFF1F5F9);

  // ── Borders ──────────────────────────────────
  static const Color border = Color(0xFFE2E8F0);

  // ── Golden highlight ─────────────────────────
  // Mirrors the web tokens used on highlighted agencies.
  static const Color gold = Color(0xFFD4AF37);
  static const Color goldDark = Color(0xFFA67C00);
  static const Color goldSoft = Color(0xFFFBF4DE);

  // ── Semantic ─────────────────────────────────
  static const Color error = Color(0xFFDC2626);
  static const Color errorBg = Color(0xFFFEF2F2);
  static const Color errorBorder = Color(0xFFFECACA);
  static const Color warning = Color(0xFFD97706);
  static const Color warningBg = Color(0xFFFFFBEB);
  static const Color success = Color(0xFF0854AE);
  static const Color successBg = Color(0xFFDBEAFE);

  /// Money-in actions (pay now). The deep-red counterpart of the previous
  /// emerald: it reads as the primary "pay" colour and stays calm next to the
  /// blue brand palette.
  static const Color paymentAction = Color(0xFFB91C1C);
  static const Color paymentActionDark = Color(0xFF991B1B);

  // ── Booking Status ───────────────────────────
  static const Color statusPendingAgent = Color(0xFF7C3AED);
  static const Color statusAwaiting = Color(0xFFD97706);
  static const Color statusExpired = Color(0xFFDC2626);
  static const Color statusPaid = Color(0xFF0891B2);
  static const Color statusUploaded = Color(0xFF7C3AED);
  static const Color statusDeparted = Color(0xFF0854AE);
  static const Color statusCompleted = Color(0xFF064187);
  static const Color statusCancelled = Color(0xFF6B7280);

  // ── Seat Map ─────────────────────────────────
  static const Color seatAvailable = Color(0xFF0854AE);
  static const Color seatSelected = Color(0xFF10B981);
  static const Color seatTaken = Color(0xFF6B7280);

  /// Returns the color for a given booking status string.
  static Color forStatus(String status) {
    return switch (status) {
      'pending' => statusAwaiting,
      'confirmed' => success,
      'rejected' => error,
      'cancelled' => statusCancelled,
      'completed' => statusCompleted,
      'paid' => statusPaid,
      _ => textMuted,
    };
  }
}
