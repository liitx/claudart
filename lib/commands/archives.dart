// archives.dart — `claudart archives` command
//
// Lists all archive entries for the current project workspace.
// Arrow-key navigation; actions: Resume (restore handoff) or View (print snapshot).
//
// Resume: copies the archived handoff.md back to the active handoff path,
// allowing the user to re-enter /suggest or /debug where they left off.

import 'dart:math' as math;

import 'package:path/path.dart' as p;
import '../io/file_io.dart';
import '../config/paths.dart';
import '../session/archive_entry.dart';
import '../ui/ansi.dart' as ansi;
import '../ui/menu.dart';
import '../workspace/workspace_index.dart';
import '../ui/render.dart' as render;
import 'support/command_seams.dart';
import 'support/project_resolution.dart';
import '../generated/user_text.g.dart';
import '../ui/styled_text.dart';
import '../io/process_exit.dart';
import '../io/exit_reason.dart';

Future<void> runArchives({
  CommandSeams seams = const CommandSeams(),
}) async {
  final io = seams.io;
  final exitFn = seams.exitFn;
  final pickFn = seams.pickFn;
  final fileIO = io    ?? const RealFileIO();
  final exit_  = exitFn ?? exitProcess;
  final pick_  = pickFn ?? arrowMenu;

  final project = requireProject(seams);
  final entry = project.entry;
  printProjectLine(entry);

  final workspace = entry.workspacePath;
  final entries   = loadIndex(workspace, io: fileIO);

  if (entries.isEmpty) {
    print(UserText.archivesNoArchivesFoundForThisProject.template);
    leaveFor(ExitReason.archivesNone, exit_: exit_);
  }

  // ── Display list ───────────────────────────────────────────────────────────

  print(render.header('CLAUDART ARCHIVES'));

  final labels = entries.map((e) => _formatEntry(e)).toList();
  labels.add('${ansi.dim}Cancel${ansi.reset}');

  final chosen = pick_(labels);
  if (chosen >= entries.length) {
    print(UserText.archivesCancelled.template);
    leaveFor(ExitReason.archivesCancelled, exit_: exit_);
  }

  final selected = entries[chosen];

  // ── Action menu ────────────────────────────────────────────────────────────

  print('');
  final action = pick_(['Resume (restore handoff)', 'View snapshot', 'Cancel']);

  switch (action) {
    case 0:
      if (_resume(fileIO, workspace, selected)) {
        print(UserText.archivesHandoffRestored.styled({'handoffFile': selected.handoffFile}));
      }
    case 1:
      _view(fileIO, workspace, selected);
    case _:
      print(UserText.archivesCancelled.template);
  }
}

// ── Helpers ───────────────────────────────────────────────────────────────────

/// How many characters of an entry's description the menu shows; a longer one
/// is cut to this and marked with [archiveDescriptionCut].
const int archiveDescriptionLimit = 60;

/// What marks a description that was cut.
const String archiveDescriptionCut = '…';

/// The colour a kind's badge is written in. Exhaustive: a new kind has to pick one.
String _badgeColor(ArchiveKind kind) => switch (kind) {
      ArchiveKind.reminder => ansi.yellow,
      ArchiveKind.archive => ansi.cyan,
    };

/// A kind's badge as shown to the reader, without colour.
String archiveBadgeText(ArchiveKind kind) => '[${kind.label}]';

/// The width every badge is padded to, so the columns after it line up.
final int _badgeWidth = ArchiveKind.values
    .map((kind) => archiveBadgeText(kind).length)
    .reduce(math.max);

String _formatEntry(ArchiveEntry e) {
  final text   = archiveBadgeText(e.kind);
  final badge  = '${_badgeColor(e.kind)}$text${ansi.reset}'
      '${' ' * (_badgeWidth - text.length)}';
  final date   = e.createdAt.toIso8601String().split('T').first;
  final branch = ansi.dim + e.branch + ansi.reset;
  final desc   = e.description.length > archiveDescriptionLimit
      ? '${e.description.substring(0, archiveDescriptionLimit)}$archiveDescriptionCut'
      : e.description;
  return '$badge  $date  $branch  $desc';
}

/// Restores the archived handoff snapshot to the active handoff path.
/// Returns false (and prints an error) when the snapshot file is missing —
/// callers must not report success in that case.
bool _resume(FileIO fileIO, String workspace, ArchiveEntry e) {
  final src  = p.join(archiveDirFor(workspace), e.handoffFile);
  final dest = handoffPathFor(workspace);
  if (!fileIO.fileExists(src)) {
    print(UserText.archivesSnapshotFileNotFound.styled({'src': src}));
    return false;
  }
  fileIO.write(dest, fileIO.read(src));
  return true;
}

void _view(FileIO fileIO, String workspace, ArchiveEntry e) {
  final src = p.join(archiveDirFor(workspace), e.handoffFile);
  if (!fileIO.fileExists(src)) {
    print(UserText.archivesSnapshotFileNotFound.styled({'src': src}));
    return;
  }
  print(UserText.archiveHeadingLine.styled({'handoffFile': e.handoffFile}));
  print(fileIO.read(src));
  if (e.skillsDelta != null) {
    print(UserText.archivesSkillsDelta.styled({}));
    print(e.skillsDelta);
  }
  print('');
}
