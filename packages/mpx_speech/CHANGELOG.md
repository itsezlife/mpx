# Changelog

## Unreleased

- `SpeechEngine`: one engine for the app, which live speech and recordings take
  turns on, with its memory, heat, threads and breakdowns in
  `SpeechEnginePolicy`.
- `SpeechModelStore` fetches, checks, keeps, updates and deletes the models of
  speech recognition, on every platform and on the web.
- `SpeechRouter`, `SpeechCandidates` and `LanguageWatch` choose the language
  and the model that writes it.
- `ClipResampler` and `LiveResampler` make sound of any rate 16 kHz.
