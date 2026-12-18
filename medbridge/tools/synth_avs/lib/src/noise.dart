import 'dart:math';

const _confuse = {
  'l': '1',
  '1': 'l',
  'I': 'l',
  'O': '0',
  '0': 'O',
  'S': '5',
  'B': '8',
  'o': '0',
  'i': 'l',
};

/// Simulated OCR errors on curved, glary print: l/1/I, O/0, S/5, B/8,
/// rn→m, and dropped letters. Same model as med_core's fixture generator.
///
/// [p] is the per-character error rate (0 = perfect read). Deterministic
/// for a given [rnd] state.
String ocrNoise(String text, Random rnd, double p) {
  if (p <= 0) return text;
  final out = StringBuffer();
  var i = 0;
  while (i < text.length) {
    final ch = text[i];
    final r = rnd.nextDouble();
    if (i + 1 < text.length && text.substring(i, i + 2) == 'rn' && r < p) {
      out.write('m');
      i += 2;
      continue;
    }
    final swap = _confuse[ch];
    if (r < p && swap != null) {
      out.write(swap);
    } else if (r < p / 3 && RegExp('[A-Za-z]').hasMatch(ch)) {
      // dropped character
    } else {
      out.write(ch);
    }
    i++;
  }
  return out.toString();
}
