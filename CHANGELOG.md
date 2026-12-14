## 0.1.0

- `ApiClient` moved from the apps, with `ApiClient.configure(ApiClientConfig)`
  for baseUrl, timeouts, headers, interceptors and logging. Same public API,
  plus optional `cancelToken` and `responseType`.
  - A cancelled request no longer tries the fallback URL.
  - `request` no longer mutates the caller's `headers` map when adding a token.
- `DownloadService` and `DownloadController`: background downloads that
  survive app suspension, resume after interruption, retry from a fallback
  URL, and restore their state after a restart.
