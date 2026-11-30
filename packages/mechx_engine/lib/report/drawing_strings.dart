/// Consultant-draft round G (2026-11-28) — the ONE string table of the
/// issued drawings, keyed by the project's drawing language.
///
/// Every language-bearing string an issued sheet prints (sheet titles, legend
/// headings and names, note lines, table headers, continuation marks, detail
/// captions, the title-block labels, the front-matter labels) comes from
/// [DrawingStrings], so the PDF and the DXF of a sheet — which both print
/// from one layout result — read the same text, and a set never mixes
/// languages:
///
///  * [DrawingLanguage.indonesian] prints the Indonesian side only;
///  * [DrawingLanguage.english] prints the English side only;
///  * [DrawingLanguage.bilingual] (the default) prints `INDONESIAN / ENGLISH`
///    for titles, headers and legend names, and Indonesian for notes and
///    callouts (a note is a sentence, not a label to match against a
///    register; printing it twice would double every legend).
///
/// Titles, table headers, legend headings, detail captions, callouts and note
/// headings print upper-case through [drawingUpper], which keeps unit tokens
/// (`DN50`, `mm`, `m`, `L/s`, `kPa`, `kW`, `Ø`) exactly as written.
///
/// Engineering tags (`CW-L1 · DN50`), sizes and numbers are never keyed here.
/// Pure Dart, no Flutter.
library;

import '../network/network.dart'
    show NodeComponent, NodeComponentInfo, ServiceType;

// Consultant-draft round N-1 — the table's families live in part files and
// are spread into [kDrawingText] (one [DwgText] enum, here).
part 'drawing_strings_electrical.dart';
part 'drawing_strings_riser.dart';
part 'drawing_strings_misc.dart';
part 'drawing_strings_details.dart';

/// The language an issued drawing set prints in.
enum DrawingLanguage {
  indonesian('id'),
  english('en'),
  bilingual('bilingual');

  const DrawingLanguage(this.storageName);

  /// The `.mechx` / autosave token.
  final String storageName;

  /// Tolerant parse of a stored token: unknown / missing ⇒ the default.
  static DrawingLanguage parse(Object? raw) {
    for (final l in DrawingLanguage.values) {
      if (l.storageName == raw) return l;
    }
    return kDefaultDrawingLanguage;
  }
}

/// The default drawing language (today's ID / EN sheets).
const DrawingLanguage kDefaultDrawingLanguage = DrawingLanguage.bilingual;

