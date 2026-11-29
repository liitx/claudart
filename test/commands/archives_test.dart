import 'dart:async';

import 'package:test/test.dart';
import 'package:path/path.dart' as p;
import 'package:claudart/commands/archives.dart';
import 'package:claudart/config/paths.dart';
import 'package:claudart/registry.dart';
import 'package:claudart/session/archive_entry.dart';
import 'package:claudart/workspace/workspace_index.dart';
import '../helpers/mocks.dart';
import '../helpers/unscripted.dart';
import '../helpers/project_fixture.dart';
import 'package:claudart/commands/support/command_seams.dart';

const _projectRoot = ProjectFixture.root;
const _workspace   = ProjectFixture.workspace;

class _ExitException implements Exception {
  final int code;
  const _ExitException(this.code);
}

Never _throwExit(int code) => throw _ExitException(code);

final _entryOne = ArchiveEntry(
  id: 'e1',
  kind: ArchiveKind.archive,
  description: 'fixed the flaky test',
  branch: 'main',
  createdAt: DateTime.utc(2026, 1, 1),
  handoffFile: 'handoff_e1.md',
  skillsDelta: 'learned: prefer real filesystems',
);

final _entryTwo = ArchiveEntry(
  id: 'e2',
  kind: ArchiveKind.reminder,
  description: 'paused mid-refactor',
  branch: 'wip/refactor',
  createdAt: DateTime.utc(2026, 1, 2),
  handoffFile: 'handoff_e2.md',
);

MemoryFileIO _io({List<ArchiveEntry> entries = const [], bool withSnapshots = true}) {
  const entry = RegistryEntry(
    name: 'my-app',
    projectRoot: _projectRoot,
    workspacePath: _workspace,
    createdAt: '2026-01-01',
    lastSession: '2026-03-15',
  );
  final registry = Registry.empty().add(entry);
  final io = MemoryFileIO();
  registry.save(io: io);
  for (final e in entries) {
    appendToIndex(_workspace, e, io: io);
    if (withSnapshots) {
      io.write(
        p.join(archiveDirFor(_workspace), e.handoffFile),
        '# snapshot for ${e.id}',
      );
    }
  }
  return io;
}

/// What [body] printed, whether it finished or threw (an exit is a throw here).
Future<String> _printed(Future<void> Function() body) async {
  final output = <String>[];
  try {
    await runZoned(
      body,
      zoneSpecification: ZoneSpecification(
        print: (_, __, ___, line) => output.add(line),
      ),
    );
  } on _ExitException {
    // the exit is what the caller asked about; the output is what we read
  }
  return output.join('\n');
}

ArchiveEntry _entryDescribed(
  String id,
  String description,
  DateTime createdAt, {
  ArchiveKind kind = ArchiveKind.archive,
}) =>
    ArchiveEntry(
      id: id,
      kind: kind,
      description: description,
      branch: 'main',
      createdAt: createdAt,
      handoffFile: 'handoff_$id.md',
    );

