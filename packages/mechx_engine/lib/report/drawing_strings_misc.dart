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
  // Round N-5 — the cover register labels (`ID / EN` header, upper case)
  // and the discipline line (a note: Indonesian when bilingual).
  DwgText.coverAddress: ('ALAMAT', 'ADDRESS'),
  DwgText.coverOwner: ('PEMILIK', 'OWNER'),
  DwgText.coverClient: ('PEMBERI TUGAS', 'CLIENT'),
  DwgText.coverConsultant: ('KONSULTAN', 'CONSULTANT'),
  DwgText.coverDrawingNo: ('NO. GAMBAR', 'DRAWING NO.'),
  DwgText.coverRevision: ('REVISI', 'REVISION'),
  DwgText.coverIssueStatus: ('STATUS', 'ISSUE STATUS'),
  DwgText.coverDate: ('TANGGAL', 'DATE'),
  DwgText.coverDrawingCount: ('JUMLAH GAMBAR', 'DRAWINGS'),
  DwgText.coverPreparedBy: ('DIGAMBAR', 'PREPARED BY'),
  DwgText.coverDiscipline: (
    'MEP (Mekanikal - Elektrikal - Plambing)',
    'MEP (Mechanical - Electrical - Plumbing)'
  ),
  // Round N-5 — the G-004 note group headings.
  DwgText.gnGroupGeneral: ('UMUM', 'GENERAL'),
  DwgText.gnGroupPlumbing: ('AIR BERSIH & AIR PANAS', 'PLUMBING (WATER SUPPLY)'),
  DwgText.gnGroupDrainage:
      ('AIR KOTOR, AIR BEKAS & AIR HUJAN', 'DRAINAGE & RAINWATER'),
  DwgText.gnGroupFire: ('PROTEKSI KEBAKARAN', 'FIRE PROTECTION'),
  DwgText.gnGroupHvac: ('TATA UDARA', 'HVAC'),
  DwgText.gnGroupElectrical: ('LISTRIK', 'ELECTRICAL'),
  DwgText.gnGroupProject: ('CATATAN PROYEK', 'PROJECT NOTES'),
};

/// Round N-5 — the English legend name of each plan component on G-003
/// (`componentLegendName`; the Indonesian side is
/// [kDrawingComponentNamesId]). Moved unchanged from `cover_sheet.dart`.
const Map<NodeComponent, String> kDrawingComponentLegendNamesEn = {
  NodeComponent.pump: 'Pump',
  NodeComponent.roofTank: 'Roof tank',
  NodeComponent.groundTank: 'Ground tank',
  NodeComponent.boosterSet: 'Booster pump set',
  NodeComponent.gateValve: 'Gate valve',
  NodeComponent.checkValve: 'Check valve',
  NodeComponent.prv: 'Pressure-reducing valve',
  NodeComponent.balancingValve: 'Balancing valve',
  NodeComponent.roofDrain: 'Roof drain',
  NodeComponent.floorDrain: 'Floor drain',
  NodeComponent.cleanout: 'Cleanout',
  NodeComponent.riser: 'Riser / vertical pipe',
  NodeComponent.waterMeter: 'Water meter',
  NodeComponent.strainer: 'Strainer',
  NodeComponent.expansionTank: 'Expansion tank',
  NodeComponent.airVent: 'Automatic air vent',
  NodeComponent.waterOutlet: 'Clean-water outlet',
  NodeComponent.sprinklerHead: 'Sprinkler head',
  NodeComponent.fireExtinguisher: 'Fire extinguisher (APAR)',
  NodeComponent.hydrantBox: 'Hydrant box',
  NodeComponent.hoseReel: 'Hose reel',
  NodeComponent.fireDeptConnection: 'Fire dept. connection',
  NodeComponent.pillarHydrant: 'Pillar (yard) hydrant',
  NodeComponent.supplyDiffuser: 'Supply air diffuser',
  NodeComponent.returnGrille: 'Return air grille',
  NodeComponent.exhaustGrille: 'Exhaust air grille',
  NodeComponent.linearDiffuser: 'Linear slot diffuser',
  NodeComponent.volumeDamper: 'Volume control damper',
  NodeComponent.fireDamper: 'Fire damper',
  NodeComponent.motorizedDamper: 'Motorized damper',
  NodeComponent.vavBox: 'VAV terminal box',
  NodeComponent.ahu: 'Air-handling unit',
  NodeComponent.fcu: 'Fan-coil unit',
  NodeComponent.supplyFan: 'Supply fan',
  NodeComponent.exhaustFan: 'Exhaust fan',
  NodeComponent.acCassette: 'AC cassette unit',
  NodeComponent.acSplitWall: 'AC split (wall)',
  NodeComponent.acDucted: 'AC ducted unit',
  NodeComponent.waterHeater: 'Electric water heater',
};

/// Round N-5 — the legacy (pre-round-J) front-matter general notes,
/// (Indonesian, English) line for line (`kDefaultGeneralNotes` /
/// `kDefaultGeneralNotesId`). Moved unchanged from `cover_sheet.dart`.
const List<(String, String)> kDrawingLegacyGeneralNotes = [
  (
    'Semua dimensi dalam milimeter (mm) kecuali dinyatakan lain.',
    'All dimensions are in millimetres (mm) unless noted otherwise.'
  ),
  (
    'Jangan mengukur dari gambar ini; verifikasi semua dimensi di lapangan.',
    'Do not scale off this drawing; verify all dimensions on site.'
  ),
  (
    'Perencanaan mengikuti standar SNI / PUIL; lihat laporan perhitungan.',
    'Design is to SNI / PUIL standards; see the calculation report.'
  ),
  (
    'Ukuran pipa / duct / kabel nominal; konfirmasi dengan jadwal peralatan.',
    'Pipe / duct / cable sizes are nominal; confirm vs the equipment schedule.'
  ),
  (
    'Koordinasikan semua jalur MEP dengan gambar arsitektur + struktur.',
    'Coordinate all MEP routes with architectural + structural drawings.'
  ),
  (
    'Laporkan setiap ketidaksesuaian kepada perencana sebelum pelaksanaan.',
    'Report any discrepancy to the engineer before construction begins.'
  ),
  (
    'Lihat Daftar Gambar untuk set gambar lengkap yang diterbitkan.',
    'Refer to the Daftar Gambar (drawing list) for the complete issued set.'
  ),
];

