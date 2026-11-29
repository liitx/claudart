// paths_test.dart — one test() per IdeIntegration variant, per dartrix's
// testing paradigm: a loop here would collapse every variant's pass/fail
// into one result and hide failures after the first.

import 'package:claudart/errors/claudart_exception.dart';
import 'package:claudart/errors/failure_type.dart';
import 'package:claudart/config/paths.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

void main() {
  group('workspacesRootFor', () {
    const home = '/home/owner';

    test('an explicit CLAUDART_WORKSPACE is used as it is', () {
      expect(
        workspacesRootFor({claudartWorkspaceEnvVar: '/work/space'}),
        '/work/space',
      );
    });

    test('a leading ~/ is expanded with HOME', () {
      expect(
        workspacesRootFor({
          claudartWorkspaceEnvVar: '~/claude',
          homeEnvVar: home,
        }),
        '$home/claude',
      );
    });

    test('with no override the root is .claudart under HOME', () {
      expect(workspacesRootFor({homeEnvVar: home}), '$home/.claudart');
    });

    test('an empty CLAUDART_WORKSPACE counts as unset', () {
      expect(
        workspacesRootFor({claudartWorkspaceEnvVar: '', homeEnvVar: home}),
        '$home/.claudart',
      );
    });

    test('an explicit absolute root needs no HOME at all', () {
      expect(
        () => workspacesRootFor({claudartWorkspaceEnvVar: '/work/space'}),
        returnsNormally,
      );
    });

    test('no override and no HOME is a typed failure, not a null error', () {
      expect(
        () => workspacesRootFor({}),
        throwsA(
          isA<ClaudartException>().having(
            (e) => e.failureType,
            'failureType',
            FailureType.homeDirectoryUnset,
          ),
        ),
      );
    });

    test('a ~/ override with no HOME is the same typed failure', () {
      expect(
        () => workspacesRootFor({claudartWorkspaceEnvVar: '~/claude'}),
        throwsA(isA<ClaudartException>()),
      );
    });
  });

  group('IdeIntegration', () {
    test('claudeCode uses .claude', () {
      expect(IdeIntegration.claudeCode.dirName, '.claude');
    });

    test('cursor uses .cursor', () {
      expect(IdeIntegration.cursor.dirName, '.cursor');
    });
  });

  group('claudeCommandsDirFor', () {
    test('joins the workspace with IdeIntegration.claudeCode and commands', () {
      expect(
        claudeCommandsDirFor('/ws/proj'),
        p.join('/ws/proj', IdeIntegration.claudeCode.dirName, 'commands'),
      );
    });
  });

  group('registryPath', () {
    test('joins workspacesRoot with registryFileName', () {
      expect(registryPath, p.join(workspacesRoot, registryFileName));
    });
  });

  group('configPathFor', () {
    test('joins the workspace with configFileName', () {
      expect(configPathFor('/ws/proj'), p.join('/ws/proj', configFileName));
    });
  });

  group('claudeMdPathFor', () {
    test('joins the project root with claudeMdFileName', () {
      expect(claudeMdPathFor('/proj'), p.join('/proj', claudeMdFileName));
    });
  });

  // The names are a contract with every reader of a workspace (zedup reads
  // them), so they are written out here, not read from the enum.
  group('$WorkspaceFile', () {
    const onDisk = <WorkspaceFile, String>{
      WorkspaceFile.handoff: 'handoff.md',
      WorkspaceFile.skills: 'skills.md',
      WorkspaceFile.archiveIndex: 'index.json',
      WorkspaceFile.flowCheckpoint: 'flow_checkpoint.json',
      WorkspaceFile.pendingConfirmation: 'pending_confirmation.json',
      WorkspaceFile.registry: 'registry.json',
      WorkspaceFile.config: 'config.json',
      WorkspaceFile.workspaceConfig: 'workspace.json',
      WorkspaceFile.tokenMap: 'token_map.json',
    };

    /// The function of paths.dart that builds each file's path, where there is one.
    final builders = <WorkspaceFile, String Function(String)>{
      WorkspaceFile.handoff: handoffPathFor,
      WorkspaceFile.skills: skillsPathFor,
      WorkspaceFile.pendingConfirmation: pendingConfirmationPathFor,
      WorkspaceFile.config: configPathFor,
      WorkspaceFile.workspaceConfig: workspaceConfigPathFor,
      WorkspaceFile.tokenMap: tokenMapPathFor,
    };

    test('every variant has its on-disk name written out here', () {
      expect(onDisk.keys.toSet(), WorkspaceFile.values.toSet());
    });

    for (final file in WorkspaceFile.values) {
      test('${file.name} is ${onDisk[file]} and is found inside a directory', () {
        expect(file.fileName, onDisk[file]);
        expect(file.pathIn('/ws/proj'), '/ws/proj/${onDisk[file]}');
      });
    }

    for (final MapEntry(key: file, value: builder) in builders.entries) {
      test('${file.name} is built the same by its path function', () {
        expect(builder('/ws/proj'), file.pathIn('/ws/proj'));
      });
    }

    test('the registry path is the workspaces root joined with its file', () {
      expect(registryPath, WorkspaceFile.registry.pathIn(workspacesRoot));
    });
  });
}