/// Stable keys of the drawing string table.
enum DwgText {
  // ── Headings / table headers ──────────────────────────────────────────────
  legend,
  notes,
  pipeKeyTitle,
  pipeKeyRule,
  pipeKeyColKey,
  pipeKeyColTag,
  pipeKeyColLengthLevel,
  pipeKeyColLength,
  pipeKeyColLevel,
  scale,
  detailScale, // {n}
  asShown,
  // ── Callouts (`{x}` placeholders) ─────────────────────────────────────────
  continuedTo, // {to}
  continuedFrom, // {from}
  continuedToDiagram, // {to}
  part, // {n}
  detailSee, // {letter} {sheet}
  matchLineSee, // {letter} {sheet}
  feederSeeTable,
  continuedOther, // {range}
  fromBoard, // {from}
  continuedOtherList,
  fromOtherList,
  // ── Sheet titles ──────────────────────────────────────────────────────────
  titlePlan,
  titleDetail,
  titleDetailTypical,
  titleElectricalLayout,
  titleMechanicalRiser,
  // Consultant-draft round M — the per-system riser schematics.
  titleRiserCleanWater,
  titleRiserCleanHotWater,
  titleRiserWasteVent,
  titleRiserRainwater,
  titleRiserFire,
  titleRiserHvac,
  titleRiserOverview,
  statusOverviewNotIssued,
  // Consultant-draft round M — the schematic riser's level tags.
  levelRoof,
  levelPlantSuffix, // {name}
  levelFallback, // {n}
  partOf, // {n} {m}
  plantBand,
  branchesHeader,
  legendTakeOff,
  legendLevelDatum,
  titleElectricalSld,
  titleBuildingSingleLine,
  titleElectricalRiser,
  titlePowerOneLine,
  titleEquipmentSchedule,
  titlePanelSchedules,
  titleCoverSheet,
  titleDrawingList,
  titleGeneralNotes,
  titleGeneral,
  titleLegendSheet,
  titleGeneralNotesSheet,
  notesSheetOf, // {i} {n}
  // ── Plan legend notes ─────────────────────────────────────────────────────
  noteCentreline, // {where}
  noteSprinklerHeads, // {k} {hazard}
  noteDrainFall, // {slope}
  noteBreakMark,
  noteTypical,
  // Round K — setting-out.
  settingOutNote,
  settingOutLegend,
  roomDefault,
  gridLineLegend,
  // ── Riser feed notes ──────────────────────────────────────────────────────
  feedUpfeed,
  feedUpfeedDetailed,
  feedDownfeed,
  feedDownfeedDetailed,
  feedBooster,
  feedBoosterDetailed,
  feedMains,
  feedMainsDetailed,
  // ── Title-block row labels + revision table header ────────────────────────
  tbProject,
  tbAddress,
  tbOwner,
  tbClient,
  tbConsultant,
  tbTitle,
  tbDwgNo,
  tbRev,
  tbStatus,
  tbScale,
  tbDate,
  tbDrawn,
  tbChecked,
  tbApproved,
  tbSheet,
  tbRevDate,
  tbRevDescription,
  // ── Front matter ──────────────────────────────────────────────────────────
  coverProject,
  coverDocumentTitle,
  coverGeneratedBy,
  listNumber,
  listTitle,
  listDate,
  listContinued,
  generalNotesHeading,
  legendHeading,
  legendServices,
  legendEquipment,
  legendMarkers,
  legendCables,
  legendFixtures,
  legendElectrical,
  markerRiserUp,
  markerRiserDown,
  markerFlow,
  markerRiserId,
  markerFixture,
  // ── Round N-2: the electrical single-line family ───────────────────────────
  elColWay,
  elColDevice,
  elColConductor,
  elColLoad,
  elColRemarks,
  elIncomerLine,
  elSystem3ph,
  elSystem1ph,
  elOverRange,
  elNeeds,
  elEssentialMark,
  elWaysFirst,
  elWaysContinued,
  elNoOlTrip,
  elClipped,
  elLeads,
  elKwhDirect,
  elSpare,
  elTotal,
  elConnected,
  elDemandHead,
  elSheets,
  elImbalance,
  elSupplyNote,
  elCodeEssential,
  elCodeNormal,
  elCodeSource,
  elCodeEarth,
  elCodeBoard,
  elCodeCurve,
  elLgEssentialBoard,
  elLgMcb,
  elLgMccb,
  elLgAcb,
  elLgCurveB,
  elLgCurveC,
  elLgCurveD,
  elLgVd,
  elLgIz,
  elLgZs,
  elLgDiv,
  elLgTotals,
  elLgDf,
  elLgStandby,
  elLgCap,
  elLgKa,
  elLgKaShort,
  elLgIcs100,
  elLgKwhDirect,
  elLgMeters,
  elLgCt,
  elLgRcd,
  elLgRcdS,
  elLgPvc,
  elLgTray,
  elStarterDol,
  elStarterStarDelta,
  elStarterReversing,
  elStarterSoft,
  elStarterVfd,
  elStarterAts,
  elStarterPump,
  elLgSourceMv,
  elLgSource,
  elLgEarth,
  elLgCoupler,
  elLgNormalSupply,
  elLgEssentialSupply,
  elLgFfl,
  elLgAts,
  elLgCos,
  elLgSupplySource,
  elLgGenerator,
  elLgBoard,
  elLgTx,
  elLgCapBank,
  elWarnDemand,
  elWarnPhase,
  elWarnRaise,
  elSrcPlnMv,
  elSrcGenset,
  elSrcGensetCompact,
  elSrcSolar,
  elGensetKva,
  elGenModeStandby,
  elGenModePrime,
  elTransferTo,
  elBacks,
  elBattery,
  elBatteryKwh,
  elAutonomy,
  elChemLeadAcid,
  elSolarKwp,
  elTransformer,
  elTransformerKva,
  elTrafo,
  elTrafoKva,
  elMvMainName,
  elMvMainSub,
  elLvMainName,
  elLvMainSub,
  elLvSection,
  elLvSectionSub,
  elFeeds,
  elCapBank,
  elApfcRecommended,
  elCapInstalledPlusRec,
  elCapCompactPlusRec,
  elApfcCompact,
  elFeederTableTitle,
  elColPanel,
  elColFeeder,
  elTypical,
  elTier,
  elMore,
  elNoPanelAbove,
  elNoPanelBelow,
  titleElectricalSingleLine,
  titleSingleLine,
  untitledProject,
  p1SourcesPresent,
  p1NoSources,
  p1PlnUtility,
  p1Genset,
  p1Battery,
  p1GensetSupply,
  p1PvSupply,
  p1LvSection,
  p1PhMvSupply,
  p1PhMvMain,
  p1PhMvViaTx,
  p1PhVoltsLv,
  p1PhDemand,
  p1PhGensetBasis,
  p1PhStartDip,
  p1PhOver,
  p1PhManualChangeover,
  p1PhTransferSwitch,
  p1PhMains,
  p1PhNormal,
  p1PhSectioned,
  p1PhRec,
  p1PhAcGrid,
  p1PhCharge,
  p1PhHvFuse,
  p1PhMvCbRelay,
  // ── Round N-3: the mechanical riser family ────────────────────────────────
  rsGroundTank,
  rsRoofTank,
  rsBoosterPump,
  rsTransferPump,
  rsHwrPump,
  rsPumpSetDetail,
  rsDetailWaterMeter,
  rsDetailPrvSet,
  rsDetailFloorDrain,
  rsDetailVtr,
  rsToDrain,
  rsMoreTypes, // {n}
  rsFixture,
  rsFxUrinal,
  rsFxLavatory,
  rsFxShower,
  rsFxBathtub,
  rsFxSink,
  rsFxHoseBibb,
  rsLgHwr,
  rsLgPpr,
  rsLgPvc,
  rsLgCi,
  rsLgHdpe,
  rsLgBs,
  rsLgGi,
  rsLgGravity,
  rsLgBooster,
  rsLgTransfer,
  rsLgGateValve,
  rsLgUnion,
  rsLgCheckValve,
  rsLgStrainer,
  rsLgPrv,
  rsLgWaterMeter,
  rsLgAirVent,
  rsLgFlexJoint,
  rsLgFloorDrain,
  rsLgCleanout,
  rsLgVtr,
  rsLgRiserTag,
  autoMarkMeaning,
  // ── Round N-4: counter, plan tags, stamps, electrical layout ──────────────
  tbSheetOf, // {i} {n}
  sheetLine, // {c}
  tagDrop, // {m}
  detailTypicalName, // {floors}
  warnOverlap, // {n}
  warnBelowMinPt, // {pt} {min}
  elPlanTo, // {board}
  elPlanFrom, // {board}
  elPlanCable,
  elPlanUnplacedPanel, // {name}
  elPlanUnplacedLoadsHere, // {n}
  elPlanUnplacedLoadsNowhere, // {n}
  elPlanFeederOtherSheet, // {name}
  // ── Round N-5: the cover register and discipline line, G-004 groups ──────
  coverAddress,
  coverOwner,
  coverClient,
  coverConsultant,
  coverDrawingNo,
  coverRevision,
  coverIssueStatus,
  coverDate,
  coverDrawingCount,
  coverPreparedBy,
  coverDiscipline,
  gnGroupGeneral,
  gnGroupPlumbing,
  gnGroupDrainage,
  gnGroupFire,
  gnGroupHvac,
  gnGroupElectrical,
  gnGroupProject,
  // ── Round P: typical installation details (M-701 / E-701) ────────────────
  titleTypicalDetailsMech,
  titleTypicalDetailsElec,
  tdSheetNote,
  gnTypicalDetails, // {sheets}
  tdNotToScale,
  tdPerSpec,
  tdDimensions,
  // Pipe hangers and supports.
  tdPipeHangerTitle,
  tdPipeHangerSlab,
  tdPipeHangerRod,
  tdPipeHangerClevis,
  tdPipeHangerPipe,
  tdPipeHangerTrapeze,
  tdPipeHangerSaddle,
  tdPipeHangerUBolt,
  tdPipeHangerDimS,
  tdPipeHangerDimR,
  // Sleeve and fire stop.
  tdSleeveTitle,
  tdSleeveSlab,
  tdSleeveSleeve,
  tdSleeveFireStop,
  tdSleeveClamp,
  tdSleeveRiser,
  tdSleeveWall,
  tdSleeveDimA,
  tdSleeveDimB,
  tdDrainTitle,
  tdDrainGrate,
  tdDrainFall,
  tdDrainMembrane,
  tdDrainSlab,
  tdDrainTrap,
  tdDrainCleanout,
  tdDrainPipe,
  tdDrainDimT,
  tdPumpTitle,
  tdPumpGateValve,
  tdPumpStrainer,
  tdPumpFlex,
  tdPumpReducer,
  tdPumpCheckValve,
  tdPumpGauge,
  tdPumpPump,
  tdPumpBase,
  tdFireTitle,
  tdFireOsyValve,
  tdFireReducer,
  tdFirePump,
  tdFireCheckValve,
  tdFireReliefValve,
  tdFireTestHeader,
  tdFireJockey,
  tdTankTitle,
  tdTankInlet,
  tdTankOverflow,
  tdTankVent,
  tdTankManhole,
  tdTankLevelSwitch,
  tdTankOutlet,
  tdTankDrain,
  tdTankPlinth,
  tdTankDimG,
  tdTankDimO,
  tdHydrantTitle,
  tdHydrantCabinet,
  tdHydrantReel,
  tdHydrantNozzle,
  tdHydrantValve,
  tdHydrantPipe,
  tdHydrantFloor,
  tdHydrantDimH,
  tdSprinklerTitle,
  tdSprinklerUpright,
  tdSprinklerHanger,
  tdSprinklerBranch,
  tdSprinklerDrop,
  tdSprinklerEscutcheon,
  tdSprinklerPendent,
  tdSprinklerCeiling,
  tdSprinklerDimD,
  tdSprinklerDimE,
  tdEarthTitle,
  tdEarthPanel,
  tdEarthPeBar,
  tdEarthGland,
  tdEarthConductor,
  tdEarthMet,
  tdEarthPit,
  tdEarthRod,
  tdEarthDimH,
  tdEarthDimL,
  tdEarthDimR,
}

