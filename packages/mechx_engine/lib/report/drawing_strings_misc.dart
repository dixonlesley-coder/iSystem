// Consultant-draft round N-1 — the drawing string table's entries for
// stamps, plan tags, the sheet counter, the cover and G-003 rows. Spread into `kDrawingText`.
part of 'drawing_strings.dart';

//
// Round N-4 — the sheet counter (the title block's SHEET value and the
// legacy chrome's sheet line), the plan's centreline drop word, the typical
// detail name, the overlap / legibility stamps (`ID / EN` on a bilingual set:
// both readers must see a stamp) and the electrical layout's riser verbs,
// cable legend row and placement list.
const Map<DwgText, (String, String)> _kMiscDrawingText = {
  DwgText.tbSheetOf: ('{i} dari {n}', '{i} of {n}'),
  DwgText.sheetLine: ('Lembar {c}', 'Sheet {c}'),
  DwgText.tagDrop: ('turun {m} m', 'drop {m} m'),
  DwgText.detailTypicalName: ('TIPIKAL - {floors}', 'TYPICAL - {floors}'),
  DwgText.warnOverlap: (
    'PERHATIAN: {n} label bertumpuk - cetak skala lebih besar, kertas lebih '
        'besar, atau pecah lembar',
    'WARNING: {n} labels overlap - print at a larger scale, on a larger '
        'sheet, or split the sheet'
  ),
  DwgText.warnBelowMinPt: (
    'PERHATIAN: label tercetak {pt} pt (< {min} pt) - gunakan kertas lebih '
        'besar atau pecah lembar',
    'WARNING: labels print at {pt} pt (< {min} pt) - use a larger sheet or '
        'split it'
  ),
  DwgText.elPlanTo: ('ke {board}', 'to {board}'),
  DwgText.elPlanFrom: ('dari {board}', 'from {board}'),
  DwgText.elPlanCable: ('Kabel', 'Cable'),
  DwgText.elPlanUnplacedPanel: (
    'Panel {name} (belum ditempatkan)',
    'Board {name} (not placed)'
  ),
  DwgText.elPlanUnplacedLoadsHere: (
    '{n} beban belum ditempatkan (panel di lembar ini)',
    '{n} loads not placed (board on this sheet)'
  ),
  DwgText.elPlanUnplacedLoadsNowhere: (
    '{n} beban belum ditempatkan (panel tanpa lembar)',
    '{n} loads not placed (board on no sheet)'
  ),
  DwgText.elPlanFeederOtherSheet: (
    'Feeder {name} (lembar lain)',
    'Feeder {name} (other sheet)'
  ),
};
