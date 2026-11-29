// real_runners_test.dart — every runner is real, and records what is tracked.
//
// The logs are only evidence when something real writes them. Three claims, none
// read from the code under test:
//   1. every writer of the logger is named here with the log it feeds, and the
//      code that calls it outside the logger is named too (a new writer, or a
//      call site that moved, fails until this table says so);
//   2. every log has a writer, or is named as one without;
//   3. the gate runner starts a real shell: exit code, output and time come from
//      a real process, not a mock.

import 'dart:io';

import 'package:claudart/io/gate_runner.dart';
import 'package:claudart/io/process_runner.dart';
import 'package:claudart/logging/log_file.dart';
import 'package:test/test.dart';

/// A logger writer, the log it feeds, and a line of real code that calls it.
const _writers = <({String writer, LogFile log, String callerFile, String call})>[
  (
    writer: 'logInteraction',
    log: LogFile.interactions,
    callerFile: 'lib/commands/support/interaction_boundary.dart',
    call: 'logger.logInteraction(',
  ),
  (
    writer: 'logTransition',
    log: LogFile.transitions,
    callerFile: 'lib/session/handoff_store.dart',
    call: 'logger.logTransition(',
  ),
  (
    writer: 'logHandoffMove',
    log: LogFile.transitions,
    callerFile: 'lib/session/handoff_store.dart',
    call: 'logger.logHandoffMove(',
  ),
  (
    writer: 'logListenerFailure',
    log: LogFile.errors,
    callerFile: 'lib/session/handoff_store.dart',
    call: 'logger.logListenerFailure(',
  ),
  (
    writer: 'logError',
    log: LogFile.errors,
    callerFile: 'lib/commands/support/failure_boundary.dart',
    call: 'logger.logError(',
  ),
  (
    writer: 'logPipelineEvent',
    log: LogFile.steps,
    callerFile: 'lib/logging/logger.dart',
    call: 'logPipelineEvent(command: command, event: event)',
  ),
  (
    writer: 'logStepModels',
    log: LogFile.models,
    callerFile: 'lib/logging/logger.dart',
    call: 'logStepModels(command: command, event: event)',
  ),
  (
    writer: 'logGate',
    log: LogFile.gates,
    callerFile: 'lib/commands/debug.dart',
    call: 'logger.logGate(',
  ),
  (
    writer: 'logProofFault',
    log: LogFile.proofs,
    callerFile: 'tool/proof_audit/runner.dart',
    call: 'logger.logProofFault(',
  ),
];

/// Logs the logger has no writer for, the file that writes each instead.
const _logsWrittenElsewhere = <LogFile, String>{
  LogFile.planner: 'lib/logging/planner_log.dart',
};

void main() {
  final loggerSource = File('lib/logging/logger.dart').readAsStringSync();
  final declared = {
    for (final match
        in RegExp(r'^  void (log[A-Za-z]+)\(', multiLine: true)
            .allMatches(loggerSource))
      match.group(1)!,
  };

  test('every writer of the logger is named in the table, and no other', () {
    expect({for (final w in _writers) w.writer}, declared);
  });

  group('each writer is called by real code', () {
    for (final w in _writers) {
      test('${w.writer} is called in ${w.callerFile}', () {
        expect(File(w.callerFile).readAsStringSync(), contains(w.call));
      });
    }
  });

  test('every log has a writer, or is named as written elsewhere', () {
    expect(
      {for (final w in _writers) w.log}.union(_logsWrittenElsewhere.keys.toSet()),
      LogFile.values.toSet(),
    );
  });

  group('a log written elsewhere is written by real code', () {
    for (final MapEntry(key: log, value: file) in _logsWrittenElsewhere.entries) {
      test('${log.name} is written in $file', () {
        expect(File(file).readAsStringSync(), contains('LogFile.${log.name}'));
      });
    }
  });

  group('the gate runner starts a real shell', () {
    late Directory directory;
    setUp(() => directory = Directory.systemTemp.createTempSync('real_gate_'));
    tearDown(() => directory.deleteSync(recursive: true));

    test('a passing command: exit 0, its output kept, a measured time', () async {
      final result = await runGate(
        const RealProcessRunner(),
        'echo tracked; sleep 0.2',
        directory.path,
      );
      expect(result.passed, isTrue);
      expect(result.outputTail, 'tracked');
      expect(result.durationMs, greaterThanOrEqualTo(200));
    });

    test('a failing command: its own exit code and what it wrote to stderr',
        () async {
      final result = await runGate(
        const RealProcessRunner(),
        'echo broke >&2; exit 3',
        directory.path,
      );
      expect(result.exitCode, 3);
      expect(result.outputTail, 'broke');
    });

    test('runs in the directory it is given', () async {
      final result = await runGate(
        const RealProcessRunner(),
        'pwd -P',
        directory.path,
      );
      expect(result.outputTail, directory.resolveSymbolicLinksSync());
    });
  });
}
