import 'dart:typed_data';

import 'package:dartz/dartz.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

import '../../../core/error/failures.dart';
import '../../../core/network/api_client.dart';
import '../../../shared/models/booking_model.dart';
import '../../../shared/models/booking_response.dart';
import '../../../shared/models/payment_options_model.dart';
import '../../../shared/models/route_model.dart';
import '../../../shared/models/travel_requirement_model.dart';

class BookingRepository {
  final ApiClient _apiClient;

  BookingRepository(this._apiClient);

  Future<Either<Failure, List<RouteModel>>> searchRoutes(
    String origin,
    String destination,
  ) async {
    try {
      final response = await _apiClient.get(
        '/routes/search',
        queryParameters: {'origin': origin, 'destination': destination},
      );
      final data = response.data;
      final list = data is Map<String, dynamic>
          ? (data['routes'] as List<dynamic>? ??
              data['data'] as List<dynamic>? ??
              [])
          : data as List<dynamic>? ?? [];
      final routes = list
          .map((r) => RouteModel.fromJson(r as Map<String, dynamic>))
          .toList();
      return Right(routes);
    } on DioException catch (e) {
      return Left(ApiClient.mapDioError(e));
    } catch (e) {
      return Left(ServerFailure(e.toString()));
    }
  }

  /// Countries, mobile-money providers and currencies enabled on pawaPay,
  /// plus the FX table used to show the fare in the traveller's currency.
  Future<Either<Failure, PaymentOptions>> getPaymentOptions({
    String? country,
    String? phone,
  }) async {
    try {
      final response = await _apiClient.get(
        '/bookings/payment-options',
        queryParameters: {
          if (country != null && country.isNotEmpty) 'country': country,
          if (phone != null && phone.isNotEmpty) 'phone': phone,
        },
      );
      return Right(
        PaymentOptions.fromJson(response.data as Map<String, dynamic>),
      );
    } on DioException catch (e) {
      return Left(ApiClient.mapDioError(e));
    } catch (e) {
      return Left(ServerFailure(e.toString()));
    }
  }

  Future<Either<Failure, Map<String, dynamic>>> createBooking(
    Map<String, dynamic> data,
  ) async {
    try {
      final response = await _apiClient.post('/bookings', data: data);
      final result = response.data as Map<String, dynamic>;
      return Right(result);
    } on DioException catch (e) {
      return Left(ApiClient.mapDioError(e));
    } catch (e) {
      return Left(ServerFailure(e.toString()));
    }
  }

  Future<Either<Failure, Map<String, dynamic>>> createGuestBooking(
    Map<String, dynamic> data,
  ) async {
    try {
      final response = await _apiClient.post('/bookings/guest', data: data);
      final result = response.data as Map<String, dynamic>;
      return Right(result);
    } on DioException catch (e) {
      return Left(ApiClient.mapDioError(e));
    } catch (e) {
      return Left(ServerFailure(e.toString()));
    }
  }

  /// Nationality options (with flags and groups) for the booking wizard.
  Future<Either<Failure, List<NationalityOption>>> getTravelOptions() async {
    try {
      final response = await _apiClient.get('/travel-requirements/options');
      final data = response.data;
      final raw = data is Map<String, dynamic>
          ? (data['nationalities'] as List<dynamic>? ?? const [])
          : const <dynamic>[];
      final list = raw
          .whereType<Map>()
          .map((e) => NationalityOption.fromJson(
                Map<String, dynamic>.from(e),
              ))
          .toList();
      return Right(list);
    } on DioException catch (e) {
      return Left(ApiClient.mapDioError(e));
    } catch (e) {
      return Left(ServerFailure(e.toString()));
    }
  }

  /// Travel requirements for a nationality (ISO2) travelling to a destination
  /// country (ISO2).
  Future<Either<Failure, TravelRequirementsResult>> getTravelRequirements({
    required String nationality,
    required String destination,
  }) async {
    try {
      final response = await _apiClient.get(
        '/travel-requirements/lookup',
        queryParameters: {'nationality': nationality, 'destination': destination},
      );
      final data = response.data;
      if (data is! Map) {
        return Left(ServerFailure('Could not load travel requirements'));
      }
      return Right(
        TravelRequirementsResult.fromJson(Map<String, dynamic>.from(data)),
      );
    } on DioException catch (e) {
      return Left(ApiClient.mapDioError(e));
    } catch (e) {
      return Left(ServerFailure(e.toString()));
    }
  }

  /// All nationality-group travel requirements for a destination country.
  Future<Either<Failure, DestinationTravelRequirements>>
  getDestinationTravelRequirements(String destination) async {
    try {
      final response = await _apiClient.get(
        '/travel-requirements/destination',
        queryParameters: {'destination': destination},
      );
      final data = response.data;
      if (data is! Map) {
        return Left(ServerFailure('Could not load travel requirements'));
      }
      return Right(
        DestinationTravelRequirements.fromJson(
          Map<String, dynamic>.from(data),
        ),
      );
    } on DioException catch (e) {
      return Left(ApiClient.mapDioError(e));
    } catch (e) {
      return Left(ServerFailure(e.toString()));
    }
  }

