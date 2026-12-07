import 'dart:math' show pi;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../../../core/network/api_client.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../../core/widgets/agency_details.dart';
import '../../../../l10n/app_localizations.dart';
import '../../../../shared/models/route_model.dart';
import '../../data/booking_repository.dart';

final _bookingRepoProvider = Provider<BookingRepository>((ref) {
  return BookingRepository(ref.read(apiClientProvider));
});

/// Shared formatters. `NumberFormat`/`DateFormat` parse their pattern and
/// resolve locale symbols in the constructor, and these are used inside list
/// item builders, so allocating them per card per build was pure overhead.
final _displayDateFormat = DateFormat('dd MMM yyyy');
final _isoDateFormat = DateFormat('yyyy-MM-dd');
final _moneyFormat = NumberFormat('#,##0');

class RouteSearchResultsScreen extends ConsumerStatefulWidget {
  const RouteSearchResultsScreen({super.key});

  @override
  ConsumerState<RouteSearchResultsScreen> createState() =>
      _RouteSearchResultsScreenState();
}

class _RouteSearchResultsScreenState
    extends ConsumerState<RouteSearchResultsScreen> {
  List<RouteModel> _routes = [];
  bool _loading = true;
  String? _error;
  String _origin = '';
  String _destination = '';
  DateTime _selectedDate = DateTime.now();

  BookingRepository get _repo => ref.read(_bookingRepoProvider);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final params = GoRouterState.of(context).uri.queryParameters;
    final origin = params['origin'] ?? '';
    final destination = params['destination'] ?? '';
    final dateStr = params['date'];

    if (origin.isNotEmpty &&
        destination.isNotEmpty &&
        (origin != _origin || destination != _destination)) {
      _origin = origin;
      _destination = destination;
      if (dateStr != null) {
        _selectedDate = DateTime.tryParse(dateStr) ?? DateTime.now();
      }
      _searchRoutes();
    }
  }

  Future<void> _searchRoutes() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    final result = await _repo.searchRoutes(_origin, _destination);
    if (!mounted) return;
    result.fold(
      (failure) => setState(() {
        _error = failure.message;
        _loading = false;
      }),
      (routes) => setState(() {
        _routes = routes;
        _loading = false;
      }),
    );
  }

  String _formatDate(DateTime date) => _displayDateFormat.format(date);

  void _navigateToBook(RouteModel route) {
    context.push(
      '/book',
      extra: {'route': route, 'date': _isoDateFormat.format(_selectedDate)},
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: AppColors.white,
        surfaceTintColor: AppColors.white,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 20),
          color: AppColors.text,
          onPressed: () => Navigator.of(context).pop(),
        ),
        title: Text(
          l10n.translate('search_routes'),
          style: AppTypography.titleLarge,
        ),
        centerTitle: true,
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(1),
          child: Container(height: 1, color: AppColors.border),
        ),
      ),
      body: Column(
        children: [
          _SearchSummaryBar(
            origin: _origin,
            destination: _destination,
            date: _selectedDate,
            formattedDate: _formatDate(_selectedDate),
          ),
          Expanded(child: _buildBody(l10n)),
        ],
      ),
    );
  }

  Widget _buildBody(AppLocalizations l10n) {
    if (_loading) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const CircularProgressIndicator(
              color: AppColors.primary,
              strokeWidth: 2.5,
            ),
            const SizedBox(height: AppSpacing.md),
            Text(
              l10n.translate('loading'),
              style: AppTypography.bodyMedium.copyWith(
                color: AppColors.textSub,
              ),
            ),
          ],
        ),
      );
    }

    if (_error != null) {
      return _ErrorState(message: _error!, onRetry: _searchRoutes);
    }

    if (_routes.isEmpty) {
      return _EmptyState(message: l10n.translate('no_routes_found'));
    }

    return ListView.separated(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.md,
        vertical: AppSpacing.sm,
      ),
      itemCount: _routes.length,
      separatorBuilder: (_, __) => const SizedBox(height: AppSpacing.sm),
      itemBuilder: (context, index) => _RouteCard(
        route: _routes[index],
        onBook: () => _navigateToBook(_routes[index]),
        bookLabel: l10n.translate('book_now'),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Search Summary Bar
// ---------------------------------------------------------------------------

class _SearchSummaryBar extends StatelessWidget {
  final String origin;
  final String destination;
  final DateTime date;
  final String formattedDate;

  const _SearchSummaryBar({
    required this.origin,
    required this.destination,
    required this.date,
    required this.formattedDate,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.md,
        vertical: AppSpacing.sm + 2,
      ),
      decoration: BoxDecoration(
        color: AppColors.surface,
        border: Border(bottom: BorderSide(color: AppColors.border, width: 1)),
      ),
      child: Row(
        children: [
          const Icon(Icons.circle, size: 8, color: AppColors.primary),
          const SizedBox(width: AppSpacing.xs),
          Expanded(
            child: Text(
              origin,
              style: AppTypography.labelLarge,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          Padding(
            padding: EdgeInsets.symmetric(horizontal: AppSpacing.sm),
            child: Icon(
              Icons.arrow_forward_rounded,
              size: 14,
              color: AppColors.textMuted,
            ),
          ),
          const Icon(Icons.circle, size: 8, color: AppColors.success),
          const SizedBox(width: AppSpacing.xs),
          Expanded(
            child: Text(
              destination,
              style: AppTypography.labelLarge,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          const SizedBox(width: AppSpacing.sm),
          Container(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.sm,
              vertical: AppSpacing.xs,
            ),
            decoration: BoxDecoration(
              color: AppColors.primaryLight,
              borderRadius: BorderRadius.circular(AppSpacing.radiusSm),
            ),
            child: Text(
              formattedDate,
              style: AppTypography.labelSmall.copyWith(
                color: AppColors.primary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Route Card
// ---------------------------------------------------------------------------

class _RouteCard extends StatelessWidget {
  final RouteModel route;
  final VoidCallback onBook;
  final String bookLabel;

  const _RouteCard({
    required this.route,
    required this.onBook,
    required this.bookLabel,
  });

  @override
  Widget build(BuildContext context) {
    final routePrice = route.routePrice;
    final hasPromo = route.hasPromotion;
    final originalPrice = route.originalPrice ?? routePrice;
    final agency = route.agency;
    final highlighted = agency.highlighted;
    final priceNote = agency.priceNote.trim();

    return Container(
      decoration: BoxDecoration(
        color: AppColors.white,
        borderRadius: BorderRadius.circular(AppSpacing.radiusLg),
        border: highlighted
            ? Border.all(color: AppColors.gold, width: 2)
            : Border.all(color: AppColors.border),
        boxShadow: [
          if (highlighted)
            BoxShadow(
              color: AppColors.gold.withValues(alpha: 0.35),
              blurRadius: 12,
              spreadRadius: 1,
            ),
          BoxShadow(
            color: AppColors.text.withValues(alpha: 0.04),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Flexible(
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.sm,
                      vertical: AppSpacing.xs,
                    ),
                    decoration: BoxDecoration(
                      color: highlighted
                          ? AppColors.goldSoft
                          : AppColors.primaryLight,
                      borderRadius: BorderRadius.circular(
                        AppSpacing.radiusFull,
                      ),
                      border: highlighted
                          ? Border.all(color: AppColors.gold)
                          : null,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (highlighted) ...[
                          const Icon(
                            Icons.workspace_premium_rounded,
                            size: 11,
                            color: AppColors.goldDark,
                          ),
                          const SizedBox(width: 3),
                        ],
                        Flexible(
                          child: Text(
                            agency.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppTypography.labelSmall.copyWith(
                              color: highlighted
                                  ? AppColors.goldDark
                                  : AppColors.primary,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        if (hasPromo) ...[
                          const SizedBox(width: 3),
                          const Icon(
                            Icons.star,
                            size: 11,
                            color: Color(0xFFF59E0B),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
                if (highlighted) ...[
                  const SizedBox(width: AppSpacing.xs),
                  const AgencyHighlightBadge(),
                ],
                const Spacer(),
                if (route.estimatedDuration != null)
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.schedule_rounded,
                        size: 14,
                        color: AppColors.textMuted,
                      ),
                      const SizedBox(width: AppSpacing.xs),
                      Text(
                        route.estimatedDuration!,
                        style: AppTypography.bodySmall.copyWith(
                          color: AppColors.textSub,
                        ),
                      ),
                    ],
                  ),
              ],
            ),
            const SizedBox(height: AppSpacing.sm + 2),
            Row(
              children: [
                const Icon(Icons.circle, size: 8, color: AppColors.primary),
                const SizedBox(width: AppSpacing.xs + 2),
                Expanded(
                  child: Text(
                    route.origin,
                    style: AppTypography.titleMedium,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                Padding(
                  padding: EdgeInsets.symmetric(horizontal: AppSpacing.sm),
                  child: Icon(
                    Icons.arrow_forward_rounded,
                    size: 16,
                    color: AppColors.textMuted,
                  ),
                ),
                const Icon(Icons.circle, size: 8, color: AppColors.success),
                const SizedBox(width: AppSpacing.xs + 2),
                Expanded(
                  child: Text(
                    route.destination,
                    style: AppTypography.titleMedium,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.end,
                  ),
                ),
              ],
            ),
            if (route.stops.isNotEmpty) ...[
              const SizedBox(height: AppSpacing.xs),
              Row(
                children: [
                  Icon(
                    Icons.place_outlined,
                    size: 12,
                    color: AppColors.textMuted,
                  ),
                  const SizedBox(width: AppSpacing.xs),
                  Expanded(
                    child: Text(
                      route.stops.map((s) => s.name).join(' · '),
                      style: AppTypography.bodySmall.copyWith(
                        color: AppColors.textMuted,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
            ],
            if (agency.rating > 0 || agency.amenities.isNotEmpty) ...[
              const SizedBox(height: AppSpacing.sm),
              Wrap(
                spacing: AppSpacing.sm,
                runSpacing: AppSpacing.xs,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  if (agency.rating > 0)
                    AgencyRating(
                      rating: agency.rating,
                      reviewCount: agency.reviewCount,
                      starSize: 12,
                    ),
                  if (agency.amenities.isNotEmpty)
                    AgencyAmenityChips(
                      amenities: agency.amenities,
                      limit: 4,
                      compact: true,
                    ),
                ],
              ),
            ],
            const SizedBox(height: AppSpacing.md),
            Container(height: 1, color: AppColors.border),
            const SizedBox(height: AppSpacing.sm),
            Row(
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      children: [
                        Transform.rotate(
                          angle: 200 * pi / 180,
                          child: const Icon(
                            Icons.sell_rounded,
                            size: 17,
                            color: AppColors.error,
                          ),
                        ),
                        const SizedBox(width: 4),
                        Text(
                          '${_moneyFormat.format(routePrice)} RWF',
                          style: AppTypography.titleLarge.copyWith(
                            color: hasPromo
                                ? AppColors.error
                                : AppColors.primary,
                          ),
                        ),
                        if (hasPromo) ...[
                          const SizedBox(width: AppSpacing.sm),
                          Text(
                            '${_moneyFormat.format(originalPrice)} RWF',
                            style: AppTypography.bodySmall.copyWith(
                              color: AppColors.textMuted,
                              decoration: TextDecoration.lineThrough,
                            ),
                          ),
                        ],
                      ],
                    ),
                    if (hasPromo)
                      Text(
                        AppLocalizations.of(context).translate('on_promotion'),
                        style: AppTypography.labelSmall.copyWith(
                          color: AppColors.primary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    if (priceNote.isNotEmpty)
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 170),
                        child: Text(
                          priceNote,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: AppTypography.labelSmall.copyWith(
                            color: AppColors.goldDark,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                  ],
                ),
                const Spacer(),
                FilledButton(
                  onPressed: onBook,
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.primary,
                    foregroundColor: AppColors.white,
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.md,
                      vertical: AppSpacing.sm,
                    ),
                    minimumSize: Size.zero,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
                    ),
                    textStyle: AppTypography.buttonMedium,
                  ),
                  child: Text(bookLabel),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Empty State
// ---------------------------------------------------------------------------

class _EmptyState extends StatelessWidget {
  final String message;

  const _EmptyState({required this.message});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.xl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 80,
              height: 80,
              decoration: BoxDecoration(
                color: AppColors.surfaceVariant,
                shape: BoxShape.circle,
              ),
              child: Icon(
                Icons.search_off_rounded,
                size: 40,
                color: AppColors.textMuted,
              ),
            ),
            const SizedBox(height: AppSpacing.md),
            Text(
              message,
              style: AppTypography.bodyLarge.copyWith(color: AppColors.textSub),
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Error State
// ---------------------------------------------------------------------------

class _ErrorState extends StatelessWidget {
  final String message;
  final VoidCallback onRetry;

  const _ErrorState({required this.message, required this.onRetry});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);

    return Center(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.xl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 80,
              height: 80,
              decoration: BoxDecoration(
                color: AppColors.errorBg,
                shape: BoxShape.circle,
              ),
              child: const Icon(
                Icons.error_outline_rounded,
                size: 40,
                color: AppColors.error,
              ),
            ),
            const SizedBox(height: AppSpacing.md),
            Text(
              message,
              style: AppTypography.bodyLarge.copyWith(color: AppColors.textSub),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: AppSpacing.md),
            FilledButton.icon(
              onPressed: onRetry,
              style: FilledButton.styleFrom(
                backgroundColor: AppColors.primary,
                foregroundColor: AppColors.white,
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.md,
                  vertical: AppSpacing.sm + 2,
                ),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
                ),
                textStyle: AppTypography.buttonMedium,
              ),
              icon: const Icon(Icons.refresh_rounded, size: 18),
              label: Text(l10n.translate('retry')),
            ),
          ],
        ),
      ),
    );
  }
}
