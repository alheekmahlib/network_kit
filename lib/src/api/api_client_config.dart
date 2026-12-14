import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

/// إعدادات [ApiClient] التي تختلف من تطبيق لآخر.
///
/// تُمرَّر مرة واحدة عبر `ApiClient.configure` في `main` قبل أول طلب.
@immutable
class ApiClientConfig {
  const ApiClientConfig({
    this.baseUrl = '',
    this.connectTimeout = const Duration(seconds: 5),
    this.receiveTimeout = const Duration(seconds: 5),
    this.downloadTimeout = const Duration(minutes: 5),
    this.defaultHeaders = const {},
    this.interceptors = const [],
    this.enableLogging = kDebugMode,
    this.httpClientAdapter,
  });

  /// الرابط الأساسي للمسارات النسبية؛ يتجاهله Dio عند تمرير رابط مطلق.
  final String baseUrl;

  final Duration connectTimeout;
  final Duration receiveTimeout;

  /// مهلة الاستقبال الافتراضية لـ `downloadFile` (الملفات أكبر من الطلبات).
  final Duration downloadTimeout;

  /// ترويسات تُضاف لكل طلب (مثل `Accept-Language`).
  final Map<String, String> defaultHeaders;

  /// Interceptors إضافية (تسجيل، إعادة محاولة، مصادقة…).
  final List<Interceptor> interceptors;

  /// تسجيل الطلبات والأخطاء عبر `dart:developer`؛ مطفأ في الإصدار افتراضيًا.
  final bool enableLogging;

  /// محوّل HTTP مخصّص؛ يُستخدم في الاختبارات لمحاكاة الشبكة.
  final HttpClientAdapter? httpClientAdapter;
}
