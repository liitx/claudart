import 'dart:io';

import 'package:claudart/errors/failure_type.dart';
import 'package:claudart/logging/logger.dart';
import 'package:claudart/session/handoff_event.dart';
import 'package:claudart/session/handoff_listeners.dart';
import 'package:claudart/session/handoff_store.dart';
import 'package:claudart/session/invalid_handoff_transition_exception.dart';
import 'package:claudart/session/md_io.dart';
import 'package:claudart/session/session_state.dart';
import 'package:claudart/templates/handoff_template.dart';
import 'package:fake_async/fake_async.dart';
import 'package:test/test.dart';

import '../helpers/mocks.dart';

const _workspace = '/workspaces/app';
const _handoffFile = '$_workspace/handoff.md';
const _command = 'save';

String _handoffAt(HandoffStatus status) => withHandoffStatus(
      blankHandoff.replaceFirst('## Status\n\n', '## Status\n\nready-for-debug'),
      status,
    );

({HandoffStore store, MemoryFileIO io}) _store(HandoffStatus status) {
  final io = MemoryFileIO()..write(_handoffFile, _handoffAt(status));
  return (
    io: io,
    store: HandoffStore(
      io: io,
      handoffFile: _handoffFile,
      logger: SessionLogger.plain(io: io, workspacePath: _workspace),
      command: _command,
    ),
  );
}