/// The (Indonesian, English) pair of every [DwgText]. Placeholders `{name}`
/// are the same on both sides. Round N-1: the core entries here, each
/// family's in its part file.
const Map<DwgText, (String, String)> kDrawingText = {
  ..._kCoreDrawingText,
  ..._kElectricalDrawingText,
  ..._kRiserDrawingText,
  ..._kMiscDrawingText,
  ..._kDetailDrawingText,
};

const Map<DwgText, (String, String)> _kCoreDrawingText = {
  DwgText.legend: ('LEGENDA', 'LEGEND'),
  DwgText.notes: ('KETERANGAN', 'NOTES'),
  DwgText.pipeKeyTitle: ('KETERANGAN PIPA', 'PIPE KEY'),
  DwgText.pipeKeyRule: ('tag sama = kunci sama', 'same tag = same key'),
  DwgText.pipeKeyColKey: ('NO', 'KEY'),
  DwgText.pipeKeyColTag: ('TAG', 'TAG'),
  DwgText.pipeKeyColLengthLevel: ('PANJANG-ELEVASI', 'LENGTH-LEVEL'),
  DwgText.pipeKeyColLength: ('PANJANG', 'LENGTH'),
  DwgText.pipeKeyColLevel: ('ELEVASI', 'LEVEL'),
  DwgText.scale: ('SKALA', 'SCALE'),
  DwgText.detailScale: ('SKALA 1 : {n}', 'SCALE 1 : {n}'),
  DwgText.asShown: ('SESUAI GAMBAR', 'AS SHOWN'),
  DwgText.continuedTo: ('LANJUT KE {to}', 'CONTINUED TO {to}'),
  DwgText.continuedFrom: ('LANJUTAN DARI {from}', 'CONTINUED FROM {from}'),
  DwgText.continuedToDiagram: ('LANJUT KE DIAGRAM {to}',
      'CONTINUED ON DIAGRAM {to}'),
  DwgText.part: ('BAGIAN {n}', 'PART {n}'),
  DwgText.detailSee: ('DETAIL {letter} - LIHAT {sheet}',
      'DETAIL {letter} - SEE {sheet}'),
  DwgText.matchLineSee: ('GARIS SAMBUNG - LIHAT DETAIL {letter} ({sheet})',
      'MATCH LINE - SEE DETAIL {letter} ({sheet})'),
  DwgText.feederSeeTable: ('FEEDER: LIHAT TABEL', 'FEEDER: SEE TABLE'),
  DwgText.continuedOther: ('LANJUT: {range} (lembar lain)',
      'CONTINUED: {range} (other sheet)'),
  DwgText.fromBoard: ('DARI {from}', 'FROM {from}'),
  DwgText.continuedOtherList: ('LANJUT (lembar lain):',
      'CONTINUED (other sheet):'),
  DwgText.fromOtherList: ('DARI (lembar lain):', 'FROM (other sheet):'),
  DwgText.titlePlan: ('DENAH', 'PLAN'),
  DwgText.titleDetail: ('DETAIL', 'DETAIL'),
  DwgText.titleDetailTypical: ('DETAIL - TIPIKAL', 'DETAIL - TYPICAL'),
  DwgText.titleElectricalLayout: ('DENAH INSTALASI LISTRIK',
      'ELECTRICAL LAYOUT'),
  DwgText.titleMechanicalRiser: ('DIAGRAM RISER MEKANIKAL',
      'MECHANICAL RISER SLD'),
  DwgText.titleRiserCleanWater: ('DIAGRAM SISTEM AIR BERSIH',
      'CLEAN WATER SCHEMATIC'),
  DwgText.titleRiserCleanHotWater: ('DIAGRAM SISTEM AIR BERSIH & AIR PANAS',
      'CLEAN & HOT WATER SCHEMATIC'),
  DwgText.titleRiserWasteVent: ('DIAGRAM SISTEM AIR KOTOR, AIR BEKAS & VEN',
      'SOIL, WASTE & VENT SCHEMATIC'),
  DwgText.titleRiserRainwater: ('DIAGRAM SISTEM AIR HUJAN',
      'RAINWATER SCHEMATIC'),
  DwgText.titleRiserFire: ('DIAGRAM SISTEM PEMADAM KEBAKARAN',
      'FIRE FIGHTING SCHEMATIC'),
  DwgText.titleRiserHvac: ('DIAGRAM SISTEM TATA UDARA', 'HVAC AIR SCHEMATIC'),
  DwgText.titleRiserOverview: ('DIAGRAM RISER MEKANIKAL - IKHTISAR',
      'MECHANICAL RISER - OVERVIEW'),
  DwgText.statusOverviewNotIssued: ('IKHTISAR - TIDAK DITERBITKAN',
      'OVERVIEW - NOT ISSUED'),
  DwgText.levelRoof: ('ATAP', 'ROOF'),
  DwgText.levelPlantSuffix: ('{name} - RUANG MESIN', '{name} - PLANT'),
  DwgText.levelFallback: ('Lantai {n}', 'Level {n}'),
  DwgText.partOf: ('BAGIAN {n}/{m}', 'PART {n}/{m}'),
  DwgText.plantBand: ('RUANG MESIN', 'PLANT'),
  DwgText.branchesHeader: ('CABANG', 'BRANCHES'),
  DwgText.legendTakeOff: ('Titik cabang', 'Take-off'),
  DwgText.legendLevelDatum: ('Elevasi lantai', 'Floor level'),
  DwgText.titleElectricalSld: ('DIAGRAM PANEL', 'ELECTRICAL SLD'),
  DwgText.titleBuildingSingleLine: ('DIAGRAM SATU GARIS GEDUNG',
      'BUILDING SINGLE-LINE'),
  DwgText.titleElectricalRiser: ('DIAGRAM RISER LISTRIK', 'ELECTRICAL RISER'),
  DwgText.titlePowerOneLine: ('DIAGRAM DAYA', 'POWER ONE-LINE'),
  DwgText.titleEquipmentSchedule: ('JADWAL PERALATAN', 'EQUIPMENT SCHEDULE'),
  DwgText.titlePanelSchedules: ('JADWAL PANEL', 'PANEL SCHEDULES'),
  // Round P — the two typical-detail drawings (distinct from each other and
  // from the M-5nn 'DETAIL - TIPIKAL - Lantai a..b' floor sheets).
  DwgText.titleTypicalDetailsMech: ('DETAIL TIPIKAL PEMASANGAN MEKANIKAL',
      'MECHANICAL TYPICAL INSTALLATION DETAILS'),
  DwgText.titleTypicalDetailsElec: ('DETAIL TIPIKAL PEMASANGAN LISTRIK',
      'ELECTRICAL TYPICAL INSTALLATION DETAILS'),
  DwgText.titleCoverSheet: ('SAMPUL', 'COVER SHEET'),
  DwgText.titleDrawingList: ('DAFTAR GAMBAR', 'DRAWING LIST'),
  DwgText.titleGeneralNotes: ('CATATAN UMUM & LEGENDA',
      'GENERAL NOTES & LEGEND'),
  DwgText.titleGeneral: ('UMUM', 'GENERAL'),
  DwgText.titleLegendSheet: ('LEGENDA', 'LEGEND'),
  DwgText.titleGeneralNotesSheet: ('CATATAN UMUM', 'GENERAL NOTES'),
  DwgText.notesSheetOf: ('LEMBAR {i} DARI {n}', 'SHEET {i} OF {n}'),
  DwgText.noteCentreline: (
    'CL = sumbu pipa di atas FFL lantai ini ({where})',
    "CL = pipe centreline above this floor's FFL ({where})"
  ),
  DwgText.noteSprinklerHeads: (
    'Kepala sprinkler: K {k} (L/min/bar^0.5){hazard} - VERIFIKASI model kepala',
    'Sprinkler heads: K {k} (L/min/bar^0.5){hazard} - VERIFY head model'
  ),
  DwgText.noteDrainFall: (
    'Kemiringan pipa buangan: <= DN65 min 1:50, DN75-150 min 1:100, '
        'selainnya {slope}',
    'Drain fall: <= DN65 at 1:50 min, DN75-150 at 1:100 min, else {slope}'
  ),
  DwgText.noteBreakMark: (
    '// = pipa berlanjut di luar detail (putus)',
    '// = pipe continues beyond the detail (break)'
  ),
  DwgText.settingOutNote: (
    'DIMENSI SETTING-OUT DALAM mm DARI AS TERDEKAT',
    'SETTING-OUT DIMENSIONS IN mm FROM NEAREST GRID LINE'
  ),
  DwgText.settingOutLegend: (
    'Dimensi setting-out (mm dari as terdekat)',
    'Setting-out dimension (mm from nearest grid line)'
  ),
  DwgText.roomDefault: ('RUANG', 'ROOM'),
  DwgText.gridLineLegend: ('Garis as', 'Grid line'),
  DwgText.noteTypical: (
    'TIPIKAL: n = lantai yang tercantum; CL di atas FFL masing-masing lantai',
    "TYPICAL: n = each listed floor; CL above each floor's own FFL"
  ),
  DwgText.feedUpfeed: ('Suplai: pompa ke atas (booster)', 'Feed: upfeed / booster'),
  DwgText.feedUpfeedDetailed: (
    'Suplai: pompa booster ke atas',
    'Feed: upfeed / booster pump'
  ),
  DwgText.feedDownfeed: (
    'Suplai: gravitasi ke bawah',
    'Feed: gravity downfeed'
  ),
  DwgText.feedDownfeedDetailed: (
    'Suplai: gravitasi dari tangki atap',
    'Feed: gravity downfeed (roof tank)'
  ),
  DwgText.feedBooster: ('Suplai: pompa booster', 'Feed: booster pump'),
  DwgText.feedBoosterDetailed: (
    'Suplai: pompa booster (tanpa tangki atap)',
    'Feed: booster pump (no roof tank)'
  ),
  DwgText.feedMains: ('Suplai: langsung dari PDAM', 'Feed: direct mains'),
  DwgText.feedMainsDetailed: (
    'Suplai: langsung dari PDAM (meter air)',
    'Feed: direct mains (water meter)'
  ),
  DwgText.tbProject: ('PROYEK', 'PROJECT'),
  DwgText.tbAddress: ('ALAMAT', 'ADDRESS'),
  DwgText.tbOwner: ('PEMILIK', 'OWNER'),
  DwgText.tbClient: ('KLIEN', 'CLIENT'),
  DwgText.tbConsultant: ('KONSULTAN', 'CONSULTANT'),
  DwgText.tbTitle: ('JUDUL', 'TITLE'),
  DwgText.tbDwgNo: ('NO. GAMBAR', 'DWG NO'),
  DwgText.tbRev: ('REV', 'REV'),
  DwgText.tbStatus: ('STATUS', 'STATUS'),
  DwgText.tbScale: ('SKALA', 'SCALE'),
  DwgText.tbDate: ('TANGGAL', 'DATE'),
  DwgText.tbDrawn: ('DIGAMBAR', 'DRAWN'),
  DwgText.tbChecked: ('DIPERIKSA', 'CHECKED'),
  DwgText.tbApproved: ('DISETUJUI', 'APPROVED'),
  DwgText.tbSheet: ('LEMBAR', 'SHEET'),
  DwgText.tbRevDate: ('TANGGAL', 'DATE'),
  DwgText.tbRevDescription: ('URAIAN', 'DESCRIPTION'),
  DwgText.coverProject: ('PROYEK', 'PROJECT'),
  DwgText.coverDocumentTitle: ('DOKUMEN PERENCANAAN', 'DESIGN SUBMITTAL'),
  DwgText.coverGeneratedBy: ('Dibuat dengan iSystem', 'Generated by iSystem'),
  DwgText.listNumber: ('NO. GBR', 'DWG NO.'),
  DwgText.listTitle: ('JUDUL', 'TITLE'),
  DwgText.listDate: ('TANGGAL', 'DATE'),
  DwgText.listContinued: ('LANJUTAN', 'CONT.'),
  DwgText.generalNotesHeading: ('CATATAN UMUM', 'GENERAL NOTES'),
  DwgText.legendHeading: ('LEGENDA', 'LEGEND'),
  DwgText.legendServices: ('SISTEM', 'SERVICES'),
  DwgText.legendEquipment: ('PERALATAN & FITTING', 'EQUIPMENT'),
  DwgText.legendMarkers: ('PENANDA', 'MARKERS'),
  DwgText.legendCables: ('KABEL', 'CABLES'),
  DwgText.legendFixtures: ('ALAT SANITER', 'FIXTURES'),
  DwgText.legendElectrical: ('PERANGKAT LISTRIK', 'ELECTRICAL DEVICES'),
  DwgText.markerRiserUp: ('Riser naik', 'Riser up'),
  DwgText.markerRiserDown: ('Riser turun', 'Riser down'),
  DwgText.markerFlow: ('Arah aliran', 'Flow direction'),
  DwgText.markerRiserId:
      ('Nomor riser: kode layanan + no. riser', 'Riser id: service code + riser no.'),
  DwgText.markerFixture: ('Titik alat', 'Fixture terminal'),
};

