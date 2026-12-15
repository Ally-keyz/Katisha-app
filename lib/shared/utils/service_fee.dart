/// Katisha Ticket Pricing Engine - client mirror.
///
/// MUST stay identical to `frontend/src/utils/serviceFee.ts` and
/// `server/src/utils/serviceFee.ts` (the backend is the source of truth for the
/// amount actually charged). The mobile wizard mirrors the same engine so the
/// price shown matches exactly what is charged and what the web shows.
///
/// Currency is RWF. The customer pays `totalPrice` as a DEPOSIT; pawaPay takes
/// a deposit fee out of that total; the operator is paid EXACTLY the ticket
/// price (a PAYOUT) and pawaPay takes a payout fee for that. Whatever is left
/// must be at least our service fee (3.5% of the ticket value):
///
///   totalPrice - depositFee - ticketPrice (operator) - payoutFee >= serviceFee
///
/// Because the deposit fee is charged on the whole total, the total is divided
/// by (1 - depositRate) instead of just adding a percentage.
///
/// MONEY RULES (never change):
///  - service_fee = round_half_up(T * serviceFeeRate); never discounted/waived.
///  - operator_payout is always exactly T; never more, never less.
///  - processing_fee = totalPrice - T - serviceFee (covers deposit + payout).
///
/// GROUP DISCOUNT (multi-ticket bookings):
///  - When booking more than 2 tickets (seats >= 3), a 5% discount is applied to
///    the total amount to be paid.
///  - The discount is capped so it NEVER eats the transaction processing fee and
///    NEVER eliminates our income: after discount we must still cover the full
///    deposit + payout costs AND keep a positive service fee (at least 1 RWF).
///    If 5% is not fully safe, only the safe portion is applied.
library;

import 'dart:math';

/// pawaPay/MTN/Airtel network labels.
enum Mno { mtn, airtel }

/// Coerce an unknown network label to a supported MNO (defaults to MTN).
Mno normalizeMno(String? value) =>
    (value ?? '').trim().toUpperCase() == 'AIRTEL' ? Mno.airtel : Mno.mtn;

/// Map a stored payment method ('mom' | 'airtel' | 'mpesa' ...) to its network.
Mno mnoFromPaymentMethod(String? method) =>
    normalizeMno((method ?? '').toLowerCase() == 'airtel' ? 'AIRTEL' : 'MTN');

/// Round half up to the nearest whole RWF.
int roundHalfUp(num value) => (value + 0.5).floor();

// -- CONFIG - mirror of `TICKET_PRICING` in server/web serviceFee.ts ------
//   deposit_rate : MTN = 2.1% MTN + 1% pawaPay = 3.1%
//                  AIRTEL = 1.5% Airtel + 1% pawaPay = 2.5%
//   payout_fixed : MTN = 60 RWF, AIRTEL = 0 RWF
//   payout_rate  : MTN = 1%, AIRTEL = 1%
const double _serviceFeeRate = 0.035;
const double _mtnDepositRate = 0.031;
const double _airtelDepositRate = 0.025;
const double _payoutRate = 0.01; // both networks
const double _mtnPayoutFixed = 60;
const double _airtelPayoutFixed = 0;

/// Group discount: applies when booking more than 2 tickets.
const int groupDiscountMinSeats = 3;
const double groupDiscountRate = 0.05;

/// Extra fee (RWF) added when a seat is reserved and paid in cash at the station.
const int cashReservationFee = 1000;

/// Service fee = 3.5% of the ticket value, rounded half up.
int serviceFeeFor(num ticketPrice) => roundHalfUp(ticketPrice * _serviceFeeRate);

/// Deterministic quote for a booking.
class TicketQuote {
  final int ticketPrice;
  final int serviceFee;
  final int processingFee;
  final int totalPrice;
  final Mno depositMno;
  final Mno payoutMno;
  final int seats;
  final int discount;
  final int totalBeforeDiscount;

  const TicketQuote({
    required this.ticketPrice,
    required this.serviceFee,
    required this.processingFee,
    required this.totalPrice,
    required this.depositMno,
    required this.payoutMno,
    required this.seats,
    required this.discount,
    required this.totalBeforeDiscount,
  });
}

