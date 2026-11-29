// Consultant-draft round N-1 — the drawing string table's entries for
// the electrical single-line family (E-201..E-501, E-601, the electrical layout). Spread into `kDrawingText`.
//
// Round N-2 (2026-11-28) — the E-201 / E-601 board schedule, the E-301 /
// E-401 source spine, overview and riser text, the SLD-family legend codes
// and meanings, the paginator's level notes and the E-501 sheet. Every entry
// prints through `DrawingStrings.note` (one language; Indonesian on a
// bilingual set) unless the builder says `header`: SLD body text sits in
// fixed column widths and the legend strip, so it never doubles. The
// English side is the literal the sheet printed before round N-2, byte for
// byte, except where that literal was Indonesian (the column heads,
// CADANGAN, TERPASANG / KEBUTUHAN, ke): those now print English on an
// English set.
part of 'drawing_strings.dart';

const Map<DwgText, (String, String)> _kElectricalDrawingText = {
  // ── E-201 board schedule: column heads ───────────────────────────────────
  DwgText.elColWay: ('GRUP', 'WAY'),
  DwgText.elColDevice: ('DEVICE', 'DEVICE'),
  DwgText.elColConductor: ('PENGHANTAR', 'CONDUCTOR'),
  DwgText.elColLoad: ('DAYA', 'LOAD'),
  DwgText.elColRemarks: ('KETERANGAN', 'REMARKS'),
  // ── E-201 board schedule: header, rows, footer ───────────────────────────
  DwgText.elIncomerLine: (
    'Incoming {breaker}  {system}  {v}V  Busbar Cu {bus}  kebutuhan {demand}',
    'Incomer {breaker}  {system}  {v}V  Cu bus {bus}  demand {demand}'
  ),
  DwgText.elSystem3ph: ('3 fasa', '3-phase'),
  DwgText.elSystem1ph: ('1 fasa', '1-phase'),
  DwgText.elOverRange: ('DI ATAS RENTANG', 'OVER RANGE'),
  DwgText.elNeeds: ('perlu {a}A', 'needs {a}A'),
  DwgText.elEssentialMark: ('ESENSIAL (GENSET)', 'ESSENTIAL (GENSET)'),
  DwgText.elWaysFirst: ('{range} (LANJUT)', '{range} (CONT.)'),
  DwgText.elWaysContinued: ('LANJUTAN {range}', 'CONT. {range}'),
  DwgText.elNoOlTrip: ('tanpa trip OL (kebakaran)', 'no-OL trip (fire)'),
  DwgText.elClipped: ('klem', 'clipped'),
  DwgText.elLeads: ('kabel motor {cable}', 'leads {cable}'),
  DwgText.elKwhDirect: ('kWh langsung', 'kWh direct'),
  DwgText.elSpare: ('CADANGAN', 'SPARE'),
  DwgText.elTotal: ('TOTAL', 'TOTAL'),
  DwgText.elConnected: ('TERPASANG', 'CONNECTED'),
  DwgText.elDemandHead: ('KEBUTUHAN', 'DEMAND'),
  DwgText.elSheets: ('LEMBAR', 'SHEETS'),
  DwgText.elImbalance: ('selisih fasa {p}%', 'imbalance {p}%'),
  DwgText.elSupplyNote: (
    '{system}  {v}V  kebutuhan {kw} kW / {kva} kVA',
    '{system}  {v}V  demand {kw} kW / {kva} kVA'
  ),
  // ── SLD-family legend word-codes ─────────────────────────────────────────
  DwgText.elCodeEssential: ('Esensial', 'Essential'),
  DwgText.elCodeNormal: ('Normal', 'Normal'),
  DwgText.elCodeSource: ('Sumber', 'Source'),
  DwgText.elCodeEarth: ('Pembumian', 'Earth'),
  DwgText.elCodeBoard: ('Panel', 'Board'),
  DwgText.elCodeCurve: ('Kurva {c}', 'Curve {c}'),
  // ── SLD-family legend meanings ───────────────────────────────────────────
  DwgText.elLgEssentialBoard: ('Panel pada suplai cadangan genset (esensial)',
      'Board on the genset-backed (essential) supply'),
  DwgText.elLgMcb: ('Pemutus sirkuit mini', 'Miniature circuit breaker'),
  DwgText.elLgMccb: ('Pemutus sirkuit kotak cetak',
      'Moulded-case circuit breaker'),
  DwgText.elLgAcb: ('Pemutus sirkuit udara', 'Air circuit breaker'),
  DwgText.elLgCurveB: ('Trip beban resistif / penerangan',
      'Resistive / lighting trip'),
  DwgText.elLgCurveC: ('Trip umum / campuran', 'General / mixed trip'),
  DwgText.elLgCurveD: ('Trip motor / arus asut tinggi',
      'Motor / high-inrush trip'),
  DwgText.elLgVd: ('Jatuh tegangan melebihi batas', 'Voltage drop over limit'),
  DwgText.elLgIz: ('In pemutus di atas Iz kabel - penghantar tidak terproteksi',
      'Breaker In above the cable Iz - conductor unprotected'),
  DwgText.elLgZs: (
    'Impedansi loop gangguan tanah terlalu tinggi - tidak putus tepat waktu (ADS)',
    'Earth-fault loop too high - no disconnection in time (ADS)'
  ),
  DwgText.elLgDiv: ('Arus kebutuhan dengan / tanpa faktor diversitas panel',
      'Demand current with / without the board diversity factor'),
  DwgText.elLgTotals: (
    'TOTAL: terpasang = jumlah baris {load}; kebutuhan = {load} x DF x div panel, '
        'jalur siaga tidak dihitung',
    'TOTAL: connected = sum of the {load} rows; demand = {load} x DF x board div, '
        'standby ways excluded'
  ),
  DwgText.elLgDf: ('Faktor kebutuhan jalur (baris tanpa DF dihitung 1)',
      'Way demand factor (rows without DF count at 1)'),
  DwgText.elLgStandby: ('Jalur siaga (DF 0) - tidak dihitung dalam kebutuhan',
      'Standby way (DF 0) - excluded from the demand'),
  DwgText.elLgCap: ('Arus bank kapasitor (tidak dihitung dalam keseimbangan TOTAL)',
      'Capacitor-bank current (excluded from the TOTAL balance)'),
  DwgText.elLgKa: ('Kapasitas pemutusan Icu', 'Breaking capacity Icu'),
  DwgText.elLgKaShort: (
    'Icu di bawah arus gangguan bus: perlu proteksi back-up (kaskade) dari '
        'pengaman di hulu',
    'Icu below the bus fault: back-up (cascade) protection by the upstream '
        'device required'
  ),
  DwgText.elLgIcs100: (
    'Gunakan perangkat Ics 100 % (kapasitas layanan di bawah arus gangguan bus)',
    'Specify a 100 % Ics device (service capacity below the bus fault)'
  ),
  DwgText.elLgKwhDirect: ('Meter kWh penyewa, langsung (panel sub-meter)',
      'Tenant kWh meter, whole-current (sub-metered board)'),
  DwgText.elLgMeters: ('Alat ukur panel', 'Panel metering instruments'),
  DwgText.elLgCt: ('Trafo arus pengukuran (x/5A)',
      'Metering current transformer (x/5A)'),
  DwgText.elLgRcd: ('Pengaman arus sisa (rating mA, tipe RCD)',
      'Residual current device (rated mA, RCD type)'),
  DwgText.elLgRcdS: ('RCD tunda waktu (selektif)', 'Time-delayed RCD (selective)'),
  DwgText.elLgPvc: ('Pipa conduit PVC, diameter luar mm',
      'PVC conduit, outer diameter mm'),
  DwgText.elLgTray: ('Jalur pada rak kabel / tangga kabel',
      'Run on cable tray / ladder'),
  DwgText.elStarterDol: ('Starter langsung (DOL)', 'Direct-on-line starter'),
  DwgText.elStarterStarDelta: ('Starter bintang-segitiga', 'Star-delta starter'),
  DwgText.elStarterReversing: ('Starter putar balik', 'Reversing starter'),
  DwgText.elStarterSoft: ('Soft starter', 'Soft starter'),
  DwgText.elStarterVfd: ('Pengatur frekuensi (VFD)', 'Variable-frequency drive'),
  DwgText.elStarterAts: ('Saklar pindah otomatis', 'Automatic transfer switch'),
  DwgText.elStarterPump: ('Panel kontrol pompa', 'Pump control panel'),
  DwgText.elLgSourceMv: ('Rantai suplai PLN / TM', 'Utility / MV supply chain'),
  DwgText.elLgSource: ('Rantai suplai PLN', 'Utility supply chain'),
  DwgText.elLgEarth: ('Titik pembumian sistem', 'System earthing point'),
  DwgText.elLgCoupler: (
    'Kopel bus, normal terbuka (seksi tidak pernah diparalel)',
    'Bus coupler, normally open (sections never paralleled)'
  ),
  DwgText.elLgNormalSupply: ('Suplai normal', 'Normal supply'),
  DwgText.elLgEssentialSupply: ('Suplai esensial / darurat',
      'Essential / emergency supply'),
  DwgText.elLgFfl: ('Elevasi lantai jadi (m)', 'Finished floor level (m)'),
  DwgText.elLgAts: ('Saklar pindah otomatis (PLN / genset)',
      'Automatic transfer switch (mains / genset)'),
  DwgText.elLgCos: ('Saklar pindah manual (PLN / genset)',
      'Manual changeover switch (mains / genset)'),
  DwgText.elLgSupplySource: ('Sumber suplai / peralatan',
      'Supply source / equipment'),
  DwgText.elLgGenerator: ('Genset siaga', 'Standby generator (genset)'),
  DwgText.elLgBoard: ('Panel distribusi / bus', 'Distribution board / bus'),
  DwgText.elLgTx: ('Trafo distribusi (TM / TR)', 'Service transformer (MV / LV)'),
  DwgText.elLgCapBank: ('Bank kapasitor (bus TR)', 'Capacitor bank (LV bus)'),
  // ── Source spine (E-301 / E-401 and the canvas chain) ────────────────────
  DwgText.elWarnDemand: ('KEBUTUHAN {d} kVA > DAYA TERSAMBUNG {c} kVA',
      'DEMAND {d} kVA > DECLARED {c} kVA'),
  DwgText.elWarnPhase: ('FASA TERBERAT DI ATAS DAYA TERSAMBUNG {c} kVA',
      'WORST PHASE ABOVE DECLARED {c} kVA'),
  DwgText.elWarnRaise: ('NAIKKAN DAYA LANGGANAN', 'RAISE THE SUBSCRIBED DAYA'),
  DwgText.elSrcPlnMv: ('GARDU PLN TM {kv} kV{cap}', 'PLN MV STATION {kv} kV{cap}'),
  DwgText.elSrcGenset: ('SUPLAI GENSET{cap}', 'GENSET SUPPLY{cap}'),
  DwgText.elSrcGensetCompact: ('GENSET{cap}', 'GENSET{cap}'),
  DwgText.elSrcSolar: ('SUPLAI PLTS{cap}', 'SOLAR PV SUPPLY{cap}'),
  DwgText.elGensetKva: ('GENSET {kva} kVA', 'GENSET {kva} kVA'),
  DwgText.elGenModeStandby: ('Siaga', 'Standby'),
  DwgText.elGenModePrime: ('Prime (kontinu)', 'Prime (continuous)'),
  DwgText.elTransferTo: ('ke {boards}', 'to {boards}'),
  DwgText.elBacks: ('mem-backup {a} dari {b} kW ({p}%)',
      'backs {a} of {b} kW ({p}%)'),
  DwgText.elBattery: ('BATERAI', 'BATTERY'),
  DwgText.elBatteryKwh: ('BATERAI {k} kWh', 'BATTERY {k} kWh'),
  DwgText.elAutonomy: ('{chem} · otonomi {h} h', '{chem} · {h} h autonomy'),
  DwgText.elChemLeadAcid: ('asam timbal', 'lead-acid'),
  DwgText.elSolarKwp: ('PLTS {k} kWp', 'SOLAR PV {k} kWp'),
  DwgText.elTransformer: ('TRAFO', 'TRANSFORMER'),
  DwgText.elTransformerKva: ('TRAFO {kva} kVA', 'TRANSFORMER {kva} kVA'),
  DwgText.elTrafo: ('TRAFO', 'TRAFO'),
  DwgText.elTrafoKva: ('TRAFO {kva} kVA', 'TRAFO {kva} kVA'),
  DwgText.elMvMainName: ('PANEL UTAMA TEGANGAN MENENGAH',
      'MEDIUM-VOLTAGE MAIN PANEL'),
  DwgText.elMvMainSub: ('panel utama TM', 'MV main'),
  DwgText.elLvMainName: ('PANEL UTAMA TEGANGAN RENDAH', 'LOW-VOLTAGE MAIN PANEL'),
  DwgText.elLvMainSub: ('panel utama TR', 'LV main'),
  DwgText.elLvSection: ('SEKSI TR {n}', 'LV SECTION {n}'),
  DwgText.elLvSectionSub: ('seksi panel utama TR', 'LV main section'),
  DwgText.elFeeds: ('memasok {names}', 'feeds {names}'),
  DwgText.elCapBank: ('BANK KAPASITOR', 'CAPACITOR BANK'),
  DwgText.elApfcRecommended: ('APFC (REKOMENDASI)', 'APFC (RECOMMENDED)'),
  DwgText.elCapInstalledPlusRec: ('{inst} + {rec} APFC rek.',
      '{inst} + {rec} APFC rec.'),
  DwgText.elCapCompactPlusRec: ('CAP {inst} + {rec} rek.',
      'CAP {inst} + {rec} rec.'),
  DwgText.elApfcCompact: ('APFC rek. {rec}', 'APFC rec. {rec}'),
  // ── E-301 overview / E-401 riser ─────────────────────────────────────────
  DwgText.elFeederTableTitle: ('TABEL {name} - FEEDER PER PANEL',
      'TABLE {name} - FEEDERS PER BOARD'),
  DwgText.elColPanel: ('PANEL', 'BOARD'),
  DwgText.elColFeeder: ('FEEDER (KABEL · PENGAMAN · PANJANG)',
      'FEEDER (CABLE · PROTECTION · LENGTH)'),
  DwgText.elTypical: ('{range} (TIPIKAL x{n})', '{range} (TYPICAL x{n})'),
  DwgText.elTier: ('Tingkat {n}', 'Tier {n}'),
  DwgText.elMore: ('+{n} lagi', '+{n} more'),
  DwgText.elNoPanelAbove: ('TANPA PANEL, DI ATAS:', 'NO BOARDS, ABOVE:'),
  DwgText.elNoPanelBelow: ('TANPA PANEL, DI BAWAH:', 'NO BOARDS, BELOW:'),
  DwgText.titleElectricalSingleLine: ('DIAGRAM SATU GARIS LISTRIK',
      'ELECTRICAL SINGLE-LINE DIAGRAM'),
  DwgText.titleSingleLine: ('DIAGRAM SATU GARIS', 'SINGLE-LINE DIAGRAM'),
  DwgText.untitledProject: ('Proyek tanpa nama', 'Untitled project'),
  // ── E-501 power one-line sheet ───────────────────────────────────────────
  DwgText.p1SourcesPresent: ('Diagram daya - {sources}',
      'Power one-line - {sources}'),
  DwgText.p1NoSources: ('tanpa sumber', 'no sources'),
  DwgText.p1PlnUtility: ('PLN', 'PLN utility'),
  DwgText.p1Genset: ('genset', 'genset'),
  DwgText.p1Battery: ('baterai', 'battery'),
  // Node labels the calc report's map does not carry (the sheet-only ones).
  DwgText.p1GensetSupply: ('SUPLAI GENSET', 'GENSET SUPPLY'),
  DwgText.p1PvSupply: ('SUPLAI PLTS', 'PV SUPPLY'),
  DwgText.p1LvSection: ('Seksi TR', 'LV section'),
  // Fixed phrases inside the model's sub-labels / edge labels (the EN side
  // is the model's phrase, replaced whole-word; figures are never touched).
  DwgText.p1PhMvSupply: ('suplai TM', 'MV supply'),
  DwgText.p1PhMvMain: ('panel utama TM', 'MV main'),
  DwgText.p1PhMvViaTx: ('TM via TX', 'MV via TX'),
  DwgText.p1PhVoltsLv: ('V TR', 'V LV'),
  DwgText.p1PhDemand: ('kebutuhan', 'demand'),
  DwgText.p1PhGensetBasis: ('basis genset', 'genset basis'),
  DwgText.p1PhStartDip: ('drop asut', 'start dip'),
  DwgText.p1PhOver: ('lebih', 'over'),
  DwgText.p1PhManualChangeover: ('pemindah manual', 'manual changeover'),
  DwgText.p1PhTransferSwitch: ('saklar pemindah', 'transfer switch'),
  DwgText.p1PhMains: ('PLN', 'mains'),
  DwgText.p1PhNormal: ('normal', 'normal'),
  DwgText.p1PhSectioned: ('terpisah per seksi', 'sectioned'),
  DwgText.p1PhRec: ('rek.', 'rec.'),
  DwgText.p1PhAcGrid: ('jaringan AC', 'AC grid'),
  DwgText.p1PhCharge: ('pengisian', 'charge'),
  DwgText.p1PhHvFuse: ('sekring HRC TM', 'HV HRC fuse'),
  DwgText.p1PhMvCbRelay: ('CB TM + rele', 'MV CB + relay'),
};