/// The (Indonesian, English) name of each service on a legend.
const Map<ServiceType, (String, String)> kDrawingServiceNames = {
  ServiceType.coldWater: ('Air bersih', 'Cold water'),
  ServiceType.hotWater: ('Air panas', 'Hot water'),
  ServiceType.drainage: ('Air kotor & bekas', 'Drainage'),
  ServiceType.vent: ('Ven', 'Vent'),
  ServiceType.rainwater: ('Air hujan', 'Rainwater'),
  ServiceType.duct: ('Udara pasok', 'Supply air'),
  ServiceType.returnAir: ('Udara balik', 'Return air'),
  ServiceType.exhaust: ('Udara buang', 'Exhaust air'),
  ServiceType.fireSprinkler: ('Sprinkler', 'Sprinkler'),
  ServiceType.fireHydrant: ('Hidran', 'Hydrant'),
};

/// The (Indonesian, English) name of each plan symbol on a legend (the
/// English side is [NodeComponent.label], unchanged).
const Map<NodeComponent, String> kDrawingComponentNamesId = {
  NodeComponent.pump: 'Pompa',
  NodeComponent.roofTank: 'Tangki atap',
  NodeComponent.groundTank: 'Tangki bawah',
  NodeComponent.boosterSet: 'Pompa booster',
  NodeComponent.gateValve: 'Katup gerbang',
  NodeComponent.checkValve: 'Katup searah',
  NodeComponent.prv: 'Katup PRV',
  NodeComponent.balancingValve: 'Katup penyeimbang',
  NodeComponent.roofDrain: 'Drain atap',
  NodeComponent.floorDrain: 'Floor drain',
  NodeComponent.cleanout: 'Cleanout',
  NodeComponent.riser: 'Riser',
  NodeComponent.waterMeter: 'Meter air',
  NodeComponent.strainer: 'Saringan',
  NodeComponent.expansionTank: 'Tangki ekspansi',
  NodeComponent.airVent: 'Pelepas udara',
  NodeComponent.waterOutlet: 'Keran air',
  NodeComponent.sprinklerHead: 'Kepala sprinkler',
  NodeComponent.fireExtinguisher: 'APAR',
  NodeComponent.hydrantBox: 'Kotak hidran',
  NodeComponent.hoseReel: 'Hose reel',
  NodeComponent.fireDeptConnection: 'Siamese',
  NodeComponent.pillarHydrant: 'Hidran pilar',
  NodeComponent.supplyDiffuser: 'Difuser pasok',
  NodeComponent.returnGrille: 'Grille balik',
  NodeComponent.exhaustGrille: 'Grille buang',
  NodeComponent.linearDiffuser: 'Difuser linear',
  NodeComponent.volumeDamper: 'Damper volume',
  NodeComponent.fireDamper: 'Damper api',
  NodeComponent.motorizedDamper: 'Damper motor',
  NodeComponent.vavBox: 'Kotak VAV',
  NodeComponent.ahu: 'AHU',
  NodeComponent.fcu: 'FCU',
  NodeComponent.supplyFan: 'Kipas pasok',
  NodeComponent.exhaustFan: 'Kipas buang',
  NodeComponent.acCassette: 'AC kaset',
  NodeComponent.acSplitWall: 'AC split dinding',
  NodeComponent.acDucted: 'AC ducted',
  NodeComponent.waterHeater: 'Pemanas air',
};

