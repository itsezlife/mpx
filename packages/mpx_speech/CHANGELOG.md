# Changelog

## Unreleased

- Live speech in another language goes on in it when English follows
  (`SpeechLanguageRules.keepsWithEnglish`): the models write English within it. A
  change of language is told from the last seconds (`recentSpeech`), for as long as
  somebody speaks.
- A picked language is the person's choice from then on
  (`LiveSpeechPolicy.keepsPicked`).
- What a model needs is fetched side by side, so a first download takes about as
  long as the model alone.
- A language chosen with `SpeechModelStore.choose` is taken up by a text that is
  being written. When its model, or that of a picked language, has to be fetched,
  the words of the other language go at once.
- `DeviceSpeech`: the engine, its models and both recognisers in one, by one
  `DeviceSpeechPolicy`. It follows an engine that opens later.
- An engine that did not open is tried again at the next use, after
  `SpeechEnginePolicy.opensAgainAfter`. Only a device without one refuses
  recordings for good.
- `SpeechFetchPolicy.of` and `ClipHearingPolicy.of` have a preset per platform.
  `onlyOn` narrows a policy to some networks; `asksForModel` lets a request for a
  text fetch its model.
- A download nobody asked for stops where the policy turns against it. A pause is
  kept over a restart.
- **Breaking**: `SpeechModelStore.engineVersion` is a function; pass
  `engine.version`. Ids are `SpeechModelId`, hashes `SpeechFileHash`.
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
