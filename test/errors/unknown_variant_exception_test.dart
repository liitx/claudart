// unknown_variant_exception_test.dart — text read as an enum never becomes a
// variant it was not.
//
// Two proofs, in order. First the family proof: each parser that returns a
// non-nullable enum is tied, in the table below, to the enum family it answers
// for, and must give every variant back for its own name and raise an
// UnknownVariantException naming that family for anything else. Second the
// topology proof: every such parser in lib/ is in the table, so a new one cannot
// land without saying which family it answers for and how it treats unknown text.

import 'dart:io';

import 'package:claudart/errors/error_type.dart';
import 'package:claudart/errors/failure_type.dart';
import 'package:claudart/errors/unknown_variant_exception.dart';
import 'package:claudart/commands/chat_shell.dart';
import 'package:claudart/session/archive_entry.dart';
import 'package:claudart/session/session_state.dart';
import 'package:test/test.dart';

/// What a parser does with text that names no variant.
enum UnknownText {
  /// It raises [UnknownVariantException].
  raises,

  /// It answers with a variant of the family that stands for "unknown".
  answersWithSentinel,
}

/// One parser, the family it answers for, and how it treats unknown text.
typedef Parser = ({
  String family,
  List<Enum> variants,
  Enum Function(String) parse,
  String Function(Enum) wire,
  String unknownText,
  UnknownText unknown,
  Enum? sentinel,
  bool Function(Enum) readableFromText,
});

bool _every(Enum _) => true;

/// A variant as the text that parses back to it: its name, for most.
String _byName(Enum variant) => variant.name;

/// A chat line for each [ChatCommand]: a slash command, or plain text.
String _chatLine(Enum variant) => switch (variant as ChatCommand) {
      ChatCommand.message => 'hello',
      ChatCommand.flow || ChatCommand.suggest || ChatCommand.help || ChatCommand.quit => '/${variant.name}',
    };

final _parsers = <Parser>[
  (
    family: 'ArchiveKind',
    variants: ArchiveKind.values,
    parse: ArchiveKind.fromString,
    wire: _byName,
    unknownText: 'no-such-variant',
    unknown: UnknownText.raises,
    sentinel: null,
    readableFromText: _every,
  ),
  (
    family: 'HandoffStatus',
    variants: HandoffStatus.values,
    parse: HandoffStatus.fromString,
    wire: _handoffText,
    unknownText: 'no-such-variant',
    unknown: UnknownText.answersWithSentinel,
    sentinel: HandoffStatus.unknown,
    // noHandoff and unknown are never written to disk, so never read back.
    readableFromText: (v) => (v as HandoffStatus).isPersisted,
  ),
  (
    family: 'ChatCommand',
    variants: ChatCommand.values,
    parse: ChatCommand.parse,
    wire: _chatLine,
    // a typed slash command nobody defined lists what is available
    unknownText: '/no-such-variant',
    unknown: UnknownText.answersWithSentinel,
    sentinel: ChatCommand.help,
    readableFromText: _every,
  ),
];

String _handoffText(Enum variant) => (variant as HandoffStatus).value;

void main() {
  group('variantNamed', () {
    test('names the type, what it was given and what it knows', () {
      expect(
        () => variantNamed(ArchiveKind.values, 'bogus'),
        throwsA(
          isA<UnknownVariantException>()
              .having((e) => e.enumType, 'enumType', 'ArchiveKind')
              .having((e) => e.received, 'received', 'bogus')
              .having((e) => e.known, 'known', ['archive', 'reminder'])
              .having((e) => e.failureType, 'failureType', FailureType.unknownVariant)
              .having((e) => e.errorType, 'errorType', ErrorType.workspace),
        ),
      );
    });

    test('says all of it in words', () {
      expect(
        UnknownVariantException(
          enumType: 'ArchiveKind',
          received: 'bogus',
          known: ['archive', 'reminder'],
        ).toString(),
        '"bogus" is not a ArchiveKind (known: archive, reminder)',
      );
    });

    test('is case sensitive and does not trim', () {
      for (final text in ['Archive', ' archive', '']) {
        expect(() => variantNamed(ArchiveKind.values, text),
            throwsA(isA<UnknownVariantException>()), reason: text);
      }
    });
  });

  group('family proof: each parser answers for its enum family', () {
    for (final parser in _parsers) {
      group(parser.family, () {
        for (final variant in parser.variants) {
          final readable = parser.readableFromText(variant);
          test('${variant.name} ${readable ? 'is given back for its own name' : 'is never read from text'}', () {
            final parsed = parser.parse(parser.wire(variant));
            expect(parsed, readable ? variant : parser.sentinel ?? variant);
          });
        }

        test('text naming no variant ${parser.unknown == UnknownText.raises ? 'raises, naming the family' : 'is the sentinel'}', () {
          switch (parser.unknown) {
            case UnknownText.raises:
              expect(
                () => parser.parse(parser.unknownText),
                throwsA(
                  isA<UnknownVariantException>()
                      .having((e) => e.enumType, 'enumType', parser.family)
                      .having((e) => e.known, 'known', parser.variants.map((v) => v.name).toList()),
                ),
              );
            case UnknownText.answersWithSentinel:
              expect(parser.parse(parser.unknownText), parser.sentinel);
          }
        });
      });
    }
  });

  group('topology proof: every parser to a non-nullable enum is in the table', () {
    // A line-start `static Family fromX(String`, the shape the parsers share. A
    // nullable return is a parser that says "no such variant" with null, which
    // the caller must handle; it is not what this guards.
    final declaration = RegExp(
      r'^  static ([A-Z]\w*) (?:from|parse)\w*\(String',
      multiLine: true,
    );

    Set<String> families(Map<String, String> sources) => {
          for (final entry in sources.entries)
            for (final match in declaration.allMatches(entry.value))
              match.group(1)!,
        };

    test('finds a parser to a non-nullable enum, and not a nullable one', () {
      expect(
        families({
          'lib/a.dart': 'class A {\n  static Foo fromString(String s) => x;\n'
              '  static Bar? fromString(String s) => y;\n}',
        }),
        {'Foo'},
      );
    });

    test('lib/ has no parser the table does not name', () {
      final sources = {
        for (final file in Directory('lib')
            .listSync(recursive: true)
            .whereType<File>()
            .where((f) => f.path.endsWith('.dart'))
            // a template that prints this shape as text for a reader
            .where((f) => !f.path.endsWith('knowledge_templates.dart')))
          file.path: file.readAsStringSync(),
      };
      expect(families(sources), {for (final p in _parsers) p.family});
    });
  });
}
