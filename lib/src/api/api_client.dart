import 'dart:developer' as developer;

import 'package:dio/dio.dart';
import 'package:either_dart/either.dart';

import 'api_client_config.dart';
import 'error_handling_system.dart';

enum HttpMethod { get, post, put, delete, patch, head, options }

/// عميل الشبكة الموحّد (Dio) المشترك بين التطبيقات.
///
/// كل الدوال تُرجع `Either<Failure, dynamic>` ولا ترمي استثناءات، وتدعم
/// رابطًا بديلًا (`fallbackUrl`) يُجرَّب عند فشل الرابط الأساسي.
///
/// ```dart
/// // في main قبل أول استخدام:
/// ApiClient.configure(const ApiClientConfig(
///   baseUrl: 'https://raw.githubusercontent.com/',
/// ));
///
/// final result = await ApiClient().request(
///   endpoint: 'owner/repo/main/data.json',
///   method: HttpMethod.get,
/// );
/// result.fold((failure) => ..., (data) => ...);
/// ```
class ApiClient {
  ApiClient._internal(this.config)
    : _dio = _buildDio(
        config,
        baseUrl: config.baseUrl,
        receiveTimeout: config.receiveTimeout,
        // نفس سلوك النسخة الأصلية: أخطاء 4xx تُعاد كبيانات لا كاستثناء.
        validateStatus: (status) => status != null && status < 500,
      ),
      _rawDio = _buildDio(config, receiveTimeout: config.receiveTimeout);

  static ApiClient? _instance;

  /// النسخة الموحّدة (Singleton). تُنشأ بالإعدادات الافتراضية إن لم
  /// يُستدعَ [configure] قبلها.
  factory ApiClient() =>
      _instance ??= ApiClient._internal(const ApiClientConfig());

  /// يضبط إعدادات العميل ويستبدل النسخة الحالية. استدعِه مرة في `main`.
  static void configure(ApiClientConfig config) {
    _instance = ApiClient._internal(config);
  }

  /// الإعدادات المستخدمة حاليًا.
  final ApiClientConfig config;

  final Dio _dio;

  /// عميل بلا baseUrl ولا validateStatus مخصّص، للروابط البديلة والتحميل.
  final Dio _rawDio;

  /// الوصول المباشر لـ Dio للحالات الخاصة غير المغطاة هنا.
  Dio get dio => _dio;

  static Dio _buildDio(
    ApiClientConfig config, {
    String baseUrl = '',
    required Duration receiveTimeout,
    ValidateStatus? validateStatus,
  }) {
    final dio = Dio(
      BaseOptions(
        baseUrl: baseUrl,
        connectTimeout: config.connectTimeout,
        receiveTimeout: receiveTimeout,
        headers: Map<String, dynamic>.of(config.defaultHeaders),
        validateStatus: validateStatus,
      ),
    );
    dio.interceptors.addAll(config.interceptors);
    final adapter = config.httpClientAdapter;
    if (adapter != null) dio.httpClientAdapter = adapter;
    return dio;
  }

  void _log(String message) {
    if (config.enableLogging) developer.log(message, name: 'ApiClient');
  }

  Future<Either<Failure, dynamic>> request({
    required String endpoint,
    required HttpMethod method,
    Map<String, dynamic>? queryParameters,
    Map<String, dynamic>? data,
    Map<String, String>? headers,
    Options? options,
    bool? printResponse = false,
    void Function(int, int)? onReceiveProgress,
    String? token,
    String? fallbackUrl,
    CancelToken? cancelToken,
  }) async {
    try {
      final Map<String, String> finalHeaders = {...?headers};
      if (token != null) {
        finalHeaders['Authorization'] = 'Bearer $token';
      }

      final Response response = await _dio.request(
        endpoint,
        options:
            options ??
            Options(method: method.name.toUpperCase(), headers: finalHeaders),
        queryParameters: queryParameters,
        data: data,
        onReceiveProgress: onReceiveProgress,
        cancelToken: cancelToken,
      );

      if (printResponse == true) {
        _log('Response received: ${response.data}');
      }
      return Right(response.data);
    } on DioException catch (e) {
      _log(
        'DioException occurred: ${e.message}, Status Code: ${e.response?.statusCode}',
      );

      // لا نجرّب البديل إن ألغى المستخدم الطلب بنفسه.
      if (fallbackUrl != null && e.type != DioExceptionType.cancel) {
        return _requestFallback(fallbackUrl, headers);
      }

      return Left(ErrorHandler.handle(e).failure);
    } catch (e) {
      _log('Unexpected error: $e');

      if (fallbackUrl != null) {
        return _requestFallback(fallbackUrl, headers);
      }

      return Left(DataSource.DEFAULT.getFailure());
    }
  }