/// Indonesian legend names of the derived symbol names a plan keys (the
/// English side is the name itself).
const Map<String, String> kDrawingDerivedNamesId = {
  'Fire break tank': 'Tangki antara',
};

/// Indonesian names of the fixture plan codes (`WC water closet`); the
/// English side is the engine's `kFixturePlanCodeNames` value.
const Map<String, String> kDrawingFixtureNamesId = {
  'WC': 'kloset',
  'UR': 'urinal',
  'LAV': 'wastafel',
  'SH': 'pancuran',
  'BT': 'bak mandi',
  'KS': 'bak cuci dapur',
  'HB': 'kran taman',
  'FD': 'floor drain',
  'HYD': 'kotak hidran',
  'HR': 'hose reel',
};

/// Consultant-draft round I — the (Indonesian, English) legend name of each
/// FIXTURE symbol, keyed by its plan code (`FixtureSymbol.code`).
const Map<String, (String, String)> kDrawingFixtureSymbolNames = {
  'WC': ('Kloset', 'Water closet'),
  'UR': ('Urinal', 'Urinal'),
  'LAV': ('Wastafel', 'Lavatory'),
  'SH': ('Pancuran', 'Shower'),
  'BT': ('Bak mandi', 'Bathtub'),
  'KS': ('Bak cuci dapur', 'Kitchen sink'),
  'HB': ('Kran taman', 'Hose bibb'),
  'FIX': ('Titik alat', 'Fixture terminal'),
};

