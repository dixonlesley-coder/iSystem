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
  // Round P-6 — the G-004 cross-reference (GENERAL group), printed only
  // when a typical-detail drawing is issued.
  DwgText.gnTypicalDetails: (
    'Detail tipikal pemasangan sesuai lembar {sheets}.',
    'Typical installation details per sheet {sheets}.'
  ),
  DwgText.tdNotToScale: ('Tanpa skala', 'Not to scale'),
  DwgText.tdPerSpec: ('Sesuai spesifikasi', 'Per specification'),
  DwgText.tdDimensions: ('DIMENSI', 'DIMENSIONS'),
  // ── Pipe hangers and supports ─────────────────────────────────────────────
  DwgText.tdPipeHangerTitle: (
    'GANTUNGAN DAN PENUMPU PIPA',
    'PIPE HANGERS AND SUPPORTS'
  ),
  DwgText.tdPipeHangerSlab: (
    'Pelat beton dengan angkur',
    'Concrete slab with anchor'
  ),
  DwgText.tdPipeHangerRod: (
    'Batang ulir dengan mur dan ring',
    'Threaded rod with nuts and washers'
  ),
  DwgText.tdPipeHangerClevis: ('Klem gantung (clevis)', 'Clevis hanger'),
  DwgText.tdPipeHangerPipe: ('Pipa, DN sesuai denah', 'Pipe, DN per plan'),
  DwgText.tdPipeHangerTrapeze: (
    'Penumpu trapeze (kanal baja)',
    'Trapeze support (steel channel)'
  ),
  DwgText.tdPipeHangerSaddle: (
    'Pelana pada pipa berisolasi',
    'Saddle on insulated pipe'
  ),
  DwgText.tdPipeHangerUBolt: ('Klem U (U-bolt)', 'U-bolt'),
  DwgText.tdPipeHangerDimS: ('Jarak antar gantungan', 'Hanger spacing'),
  DwgText.tdPipeHangerDimR: ('Diameter batang ulir', 'Rod diameter'),
  // ── Sleeve and fire stop ──────────────────────────────────────────────────
  DwgText.tdSleeveTitle: (
    'SELONGSONG DAN FIRE STOP PENEMBUSAN',
    'PENETRATION SLEEVE AND FIRE STOP'
  ),
  DwgText.tdSleeveSlab: ('Pelat lantai beton', 'Concrete floor slab'),
  DwgText.tdSleeveSleeve: ('Selongsong pipa baja', 'Steel pipe sleeve'),
  DwgText.tdSleeveFireStop: (
    'Fire stop sesuai rating konstruksi',
    'Fire stop to the construction rating'
  ),
  DwgText.tdSleeveClamp: (
    'Klem riser bertumpu pada pelat',
    'Riser clamp bearing on the slab'
  ),
  DwgText.tdSleeveRiser: (
    'Pipa riser, DN sesuai diagram',
    'Riser pipe, DN per diagram'
  ),
  DwgText.tdSleeveWall: ('Dinding tahan api', 'Fire-rated wall'),
  DwgText.tdSleeveDimA: (
    'Celah selongsong ke pipa',
    'Clearance, sleeve to pipe'
  ),
  DwgText.tdSleeveDimB: (
    'Tonjolan selongsong di atas lantai jadi',
    'Sleeve projection above finished floor'
  ),
  // ── Floor drain and trap ──────────────────────────────────────────────────
  DwgText.tdDrainTitle: ('FLOOR DRAIN DAN LEHER ANGSA', 'FLOOR DRAIN AND TRAP'),
  DwgText.tdDrainGrate: (
    'Floor drain dengan saringan',
    'Floor drain with grating'
  ),
  DwgText.tdDrainFall: (
    'Kemiringan lantai ke floor drain sesuai denah',
    'Floor fall to the drain per plan'
  ),
  DwgText.tdDrainMembrane: (
    'Lapisan kedap air dijepit flens floor drain',
    'Membrane clamped by the drain flange'
  ),
  DwgText.tdDrainSlab: ('Pelat lantai beton', 'Concrete floor slab'),
  DwgText.tdDrainTrap: ('Leher angsa (P-trap)', 'P-trap'),
  DwgText.tdDrainCleanout: ('Lubang pembersih (cleanout)', 'Cleanout'),
  DwgText.tdDrainPipe: (
    'Pipa air kotor, DN sesuai denah',
    'Waste pipe, DN per plan'
  ),
  DwgText.tdDrainDimT: ('Tinggi segel air', 'Trap seal depth'),
  // ── Domestic pump set ─────────────────────────────────────────────────────
  DwgText.tdPumpTitle: ('INSTALASI POMPA AIR BERSIH', 'DOMESTIC PUMP SET'),
  DwgText.tdPumpGateValve: ('Katup gerbang (gate valve)', 'Gate valve'),
  DwgText.tdPumpStrainer: ('Saringan (strainer)', 'Strainer'),
  DwgText.tdPumpFlex: ('Sambungan fleksibel', 'Flexible connector'),
  DwgText.tdPumpReducer: (
    'Reduser eksentrik, sisi datar di atas',
    'Eccentric reducer, flat side up'
  ),
  DwgText.tdPumpCheckValve: ('Katup searah (check valve)', 'Check valve'),
  DwgText.tdPumpGauge: ('Manometer dengan keran', 'Pressure gauge with cock'),
  DwgText.tdPumpPump: (
    'Pompa, kapasitas sesuai {schedule}',
    'Pump, duty per {schedule}'
  ),
  DwgText.tdPumpBase: (
    'Pondasi inersia dengan peredam getaran',
    'Inertia base on vibration isolators'
  ),
  // ── Fire pump set ─────────────────────────────────────────────────────────
  DwgText.tdFireTitle: ('INSTALASI POMPA KEBAKARAN', 'FIRE PUMP SET'),
  DwgText.tdFireOsyValve: (
    'Katup OS&Y (tanpa saringan isap)',
    'OS&Y valve (no suction strainer)'
  ),
  DwgText.tdFireReducer: (
    'Reduser eksentrik, sisi datar di atas',
    'Eccentric reducer, flat side up'
  ),
  DwgText.tdFirePump: (
    'Pompa kebakaran sesuai {schedule}',
    'Fire pump per {schedule}'
  ),
  DwgText.tdFireCheckValve: (
    'Katup searah dan katup OS&Y',
    'Check valve and OS&Y valve'
  ),
  DwgText.tdFireReliefValve: (
    'Katup pelepas tekanan ke corong buangan',
    'Pressure relief valve to drain funnel'
  ),
  DwgText.tdFireTestHeader: (
    'Header uji dengan katup selang',
    'Test header with hose valves'
  ),
  DwgText.tdFireJockey: (
    'Dari pompa jockey (bila ada)',
    'From jockey pump (where provided)'
  ),
  // ── Storage tank ──────────────────────────────────────────────────────────
  DwgText.tdTankTitle: ('SAMBUNGAN TANGKI AIR', 'WATER TANK CONNECTIONS'),
  DwgText.tdTankInlet: (
    'Pipa masuk dengan katup pelampung',
    'Inlet with float valve'
  ),
  DwgText.tdTankOverflow: (
    'Pipa peluap dengan saringan serangga',
    'Overflow with insect screen'
  ),
  DwgText.tdTankVent: ('Pipa udara dengan saringan', 'Screened vent'),
  DwgText.tdTankManhole: ('Lubang periksa dengan tutup', 'Manhole with cover'),
  DwgText.tdTankLevelSwitch: ('Saklar level', 'Level switch'),
  DwgText.tdTankOutlet: ('Pipa keluar dengan katup', 'Outlet with valve'),
  DwgText.tdTankDrain: ('Pipa penguras dengan katup', 'Drain with valve'),
  DwgText.tdTankPlinth: ('Pondasi tangki', 'Tank plinth'),
  DwgText.tdTankDimG: (
    'Celah udara di atas muka peluap',
    'Air gap above the overflow level'
  ),
  DwgText.tdTankDimO: (
    'Tinggi pipa keluar dari dasar tangki',
    'Outlet height above the tank floor'
  ),
  // ── Hydrant box ───────────────────────────────────────────────────────────
  DwgText.tdHydrantTitle: (
    'BOX HIDRAN DAN KATUP LANDING',
    'HYDRANT BOX AND LANDING VALVE'
  ),
  DwgText.tdHydrantCabinet: (
    'Box hidran dengan pintu kaca',
    'Hydrant cabinet with glazed door'
  ),
  DwgText.tdHydrantReel: ('Rak atau gulungan selang', 'Hose rack or reel'),
  DwgText.tdHydrantNozzle: ('Nosel', 'Nozzle'),
  DwgText.tdHydrantValve: (
    'Katup landing, jenis PRV sesuai diagram riser',
    'Landing valve, PRV type per riser diagram'
  ),
  DwgText.tdHydrantPipe: (
    'Pipa hidran, DN sesuai diagram',
    'Hydrant pipe, DN per diagram'
  ),
  DwgText.tdHydrantFloor: ('Lantai jadi', 'Finished floor'),
  DwgText.tdHydrantDimH: (
    'Tinggi katup landing dari lantai jadi',
    'Landing valve height above finished floor'
  ),
  // ── Sprinkler branch and heads ────────────────────────────────────────────
  DwgText.tdSprinklerTitle: (
    'PIPA CABANG DAN KEPALA SPRINKLER',
    'SPRINKLER BRANCH AND HEADS'
  ),
  DwgText.tdSprinklerUpright: ('Kepala sprinkler upright', 'Upright sprinkler'),
  DwgText.tdSprinklerHanger: (
    'Gantungan, lihat detail gantungan pipa',
    'Hanger, see pipe hanger detail'
  ),
  DwgText.tdSprinklerBranch: (
    'Pipa cabang, DN sesuai denah',
    'Branch pipe, DN per plan'
  ),
  DwgText.tdSprinklerDrop: ('Pipa turun (drop)', 'Drop pipe'),
  DwgText.tdSprinklerEscutcheon: ('Ring penutup (escutcheon)', 'Escutcheon'),
  DwgText.tdSprinklerPendent: ('Kepala sprinkler pendent', 'Pendent sprinkler'),
  DwgText.tdSprinklerCeiling: ('Plafon', 'Ceiling'),
  DwgText.tdSprinklerDimD: (
    'Jarak deflektor ke pelat',
    'Deflector to slab distance'
  ),
  DwgText.tdSprinklerDimE: ('Panjang ujung pipa cabang', 'Branch end length'),
  // ── Panel mounting and earthing ───────────────────────────────────────────
  DwgText.tdEarthTitle: (
    'PEMASANGAN PANEL DAN PEMBUMIAN',
    'PANEL MOUNTING AND EARTHING'
  ),
  DwgText.tdEarthPanel: (
    'Panel listrik, lihat jadwal panel',
    'Panel, see panel schedule'
  ),
  DwgText.tdEarthPeBar: ('Busbar PE', 'PE bar'),
  DwgText.tdEarthGland: (
    'Pelat gland dengan cable gland',
    'Gland plate with cable glands'
  ),
  DwgText.tdEarthConductor: (
    'Penghantar pembumian sesuai spesifikasi',
    'Earth conductor per specification'
  ),
  DwgText.tdEarthMet: (
    'Terminal pembumian utama (MET)',
    'Main earthing terminal (MET)'
  ),
  DwgText.tdEarthPit: ('Bak kontrol pembumian', 'Earth pit'),
  DwgText.tdEarthRod: ('Elektroda batang pembumian', 'Earth rod electrode'),
  DwgText.tdEarthDimH: (
    'Tinggi dasar panel dari lantai jadi',
    'Panel bottom height above finished floor'
  ),
  DwgText.tdEarthDimL: ('Panjang elektroda pembumian', 'Earth rod length'),
  DwgText.tdEarthDimR: (
    'Tahanan pembumian maksimum',
    'Maximum earth resistance'
  ),
};
