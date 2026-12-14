import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:network_kit/network_kit.dart';

/// خدمة وهمية تبثّ حالات يدويًا دون قنوات المنصة.
class _FakeService extends DownloadService {
  final _controller = StreamController<DownloadState>.broadcast();
  final _states = <String, DownloadState>{};

  void push(DownloadState state) {
    _states[state.id] = state;
    _controller.add(state);
  }

  @override
  Stream<DownloadState> get updates => _controller.stream;

  @override
  DownloadState? stateOf(String id) => _states[id];
}

void main() {
  group('DownloadStatus', () {
    test('final and active states', () {
      expect(DownloadStatus.completed.isFinal, isTrue);
      expect(DownloadStatus.notFound.isFinal, isTrue);
      expect(DownloadStatus.paused.isFinal, isFalse);
      expect(DownloadStatus.paused.isActive, isFalse);
      expect(DownloadStatus.waitingToRetry.isActive, isTrue);
    });
  });

  group('DownloadState', () {
    const state = DownloadState(
      id: 'a',
      group: 'g',
      status: DownloadStatus.failed,
      error: 'x',
    );

    test('copyWith clears the error on request', () {
      expect(state.copyWith(clearError: true).error, isNull);
      expect(state.copyWith(progress: 0.5).error, 'x');
    });

    test('receivedBytes is -1 when the size is unknown', () {
      expect(state.receivedBytes, -1);
    });
  });

  group('DownloadController', () {
    test('notifies GetBuilder ids for the download and its group', () async {
      final service = _FakeService();
      final controller = DownloadController(service: service)..onInit();
      final notified = <String>[];
      controller
        ..addListenerId('book_1', () => notified.add('book_1'))
        ..addListenerId('books', () => notified.add('books'))
        ..addListenerId('other', () => notified.add('other'));

      service.push(
        const DownloadState(
          id: 'book_1',
          group: 'books',
          status: DownloadStatus.running,
          progress: 0.3,
        ),
      );
      await Future<void>.delayed(Duration.zero);

      expect(notified, containsAll(['book_1', 'books']));
      expect(notified, isNot(contains('other')));
      expect(controller.progressOf('book_1'), 0.3);
      expect(controller.isActive('book_1'), isTrue);
      controller.onClose();
    });

    test('unknown ids report safe defaults', () {
      final controller = DownloadController(service: _FakeService());

      expect(controller.progressOf('missing'), 0);
      expect(controller.isCompleted('missing'), isFalse);
      expect(controller.isPaused('missing'), isFalse);
    });
  });
}