/// Round N-5 — the G-004 default notes, (Indonesian, English) per group
/// heading key (`kDefaultGeneralNoteTable` reads it). `{legend}` is the
/// legend sheet's drawing number (G-003). Conventions only, no number.
/// Moved unchanged from `general_notes.dart`.
const Map<DwgText, List<(String, String)>> kDrawingGeneralNoteTable = {
  DwgText.gnGroupGeneral: [
    (
      'Gambar ini dibaca bersama gambar arsitektur dan gambar struktur.',
      'Read these drawings with the architectural and structural drawings.'
    ),
    (
      'Dimensi dan elevasi dalam meter kecuali dinyatakan lain; ukuran pipa '
          'adalah diameter nominal DN dalam mm.',
      'Dimensions and levels are in metres unless noted otherwise; pipe '
          'sizes are nominal DN in mm.'
    ),
    ('Jangan mengukur dari gambar.', 'Do not scale from the drawings.'),
    (
      'CL = sumbu pipa di atas FFL (lantai jadi) lantai yang bersangkutan.',
      'CL = pipe centreline above the finished floor level (FFL) of its '
          'floor.'
    ),
    (
      'Semua ukuran yang tercantum dihitung menurut standar yang disebut '
          'dalam laporan perhitungan.',
      'All sizes shown are calculated to the standards listed in the '
          'calculation report.'
    ),
    (
      'Kontraktor memverifikasi dimensi di lapangan dan mengkoordinasikan '
          'jalur dengan utilitas lain sebelum fabrikasi.',
      'The contractor shall verify site dimensions and coordinate routing '
          'with other services before fabrication.'
    ),
    (
      'Penembusan pada konstruksi tahan api ditutup dengan sistem fire stop.',
      'Penetrations through fire-rated construction shall be fire-stopped.'
    ),
    (
      'Material sesuai daftar material (BOM) dan spesifikasi.',
      'Materials per the bill of materials (BOM) and the specification.'
    ),
    (
      'Simbol dan singkatan sesuai lembar {legend}.',
      'Symbols and abbreviations per sheet {legend}.'
    ),
    (
      'Nilai yang ditandai belum terverifikasi dalam laporan perhitungan '
          'wajib dikonfirmasi sebelum konstruksi.',
      'Values marked unverified in the calculation report shall be confirmed '
          'before construction.'
    ),
  ],
  DwgText.gnGroupPlumbing: [
    (
      'Kelas tekanan dan material pipa sesuai BOM.',
      'Pipe material and pressure class per the BOM.'
    ),
    (
      'Katup, meter air dan peralatan ditempatkan agar dapat diakses untuk '
          'pemeliharaan.',
      'Locate valves, meters and equipment for access and maintenance.'
    ),
  ],
  DwgText.gnGroupDrainage: [
    (
      'Kemiringan pipa sesuai keterangan denah dan laporan perhitungan.',
      'Pipe falls as stated on the plans and in the calculation report.'
    ),
    (
      'Ukuran pipa buangan tidak boleh mengecil searah aliran.',
      'Do not reduce drain pipe sizes in the direction of flow.'
    ),
    (
      'Cleanout dan ven sesuai denah dan diagram riser.',
      'Cleanouts and vents as shown on the plans and riser diagram.'
    ),
  ],
  DwgText.gnGroupFire: [
    (
      'Sistem proteksi kebakaran dikoordinasikan dengan instansi pemadam '
          'kebakaran setempat sebelum pelaksanaan.',
      'Coordinate the fire protection systems with the local fire authority '
          'before installation.'
    ),
    (
      'Model kepala sprinkler dan faktor K sesuai keterangan denah.',
      'Sprinkler head model and K-factor per the plan notes.'
    ),
  ],
  DwgText.gnGroupHvac: [
    ('Ukuran duct dalam mm.', 'Duct sizes are in mm.'),
    (
      'Difuser dan grille dikoordinasikan dengan denah plafon dan '
          'pencahayaan.',
      'Coordinate diffusers and grilles with the ceiling and lighting '
          'layouts.'
    ),
    (
      'Damper api pada penembusan dinding / lantai tahan api sesuai denah.',
      'Fire dampers at fire-rated wall / floor penetrations as shown.'
    ),
  ],
  DwgText.gnGroupElectrical: [
    (
      'Ukuran kabel dan proteksi sesuai diagram satu garis dan jadwal panel.',
      'Cable sizes and protection per the single-line diagrams and panel '
          'schedules.'
    ),
    (
      'Jalur kabel pada denah instalasi bersifat skematis; koordinasikan di '
          'lapangan.',
      'Cable routes on the layouts are schematic; coordinate on site.'
    ),
    (
      'Sirkuit keselamatan jiwa memakai keluarga kabel tahan api sesuai '
          'legenda kabel.',
      'Life-safety circuits use the fire-resistant cable family per the '
          'cable legend.'
    ),
  ],
};
