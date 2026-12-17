# network_kit

Shared networking layer for Flutter apps. Use one implementation in every app
instead of copying `api_client.dart` and download code into each project.

- **`ApiClient`**: a singleton Dio client that returns `Either<Failure, dynamic>`
  and tries a `fallbackUrl` (e.g. GitHub → GitLab) when the primary fails.
  Its API is the same as the `api_client.dart` the apps already use, so
  migrating means changing imports and calling `ApiClient.configure` once.
- **`DownloadService`**: file downloads handed to the OS (background
  `URLSession` on iOS, WorkManager / foreground service on Android).
  Downloads **continue when the user leaves the app** and **resume from where
  they stopped** after a drop, instead of restarting from zero. Failed
  downloads automatically retry from the `fallbackUrl`.
- **`DownloadController`**: GetX controller that calls `update([id, group])`
  on every change, for `GetBuilder`.

## Installation

```yaml
dependencies:
  network_kit:
    git:
      url: https://github.com/alheekmahlib/network_kit.git
      ref: v0.1.0
```

Requirements (from `background_downloader`): Flutter ≥ 3.47, iOS ≥ 14,
Android API ≥ 23, Kotlin ≥ 2.3.20.

## ApiClient

```dart
void main() {
  ApiClient.configure(const ApiClientConfig(
    baseUrl: 'https://raw.githubusercontent.com/',
  ));
  runApp(const MyApp());
}

final result = await ApiClient().request(
  endpoint: 'alheekmahlib/data/main/notifications.json',
  method: HttpMethod.get,
  fallbackUrl: 'https://gitlab.com/haozo89/data/-/raw/main/noti.json',
);
result.fold(
  (failure) => showError(failure.message),
  (data) => render(data),
);
```

`ApiClientConfig` also takes timeouts, `defaultHeaders`, `interceptors`,
`enableLogging` (defaults to debug builds only) and `httpClientAdapter`
(for tests).

`ApiClient().downloadFile` keeps loading small files into memory, as before.
Use `DownloadService` for anything large or that must survive the app
being backgrounded.

## DownloadService

### 1. Initialize once in `main`

```dart
final downloads = DownloadService();
await downloads.init(
  config: DownloadConfig(
    notifications: {
      'models': DownloadNotifications(
        running: DownloadNotificationText('downloading'.tr, '{displayName} {progress}'),
        complete: DownloadNotificationText('downloadComplete'.tr, '{displayName}'),
        error: DownloadNotificationText('downloadFailed'.tr, '{displayName}'),
        paused: DownloadNotificationText('downloadPaused'.tr, '{displayName}'),
      ),
    },
    // Runs for every completed download, including ones that finished
    // while the app was closed (reported on the next launch).
    onCompleted: (state) async {
      if (state.id.startsWith('ai_index_')) await unpack(state.id);
    },
  ),
);
Get.put(downloads, permanent: true);
Get.put(DownloadController(), permanent: true);
```

### 2. Start, pause, resume, cancel

```dart
const request = DownloadRequest(
  id: 'tasmee_model',                // stable id you choose
  url: 'https://github.com/.../model.onnx',
  fallbackUrl: 'https://gitlab.com/.../model.onnx',
  fileName: 'model.onnx',
  directory: 'tasmee',               // under applicationSupport by default
  group: 'models',
  displayName: 'Tasmee model',
);

final c = DownloadController.instance;
await c.service.requestNotificationPermission(); // when the user taps download
await c.start(request);   // no-op if running, resumes if paused, completes if the file exists
await c.pause('tasmee_model');
await c.resume('tasmee_model');
await c.cancel('tasmee_model');
await c.remove(request);  // cancel + delete file
final path = await c.service.filePath(request);
```

### 3. Show progress

```dart
GetBuilder<DownloadController>(
  id: 'tasmee_model',      // or a group id, e.g. 'models'
  builder: (c) {
    final state = c.stateOf('tasmee_model');
    if (state?.isCompleted ?? false) return const Icon(Icons.check);
    return LinearProgressIndicator(value: state?.progress ?? 0);
  },
);
```

`DownloadState` carries `status`, `progress` (0–1), `totalBytes`,
`receivedBytes`, `networkSpeedMBps`, `timeRemaining`, `error` and
`usedFallback`. After a restart the last known state is restored, so the UI
shows the right progress immediately.

## Platform setup

### Android — `android/app/src/main/AndroidManifest.xml`

```xml
<uses-permission android:name="android.permission.POST_NOTIFICATIONS" />
```

That is all by default. Downloads run through WorkManager; since every task
allows pausing, Android's 9-minute limit only pauses a large download and it
resumes automatically in the next cycle. No foreground service, so no
`FOREGROUND_SERVICE` permission and no Play Console declaration.

Optional: set `androidForegroundThresholdMb` to run files above that size as
a foreground service (`dataSync`). This needs a `running` notification for the
group, and in the manifest:

```xml
<uses-permission android:name="android.permission.FOREGROUND_SERVICE_DATA_SYNC" />

<application ...>
  <service
    android:name="androidx.work.impl.foreground.SystemForegroundService"
    android:foregroundServiceType="dataSync"
    tools:node="merge" />
</application>
```

### iOS — `ios/Runner/AppDelegate.swift`

```swift
UNUserNotificationCenter.current().delegate = self as UNUserNotificationCenterDelegate
```

If the app uses `UIScene` / `FlutterImplicitEngineDelegate`, also forward
`handleEventsForBackgroundURLSession` to
`BDPlugin.handleEventsForBackgroundURLSession` (see the
`background_downloader` lifecycle docs).

### macOS

Add `com.apple.security.network.client` to both entitlements files.

## Limits

- If the user force-quits the app (swipes it away), iOS and Android may stop
  the transfer. The partial file is kept, so the next `start` resumes it.
- On the web, file operations are no-ops; `ApiClient` works normally.
