import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:network_kit/network_kit.dart';

/// خدمة وهمية: [enqueue] يبثّ تسلسل حالات مُعدًّا مسبقًا دون قنوات المنصة.
class _ScriptedService extends DownloadService {
  _ScriptedService(this.script, {this.accept = true, this.initial});

  final List<DownloadState> script;
  final bool accept;
  final DownloadState? initial;
  final _controller = StreamController<DownloadState>.broadcast();
  DownloadState? _current;

  @override
  Stream<DownloadState> get updates => _controller.stream;

  @override
  DownloadState? stateOf(String id) => _current;

  @override
  Future<bool> enqueue(
    DownloadRequest request, {
    bool redownload = false,
  }) async {
    _current = initial;
    if (!accept) return false;
    if (initial != null) return true;
    scheduleMicrotask(() async {
      for (final state in script) {
        _current = state;
        _controller.add(state);
        await Future<void>.delayed(Duration.zero);
      }
    });
    return true;
  }
}

const _request = DownloadRequest(
  id: 'a',
  url: 'https://x.test/a',
  fileName: 'a',
);

DownloadState _s(DownloadStatus status, [double progress = 0]) => DownloadState(
  id: 'a',
  group: 'default',
  status: status,
  progress: progress,
);

void main() {
  test('download waits through progress and returns the final state', () async {
    final service = _ScriptedService([
      _s(DownloadStatus.queued),
      _s(DownloadStatus.running, 0.5),
      _s(DownloadStatus.paused, 0.5),
      _s(DownloadStatus.running, 0.9),
      _s(DownloadStatus.completed, 1),
    ]);
    final seen = <DownloadStatus>[];

    final result = await service.download(
      _request,
      onUpdate: (s) => seen.add(s.status),
    );

    expect(result.status, DownloadStatus.completed);
    // التوقف المؤقت ليس نهاية: الانتظار يستمر حتى الاكتمال.
    expect(seen, contains(DownloadStatus.paused));
  });

  test('download returns immediately when the file already exists', () async {
    final service = _ScriptedService(
      const [],
      initial: _s(DownloadStatus.completed, 1),
    );

    final result = await service.download(_request);

    expect(result.isCompleted, isTrue);
  });

  test('download reports failure when enqueue is rejected', () async {
    final service = _ScriptedService(const [], accept: false);

    final result = await service.download(_request);

    expect(result.status, DownloadStatus.failed);
  });

  test('download returns canceled when the user cancels', () async {
    final service = _ScriptedService([
      _s(DownloadStatus.running, 0.2),
      _s(DownloadStatus.canceled),
    ]);

    final result = await service.download(_request);

    expect(result.status, DownloadStatus.canceled);
  });
}
