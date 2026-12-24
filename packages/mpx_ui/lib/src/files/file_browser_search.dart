import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:mpx_library/mpx_library.dart';
import 'package:mpx_ui/src/files/file_browser_op.dart';

/// Where a file browser's search stands.
@immutable
sealed class FileSearchPhase {
  const FileSearchPhase();

  /// No search is open.
  const factory FileSearchPhase.closed() = FileSearchPhase$Closed;

  /// Open with nothing to show yet: nothing is typed, or the first query
  /// rests before it is searched for.
  const factory FileSearchPhase.typing() = FileSearchPhase$Typing;

  /// Results of a query. They stay while the next query rests.
  const factory FileSearchPhase.results({
    required FileSearchQuery query,
    required List<IntakeFile> local,
    required bool localComplete,
    required FileRemotePhase remote,
  }) = FileSearchPhase$Results;

  /// Whether the search is open.
  bool get isOpen => switch (this) {
    FileSearchPhase$Closed() => false,
    FileSearchPhase$Typing() || FileSearchPhase$Results() => true,
  };
}

/// [FileSearchPhase.closed].
final class FileSearchPhase$Closed extends FileSearchPhase {
  /// Creates the phase.
  const FileSearchPhase$Closed();
}

/// [FileSearchPhase.typing].
final class FileSearchPhase$Typing extends FileSearchPhase {
  /// Creates the phase.
  const FileSearchPhase$Typing();
}

/// [FileSearchPhase.results].
final class FileSearchPhase$Results extends FileSearchPhase {
  /// Creates the phase.
  const FileSearchPhase$Results({
    required this.query,
    required this.local,
    required this.localComplete,
    required this.remote,
  });

  /// The query these are the results of; the text typed may be ahead of it.
  final FileSearchQuery query;

  /// The browser's own files that match: the shown folder's, or the recent
  /// ones at the root. Shown first, without a header.
  final List<IntakeFile> local;

  /// Whether every one of the browser's own files was looked at; false while
  /// they are still being read, and [local] may grow.
  final bool localComplete;

  /// What the host's search source found, shown under [local].
  final FileRemotePhase remote;

  /// Whether there is nothing to show and nothing is still to come: the
  /// no-results state.
  bool get isNothing =>
      local.isEmpty &&
      localComplete &&
      switch (remote) {
        FileRemotePhase$Off() || FileRemotePhase$Nothing() => true,
        FileRemotePhase$Loading() ||
        FileRemotePhase$Ready() ||
        FileRemotePhase$Failed() => false,
      };

  /// Whether the host's source failed and the browser's own files, all looked
  /// at, have no match either: the failed state. It is not [isNothing], for
  /// there may be files that match.
  bool get isFailed =>
      local.isEmpty &&
      localComplete &&
      switch (remote) {
        FileRemotePhase$Failed() => true,
        FileRemotePhase$Off() ||
        FileRemotePhase$Nothing() ||
        FileRemotePhase$Loading() ||
        FileRemotePhase$Ready() => false,
      };
}

/// What the host's search source has for the query.
@immutable
sealed class FileRemotePhase {
  const FileRemotePhase();

  /// It is not asked: there is none, or a folder is searched.
  const factory FileRemotePhase.off() = FileRemotePhase$Off;

  /// The query rests, or the source is being asked.
  const factory FileRemotePhase.loading() = FileRemotePhase$Loading;

  /// Files found.
  const factory FileRemotePhase.ready(
    List<FileSearchSection> sections, {
    bool hasMore,
    bool loadingMore,
  }) = FileRemotePhase$Ready;

  /// No file matches.
  const factory FileRemotePhase.nothing() = FileRemotePhase$Nothing;

  /// The search did not run.
  const factory FileRemotePhase.failed() = FileRemotePhase$Failed;
}

/// [FileRemotePhase.off].
final class FileRemotePhase$Off extends FileRemotePhase {
  /// Creates the phase.
  const FileRemotePhase$Off();
}

/// [FileRemotePhase.loading].
final class FileRemotePhase$Loading extends FileRemotePhase {
  /// Creates the phase.
  const FileRemotePhase$Loading();
}

/// [FileRemotePhase.ready].
final class FileRemotePhase$Ready extends FileRemotePhase {
  /// Creates the phase.
  const FileRemotePhase$Ready(
    this.sections, {
    this.hasMore = false,
    this.loadingMore = false,
  });

  /// The sections, a header once each: a section that goes on in the next
  /// page is one. A file already among the local matches is left out, so
  /// there may be none.
  final List<FileSearchSection> sections;

  /// Whether files follow the ones read.
  final bool hasMore;

  /// Whether the next page is being read.
  final bool loadingMore;
}

/// [FileRemotePhase.nothing].
final class FileRemotePhase$Nothing extends FileRemotePhase {
  /// Creates the phase.
  const FileRemotePhase$Nothing();
}

/// [FileRemotePhase.failed].
final class FileRemotePhase$Failed extends FileRemotePhase {
  /// Creates the phase.
  const FileRemotePhase$Failed();
}

/// The browser's own files as a search sees them, and whether these are all
/// of them.
typedef FileSearchScope = ({List<IntakeFile> files, bool complete});

/// Runs a file browser's search: a query rests, then the browser's own files
/// are matched and the host's source is asked, each after its own debounce;
/// an answer to an older query is dropped.
final class FileSearchReader extends ValueNotifier<FileSearchPhase> {
  /// Creates a closed search over [scope] and [source].
  FileSearchReader({
    required this.scope,
    required this.completeScope,
    required this.localDebounce,
    required this.remoteDebounce,
    this.source,
  }) : super(const FileSearchPhase.closed());

