/// How a medicine is dispensed: tablet or capsule.
enum UnitForm {
  /// A tablet ("tab" on an AVS, "TABLET"/"TAB" on a label).
  tablet,

  /// A capsule ("cap" on an AVS, "CAPSULE"/"CAP" on a label).
  capsule,
}

/// One medicine the generator can put on a plan or a bottle.
///
/// [ing] is the ground-truth ingredient (lower case, as in the RxNorm
/// lexicon); [display] is how a discharge summary names it.
class DrugSpec {
  /// Creates a catalog entry.
  const DrugSpec(
    this.ing,
    this.strengths, {
    String? display,
    this.form = UnitForm.tablet,
    this.unit = 'mg',
  }) : display = display ?? ing;

  /// Ingredient, the ground truth the parser must find.
  final String ing;

  /// Name as printed on the AVS and label.
  final String display;

  /// Strengths this product is sold in (numbers only; see [unit]).
  final List<String> strengths;

  /// Unit of [strengths].
  final String unit;

  /// Tablet or capsule.
  final UnitForm form;

  /// A strength as printed, e.g. `50 mg`.
  String strengthText(String value) => '$value $unit';
}

/// Common discharge medicines (cardiology, diabetes, GI, psych, pain).
/// Every ingredient is in the shipped RxNorm lexicon. Synthetic use only.
const catalog = <DrugSpec>[
  DrugSpec('amlodipine', ['5', '10']),
  DrugSpec('atorvastatin', ['20', '40', '80']),
  DrugSpec('lisinopril', ['10', '20']),
  DrugSpec('losartan', ['25', '50', '100']),
  DrugSpec('metformin', ['500', '1000']),
  DrugSpec('metoprolol', ['25', '50'], display: 'metoprolol succinate ER'),
  DrugSpec('furosemide', ['20', '40']),
  DrugSpec('warfarin', ['5']),
  DrugSpec('apixaban', ['2.5', '5']),
  DrugSpec('gabapentin', ['300'], form: UnitForm.capsule),
  DrugSpec('sertraline', ['50', '100']),
  DrugSpec('levothyroxine', ['50', '100'], unit: 'mcg'),
  DrugSpec('pantoprazole', ['40']),
  DrugSpec('clopidogrel', ['75']),
  DrugSpec('carvedilol', ['6.25', '12.5']),
  DrugSpec('spironolactone', ['25']),
  DrugSpec('hydralazine', ['25', '50']),
  DrugSpec('hydroxyzine', ['25']),
  DrugSpec('omeprazole', ['20'], form: UnitForm.capsule),
  DrugSpec('prednisone', ['10', '20']),
  DrugSpec('simvastatin', ['20', '40']),
  DrugSpec('benazepril', ['10', '20']),
  DrugSpec('tamsulosin', ['0.4'], form: UnitForm.capsule),
];

/// A dosing schedule in AVS shorthand and its pharmacy-label wording.
class SigSpec {
  /// Creates a schedule.
  const SigSpec(this.avs, this.label);

  /// AVS shorthand after "Take 1 tab PO ", e.g. `BID`.
  final String avs;

  /// Label wording after "TAKE 1 TABLET BY MOUTH ", e.g. `TWICE DAILY`.
  final String label;
}

/// Supported schedules only (A6.4), so every truth plan is representable.
const sigs = <SigSpec>[
  SigSpec('daily', 'DAILY'),
  SigSpec('QD', 'ONCE DAILY'),
  SigSpec('BID', 'TWICE DAILY'),
  SigSpec('TID', 'THREE TIMES DAILY'),
  SigSpec('QHS', 'AT BEDTIME'),
  SigSpec('QAM', 'EVERY MORNING'),
];
