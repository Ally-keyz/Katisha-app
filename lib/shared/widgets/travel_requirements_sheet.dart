import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/network/api_client.dart';
import '../../core/platform/platform_providers.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_typography.dart';
import '../../features/booking/data/booking_repository.dart';
import '../models/travel_requirement_model.dart';

/// Opens the travel-requirements sheet for a booked trip.
Future<void> showTravelRequirementsSheet(
  BuildContext context, {
  required String nationalityCode,
  required String destinationCode,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    barrierColor: Colors.black.withValues(alpha: 0.62),
    builder: (_) => TravelRequirementsSheet(
      nationalityCode: nationalityCode,
      destinationCode: destinationCode,
    ),
  );
}

class TravelRequirementsSheet extends ConsumerStatefulWidget {
  final String nationalityCode;
  final String destinationCode;

  const TravelRequirementsSheet({
    super.key,
    required this.nationalityCode,
    required this.destinationCode,
  });

  @override
  ConsumerState<TravelRequirementsSheet> createState() =>
      _TravelRequirementsSheetState();
}

class _TravelRequirementsSheetState extends ConsumerState<TravelRequirementsSheet> {
  TravelRequirementsResult? _data;
  bool _loading = true;
  String? _error;
  bool _downloading = false;
  String? _downloadError;

