# Changelog

## Unreleased

- `DeviceRecordRecogniser` writes live speech down while it is said, and anew
  when another language is heard. `LiveSpeechPolicy` has its rules, and
  `LastHeardLanguage` keeps the language for the next time.
- `DeviceClipRecogniser` writes recordings down: it tells the language, fetches
  the model, and gives the text as it comes, with the time of every word.
- `SpeechMeter` tells how much of a sound is speech.
- `SpeechEngine`: one engine for the app, which live speech and recordings take
  turns on, with its memory, heat, threads and breakdowns in
  `SpeechEnginePolicy`.
- `SpeechModelStore` fetches, checks, keeps, updates and deletes the models of
  speech recognition, on every platform and on the web.
- `SpeechRouter`, `SpeechCandidates` and `LanguageWatch` choose the language
  and the model that writes it.
- `ClipResampler` and `LiveResampler` make sound of any rate 16 kHz.