  /// Downloads the printable travel-requirements PDF. Without a nationality
  /// the server returns the all-nationalities sheet for the destination.
  Future<Either<Failure, Uint8List>> downloadTravelRequirements({
    required String destination,
    String? nationality,
  }) async {
    try {
      final response = await _apiClient.downloadBytes(
        '/travel-requirements/download',
        queryParameters: {
          'destination': destination,
          if (nationality != null && nationality.isNotEmpty)
            'nationality': nationality,
        },
      );
      final data = response.data;
      if (data == null || data.isEmpty) {
        return Left(ServerFailure('Could not download the travel requirements'));
      }
      return Right(Uint8List.fromList(data));
    } on DioException catch (e) {
      return Left(ApiClient.mapDioError(e));
    } catch (e) {
      return Left(ServerFailure(e.toString()));
    }
  }

  Future<Either<Failure, BookingResponse>> getUserBookings(
    int page,
    int limit, {
    String? status,
  }) async {
    try {
      final queryParams = <String, dynamic>{
        'page': page,
        'limit': limit,
      };
      if (status != null) queryParams['status'] = status;

      final response = await _apiClient.get(
        '/bookings',
        queryParameters: queryParams,
      );
      final result = BookingResponse.fromJson(
          response.data as Map<String, dynamic>);
      return Right(result);
    } on DioException catch (e) {
      return Left(ApiClient.mapDioError(e));
    } catch (e) {
      return Left(ServerFailure(e.toString()));
    }
  }

  Future<Either<Failure, Booking>> getBooking(String id) async {
    try {
      final response = await _apiClient.get('/bookings/$id');
      final body = response.data as Map<String, dynamic>;
      // The API interceptor unwraps { ok, data }, so `body` is
      // { booking: {...}, ticket: {...} } — not the booking itself.
      final bookingMap = body['booking'] is Map<String, dynamic>
          ? body['booking'] as Map<String, dynamic>
          : body;
      final booking = Booking.fromJson(bookingMap);
      return Right(booking);
    } on DioException catch (e) {
      return Left(ApiClient.mapDioError(e));
    } catch (e) {
      return Left(ServerFailure(e.toString()));
    }
  }

  /// Tracks a booking by its public reference code. Unlike [getBooking], this
  /// endpoint is unauthenticated and actively verifies the pawaPay collection
  /// server-side, flipping the booking to paid/failed so polling resolves.
  Future<Either<Failure, Booking>> trackBooking(String referenceCode) async {
    try {
      final response = await _apiClient.get(
        '/bookings/track/$referenceCode',
      );
      final data = response.data as Map<String, dynamic>;
      final bookingMap = data['booking'] is Map<String, dynamic>
          ? data['booking'] as Map<String, dynamic>
          : data;
      final booking = Booking.fromJson(bookingMap);
      return Right(booking);
    } on DioException catch (e) {
      return Left(ApiClient.mapDioError(e));
    } catch (e) {
      return Left(ServerFailure(e.toString()));
    }
  }

  /// Lightweight payment-status-only poll. Returns just paymentStatus and
  /// status — much smaller payload than [trackBooking] for rapid polling.
  Future<Either<Failure, ({String paymentStatus, String status})>> trackBookingStatus(String referenceCode) async {
    try {
      final response = await _apiClient.get(
        '/bookings/track/$referenceCode/status',
      );
      final data = response.data as Map<String, dynamic>;
      return Right((
        paymentStatus: data['paymentStatus'] as String? ?? 'processing',
        status: data['status'] as String? ?? 'pending',
      ));
    } on DioException catch (e) {
      return Left(ApiClient.mapDioError(e));
    } catch (e) {
      return Left(ServerFailure(e.toString()));
    }
  }

  Future<Either<Failure, Booking>> cancelBooking(String id) async {
    try {
      final response = await _apiClient.patch('/bookings/$id/cancel');
      final booking =
          Booking.fromJson(response.data as Map<String, dynamic>);
      return Right(booking);
    } on DioException catch (e) {
      return Left(ApiClient.mapDioError(e));
    } catch (e) {
      return Left(ServerFailure(e.toString()));
    }
  }

  /// Abandon (but do not cancel) an unpaid booking so its seats are released.
  Future<Either<Failure, Booking>> abandonBooking(String id) async {
    try {
      final response = await _apiClient.post('/bookings/$id/abandon');
      final booking =
          Booking.fromJson(response.data as Map<String, dynamic>);
      return Right(booking);
    } on DioException catch (e) {
      return Left(ApiClient.mapDioError(e));
    } catch (e) {
      return Left(ServerFailure(e.toString()));
    }
  }

  Future<Either<Failure, Map<String, dynamic>>> viewTicket(
    String bookingId,
  ) async {
    try {
      final response = await _apiClient.get('/bookings/$bookingId/ticket');
      final result = response.data as Map<String, dynamic>;
      return Right(result);
    } on DioException catch (e) {
      return Left(ApiClient.mapDioError(e));
    } catch (e) {
      return Left(ServerFailure(e.toString()));
    }
  }

  Future<Either<Failure, List<String>>> getTakenSeats(
    String agencyId,
    String travelDate,
    String travelTime,
  ) async {
    try {
      final response = await _apiClient.get(
        '/bookings/taken-seats',
        queryParameters: {
          'agencyId': agencyId,
          'travelDate': travelDate,
          'travelTime': travelTime,
        },
      );
      final data = response.data;
      final seats = data is Map<String, dynamic>
          ? (data['takenSeats'] as List<dynamic>? ?? data['seats'] as List<dynamic>? ?? [])
          : data as List<dynamic>? ?? [];
      return Right(seats.map((s) => s as String).toList());
    } on DioException catch (e) {
      return Left(ApiClient.mapDioError(e));
    } catch (e) {
      return Left(ServerFailure(e.toString()));
    }
  }
}