/// Full deterministic quote. [ticketPrice] is the operator's total payable for
/// the booking (unit price * seats). Throws when the price is missing/<= 0.
///
/// When [seats] >= 3 a 5% group discount is applied to the total, capped so
/// transaction costs are fully covered and we still earn (service fee kept > 0).
TicketQuote ticketQuote({
  required int ticketPrice,
  String? depositMno,
  String? payoutMno,
  int seats = 0,
}) {
  if (ticketPrice <= 0) {
    throw ArgumentError.value(ticketPrice, 'ticketPrice', 'invalid ticket_price');
  }

  final normalizedSeats = max(0, seats);
  final deposit = normalizeMno(depositMno);
  final payout = normalizeMno(payoutMno);

  final serviceFee = serviceFeeFor(ticketPrice);
  final operatorPayout = ticketPrice;
  final payoutFee = (payout == Mno.mtn ? _mtnPayoutFixed : _airtelPayoutFixed) +
      _payoutRate * ticketPrice;
  final depositRate =
      deposit == Mno.mtn ? _mtnDepositRate : _airtelDepositRate;

  // Gross up so the deposit fee (charged on the whole total) still leaves the
  // full service fee intact.
  var totalPrice =
      ((ticketPrice + serviceFee + payoutFee) / (1 - depositRate)).ceil();
  var processingFee = totalPrice - ticketPrice - serviceFee;

  // Mandatory settlement check: bump the total by 1 RWF until the deposit and
  // payout fees can never eat into the service fee.
  var depositFee = depositRate * totalPrice;
  var serviceFeeKept = totalPrice - depositFee - operatorPayout - payoutFee;
  var guard = 0;
  while (serviceFeeKept < serviceFee && guard < 1000) {
    totalPrice += 1;
    processingFee = totalPrice - ticketPrice - serviceFee;
    depositFee = depositRate * totalPrice;
    serviceFeeKept = totalPrice - depositFee - operatorPayout - payoutFee;
    guard += 1;
  }

  final totalBeforeDiscount = totalPrice;
  var discount = 0;

  // Group discount: 5% off the total for > 2 tickets, only when safe.
  // Safe = after discount we still cover all transaction costs (deposit + payout)
  // and still earn a positive amount (service fee kept >= 1 RWF).
  if (normalizedSeats >= groupDiscountMinSeats) {
    final requestedDiscount = roundHalfUp(totalBeforeDiscount * groupDiscountRate);
    // Minimum total that covers ticket + payout fee + deposit fee and leaves >= 1 RWF earning.
    final minSafeTotal =
        ((ticketPrice + payoutFee + 1) / (1 - depositRate)).ceil();
    final maxSafeDiscount = max(0, totalBeforeDiscount - minSafeTotal);
    discount = min(requestedDiscount, maxSafeDiscount);

    if (discount > 0) {
      totalPrice = totalBeforeDiscount - discount;
      processingFee = totalPrice - ticketPrice - serviceFee;
      depositFee = depositRate * totalPrice;
      serviceFeeKept = totalPrice - depositFee - operatorPayout - payoutFee;

      // Safety re-check: never allow tx costs to be eaten or earning to vanish.
      if (serviceFeeKept < 1 || processingFee < 0) {
        // Roll back discount entirely if something slipped through.
        totalPrice = totalBeforeDiscount;
        processingFee = totalPrice - ticketPrice - serviceFee;
        depositFee = depositRate * totalPrice;
        serviceFeeKept = totalPrice - depositFee - operatorPayout - payoutFee;
        discount = 0;
      }
    }
  }

  return TicketQuote(
    ticketPrice: ticketPrice,
    serviceFee: serviceFee,
    processingFee: processingFee,
    totalPrice: totalPrice,
    depositMno: deposit,
    payoutMno: payout,
    seats: normalizedSeats,
    discount: discount,
    totalBeforeDiscount: totalBeforeDiscount,
  );
}
