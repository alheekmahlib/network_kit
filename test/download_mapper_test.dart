import 'package:background_downloader/background_downloader.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:network_kit/network_kit.dart';
import 'package:network_kit/src/download/download_mapper.dart';

const _request = DownloadRequest(
  id: 'tasmee_model',
  url: 'https://github.test/model.onnx',
  fallbackUrl: 'https://gitlab.test/model.onnx',
  fileName: 'model.onnx',
  directory: 'tasmee',
  group: 'models',
  wifiOnly: true,
  displayName: 'Tasmee model',
);

void main() {
  group('buildTask', () {
    test('maps the request and keeps the fallback in metaData', () {
      final task = DownloadMapper.buildTask(_request);

      expect(task.taskId, 'tasmee_model');
      expect(task.url, _request.url);
      expect(task.filename, 'model.onnx');
      expect(task.directory, 'tasmee');
      expect(task.baseDirectory, BaseDirectory.applicationSupport);
      expect(task.group, 'models');
      expect(task.requiresWiFi, isTrue);
      expect(task.allowPause, isTrue);
      expect(task.updates, Updates.statusAndProgress);
      expect(DownloadMapper.fallbackUrlOf(task), _request.fallbackUrl);
    });

    test('derives a fallback task for the same file', () {
      final primary = DownloadMapper.buildTask(_request);
      final fallback = DownloadMapper.toFallbackTask(
        primary,
        _request.fallbackUrl!,
      );

      expect(fallback.taskId, 'tasmee_model${DownloadMapper.fallbackSuffix}');
      expect(fallback.url, _request.fallbackUrl);
      expect(fallback.filename, primary.filename);
      expect(fallback.directory, primary.directory);
      // البديل لا يحمل بديلًا آخر، فلا تتكرر المحاولة بلا نهاية.
      expect(DownloadMapper.fallbackUrlOf(fallback), isNull);
      expect(DownloadMapper.logicalId(fallback.taskId), 'tasmee_model');
    });

    test('rejects useFallback when no fallbackUrl exists', () {
      const request = DownloadRequest(
        id: 'a',
        url: 'https://x.test/a',
        fileName: 'a',
      );

      expect(
        () => DownloadMapper.buildTask(request, useFallback: true),
        throwsArgumentError,
      );
      expect(
        DownloadMapper.fallbackUrlOf(DownloadMapper.buildTask(request)),
        isNull,
      );
    });
  });

  group('apply', () {
    final task = DownloadMapper.buildTask(_request);

    test('progress update moves to running with size', () {
      final state = DownloadMapper.apply(
        null,
        TaskProgressUpdate(task, 0.25, 4000),
      );

      expect(state.id, 'tasmee_model');
      expect(state.group, 'models');
      expect(state.status, DownloadStatus.running);
      expect(state.progress, 0.25);
      expect(state.totalBytes, 4000);
      expect(state.receivedBytes, 1000);
    });

    test('negative progress codes keep the previous progress', () {
      final running = DownloadMapper.apply(null, TaskProgressUpdate(task, 0.6));
      final paused = DownloadMapper.apply(
        running,
        TaskProgressUpdate(task, progressPaused),
      );

      expect(paused.progress, 0.6);
      expect(paused.status, DownloadStatus.running);
    });

    test('complete status forces progress to 1', () {
      final running = DownloadMapper.apply(null, TaskProgressUpdate(task, 0.9));
      final done = DownloadMapper.apply(
        running,
        TaskStatusUpdate(task, TaskStatus.complete),
      );

      expect(done.status, DownloadStatus.completed);
      expect(done.progress, 1.0);
    });

    test('failed status carries the error description', () {
      final failed = DownloadMapper.apply(
        null,
        TaskStatusUpdate(task, TaskStatus.failed, TaskException('boom')),
      );

      expect(failed.status, DownloadStatus.failed);
      expect(failed.error, 'boom');
    });

    test('updates from the fallback task are marked usedFallback', () {
      final fallback = DownloadMapper.toFallbackTask(task, 'https://g.test');
      final state = DownloadMapper.apply(
        null,
        TaskStatusUpdate(fallback, TaskStatus.running),
      );

      expect(state.id, 'tasmee_model');
      expect(state.usedFallback, isTrue);
    });
  });

  test('every TaskStatus maps to a DownloadStatus', () {
    for (final status in TaskStatus.values) {
      expect(DownloadMapper.statusOf(status), isA<DownloadStatus>());
    }
  });

  test('fromRecord restores a saved state', () {
    final record = TaskRecord(
      DownloadMapper.buildTask(_request),
      TaskStatus.paused,
      0.4,
      1000,
    );

    final state = DownloadMapper.fromRecord(record);

    expect(state.status, DownloadStatus.paused);
    expect(state.progress, 0.4);
    expect(state.totalBytes, 1000);
  });
}
