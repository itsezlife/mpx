# Changelog

## 0.0.1 (unreleased)

First release: transfer jobs for mpx on one `Transfers` facade.

- A retry of an item whose prepared file is gone prepares it again, with its
  edits. `retryItem(source:)` answers false for an item prepared with edits: a
  picked file would be sent without them.

- An edited item is a reuse hit only for the same edits of the same source;
  `ReuseKey.host` and `ReuseKey.file` take `edits`.

- Publish work holds the OS envelope. A `system` publish job that is
  preparing, uploading, publishing or held for the network keeps an
  envelope up after its uploads drained, and where the platform's rule is
  `always` (iOS) starts one for a publish with nothing to upload (the
  background task only, no Live Activity). A job waiting on its owner
  (held, no items, a failed item), its publisher's registration or the
  user holds nothing. After the system ended or the platform refused such
  an envelope, or the user cancelled all, publish work alone starts none
  until it drains or the app is back in the foreground.

- `PublishJob.setPayload` replaces the payload of any job its publisher
  has not been called for yet (preparing, uploading, waiting for its
  ordering group or its publisher), not only a held one before its commit,
  so an owner can change what a job will send while its items upload.
  Once a call was made it answers false: the remote end may hold the old
  payload under the job's key. Code that relied on `false` for a job made
  without `hold` now sees `true` until the first call.

- A publish that fails on the network is held, never failed. A publisher
  answers `PublishOutcome.unreachable` (a lost connection, a timeout, a
  server error, a rate limit, with the remote end's `retryAfter` when it
  named one): the job reads `paused(awaitingNetwork)` while offline and
  publishes again when connectivity comes back, or `paused(awaitingRetry)`
  while online and publishes again after its backoff, always with the same
  idempotency key. A publisher that throws while offline is held the same
  way; online a throw still fails the job `publisherError`. Only
  `rejected` fails a job. A held job keeps its place in its ordering
  group, so the jobs behind it publish after it, in order. Before, any
  throw failed the job and nothing tried it again.
- An upload whose tries run out on a failure that may pass (a retryable
  network or server failure) is held instead of failed:
  `PauseReason.awaitingRetry` while online, for `TransientBackoff`'s delay
  (1 s doubling, at most 60 s, no limit; `Transfers.open(backoff:)`), and
  `awaitingNetwork` while offline. Only a failure that cannot pass fails
  it. Downloads are unchanged. Code that read a failed upload after a
  transient failure now sees it paused; a switch over `PauseReason` gains
  `awaitingRetry`, and one over `PublishOutcome` gains `unreachable`.
- A job paused `awaitingNetwork` or `awaitingRetry` runs again at a start
  while online. Before, an upload paused `awaitingNetwork` waited for the
  connectivity to change, even when the app started online.
- `UploadsHarness.open(online:, backoff:)` and `restart` / `kill`
  `(online:)`; `TransfersHarness.open(backoff:)`.

- `PublishItemSnapshot.sent`: the media an item is sent as (its
  preparation's output, or the media the host prepared), from when it is
  known until the item is uploaded, after a restart too. A host that keeps
  the file of its own sent item (to save the compressed picture, as the
  message was sent, rather than the original the user picked) reads it from
  there. Before, the prepared file was known only inside the job, and a save
  of one's own item read the original, with its capture date.
- `TransferEnvelope.notificationAccess`, `requestNotificationAccess` and
  `openNotificationSettings`, with `TransferNotificationAccess` (`granted`,
  `askable`, `blocked`, `notRequired`): a host reads and asks for the
  permission the envelope's notification needs on Android 13 and later,
  and opens the settings after a refusal for good. The plugin still never
  asks by itself. Before, a host had no way to ask from Dart, and an
  envelope that started without the permission showed nothing in the
  drawer. iOS answers `notRequired`. `FakeTransferEnvelope` takes `access`
  and `answerToRequest` and counts `prompts` and `settingsOpened`; an
  implementation of `TransferEnvelope` gains the three members.
- `EnvelopeOp.notificationAccess`: the access read or asked for (info),
  and an envelope that started with its notification hidden (warning,
  `at: start`).
- A publish job item whose upload the reuse table answered reads
  `AssetTransfer.sent` until its job publishes and aliases its keys, as an
  uploaded item does, and `cancel(key)` drops it from its job. Before, it
  had no upload to read and read `none`: an album item sent before showed
  no check while its album waited for its other items and its publish.
- A publish job item reads `AssetTransfer.waitingToSend` from its job's
  start until its first bytes go out: before its preparation, through it,
  queued, and in the moment its upload ids are journaled before its
  upload is queued, where it read `none` and its ring went out.
- Transfer jobs with one `TransferState`, a `TransferId`, the host's tag
  and a durability (`inProcess`, or `system` inside the platform's OS
  envelope); `watch(filter)`, `pause`, `resume`, `retry(id, source:)`,
  `cancel`, `setPriority` and `connectivityChanged`.
- A journal that brings every job back after any kill: a file beside the
  bytes cache on the VM, OPFS on the web (in memory where neither is). A
  state is flushed at once, progress at most every 250 ms; a remote end's
  finish answer is kept, so an upload never fails for a kill after it.
- Uploads through `UploadTransport`: `MultipartUploadTransport`,
  `NumberedPartsTransport` (with `presignedMultipart` for S3, R2 and GCS)
  and `TusUploadTransport`, in two lanes under a shared connection cap,
  resuming with what the remote end holds. Progress never goes back.
- Publish jobs (`publish`, `upload`, `registerPublisher`, `watchJobs`):
  items prepared through `MediaPreparation`, uploaded, then published once
  with one idempotency key; failure policies, retry of what failed,
  ordering groups, hold and commit, item removal, byte-weighted progress
  and `PublishFailureReason` for every failure. Server keys are aliased in
  the bytes cache after a publish, at the next start if a kill or a
  failed alias got in the way.
- A reuse table, so the same media sent again is neither prepared nor
  uploaded while its transport judges the stored reference good.
- Tracked downloads and uploads through `tracked`, the core's
  `TrackedTransfers`, for the asset cache scope and the media saver; on the
  web, where the store lends no file, `readBytes` reads a whole content.
  A publish item whose uploads are not made yet (its preparation ahead of
  it) reads `waiting`, so every item of a message on its way shows its
  ring from the job's start; before, it read `none` until its upload was
  queued, and only the item uploading showed one.
- Page sources on the web (`SourceBytes.blob`, `SourceBytes.memory`),
  copied into OPFS so a job survives a reload; on the VM bytes in memory
  are written to a file, and `SourceBytes.file` is read where it is.
- OS envelopes: `AndroidTransferEnvelope` (user-initiated data transfer
  job, `dataSync` service before Android 14) and `IosTransferEnvelope`
  (background task, continued-processing task on iOS 26), configured with
  `TransferEnvelopeSetup`; see the README for the host's manifest and
  `Info.plist` entries.
- Diagnostics through `MpxDiagnostics` with no user content,
  `debugSnapshot()`, and `mpx.trace` timeline sections.
- `testing.dart`: fakes (envelope, transport, publisher, source copies,
  source files), contracts and harnesses over the real engine.
