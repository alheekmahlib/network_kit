import 'package:flutter/foundation.dart';

import 'download_state.dart';

/// نص إشعار واحد. يدعم العناصر: `{displayName}` و`{filename}`
/// و`{progress}` و`{networkSpeed}` و`{timeRemaining}`.
@immutable
class DownloadNotificationText {
  const DownloadNotificationText(this.title, this.body);

  final String title;
  final String body;
}

/// نصوص إشعارات مجموعة تحميل. مرّرها من نظام الترجمة في تطبيقك.
///
/// على Android: لا يعمل التحميل في الخلفية كخدمة أمامية (دون حدّ الدقائق
/// التسع) إلا إذا وُجد إشعار [running].
@immutable
class DownloadNotifications {
  const DownloadNotifications({
    this.running,
    this.complete,
    this.error,
    this.paused,
    this.progressBar = true,
  });

  final DownloadNotificationText? running;
  final DownloadNotificationText? complete;
  final DownloadNotificationText? error;
  final DownloadNotificationText? paused;

  /// شريط تقدم في الإشعار (Android).
  final bool progressBar;
}

/// إعدادات `DownloadService.init`.
@immutable
class DownloadConfig {
  const DownloadConfig({
    this.notifications = const {},
    this.androidForegroundThresholdMb,
    this.onCompleted,
    this.onFailed,
  });

  /// نصوص الإشعارات لكل مجموعة (`DownloadRequest.group`).
  final Map<String, DownloadNotifications> notifications;

  /// على Android: الملفات الأكبر من هذا الحجم (ميغابايت) تعمل كخدمة أمامية.
  ///
  /// null (الافتراضي) يعطّل الخدمة الأمامية: يعمل التحميل عبر WorkManager،
  /// ولأن كل تحميل قابل للإيقاف فإنه يُستأنف تلقائيًا بعد كل دورة من دورات
  /// الدقائق التسع، دون حاجة لأذونات FOREGROUND_SERVICE أو تصريح في Google
  /// Play. التفعيل يتطلب إشعار `running` للمجموعة وإعداد AndroidManifest.
  final int? androidForegroundThresholdMb;

  /// يُستدعى عند اكتمال أي تحميل، ويشمل ذلك ما اكتمل والتطبيق مغلق
  /// (يُبلَّغ عنه عند `init` التالي). مناسب لفك الضغط أو التحقق من الملف.
  final Future<void> Function(DownloadState state)? onCompleted;

  /// يُستدعى عند الفشل النهائي (بعد تجربة الرابط البديل).
  final Future<void> Function(DownloadState state)? onFailed;
}
