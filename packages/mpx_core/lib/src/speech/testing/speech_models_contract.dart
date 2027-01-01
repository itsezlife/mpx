import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/src/speech/speech_models.dart';
import 'package:mpx_core/src/speech/spoken_language.dart';

/// What a [SpeechModels] contract run needs.
final class SpeechModelsHarness {
  /// Creates a harness around [models], with nothing fetched yet.
  const SpeechModelsHarness({
    required this.models,
    required this.arrive,
    required this.fail,
    this.offerUpdates,
    this.settle = pumpEventQueue,
    this.dispose,
  });

  /// The implementation under test. Its list has a model that serves more than
  /// one language, and another model.
  final SpeechModels models;

  /// Lets a part of what is being fetched arrive, or all of it.
  final FutureOr<void> Function({required bool all}) arrive;

  /// Breaks what is being fetched.
  final FutureOr<void> Function() fail;

  /// Gives every model that is here a newer file; null when a run cannot.
  final FutureOr<void> Function()? offerUpdates;

  /// Lets the implementation work.
  final Future<void> Function() settle;

  /// Releases what the harness made.
  final FutureOr<void> Function()? dispose;
}

/// The contract every [SpeechModels] meets; see its documentation.
abstract final class SpeechModelsContract {
  /// Runs it as a test group. [create] builds a fresh harness for each test.
  static void run(FutureOr<SpeechModelsHarness> Function() create) {
    group('SpeechModels contract', () {
      late SpeechModelsHarness harness;
      late SpeechModels models;
      late SpokenLanguage shared;
      late SpokenLanguage beside;
      late SpokenLanguage apart;

      SpeechModelsState now() => models.state.value;
      SpeechModel modelOf(SpokenLanguage language) => now().modelOf(language)!;

      setUp(() async {
        harness = await create();
        models = harness.models;
        for (var i = 0; i < 100; i++) {
          if (now().listing != SpeechModelsListing.looking) break;
          await harness.settle();
        }
        expect(now().listing, SpeechModelsListing.listed);
        shared = now().languages
            .firstWhere((entry) => now().sharedWith(entry.language).isNotEmpty)
            .language;
        beside = now().sharedWith(shared).first;
        apart = now().languages
            .firstWhere((entry) => entry.modelId != modelOf(shared).id)
            .language;
      });
      tearDown(() => harness.dispose?.call());

      Future<void> arrive({bool all = true}) async {
        await harness.arrive(all: all);
        await harness.settle();
      }

      Future<void> fetch(SpokenLanguage language) async {
        models.download(language);
        await harness.settle();
        await arrive();
        expect(modelOf(language).isReady, isTrue);
      }

      test('a model comes for every language it serves', () async {
        expect(now().hasModels, isFalse);
        models
          ..download(shared)
          ..download(beside);
        await harness.settle();
        expect(modelOf(shared).status, isA<SpeechModelStatus$Downloading>());
        await arrive();
        expect(modelOf(beside).isReady, isTrue);
        expect(modelOf(apart).isReady, isFalse);
        expect(now().hasModels, isTrue);
      });

      test('paused, it goes on from where it was', () async {
        models.download(shared);
        await harness.settle();
        await arrive(all: false);
        models.pause(shared);
        await harness.settle();
        final paused = modelOf(shared).status as SpeechModelStatus$Paused;
        expect(paused.download.received, greaterThan(0));
        await arrive();
        expect(modelOf(shared).status, paused);
        models.download(shared);
        await harness.settle();
        expect(
          (modelOf(shared).status as SpeechModelStatus$Downloading)
              .download
              .received,
          greaterThanOrEqualTo(paused.download.received),
        );
        await arrive();
        expect(modelOf(shared).isReady, isTrue);
      });

      test('one that does not arrive says so, and is asked again', () async {
        models.download(apart);
        await harness.settle();
        await harness.fail();
        await harness.settle();
        expect(
          modelOf(apart).status,
          const SpeechModelStatus.absent(hasFailed: true),
        );
        await fetch(apart);
      });

      test('deleted, its languages are gone and chosen no more', () async {
        await fetch(shared);
        await fetch(apart);
        models.choose([shared, beside, apart]);
        await harness.settle();
        models.delete(beside);
        await harness.settle();
        expect(modelOf(shared).status, const SpeechModelStatus.absent());
        expect(modelOf(apart).isReady, isTrue);
        expect(now().chosen, [apart]);
        models.deleteAll();
        await harness.settle();
        expect(now().hasModels, isFalse);
        expect(now().detectsLanguage, isTrue);
      });

      test('deleteAll stops what is being fetched', () async {
        models.download(apart);
        await harness.settle();
        models.deleteAll();
        await harness.settle();
        await arrive();
        expect(modelOf(apart).status, const SpeechModelStatus.absent());
      });

      test('the old file serves until the newer one is in', () async {
        final offer = harness.offerUpdates;
        if (offer == null) return markTestSkipped('has no updates');
        await fetch(shared);
        await offer();
        await harness.settle();
        expect(modelOf(shared).update, isNotNull);
        models.download(shared);
        await harness.settle();
        expect(modelOf(shared).isReady, isTrue);
        expect(
          modelOf(shared).update!.status,
          isA<SpeechModelStatus$Downloading>(),
        );
        await arrive();
        expect(modelOf(shared).isReady, isTrue);
        expect(modelOf(shared).update, isNull);
      });

      test('languages are chosen, and detected with none', () async {
        models.choose(const [SpokenLanguage('xx-none')]);
        await harness.settle();
        expect(now().detectsLanguage, isTrue);
        models.choose([shared]);
        await harness.settle();
        expect(now().chosen, [shared]);
        models.choose(const []);
        await harness.settle();
        expect(now().detectsLanguage, isTrue);
      });

      test('a variant is picked, and only that', () async {
        final entry = now().languages
            .where((entry) => entry.variants.length > 1)
            .firstOrNull;
        if (entry == null) return markTestSkipped('has no variants');
        final other = entry.variants.firstWhere(
          (variant) => variant != entry.variant,
        );
        final before = now();
        models.pickVariant(other);
        await harness.settle();
        expect(now().entryOf(entry.language)!.variant, other);
        expect(now().models, before.models);
        expect(now().chosen, before.chosen);
      });

      test('what there is not is ignored', () async {
        const nobody = SpokenLanguage('xx-none');
        final before = now();
        models
          ..download(nobody)
          ..pause(nobody)
          ..pause(shared)
          ..delete(nobody)
          ..pickVariant(nobody);
        await harness.settle();
        expect(now(), before);
      });
    });
  }
}
