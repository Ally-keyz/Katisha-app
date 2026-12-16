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

/// Opens the all-nationalities travel requirements sheet for a destination.
Future<void> showTravelRequirementsSheet(
  BuildContext context, {
  required String destinationCode,
  String? nationalityCode,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    barrierColor: Colors.black.withValues(alpha: 0.62),
    builder: (_) => TravelRequirementsSheet(
      destinationCode: destinationCode,
    ),
  );
}

class TravelRequirementsSheet extends ConsumerStatefulWidget {
  final String destinationCode;

  const TravelRequirementsSheet({
    super.key,
    required this.destinationCode,
  });

  @override
  ConsumerState<TravelRequirementsSheet> createState() =>
      _TravelRequirementsSheetState();
}

class _TravelRequirementsSheetState
    extends ConsumerState<TravelRequirementsSheet> {
  DestinationTravelRequirements? _data;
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
    final result = await _repo.getDestinationTravelRequirements(
      widget.destinationCode,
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
              'Katisha-Travel-Requirements-${data.destinationCode}-all-nationalities.pdf';
          await ref.read(fileServiceProvider).saveAndShare(
                bytes: bytes,
                fileName: fileName,
                mimeType: 'application/pdf',
                subject: 'Katisha Travel Requirements - ${data.destinationName}',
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

  String _visaLabel(String visa, bool payOnArrival) {
    switch (visa) {
      case 'No':
        return 'No';
      case 'Free':
        return 'Free';
      default:
        return payOnArrival
            ? 'Yes — pay on arrival'
            : 'Yes — apply before travel';
    }
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final maxHeight = media.size.height * 0.9;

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
      padding: const EdgeInsets.fromLTRB(20, 12, 10, 10),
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
                      'TRAVEL REQUIREMENTS · ALL NATIONALITIES',
                      style: AppTypography.labelSmall.copyWith(
                        color: AppColors.primary,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.9,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  data == null
                      ? 'Travel requirements'
                      : '${data.destinationFlag} ${data.destinationName}',
                  style: AppTypography.headlineSmall.copyWith(
                    fontWeight: FontWeight.w700,
                    height: 1.25,
                  ),
                ),
                if (data != null) ...[
                  const SizedBox(height: 4),
                  Text(
                    'Requirements by nationality group · Rules reviewed ${data.lastReviewedAt}',
                    style: AppTypography.bodySmall.copyWith(
                      color: AppColors.textSub,
                      height: 1.35,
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
              CircularProgressIndicator(
                strokeWidth: 2.5,
                color: AppColors.primary,
              ),
              SizedBox(height: 14),
              Text(
                'Loading travel requirements...',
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
            const Icon(
              Icons.error_outline_rounded,
              color: AppColors.warning,
              size: 34,
            ),
            const SizedBox(height: 10),
            Text(
              _error!,
              textAlign: TextAlign.center,
              style: AppTypography.bodyMedium.copyWith(
                color: AppColors.textSub,
              ),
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
        if (data.hasVerify) ...[
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: const Color(0xFFFEF3C7),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: const [
                Icon(
                  Icons.warning_amber_rounded,
                  size: 17,
                  color: Color(0xFFB45309),
                ),
                SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Rules marked [VERIFY] had conflicting or incomplete sources. Confirm on the official website before you travel.',
                    style: TextStyle(
                      fontSize: 12.5,
                      height: 1.4,
                      color: Color(0xFF78350F),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
        ],
        ...data.groups.map(_buildGroupCard),
        if (data.exceptions.isNotEmpty) ...[
          const SizedBox(height: 4),
          _buildExceptionsCard(data.exceptions),
          const SizedBox(height: 10),
        ],
        if (data.alsoCarry.isNotEmpty) ...[
          _buildAlsoCarryCard(data.alsoCarry),
          const SizedBox(height: 10),
        ],
        if (data.yellowFeverAdvice.isNotEmpty) ...[
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 2),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Padding(
                  padding: EdgeInsets.only(top: 1),
                  child: Icon(
                    Icons.verified_user_outlined,
                    size: 14,
                    color: AppColors.primary,
                  ),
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
              ),
              child: Row(
                children: [
                  const Icon(
                    Icons.open_in_new_rounded,
                    size: 16,
                    color: AppColors.primary,
                  ),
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
                  const Icon(
                    Icons.copy_rounded,
                    size: 16,
                    color: AppColors.primaryDark,
                  ),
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

  Widget _buildGroupCard(TravelGroupRequirement group) {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      group.label,
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                        color: AppColors.text,
                        height: 1.25,
                      ),
                    ),
                    if (group.description.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(
                        group.description,
                        style: AppTypography.bodySmall.copyWith(
                          color: AppColors.textSub,
                          height: 1.35,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              if (group.requirement.verify)
                Container(
                  margin: const EdgeInsets.only(left: 8),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 7,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFEF3C7),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: const Text(
                    'VERIFY',
                    style: TextStyle(
                      fontSize: 9.5,
                      fontWeight: FontWeight.w800,
                      color: Color(0xFFB45309),
                      letterSpacing: 0.4,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 10),
          _buildRuleRows(group.requirement),
        ],
      ),
    );
  }

  Widget _buildExceptionsCard(List<TravelExceptionRequirement> exceptions) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Padding(
                padding: EdgeInsets.only(top: 1),
                child: Icon(
                  Icons.verified_user_outlined,
                  size: 16,
                  color: AppColors.primary,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Nationality-specific exceptions',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                        color: AppColors.text,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'These apply to specific nationalities instead of the group rules above.',
                      style: AppTypography.bodySmall.copyWith(
                        color: AppColors.textSub,
                        height: 1.35,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          ...exceptions.map(
            (ex) => Container(
              margin: const EdgeInsets.only(bottom: 8),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppColors.white,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          ex.nationalityNames,
                          style: const TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w800,
                            color: AppColors.text,
                          ),
                        ),
                      ),
                      if (ex.requirement.verify)
                        const Text(
                          'VERIFY',
                          style: TextStyle(
                            fontSize: 9.5,
                            fontWeight: FontWeight.w800,
                            color: Color(0xFFB45309),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  _buildRuleRows(ex.requirement),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildAlsoCarryCard(List<String> items) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(14),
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
          ...items.map(
            (item) => Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Padding(
                    padding: EdgeInsets.only(top: 2),
                    child: Icon(
                      Icons.check_rounded,
                      size: 15,
                      color: AppColors.primary,
                    ),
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
    );
  }

  Widget _buildRuleRows(TravelRequirementRule rule) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _ruleRow(
          number: 1,
          label: 'Passport',
          child: Text(
            rule.passport,
            style: AppTypography.bodySmall.copyWith(
              fontWeight: FontWeight.w600,
              height: 1.4,
              color: AppColors.text,
            ),
          ),
        ),
        _ruleRow(
          number: 2,
          label: 'Visa needed?',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: _visaBg(rule.visaNeeded),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (rule.visaNeeded == 'No')
                      Padding(
                        padding: const EdgeInsets.only(right: 4),
                        child: Icon(
                          Icons.check_rounded,
                          size: 14,
                          color: _visaColor(rule.visaNeeded),
                        ),
                      ),
                    Text(
                      _visaLabel(rule.visaNeeded, rule.payOnArrival),
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: _visaColor(rule.visaNeeded),
                      ),
                    ),
                  ],
                ),
              ),
              if (rule.visaNeeded == 'Yes' && rule.payOnArrival) ...[
                const SizedBox(height: 5),
                Text(
                  'You can pay for the visa when you arrive — check the amount and conditions below.',
                  style: AppTypography.bodySmall.copyWith(
                    color: AppColors.textSub,
                    height: 1.35,
                  ),
                ),
              ],
            ],
          ),
        ),
        _ruleRow(
          number: 3,
          label: 'How to get it',
          child: Text(
            rule.howToGet,
            style: AppTypography.bodySmall.copyWith(
              fontWeight: FontWeight.w600,
              height: 1.4,
              color: AppColors.text,
            ),
          ),
        ),
        _ruleRow(
          number: 4,
          label: 'Amount (USD unless stated)',
          child: Text(
            rule.amount,
            style: AppTypography.bodySmall.copyWith(
              fontWeight: FontWeight.w600,
              height: 1.4,
              color: AppColors.text,
            ),
          ),
        ),
        _ruleRow(
          number: 5,
          label: 'Yellow fever certificate',
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(
              color: rule.yellowFever == 'Required'
                  ? const Color(0xFFFEE2E2)
                  : const Color(0xFFDBEAFE),
              borderRadius: BorderRadius.circular(20),
            ),
            child: Text(
              rule.yellowFever == 'Required' ? 'Required' : 'Recommended',
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                color: rule.yellowFever == 'Required'
                    ? const Color(0xFFB91C1C)
                    : const Color(0xFF1D4ED8),
              ),
            ),
          ),
        ),
        if (rule.notes.isNotEmpty) ...[
          const SizedBox(height: 2),
          Text(
            rule.notes,
            style: AppTypography.bodySmall.copyWith(
              color: AppColors.textSub,
              height: 1.4,
            ),
          ),
        ],
      ],
    );
  }

  Widget _ruleRow({
    required int number,
    required String label,
    required Widget child,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 9),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 21,
            height: 21,
            margin: const EdgeInsets.only(top: 1),
            alignment: Alignment.center,
            decoration: const BoxDecoration(
              color: AppColors.primary,
              shape: BoxShape.circle,
            ),
            child: Text(
              '$number',
              style: const TextStyle(
                fontSize: 10.5,
                fontWeight: FontWeight.w700,
                color: AppColors.white,
              ),
            ),
          ),
          const SizedBox(width: 9),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label.toUpperCase(),
                  style: AppTypography.labelSmall.copyWith(
                    color: AppColors.textSub,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.6,
                  ),
                ),
                const SizedBox(height: 3),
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
                  const Icon(
                    Icons.error_outline_rounded,
                    size: 14,
                    color: AppColors.error,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      _downloadError!,
                      style: const TextStyle(
                        fontSize: 12,
                        color: AppColors.error,
                      ),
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
                _downloading
                    ? 'Preparing PDF...'
                    : 'Download requirements (PDF)',
                style: const TextStyle(
                  fontSize: 14.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
