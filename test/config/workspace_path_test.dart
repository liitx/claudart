// workspace_path_test.dart — where claudart's files live, and what finding each
// one depends on.
//
// Every expectation is written out here from the layout the README and the
// workspace on disk show, not read from the enums.

import 'dart:io';

import 'package:claudart/config/environment.dart';
import 'package:claudart/config/paths.dart';
import 'package:test/test.dart';

const _anchorPath = '/anchor';

void main() {
  group('$WorkspaceAnchor', () {
    /// For each anchor: where its value comes from, the variable it is read
    /// from (environment anchors only), and what it needs known first.
    const facts = <WorkspaceAnchor,
        ({AnchorSource source, String? variable, List<WorkspaceAnchor> needs})>{
      WorkspaceAnchor.home: (
        source: AnchorSource.environment,
        variable: 'HOME',
        needs: [],
      ),
      WorkspaceAnchor.workspacesRoot: (
        source: AnchorSource.environment,
        variable: 'CLAUDART_WORKSPACE',
        needs: [WorkspaceAnchor.home],
      ),
      WorkspaceAnchor.workspace: (
        source: AnchorSource.registry,
        variable: null,
        needs: [WorkspaceAnchor.workspacesRoot, WorkspaceAnchor.home],
      ),
      WorkspaceAnchor.projectRoot: (
        source: AnchorSource.git,
        variable: null,
        needs: [],
      ),
    };

    test('every anchor has its facts written out here', () {
      expect(facts.keys.toSet(), WorkspaceAnchor.values.toSet());
    });

    for (final anchor in WorkspaceAnchor.values) {
      test('${anchor.name} comes from ${facts[anchor]!.source.name}, '
          'needs ${facts[anchor]!.needs.map((n) => n.name).join(', ')}', () {
        expect(anchor.source, facts[anchor]!.source);
        expect(anchor.environmentVariable, facts[anchor]!.variable);
        expect(anchor.needs, facts[anchor]!.needs);
        expect(anchor.needs, isNot(contains(anchor)));
      });
    }

    test('only an environment anchor names a variable', () {
      expect(
        WorkspaceAnchor.values
            .where((a) => a.environmentVariable != null)
            .map((a) => a.source)
            .toSet(),
        {AnchorSource.environment},
      );
    });

  });

  group('home is read once', () {
    test('it is the HOME of this process, or nothing when that is unset', () {
      final value = Platform.environment[homeEnvVar];
      expect(homeDirectory, value == null || value.isEmpty ? isNull : value);
    });

    test('asking again gives the same answer', () {
      expect(identical(homeDirectory, homeDirectory), isTrue);
    });
  });

  group('$WorkspacePath', () {
    const below = <WorkspacePath, String>{
      WorkspacePath.archive: '$_anchorPath/archive',
      WorkspacePath.knowledge: '$_anchorPath/knowledge',
      WorkspacePath.knowledgeGeneric: '$_anchorPath/knowledge/generic',
      WorkspacePath.knowledgeProjects: '$_anchorPath/knowledge/projects',
      WorkspacePath.logs: '$_anchorPath/logs',
      WorkspacePath.experiments: '$_anchorPath/experiments',
    };

    test('every directory has its place written out here', () {
      expect(below.keys.toSet(), WorkspacePath.values.toSet());
    });

    for (final path in WorkspacePath.values) {
      test('${path.name} is ${below[path]} under an anchor', () {
        expect(path.under(_anchorPath), below[path]);
      });
    }

    test('every directory sits below the workspace', () {
      expect(
        WorkspacePath.values.map((path) => path.anchor).toSet(),
        {WorkspaceAnchor.workspace},
      );
    });

    // The function of paths.dart that has always built each.
    final builders = <WorkspacePath, String Function(String)>{
      WorkspacePath.archive: archiveDirFor,
      WorkspacePath.knowledge: knowledgeDirFor,
      WorkspacePath.knowledgeGeneric: genericKnowledgeDirFor,
      WorkspacePath.knowledgeProjects: projectsKnowledgeDirFor,
      WorkspacePath.logs: logsDirFor,
      WorkspacePath.experiments: experimentsDirFor,
    };

    test('every directory is built by one function of paths.dart', () {
      expect(builders.keys.toSet(), WorkspacePath.values.toSet());
    });

    for (final MapEntry(key: path, value: builder) in builders.entries) {
      test('${path.name} is built the same by its function', () {
        expect(builder(_anchorPath), path.under(_anchorPath));
      });
    }
  });

  group('$WorkspaceFile', () {
    /// Each file with the anchor it is found from, and where it is when that
    /// anchor is `/anchor`.
    const found = <WorkspaceFile, ({WorkspaceAnchor anchor, String path})>{
      WorkspaceFile.handoff: (
        anchor: WorkspaceAnchor.workspace,
        path: '$_anchorPath/handoff.md',
      ),
      WorkspaceFile.skills: (
        anchor: WorkspaceAnchor.workspace,
        path: '$_anchorPath/skills.md',
      ),
      WorkspaceFile.archiveIndex: (
        anchor: WorkspaceAnchor.workspace,
        path: '$_anchorPath/archive/index.json',
      ),
      WorkspaceFile.flowCheckpoint: (
        anchor: WorkspaceAnchor.workspace,
        path: '$_anchorPath/flow_checkpoint.json',
      ),
      WorkspaceFile.pendingConfirmation: (
        anchor: WorkspaceAnchor.workspace,
        path: '$_anchorPath/pending_confirmation.json',
      ),
      WorkspaceFile.registry: (
        anchor: WorkspaceAnchor.workspacesRoot,
        path: '$_anchorPath/registry.json',
      ),
      WorkspaceFile.config: (
        anchor: WorkspaceAnchor.workspace,
        path: '$_anchorPath/config.json',
      ),
      WorkspaceFile.workspaceConfig: (
        anchor: WorkspaceAnchor.workspace,
        path: '$_anchorPath/workspace.json',
      ),
      WorkspaceFile.tokenMap: (
        anchor: WorkspaceAnchor.workspace,
        path: '$_anchorPath/token_map.json',
      ),
    };

    test('every file has its anchor and path written out here', () {
      expect(found.keys.toSet(), WorkspaceFile.values.toSet());
    });

    for (final file in WorkspaceFile.values) {
      test('${file.name} is found from ${found[file]!.anchor.name} at '
          '${found[file]!.path}', () {
        expect(file.anchor, found[file]!.anchor);
        expect(file.pathFrom(_anchorPath), found[file]!.path);
      });
    }

    test('only the archive index sits in a directory below its anchor', () {
      expect(
        WorkspaceFile.values.where((f) => f.directory != null),
        [WorkspaceFile.archiveIndex],
      );
      expect(WorkspaceFile.archiveIndex.directory, WorkspacePath.archive);
    });
  });
}
