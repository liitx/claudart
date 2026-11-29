// gate_record.dart — one stage of tool/gate.sh, written to the gates log.
//
//   dart run tool/gate_record.dart <gate kind> <exit code> <duration ms>
//
// The gate's own checks (analyzer, suite, lint, line proof) are gates like the
// ones `debug` and `rotate` run, so how long each took and whether it passed is
// kept in the same log and read by the same timing view (`claudart status`).

import 'dart:io';

import 'package:claudart/commands/support/project_logger.dart';
import 'package:claudart/io/gate_runner.dart';

/// The shell script whose stage this records.
const _gateScript = 'tool/gate.sh';

void main(List<String> args) {
  final kinds = {for (final kind in GateKind.values) kind.name: kind};
  final kind = args.isEmpty ? null : kinds[args[0]];
  final exitStatus = args.length == 3 ? int.tryParse(args[1]) : null;
  final durationMs = args.length == 3 ? int.tryParse(args[2]) : null;
  if (kind == null || exitStatus == null || durationMs == null) {
    stderr.writeln('usage: gate_record.dart <${kinds.keys.join('|')}> '
        '<exit code> <duration ms>');
    exit(64);
  }
  loggerForProject().logGate(
    command: _gateScript,
    gate: kind,
    shellCommand: _gateScript,
    result: GateResult(exitCode: exitStatus, outputTail: '', durationMs: durationMs),
  );
}
