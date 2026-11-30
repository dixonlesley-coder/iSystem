// Round P (2026-11-28) — the drawing string table's entries for the typical
// installation details (M-701 / E-701, `typical_details.dart`). Spread into
// `kDrawingText`.
//
// Every entry is digit-free: a detail is TYPICAL, so its dimensions are
// LETTERS read through the cell's dimension table ('SESUAI SPESIFIKASI' /
// 'PER SPECIFICATION' unless the engineer types a value), and a solved
// figure is referred to ('DN sesuai denah'), never restated. Callouts and
// dimension descriptions follow the note rule (Indonesian on a bilingual
// set); detail titles the header rule (`ID / EN`).
part of 'drawing_strings.dart';

const Map<DwgText, (String, String)> _kDetailDrawingText = {
  DwgText.tdSheetNote: (
    'Detail tipikal. Ukuran, material dan elevasi sesuai denah, diagram dan '
        'spesifikasi.',
    'Typical details. Sizes, materials and levels per the plans, diagrams '
        'and specification.'
  ),
  DwgText.tdNotToScale: ('Tanpa skala', 'Not to scale'),
  DwgText.tdPerSpec: ('Sesuai spesifikasi', 'Per specification'),
  DwgText.tdDimensions: ('DIMENSI', 'DIMENSIONS'),
  // ── Pipe hangers and supports ─────────────────────────────────────────────
  DwgText.tdPipeHangerTitle:
      ('GANTUNGAN DAN PENUMPU PIPA', 'PIPE HANGERS AND SUPPORTS'),
  DwgText.tdPipeHangerSlab: ('Pelat beton dengan angkur', 'Concrete slab with anchor'),
  DwgText.tdPipeHangerRod:
      ('Batang ulir dengan mur dan ring', 'Threaded rod with nuts and washers'),
  DwgText.tdPipeHangerClevis: ('Klem gantung (clevis)', 'Clevis hanger'),
  DwgText.tdPipeHangerPipe: ('Pipa, DN sesuai denah', 'Pipe, DN per plan'),
  DwgText.tdPipeHangerTrapeze:
      ('Penumpu trapeze (kanal baja)', 'Trapeze support (steel channel)'),
  DwgText.tdPipeHangerSaddle:
      ('Pelana pada pipa berisolasi', 'Saddle on insulated pipe'),
  DwgText.tdPipeHangerUBolt: ('Klem U (U-bolt)', 'U-bolt'),
  DwgText.tdPipeHangerDimS: ('Jarak antar gantungan', 'Hanger spacing'),
  DwgText.tdPipeHangerDimR: ('Diameter batang ulir', 'Rod diameter'),
  // ── Sleeve and fire stop ──────────────────────────────────────────────────
  DwgText.tdSleeveTitle: ('SELONGSONG DAN FIRE STOP PENEMBUSAN',
      'PENETRATION SLEEVE AND FIRE STOP'),
  DwgText.tdSleeveSlab: ('Pelat lantai beton', 'Concrete floor slab'),
  DwgText.tdSleeveSleeve: ('Selongsong pipa baja', 'Steel pipe sleeve'),
  DwgText.tdSleeveFireStop: ('Fire stop sesuai rating konstruksi',
      'Fire stop to the construction rating'),
  DwgText.tdSleeveClamp:
      ('Klem riser bertumpu pada pelat', 'Riser clamp bearing on the slab'),
  DwgText.tdSleeveRiser: ('Pipa riser, DN sesuai diagram', 'Riser pipe, DN per diagram'),
  DwgText.tdSleeveWall: ('Dinding tahan api', 'Fire-rated wall'),
  DwgText.tdSleeveDimA:
      ('Celah selongsong ke pipa', 'Clearance, sleeve to pipe'),
  DwgText.tdSleeveDimB: ('Tonjolan selongsong di atas lantai jadi',
      'Sleeve projection above finished floor'),
};
