// ignore_for_file: lines_longer_than_80_chars
/// The arbitration table, written by hand from the feature table and not from
/// the presets, so a changed cell fails its own case.
///
/// A cell is a code and the row it comes from; `*` marks one that row only
/// implies. `a/b` is `a` with "pause while recording" on and `b` with it off.
abstract final class ArbitrationMatrices {
  /// The columns: what holds.
  static const List<String> columns = [
    'videoSound',
    'voiceMessage',
    'roundMessage',
    'music',
    'voiceRecording',
    'roundRecording',
    'recordedPreview',
    'call',
  ];

  /// android.
  static const String android = '''
V-04 | videoSound | p A-11* | pp A-11 | p A-11 | pp A-11 | xm A-08 | xm A-08 | p A-10* | + A-16*
V-01, V-02 | voiceMessage | p A-11* | s A-04 | s A-04 | pb A-02 | xm A-08 | xm A-08 | p A-10* | + A-16*
V-01, V-02 | roundMessage | p A-11* | s A-04 | s A-04 | pb A-02 | xm A-08 | xm A-08 | p A-10* | + A-16*
V-01 | music | p A-11* | s A-03 | s A-03 | s A-04 | xm A-08 | xm A-08 | p A-10* | + A-16*
V-03 | voiceRecording | pp/+ A-05* | pp/+ A-05 | pp/+ A-05 | pp/+ A-05 | xm A-09 | xm A-09 | p A-10* | xc A-16
V-03 | roundRecording | pp/+ A-06* | pp/+ A-06 | pp/+ A-06 | pp/+ A-06 | xm A-09 | xm A-09 | p A-10* | xc A-16
V-16 | recordedPreview | p A-10 | p A-10 | p A-10 | p A-10 | xm A-08* | xm A-08* | s A-10* | + A-16*
V-46 | shortSound | + A-22 | + A-22 | + A-22 | + A-22 | xm A-23 | xm A-23 | + A-22* | + A-22*
V-46 | notificationSound | + A-22 | + A-22 | + A-22 | + A-22 | xm A-23 | xm A-23 | + A-22* | xc R3
V-04 | call | pp A-14* | pp A-14 | pp A-14 | pp A-14 | s A-14* | s A-14* | p A-14* | xc A-14*
V-04 | interruption | p A-15 | p A-15 | p A-15 | p A-15 | s A-15 | s A-15 | p A-15* | + A-15*
V-04 | lostForGood | p A-17 | p A-17 | p A-17 | p A-17 | + A-08 | + A-08 | p A-17* | + A-17*
V-04 | lostBriefly | pp A-18 | pp A-18 | pp A-18 | pp A-18 | + A-08 | + A-08 | p A-18* | + A-18*
V-05 | duckRequest | d20 A-19 | d20 A-19 | d20 A-19 | d20 A-19 | + A-19* | + A-19* | d20 A-19* | + A-19*
V-32 | outputGone | p P-43* | p P-43 | p P-43 | p P-43 | + P-43* | + P-43* | p P-43* | + P-43*
V-32 | servicesReset | + A-25 | + A-25 | + A-25 | + A-25 | + A-25 | + A-25 | + A-25 | + A-25
V-05 | anotherApp | + A-12* | + A-12* | + A-12* | + A-12* | + A-12* | + A-12* | + A-12* | + A-12*
V-04 | anotherTab | + A-27 | + A-27 | + A-27 | + A-27 | + A-27 | + A-27 | + A-27 | + A-27
''';

