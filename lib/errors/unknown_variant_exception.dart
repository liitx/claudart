// unknown_variant_exception.dart — a value read from outside is not a variant of
// the enum it was read as.
//
// An exhaustive switch has no default arm, so something that turns outside text
// into an enum has to say what it does with text no variant answers to. It does
// not pick a variant: it throws this, naming the enum, what it was given and
// what it knows, and the failure boundary routes it by its FailureType. The proof
// (test/errors/unknown_variant_test.dart) ties each such parser to the enum
// family it answers for.

import 'claudart_exception.dart';
import 'failure_type.dart';

class UnknownVariantException extends ClaudartException {
  UnknownVariantException({
    required this.enumType,
    required this.received,
    required this.known,
  }) : super(
          FailureType.unknownVariant,
          context: {
            'enum': enumType,
            'received': received,
            'known': known.join(', '),
          },
        );

  /// The enum the value was read as.
  final String enumType;

  /// The text that no variant answers to.
  final String received;

  /// The names of the variants of [enumType].
  final List<String> known;

  @override
  String toString() =>
      '"$received" is not a $enumType (known: ${known.join(', ')})';
}

/// The variant of [values] named [received], or an [UnknownVariantException]
/// naming `T`, never a guess.
T variantNamed<T extends Enum>(List<T> values, String received) {
  for (final variant in values) {
    if (variant.name == received) return variant;
  }
  throw UnknownVariantException(
    enumType: '$T',
    received: received,
    known: [for (final variant in values) variant.name],
  );
}
