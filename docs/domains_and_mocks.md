# Domains, and how the code runs against its mocks

Two ideas that work together. Written 2026-11-29 from the owner's design; what is built
is marked, the rest is the plan.

## 1. A session names the domain of the app it works in

A handoff already says what (Bug, Scope, Constraints) and `AgentCategory` says the kind
of work. It does not say **where in the app** the session lives. With a typed domain,
the session's impact set is computed from the enums, not guessed:

```
domain  ->  files it owns
        ->  enum families those files declare            (ownership scan)
        ->  matrices and fault providers that guard them  (matrix audit)
        ->  tests that reach it, and tests that iterate its families
        ->  tools to call next (impact, line proof, topology, dependents verify)
        ->  template calls for setting up the session, with the above filled in
```

The lookup is one matrix, `AppDomain` x question, each cell a typed answer. A new domain
or question fails to compile until someone decides its cell. Text that names no domain
raises `UnknownVariantException` (`lib/errors/unknown_variant_exception.dart`, built).

Domains start from the layout of `lib/` (about twenty: `commands`, `session`,
`logging`, `pipeline`, `templates`, `workspace`, ...); the enum names and groups them.
A domain with no mirrored test is reported as a gap: `assets`, `config`, `project`
have none today.

| Step | Proof before the next | State |
|---|---|---|
| `AppDomain` from the layout, with its files and enum families | every `lib` file is in exactly one domain | not built |
| domain -> tests (mirrored, and iterating the domain's families) | every domain has one, or is a named gap | not built |
| domain -> tools (cells above) | every cell is answered, none by a default arm | not built |
| handoff `## Domain` section, checked against the files in play | stated domain and files converge, or preflight reports the gap | not built |

## 2. How the code runs: real, or a stand-in

Every test that does not use the real thing makes a claim about the stand-in. The claim
is only as good as the stand-in's likeness to the real seam. So each seam is listed with
what the code really uses, what tests use instead, and what pins the two together.

| Seam | Real | Stand-in | Pinned by | State |
|---|---|---|---|---|
| Files | `RealFileIO` | `MemoryFileIO` | `test/io/file_io_parity_test.dart :: MemoryFileIO answers as RealFileIO does` | parity proven: 22 scenarios run on both |
| Files (counted) | `RealFileIO` | `CountingFileIO` (a `MemoryFileIO`) | `test/io/file_io_parity_test.dart :: MemoryFileIO answers as RealFileIO does` | inherits the parity above; the counting itself is `test/helpers/test_trace_test.dart` |
| Files (stubbed per call) | `RealFileIO` | `MockFileIO` (mocktail) | — | not pinned: each test states what it returns |
| Processes | `RealProcessRunner` | `MockProcessRunner` (mocktail) | `test/process_runner_test.dart :: RealProcessRunner` | the real one is run for real; the stub is stated per test and not pinned |
| The gate command | `runGate` over `RealProcessRunner` | the mock runner | `test/conformance/real_runners_test.dart :: the gate runner starts a real shell` | real shell proven |
| The `claude` step | `defaultClaudeRunner` | `ScriptedClaudeRunner` | `test/helpers/scripted_claude_runner_test.dart :: ScriptedClaudeRunner` | the stand-in's own behavior proven |
| The `claude` step (stub binary) | `defaultClaudeRunner` | a stub `claude` script | `test/pipeline/default_claude_runner_timeout_test.dart :: a step that finishes` | the real runner is run against a real process |
| Logs | the logger writing files | `MemoryFileIO` under it | `test/conformance/real_runners_test.dart :: each writer is called by real code` | every writer has a real call site |

## 3. What the parity proof found (2026-11-29)

`MemoryFileIO` backs most of the suite and was never compared with `RealFileIO`. Running
twenty-two scenarios on both found two differences, now fixed in the stand-in:

1. **A nested directory made** (`createDir('a/b')`) did not make `a`; the real one does.
2. **Deleting the only file** of a directory made the directory vanish; the real one
   leaves it.

A test written on the old stand-in could have passed for code that fails on a real
disk (asking whether a directory exists after its last file is deleted). The whole suite
(5390 tests) passes on the corrected stand-in, so no existing test depended on either
difference. Four seeded breaks of the stand-in (listing nested files, a name prefix
taken for a directory, ignoring the extension, a missing file reading as text) were each
caught.

**Not modeled, stated so it is not assumed:** reading or writing *through* a link
(`MemoryFileIO` records that a link exists, not where it points; no code in `lib/` reads
through one, so this is not exercised), file locking between processes (the real lock
is proven in `test/file_io_test.dart`), and permission errors.

## 4. Next

- Per domain, a generated table of how its tests run (stand-in only, or reaching a real
  seam), so a domain whose tests only ever use stand-ins is visible.
- A mocktail stub (`MockFileIO`, `MockProcessRunner`) is a claim stated in each test;
  count them per domain and flag those standing in for behavior `MemoryFileIO` can show.
- Build section 1, in the order of its table.
