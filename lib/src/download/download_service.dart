import 'dart:async';
import 'dart:developer' as developer;

import 'package:background_downloader/background_downloader.dart';

import 'download_config.dart';
import 'download_mapper.dart';
import 'download_request.dart';
import 'download_state.dart';
import 'file_ops.dart';

/// خدمة تحميل الملفات عبر خدمات النظام (URLSession على iOS، وWorkManager
/// أو خدمة أمامية على Android)، فيستمر التحميل حين يخرج المستخدم من
/// التطبيق، ويُستأنف من حيث توقف عند الانقطاع.
///
/// ```dart
/// final downloads = DownloadService();
/// await downloads.init(config: DownloadConfig(
///   notifications: {'books': DownloadNotifications(
///     running: DownloadNotificationText('downloading'.tr, '{displayName}'),
///   )},
///   onCompleted: (state) async { /* فك الضغط مثلًا */ },
/// ));
/// await downloads.enqueue(const DownloadRequest(
///   id: 'book_42', url: '…', fileName: 'book_42.json', group: 'books',
/// ));
/// ```
class DownloadService {
  DownloadService({FileDownloader? downloader}) : _injected = downloader;

  final FileDownloader? _injected;

  // يُنشأ عند أول استخدام فعلي حتى لا تُلمس قنوات المنصة عند الإنشاء.
  FileDownloader get _fd => _injected ?? FileDownloader();

  final Map<String, DownloadState> _states = {};
  final StreamController<DownloadState> _updates =
      StreamController<DownloadState>.broadcast();
  StreamSubscription<TaskUpdate>? _subscription;
  DownloadConfig _config = const DownloadConfig();
  Future<void>? _initFuture;

  /// كل تغيّر في حالة أي تحميل.
  Stream<DownloadState> get updates => _updates.stream;

  /// تغيّرات تحميل واحد.
  Stream<DownloadState> updatesFor(String id) =>
      updates.where((state) => state.id == id);

  /// آخر حالة معروفة لكل تحميل (تُستعاد من قاعدة البيانات عند الإقلاع).
  Map<String, DownloadState> get states => Map.unmodifiable(_states);

  DownloadState? stateOf(String id) => _states[id];

  List<DownloadState> statesInGroup(String group) =>
      _states.values.where((state) => state.group == group).toList();

  /// تهيئة مرة واحدة في `main` قبل أي تحميل. الاستدعاءات اللاحقة تُعيد
  /// نفس العملية دون تكرار.
  ///
  /// تعيد ربط التحميلات التي جرت والتطبيق في الخلفية أو مغلق، وتعيد
  /// جدولة ما أوقفه النظام.
  Future<void> init({DownloadConfig config = const DownloadConfig()}) =>
      _initFuture ??= _init(config);

  Future<void> _init(DownloadConfig config) async {
    _config = config;
    final fd = _fd;
    // الاستماع قبل start حتى لا تفوتنا تحديثات ما اكتمل في الخلفية.
    _subscription = fd.updates.listen(_onUpdate);

    for (final entry in config.notifications.entries) {
      final n = entry.value;
      fd.configureNotificationForGroup(
        entry.key,
        running: _notification(n.running),
        complete: _notification(n.complete),
        error: _notification(n.error),
        paused: _notification(n.paused),
        progressBar: n.progressBar,
      );
    }

    await fd.configure(
      androidConfig: [
        (
          Config.runInForegroundIfFileLargerThan,
          config.androidForegroundThresholdMb,
        ),
      ],
    );

    // استعادة آخر حالة محفوظة لتعرض الواجهة التقدم فور الإقلاع؛
    // ثم يتولى start تتبّع المهام وتحديث ما تغيّر في الخلفية.
    for (final record in await fd.database.allRecords()) {
      final state = DownloadMapper.fromRecord(record);
      final existing = _states[state.id];
      // سجل البديل أحدث من الأساسي إن وُجدا معًا.
      if (existing == null || state.usedFallback) _states[state.id] = state;
    }

    await fd.start(autoCleanDatabase: true);
  }

  Future<void> _ensureInitialized() => _initFuture ?? init();

  static TaskNotification? _notification(DownloadNotificationText? text) =>
      text == null ? null : TaskNotification(text.title, text.body);

  /// يبدأ التحميل أو يكمله:
  /// - إن كان جاريًا لا يفعل شيئًا.
  /// - إن كان متوقفًا مؤقتًا يستأنفه من حيث توقف.
  /// - إن كان الملف موجودًا يُعلَّم مكتملًا، إلا إذا كان [redownload] صحيحًا.
  ///
  /// يُرجع false إن رفض النظام إضافة المهمة.
  Future<bool> enqueue(
    DownloadRequest request, {
    bool redownload = false,
  }) async {
    await _ensureInitialized();
    final current = _states[request.id];
    if (current != null && current.isActive) return true;
    if (current?.status == DownloadStatus.paused && !redownload) {
      if (await resume(request.id)) return true;
    }
    if (!redownload && await isDownloaded(request)) {
      _emit(
        DownloadState(
          id: request.id,
          group: request.group,
          status: DownloadStatus.completed,
          progress: 1,
        ),
      );
      return true;
    }

    await _fd.database.deleteRecordsWithIds(_taskIds(request.id));
    _emit(
      DownloadState(
        id: request.id,
        group: request.group,
        status: DownloadStatus.queued,
      ),
    );
    final accepted = await _fd.enqueue(DownloadMapper.buildTask(request));
    if (!accepted) {
      _emit(
        _states[request.id]!.copyWith(
          status: DownloadStatus.failed,
          error: 'enqueue rejected',
        ),
      );
    }
    return accepted;
  }

