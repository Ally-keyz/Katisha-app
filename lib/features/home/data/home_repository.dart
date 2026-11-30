import 'package:dartz/dartz.dart';
import 'package:dio/dio.dart';

import '../../../core/error/failures.dart';
import '../../../core/network/api_client.dart';
import '../../../shared/models/route_model.dart';

/// Repository for city/location and route-highlight data used on the home screen.
/// City data comes from the backend's /data/districts and /data/east-africa-cities
/// endpoints; route highlights use the public /routes listing.
class HomeRepository {
  static const List<String> rwandaDistricts = [
    'Kigali',
    'Huye',
    'Musanze',
    'Rubavu',
    'Muhanga',
    'Byumba',
    'Kibuye',
    'Gisenyi',
    'Cyangugu',
    'Kibungo',
    'Nyanza',
    'Gitarama',
    'Kamonyi',
    'Ngoma',
    'Bugesera',
    'Gatsibo',
    'Nyagatare',
    'Gicumbi',
    'Rulindo',
    'Burera',
    'Nyaruguru',
    'Nyamagabe',
    'Nyaruzengwa',
    'Ruhango',
    'Musanze',
    'Nyabihu',
    'Ngororero',
    'Rusizi',
    'Karongi',
    'Nyamasheke',
  ];

  static const List<String> eastAfricaCities = [
    'Nairobi',
    'Mombasa',
    'Kampala',
    'Dar es Salaam',
    'Arusha',
    'Juba',
    'Bujumbura',
    'Kigali',
  ];

  static List<String> get allCities => [...rwandaDistricts, ...eastAfricaCities];

  final ApiClient _apiClient;

  const HomeRepository(this._apiClient);

  /// Active routes used for the promotions and popular-route sections.
  ///
  /// The public listing is already filtered to active routes by the server, so
  /// no auth token is required. A generous limit keeps the curated corridors
  /// in the result while staying within the server's 100-route cap.
  Future<Either<Failure, List<RouteModel>>> getActiveRoutes({
    int limit = 100,
  }) async {
    try {
      final response = await _apiClient.get(
        '/routes',
        queryParameters: {'limit': limit},
      );
      final body = response.data;
      final list = body is Map<String, dynamic>
          ? (body['routes'] as List<dynamic>? ??
              body['data'] as List<dynamic>? ??
              [])
          : body as List<dynamic>? ?? [];
      final routes = list
          .map((r) => RouteModel.fromJson(r as Map<String, dynamic>))
          // Only cross-border routes are bookable in the mobile wizard.
          .where((r) => r.status == 'active' && r.type == 'east_africa')
          .toList();
      return Right(routes);
    } on DioException catch (e) {
      return Left(ApiClient.mapDioError(e));
    } catch (e) {
      return Left(ServerFailure(e.toString()));
    }
  }
}
