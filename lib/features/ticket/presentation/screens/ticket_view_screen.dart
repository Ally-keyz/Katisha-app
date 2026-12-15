import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:intl/intl.dart';
import 'package:cached_network_image/cached_network_image.dart';
import '../../../../core/network/api_client.dart';
import '../../../../core/network/media_url.dart';
import '../../../../core/network/socket_service.dart';
import '../../../../core/platform/local_ticket_store.dart';
import '../../../../core/platform/platform_providers.dart';
import '../../../../core/platform/screen_security.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../../l10n/app_localizations.dart';
import '../../../my_bookings/data/my_bookings_repository.dart';

final _myBookingsRepoProvider = Provider<MyBookingsRepository>((ref) {
  return MyBookingsRepository(ref.read(apiClientProvider));
});

/// Hoisted: constructing a DateFormat parses its pattern, and this ran on every
/// rebuild of the ticket header.
final _travelDateFormat = DateFormat('dd MMM yyyy');

class TicketViewScreen extends ConsumerStatefulWidget {
  final String bookingId;
  const TicketViewScreen({super.key, required this.bookingId});

  @override
  ConsumerState<TicketViewScreen> createState() => _TicketViewScreenState();
}

class _TicketViewScreenState extends ConsumerState<TicketViewScreen> {
  bool _loading = true;
  String? _error;
  String? _imageUrl;
  String? _proofUrl;
  String? _receiptUrl;
  String? _localImagePath;
  bool _downloadingReceipt = false;

  /// The remote URL the cached [localImagePath] was downloaded from. Lets the
  /// screen tell the old system ticket from the agent's issued-ticket photo.
  String? _localImageUrl;
  Map<String, dynamic>? _ticketData;
  StreamSubscription<SocketEvent>? _socketSub;

  /// Coalesces rapid ticket events (status + upload arrive together) into one
  /// reload instead of one network round-trip per event.
  Timer? _reloadDebounce;

  @override
  void initState() {
    super.initState();
    _loadTicket();
    _listenForTicketUpdates();
  }

  @override
  void dispose() {
    _reloadDebounce?.cancel();
    _socketSub?.cancel();
    ScreenSecurity.disable();
    super.dispose();
  }

  /// The agent uploads the physical-ticket photo from the counter. The socket
  /// event lands here immediately so this open screen swaps to the new ticket
  /// without the passenger having to leave and come back.
  void _listenForTicketUpdates() {
    _socketSub = ref.read(socketServiceProvider).onEvent.listen((event) {
      const relevant = {'ticket_uploaded', 'booking_ready', 'booking_status'};
      if (!relevant.contains(event.name)) return;
      final data = event.data;
      if (data is! Map<String, dynamic>) return;
      final id = data['bookingId']?.toString();
      if (id != null && id.isNotEmpty && id != widget.bookingId) return;
      _reloadDebounce?.cancel();
      _reloadDebounce = Timer(const Duration(milliseconds: 450), () {
        if (!mounted) return;
        unawaited(_loadTicket(silent: true, announce: true));
      });
    });
  }

  Future<void> _loadTicket({bool silent = false, bool announce = false}) async {
    if (!silent) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }

    await ScreenSecurity.enable();

    // 1) Show locally cached ticket immediately (works offline).
    final localStore = ref.read(localTicketStoreProvider);
    final snapshot = await localStore.getTicketSnapshot(widget.bookingId);
    final cached = snapshot.booking;
    final localImage = snapshot.imagePath;
    final localImageUrl = snapshot.imageUrl;
    if (!mounted) return;
    if (cached != null && !silent) {
      setState(() {
        _ticketData = cached;
        _localImagePath = localImage;
        _localImageUrl = localImageUrl;
        _proofUrl = cached['ticketProofImage'] as String?;
        _receiptUrl = cached['receiptImage'] as String?;
        _loading = false;
      });
    }

    final hadProof = _proofUrl != null && _proofUrl!.isNotEmpty;

    // 2) Refresh from the network and update the local cache.
    final repo = ref.read(_myBookingsRepoProvider);
    final result = await repo.viewTicket(widget.bookingId);

    if (!mounted) return;