/// Consultant-draft round N-2 — the (Indonesian, English) description of
/// each cable / conductor family a single-line legend keys: the ONE source
/// (`cableFamilyDescription` returns the English side). Unknown families
/// read `Cable construction (<family>)`.
const Map<String, (String, String)> kDrawingCableFamilyDescriptions = {
  'NYY': ('Kabel daya, PVC 0.6/1 kV (feeder / sub-main)',
      'Power cable, PVC 0.6/1 kV (feeders / sub-mains)'),
  'NYM': ('Kabel berselubung, PVC 300/500 V (sirkuit akhir)',
      'Sheathed cable, PVC 300/500 V (final circuits)'),
  'NYA': ('Inti tunggal, PVC 450/750 V (dalam conduit)',
      'Single-core, PVC 450/750 V (in conduit)'),
  'NYAF': ('Inti tunggal fleksibel, PVC (pengawatan panel)',
      'Flexible single-core, PVC (panel wiring)'),
  'FRC': ('Kabel tahan api, kelas 90 C (keselamatan jiwa)',
      'Fire-resistant cable, 90 C class (life-safety)'),
  'BC': ('Penghantar tembaga telanjang (pembumian)',
      'Bare copper conductor (earthing)'),
};

/// The (Indonesian, English) description of cable [family]
/// ([kDrawingCableFamilyDescriptions]; an unknown family names itself).
(String, String) drawingCableFamilyDescription(String family) =>
    kDrawingCableFamilyDescriptions[family] ??
    ('Konstruksi kabel ($family)', 'Cable construction ($family)');
