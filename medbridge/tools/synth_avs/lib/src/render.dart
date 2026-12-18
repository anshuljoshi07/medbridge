import 'dart:math';
import 'dart:typed_data';

import 'package:image/image.dart' as img;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

/// A printable AVS page (PDF, US Letter) with the given lines.
Future<Uint8List> renderAvsPdf(List<String> lines) async {
  final doc =
      pw.Document(
        title: 'Synthetic After Visit Summary',
        author: 'MedBridge synth_avs (synthetic data)',
      )..addPage(
        pw.Page(
          pageFormat: PdfPageFormat.letter,
          margin: const pw.EdgeInsets.all(48),
          build: (_) => pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              for (final l in lines)
                pw.Padding(
                  padding: const pw.EdgeInsets.only(bottom: 6),
                  child: pw.Text(
                    l,
                    style: pw.TextStyle(
                      fontSize: _isHeader(l) ? 14 : 11,
                      fontWeight: _isHeader(l) ? pw.FontWeight.bold : null,
                    ),
                  ),
                ),
              pw.SizedBox(height: 24),
              pw.Text(
                'SYNTHETIC TEST DOCUMENT - NOT A REAL PATIENT',
                style: const pw.TextStyle(fontSize: 9),
              ),
            ],
          ),
        ),
      );
  return await doc.save();
}

bool _isHeader(String l) => RegExp(
  r'^(START|CHANGE|CONTINUE|HOLD|STOP|New|Changed|Keep|Pause|Stopped)\b',
).hasMatch(l);

/// The AVS page as a PNG (scanner-like: slight skew and blur).
Uint8List renderAvsPng(List<String> lines, Random rnd) {
  final page = img.Image(width: 1100, height: 120 + lines.length * 40);
  img.fill(page, color: img.ColorRgb8(252, 252, 250));
  for (final (i, l) in lines.indexed) {
    img.drawString(
      page,
      l,
      font: img.arial24,
      x: 60,
      y: 60 + i * 40,
      color: img.ColorRgb8(20, 20, 20),
    );
  }
  final skewed = img.copyRotate(page, angle: rnd.nextDouble() * 2 - 1);
  return img.encodePng(img.gaussianBlur(skewed, radius: 1));
}

/// A pharmacy label as a PNG, wrapped around a bottle (cylinder warp)
/// with a glare stripe and blur, like a phone photo.
Uint8List renderLabelPng(List<String> lines, Random rnd) {
  final flat = img.Image(width: 900, height: 80 + lines.length * 52);
  img.fill(flat, color: img.ColorRgb8(255, 255, 255));
  for (final (i, l) in lines.indexed) {
    img.drawString(
      flat,
      l,
      font: i == 2 ? img.arial48 : img.arial24,
      x: 40,
      y: 30 + i * 52,
      color: img.ColorRgb8(10, 10, 10),
    );
  }
  final out = img.Image(width: flat.width, height: flat.height);
  final cx = flat.width / 2;
  final radius = flat.width / 1.6;
  final glareX = flat.width * (0.3 + rnd.nextDouble() * 0.4);
  for (var y = 0; y < out.height; y++) {
    for (var x = 0; x < out.width; x++) {
      // Points near the edges of a cylinder are squeezed together.
      final t = ((x - cx) / radius).clamp(-1.0, 1.0);
      final sx = (cx + radius * asin(t) * 0.8).round();
      if (sx < 0 || sx >= flat.width) {
        out.setPixelRgb(x, y, 200, 200, 200);
        continue;
      }
      final p = flat.getPixel(sx, y);
      final glare = max(0, 90 - (x - glareX).abs()) * 1.4;
      final shade = 1 - 0.35 * t * t;
      int c(num v) => (v * shade + glare).clamp(0, 255).round();
      out.setPixelRgb(x, y, c(p.r), c(p.g), c(p.b));
    }
  }
  return img.encodePng(img.gaussianBlur(out, radius: 1 + rnd.nextInt(2)));
}
