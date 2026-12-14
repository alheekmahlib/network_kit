import 'package:flutter/foundation.dart';

enum DownloadStatus {
  /// في الطابور ينتظر الشبكة أو دوره.
  queued,

  /// يحمّل الآن.
  running,

  /// متوقف مؤقتًا ويمكن استئنافه من حيث توقف.
  paused,

  /// فشل مؤقتًا وينتظر إعادة المحاولة تلقائيًا.
  waitingToRetry,

  /// اكتمل والملف جاهز.
  completed,

  /// فشل نهائيًا (بعد تجربة الرابط البديل إن وُجد).
  failed,

  /// الرابط غير موجود (404).
  notFound,

  /// ألغاه المستخدم أو النظام.
  canceled;

  /// حالة لا يتغيّر بعدها التحميل إلا بطلب جديد.
  bool get isFinal =>
      this == completed ||
      this == failed ||
      this == notFound ||
      this == canceled;

  /// التحميل حيّ (في الطابور أو يعمل أو ينتظر إعادة المحاولة).
  bool get isActive =>
      this == queued || this == running || this == waitingToRetry;
}

/// لقطة لحالة تحميل واحدة، تُبثّ مع كل تغيير.
@immutable
class DownloadState {
  const DownloadState({
    required this.id,
    required this.group,
    required this.status,
    this.progress = 0,
    this.totalBytes = -1,
    this.networkSpeedMBps = -1,
    this.timeRemaining,
    this.error,
    this.usedFallback = false,
  });

  final String id;
  final String group;
  final DownloadStatus status;

  /// من 0 إلى 1.
  final double progress;

  /// الحجم الكلي بالبايت، أو -1 إن لم يُعرف بعد.
  final int totalBytes;

  /// سرعة التحميل بالميغابايت/ث، أو -1 إن لم تُعرف.
  final double networkSpeedMBps;

  final Duration? timeRemaining;

  /// وصف الخطأ عند الفشل.
  final String? error;

  /// التحميل يجري (أو جرى) من الرابط البديل.
  final bool usedFallback;

  bool get isCompleted => status == DownloadStatus.completed;
  bool get isActive => status.isActive;

  /// البايتات المحمّلة تقريبًا، أو -1 إن لم يُعرف الحجم.
  int get receivedBytes =>
      totalBytes < 0 ? -1 : (totalBytes * progress).round();

  DownloadState copyWith({
    DownloadStatus? status,
    double? progress,
    int? totalBytes,
    double? networkSpeedMBps,
    Duration? timeRemaining,
    String? error,
    bool clearError = false,
    bool? usedFallback,
  }) => DownloadState(
    id: id,
    group: group,
    status: status ?? this.status,
    progress: progress ?? this.progress,
    totalBytes: totalBytes ?? this.totalBytes,
    networkSpeedMBps: networkSpeedMBps ?? this.networkSpeedMBps,
    timeRemaining: timeRemaining ?? this.timeRemaining,
    error: clearError ? null : (error ?? this.error),
    usedFallback: usedFallback ?? this.usedFallback,
  );

  @override
  bool operator ==(Object other) =>
      other is DownloadState &&
      other.id == id &&
      other.group == group &&
      other.status == status &&
      other.progress == progress &&
      other.totalBytes == totalBytes &&
      other.error == error &&
      other.usedFallback == usedFallback;

  @override
  int get hashCode =>
      Object.hash(id, group, status, progress, totalBytes, error, usedFallback);

  @override
  String toString() =>
      'DownloadState($id, ${status.name}, ${(progress * 100).toStringAsFixed(1)}%)';
}
