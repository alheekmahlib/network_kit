import 'dart:async';

import 'package:get/get.dart';

import 'download_request.dart';
import 'download_service.dart';
import 'download_state.dart';

/// وسيط GetX بين [DownloadService] والواجهات.
///
/// يستدعي `update([id, group])` مع كل تغيير، فتعيد `GetBuilder` بناء ما
/// يخص التحميل أو مجموعته فقط:
///
/// ```dart
/// GetBuilder<DownloadController>(
///   id: 'tasmee_model',
///   builder: (c) => LinearProgressIndicator(value: c.progressOf('tasmee_model')),
/// );
/// ```
class DownloadController extends GetxController {
  DownloadController({DownloadService? service})
    : _service = service ?? Get.find<DownloadService>();

  static DownloadController get instance => Get.find<DownloadController>();

  final DownloadService _service;
  StreamSubscription<DownloadState>? _subscription;

  DownloadService get service => _service;

  @override
  void onInit() {
    super.onInit();
    _subscription = _service.updates.listen(
      (state) => update([state.id, state.group]),
    );
  }

  @override
  void onClose() {
    _subscription?.cancel();
    super.onClose();
  }

  DownloadState? stateOf(String id) => _service.stateOf(id);

  List<DownloadState> statesInGroup(String group) =>
      _service.statesInGroup(group);

  double progressOf(String id) => _service.stateOf(id)?.progress ?? 0;

  bool isActive(String id) => _service.stateOf(id)?.isActive ?? false;

  bool isPaused(String id) =>
      _service.stateOf(id)?.status == DownloadStatus.paused;

  bool isCompleted(String id) => _service.stateOf(id)?.isCompleted ?? false;

  Future<bool> start(DownloadRequest request, {bool redownload = false}) =>
      _service.enqueue(request, redownload: redownload);

  Future<bool> pause(String id) => _service.pause(id);

  Future<bool> resume(String id) => _service.resume(id);

  Future<bool> cancel(String id) => _service.cancel(id);

  Future<void> remove(DownloadRequest request) => _service.remove(request);
}