    result.fold(
      (failure) {
        if (_ticketData == null) {
          setState(() {
            _error = failure.message;
            _loading = false;
          });
        }
      },
      (data) async {
        final ticket = data['ticket'] as Map<String, dynamic>?;
        final booking = data['booking'] as Map<String, dynamic>?;
        final imageUrl = ticket?['imageUrl'] as String?;
        final proofUrl = (data['ticketProofImage'] ??
                booking?['ticketProofImage']) as String?;
        final receiptUrl =
            (data['receiptImage'] ?? booking?['receiptImage']) as String?;

        if (booking != null) {
          await localStore.cacheBooking(widget.bookingId, {
            ...booking,
            'receiptImage': receiptUrl,
            'ticketProofImage': proofUrl,
          });
        }

        // Once the agent has issued the physical ticket, that photo is the
        // real ticket: cache it (replacing the system-generated one).
        final primaryUrl = (proofUrl != null && proofUrl.isNotEmpty)
            ? proofUrl
            : imageUrl;
        if (primaryUrl != null &&
            primaryUrl.isNotEmpty &&
            primaryUrl != localImageUrl) {
          unawaited(_downloadPrivateImage(localStore, primaryUrl));
        }

        if (!mounted) return;
        setState(() {
          _imageUrl = imageUrl;
          _proofUrl = proofUrl;
          _receiptUrl = receiptUrl;
          if (booking != null) {
            _ticketData = {
              ...booking,
              'receiptImage': receiptUrl,
              'ticketProofImage': proofUrl,
            };
          }
          _loading = false;
          _error = null;
        });

        if (announce &&
            !hadProof &&
            proofUrl != null &&
            proofUrl.isNotEmpty) {
          ScaffoldMessenger.of(context)
            ..hideCurrentSnackBar()
            ..showSnackBar(
              SnackBar(
                content: const Text(
                  'Your issued ticket is here. The ticket was updated by the agent.',
                ),
                backgroundColor: AppColors.text,
                behavior: SnackBarBehavior.floating,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
                ),
              ),
            );
        }
      },
    );
  }

  /// Downloads the ticket image into the app-private folder so it stays
  /// visible offline and never appears in the gallery or public file manager.
  Future<void> _downloadPrivateImage(
    LocalTicketStore localStore,
    String imageUrl,
  ) async {
    try {
      final api = ref.read(apiClientProvider);
      // Local-storage media comes back as `/uploads/...`; Cloudinary as a full
      // URL. Resolve before downloading, but keep the raw value as the marker
      // so it matches the value the API returns next time.
      final response = await api.downloadBytes(
        resolveMediaUrl(imageUrl) ?? imageUrl,
      );
      final bytes = response.data;
      if (bytes is Uint8List || bytes is List<int>) {
        final path = await localStore.saveTicketImage(
          widget.bookingId,
          Uint8List.fromList(bytes as List<int>),
        );
        await localStore.setTicketImageUrl(widget.bookingId, imageUrl);
        if (path != null && mounted) {
          setState(() {
            _localImagePath = path;
            _localImageUrl = imageUrl;
          });
        }
      }
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);

    return Scaffold(
      backgroundColor: AppColors.white,
      body: Column(
        children: [
          _buildTopBar(l10n),
          Expanded(child: _buildBody(l10n)),
        ],
      ),
    );
  }

  // ── Top Bar ───────────────────────────────────

  Widget _buildTopBar(AppLocalizations l10n) {
    return SafeArea(
      bottom: false,
      child: Container(
        color: AppColors.white,
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.md,
          vertical: AppSpacing.sm,
        ),
        child: Row(
          children: [
            IconButton(
              onPressed: () => context.pop(),
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints.tightFor(
                width: 40,
                height: 40,
              ),
              icon: Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: AppColors.surface,
                  borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
                  border: Border.all(color: AppColors.border),
                ),
                child: Icon(
                  Icons.arrow_back_rounded,
                  size: 18,
                  color: AppColors.textSub,
                ),
              ),
            ),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    l10n.translate('my_ticket'),
                    style: AppTypography.titleMedium,
                  ),
                  const SizedBox(height: 1),
                  Text(
                    l10n.translate('digital_travel_pass'),
                    style: AppTypography.bodySmall.copyWith(
                      color: AppColors.textMuted,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ── Body ──────────────────────────────────────

  Widget _buildBody(AppLocalizations l10n) {
    if (_loading) return _buildLoadingState();

    if (_error != null) return _buildErrorState(l10n);

    final isPayOnArrival =
        _ticketData?['paymentChannel'] == 'cash_at_station' ||
        _ticketData?['paymentMethod'] == 'cash';

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.md,
        AppSpacing.sm,
        AppSpacing.md,
        AppSpacing.xxl,
      ),
      child: Column(
        children: [
          if (!isPayOnArrival) ...[
            _buildTicketImage(),
            const SizedBox(height: AppSpacing.md),
          ],
          if (_ticketData != null) ...[
            _buildStatusBadges(),
            const SizedBox(height: AppSpacing.md),
            _buildTripSummaryCard(l10n),
            const SizedBox(height: AppSpacing.md),
            if (_receiptUrl != null && _receiptUrl!.isNotEmpty) ...[
              _buildReceiptCard(),
              const SizedBox(height: AppSpacing.md),
            ],
            _buildReferenceSection(l10n),
          ],
        ],
      ),
    );
  }

  // ── Loading State ─────────────────────────────

  Widget _buildLoadingState() {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const SizedBox(
            width: 24,
            height: 24,
            child: CircularProgressIndicator(
              strokeWidth: 2.5,
              color: AppColors.primary,
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          Text(
            AppLocalizations.of(context).translate('loading'),
            style: AppTypography.bodySmall.copyWith(
              color: AppColors.textMuted,
            ),
          ),
        ],
      ),
    );
  }

  // ── Error State ───────────────────────────────

  Widget _buildErrorState(AppLocalizations l10n) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.xl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 72,
              height: 72,
              decoration: BoxDecoration(
                color: AppColors.errorBg,
                borderRadius: BorderRadius.circular(AppSpacing.radiusFull),
                border: Border.all(color: AppColors.errorBorder),
              ),
              child: const Icon(
                Icons.error_outline_rounded,
                size: 36,
                color: AppColors.error,
              ),
            ),
            const SizedBox(height: AppSpacing.md),
            Text(
              _error!,
              textAlign: TextAlign.center,
              style: AppTypography.bodyMedium.copyWith(
                color: AppColors.textSub,
              ),
            ),
            const SizedBox(height: AppSpacing.lg),
            FilledButton.icon(
              onPressed: _loadTicket,
              style: FilledButton.styleFrom(
                backgroundColor: AppColors.primary,
                foregroundColor: AppColors.white,
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.lg,
                  vertical: AppSpacing.sm + 2,
                ),
                shape: RoundedRectangleBorder(
                  borderRadius:
                      BorderRadius.circular(AppSpacing.radiusMd),
                ),
              ),
              icon: const Icon(Icons.refresh_rounded, size: 18),
              label: Text(l10n.translate('retry')),
            ),
          ],
        ),
      ),
    );
  }

  // ── Ticket Image ──────────────────────────────

  Widget _buildTicketImage() {
    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: AppColors.white,
        borderRadius: BorderRadius.circular(AppSpacing.radiusXl),
        border: Border.all(color: AppColors.border),
        boxShadow: [
          BoxShadow(
            color: AppColors.text.withAlpha(12),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: _buildTicketImageContent(),
    );
  }

  Widget _buildTicketImageContent() {
    // Decode the ticket at display resolution so a full-page PNG ticket never
    // occupies many MB of decoded memory.
    final decodeWidth =
        (MediaQuery.of(context).size.width *
                MediaQuery.of(context).devicePixelRatio)
            .round();

    final localPath = _localImagePath;
    final hasLocal = localPath != null && localPath.isNotEmpty;
    final proofUrl = _proofUrl != null && _proofUrl!.isNotEmpty
        ? resolveMediaUrl(_proofUrl)
        : null;

    // The agent's photo of the physical ticket wins over the system ticket.
    // When it is already cached it renders from disk (fast + offline); when it
    // has just arrived over the socket it streams in immediately.
    if (proofUrl != null) {
      final cachedMatches = hasLocal && _localImageUrl == _proofUrl;
      if (cachedMatches) {
        return Image.file(
          File(localPath),
          width: double.infinity,
          fit: BoxFit.fitWidth,
          cacheWidth: decodeWidth,
          errorBuilder: (_, __, ___) => _buildQrFallback(),
        );
      }
      return CachedNetworkImage(
        imageUrl: proofUrl,
        width: double.infinity,
        fit: BoxFit.fitWidth,
        memCacheWidth: decodeWidth,
        placeholder: (_, __) => _buildTicketImageLoader(),
        errorWidget: (_, __, ___) => _buildQrFallback(),
      );
    }

    if (hasLocal) {
      return Image.file(
        File(localPath),
        width: double.infinity,
        fit: BoxFit.fitWidth,
        cacheWidth: decodeWidth,
        errorBuilder: (_, __, ___) => _buildQrFallback(),
      );
    }

    final remote = _imageUrl;
    if (remote != null && remote.isNotEmpty) {
      return CachedNetworkImage(
        imageUrl: remote,
        width: double.infinity,
        fit: BoxFit.fitWidth,
        memCacheWidth: decodeWidth,
        placeholder: (_, __) => _buildTicketImageLoader(),
        errorWidget: (_, __, ___) => _buildQrFallback(),
      );
    }

    return _buildQrFallback();
  }

  Widget _buildTicketImageLoader() {
    return const SizedBox(
      height: 200,
      child: Center(
        child: SizedBox(
          width: 24,
          height: 24,
          child: CircularProgressIndicator(
            strokeWidth: 2.5,
            color: AppColors.primary,
          ),
        ),
      ),
    );
  }

  Widget _buildQrFallback() {
    final referenceCode =
        _ticketData?['referenceCode'] ?? widget.bookingId;

    return Container(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.xl),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            padding: const EdgeInsets.all(AppSpacing.md),
            decoration: BoxDecoration(
              color: AppColors.surface,
              borderRadius: BorderRadius.circular(AppSpacing.radiusLg),
              border: Border.all(color: AppColors.border),
            ),
            child: QrImageView(
              data: referenceCode,
              version: QrVersions.auto,
              size: 160,
              backgroundColor: AppColors.white,
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          Text(
            referenceCode,
            style: AppTypography.bodySmall.copyWith(
              color: AppColors.textMuted,
              fontFamily: 'monospace',
            ),
          ),
        ],
      ),
    );
  }

  // ── Status Badges ─────────────────────────────

  Widget _buildStatusBadges() {
    final status = (_ticketData?['status'] as String?) ?? '';
    final paymentStatus =
        (_ticketData?['paymentStatus'] as String?) ?? '';

    return Row(
      children: [
        if (status.isNotEmpty) _buildStatusBadge(status),
        if (status.isNotEmpty && paymentStatus.isNotEmpty)
          const SizedBox(width: AppSpacing.sm),
        if (paymentStatus.isNotEmpty)
          _buildPaymentBadge(paymentStatus),
      ],
    );
  }

  Widget _buildStatusBadge(String status) {
    final normalized = status.toLowerCase();
    final isSuccess = normalized == 'confirmed' || normalized == 'issued';
    final bgColor = isSuccess ? AppColors.successBg : AppColors.primaryLight;
    final textColor =
        isSuccess ? AppColors.statusCompleted : AppColors.primary;
    final borderColor = textColor.withAlpha(60);
    final label = normalized == 'issued' ? 'Ticket issued' : status;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(AppSpacing.radiusFull),
        border: Border.all(color: borderColor),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            isSuccess
                ? Icons.check_circle_rounded
                : Icons.info_outline_rounded,
            size: 12,
            color: textColor,
          ),
          const SizedBox(width: 4),
          Text(
            label.toUpperCase(),
            style: AppTypography.labelSmall.copyWith(
              color: textColor,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.8,
              fontSize: 10,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPaymentBadge(String paymentStatus) {
    final isPaid = paymentStatus.toLowerCase() == 'paid';
    final bgColor =
        isPaid ? AppColors.successBg : AppColors.errorBg;
    final textColor =
        isPaid ? AppColors.statusPaid : AppColors.error;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(AppSpacing.radiusFull),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            isPaid
                ? Icons.payments_rounded
                : Icons.payment_rounded,
            size: 12,
            color: textColor,
          ),
          const SizedBox(width: 4),
          Text(
            paymentStatus.toUpperCase(),
            style: AppTypography.labelSmall.copyWith(
              color: textColor,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.8,
              fontSize: 10,
            ),
          ),
        ],
      ),
    );
  }

  // ── Trip Summary Card ─────────────────────────

  Widget _buildTripSummaryCard(AppLocalizations l10n) {
    final data = _ticketData!;
    final origin = data['origin'] as String? ?? '\u2014';
    final destination = data['destination'] as String? ?? '\u2014';
    final agencyName =
        (data['agency'] as Map<String, dynamic>?)?['name'] as String? ??
            '\u2014';
    final travelDate = data['travelDate'] != null
        ? DateTime.tryParse(data['travelDate'])
        : null;
    final dateStr = travelDate != null
        ? _travelDateFormat.format(travelDate)
        : '\u2014';
    final time = data['travelTime'] as String? ?? '\u2014';
    final seats = '${data['seats'] ?? '\u2014'}';

    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: AppColors.white,
        borderRadius: BorderRadius.circular(AppSpacing.radiusXl),
        border: Border.all(color: AppColors.border),
        boxShadow: [
          BoxShadow(
            color: AppColors.text.withAlpha(8),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      padding: const EdgeInsets.all(AppSpacing.md),
      child: Column(
        children: [
          // Route header
          Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: AppColors.primary,
                  borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
                ),
                child: Icon(
                  Icons.directions_bus_rounded,
                  color: AppColors.white,
                  size: 22,
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '$origin \u2192 $destination',
                      style: AppTypography.titleSmall.copyWith(
                        color: AppColors.text,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      agencyName,
                      style: AppTypography.bodySmall.copyWith(
                        color: AppColors.textSub,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
            ],
          ),

          // Divider
          Padding(
            padding: const EdgeInsets.symmetric(vertical: AppSpacing.md),
            child: Container(
              height: 1,
              color: AppColors.border,
            ),
          ),

          // Details grid
          Row(
            children: [
              Expanded(
                child: _buildDetailColumn(
                  l10n.translate('date'),
                  dateStr,
                ),
              ),
              Expanded(
                child: _buildDetailColumn(
                  l10n.translate('time'),
                  time,
                ),
              ),
              Expanded(
                child: _buildDetailColumn(
                  l10n.translate('seats'),
                  seats,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildDetailColumn(String label, String value) {
    return Column(
      children: [
        Text(
          label.toUpperCase(),
          style: AppTypography.labelSmall.copyWith(
            color: AppColors.textMuted,
            fontSize: 10,
            letterSpacing: 0.5,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          value,
          style: AppTypography.bodyMedium.copyWith(
            color: AppColors.text,
            fontWeight: FontWeight.w600,
          ),
          textAlign: TextAlign.center,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      ],
    );
  }

  // ── Ticket Proof / Receipt ────────────────────

  Widget _buildReceiptCard() {
    final url = resolveMediaUrl(_receiptUrl);
    if (url == null) return const SizedBox.shrink();
    final l10n = AppLocalizations.of(context);

    return Column(
      children: [
        _buildMediaCard(
          icon: Icons.receipt_long_rounded,
          accent: AppColors.primary,
          title: 'Booking receipt',
          subtitle: 'System-generated proof of payment for this booking',
          url: url,
          onTap: () => _showImageDialog(url, 'Booking receipt'),
        ),
        const SizedBox(height: AppSpacing.sm),
        SizedBox(
          width: double.infinity,
          child: FilledButton.icon(
            onPressed: _downloadingReceipt ? null : _downloadReceipt,
            style: FilledButton.styleFrom(
              backgroundColor: AppColors.primary,
              foregroundColor: AppColors.white,
              padding: const EdgeInsets.symmetric(vertical: AppSpacing.md),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
              ),
              textStyle: AppTypography.labelLarge.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            icon: _downloadingReceipt
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: AppColors.white,
                    ),
                  )
                : const Icon(Icons.download_rounded, size: 18),
            label: Text(l10n.translate('download_receipt')),
          ),
        ),
      ],
    );
  }

  /// Downloads the booking receipt and then returns to My Trips.
  Future<void> _downloadReceipt() async {
    final raw = _receiptUrl;
    if (raw == null || raw.isEmpty || _downloadingReceipt) return;
    setState(() => _downloadingReceipt = true);
    try {
      final api = ref.read(apiClientProvider);
      final response = await api.downloadBytes(resolveMediaUrl(raw) ?? raw);
      final bytes = response.data;
      if (bytes == null || bytes.isEmpty) {
        throw Exception('Empty receipt response');
      }
      final reference = (_ticketData?['referenceCode'] ?? widget.bookingId)
          .toString();
      await ref
          .read(fileServiceProvider)
          .saveAndShare(
            bytes: Uint8List.fromList(bytes),
            fileName: 'receipt-$reference.png',
            mimeType: 'image/png',
            subject: 'Katisha receipt',
          );
      if (!mounted) return;
      setState(() => _downloadingReceipt = false);
      context.go('/my-bookings');
    } catch (_) {
      if (!mounted) return;
      setState(() => _downloadingReceipt = false);
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        const SnackBar(content: Text('Could not download the receipt.')),
      );
    }
  }

  /// The `/uploads` route requires a bearer token (or a dashboard referer),
  /// so relative fallback images need the API token attached explicitly.
  Map<String, String>? _imageHeaders() {
    final token = ref.read(apiClientProvider).accessToken;
    if (token == null || token.isEmpty) return null;
    return {'Authorization': 'Bearer $token'};
  }

  Widget _buildMediaCard({
    required IconData icon,
    required Color accent,
    required String title,
    required String subtitle,
    required String url,
    required VoidCallback onTap,
  }) {
    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: AppColors.white,
        borderRadius: BorderRadius.circular(AppSpacing.radiusXl),
        border: Border.all(color: AppColors.border),
        boxShadow: [
          BoxShadow(
            color: AppColors.text.withAlpha(8),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(AppSpacing.radiusXl),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.md),
            child: Row(
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
                  child: CachedNetworkImage(
                    imageUrl: url,
                    width: 52,
                    height: 52,
                    fit: BoxFit.cover,
                    memCacheWidth: 200,
                    httpHeaders: _imageHeaders(),
                    placeholder: (_, __) => Container(
                      width: 52,
                      height: 52,
                      color: AppColors.surfaceVariant,
                    ),
                    errorWidget: (_, __, ___) => Container(
                      width: 52,
                      height: 52,
                      color: accent.withAlpha(20),
                      child: Icon(icon, color: accent, size: 24),
                    ),
                  ),
                ),
                const SizedBox(width: AppSpacing.sm + 2),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(icon, size: 13, color: accent),
                          const SizedBox(width: 4),
                          Expanded(
                            child: Text(
                              title,
                              style: AppTypography.labelMedium.copyWith(
                                color: AppColors.text,
                                fontWeight: FontWeight.w700,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 3),
                      Text(
                        subtitle,
                        style: AppTypography.bodySmall.copyWith(
                          color: AppColors.textSub,
                          fontSize: 11,
                          height: 1.35,
                        ),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
                Icon(
                  Icons.open_in_full_rounded,
                  size: 17,
                  color: AppColors.textMuted,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _showImageDialog(String url, String title) {
    showDialog<void>(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: AppColors.white,
        insetPadding: const EdgeInsets.all(AppSpacing.md),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppSpacing.radiusXl),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.md,
                AppSpacing.sm,
                AppSpacing.sm,
                0,
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(title, style: AppTypography.titleSmall),
                  ),
                  IconButton(
                    onPressed: () => Navigator.pop(ctx),
                    icon: const Icon(Icons.close_rounded, size: 20),
                  ),
                ],
              ),
            ),
            Flexible(
              child: ClipRRect(
                borderRadius: const BorderRadius.vertical(
                  bottom: Radius.circular(AppSpacing.radiusXl),
                ),
                child: InteractiveViewer(
                  maxScale: 4,
                  child: CachedNetworkImage(
                    imageUrl: url,
                    fit: BoxFit.contain,
                    memCacheWidth: 1600,
                    httpHeaders: _imageHeaders(),
                    placeholder: (_, __) => const SizedBox(
                      height: 260,
                      child: Center(
                        child: SizedBox(
                          width: 24,
                          height: 24,
                          child: CircularProgressIndicator(
                            strokeWidth: 2.5,
                            color: AppColors.primary,
                          ),
                        ),
                      ),
                    ),
                    errorWidget: (_, __, ___) => const SizedBox(
                      height: 260,
                      child: Center(
                        child: Text('Could not load the image'),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ── Reference Code ────────────────────────────

  Widget _buildReferenceSection(AppLocalizations l10n) {
    final referenceCode =
        _ticketData?['referenceCode'] ?? widget.bookingId;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.md,
        vertical: AppSpacing.sm + 2,
      ),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
        border: Border.all(color: AppColors.border),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Text(
            '${l10n.translate('reference')}: ',
            style: AppTypography.bodySmall.copyWith(
              color: AppColors.textMuted,
            ),
          ),
          Text(
            referenceCode,
            style: AppTypography.bodyMedium.copyWith(
              color: AppColors.text,
              fontFamily: 'monospace',
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}
