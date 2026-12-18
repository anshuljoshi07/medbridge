import 'package:med_core/src/domain/strength.dart';

/// A strength read from OCR text.
///
/// `repaired` is true when the read is doubtful: OCR letter-for-digit
/// confusions (`l00 mg`, `5O mg`) had to be undone, or the unit is grams
/// (a dropped `m` turns `20 mg` into `20 g`, a 1000× error). A doubtful
/// strength is never pre-filled: the confirm and review screens highlight
/// it (A7.3).
typedef StrengthRead = ({Strength? strength, bool repaired});

// A word made of digits and digit look-alikes, with at least one real
// digit, directly before a unit.
final _confusedNumber = RegExp(
  r'(?<![a-z\d.])([\doilsb.]*\d[\doilsb.]*)(?=\s?(?:mg|mcg|g|ml|units?|meq)(?![a-z]))',
  caseSensitive: false,
);

final _zeroStrength = RegExp(
  r'(?<![a-z\d.])0+(?:\.0+)?\s?(?:mg|mcg|µg|ug|g|ml|units?|iu|u|meq|%)(?![a-z])',
  caseSensitive: false,
);

const _lookAlike = {'o': '0', 'i': '1', 'l': '1', 's': '5', 'b': '8'};

/// Reads the first strength in [text], undoing OCR digit confusions only
/// when a plain read finds nothing. Total: never throws.
StrengthRead readStrength(String text) {
  final direct = Strength.tryParse(text);
  if (direct != null) return (strength: direct, repaired: direct.unit == 'g');
  // A zero strength ("0 mg") is no strength, and the read is in doubt: the
  // patient is asked to check it.
  if (_zeroStrength.hasMatch(text)) return (strength: null, repaired: true);
  final fixed = text.replaceAllMapped(
    _confusedNumber,
    (m) => m[1]!.split('').map((c) => _lookAlike[c.toLowerCase()] ?? c).join(),
  );
  if (fixed == text) return (strength: null, repaired: false);
  final s = Strength.tryParse(fixed);
  return (strength: s, repaired: s != null);
}

/// The highest read confidence a repaired strength may have: just under
/// `confHigh`, so it is highlighted for the person to check.
double repairedStrengthCap(double confHigh) => confHigh - 0.01;