void main() {
  group('$HandoffStore', () {
    test('apply writes the next status and returns what it wrote', () {
      final fixture = _store(HandoffStatus.readyForDebug);
      final written = fixture.store
          .apply(fixture.io.read(_handoffFile), HandoffEvent.debugStarted);
      expect(readHandoffStatus(written), HandoffStatus.debugInProgress);
      expect(fixture.io.read(_handoffFile), written);
    });

    test('apply records the move it made', () {
      final fixture = _store(HandoffStatus.readyForDebug);
      fixture.store
          .apply(fixture.io.read(_handoffFile), HandoffEvent.debugStarted);
      final log = fixture.io
          .read('$_workspace/logs/transitions.jsonl');
      expect(log, contains(HandoffEvent.debugStarted.name));
    });

    test('apply of a move the table lacks writes nothing and throws', () {
      final fixture = _store(HandoffStatus.readyForDebug);
      final before = fixture.io.read(_handoffFile);
      expect(
        () => fixture.store.apply(before, HandoffEvent.suggestResumed),
        throwsA(isA<InvalidHandoffTransitionException>()),
      );
      expect(fixture.io.read(_handoffFile), before);
    });

    test('rewrite writes content that keeps the status', () {
      final fixture = _store(HandoffStatus.readyForDebug);
      fixture.store.rewrite('${fixture.io.read(_handoffFile)}\nnote\n');
      expect(fixture.io.read(_handoffFile), endsWith('note\n'));
    });

    test('rewrite refuses content that changes the status', () {
      final fixture = _store(HandoffStatus.readyForDebug);
      final before = fixture.io.read(_handoffFile);
      expect(
        () => fixture.store
            .rewrite(withHandoffStatus(before, HandoffStatus.debugComplete)),
        throwsStateError,
      );
      expect(fixture.io.read(_handoffFile), before);
    });

    test('replace writes the content and records the move', () {
      final fixture = _store(HandoffStatus.debugComplete);
      fixture.store.replace(
        blankHandoff,
        from: HandoffStatus.debugComplete,
        event: HandoffEvent.tornDown,
      );
      expect(fixture.io.read(_handoffFile), blankHandoff);
      expect(
        fixture.io.read('$_workspace/logs/transitions.jsonl'),
        contains(HandoffEvent.tornDown.name),
      );
    });

    test('replace of a move the table lacks still writes, and logs it rejected',
        () {
      final fixture = _store(HandoffStatus.suggestInvestigating);
      fixture.store.replace(
        blankHandoff,
        from: HandoffStatus.suggestInvestigating,
        event: HandoffEvent.tornDown,
      );
      expect(fixture.io.read(_handoffFile), blankHandoff);
      expect(
        fixture.io.read('$_workspace/logs/transitions.jsonl'),
        contains('"rejected":true'),
      );
    });

    test('apply publishes the move to observers', () {
      fakeAsync((async) {
        final fixture = _store(HandoffStatus.readyForDebug);
        final seen = <HandoffEvent>[];
        fixture.store.bus.transitions.listen((move) => seen.add(move.event));
        fixture.store
            .apply(fixture.io.read(_handoffFile), HandoffEvent.debugStarted);
        expect(seen, isEmpty);
        async.flushMicrotasks();
        expect(seen, [HandoffEvent.debugStarted]);
      });
    });

    test('an event a reaction returns is applied by the store, after the move',
        () async {
      final fixture = _store(HandoffStatus.debugInProgress);
      fixture.store.react(
        HandoffListenerKind.teardownWhenConverged,
        (move) async => HandoffEvent.tornDown,
      );
      fixture.store
          .apply(fixture.io.read(_handoffFile), HandoffEvent.fixApplied);
      await fixture.store.drain();
      // A blank handoff is the status noHandoff, which is never written itself.
      expect(fixture.io.read(_handoffFile), blankHandoff);
      expect(
        SessionState.parse(fixture.io.read(_handoffFile)).effectiveStatus,
        HandoffStatus.noHandoff,
      );
      final events = RegExp(r'"event":"(\w+)"')
          .allMatches(fixture.io.read('$_workspace/logs/transitions.jsonl'))
          .map((match) => match.group(1))
          .toList();
      expect(events, [
        HandoffEvent.fixApplied.name,
        HandoffEvent.tornDown.name,
      ]);
    });

    test('a reaction that throws is logged under its failure type', () async {
      final fixture = _store(HandoffStatus.debugInProgress);
      fixture.store.react(
        HandoffListenerKind.teardownWhenConverged,
        (move) async => throw StateError('boom'),
      );
      fixture.store
          .apply(fixture.io.read(_handoffFile), HandoffEvent.fixApplied);
      await fixture.store.drain();
      expect(
        fixture.io.read('$_workspace/logs/errors.jsonl'),
        contains(FailureType.handoffListenerFailed.name),
      );
      expect(readHandoffStatus(fixture.io.read(_handoffFile)),
          HandoffStatus.debugComplete);
    });

    test('a reaction runs only for the moves listenersFor names its kind for',
        () async {
      final fixture = _store(HandoffStatus.readyForDebug);
      var ran = 0;
      fixture.store.react(HandoffListenerKind.teardownWhenConverged, (move) async {
        ran++;
        return null;
      });
      fixture.store
          .apply(fixture.io.read(_handoffFile), HandoffEvent.debugStarted);
      await fixture.store.drain();
      expect(ran, 0);
      fixture.store
          .apply(fixture.io.read(_handoffFile), HandoffEvent.fixApplied);
      await fixture.store.drain();
      expect(ran, 1);
    });

    test('an event outside what its kind may emit is refused and reported',
        () async {
      final fixture = _store(HandoffStatus.debugInProgress);
      fixture.store.react(
        HandoffListenerKind.teardownWhenConverged,
        (move) async => HandoffEvent.killed,
      );
      fixture.store
          .apply(fixture.io.read(_handoffFile), HandoffEvent.fixApplied);
      await fixture.store.drain();
      expect(
        fixture.io.read('$_workspace/logs/errors.jsonl'),
        contains(FailureType.handoffListenerFailed.name),
      );
      expect(readHandoffStatus(fixture.io.read(_handoffFile)),
          HandoffStatus.debugComplete);
      expect(fixture.io.read('$_workspace/logs/transitions.jsonl'),
          isNot(contains(HandoffEvent.killed.name)));
    });

    test('the record kind cannot be reacted to, it is the inline record', () {
      final fixture = _store(HandoffStatus.readyForDebug);
      expect(
        () => fixture.store.react(
          HandoffListenerKind.recordTransition,
          (move) async => null,
        ),
        throwsArgumentError,
      );
    });

    test('replace of a legal move records it once', () {
      final fixture = _store(HandoffStatus.debugComplete);
      fixture.store.replace(
        blankHandoff,
        from: HandoffStatus.debugComplete,
        event: HandoffEvent.tornDown,
      );
      final lines = fixture.io
          .read('$_workspace/logs/transitions.jsonl')
          .trim()
          .split('\n');
      expect(lines, hasLength(1));
    });

    test('writeBlank writes the blank handoff', () {
      final io = MemoryFileIO();
      HandoffStore.writeBlank(io, _handoffFile);
      expect(io.read(_handoffFile), blankHandoff);
    });
  });

  group('who writes the handoff', () {
    /// Files that write the handoff themselves, each with its reason. The
    /// store is the one writer; an entry here is a known break of that, kept
    /// until a move that names it exists.
    const ledger = <String, String>{
      'lib/commands/archives.dart': 'resume restores an archived snapshot over '
          'the live handoff; no HandoffEvent names it, so the write is not a '
          'recorded move (owner decision: which event, if any)',
    };

    /// The names a source gives the handoff path: the two the commands use and
    /// every variable assigned from them or from `handoffPathFor(`.
    Set<String> pathNames(String source) => {
          'handoffFile',
          'handoffPath',
          for (final match in RegExp(
            r'(?:final|var|String)\s+(\w+)\s*=\s*(?:handoffPathFor\(|handoffFile\b|handoffPath\b)',
          ).allMatches(source))
            match.group(1)!,
        };

    /// Whether [source] writes the handoff: a `.write(` of it, or a `File` of
    /// it written, opened for writing, copied over or renamed over.
    bool writesHandoff(String source) {
      final names = pathNames(source).join('|');
      final path = '(?:$names|handoffPathFor\\()';
      return [
        RegExp('\\.write\\(\\s*$path'),
        RegExp('File\\(\\s*$path[^;]*?\\)\\s*\\.\\s*'
            '(?:writeAs\\w+|openWrite|copy\\w*|rename\\w*)'),
        RegExp('\\.(?:copy|copySync|rename|renameSync)\\(\\s*$path'),
      ].any((pattern) => pattern.hasMatch(source));
    }

    List<String> writers(Map<String, String> sources) => [
          for (final entry in sources.entries)
            if (entry.key != 'lib/session/handoff_store.dart' &&
                writesHandoff(entry.value))
              entry.key,
        ]..sort();

    /// Each shape a write of the handoff takes, and each look-alike that is
    /// not one: the guard is only worth what it finds in these.
    const shapes = <({String name, String source, bool writes})>[
      (name: 'write of handoffFile', source: 'io.write(handoffFile, text);', writes: true),
      (name: 'write of handoffPath', source: 'io.write(handoffPath, text);', writes: true),
      (name: 'write of handoffPathFor', source: 'io.write(handoffPathFor(w), text);', writes: true),
      (
        name: 'write through a final alias',
        source: 'final dest = handoffPathFor(ws);\nfileIO.write(dest, x);',
        writes: true,
      ),
      (
        name: 'write through a typed alias of handoffFile',
        source: 'String target = handoffFile;\nio.write(target, x);',
        writes: true,
      ),
      (
        name: 'File of the path written',
        source: 'File(handoffFile).writeAsStringSync(x);',
        writes: true,
      ),
      (
        name: 'File of an alias opened for writing',
        source: 'final dest = handoffPathFor(ws);\nFile(dest).openWrite();',
        writes: true,
      ),
      (
        name: 'a file copied over the handoff',
        source: 'final dest = handoffPathFor(ws);\nFile(src).copySync(dest);',
        writes: true,
      ),
      (
        name: 'a file renamed over the handoff',
        source: 'File(tmp).renameSync(handoffPath);',
        writes: true,
      ),
      (
        name: 'a read of an alias is not a write',
        source: 'final dest = handoffPathFor(ws);\nfinal c = io.read(dest);',
        writes: false,
      ),
      (
        name: 'a write of another path beside an alias is not a write',
        source: 'final dest = handoffPathFor(ws);\nio.write(checkpoint, x);',
        writes: false,
      ),
      (
        name: 'a write to a name that merely contains handoff',
        source: 'io.write(handoffNotes, x);',
        writes: false,
      ),
    ];

    for (final shape in shapes) {
      test('${shape.name} is ${shape.writes ? 'found' : 'not found'}', () {
        expect(writers({'lib/a.dart': shape.source}),
            shape.writes ? ['lib/a.dart'] : isEmpty);
      });
    }

    test('the store itself is not counted', () {
      expect(
        writers({'lib/session/handoff_store.dart': 'io.write(handoffFile, x);'}),
        isEmpty,
      );
    });

    final sources = {
      for (final file in Directory('lib')
          .listSync(recursive: true)
          .whereType<File>()
          .where((file) => file.path.endsWith('.dart')))
        file.path: file.readAsStringSync(),
    };

    test('only the store writes handoff.md, and the ledger says why not', () {
      expect(writers(sources).toSet().difference(ledger.keys.toSet()), isEmpty);
    });

    test('every file the ledger names still writes it, and says why', () {
      expect(writers(sources).toSet().containsAll(ledger.keys), isTrue);
      expect(ledger.values.every((reason) => reason.trim().isNotEmpty), isTrue);
    });
  });
}