  /// Answers the browser's own files, as read so far.
  final FileSearchScope Function() scope;

  /// Asks the browser to read the files [scope] still misses; it calls
  /// [refresh] as they come.
  final VoidCallback completeScope;

  /// The host's source, or null.
  final FileSearchSource? source;

  /// How long a query rests before the browser's own files are matched.
  final Duration localDebounce;

  /// How long a query rests before [source] is asked.
  final Duration remoteDebounce;

  static final FileSearchQuery _empty = FileSearchQuery('');

  bool _asksSource = false;
  FileSearchQuery _query = _empty;
  FileNameMatcher? _matcher;
  Timer? _local;
  Timer? _remote;
  // Goes up with every query: an answer of another number is stale.
  int _request = 0;
  FileRemotePhase _remotePhase = const FileRemotePhase.off();
  // As the source gave them; the phase leaves out the local matches.
  List<FileSearchSection> _sections = const [];
  FileCursor? _next;

  /// Opens the search; [asksSource] when the host's source takes part.
  void open({required bool asksSource}) {
    if (value.isOpen) return;
    _asksSource = asksSource;
    value = const FileSearchPhase.typing();
  }

  /// Takes the [text] of the field. The same query again asks nothing.
  void type(String text) {
    final query = FileSearchQuery(text);
    if (!value.isOpen || query == _query) return;
    _reset(query);
    if (query.isEmpty) {
      value = const FileSearchPhase.typing();
      return;
    }
    _local = Timer(localDebounce, () {
      _matcher = FileNameMatcher(query);
      _publish();
    });
    if (source case final source? when _asksSource) {
      _remotePhase = const FileRemotePhase.loading();
      _remote = Timer(remoteDebounce, () => unawaited(_ask(source)));
    }
  }

  /// Matches the browser's own files again: they changed.
  void refresh() => _publish();

  /// Asks the source for the next page; nothing while one is on its way or
  /// when none follows.
  Future<void> loadMore() async {
    final source = this.source;
    if (source == null || _next == null) return;
    if (_remotePhase case FileRemotePhase$Ready(loadingMore: false)) {
      _remotePhase = FileRemotePhase.ready(
        _sections,
        hasMore: true,
        loadingMore: true,
      );
      _publish();
      await _ask(source, cursor: _next);
    }
  }

  /// Closes the search and forgets the query.
  void close() {
    _reset(_empty);
    if (value.isOpen) value = const FileSearchPhase.closed();
  }

  void _reset(FileSearchQuery query) {
    _local?.cancel();
    _remote?.cancel();
    _request++;
    _query = query;
    _matcher = null;
    _remotePhase = const FileRemotePhase.off();
    _sections = const [];
    _next = null;
  }

  Future<void> _ask(FileSearchSource source, {FileCursor? cursor}) async {
    final request = _request;
    final query = _query;
    FileSearchOutcome outcome;
    StackTrace? thrown;
    try {
      outcome = await source.search(query, cursor: cursor);
    } on Object catch (error, stackTrace) {
      // Outside the source's contract. Only the type is told: a message may
      // hold the query.
      outcome = FileSearchOutcome.failed(code: 'threw.${error.runtimeType}');
      thrown = stackTrace;
    }
    final stale = request != _request;
    FileBrowserOp.reportSearch(
      query,
      outcome,
      more: cursor != null,
      stale: stale,
      stackTrace: thrown,
    );
    if (stale) return;
    // What an earlier page gave stays when a further one gives nothing.
    _next = null;
    switch (outcome) {
      case FileSearchOutcome$Page(:final sections, :final next):
        _next = next;
        _sections = _joined(_sections, sections);
        _remotePhase = FileRemotePhase.ready(_sections, hasMore: next != null);
      case _ when _sections.isNotEmpty:
        _remotePhase = FileRemotePhase.ready(_sections);
      case FileSearchOutcome$Nothing():
        _remotePhase = const FileRemotePhase.nothing();
      case FileSearchOutcome$Failed():
        _remotePhase = const FileRemotePhase.failed();
    }
    _publish();
  }

  // A section cut by a page goes on at the start of the next one.
  static List<FileSearchSection> _joined(
    List<FileSearchSection> held,
    List<FileSearchSection> more,
  ) => switch ((held, more)) {
    ([...final before, final last], [final first, ...final after])
        when last.header == first.header =>
      [
        ...before,
        FileSearchSection(last.header, [...last.files, ...first.files]),
        ...after,
      ],
    _ => [...held, ...more],
  };

  // The local matches come first, so nothing shows before the query rested
  // for them, whichever debounce is the longer one.
  void _publish() {
    final matcher = _matcher;
    if (matcher == null) return;
    final (:files, :complete) = scope();
    final local = [
      for (final file in files)
        if (matcher.matchesFile(file)) file,
    ];
    value = FileSearchPhase.results(
      query: _query,
      local: local,
      localComplete: complete,
      remote: _without(local),
    );
    if (!complete) completeScope();
  }

  FileRemotePhase _without(List<IntakeFile> local) {
    final shown = {for (final file in local) file.source};
    return switch (_remotePhase) {
      FileRemotePhase$Ready(:final sections, :final hasMore, :final loadingMore)
          when shown.isNotEmpty =>
        FileRemotePhase.ready(
          [
            for (final FileSearchSection(:header, :files) in sections)
              if ([
                    for (final file in files)
                      if (!shown.contains(file.source)) file,
                  ]
                  case final rest && [_, ...])
                FileSearchSection(header, rest),
          ],
          hasMore: hasMore,
          loadingMore: loadingMore,
        ),
      final phase => phase,
    };
  }

  @override
  void dispose() {
    _reset(_empty);
    super.dispose();
  }
}