  /// إيقاف مؤقت مع الإبقاء على ما حُمّل.
  Future<bool> pause(String id) async {
    await _ensureInitialized();
    final task = await _currentTask(id);
    return task != null && await _fd.pause(task);
  }

  /// استئناف تحميل متوقف من حيث توقف.
  Future<bool> resume(String id) async {
    await _ensureInitialized();
    final task = await _currentTask(id);
    return task != null && await _fd.resume(task);
  }

  /// إلغاء التحميل (يُحذف الجزء المحمّل).
  Future<bool> cancel(String id) async {
    await _ensureInitialized();
    return _fd.cancelTasksWithIds(_taskIds(id));
  }

  /// إلغاء التحميل وحذف الملف وسجله.
  Future<void> remove(DownloadRequest request) async {
    await cancel(request.id);
    await deleteFileIfExists(await filePath(request));
    await _fd.database.deleteRecordsWithIds(_taskIds(request.id));
    final state = _states.remove(request.id);
    if (state != null) {
      _updates.add(
        state.copyWith(status: DownloadStatus.canceled, progress: 0),
      );
    }
  }

  /// المسار الكامل الذي يُحفظ فيه الملف.
  Future<String> filePath(DownloadRequest request) =>
      DownloadMapper.buildTask(request).filePath();

  /// هل الملف موجود على الجهاز (أي اكتمل تحميله)؟
  Future<bool> isDownloaded(DownloadRequest request) async =>
      fileExists(await filePath(request));

  /// طلب إذن الإشعارات (Android 13+ وiOS). استدعِه في سياق واضح للمستخدم،
  /// مثل لحظة الضغط على زر التحميل لأول مرة.
  Future<bool> requestNotificationPermission() async {
    final permissions = _fd.permissions;
    final status = await permissions.status(PermissionType.notifications);
    if (status == PermissionStatus.granted) return true;
    return await permissions.request(PermissionType.notifications) ==
        PermissionStatus.granted;
  }

  Future<void> dispose() async {
    await _subscription?.cancel();
    await _updates.close();
  }

  List<String> _taskIds(String id) => [id, DownloadMapper.fallbackTaskId(id)];

  Future<Task?> _currentTask(String id) async {
    final fallbackFirst = _states[id]?.usedFallback ?? false;
    final ids = fallbackFirst ? _taskIds(id).reversed : _taskIds(id);
    for (final taskId in ids) {
      final record = await _fd.database.recordForId(taskId);
      if (record != null) return record.task;
      final task = await _fd.taskForId(taskId);
      if (task != null) return task;
    }
    return null;
  }

  void _onUpdate(TaskUpdate update) {
    if (update case TaskStatusUpdate(:final status, :final task)
        when status == TaskStatus.failed || status == TaskStatus.notFound) {
      final fallbackUrl = DownloadMapper.fallbackUrlOf(task);
      if (fallbackUrl != null && task is DownloadTask) {
        unawaited(_startFallback(task, fallbackUrl));
        return;
      }
    }

    final next = DownloadMapper.apply(
      _states[DownloadMapper.logicalId(update.task.taskId)],
      update,
    );
    _emit(next);

    if (update is TaskStatusUpdate) {
      switch (next.status) {
        case DownloadStatus.completed:
          _runHook(_config.onCompleted, next);
        case DownloadStatus.failed || DownloadStatus.notFound:
          _runHook(_config.onFailed, next);
        default:
          break;
      }
    }
  }

  Future<void> _startFallback(DownloadTask primary, String fallbackUrl) async {
    final id = DownloadMapper.logicalId(primary.taskId);
    _log('Primary failed for $id, trying fallback');
    final previous =
        _states[id] ??
        DownloadState(
          id: id,
          group: primary.group,
          status: DownloadStatus.queued,
        );
    _emit(
      previous.copyWith(
        status: DownloadStatus.queued,
        progress: 0,
        usedFallback: true,
        clearError: true,
      ),
    );
    final accepted = await _fd.enqueue(
      DownloadMapper.toFallbackTask(primary, fallbackUrl),
    );
    if (!accepted) {
      final failed = _states[id]!.copyWith(
        status: DownloadStatus.failed,
        error: 'fallback enqueue rejected',
      );
      _emit(failed);
      _runHook(_config.onFailed, failed);
    }
  }

  void _emit(DownloadState state) {
    _states[state.id] = state;
    if (!_updates.isClosed) _updates.add(state);
  }

  void _runHook(
    Future<void> Function(DownloadState)? hook,
    DownloadState state,
  ) {
    if (hook == null) return;
    unawaited(
      Future.sync(() => hook(state)).catchError((Object e, StackTrace s) {
        _log('Hook failed for ${state.id}: $e');
      }),
    );
  }

  void _log(String message) => developer.log(message, name: 'DownloadService');
}