  /// ios.
  static const String ios = '''
V-04 | videoSound | p A-11* | p A-11 | p A-11 | p A-11 | s A-08 | s A-08 | p A-11* | w A-14
V-01, V-02 | voiceMessage | p A-01 | s A-04 | s A-04 | p A-02 | s A-08 | s A-08 | p A-10* | w A-14
V-01, V-02 | roundMessage | p A-01 | s A-04 | s A-04 | p A-02 | s A-08 | s A-08 | p A-10* | w A-14
V-01 | music | p A-01 | s A-03 | s A-03 | s A-04 | s A-08 | s A-08 | p A-10* | w A-14
V-03 | voiceRecording | p A-05 | p A-05 | p A-05 | p A-05 | xm A-09 | xm A-09 | p A-05* | xc A-16
V-03 | roundRecording | p/+ A-06 | p/+ A-06 | p/+ A-06 | p/+ A-06 | xm A-09 | xm A-09 | p A-06* | xc A-16
V-16 | recordedPreview | p A-10 | p A-10 | p A-10 | p A-10 | s A-08 | s A-08 | s A-10* | w A-14
V-46 | shortSound | + A-24 | + A-24 | + A-24 | + A-24 | + A-23 | + A-23 | + A-24 | + A-24
V-46 | notificationSound | + A-22 | + A-22 | + A-22 | + A-22 | xm R3 | xm R3 | + A-22 | xc R3
V-04 | call | p A-14 | p A-14 | p A-14 | p A-14 | s A-14 | s A-14 | p A-14 | xc A-14*
V-04 | interruption | p A-15 | p A-15 | p A-15 | p A-15 | s A-15 | s A-15 | p A-15 | + A-15
V-04 | lostForGood | p A-17 | p A-17 | p A-17 | p A-17 | s A-08 | s A-08 | p A-17 | + A-15
V-04 | lostBriefly | p A-18 | p A-18 | p A-18 | p A-18 | s A-08 | s A-08 | p A-18 | + A-15
V-05 | duckRequest | + A-19 | + A-19 | + A-19 | + A-19 | + A-19 | + A-19 | + A-19 | + A-19
V-32 | outputGone | p P-43 | p P-43 | p P-43 | p P-43 | + P-43* | + P-43* | p P-43 | + P-43*
V-32 | servicesReset | + A-25 | + A-25 | + A-25 | + A-25 | + A-25 | + A-25 | + A-25 | + A-25
V-05 | anotherApp | + A-12* | + A-12* | + A-12* | + A-12* | + A-12* | + A-12* | + A-12* | + A-12*
V-04 | anotherTab | + A-27 | + A-27 | + A-27 | + A-27 | + A-27 | + A-27 | + A-27 | + A-27
''';

  /// desktop.
  static const String desktop = '''
V-04 | videoSound | s A-11* | p A-11 | p A-11 | p A-11 | xm A-08* | xm A-08* | p A-11* | + A-16*
V-01, V-02 | voiceMessage | + A-01 | s500 A-04 | s500 A-04 | d5 A-02 | xm A-08* | xm A-08* | s500 A-10* | + A-16*
V-01, V-02 | roundMessage | + A-01 | s500 A-04 | s500 A-04 | d5 A-02 | xm A-08* | xm A-08* | s500 A-10* | + A-16*
V-01 | music | + A-01 | e5 A-03 | e5 A-03 | s500 A-04 | xm A-08* | xm A-08* | e5 A-10* | + A-16*
V-03 | voiceRecording | pp A-05 | pp A-05 | pp A-05 | pp A-05 | xm A-09 | xm A-09 | p A-05* | xc A-16*
V-03 | roundRecording | pp A-06 | pp A-06 | pp A-06 | pp A-06 | xm A-09 | xm A-09 | p A-06* | xc A-16*
V-16 | recordedPreview | + A-10 | s500 A-10 | s500 A-10 | d5 A-10 | + A-10* | + A-10* | s500 A-10* | + A-16*
V-46 | shortSound | + A-22 | n20 A-22 | n20 A-22 | n20 A-22 | + A-23 | + A-23 | n20 A-22 | + A-22*
V-46 | notificationSound | + A-22 | n20 A-22 | n20 A-22 | n20 A-22 | xm R3 | xm R3 | n20 A-22 | xc R3
V-04 | call | pp A-14 | pp A-14 | pp A-14 | pp A-14 | s A-14* | s A-14* | pp A-14 | xc A-14*
V-04 | interruption | + A-15 | + A-15 | + A-15 | + A-15 | + A-15 | + A-15 | + A-15 | + A-15
V-04 | lostForGood | + A-17 | + A-17 | + A-17 | + A-17 | + A-17 | + A-17 | + A-17 | + A-17
V-04 | lostBriefly | + A-18 | + A-18 | + A-18 | + A-18 | + A-18 | + A-18 | + A-18 | + A-18
V-05 | duckRequest | + A-19 | + A-19 | + A-19 | + A-19 | + A-19 | + A-19 | + A-19 | + A-19
V-32 | outputGone | + P-43 | + P-43 | + P-43 | + P-43 | + P-43 | + P-43 | + P-43 | + P-43
V-32 | servicesReset | + A-25 | + A-25 | + A-25 | + A-25 | + A-25 | + A-25 | + A-25 | + A-25
V-05 | anotherApp | + A-12* | + A-12* | + A-12* | + A-12* | + A-12* | + A-12* | + A-12* | + A-12*
V-04 | anotherTab | + A-27 | + A-27 | + A-27 | + A-27 | + A-27 | + A-27 | + A-27 | + A-27
''';

