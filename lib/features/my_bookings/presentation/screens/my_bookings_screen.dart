import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:go_router/go_router.dart';
import 'package:cached_network_image/cached_network_image.dart';
import '../../../../core/error/failures.dart';
import '../../../../core/network/api_client.dart';
import '../../../../core/network/media_url.dart';
import '../../../../core/network/socket_service.dart';
import '../../../../core/platform/local_ticket_store.dart';
import '../../../../core/platform/platform_providers.dart';
import '../../../../core/platform/screen_security.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/widgets/katisha_app_bar.dart';
import '../../../../l10n/app_localizations.dart';
import '../../../../shared/models/booking_model.dart';
import '../../../../shared/widgets/travel_requirements_sheet.dart';
import '../../data/my_bookings_repository.dart';

final _myBookingsRepoProvider = Provider<MyBookingsRepository>((ref) {
  return MyBookingsRepository(ref.read(apiClientProvider));
});

/// How close to the end of the list the user must scroll before the next page
/// is requested.
const double _loadMoreThreshold = 400;

/// User's bookings screen - shows only non-expired, active bookings.
class MyBookingsScreen extends ConsumerStatefulWidget {
  const MyBookingsScreen({super.key});

  @override
  ConsumerState<MyBookingsScreen> createState() => _MyBookingsScreenState();
}

class _MyBookingsScreenState extends ConsumerState<MyBookingsScreen> {
  int _page = 1;
  bool _hasMore = true;
  List<Booking> _bookings = [];
  bool _loading = false;
  String? _error;
  StreamSubscription<SocketEvent>? _socketSub;

  /// Coalesces bursts of socket events (an agent issuing five tickets emits
  /// five events) into one refresh instead of five full page requests.
  Timer? _reloadDebounce;

  MyBookingsRepository get _repo => ref.read(_myBookingsRepoProvider);

  @override
  void initState() {
    super.initState();
    _fetchBookings();
    // The agent can issue the physical ticket while this list is on screen;
    // refresh as soon as the ticket/payment state changes.
    _socketSub = ref.read(socketServiceProvider).onEvent.listen((event) {
      const relevant = {
        'ticket_uploaded',
        'booking_status',
        'booking_ready',
        'booking_issued',
      };
      if (!relevant.contains(event.name)) return;
      _reloadDebounce?.cancel();
      _reloadDebounce = Timer(const Duration(milliseconds: 450), () {
        if (!mounted || _loading) return;
        unawaited(_fetchBookings(refresh: true, silent: true));
      });
    });
  }

  @override
  void dispose() {
    _reloadDebounce?.cancel();
    _socketSub?.cancel();
    super.dispose();
  }

  bool _isNonExpired(Booking b) {
    if (b.status == 'cancelled' || b.status == 'rejected') return false;
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    if (b.travelDate == null) return false;
    final travelDate = DateTime(
      b.travelDate!.year,
      b.travelDate!.month,
      b.travelDate!.day,
    );
    return !travelDate.isBefore(today);
  }

  /// Paid tickets are visible straight away: confirmed bookings show the
  /// system receipt while the agent prepares the physical ticket, and issued
  /// bookings show the ticket/proof. Confirmed cash-at-station reservations
  /// remain "pending" until paid at the station but must appear in My Trips too.
  bool _isTicketVisible(Booking b) {
    if (b.status != 'issued' && b.status != 'confirmed') return false;
    if (b.status == 'issued' || b.paymentStatus == 'paid') return true;
    return b.paymentChannel == 'cash_at_station' && b.paymentStatus == 'pending';
  }

  /// Requests the next page once the user is within [_loadMoreThreshold] pixels
  /// of the end of the list. [_fetchBookings] guards against overlapping
  /// requests, so scroll spam can't stack pages.
  bool _onScroll(ScrollNotification notification) {
    if (notification.metrics.axis != Axis.vertical) return false;
    if (!_hasMore || _loading || _error != null) return false;
    if (notification.metrics.pixels <
        notification.metrics.maxScrollExtent - _loadMoreThreshold) {
      return false;
    }
    _page++;
    unawaited(_fetchBookings());
    return false;
  }

