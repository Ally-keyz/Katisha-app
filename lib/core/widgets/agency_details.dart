import 'package:flutter/material.dart';

import '../../l10n/app_localizations.dart';
import '../../shared/config/agency_amenities.dart';
import '../theme/app_colors.dart';
import '../theme/app_spacing.dart';
import '../theme/app_typography.dart';

/// Curated star rating shown on agency cards. Renders nothing when the admin
/// has not set a rating yet, so unrated agencies keep their compact look.
class AgencyRating extends StatelessWidget {
  final double rating;
  final int reviewCount;
  final double starSize;

  const AgencyRating({
    super.key,
    required this.rating,
    this.reviewCount = 0,
    this.starSize = 13,
  });

  @override
  Widget build(BuildContext context) {
    final value = rating.clamp(0.0, 5.0);
    if (value <= 0) return const SizedBox.shrink();
    final filled = value.round();

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 1; i <= 5; i++)
          Icon(
            i <= filled ? Icons.star_rounded : Icons.star_border_rounded,
            size: starSize,
            color: i <= filled ? AppColors.gold : const Color(0xFFD4D4D8),
          ),
        const SizedBox(width: AppSpacing.xs),
        Text(
          value.toStringAsFixed(1),
          style: AppTypography.labelMedium.copyWith(
            fontWeight: FontWeight.w700,
            color: AppColors.text,
          ),
        ),
        if (reviewCount > 0) ...[
          const SizedBox(width: 2),
          Text(
            '($reviewCount)',
            style: AppTypography.labelSmall.copyWith(
              color: AppColors.textMuted,
            ),
          ),
        ],
      ],
    );
  }
}

/// Renders the comfort tags attached to an agency, ignoring unknown keys.
///
/// [compact] draws small icon-only circles for tight cards; otherwise each tag
/// is a labelled chip. [limit] caps the visible tags and appends a "+N" tail.
class AgencyAmenityChips extends StatelessWidget {
  final List<String> amenities;
  final int? limit;
  final bool compact;

  const AgencyAmenityChips({
    super.key,
    required this.amenities,
    this.limit,
    this.compact = false,
  });

  @override
  Widget build(BuildContext context) {
    final defs = amenities
        .map(agencyAmenity)
        .whereType<AgencyAmenity>()
        .toList(growable: false);
    if (defs.isEmpty) return const SizedBox.shrink();

    final shown = limit == null ? defs : defs.take(limit!).toList();
    final extra = defs.length - shown.length;
    final l10n = AppLocalizations.of(context);

    return Wrap(
      spacing: AppSpacing.xs,
      runSpacing: AppSpacing.xs,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        for (final def in shown)
          compact
              ? Tooltip(
                  message: l10n.translate(def.labelKey),
                  child: Container(
                    width: 24,
                    height: 24,
                    decoration: const BoxDecoration(
                      color: AppColors.primaryLight,
                      shape: BoxShape.circle,
                    ),
                    alignment: Alignment.center,
                    child: Icon(
                      def.icon,
                      size: 13,
                      color: AppColors.primaryDark,
                    ),
                  ),
                )
              : Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.sm,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.primaryLight,
                    borderRadius: BorderRadius.circular(AppSpacing.radiusFull),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(def.icon, size: 12, color: AppColors.primaryDark),
                      const SizedBox(width: 4),
                      Text(
                        l10n.translate(def.labelKey),
                        style: AppTypography.labelSmall.copyWith(
                          color: AppColors.primaryDark,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ],
                  ),
                ),
        if (extra > 0)
          Text(
            '+$extra',
            style: AppTypography.labelSmall.copyWith(
              color: AppColors.textMuted,
              fontWeight: FontWeight.w700,
            ),
          ),
      ],
    );
  }
}

/// Small golden badge paired with the highlighted-agency border.
class AgencyHighlightBadge extends StatelessWidget {
  const AgencyHighlightBadge({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: AppColors.goldSoft,
        borderRadius: BorderRadius.circular(AppSpacing.radiusFull),
        border: Border.all(color: AppColors.gold),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(
            Icons.workspace_premium_rounded,
            size: 11,
            color: AppColors.goldDark,
          ),
          const SizedBox(width: 3),
          Text(
            l10n.translate('agency_highlighted'),
            style: AppTypography.labelSmall.copyWith(
              color: AppColors.goldDark,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}
