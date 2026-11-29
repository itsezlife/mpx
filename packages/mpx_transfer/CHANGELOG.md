# Changelog

## 0.0.1 (unreleased)

First release: transfer jobs for mpx on one `Transfers` facade.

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