  Future<void> _fetchBookings({
    bool refresh = false,
    bool silent = false,
  }) async {
    // Never stack requests: without this the scroll listener could re-enter
    // this method while a slow page is still in flight.
    if (_loading && !refresh) return;
    if (refresh) {
      setState(() {
        _page = 1;
        _hasMore = true;
        // A socket-driven refresh keeps the current list on screen until the
        // fresh page arrives, so the issued ticket swaps in without a flash.
        if (!silent) {
          _bookings = [];
          _loading = true;
        }
      });
    } else {
      setState(() => _loading = true);
    }

    // If the user is not signed in, don't hit the API (it would return a
    // "session expired" error and leave the screen spinning); just show the
    // tickets cached locally so guests still see anything they booked.
    if (!ref.read(apiClientProvider).isAuthenticated) {
      final localStore = ref.read(localTicketStoreProvider);
      final cached = await localStore.getCachedBookings();
      if (!mounted) return;
      final cachedBookings = cached
          .map((json) => Booking.fromJson(json))
          .where((b) => _isTicketVisible(b) && _isNonExpired(b))
          .toList();
      setState(() {
        _bookings = cachedBookings;
        _hasMore = false;
        _loading = false;
        _error = null;
      });
      return;
    }

    final result = await _repo.getMyBookings(_page, 50);
    if (!mounted) return;
    result.fold(
      (failure) async {
        // Offline fallback: show tickets cached locally so the list still works
        // without internet.
        final localStore = ref.read(localTicketStoreProvider);
        final cached = await localStore.getCachedBookings();
        if (!mounted) return;
        final cachedBookings = cached
            .map((json) => Booking.fromJson(json))
            .where((b) => _isTicketVisible(b) && _isNonExpired(b))
            .toList();
        if (cachedBookings.isNotEmpty) {
          setState(() {
            _bookings = cachedBookings;
            _hasMore = false;
            _loading = false;
            _error = null;
          });
        } else {
          setState(() {
            // A session/auth failure just means we can't reach the user's
            // bookings (e.g. no session from a prior guest booking). We show the
            // empty "no tickets yet" state with a Make a Booking button instead of
            // a blocking error, matching the web frontend behaviour for users who
            // register when purchasing a ticket.
            _error = failure is AuthFailure ? null : failure.message;
            _loading = false;
          });
        }
      },
      (response) async {
        final nonExpired = response.bookings
            .where((b) => _isTicketVisible(b) && _isNonExpired(b))
            .toList();
        setState(() {
          if (_page == 1) {
            _bookings = nonExpired;
          } else {
            _bookings = [..._bookings, ...nonExpired];
          }
          _hasMore = _page < response.pages;
          _loading = false;
          _error = null;
        });

        // Persist and pre-download tickets in the background so the list
        // renders immediately instead of blocking on disk writes / downloads.
        //
        // Resolve every provider before the unawaited block: it spans several
        // awaits, and reading `ref` from it after the screen is disposed trips
        // Riverpod's "Cannot use `ref` after the widget was disposed" assert.
        final localStore = ref.read(localTicketStoreProvider);
        final api = ref.read(apiClientProvider);
        final bookingJson = {
          for (final booking in response.bookings)
            booking.id: _bookingToJson(booking),
        };
        unawaited(() async {
          // One index write for the whole page instead of one per booking.
          await localStore.cacheBookings(bookingJson);
          await _preCacheTicketImages(api, localStore, response.bookings);
          // Badges are refreshed by the socket handler in main.dart; doing it
          // here re-parsed both stores again for every page.
        }());
      },
    );
  }

  /// Downloads any ticket images not yet stored locally, so they are available
  /// offline and never exposed in the gallery or public file manager.
  Future<void> _preCacheTicketImages(
    ApiClient api,
    LocalTicketStore store,
    List<Booking> bookings,
  ) async {
    // Read the URL index once for the page instead of twice per booking.
    final cachedUrls = await store.getTicketImageUrls();
    final saved = <String, String>{};

    for (final booking in bookings) {
      // The agent's photo of the physical ticket is the real ticket once it
      // exists; the system-generated image is only the pre-issue fallback.
      final proofUrl = booking.ticketProofImage;
      final primaryUrl = (proofUrl != null && proofUrl.isNotEmpty)
          ? proofUrl
          : booking.ticketImage;
      if (primaryUrl == null || primaryUrl.isEmpty) continue;

      // A matching URL means the file was saved successfully before.
      if (cachedUrls[booking.id] == primaryUrl) continue;
      try {
        final response = await api.downloadBytes(
          resolveMediaUrl(primaryUrl) ?? primaryUrl,
        );
        final data = response.data;
        if (data is List<int>) {
          final path = await store.saveTicketImage(
            booking.id,
            Uint8List.fromList(data),
          );
          if (path != null) saved[booking.id] = primaryUrl;
        }
      } catch (_) {}
    }

    await store.setTicketImageUrls(saved);
  }