  /// رفع ملف عبر `multipart/form-data` (لرفع الوسائط لـ R2 مثلاً).
  ///
  /// يُرجع `Either<Failure, dynamic>` كالعادة — الرابط يكون في `response.data['url']`.
  Future<Either<Failure, dynamic>> uploadFile({
    required String endpoint,
    required FormData data,
    Map<String, String>? headers,
    void Function(int sent, int total)? onSendProgress,
    bool? printResponse = false,
    CancelToken? cancelToken,
  }) async {
    try {
      final Response response = await _dio.post(
        endpoint,
        data: data,
        options: Options(headers: headers),
        onSendProgress: onSendProgress,
        cancelToken: cancelToken,
      );
      if (printResponse == true) {
        _log('Upload response received: ${response.data}');
      }
      return Right(response.data);
    } on DioException catch (e) {
      _log(
        'Upload DioException: ${e.message}, Status Code: ${e.response?.statusCode}',
      );
      return Left(ErrorHandler.handle(e).failure);
    } catch (e) {
      _log('Upload error: $e');
      return Left(DataSource.DEFAULT.getFailure());
    }
  }

  /// طلب GET بديل (مثل GitLab) عند فشل الرابط الأساسي (مثل GitHub).
  Future<Either<Failure, dynamic>> _requestFallback(
    String fallbackUrl,
    Map<String, String>? headers,
  ) async {
    try {
      _log('Trying fallback URL: $fallbackUrl');
      final response = await _rawDio.get(
        fallbackUrl,
        options: Options(headers: headers),
      );
      _log('Fallback request succeeded');
      return Right(response.data);
    } on DioException catch (e) {
      _log('Fallback also failed: ${e.message}');
      return Left(ErrorHandler.handle(e).failure);
    } catch (e) {
      _log('Fallback error: $e');
      return Left(DataSource.DEFAULT.getFailure());
    }
  }

  /// تحميل محتوى رابط خارجي إلى الذاكرة مع تتبع التقدم ودعم الرابط البديل.
  ///
  /// مناسب للملفات الصغيرة (JSON، صور صغيرة). للملفات الكبيرة أو التي يجب
  /// أن تكتمل حين يخرج المستخدم من التطبيق، استخدم `DownloadService`.
  Future<Either<Failure, dynamic>> downloadFile({
    required String url,
    void Function(int received, int total)? onProgress,
    Duration? timeout,
    String? fallbackUrl,
    ResponseType? responseType,
    CancelToken? cancelToken,
  }) async {
    final result = await _download(
      url,
      onProgress,
      timeout,
      responseType,
      cancelToken,
    );
    if (result.isRight || fallbackUrl == null) return result;
    if (cancelToken?.isCancelled ?? false) return result;
    _log('Trying fallback download: $fallbackUrl');
    return _download(
      fallbackUrl,
      onProgress,
      timeout,
      responseType,
      cancelToken,
    );
  }

  Future<Either<Failure, dynamic>> _download(
    String url,
    void Function(int, int)? onProgress,
    Duration? timeout,
    ResponseType? responseType,
    CancelToken? cancelToken,
  ) async {
    try {
      _log('Downloading from: $url');
      final response = await _rawDio.get(
        url,
        cancelToken: cancelToken,
        options: Options(
          receiveTimeout: timeout ?? config.downloadTimeout,
          responseType: responseType,
        ),
        onReceiveProgress: (received, total) {
          if (total != -1) {
            onProgress?.call(received, total);
          }
        },
      );
      _log('Download completed');
      return Right(response.data);
    } on DioException catch (e) {
      _log('Download failed: ${e.message}');
      return Left(ErrorHandler.handle(e).failure);
    } catch (e) {
      _log('Download error: $e');
      return Left(DataSource.DEFAULT.getFailure());
    }
  }
}
