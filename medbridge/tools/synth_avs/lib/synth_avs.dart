/// Seeded synthetic discharge summaries and pharmacy-label OCR reads, with
/// ground truth, for the MedBridge evaluation (B9). Synthetic data only.
///
/// Deliberately independent of med_core, so the truth never comes from the
/// parsers it is used to grade.
library;

export 'src/catalog.dart';
export 'src/corpus.dart';
export 'src/noise.dart';
export 'src/render.dart';