  Map<String, dynamic> _bookingToJson(Booking booking) {
    return {
      'id': booking.id,
      'referenceCode': booking.referenceCode,
      'origin': booking.origin,
      'destination': booking.destination,
      'pickupPoint': booking.pickupPoint,
      'travelDate': booking.travelDate?.toIso8601String(),
      'travelTime': booking.travelTime,
      'seats': booking.seats,
      'seatNumbers': booking.seatNumbers,
      'status': booking.status,
      'paymentStatus': booking.paymentStatus,
      'paymentMethod': booking.paymentMethod,
      'paymentProvider': booking.paymentProvider,
      'paymentCountry': booking.paymentCountry,
      'paymentCurrency': booking.paymentCurrency,
      'paymentAmount': booking.paymentAmount,
      'paymentChannel': booking.paymentChannel,
      'fxRate': booking.fxRate,
      'ticketImage': booking.ticketImage,
      'receiptImage': booking.receiptImage,
      'ticketProofImage': booking.ticketProofImage,
      'ticketProofUploadedAt': booking.ticketProofUploadedAt?.toIso8601String(),
      'agentSeen': booking.agentSeen,
      'readyAt': booking.readyAt?.toIso8601String(),
      'agency': booking.agency != null
          ? {'id': booking.agency!.id, 'name': booking.agency!.name}
          : null,
      'totalAmount': booking.totalAmount,
    };
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: KatishaAppBar(title: l10n.translate('my_bookings')),
      body: _buildBody(l10n),
    );
  }

  Widget _buildBody(AppLocalizations l10n) {
    if (_loading && _bookings.isEmpty) {
      return const Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              width: 28,
              height: 28,
              child: CircularProgressIndicator(strokeWidth: 2.5),
            ),
            SizedBox(height: 16),
            Text(
              'Loading your trips...',
              style: TextStyle(
                fontSize: 14,
                color: Color(0xFF6B7280),
                fontWeight: FontWeight.w400,
              ),
            ),
          ],
        ),
      );
    }

    if (_error != null && _bookings.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 32),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(
                width: 64,
                height: 64,
                decoration: BoxDecoration(
                  color: const Color(0xFFFEE2E2),
                  borderRadius: BorderRadius.circular(16),
                ),
                child: const Icon(
                  Icons.error_outline_rounded,
                  size: 32,
                  color: Color(0xFFDC2626),
                ),
              ),
              const SizedBox(height: 20),
              const Text(
                'Something went wrong',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                  color: Color(0xFF111827),
                ),
              ),
              const SizedBox(height: 6),
              Text(
                _error!,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 13,
                  color: Color(0xFF6B7280),
                  height: 1.5,
                ),
              ),
              const SizedBox(height: 24),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: () => _fetchBookings(refresh: true),
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.primary,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  child: Text(l10n.translate('retry')),
                ),
              ),
            ],
          ),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Booking count pill
        if (_bookings.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 4),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: AppColors.primary.withOpacity(0.08),
                borderRadius: BorderRadius.circular(20),
              ),
              child: Text(
                '${_bookings.length} upcoming ${_bookings.length == 1 ? 'trip' : 'trips'}',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: AppColors.primary,
                ),
              ),
            ),
          ),

        Expanded(
          child: _bookings.isEmpty
              ? _buildEmptyState(l10n)
              : RefreshIndicator(
                  onRefresh: () => _fetchBookings(refresh: true),
                  color: AppColors.primary,
                  strokeWidth: 2,
                  child: NotificationListener<ScrollNotification>(
                    onNotification: _onScroll,
                    child: ListView.builder(
                      padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
                      itemCount:
                          _bookings.length + (_hasMore && !_loading ? 1 : 0),
                      itemBuilder: (context, index) {
                        if (index == _bookings.length) {
                          // The fetch is triggered from [_onScroll], never from
                          // here: `_fetchBookings` calls `setState` synchronously
                          // and incrementing `_page` mutates state, both of
                          // which are illegal during the build phase.
                          return const Padding(
                            padding: EdgeInsets.symmetric(vertical: 20),
                            child: Center(
                              child: SizedBox(
                                width: 24,
                                height: 24,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              ),
                            ),
                          );
                        }
                        final booking = _bookings[index];
                        return _BookingCard(booking: booking);
                      },
                    ),
                  ),
                ),
        ),
      ],
    );
  }

  Widget _buildEmptyState(AppLocalizations l10n) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 40),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              width: 80,
              height: 80,
              decoration: BoxDecoration(
                color: const Color(0xFFF1F5F9),
                borderRadius: BorderRadius.circular(20),
              ),
              child: const Icon(
                Icons.confirmation_num_outlined,
                size: 36,
                color: Color(0xFF94A3B8),
              ),
            ),
            const SizedBox(height: 20),
            Text(
              l10n.translate('no_bookings'),
              style: const TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w600,
                color: Color(0xFF111827),
              ),
            ),
            const SizedBox(height: 6),
            Text(
              l10n.translate('no_tickets_subtitle'),
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 13,
                color: Color(0xFF9CA3AF),
                height: 1.5,
              ),
            ),
            const SizedBox(height: 28),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: () => context.go('/home'),
                style: FilledButton.styleFrom(
                  backgroundColor: AppColors.primary,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
                child: Text(l10n.translate('book_your_ticket')),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// --- Status helpers ------------------------------------------------------------

Color _statusFgColor(String status) {
  switch (status) {
    case 'issued':
    case 'confirmed':
      return const Color(0xFF15803D);
    case 'pending':
      return const Color(0xFFB45309);
    case 'cancelled':
    case 'rejected':
      return const Color(0xFFB91C1C);
    default:
      return const Color(0xFF6B7280);
  }
}

Color _statusBgColor(String status) {
  switch (status) {
    case 'issued':
    case 'confirmed':
      return const Color(0xFFDCFCE7);
    case 'pending':
      return const Color(0xFFFEF3C7);
    case 'cancelled':
    case 'rejected':
      return const Color(0xFFFEE2E2);
    default:
      return const Color(0xFFF1F5F9);
  }
}

String _statusLabel(String status) {
  switch (status) {
    case 'issued':
      return 'Issued';
    case 'confirmed':
      return 'Confirmed';
    case 'pending':
      return 'Pending';
    case 'cancelled':
      return 'Cancelled';
    case 'rejected':
      return 'Rejected';
    default:
      return status;
  }
}

// --- Booking Card -------------------------------------------------------------

/// Shared across all cards: `DateFormat` parses its pattern and resolves locale
/// symbols on construction, so building one per card per frame was a
/// measurable cost in a scrolling list.
final _cardDateFormat = DateFormat('EEE, d MMM yyyy');

class _BookingCard extends StatelessWidget {
  final Booking booking;

  const _BookingCard({required this.booking});

  void _showTicketModal(BuildContext context) {
    Navigator.of(context).push(
      PageRouteBuilder(
        opaque: false,
        barrierDismissible: true,
        barrierColor: Colors.black.withOpacity(0.88),
        pageBuilder: (context, animation, secondaryAnimation) {
          return _TicketModal(booking: booking);
        },
        transitionsBuilder: (context, animation, secondaryAnimation, child) {
          // Curve the raw value instead of wrapping in a `CurvedAnimation`:
          // a CurvedAnimation registers a status listener on its parent and is
          // never disposed when the route is popped, leaking a listener per
          // ticket preview opened.
          return AnimatedBuilder(
            animation: animation,
            child: child,
            builder: (context, child) {
              final t = Curves.easeOutCubic.transform(animation.value);
              return Opacity(
                opacity: t,
                child: Transform.scale(scale: 0.95 + 0.05 * t, child: child),
              );
            },
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final dateStr = booking.travelDate != null
        ? _cardDateFormat.format(booking.travelDate!)
        : 'â€”';
    final isIssued = booking.status == 'issued';
    final isCashPending =
        booking.paymentStatus == 'pending' &&
        (booking.paymentChannel == 'cash_at_station' ||
            booking.paymentMethod == 'cash');
    final status = booking.status;

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: AppColors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.border, width: 1),
      ),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          onTap: () => _showTicketModal(context),
          borderRadius: BorderRadius.circular(12),
          splashColor: AppColors.primary.withOpacity(0.04),
          highlightColor: AppColors.primary.withOpacity(0.02),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Top row: Route + Status badge
                Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    // Origin ? Destination
                    Expanded(
                      child: Row(
                        children: [
                          Flexible(
                            child: Text(
                              booking.origin,
                              style: const TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w700,
                                color: Color(0xFF111827),
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 8),
                            child: Icon(
                              Icons.arrow_forward_rounded,
                              size: 14,
                              color: const Color(0xFF9CA3AF),
                            ),
                          ),
                          Flexible(
                            child: Text(
                              booking.destination,
                              style: const TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w700,
                                color: Color(0xFF111827),
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 10),
                    // Status badge
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: _statusBgColor(status),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        _statusLabel(status),
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: _statusFgColor(status),
                          letterSpacing: 0.2,
                        ),
                      ),
                    ),
                  ],
                ),

                if (isCashPending) ...[
                  const SizedBox(height: 8),
                  const Row(
                    children: [
                      Icon(
                        Icons.schedule_rounded,
                        size: 14,
                        color: Color(0xFFB45309),
                      ),
                      SizedBox(width: 5),
                      Expanded(
                        child: Text(
                          'Waiting for payment on arrival',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: Color(0xFFB45309),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],

                const SizedBox(height: 14),

                // Divider
                const Divider(height: 1, color: Color(0xFFF3F4F6)),

                const SizedBox(height: 14),

                // Meta row: date, seats, agency
                Wrap(
                  spacing: 16,
                  runSpacing: 8,
                  children: [
                    _MetaChip(
                      icon: Icons.calendar_today_rounded,
                      label:
                          '$dateStr${booking.travelTime != null && booking.travelTime!.isNotEmpty ? ' Â· ${booking.travelTime}' : ''}',
                    ),
                    _MetaChip(
                      icon: Icons.event_seat_rounded,
                      label:
                          '${booking.seats} seat${booking.seats > 1 ? 's' : ''}',
                    ),
                    if (booking.agency != null &&
                        booking.agency!.name.isNotEmpty)
                      _MetaChip(
                        icon: Icons.directions_bus_rounded,
                        label: booking.agency!.name,
                      ),
                  ],
                ),

                // View the issued ticket, or the system receipt while the
                // agent is still preparing the physical ticket.
                const SizedBox(height: 14),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: () => _showTicketModal(context),
                    icon: Icon(
                      isIssued
                          ? Icons.qr_code_rounded
                          : Icons.receipt_long_rounded,
                      size: 15,
                    ),
                    label: Text(
                      isIssued ? l10n.translate('view_ticket') : 'View receipt',
                    ),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AppColors.primary,
                      side: BorderSide(
                        color: AppColors.primary.withOpacity(0.4),
                        width: 1,
                      ),
                      padding: const EdgeInsets.symmetric(vertical: 10),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(8),
                      ),
                      textStyle: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// --- Meta chip ----------------------------------------------------------------

class _MetaChip extends StatelessWidget {
  final IconData icon;
  final String label;

  const _MetaChip({required this.icon, required this.label});

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 13, color: const Color(0xFF9CA3AF)),
        const SizedBox(width: 5),
        Text(
          label,
          style: const TextStyle(
            fontSize: 12,
            color: Color(0xFF6B7280),
            fontWeight: FontWeight.w500,
          ),
        ),
      ],
    );
  }
}

// --- Ticket Modal -------------------------------------------------------------

class _TicketModal extends ConsumerStatefulWidget {
  final Booking booking;

  const _TicketModal({required this.booking});

  @override
  ConsumerState<_TicketModal> createState() => _TicketModalState();
}

class _TicketModalState extends ConsumerState<_TicketModal> {
  String? _localImagePath;

  bool get _isPayOnArrival =>
      widget.booking.paymentChannel == 'cash_at_station' ||
      widget.booking.paymentMethod == 'cash';

  @override
  void initState() {
    super.initState();
    ScreenSecurity.enable();
    _resolveLocalImage();
  }

  @override
  void dispose() {
    ScreenSecurity.disable();
    super.dispose();
  }

  Future<void> _resolveLocalImage() async {
    final store = ref.read(localTicketStoreProvider);
    final isCash = _isPayOnArrival;
    final proofUrl = isCash ? null : widget.booking.ticketProofImage;
    final primaryUrl = isCash
        ? widget.booking.receiptImage
        : (proofUrl != null && proofUrl.isNotEmpty)
        ? proofUrl
        : widget.booking.ticketImage;

    final path = await store.getTicketImagePath(widget.booking.id);
    final cachedUrl = await store.getTicketImageUrl(widget.booking.id);
    if (!mounted) return;
    // The cached file is only good while it matches the image the booking now
    // points at (the agent's issued ticket replaces the system one, and a cash
    // receipt replaces a previously cached ticket).
    if (path != null && cachedUrl == primaryUrl) {
      setState(() => _localImagePath = path);
      return;
    }

    if (primaryUrl == null || primaryUrl.isEmpty) {
      if (path != null && !isCash) setState(() => _localImagePath = path);
      return;
    }

    // Download the current image into app-private storage so the modal works
    // offline too.
    try {
      final api = ref.read(apiClientProvider);
      final response = await api.downloadBytes(
        resolveMediaUrl(primaryUrl) ?? primaryUrl,
      );
      final data = response.data;
      if (data is List<int>) {
        final saved = await store.saveTicketImage(
          widget.booking.id,
          Uint8List.fromList(data),
        );
        await store.setTicketImageUrl(widget.booking.id, primaryUrl);
        if (saved != null && mounted) {
          setState(() => _localImagePath = saved);
        }
      }
    } catch (_) {
      // Fall back to whatever is already cached (never an old ticket image for
      // a pay-on-arrival receipt).
      if (path != null && mounted && (!isCash || cachedUrl == primaryUrl)) {
        setState(() => _localImagePath = path);
      }
    }
  }

  Widget _buildModalImageLoad() {
    return SizedBox(
      height: 280,
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(
              width: 32,
              height: 32,
              child: CircularProgressIndicator(
                strokeWidth: 2.5,
                color: AppColors.primary,
              ),
            ),
            const SizedBox(height: 12),
            Text(
              'Loading ticket...',
              style: TextStyle(fontSize: 13, color: AppColors.textSub),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildModalImageError() {
    return Container(
      height: 280,
      color: AppColors.surface,
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 56,
              height: 56,
              decoration: BoxDecoration(
                color: AppColors.primaryLight,
                shape: BoxShape.circle,
              ),
              child: const Icon(
                Icons.broken_image_rounded,
                size: 28,
                color: AppColors.primary,
              ),
            ),
            const SizedBox(height: 12),
            Text(
              'Ticket unavailable',
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: AppColors.textSub,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'Tap to dismiss',
              style: TextStyle(fontSize: 12, color: AppColors.textMuted),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final screenSize = MediaQuery.of(context).size;
    final isPayOnArrival = _isPayOnArrival;

    final hasTravelRequirements =
        (widget.booking.nationalityCode ?? '').isNotEmpty &&
        (widget.booking.destinationCountryCode ?? '').isNotEmpty;

    // Pay-on-arrival receipts are taller and text-dense, so give them nearly
    // the full screen and allow pinch-to-zoom for readability. Leave room for
    // the travel-requirements button when the booking carries nationality and
    // destination country.
    final ticketWidth = screenSize.width * (isPayOnArrival ? 0.96 : 0.88);
    final ticketHeight = screenSize.height *
        (isPayOnArrival
            ? (hasTravelRequirements ? 0.78 : 0.9)
            : (hasTravelRequirements ? 0.66 : 0.78));
    final pixelWidth =
        (ticketWidth * MediaQuery.of(context).devicePixelRatio).round();

    final localImagePath = _localImagePath;
    final hasLocalImage = localImagePath != null && localImagePath.isNotEmpty;
    final proofUrl = isPayOnArrival ? null : widget.booking.ticketProofImage;
    final ticketImage = isPayOnArrival
        ? widget.booking.receiptImage
        : (proofUrl != null && proofUrl.isNotEmpty)
        ? proofUrl
        : widget.booking.ticketImage;
    final imageWidget = hasLocalImage
        ? Image.file(
            File(localImagePath),
            fit: BoxFit.fitWidth,
            alignment: Alignment.topCenter,
            cacheWidth: pixelWidth,
            errorBuilder: (_, __, ___) => _buildModalImageLoad(),
          )
        : CachedNetworkImage(
            imageUrl: resolveMediaUrl(ticketImage) ?? '',
            fit: BoxFit.fitWidth,
            alignment: Alignment.topCenter,
            memCacheWidth: pixelWidth,
            placeholder: (_, __) => _buildModalImageLoad(),
            errorWidget: (_, __, ___) => _buildModalImageError(),
          );

    return GestureDetector(
      onTap: () => Navigator.of(context).pop(),
      behavior: HitTestBehavior.opaque,
      child: Scaffold(
        backgroundColor: Colors.transparent,
        body: SafeArea(
          child: Stack(
            fit: StackFit.expand,
            children: [
              // Centered ticket
              Center(
                child: GestureDetector(
                  onTap: () {},
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      // Ticket container with shadow
                      Container(
                        width: ticketWidth,
                        constraints: BoxConstraints(maxHeight: ticketHeight),
                        decoration: BoxDecoration(
                          color: AppColors.white,
                          borderRadius: BorderRadius.circular(20),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withOpacity(0.4),
                              blurRadius: 32,
                              offset: const Offset(0, 8),
                            ),
                          ],
                        ),
                        clipBehavior: Clip.antiAlias,
                        child: isPayOnArrival
                            ? InteractiveViewer(
                                minScale: 1,
                                maxScale: 4,
                                child: imageWidget,
                              )
                            : imageWidget,
                      ),

                      if (!isPayOnArrival) ...[
                        const SizedBox(height: 16),
                        // Instruction label with better visibility
                        Container(
                          width: ticketWidth,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 20,
                            vertical: 14,
                          ),
                          decoration: BoxDecoration(
                            color: AppColors.white,
                            borderRadius: BorderRadius.circular(12),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withOpacity(0.15),
                                blurRadius: 16,
                                offset: const Offset(0, 4),
                              ),
                            ],
                          ),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Container(
                                width: 28,
                                height: 28,
                                decoration: BoxDecoration(
                                  color: AppColors.primaryLight,
                                  shape: BoxShape.circle,
                                ),
                                child: const Icon(
                                  Icons.info_outline_rounded,
                                  size: 14,
                                  color: AppColors.primary,
                                ),
                              ),
                              const SizedBox(width: 10),
                              Flexible(
                                child: Text(
                                  AppLocalizations.of(
                                    context,
                                  ).translate('show_ticket_officer'),
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    color: AppColors.text,
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                    height: 1.3,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                      if (hasTravelRequirements) ...[
                        const SizedBox(height: 14),
                        SizedBox(
                          width: ticketWidth,
                          height: 46,
                          child: OutlinedButton.icon(
                            onPressed: () => showTravelRequirementsSheet(
                              context,
                              nationalityCode: widget.booking.nationalityCode!,
                              destinationCode:
                                  widget.booking.destinationCountryCode!,
                            ),
                            style: OutlinedButton.styleFrom(
                              backgroundColor: AppColors.white,
                              foregroundColor: AppColors.primary,
                              side: BorderSide(
                                color: AppColors.primary.withValues(alpha: 0.4),
                              ),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                              textStyle: const TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            icon: const Icon(
                              Icons.description_outlined,
                              size: 18,
                            ),
                            label: const Text('View travel requirements'),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),

              // Close button - top right
              Positioned(
                top: 8,
                right: 12,
                child: GestureDetector(
                  onTap: () => Navigator.of(context).pop(),
                  child: Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: AppColors.white,
                      borderRadius: BorderRadius.circular(12),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withOpacity(0.2),
                          blurRadius: 8,
                          offset: const Offset(0, 2),
                        ),
                      ],
                    ),
                    child: const Icon(
                      Icons.close_rounded,
                      size: 20,
                      color: Color(0xFF374151),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