/// Consultant-draft round I — the (Indonesian, English) legend name of each
/// ELECTRICAL layout symbol, keyed by its G-003 code (`ElectricalSymbol.code`).
const Map<String, (String, String)> kDrawingElectricalSymbolNames = {
  'E-PNL': ('Panel', 'Panel'),
  'E-LT': ('Titik lampu', 'Lighting point'),
  'E-SO': ('Stop kontak', 'Socket outlet'),
  'E-M': ('Beban motor', 'Motor load'),
  'E-AC': ('Beban AC', 'HVAC load'),
  'E-H': ('Pemanas', 'Heater'),
  'E-EV': ('Pengisi EV', 'EV charger'),
  'E-W': ('Mesin las', 'Welding outlet'),
  'E-C': ('Kapasitor', 'Capacitor bank'),
  'E-UPS': ('UPS', 'UPS'),
  'E-LD': ('Titik beban', 'Load point'),
};

/// Consultant-draft round N-1 — the words an issued sheet prints the SAME
/// in every drawing language: device and standard abbreviations, starter
/// short codes, the riser function words (part of the pipe tag), cable and
/// pipe families, datums and marks, utilities and tag prefixes. A literal
/// made of these (and numbers / units) needs no table entry; the source
/// guard (`test/drawing_string_source_guard_test.dart`) reads this set.
const Set<String> kDrawingUntranslatedTokens = {
  // Devices / standards.
  'MCB', 'MCCB', 'ACB', 'RCD', 'RCBO', 'ELCB', 'SPD', 'ATS', 'COS', 'DOL',
  'VFD', 'REV', 'CT', 'kWh', 'UPS', 'PV', 'AHU', 'FCU', 'VAV', 'AC', 'PRV',
  'FDC', 'APAR', 'AAV', 'VTR', 'STR', 'HWR', 'CAP', 'STANDBY', 'div',
  'undiv', 'cap', 'tray', 'DF', 'VD', 'ADS', 'Icu', 'Ics', 'Ics100', 'Icw',
  'Iz', 'Zs', 'In', 'PE', 'N', 'L1', 'L2', 'L3',
  // Starter short codes.
  'star-delta', 'soft-start', 'pump',
  // Riser function words (the pipe tag's suffix).
  'GRAVITASI', 'BOOSTER', 'TRANSFER',
  // Cable / pipe families.
  'NYY', 'NYM', 'NYA', 'NYAF', 'FRC', 'BC', 'N2XSY', 'PVC', 'PPR', 'HDPE',
  'GIP', 'Cu', 'Al',
  // Datums / marks.
  'FFL', 'CL', 'DN', 'Ø', 'UP', 'NTS', '(auto)',
  // Utilities / tags.
  'PLN', 'PDAM', 'LVMDP', 'MVMDP', 'SDP', 'DB',
};