  /// web.
  static const String web = '''
V-04 | videoSound | p A-11* | pp A-11 | pp A-11 | pp A-11 | xm A-08 | xm A-08 | + A-10* | + A-14
V-01, V-02 | voiceMessage | p A-11 | s A-04 | s A-04 | s A-02 | xm A-08 | xm A-08 | + A-10* | + A-14
V-01, V-02 | roundMessage | p A-11 | s A-04 | s A-04 | s A-02 | xm A-08 | xm A-08 | + A-10* | + A-14
V-01 | music | p A-11 | s A-03 | s A-03 | s A-04 | xm A-08 | xm A-08 | + A-10* | + A-14
V-03 | voiceRecording | pp A-05 | pp A-05 | pp A-05 | pp A-05 | xm A-09 | xm A-09 | + A-10* | xc A-16*
V-03 | roundRecording | pp A-06 | pp A-06 | pp A-06 | pp A-06 | xm A-09 | xm A-09 | + A-10* | xc A-16*
V-16 | recordedPreview | + A-10 | + A-10 | + A-10 | + A-10 | + A-10 | + A-10 | s A-10* | + A-14
V-46 | shortSound | + A-22 | + A-22 | + A-22 | + A-22 | + A-23 | + A-23 | + A-22* | + A-22*
V-46 | notificationSound | + A-22 | + A-22 | + A-22 | + A-22 | xm R3 | xm R3 | + A-22* | xc R3
V-04 | call | + A-14 | + A-14 | + A-14 | + A-14 | s A-14* | s A-14* | + A-14 | xc A-14*
V-04 | interruption | + A-15 | + A-15 | + A-15 | + A-15 | + A-15 | + A-15 | + A-15 | + A-15
V-04 | lostForGood | p A-17 | p A-17 | p A-17 | p A-17 | + A-17* | + A-17* | p A-17* | + A-17*
V-04 | lostBriefly | p A-18 | p A-18 | p A-18 | p A-18 | + A-18* | + A-18* | p A-18* | + A-18*
V-05 | duckRequest | + A-19 | + A-19 | + A-19 | + A-19 | + A-19 | + A-19 | + A-19 | + A-19
V-32 | outputGone | + P-43 | + P-43 | + P-43 | + P-43 | + P-43 | + P-43 | + P-43 | + P-43
V-32 | servicesReset | + A-25 | + A-25 | + A-25 | + A-25 | + A-25 | + A-25 | + A-25 | + A-25
V-05 | anotherApp | + A-12* | + A-12* | + A-12* | + A-12* | + A-12* | + A-12* | + A-12* | + A-12*
V-04 | anotherTab | p A-27 | p A-27 | p A-27 | p A-27 | + A-27 | + A-27 | + A-27 | + A-27
''';

  /// The one column an app that plays only video changes, on every platform.
  static const String videoOnly = '''
V-04 | videoSound | p A-11
V-04 | interruption | pp A-15
V-04 | lostForGood | p A-17
V-04 | lostBriefly | pp A-18
V-05 | duckRequest | pp A-19
V-32 | outputGone | p P-43
''';
}
