// file_io_parity_test.dart — the in-memory file system is only as good as its
// likeness to the real one.
//
// Most of the suite runs on MemoryFileIO, so every claim those tests make about
// how code treats files is a claim about MemoryFileIO unless something shows it
// answers as RealFileIO does. Each scenario below is run against both, in a
// fresh root, and what it observes must be the same. A scenario that differs is
// a place where a test can pass on the stand-in and the code fail for real.
//
// Scenarios are written from what the FileIO interface says (lib/io/file_io.dart),
// not from what MemoryFileIO does.

import 'dart:io';

import 'package:claudart/io/file_io.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

import '../helpers/mocks.dart';

/// One thing done to a file system, and what is seen afterwards. [observe]
/// returns paths relative to [root] so the two roots compare.
typedef Scenario = ({
  String name,
  Object? Function(FileIO io, String root) observe,
});

String _at(String root, String relative) => '$root/$relative';

/// Paths seen, made relative to [root] and put in order.
List<String> _relative(String root, Iterable<String> paths) =>
    [for (final path in paths) p.relative(path, from: root)]..sort();

final _scenarios = <Scenario>[
  (
    name: 'a file written reads back',
    observe: (io, root) {
      io.write(_at(root, 'f.txt'), 'one');
      return io.read(_at(root, 'f.txt'));
    },
  ),
  (
    name: 'a file never written reads as empty text',
    observe: (io, root) => io.read(_at(root, 'none.txt')),
  ),
  (
    name: 'a second write replaces the first',
    observe: (io, root) {
      io.write(_at(root, 'f.txt'), 'one');
      io.write(_at(root, 'f.txt'), 'two');
      return io.read(_at(root, 'f.txt'));
    },
  ),
  (
    name: 'append creates the file and then adds to it',
    observe: (io, root) {
      io.append(_at(root, 'f.txt'), 'a');
      io.append(_at(root, 'f.txt'), 'b');
      return io.read(_at(root, 'f.txt'));
    },
  ),
  (
    name: 'a written file exists, and is not a directory',
    observe: (io, root) {
      io.write(_at(root, 'f.txt'), 'x');
      return [io.fileExists(_at(root, 'f.txt')), io.dirExists(_at(root, 'f.txt'))];
    },
  ),
  (
    name: 'a path never written does not exist as a file or a directory',
    observe: (io, root) =>
        [io.fileExists(_at(root, 'n')), io.dirExists(_at(root, 'n'))],
  ),
  (
    name: 'a directory is not a file',
    observe: (io, root) {
      io.createDir(_at(root, 'd'));
      return [io.fileExists(_at(root, 'd')), io.dirExists(_at(root, 'd'))];
    },
  ),
  (
    name: 'writing a nested file makes every directory above it',
    observe: (io, root) {
      io.write(_at(root, 'a/b/f.txt'), 'x');
      return [io.dirExists(_at(root, 'a')), io.dirExists(_at(root, 'a/b'))];
    },
  ),
  (
    name: 'creating a nested directory makes every directory above it',
    observe: (io, root) {
      io.createDir(_at(root, 'a/b'));
      return [io.dirExists(_at(root, 'a')), io.dirExists(_at(root, 'a/b'))];
    },
  ),
  (
    name: 'deleting the only file leaves its directory',
    observe: (io, root) {
      io.write(_at(root, 'a/f.txt'), 'x');
      io.delete(_at(root, 'a/f.txt'));
      return [io.fileExists(_at(root, 'a/f.txt')), io.dirExists(_at(root, 'a'))];
    },
  ),
  (
    name: 'deleting a file that is not there does nothing',
    observe: (io, root) {
      io.delete(_at(root, 'none.txt'));
      return io.fileExists(_at(root, 'none.txt'));
    },
  ),
  (
    name: 'listing a directory gives its files, not its subdirectories or their files',
    observe: (io, root) {
      io.write(_at(root, 'd/a.md'), '1');
      io.write(_at(root, 'd/b.txt'), '2');
      io.write(_at(root, 'd/sub/c.md'), '3');
      return _relative(root, io.listFiles(_at(root, 'd')));
    },
  ),
  (
    name: 'listing with an extension keeps only files that end with it',
    observe: (io, root) {
      io.write(_at(root, 'd/a.md'), '1');
      io.write(_at(root, 'd/b.txt'), '2');
      return _relative(root, io.listFiles(_at(root, 'd'), extension: '.md'));
    },
  ),
  (
    name: 'listing a directory that is not there gives nothing',
    observe: (io, root) => io.listFiles(_at(root, 'none')),
  ),
  (
    name: 'listing a directory made but never written to gives nothing',
    observe: (io, root) {
      io.createDir(_at(root, 'd'));
      return io.listFiles(_at(root, 'd'));
    },
  ),
  (
    name: 'a directory whose name starts like another is not inside it',
    observe: (io, root) {
      io.write(_at(root, 'dd/a.md'), '1');
      return _relative(root, io.listFiles(_at(root, 'd')));
    },
  ),
  (
    name: 'a file whose name starts like the directory is not inside it',
    observe: (io, root) {
      io.write(_at(root, 'd.md'), '1');
      io.write(_at(root, 'd/a.md'), '2');
      return _relative(root, io.listFiles(_at(root, 'd')));
    },
  ),
  (
    name: 'the exclusive lock returns what its body returns',
    observe: (io, root) => io.withExclusiveLock(_at(root, 'f.txt'), () => 7),
  ),
  (
    name: 'a link made is a link, and a file is not',
    observe: (io, root) {
      io.write(_at(root, 'target.txt'), 'x');
      io.createLink(_at(root, 'l'), _at(root, 'target.txt'));
      return [io.linkExists(_at(root, 'l')), io.linkExists(_at(root, 'target.txt'))];
    },
  ),
  (
    name: 'a link that is deleted is gone, and its target stays',
    observe: (io, root) {
      io.write(_at(root, 'target.txt'), 'x');
      io.createLink(_at(root, 'l'), _at(root, 'target.txt'));
      io.deleteLink(_at(root, 'l'));
      return [io.linkExists(_at(root, 'l')), io.fileExists(_at(root, 'target.txt'))];
    },
  ),
  (
    name: 'deleting a link that is not there does nothing',
    observe: (io, root) {
      io.deleteLink(_at(root, 'none'));
      return io.linkExists(_at(root, 'none'));
    },
  ),
  (
    name: 'deleteLink does not delete a plain file',
    observe: (io, root) {
      io.write(_at(root, 'f.txt'), 'x');
      io.deleteLink(_at(root, 'f.txt'));
      return io.fileExists(_at(root, 'f.txt'));
    },
  ),
];

void main() {
  group('MemoryFileIO answers as RealFileIO does', () {
    for (final scenario in _scenarios) {
      test(scenario.name, () {
        final directory = Directory.systemTemp.createTempSync('file_io_parity_');
        addTearDown(() => directory.deleteSync(recursive: true));
        final real = scenario.observe(const RealFileIO(), directory.path);
        final memory = scenario.observe(MemoryFileIO(), '/memory');
        expect(memory, equals(real));
      });
    }
  });
}