  BookingRepository get _repo =>
      BookingRepository(ref.read(apiClientProvider));

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    final result = await _repo.getTravelRequirements(
      nationality: widget.nationalityCode,
      destination: widget.destinationCode,
    );
    if (!mounted) return;
    result.fold(
      (failure) => setState(() {
        _loading = false;
        _error = failure.message;
      }),
      (data) => setState(() {
        _loading = false;
        _data = data;
      }),
    );
  }

  Future<void> _download() async {
    final data = _data;
    if (data == null || _downloading) return;
    setState(() {
      _downloading = true;
      _downloadError = null;
    });
    final result = await _repo.downloadTravelRequirements(
      nationality: widget.nationalityCode,
      destination: widget.destinationCode,
    );
    if (!mounted) return;
    await result.fold(
      (failure) async {
        if (!mounted) return;
        setState(() {
          _downloading = false;
          _downloadError = failure.message;
        });
      },
      (bytes) async {
        try {
          final fileName =
              'Katisha-Travel-Requirements-${data.nationalityCode}-to-${data.destinationCode}.pdf';
          await ref.read(fileServiceProvider).saveAndShare(
                bytes: bytes,
                fileName: fileName,
                mimeType: 'application/pdf',
                subject: 'Katisha Travel Requirements',
              );
          if (!mounted) return;
          setState(() => _downloading = false);
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Travel requirements PDF saved.'),
              behavior: SnackBarBehavior.floating,
            ),
          );
        } catch (e) {
          if (!mounted) return;
          setState(() {
            _downloading = false;
            _downloadError = 'Could not save the PDF: $e';
          });
        }
      },
    );
  }

  Future<void> _copyLink(String url) async {
    await Clipboard.setData(ClipboardData(text: url));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Official website link copied.'),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  Color _visaColor(String visa) {
    switch (visa) {
      case 'No':
        return const Color(0xFF15803D);
      case 'Free':
        return const Color(0xFF059669);
      default:
        return const Color(0xFFB45309);
    }
  }

  Color _visaBg(String visa) {
    switch (visa) {
      case 'No':
        return const Color(0xFFDCFCE7);
      case 'Free':
        return const Color(0xFFD1FAE5);
      default:
        return const Color(0xFFFEF3C7);
    }
  }

  String _visaLabel(String visa) {
    switch (visa) {
      case 'No':
        return 'No';
      case 'Free':
        return 'Free';
      default:
        return 'Yes - visa required';
    }
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final maxHeight = media.size.height * 0.92;

    return Container(
      constraints: BoxConstraints(maxHeight: maxHeight),
      decoration: const BoxDecoration(
        color: AppColors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(height: 10),
            Container(
              width: 42,
              height: 4,
              decoration: BoxDecoration(
                color: AppColors.border,
                borderRadius: BorderRadius.circular(4),
              ),
            ),
            _buildHeader(context),
            Flexible(child: _buildBody()),
            _buildFooter(),
          ],
        ),
      ),
    );
  }

  Widget _buildHeader(BuildContext context) {
    final data = _data;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 14, 12, 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(
                      Icons.description_outlined,
                      size: 14,
                      color: AppColors.primary,
                    ),
                    const SizedBox(width: 6),
                    Text(
                      'TRAVEL REQUIREMENTS',
                      style: AppTypography.labelSmall.copyWith(
                        color: AppColors.primary,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 1.1,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  data == null
                      ? 'Your travel requirements'
                      : '${data.nationalityFlag} ${data.nationalityName}  →  ${data.destinationFlag} ${data.destinationName}',
                  style: AppTypography.headlineSmall.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                if (data != null) ...[
                  const SizedBox(height: 4),
                  Text(
                    '${data.groupUsedLabel}${data.isException ? ' · nationality-specific rule' : ''} · Rules reviewed ${data.lastReviewedAt}',
                    style: AppTypography.bodySmall.copyWith(
                      color: AppColors.textSub,
                    ),
                  ),
                ],
              ],
            ),
          ),
          IconButton(
            onPressed: () => Navigator.of(context).pop(),
            icon: const Icon(Icons.close_rounded),
            color: AppColors.textSub,
            tooltip: 'Close',
          ),
        ],
      ),
    );
  }

  Widget _buildBody() {
    if (_loading) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 64),
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              CircularProgressIndicator(strokeWidth: 2.5, color: AppColors.primary),
              SizedBox(height: 14),
              Text(
                'Checking the requirements for your trip...',
                style: TextStyle(fontSize: 13, color: AppColors.textSub),
              ),
            ],
          ),
        ),
      );
    }
    if (_error != null) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 48, horizontal: 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.error_outline_rounded, color: AppColors.warning, size: 34),
            const SizedBox(height: 10),
            Text(
              _error!,
              textAlign: TextAlign.center,
              style: AppTypography.bodyMedium.copyWith(color: AppColors.textSub),
            ),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: _load,
              style: FilledButton.styleFrom(
                backgroundColor: AppColors.primary,
                foregroundColor: AppColors.white,
              ),
              child: const Text('Try again'),
            ),
          ],
        ),
      );
    }
    final data = _data!;
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
      shrinkWrap: true,
      children: [
        if (data.verify) ...[
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: const Color(0xFFFEF3C7),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: const Color(0xFFFDE68A)),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(Icons.warning_amber_rounded, size: 17, color: Color(0xFFB45309)),
                const SizedBox(width: 8),
                Expanded(
                  child: RichText(
                    text: TextSpan(
                      style: const TextStyle(
                        fontSize: 12.5,
                        height: 1.4,
                        color: Color(0xFF78350F),
                      ),
                      children: const [
                        TextSpan(text: 'Some details for this route are marked '),
                        TextSpan(
                          text: '[VERIFY]',
                          style: TextStyle(fontWeight: FontWeight.w700),
                        ),
                        TextSpan(
                          text:
                              ' because sources conflicted or rules may change. Confirm on the official website before you travel.',
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
        ],
        _itemCard(
          number: 1,
          label: 'Passport',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                data.passport,
                style: AppTypography.bodyMedium.copyWith(
                  fontWeight: FontWeight.w600,
                  height: 1.4,
                ),
              ),
              if (data.passportNote.isNotEmpty) ...[
                const SizedBox(height: 6),
                Text(
                  data.passportNote,
                  style: AppTypography.bodySmall.copyWith(
                    color: AppColors.textSub,
                    height: 1.35,
                  ),
                ),
              ],
            ],
          ),
        ),
        _itemCard(
          number: 2,
          label: 'Visa needed?',
          child: Align(
            alignment: Alignment.centerLeft,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: BoxDecoration(
                color: _visaBg(data.visaNeeded),
                borderRadius: BorderRadius.circular(20),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (data.visaNeeded == 'No')
                    Padding(
                      padding: const EdgeInsets.only(right: 4),
                      child: Icon(Icons.check_rounded, size: 15, color: _visaColor(data.visaNeeded)),
                    ),
                  Text(
                    _visaLabel(data.visaNeeded),
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                      color: _visaColor(data.visaNeeded),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        _itemCard(
          number: 3,
          label: 'How to get it',
          child: Text(
            data.howToGet,
            style: AppTypography.bodyMedium.copyWith(
              fontWeight: FontWeight.w600,
              height: 1.4,
            ),
          ),
        ),
        _itemCard(
          number: 4,
          label: 'Amount (USD unless stated)',
          icon: Icons.account_balance_wallet_outlined,
          child: Text(
            data.amount,
            style: AppTypography.bodyMedium.copyWith(
              fontWeight: FontWeight.w600,
              height: 1.4,
            ),
          ),
        ),
        _itemCard(
          number: 5,
          label: 'Yellow fever certificate',
          icon: Icons.vaccines_outlined,
          child: Align(
            alignment: Alignment.centerLeft,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: BoxDecoration(
                color: data.yellowFever == 'Required'
                    ? const Color(0xFFFEE2E2)
                    : const Color(0xFFDBEAFE),
                borderRadius: BorderRadius.circular(20),
              ),
              child: Text(
                data.yellowFever == 'Required' ? 'Required' : 'Recommended',
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w700,
                  color: data.yellowFever == 'Required'
                      ? const Color(0xFFB91C1C)
                      : const Color(0xFF1D4ED8),
                ),
              ),
            ),
          ),
        ),
        if (data.notes.isNotEmpty) ...[
          const SizedBox(height: 4),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: AppColors.white,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: AppColors.border),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'COUNTRY NOTES',
                  style: AppTypography.labelSmall.copyWith(
                    color: AppColors.textSub,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.8,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  data.notes,
                  style: AppTypography.bodySmall.copyWith(
                    color: AppColors.textSub,
                    height: 1.45,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
        ],
        if (data.alsoCarry.isNotEmpty) ...[
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: AppColors.white,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: AppColors.border),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'ALSO CARRY',
                  style: AppTypography.labelSmall.copyWith(
                    color: AppColors.textSub,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.8,
                  ),
                ),
                const SizedBox(height: 8),
                ...data.alsoCarry.map(
                  (item) => Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Padding(
                          padding: EdgeInsets.only(top: 2),
                          child: Icon(Icons.check_rounded, size: 15, color: AppColors.primary),
                        ),
                        const SizedBox(width: 7),
                        Expanded(
                          child: Text(
                            item,
                            style: AppTypography.bodySmall.copyWith(height: 1.35),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
        ],
        if (data.yellowFeverAdvice.isNotEmpty) ...[
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 2),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Padding(
                  padding: EdgeInsets.only(top: 1),
                  child: Icon(Icons.verified_user_outlined, size: 14, color: AppColors.primary),
                ),
                const SizedBox(width: 7),
                Expanded(
                  child: Text(
                    data.yellowFeverAdvice,
                    style: AppTypography.bodySmall.copyWith(
                      color: AppColors.textSub,
                      height: 1.4,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
        ],
        if (data.officialUrl.isNotEmpty) ...[
          InkWell(
            onTap: () => _copyLink(data.officialUrl),
            borderRadius: BorderRadius.circular(12),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              decoration: BoxDecoration(
                color: AppColors.primaryLight.withValues(alpha: 0.55),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: AppColors.primary.withValues(alpha: 0.25)),
              ),
              child: Row(
                children: [
                  const Icon(Icons.open_in_new_rounded, size: 16, color: AppColors.primary),
                  const SizedBox(width: 9),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'OFFICIAL WEBSITE',
                          style: AppTypography.labelSmall.copyWith(
                            color: AppColors.primaryDark,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.6,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          data.officialUrl,
                          style: AppTypography.bodySmall.copyWith(
                            color: AppColors.primaryDark,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const Icon(Icons.copy_rounded, size: 16, color: AppColors.primaryDark),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
        ],
        Container(
          padding: const EdgeInsets.all(13),
          decoration: BoxDecoration(
            color: const Color(0xFFFFF7ED),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: const Color(0xFFFDBA74)),
          ),
          child: Text(
            data.disclaimer,
            style: const TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              height: 1.4,
              color: Color(0xFF7C2D12),
            ),
          ),
        ),
      ],
    );
  }

  Widget _itemCard({
    required int number,
    required String label,
    required Widget child,
    IconData? icon,
  }) {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(13),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.border),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 26,
            height: 26,
            alignment: Alignment.center,
            decoration: const BoxDecoration(
              color: AppColors.primary,
              shape: BoxShape.circle,
            ),
            child: Text(
              '$number',
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: AppColors.white,
              ),
            ),
          ),
          const SizedBox(width: 11),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    if (icon != null) ...[
                      Icon(icon, size: 12, color: AppColors.textSub),
                      const SizedBox(width: 4),
                    ],
                    Expanded(
                      child: Text(
                        label.toUpperCase(),
                        style: AppTypography.labelSmall.copyWith(
                          color: AppColors.textSub,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.7,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                child,
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFooter() {
    final data = _data;
    return Padding(
      padding: EdgeInsets.fromLTRB(
        20,
        10,
        20,
        12 + MediaQuery.of(context).padding.bottom * 0.2,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (_downloadError != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(
                children: [
                  const Icon(Icons.error_outline_rounded, size: 14, color: AppColors.error),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      _downloadError!,
                      style: const TextStyle(fontSize: 12, color: AppColors.error),
                    ),
                  ),
                ],
              ),
            ),
          SizedBox(
            width: double.infinity,
            height: 48,
            child: FilledButton.icon(
              onPressed: data == null || _downloading ? null : _download,
              style: FilledButton.styleFrom(
                backgroundColor: AppColors.primary,
                foregroundColor: AppColors.white,
                disabledBackgroundColor: AppColors.border,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              icon: _downloading
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: AppColors.white,
                      ),
                    )
                  : const Icon(Icons.download_rounded, size: 18),
              label: Text(
                _downloading ? 'Preparing PDF...' : 'Download requirements (PDF)',
                style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
