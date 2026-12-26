/// What a record session does with a recording as long as it may be.
enum RecordAtLongest {
  /// It ends into its preview.
  preview,

  /// It is sent while it is held, and ends into its preview otherwise.
  sendHeld,

  /// It is sent, held or locked.
  send,
}
