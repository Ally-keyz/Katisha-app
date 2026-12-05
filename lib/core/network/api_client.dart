import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import '../error/failures.dart';

/// Keys used to persist auth tokens locally (stored in secure storage).
const String kAccessTokenKey = 'katisha_access_token';
const String kRefreshTokenKey = 'katisha_refresh_token';

/// Provider for the API client singleton.
final apiClientProvider = Provider<ApiClient>((ref) {
  return ApiClient();
});

/// Centralized HTTP client wrapping [Dio].
///
/// Handles base URL configuration, auth header injection, automatic token
/// refresh on 401, and common error mapping.
class ApiClient {
  late final Dio _dio;
  final FlutterSecureStorage _secureStorage = const FlutterSecureStorage();
  String? _accessToken;
  String? _refreshToken;

  /// One shared refresh call for every request that gets a 401 at the same
  /// time. Without this, parallel screens each rotate the single-use refresh
  /// token and all but one are rejected, which signed agents out mid-session.
  Future<_RefreshResult>? _refreshInFlight;

  /// Marks a request that already used its one post-refresh retry.
  static const String _retriedKey = '_katisha_token_retried';

  ApiClient() {
    _dio = Dio(
      BaseOptions(
        baseUrl: const String.fromEnvironment(
          'API_BASE_URL',
          defaultValue: 'https://api.katisha.today/api',
        ),
        connectTimeout: const Duration(seconds: 10),
        receiveTimeout: const Duration(seconds: 20),
        headers: {'Content-Type': 'application/json'},
      ),
    );

    _dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: _onRequest,
        onResponse: _onResponse,
        onError: _onError,
      ),
    );
    if (kDebugMode) debugPrint('[API] baseUrl=${_dio.options.baseUrl}');
  }

  /// Load persisted tokens into memory on app startup.
  ///
  /// The two reads are independent, so they run concurrently: secure-storage
  /// calls are platform round-trips and reading them one after the other added
  /// their latency to the splash screen. A broken keystore must not block the
  /// app either, so failures fall back to "signed out".
  Future<void> init() async {
    try {
      final tokens = await Future.wait([
        _secureStorage.read(key: kAccessTokenKey),
        _secureStorage.read(key: kRefreshTokenKey),
      ]);
      _accessToken = tokens[0];
      _refreshToken = tokens[1];
    } catch (_) {
      _accessToken = null;
      _refreshToken = null;
    }
  }

  /// Persist tokens both in memory and on disk (secure storage).
  Future<void> setTokens({
    required String accessToken,
    required String refreshToken,
  }) async {
    _accessToken = accessToken;
    _refreshToken = refreshToken;
    await _secureStorage.write(key: kAccessTokenKey, value: accessToken);
    await _secureStorage.write(key: kRefreshTokenKey, value: refreshToken);
  }

  /// Clear all stored tokens (logout).
  Future<void> clearTokens() async {
    _accessToken = null;
    _refreshToken = null;
    await _secureStorage.delete(key: kAccessTokenKey);
    await _secureStorage.delete(key: kRefreshTokenKey);
  }

  String? get accessToken => _accessToken;
  String? get refreshToken => _refreshToken;
  bool get isAuthenticated => _accessToken != null && _accessToken!.isNotEmpty;

  /// Performs a GET request.
  Future<Response<T>> get<T>(
    String path, {
    Map<String, dynamic>? queryParameters,
    Options? options,
  }) {
    return _dio.get<T>(
      path,
      queryParameters: queryParameters,
      options: options,
    );
  }

  /// Performs a POST request.
  Future<Response<T>> post<T>(
    String path, {
    dynamic data,
    Map<String, dynamic>? queryParameters,
    Options? options,
  }) {
    return _dio.post<T>(
      path,
      data: data,
      queryParameters: queryParameters,
      options: options,
    );
  }

  /// Performs a PATCH request.
  Future<Response<T>> patch<T>(
    String path, {
    dynamic data,
    Map<String, dynamic>? queryParameters,
    Options? options,
  }) {
    return _dio.patch<T>(
      path,
      data: data,
      queryParameters: queryParameters,
      options: options,
    );
  }

  /// Performs a PUT request.
  Future<Response<T>> put<T>(
    String path, {
    dynamic data,
    Map<String, dynamic>? queryParameters,
    Options? options,
  }) {
    return _dio.put<T>(
      path,
      data: data,
      queryParameters: queryParameters,
      options: options,
    );
  }

  /// Performs a DELETE request.
  Future<Response<T>> delete<T>(
    String path, {
    dynamic data,
    Map<String, dynamic>? queryParameters,
    Options? options,
  }) {
    return _dio.delete<T>(
      path,
      data: data,
      queryParameters: queryParameters,
      options: options,
    );
  }

  /// Extracts the inner payload from the server envelope `{ ok, message, data }`.
  static Map<String, dynamic> payload(Response response) {
    final body = response.data;
    if (body is Map<String, dynamic>) {
      if (body.containsKey('data') && body['data'] is Map<String, dynamic>) {
        return body['data'] as Map<String, dynamic>;
      }
      return body;
    }
    return {};
  }

  /// Download a file as bytes (for Excel reports, PDFs, etc.).
  Future<Response<List<int>>> downloadBytes(
    String path, {
    Map<String, dynamic>? queryParameters,
  }) {
    return _dio.get<List<int>>(
      path,
      queryParameters: queryParameters,
      options: Options(responseType: ResponseType.bytes),
    );
  }

  // ── Interceptors ──────────────────────────────────────────────────────

  void _onRequest(RequestOptions options, RequestInterceptorHandler handler) {
    if (kDebugMode) debugPrint('[API] → ${options.method} ${options.uri}');
    // Multipart requests must let Dio set the boundary-bearing content type.
    // Leaving the default `application/json` header on a FormData body makes
    // the server fail to parse the file upload.
    if (options.data is FormData) {
      options.headers.remove(Headers.contentTypeHeader);
    }
    if (_accessToken != null && _accessToken!.isNotEmpty) {
      options.headers['Authorization'] = 'Bearer $_accessToken';
    }
    handler.next(options);
  }

  void _onResponse(Response response, ResponseInterceptorHandler handler) {
    if (kDebugMode) {
      debugPrint(
        '[API] ← ${response.statusCode} ${response.requestOptions.method} ${response.requestOptions.uri}',
      );
    }
    // Unwrap the { ok, message, data } envelope so all callers can read
    // response.data['user'] directly without knowing about the wrapper.
    final body = response.data;
    if (body is Map<String, dynamic> &&
        body.containsKey('data') &&
        body['data'] is Map) {
      handler.next(
        Response<dynamic>(
          data: body['data'],
          requestOptions: response.requestOptions,
          statusCode: response.statusCode,
          statusMessage: response.statusMessage,
          redirects: response.redirects,
          extra: response.extra,
        ),
      );
      return;
    }
    handler.next(response);
  }

  Future<void> _onError(
    DioException err,
    ErrorInterceptorHandler handler,
  ) async {
    if (kDebugMode) {
      debugPrint(
        '[API] ✖ ${err.type} ${err.requestOptions.method} ${err.requestOptions.uri} → ${err.message}',
      );
    }

    final options = err.requestOptions;
    final alreadyRetried = options.extra[_retriedKey] == true;
    if (err.response?.statusCode == 401 && !alreadyRetried) {
      final result = await _refreshTokens();
      if (result == _RefreshResult.success) {
        // Retry once with the new access token. The flag prevents a 401 on the
        // retry from starting another refresh loop.
        options.extra[_retriedKey] = true;
        try {
          final retryResponse = await _dio.fetch(options);
          return handler.resolve(retryResponse);
        } on DioException catch (retryError) {
          return handler.next(retryError);
        } catch (_) {
          return handler.next(err);
        }
      }
      if (result == _RefreshResult.rejected) {
        // Only an explicit server rejection clears the session. A timeout or
        // offline refresh attempt keeps the tokens so the agent can continue
        // once the connection returns.
        await clearTokens();
      }
    }
    handler.next(err);
  }

  /// Shares a single refresh across concurrent 401s.
  Future<_RefreshResult> _refreshTokens() {
    final pending = _refreshInFlight;
    if (pending != null) return pending;

    late final Future<_RefreshResult> future;
    future = _performTokenRefresh().whenComplete(() {
      if (identical(_refreshInFlight, future)) _refreshInFlight = null;
    });
    _refreshInFlight = future;
    return future;
  }

  /// Attempts to refresh the access token using the stored refresh token.
  Future<_RefreshResult> _performTokenRefresh() async {
    final token = _refreshToken;
    if (token == null || token.isEmpty) return _RefreshResult.rejected;

    try {
      final response =
          await Dio(
            BaseOptions(
              connectTimeout: const Duration(seconds: 10),
              receiveTimeout: const Duration(seconds: 20),
            ),
          ).post(
            '${_dio.options.baseUrl}/auth/refresh-token',
            data: {'refreshToken': token},
          );
      if (response.statusCode == 200 && response.data != null) {
        // The server wraps in { ok, data: { accessToken, refreshToken } }
        final raw = response.data;
        if (raw is! Map) return _RefreshResult.transient;
        final payload = (raw['data'] as Map?) ?? raw;
        final accessToken = payload['accessToken'];
        final refreshToken = payload['refreshToken'];
        if (accessToken is! String ||
            accessToken.isEmpty ||
            refreshToken is! String ||
            refreshToken.isEmpty) {
          // A malformed 200 means the server is unhealthy, not that this
          // account is signed out.
          return _RefreshResult.transient;
        }
        await setTokens(accessToken: accessToken, refreshToken: refreshToken);
        return _RefreshResult.success;
      }
      return _RefreshResult.transient;
    } on DioException catch (error) {
      final status = error.response?.statusCode;
      // 400/401/403 are the server explicitly rejecting this refresh token
      // (expired, already rotated, or account disabled). Everything else —
      // offline, timeout, 5xx — is temporary and must not sign the user out.
      if (status == 400 || status == 401 || status == 403) {
        return _RefreshResult.rejected;
      }
      return _RefreshResult.transient;
    } catch (_) {
      return _RefreshResult.transient;
    }
  }

  /// Maps a [DioException] to a domain-level [Failure].
  static Failure mapDioError(DioException e) {
    if (kDebugMode) {
      debugPrint(
        '[API] mapDioError: type=${e.type} uri=${e.requestOptions.uri} message=${e.message}',
      );
    }
    if (e.type == DioExceptionType.connectionTimeout ||
        e.type == DioExceptionType.sendTimeout ||
        e.type == DioExceptionType.receiveTimeout) {
      return TimeoutFailure(
        'The request timed out. Please check your connection and try again.',
      );
    }
    if (e.type == DioExceptionType.connectionError) {
      return NetworkFailure(
        'Unable to reach Katisha servers. Please check your internet connection and try again.',
      );
    }
    final statusCode = e.response?.statusCode;
    final message = _extractErrorMessage(e.response?.data);
    if (statusCode == 401) return const AuthFailure();
    if (statusCode == 413) {
      return ServerFailure(
        'That file is too large. Please use a smaller photo and try again.',
        statusCode: statusCode,
      );
    }
    if (statusCode != null && statusCode >= 400) {
      return ServerFailure(message, statusCode: statusCode);
    }
    return UnknownFailure(message);
  }

  static String _extractErrorMessage(dynamic data) {
    if (data == null) return 'An unexpected error occurred.';
    if (data is Map<String, dynamic>) {
      return data['message'] as String? ??
          data['error'] as String? ??
          'An unexpected error occurred.';
    }
    final text = data.toString().trim();
    // A proxied/deployed API can still answer with an HTML error page (nginx,
    // Express's default handler). Never show raw markup to the user.
    if (text.startsWith('<') || text.toLowerCase().contains('<html')) {
      return 'Something went wrong on the server. Please try again.';
    }
    return text.isEmpty ? 'An unexpected error occurred.' : text;
  }
}

/// Outcome of a token-refresh attempt.
///
/// [rejected] means the server explicitly refused the refresh token, so the
/// session really is over. [transient] covers network/server failures where the
/// stored tokens must be kept.
enum _RefreshResult { success, rejected, transient }
