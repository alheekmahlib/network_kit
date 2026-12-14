import 'dart:convert';

import 'package:background_downloader/background_downloader.dart';

import 'download_request.dart';
import 'download_state.dart';

/// تحويلات نقية بين نماذج الحزمة ونماذج `background_downloader`.
/// منفصلة عن الخدمة لتُختبر دون قنوات المنصة.
abstract final class DownloadMapper {
  /// لاحقة معرّف المهمة حين يجري التحميل من الرابط البديل.
  static const String fallbackSuffix = '__fallback';

  static const String _fallbackUrlKey = 'fallbackUrl';

  static String fallbackTaskId(String id) => '$id$fallbackSuffix';

  static bool isFallbackTaskId(String taskId) =>
      taskId.endsWith(fallbackSuffix);

  /// معرّف الطلب الأصلي من معرّف المهمة (يزيل لاحقة البديل إن وُجدت).
  static String logicalId(String taskId) => isFallbackTaskId(taskId)
      ? taskId.substring(0, taskId.length - fallbackSuffix.length)
      : taskId;

  static BaseDirectory baseDirectoryOf(DownloadLocation location) =>
      switch (location) {
        DownloadLocation.applicationSupport => BaseDirectory.applicationSupport,
        DownloadLocation.applicationDocuments =>
          BaseDirectory.applicationDocuments,
        DownloadLocation.temporary => BaseDirectory.temporary,
      };

  /// يبني مهمة النظام. الرابط البديل يُحفظ في `metaData` ليبقى متاحًا
  /// حتى لو فشل التحميل الأساسي والتطبيق مغلق.
  static DownloadTask buildTask(
    DownloadRequest request, {
    bool useFallback = false,
  }) {
    final fallback = request.fallbackUrl;
    if (useFallback && fallback == null) {
      throw ArgumentError('Request ${request.id} has no fallbackUrl');
    }
    return DownloadTask(
      taskId: useFallback ? fallbackTaskId(request.id) : request.id,
      url: useFallback ? fallback! : request.url,
      filename: request.fileName,
      directory: request.directory,
      baseDirectory: baseDirectoryOf(request.location),
      group: request.group,
      headers: request.headers,
      updates: Updates.statusAndProgress,
      requiresWiFi: request.wifiOnly,
      retries: request.retries,
      allowPause: true,
      displayName: request.displayName ?? '',
      metaData: useFallback || fallback == null
          ? ''
          : jsonEncode({_fallbackUrlKey: fallback}),
    );
  }

  /// مهمة الرابط البديل المشتقّة من مهمة أساسية فشلت (نفس الملف والمجلد).
  static DownloadTask toFallbackTask(
    DownloadTask primary,
    String fallbackUrl,
  ) => primary.copyWith(
    taskId: fallbackTaskId(primary.taskId),
    url: fallbackUrl,
    metaData: '',
  );

  /// الرابط البديل المحفوظ في مهمة أساسية، أو null.
  static String? fallbackUrlOf(Task task) {
    if (isFallbackTaskId(task.taskId) || task.metaData.isEmpty) return null;
    try {
      final decoded = jsonDecode(task.metaData);
      if (decoded is Map && decoded[_fallbackUrlKey] is String) {
        return decoded[_fallbackUrlKey] as String;
      }
    } on FormatException {
      return null;
    }
    return null;
  }

  static DownloadStatus statusOf(TaskStatus status) => switch (status) {
    TaskStatus.enqueued => DownloadStatus.queued,
    TaskStatus.running => DownloadStatus.running,
    TaskStatus.complete => DownloadStatus.completed,
    TaskStatus.notFound => DownloadStatus.notFound,
    TaskStatus.failed => DownloadStatus.failed,
    TaskStatus.canceled => DownloadStatus.canceled,
    TaskStatus.waitingToRetry => DownloadStatus.waitingToRetry,
    TaskStatus.paused => DownloadStatus.paused,
  };

  /// يدمج تحديثًا من النظام في الحالة السابقة (إن وُجدت).
  static DownloadState apply(DownloadState? previous, TaskUpdate update) {
    final task = update.task;
    final base =
        previous ??
        DownloadState(
          id: logicalId(task.taskId),
          group: task.group,
          status: DownloadStatus.queued,
        );
    final usedFallback = isFallbackTaskId(task.taskId);

    switch (update) {
      case TaskStatusUpdate(:final status, :final exception):
        final mapped = statusOf(status);
        return base.copyWith(
          status: mapped,
          progress: mapped == DownloadStatus.completed ? 1.0 : null,
          error: exception?.description,
          clearError: exception == null,
          usedFallback: usedFallback,
        );
      case TaskProgressUpdate(
        :final progress,
        :final expectedFileSize,
        :final networkSpeed,
        :final timeRemaining,
      ):
        // القيم السالبة رموز حالة (فشل/إيقاف…) وتصل معها تحديثات حالة.
        if (progress < 0) return base.copyWith(usedFallback: usedFallback);
        return base.copyWith(
          status: progress >= 1 ? base.status : DownloadStatus.running,
          progress: progress.clamp(0.0, 1.0),
          totalBytes: expectedFileSize > 0 ? expectedFileSize : null,
          networkSpeedMBps: networkSpeed,
          timeRemaining: timeRemaining.isNegative ? null : timeRemaining,
          usedFallback: usedFallback,
        );
    }
  }

  /// حالة من سجل قاعدة بيانات المكتبة (لاستعادة الحالة عند الإقلاع).
  static DownloadState fromRecord(TaskRecord record) => DownloadState(
    id: logicalId(record.taskId),
    group: record.group,
    status: statusOf(record.status),
    progress: record.status == TaskStatus.complete
        ? 1.0
        : record.progress.clamp(0.0, 1.0),
    totalBytes: record.expectedFileSize,
    error: record.exception?.description,
    usedFallback: isFallbackTaskId(record.taskId),
  );
}
