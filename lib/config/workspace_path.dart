// workspace_path.dart — where claudart's files live, as objects with their
// dependencies.
//
// A path is an anchor (a directory the code is told about once) plus segments
// below it. The anchors and what each depends on are enums, so what a file needs
// before it can be found (HOME, the workspaces root, a project's workspace, the
// project's own root) is a fact the code and the tests read, not text in a path.

import 'package:path/path.dart' as p;

import 'environment.dart';

/// The directory names below a workspace, each spelled once.
const String archivesDirName = 'archive';
const String knowledgeDirName = 'knowledge';
const String _genericDirName = 'generic';
const String _projectsDirName = 'projects';
const String _logsDirName = 'logs';
const String _experimentsDirName = 'experiments';

/// Where an anchor's value comes from.
enum AnchorSource {
  /// An environment variable of the process, read once (`environment.dart`).
  environment,

  /// The registry entry of the linked project.
  registry,

  /// The git root of the directory a command runs in.
  git,
}

/// A directory the code is given, not built: everything else is below one.
enum WorkspaceAnchor {
  /// The owner's home directory: `HOME`, read once.
  home(
    source: AnchorSource.environment,
    dependsOn: null,
    environmentVariable: homeEnvVar,
  ),

  /// The directory that holds every project's workspace: `CLAUDART_WORKSPACE`,
  /// or `.claudart` under [home].
  workspacesRoot(
    source: AnchorSource.environment,
    dependsOn: home,
    environmentVariable: claudartWorkspaceEnvVar,
  ),

  /// One project's workspace, found in the registry under [workspacesRoot].
  workspace(
    source: AnchorSource.registry,
    dependsOn: workspacesRoot,
    environmentVariable: null,
  ),

  /// The linked project's own root.
  projectRoot(
    source: AnchorSource.git,
    dependsOn: null,
    environmentVariable: null,
  );

  const WorkspaceAnchor({
    required this.source,
    required this.dependsOn,
    required this.environmentVariable,
  });

  /// The variable it is read from, for an anchor whose source is the
  /// environment; null for any other.
  final String? environmentVariable;

  /// Where its value comes from.
  final AnchorSource source;

  /// The anchor that has to be known before this one, or null when it stands
  /// alone.
  final WorkspaceAnchor? dependsOn;

  /// Every anchor this one needs, nearest first.
  List<WorkspaceAnchor> get needs {
    final parent = dependsOn;
    return parent == null ? const [] : [parent, ...parent.needs];
  }
}

/// A directory below an anchor.
enum WorkspacePath {
  /// Archived handoffs and their index.
  archive(anchor: WorkspaceAnchor.workspace, segments: [archivesDirName]),

  /// Knowledge the sessions read.
  knowledge(anchor: WorkspaceAnchor.workspace, segments: [knowledgeDirName]),

  /// Knowledge that applies to every project.
  knowledgeGeneric(
    anchor: WorkspaceAnchor.workspace,
    segments: [knowledgeDirName, _genericDirName],
  ),

  /// Knowledge about one project.
  knowledgeProjects(
    anchor: WorkspaceAnchor.workspace,
    segments: [knowledgeDirName, _projectsDirName],
  ),

  /// The workspace's logs.
  logs(anchor: WorkspaceAnchor.workspace, segments: [_logsDirName]),

  /// Archived reasoning sessions.
  experiments(anchor: WorkspaceAnchor.workspace, segments: [_experimentsDirName]);

  const WorkspacePath({required this.anchor, required this.segments});

  /// The anchor it sits below.
  final WorkspaceAnchor anchor;

  /// The directories between the anchor and it.
  final List<String> segments;

  /// Where it is when [anchor] is [anchorPath].
  String under(String anchorPath) => p.joinAll([anchorPath, ...segments]);
}
