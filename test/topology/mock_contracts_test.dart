// mock_contracts_test.dart — docs/domains_and_mocks.md says what pins each
// stand-in to the real seam; what it cites must exist, and every stand-in in
// test/helpers must be in it.

import 'dart:io';

import 'package:dartrix/dartrix.dart';
import 'package:test/test.dart';

const _docPath = 'docs/domains_and_mocks.md';

/// Stand-ins the helpers declare, found by the class that implements or extends a
/// real seam or a mock of it.
final _standIn = RegExp(
  r'^class (\w+) (?:extends (?:Mock|MemoryFileIO)|implements (?:FileIO|ProcessRunner))',
  multiLine: true,
);

/// The scripted runner is a class with no interface to implement; it is named.
const _alsoStandIns = {'ScriptedClaudeRunner'};

void main() {
  final doc = File(_docPath).readAsStringSync();
  final citations = [
    for (final match in RegExp(r'`([^`\n]+ :: [^`\n]+)`').allMatches(doc))
      match.group(1)!,
  ];

  test('the document cites at least one proof', () {
    expect(citations, isNotEmpty);
  });

  group('each citation exists', () {
    for (final citation in citations) {
      test(citation, () {
        final at = citation.indexOf(citationSeparator);
        final path = citation.substring(0, at);
        final text = citation.substring(at + citationSeparator.length);
        expect(File(path).existsSync(), isTrue, reason: '$path is not there');
        expect(File(path).readAsStringSync(), contains(text));
      });
    }
  });

  test('every stand-in the helpers declare is in the document', () {
    final declared = {
      for (final file in Directory('test/helpers')
          .listSync()
          .whereType<File>()
          .where((f) => f.path.endsWith('.dart') && !f.path.endsWith('_test.dart')))
        for (final match in _standIn.allMatches(file.readAsStringSync()))
          match.group(1)!,
      ..._alsoStandIns,
    };
    expect(declared, isNotEmpty);
    for (final name in declared) {
      expect(doc, contains('`$name`'), reason: '$name is not in $_docPath');
    }
  });
}