void main() {
  group('runArchives — validation', () {
    test('exits 1 when project is not registered', () async {
      final io = MemoryFileIO();
      await expectLater(
        runArchives(seams: CommandSeams(pickFn: unscriptedPick, io: io, projectRootOverride: _projectRoot, exitFn: _throwExit)),
        throwsA(isA<_ExitException>()),
      );
    });

    test('exits 0 with no entries, saying there are none', () async {
      final io = _io();
      await expectLater(
        runArchives(seams: CommandSeams(pickFn: unscriptedPick, io: io, projectRootOverride: _projectRoot, exitFn: _throwExit)),
        throwsA(isA<_ExitException>().having((e) => e.code, 'code', equals(0))),
      );
      final printed = await _printed(() => runArchives(seams: CommandSeams(pickFn: unscriptedPick, io: io, projectRootOverride: _projectRoot, exitFn: _throwExit)));
      expect(printed, contains('No archives found for this project.'));
      expect(printed, isNot(contains('CLAUDART ARCHIVES')));
    });

    test('prints which project it resolved before doing anything', () async {
      final io = _io();
      final output = <String>[];
      await expectLater(
        runZoned(
          () => runArchives(seams: CommandSeams(pickFn: unscriptedPick, io: io, projectRootOverride: _projectRoot, exitFn: _throwExit)),
          zoneSpecification: ZoneSpecification(
            print: (_, __, ___, line) => output.add(line),
          ),
        ),
        throwsA(isA<_ExitException>()),
      );
      expect(output.join('\n'), contains('Project  : my-app'));
    });
  });

  group('runArchives — selection menu', () {
    test('lists newest-first, cancel index is entries.length', () async {
      final io = _io(entries: [_entryOne, _entryTwo]);
      List<String>? capturedLabels;
      final printed = await _printed(() => runArchives(seams: CommandSeams(io: io, projectRootOverride: _projectRoot, exitFn: _throwExit, pickFn: (items) {
            capturedLabels = items;
            return items.length - 1; // cancel
          })));
      // Newest first: e2 (Jan 2) before e1 (Jan 1).
      expect(capturedLabels![0], contains('paused mid-refactor'));
      expect(capturedLabels![1], contains('fixed the flaky test'));
      expect(capturedLabels!.last, contains('Cancel'));
      expect(printed, contains('CLAUDART ARCHIVES'));
      expect(printed, contains('Cancelled.'));
    });

    /// The menu label of one entry, as the reader sees it (colour removed).
    Future<String> labelOf(ArchiveEntry entry) async {
      final io = _io(entries: [entry]);
      late List<String> labels;
      await _printed(() => runArchives(seams: CommandSeams(io: io, projectRootOverride: _projectRoot, exitFn: _throwExit, pickFn: (items) {
            labels = items;
            return items.length - 1;
          })));
      return labels.first.replaceAll(RegExp('\x1B\\[[0-9;]*m'), '');
    }

    for (final kind in ArchiveKind.values) {
      test('a ${kind.name} entry carries its kind\'s badge, padded to the widest',
          () async {
        final widest = ArchiveKind.values
            .map((k) => archiveBadgeText(k).length)
            .reduce((a, b) => a > b ? a : b);
        final label = await labelOf(
          _entryDescribed('e5', 'x', DateTime.utc(2026, 1, 1), kind: kind),
        );
        expect(label, startsWith(archiveBadgeText(kind).padRight(widest)));
      });
    }

    // Length is a property of the limit, not of a number: one under, at and one
    // over it, each cut or not as the limit's own constants say.
    for (final MapEntry(key: name, value: length) in {
      'one under the limit': archiveDescriptionLimit - 1,
      'at the limit': archiveDescriptionLimit,
      'one over the limit': archiveDescriptionLimit + 1,
    }.entries) {
      test('a description $name is ${length > archiveDescriptionLimit ? 'cut' : 'shown whole'}',
          () async {
        final description = List.generate(length, (i) => 'abcdefghij'[i % 10]).join();
        final label = await labelOf(
          _entryDescribed('e6', description, DateTime.utc(2026, 1, 1)),
        );
        expect(
          label,
          endsWith(length > archiveDescriptionLimit
              ? '${description.substring(0, archiveDescriptionLimit)}$archiveDescriptionCut'
              : description),
        );
      });
    }
  });

  group('runArchives — resume', () {
    test('restores the archived handoff to the active handoff path', () async {
      final io = _io(entries: [_entryOne]);
      var pickCall = 0;
      final printed = await _printed(() => runArchives(seams: CommandSeams(io: io, projectRootOverride: _projectRoot, exitFn: _throwExit, pickFn: (items) {
          pickCall++;
          return 0; // select the entry, then "Resume"
        })));
      expect(pickCall, equals(2));
      expect(io.read(handoffPathFor(_workspace)), equals('# snapshot for e1'));
      expect(printed, contains('Handoff restored from'));
      expect(printed, contains('handoff_e1.md'));
      // The menu is set off from the list by one blank line (`print('')`).
      expect(printed.split('\n').where((line) => line.isEmpty), hasLength(5));
    });

    test('reports a missing snapshot file instead of writing garbage', () async {
      final io = _io(entries: [_entryOne], withSnapshots: false);
      final output = <String>[];
      await runZoned(
        () => runArchives(seams: CommandSeams(io: io, projectRootOverride: _projectRoot, exitFn: _throwExit, pickFn: (_) => 0)),
        zoneSpecification: ZoneSpecification(
          print: (_, __, ___, line) => output.add(line),
        ),
      );
      expect(io.fileExists(handoffPathFor(_workspace)), isFalse);
      expect(output.join('\n'), contains('Snapshot file not found'));
      expect(output.join('\n'), isNot(contains('Handoff restored')));
    });
  });

  group('runArchives — view', () {
    Future<String> view(MemoryFileIO io) {
      var pickCall = 0;
      return _printed(() => runArchives(seams: CommandSeams(io: io, projectRootOverride: _projectRoot, exitFn: _throwExit, pickFn: (_) {
          pickCall++;
          return pickCall == 1 ? 0 : 1; // select entry, then "View snapshot"
        })));
    }

    test('does not modify the active handoff', () async {
      final io = _io(entries: [_entryOne]);
      await view(io);
      expect(io.fileExists(handoffPathFor(_workspace)), isFalse);
    });

    test('prints the snapshot under its file name, and the skills delta only when there is one', () async {
      final withDelta = await view(_io(entries: [_entryOne]));
      expect(withDelta, contains('handoff_e1.md'));
      expect(withDelta, contains('# snapshot for e1'));
      expect(withDelta, contains('Skills delta'));
      expect(withDelta, contains('learned: prefer real filesystems'));
      // A blank line closes the view, so the prompt does not touch it.
      expect(withDelta, endsWith('\n'));

      final without = await view(_io(entries: [_entryDescribed('e3', 'no delta', DateTime.utc(2026, 1, 3))]));
      expect(without, contains('# snapshot for e3'));
      expect(without, isNot(contains('Skills delta')));
    });

    test('reports a missing snapshot file instead of printing nothing', () async {
      final printed = await view(_io(entries: [_entryOne], withSnapshots: false));
      expect(printed, contains('Snapshot file not found'));
      expect(printed, isNot(contains('Skills delta')));
    });
  });
}