/// The unit / tag tokens [drawingUpper] never upper-cases (compared after the
/// token's surrounding punctuation is stripped).
const Set<String> kDrawingUnitTokens = {
  'mm', 'm', 'cm', 'km', 'mm2', 'm2', 'm3', 'L', 'l', 'L/s', 'l/s', 'L/min',
  'm/s', 'm3/h', 'm3/s', 'kPa', 'Pa', 'MPa', 'bar', 'kW', 'W', 'kVA', 'VA',
  'kVAr', 'kV', 'V', 'A', 'kA', 'Hz', 'h', 's', 'min', 'kg', 'psi', 'CMH',
  'CFM', 'BTU/h', 'PK', 'pt', '%',
  // Round N-2 — the electrical units the single-lines print.
  'kvar', 'kWp', 'Wp', 'WATT',
};

/// Upper-case [text] for a drawing title / header / caption, keeping every
/// unit token ([kDrawingUnitTokens]: `m` never becomes `M`), every token
/// carrying a digit (`DN50`, `600x600`, `Ø200`, `1:50`, `L/min/bar^0.5`) and
/// the diameter sign as written. Pure; idempotent.
String drawingUpper(String text) {
  final out = StringBuffer();
  final re = RegExp(r'\S+|\s+');
  for (final m in re.allMatches(text)) {
    final tok = m.group(0)!;
    if (tok.trim().isEmpty) {
      out.write(tok);
      continue;
    }
    final core = tok.replaceAll(RegExp(r'^[(\[,;:]+|[)\],;:.]+$'), '');
    final keep = kDrawingUnitTokens.contains(core) ||
        RegExp(r'\d').hasMatch(core) ||
        core.contains('Ø') ||
        core.contains('/bar');
    out.write(keep ? tok : tok.toUpperCase());
  }
  return out.toString();
}

String _fill(String t, Map<String, String> args) {
  var s = t;
  args.forEach((k, v) => s = s.replaceAll('{$k}', v));
  return s;
}

/// The drawing string table for one [language].
class DrawingStrings {
  final DrawingLanguage language;
  const DrawingStrings([this.language = kDefaultDrawingLanguage]);

  /// The table's (ID, EN) pair for [k], placeholders filled.
  (String, String) pair(DwgText k, [Map<String, String> args = const {}]) {
    final (id, en) = kDrawingText[k]!;
    return (_fill(id, args), _fill(en, args));
  }

  /// Compose a pair for a TITLE / HEADER: bilingual `ID / EN` (one side when
  /// both read the same), upper-case through [drawingUpper].
  String headerOf(String id, String en) => drawingUpper(switch (language) {
        DrawingLanguage.indonesian => id,
        DrawingLanguage.english => en,
        DrawingLanguage.bilingual =>
          id.toUpperCase() == en.toUpperCase() ? id : '$id / $en',
      });

