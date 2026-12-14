import 'package:flutter/foundation.dart';

/// مكان حفظ الملف المحمّل.
enum DownloadLocation {
  /// مجلد بيانات التطبيق الخاص (لا يظهر للمستخدم) — الأنسب للنماذج والكتب.
  applicationSupport,

  /// مجلد المستندات (يُنسخ احتياطيًا على iOS).
  applicationDocuments,

  /// مجلد مؤقت قد يحذفه النظام.
  temporary,
}

/// وصف ملف واحد يُراد تحميله.
///
/// [id] معرّف ثابت تختاره أنت (مثل `tasmee_model` أو `book_42`) وبه تتابع
/// التقدم وتوقف التحميل أو تستأنفه، حتى بعد إغلاق التطبيق وفتحه.
@immutable
class DownloadRequest {
  const DownloadRequest({
    required this.id,
    required this.url,
    required this.fileName,
    this.fallbackUrl,
    this.directory = '',
    this.location = DownloadLocation.applicationSupport,
    this.group = defaultGroup,
    this.wifiOnly = false,
    this.headers = const {},
    this.displayName,
    this.retries = 3,
  }) : assert(id != '', 'id must not be empty');

  static const String defaultGroup = 'default';

  final String id;
  final String url;

  /// رابط بديل (مثل GitLab) يُجرَّب تلقائيًا إن فشل [url] نهائيًا.
  final String? fallbackUrl;

  final String fileName;

  /// مجلد فرعي نسبي داخل [location]، مثل `tasmee` أو `books/tafsir`.
  final String directory;

  final DownloadLocation location;

  /// مجموعة للتجميع في الواجهة والإشعارات (مثل `books`، `audio`).
  final String group;

  /// لا يبدأ التحميل إلا على Wi-Fi.
  final bool wifiOnly;

  final Map<String, String> headers;

  /// اسم يظهر في الإشعار عبر العنصر `{displayName}`.
  final String? displayName;

  /// عدد مرات إعادة المحاولة التلقائية عند الأخطاء المؤقتة.
  final int retries;

  @override
  bool operator ==(Object other) =>
      other is DownloadRequest &&
      other.id == id &&
      other.url == url &&
      other.fallbackUrl == fallbackUrl &&
      other.fileName == fileName &&
      other.directory == directory &&
      other.location == location &&
      other.group == group;

  @override
  int get hashCode =>
      Object.hash(id, url, fallbackUrl, fileName, directory, location, group);

  @override
  String toString() => 'DownloadRequest($id, $url)';
}
