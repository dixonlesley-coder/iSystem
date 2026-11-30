/// Consultant-draft round G (2026-11-28) — the LETTERING LADDER of the
/// issued sheets: the text heights a drawing uses, named once, at paper
/// scale (ISO 3098 / ISO 5455 practice). A drafting convention, not an
/// engineering value, so no `// VERIFY`.
///
///  * annotation 2.5 mm — the smallest lettering a plotted sheet carries
///    (DXF TEXT heights on a calibrated plan, detail scale bars);
///  * sub-title 3.5 mm — legend / table headings;
///  * title 5 mm — a detail caption (the title-block TITLE keeps 14 pt,
///    4.94 mm, [kLetterTitleBlockTitlePt]).
///
/// The printed minimum ([kLetterMinPrintedPt], 7 pt) is unchanged: every
/// page-fit legibility check still reads it.
///
/// Sizes KEPT off the ladder (moving them re-flows the reference sheets — a
/// different label slot, key or detail sheet — so they are named instead):
/// [kLetterPlanTagPt] 9 pt (3.18 mm) for plan / detail tags and the key
/// table, [kLetterLegendRowPt] 8 pt (2.82 mm) for legend rows and title-block
/// values, [kLetterNotePt] 7 pt (2.47 mm) for legend notes and title-block
/// labels, [kLetterTitleBlockTitlePt] 14 pt (4.94 mm) for the title-block
/// TITLE.
library;

/// Points per paper millimetre.
const double kPtPerMm = 72 / 25.4;

/// Annotation lettering: 2.5 mm.
const double kLetterAnnotationMm = 2.5;

/// Sub-title lettering: 3.5 mm.
const double kLetterSubtitleMm = 3.5;

/// Title lettering: 5 mm.
const double kLetterTitleMm = 5.0;

/// [kLetterAnnotationMm] in points (7.09 pt).
const double kLetterAnnotationPt = kLetterAnnotationMm * kPtPerMm;

/// Round K — the label inside a setting-out grid bubble: annotation
/// lettering (2.5 mm, 7.09 pt).
const double kLetterGridBubblePt = kLetterAnnotationPt;

/// [kLetterSubtitleMm] in points (9.92 pt).
const double kLetterSubtitlePt = kLetterSubtitleMm * kPtPerMm;

/// [kLetterTitleMm] in points (14.17 pt).
const double kLetterTitlePt = kLetterTitleMm * kPtPerMm;

/// The smallest PRINTED text height a page-fit may reach (7 pt).
const double kLetterMinPrintedPt = 7.0;

/// Kept: plan / detail tag and key-table lettering (9 pt = 3.18 mm).
const double kLetterPlanTagPt = 9.0;

/// Kept: legend row / title-block value lettering (8 pt = 2.82 mm).
const double kLetterLegendRowPt = 8.0;

/// Kept: legend note / title-block label lettering (7 pt = 2.47 mm).
const double kLetterNotePt = 7.0;

/// Kept: the title-block TITLE (14 pt = 4.94 mm, a hair under the 5 mm
/// rung): at 14.17 pt the riser's title wraps to a third line and the office
/// riser's lowest page drops below the 7 pt printed minimum.
const double kLetterTitleBlockTitlePt = 14.0;