  /// A title / table header / legend heading / caption.
  String header(DwgText k, [Map<String, String> args = const {}]) {
    final (id, en) = pair(k, args);
    return headerOf(id, en);
  }

  /// Compose a pair for a NAME (a legend row): sentence case kept,
  /// bilingual `Id / En`.
  String nameOf(String id, String en) => switch (language) {
        DrawingLanguage.indonesian => id,
        DrawingLanguage.english => en,
        DrawingLanguage.bilingual =>
          id.toLowerCase() == en.toLowerCase() ? en : '$id / $en',
      };

  /// A legend NAME row from the table ([nameOf]: bilingual `Id / En`).
  String nameOfKey(DwgText k) {
    final (id, en) = pair(k);
    return nameOf(id, en);
  }

  /// A NOTE line or callout (sentence case): bilingual prints Indonesian.
  String note(DwgText k, [Map<String, String> args = const {}]) {
    final (id, en) = pair(k, args);
    return language == DrawingLanguage.english ? en : id;
  }

  /// A CALLOUT (continuation mark, detail caption): the note rule, upper-case.
  String callout(DwgText k, [Map<String, String> args = const {}]) =>
      drawingUpper(note(k, args));

  /// A title-block row LABEL: one language (the 56 pt label cell holds one
  /// 7 pt word, never `PROYEK / PROJECT`). Round N-4b — a bilingual block
  /// prints the INDONESIAN label, the single-language rule every other
  /// value in the block (the counter, the notes) already follows; English
  /// only on an English set. Every Indonesian label fits the cell
  /// (`consultant_draft_n_test.dart`).
  String titleBlockLabel(DwgText k) {
    final (id, en) = pair(k);
    return language == DrawingLanguage.english ? en : id;
  }

  /// Round N-3 — a plan component's word in riser BODY text (a node tag,
  /// the note rule: Indonesian when bilingual). [en] is a derived English
  /// name (`Fire break tank`); its Indonesian side is the plan legend's.
  String componentNote(NodeComponent c, {String? en}) {
    final english = en ?? c.label;
    if (language == DrawingLanguage.english) return english;
    return kDrawingDerivedNamesId[english] ??
        (en != null && en != c.label ? english : kDrawingComponentNamesId[c]!);
  }

  /// Round N-4 — a STAMP (an on-sheet warning): bilingual prints
  /// `ID / EN` (every reader must see it), else one language. Sentence case
  /// kept.
  String stamp(DwgText k, [Map<String, String> args = const {}]) {
    final (id, en) = pair(k, args);
    return switch (language) {
      DrawingLanguage.indonesian => id,
      DrawingLanguage.english => en,
      DrawingLanguage.bilingual => '$id / $en',
    };
  }

  /// Round N-4 — the index of a centreline label's drop clause (` drop
  /// 1.20 m` / ` turun 1.20 m`, either language), or -1.
  static int dropClauseIndex(String label) {
    final (id, en) = kDrawingText[DwgText.tagDrop]!;
    var best = -1;
    for (final w in {id.split(' ').first, en.split(' ').first}) {
      final i = label.indexOf(' $w ');
      if (i >= 0 && (best < 0 || i < best)) best = i;
    }
    return best;
  }

  /// Round N fix (2026-11-28) — the name of [s] in an SLD-family legend
  /// MEANING (the note rule: Indonesian when bilingual), where a riser /
  /// single-line legend prints one language beside its code.
  String serviceNote(ServiceType s) {
    final (id, en) = kDrawingServiceNames[s]!;
    return language == DrawingLanguage.english ? en : id;
  }

  /// The legend name of [s].
  String serviceName(ServiceType s) {
    final (id, en) = kDrawingServiceNames[s]!;
    return nameOf(id, en);
  }

  /// The legend name of a plan symbol whose English name is [en] (a
  /// component's label or a derived name) for component [c].
  ///
  /// Round N fix (2026-11-28) — a component's own name reads the ONE legend
  /// entry G-003 prints ([kDrawingComponentLegendNamesEn]), so a plan legend
  /// and the master legend name a symbol alike; only a DERIVED name ([en]
  /// differing from both, `Fire break tank`) is printed as given.
  String componentName(NodeComponent c, {String? en}) {
    final legend = kDrawingComponentLegendNamesEn[c] ?? c.label;
    final derived = en != null && en != c.label && en != legend;
    final english = derived ? en : legend;
    final id = kDrawingDerivedNamesId[english] ??
        (derived ? english : kDrawingComponentNamesId[c]!);
    return nameOf(id, english);
  }

  /// A fixture code's name in the legend's code NOTE (`WC kloset`): the
  /// note rule, Indonesian when bilingual.
  String fixtureName(String code, String en) =>
      language == DrawingLanguage.english
          ? en
          : (kDrawingFixtureNamesId[code] ?? en);

  /// Consultant-draft round I — the legend row name of the fixture symbol
  /// with plan [code] ([kDrawingFixtureSymbolNames]).
  String fixtureSymbolName(String code) {
    final (id, en) = kDrawingFixtureSymbolNames[code]!;
    return nameOf(id, en);
  }

  /// Consultant-draft round I — the legend row name of the electrical
  /// symbol with G-003 [code] ([kDrawingElectricalSymbolNames]).
  String electricalSymbolName(String code) {
    final (id, en) = kDrawingElectricalSymbolNames[code]!;
    return nameOf(id, en);
  }

  /// Is [name] the code note's name of fixture [code] in ANY language?
  static bool isFixtureName(String code, String name, String en) =>
      name == en || name == kDrawingFixtureNamesId[code];
}
