/// Shared, pure (Flutter-free) geometry for a PROFESSIONAL electrical
/// single-line drawing — the drafter-grade content rendered identically by the
/// PDF (`electrical_pdf_export.dart`) and DXF (`electrical_dxf_export.dart`)
/// exporters. The electrical analogue of the mechanical single-line's drafter
/// chrome: instead of an anonymous box per panel, every panel is drawn as a real
/// distribution-board single-line — incomer breaker → busbar → one ROW per
/// outgoing way carrying its breaker (rating / poles / curve), cable
/// (family + cores × CSA), load name, phase and design current Ib, with feeders
/// routed down a right-hand channel to the sub-panel they supply.
///
/// The builder emits primitives in a single y-DOWN "drawing space"; each format
/// fits/flips them into its own page. Keeping ONE geometry here guarantees the
/// PDF and DXF agree and lets the layout be unit-tested without any output
/// encoding. Zero Flutter imports.
library;

import 'dart:math' as math;

import '../electrical/advanced_study.dart'
    show
        gensetAdsFloorFor,
        gensetStartFloorFor,
        serviceArrangementOf,
        serviceMvProtection,
        serviceSectionOfRoot,
        serviceTransformer;
import '../electrical/cable_family.dart'
    show defaultCableFamily;
import '../electrical/containment.dart'
    show
        ConduitSpec,
        ContainmentRoute,
        effectiveInstallMethod,
        fieldCablesOf,
        routeForInstallMethod,
        sizeConduit;
import '../electrical/control/starter.dart'
    show StarterType, effectiveStarterType;
import '../electrical/earthing.dart'
    show EarthingSystemInfo, groupedConductorMakeup;
import '../electrical/fault.dart' show serviceCapacityFraction;
import '../electrical/genset_backup.dart'
    show gensetBackupDemandVa, gensetBackupDemandW, isEssentialByName;
import '../electrical/load_kind.dart' show LoadKind;
import '../electrical/metering.dart' show MeteringKind, meterFor;
import '../electrical/model.dart';
import '../electrical/panel_results.dart';
import '../electrical/power_factor.dart'
    show capacitorBanksToProcure, installedCapacitorBanks;
import '../electrical/power_oneline.dart';
import '../electrical/results.dart' show BreakerResult, BusbarResult;
import '../electrical/sources.dart'
    show
        BatteryChemistry,
        BatteryChemistryInfo,
        GeneratorMode,
        kGeneratorPf,
        GeneratorSource,
        sizeGenerator,
        sizeBattery;
import '../electrical/supply_design.dart'
    show isDeclaredMvService, mvVoltageV, serviceSections;
import '../geometry/building.dart' show BuildingLevels, MountingHeights;
import '../standards/puil.dart'
    show BreakerCurve, BreakerClass, BreakerClassCode;
import '../units.dart' show ApparentPower, Current, Length, Power;
import 'drawing_chrome.dart' show helveticaTextWidth;
import 'drawing_strings.dart';
import 'number_format.dart' show groupThousands, signedElevationText;
import 'plan_symbols.dart' show planLengthLabel;
import 'power_oneline_text.dart'
    show powerOneLineLabelText, powerOneLineSubText;
import 'report_strings.dart' show ReportStrings;
import 'sld_sheet.dart';

// The drawing-primitive types (SldSheet / SldPrim / SldLine / SldRect /
// SldLabel / SldCircle / SldLegendEntry / SldWeight / SldRole) now live in the
// discipline-neutral `sld_sheet.dart`; re-exported so existing importers of this
// file (the PDF/DXF exporters, the canvas painter) keep their single import.
export '../electrical/panel_results.dart'
    show kIncomerOverRangeToken, incomerOverRangeSuffix;
export 'sld_sheet.dart';

// ── Block geometry (drawing units) ───────────────────────────────────────────
// The block widened 920 -> 948 (+28) to give the DEVICE column room for the
// per-device breaking-capacity (kA, N9) + the socket-way RCD token (N10) that
// now ride the breaker cell; the columns after DEVICE all shift +28 so their
// widths are unchanged (golden rule 5: same geometry, all renderers follow).
const double _blockW = 948;
const double _headerH = 46;
const double _rowH = 20;
const double _bodyPad = 12;
const double _gapY = 46;
const double _indent = 64; // per feeder-depth level
const double _busX = 44; // bus offset inside a block
const double _brW = 15; // breaker symbol
const double _brH = 10;

// Aligned panel-schedule COLUMNS (x offset within the block) — the real BRI
// `Diagram Panel` layout: GRUP | DEVICE | PENGHANTAR | DAYA | KETERANGAN, then
// the R / S / T per-phase loading band on the right.
// Round 14 (drafting-visual-8) — 89, not 92: the bold 7-pt 'GRUP' head is
// 2.889 em = 20.2 wide, so at 92 it ran to 112.2, past the DEVICE rule at
// _colDevice - 6 = 110 (the rule struck through its 'P'). At 89 it ends at
// 109.2, and the row breaker symbol (bx + 28 .. + _brW = 87) still clears it.
const double _colGrup = 89; // way no (W1) — clears the breaker stub + symbol
const double _colDevice = 116; // breaker (MCB 16A 1ph[ 16kA][ · RCD 30mA A])
const double _colPenghantar =
    252; // conductor + conduit + length (NYY 4x6 · 22 m)
const double _colDaya = 474; // connected load (DAYA, W/kW)
const double _colKeterangan = 534; // load name / -> sub-panel
// The R / S / T per-phase loading band: THREE EQUAL ruled cells spanning from
// the band's left divider to the grid's right edge (where the row rules stop).
// Equal thirds matter — the three cells hold the same kind of figure, so an
// odd one out (the T cell used to run to the grid edge at twice the width of
// R and S) throws the whole band off its own column heads.
const double _phaseBandL = 748; // divider left of the R cell
const double _phaseBandR = _blockW - 8; // grid right edge (row-rule end)
const double _phaseCellW = (_phaseBandR - _phaseBandL) / 3;
const double _cellRL = _phaseBandL, _cellRR = _phaseBandL + _phaseCellW;
const double _cellSL = _cellRR, _cellSR = _phaseBandL + 2 * _phaseCellW;
const double _cellTL = _cellSR, _cellTR = _phaseBandR;

/// CENTRE a short numeric figure in a ruled cell. Every text column is
/// left-anchored (the BRI `Diagram Panel` convention for prose cells), but the
/// R/S/T phase-loading band is a run of narrow ruled BOXES — a left-anchored
/// current figure hugs its divider and reads as mis-set. Centring is done here
/// with build-time arithmetic (estimated glyph advance ~0.5 em, within a pixel
/// for these short digit strings) so the ONE geometry stays authoritative and
/// every renderer (canvas / PDF / DXF) agrees — no renderer re-measures text.
double _centredInCell(double leftX, double rightX, String text, double size) =>
    (leftX + rightX) / 2 - text.length * size * 0.25;

String _num(double v) =>
    v == v.roundToDouble() ? v.toInt().toString() : v.toStringAsFixed(1);

/// Round 20 (drafting-visual-4-7) — a CURRENT figure in a ruled schedule
/// column (the R/S/T cells, the TOTAL phase totals, the header / TOTAL
/// demand currents): ONE fixed 0.1 A precision, so '13.0' sits beside '14.8'
/// instead of a bare '13' that reads as a differently rounded quantity.
String _amps(double v) => v.toStringAsFixed(1);

/// Round 20 (drafting-visual-4-4) — whether any primitive is drawn in the
/// ESSENTIAL role: the overview / riser legend keys 'Essential' only when the
/// sheet shows an essential board or feeder.
///
/// Fix round 3 (S3, 2026-11-13) — DRAWN means linework: an essential board
/// box, feeder or bus. A note printed in the essential (red) ink — the
/// supply-capacity warning 'DEMAND > DECLARED ...' — is not an essential
/// supply, so a house with no essential board or genset never keys one.
bool _anyEssentialPrim(List<SldPrim> prims) =>
    prims.any((p) => p is! SldLabel && _anyRolePrim([p], SldRole.essential));

/// Round 34 (electrical-drawings-4-overview-legend-keys-unprinted) — whether
/// any primitive is drawn in [role]: a legend keys only what is printed.
/// Round 40 — the device-rating mark after a printed kA: `!` when the
/// specified breaking capacity [ka] is below the bus prospective fault
/// [busFaultKa] (the fault study's `breaking-capacity-inadequate`), ` Ics100`
/// when Icu covers it but the class's service capacity (Ics = fraction × Icu,
/// IEC 60947-2) does not (`service-capacity-inadequate`), else nothing.
String _kaMark(double ka, BreakerClass cls, double? busFaultKa) {
  if (busFaultKa == null || busFaultKa <= 0) return '';
  if (ka + 1e-9 < busFaultKa) return '!';
  final ics = serviceCapacityFraction[cls] ?? 1;
  if (ka * ics + 1e-9 < busFaultKa) return ' Ics100';
  return '';
}

/// Round 40 — the bottom of a side-source node: the lower of its glyph
/// bottom and its last label's baseline plus descent (0.3 em), so a lead
/// routed below the stack never strikes printed text.
double _sideNodeTextBottom(
        double glyphBottom, double lastBaseline, double size) =>
    math.max(glyphBottom, lastBaseline + 0.3 * size);

bool _anyRolePrim(List<SldPrim> prims, SldRole role) =>
    prims.any((p) => switch (p) {
          SldLine(role: final r) => r == role,
          SldRect(role: final r) => r == role,
          SldLabel(role: final r) => r == role,
          SldCircle(role: final r) => r == role,
        });

/// Round 34 — the legend wording of the source chain: 'MV' only when an MV
/// service is declared (an LV direct service draws no MV element).
String _sourceLegendText(ElectricalProject project, DrawingStrings t) =>
    t.note(isDeclaredMvService(project)
        ? DwgText.elLgSourceMv
        : DwgText.elLgSource);

/// Consultant-draft round N-2 — the composed strings an SLD-family sheet
/// both PRINTS and TESTS with a legend trigger, built once from the drawing
/// string table: the body prints these and the legend's triggers are built
/// from the same strings ([RegExp.escape]), so a translated body can never
/// stop triggering its legend row.
class _SldTokens {
  final DrawingStrings t;
  const _SldTokens(this.t);

  /// The TOTAL footer's lead word.
  String get total => t.note(DwgText.elTotal);

  /// `TERPASANG / CONNECTED` (bilingual) — the footer's connected heading.
  String get connected => t.header(DwgText.elConnected);

  /// `KEBUTUHAN / DEMAND` (bilingual) — the footer's demand heading.
  String get demand => t.header(DwgText.elDemandHead);

  /// A whole-current revenue meter's token (`kWh direct` / `kWh langsung`).
  String get kwhDirect => t.note(DwgText.elKwhDirect);

  /// The TOTAL footer's legend code (`TERPASANG / KEBUTUHAN`).
  String get totalsCode =>
      '${t.note(DwgText.elConnected)} / ${t.note(DwgText.elDemandHead)}';

  /// Matches a printed TOTAL footer.
  RegExp get totalRow => RegExp(
      '^${RegExp.escape(total)}.* ${RegExp.escape(connected)} ');

  /// Matches a printed whole-current meter token.
  RegExp get kwhDirectOnly => RegExp('^${RegExp.escape(kwhDirect)}\$');
}

/// Round N-2 — a cable family's legend meaning in the drawing language
/// (the one table, `kDrawingCableFamilyDescriptions`; one language).
String _cableFamilyMeaning(String family, DrawingStrings t) {
  final (id, en) = drawingCableFamilyDescription(family);
  return t.language == DrawingLanguage.english ? en : id;
}

/// Round N-2 — a solved system's phase label in the drawing language.
String _systemLabel(ElectricalSystem s, DrawingStrings t) => t.note(
    s.isThreePhase ? DwgText.elSystem3ph : DwgText.elSystem1ph);

/// Round N-2 — a genset mode's label in the drawing language.
String _gensetModeLabel(GeneratorMode m, DrawingStrings t) => t.note(
    m == GeneratorMode.prime
        ? DwgText.elGenModePrime
        : DwgText.elGenModeStandby);

/// Round N-2 — the sheet's supply note (`3-phase  400V  demand ...`).
String _supplyNoteOf(SupplySummary s, DrawingStrings t) =>
    t.note(DwgText.elSupplyNote, {
      'system': _systemLabel(s.system, t),
      'v': _num(s.voltage.volts),
      'kw': _num(s.demandW / 1000),
      'kva': _num(s.demandVa.inKilovoltAmperes),
    });

/// A connected-load (DAYA) figure: `W` under 1 kW, else `kW`.
String _watts(double w) => w >= 1000 ? '${_num(w / 1000)}kW' : '${_num(w)}W';

/// The DAYA cell figure in the Indonesian DIAGRAM-PANEL convention: integer
/// WATT with a DOT thousands separator + ` WATT` (e.g. 4400 -> `4.400 WATT`,
/// 190 -> `190 WATT`, 52871 -> `52.871 WATT`). Rounds to the nearest watt.
String _wattsId(double w) => '${groupThousands(w)} WATT';

/// Drawing review F8 (2026-11-13) — the WATT figure a way's DAYA cell prints
/// (rounded to the watt, as [_wattsId] prints it), or 0 when the cell prints
/// '-' / kvar (a feeder of no load, a spare, a capacitor bank). The TOTAL
/// line's CONNECTED figure is the sum of exactly these, so the column adds up.
double _dayaPrintedW(ElectricalCircuitResult c) =>
    c.loadKind == LoadKind.capacitor || c.connectedWOrLoad <= 0
        ? 0
        : c.connectedWOrLoad.roundToDouble();

/// Drawing review F8 — the way's demand factor as the solve applied it: its
/// diversified [ElectricalCircuitResult.loadW] over the connected input the
/// DAYA cell prints (a ratio of two solved figures, never a re-derivation).
/// Null where the cell carries no WATT figure.
double? _wayDemandFactor(ElectricalCircuitResult c) {
  if (_dayaPrintedW(c) <= 0) return null;
  return c.loadW / c.connectedWOrLoad;
}

/// A factor with up to two decimals, trailing zeros trimmed (0.7, 0.75, 1).
String _factor(double v) {
  final t = v.toStringAsFixed(2);
  return t.contains('.') ? t.replaceFirst(RegExp(r'\.?0+$'), '') : t;
}

/// The KETERANGAN marker for a way's demand factor: ' (STANDBY)' for a way
/// the solve carries at 0 (excluded from the demand), ' DF 0.7' for any
/// other factor that is not 1, else '' (a factor-1 way is byte-identical).
String _dfMark(ElectricalCircuitResult c) {
  final df = _wayDemandFactor(c);
  if (df == null) return '';
  if (df.abs() < 1e-9) return ' (STANDBY)';
  if ((df - 1).abs() < 5e-3) return '';
  return ' DF ${_factor(df)}';
}

/// The ASCII control / starter token for a way's [StarterType] (BRI `Diagram
/// Panel` motor-control convention: DOL / VSD / star-delta). ASCII-only — never
/// the model's own `Y-D` label (the unicode would tofu in the goldens/exports).
String _starterCode(StarterType s) => switch (s) {
      StarterType.dol => 'DOL',
      StarterType.starDelta => 'star-delta',
      StarterType.reversing => 'REV',
      StarterType.softStarter => 'soft-start',
      StarterType.vfd => 'VFD',
      StarterType.ats => 'ATS',
      StarterType.pump => 'pump',
    };

/// The KETERANGAN meaning of a [_starterCode] token (drafting-8).
String _starterMeaning(StarterType s, DrawingStrings t) => t.note(switch (s) {
      StarterType.dol => DwgText.elStarterDol,
      StarterType.starDelta => DwgText.elStarterStarDelta,
      StarterType.reversing => DwgText.elStarterReversing,
      StarterType.softStarter => DwgText.elStarterSoft,
      StarterType.vfd => DwgText.elStarterVfd,
      StarterType.ats => DwgText.elStarterAts,
      StarterType.pump => DwgText.elStarterPump,
    });

String _curveCode(BreakerCurve c) => switch (c) {
      BreakerCurve.b => 'B',
      BreakerCurve.c => 'C',
      BreakerCurve.d => 'D',
    };

String _classCode(BreakerClass c) => c.code;

/// A breaker label like `MCB C16A/1P` — the curve-led form (kept for the
/// incomer sub-line + the device legend so the trip curve stays surfaced).
///
/// The trip-curve letter is emitted ONLY for MCBs. A moulded-case breaker is
/// specified by frame / trip / breaking capacity, NOT by a fixed B/C/D
/// characteristic, so `MCCB C160A/4P` is not a valid designation — an MCCB reads
/// `MCCB 160A/4P` (N12).
String breakerLabel(BreakerResult b, int poles) {
  final curve = b.deviceClass.hasTripCurve ? _curveCode(b.curve) : '';
  return '${_classCode(b.deviceClass)} $curve'
      '${_num(b.ratingA.amperes)}A/${poles}P';
}

/// A panel-SCHEDULE breaker label leading with rating + phase count, e.g.
/// `MCB 16A 1ph` / `MCCB 40A 3ph` — the real Indonesian DIAGRAM PANEL form
/// (rating + phase first; the trip curve is secondary, surfaced via the incomer
/// sub-line + legend). `poles` is the way's pole count (1 or 3). ASCII-safe
/// (`ph`, not the unicode phase glyph) so it never renders as tofu.
///
/// E8b: a SINGLE-PHASE FEEDER leaving a three-phase board is specified by its
/// POLE count, not its phase count — the device is a 2-pole (L + N) breaker, the
/// same `2P` the overview node already prints. [twoPole] switches that one case
/// to `MCCB 80A 2P`; every ordinary single-phase FINAL way keeps `1ph`.
String breakerScheduleLabel(BreakerResult b, int poles,
        {bool twoPole = false}) =>
    '${_classCode(b.deviceClass)} ${_num(b.ratingA.amperes)}A '
    '${twoPole ? '2P' : '${poles}ph'}';

/// The per-phase (R / S / T) loading strings for a way carrying line current
/// [ib]: a single-phase way loads only its assigned line; a three-phase way
/// loads all three (balanced). Empty string = no load on that line.
(String, String, String) _phaseLoading(PhaseAssignment phase, String ib) =>
    switch (phase) {
      PhaseAssignment.l1 => (ib, '', ''),
      PhaseAssignment.l2 => ('', ib, ''),
      PhaseAssignment.l3 => ('', '', ib),
      PhaseAssignment.threePhase => (ib, ib, ib),
    };

/// A PVC conduit size (mm) derived from the conductor — a ~40 % fill general-
/// practice estimate (// VERIFY, NOT an SNI clause; the model carries no conduit
/// field). Returns null for large feeders (beyond the conduit range — they run
/// on tray / cable-ladder; the schedule then prints an explicit `tray` route
/// token instead, H6). A 3-phase run (5-core) bumps up one trade size for the
/// extra cores.
///
/// E2/E8c: the CSA ladder alone could name a PHYSICALLY IMPOSSIBLE conduit (a
/// 5×70 mm² run does not go into 50 mm), so the ladder pick is now checked
/// against the containment module's OWN geometry — `sizeConduit` (estimated
/// cable OD vs the standard bores at the `conduitFillSingle` limit), imported,
/// not re-derived — and RAISED to whatever that fill check demands. The result
/// is therefore never smaller than the ladder (so a run whose ladder pick
/// already satisfies the fill stays byte-identical) and never smaller than the
/// physics. When the cable does not fit the largest standard conduit at all,
/// null is returned ⇒ the row prints `tray`, agreeing with the containment
/// study instead of contradicting it.
int? _conduitMm(double csaMm2, bool threePhase) {
  final base = csaMm2 <= 4
      ? 20
      : csaMm2 <= 10
          ? 25
          : csaMm2 <= 16
              ? 32
              : csaMm2 <= 35
                  ? 40
                  : csaMm2 <= 70
                      ? 50
                      : 0;
  if (base == 0) return null;
  final ladder = (!threePhase || base >= 50)
      ? base
      : switch (base) { 20 => 25, 25 => 32, 32 => 40, 40 => 50, _ => base };
  final fill = _conduitFromSpec(sizeConduit(csaMm2, threePhase ? 5 : 3));
  // No standard conduit holds the cable ⇒ tray (never a fabricated size).
  if (fill == null) return null;
  return math.max(ladder, fill);
}

/// The conduit trade size (mm) a containment [ConduitSpec] actually issues, or
/// null when even the largest standard conduit is over the single-cable fill
/// limit (⇒ the run is a tray/ladder run, not a conduit run). Shared by the
/// fill-aware fallback above and the study-fed token below so the two can never
/// disagree about what "no conduit" means.
int? _conduitFromSpec(ConduitSpec spec) =>
    spec.issuesConduit ? spec.conduitSizeMm.round() : null;

/// A cable label like `NYM 3x2.5` — the family from the circuit's explicit
/// [ElectricalCircuit.cableType] when set, else the conventional default for its
/// load kind ([defaultCableFamily]: NYM for final circuits, NYY otherwise) so a
/// drawing always names a real cable construction, never the bare conductor
/// material.
///
/// G5 — [cores] is the REAL conductor count the sizing already resolved
/// (`ElectricalCircuitResult.grounding.cores` = live cores + neutral (when the
/// circuit has one) + PE), so a 3-phase way with NO neutral (a motor: 3L+PE)
/// labels `4x`, one with a neutral `5x`, and a 1-phase way `3x` (L+N+PE) — the
/// same count the containment study sizes the conduit from
/// (`cableOuterDiameterMm(csa, grounding.cores)`), so the label can no longer
/// contradict the containment basis printed beside it.
///
/// Null [cores] keeps the drawing convention (3 for 1-phase, 5 for 3-phase) for
/// callers with no sized grounding to hand ⇒ byte-identical.
///
/// CONVENTION: this label is the earth-IN-the-cable form. Where the drawing
/// prints the protective earth as a SEPARATE conductor (`+ NYA/BC <csa> mm2`,
/// the BRI schedule convention), callers go through [_cableSpecWithEarth],
/// which passes `cores - 1` so the PE is never specified twice.
///
/// Round 19 (electrical-parity-2-cable-makeup-label-vs-bom) — the conductor
/// MAKE-UP, not just the count: `sizeGrounding` reduces the PE (and may reduce
/// the neutral) once the phase conductor exceeds 16 mm², and the BOM orders
/// that make-up (`NYY 4×35 + 16 mm²`). Passing the solved [peCsaMm2] /
/// [neutralCsaMm2] groups equal conductors exactly as `sizeGrounding` does,
/// ASCII-safe: `NYY 4x35+16` (never `5x35` — that is 19 mm² of copper per
/// metre the take-off does not buy, and a PE the ADS check never saw). Absent
/// or equal to the phase section ⇒ `NYY 5x16` (byte-identical).
String cableLabel(ElectricalCircuit? circuit, double csaMm2, bool threePhase,
    {int? cores, double? peCsaMm2, double? neutralCsaMm2}) {
  final family = resolvedCableFamily(circuit);
  final n = (cores != null && cores > 0) ? cores : (threePhase ? 5 : 3);
  final live = threePhase ? 3 : 1;
  final hasPe = peCsaMm2 != null && peCsaMm2 > 0;
  final hasNeutral = n - live - (hasPe ? 1 : 0) >= 1;
  final pe = hasPe ? peCsaMm2 : csaMm2;
  final neutral =
      (neutralCsaMm2 != null && neutralCsaMm2 > 0) ? neutralCsaMm2 : csaMm2;
  final conductors = <double>[
    for (var i = 0; i < live; i++) csaMm2,
    if (hasNeutral) neutral,
    if (hasPe) pe,
  ];
  if (conductors.length != n || conductors.every((c) => c == csaMm2)) {
    return '$family ${n}x${_num(csaMm2)}';
  }
  final makeup =
      groupedConductorMakeup(conductors, _num, times: 'x', separator: '+');
  return '$family $makeup';
}

/// Round 19 (electrical-parity-2-board-demand-current-undiversified) — a
/// board's demand CURRENT as printed beside its diversified kW: a diversified
/// board prints the diversified worst-phase current (the basis its feeder is
/// judged on) and labels the undiversified sizing current
/// (`15.8A div (max ph 17.5A undiv)`); a board with no diversity prints the
/// one figure exactly as before (`17.5A`).
String _boardDemandCurrent(ElectricalPanelResult p) {
  final undiv = _amps(p.demandCurrent.amperes);
  if (!p.isDiversified) return '${_amps(p.demandCurrent.amperes)}A';
  final div = _amps(p.diversifiedDemandCurrent.amperes);
  return '${div}A div (max ph ${undiv}A undiv)';
}

/// The full PENGHANTAR conductor label WITH its unit and parallel-run count:
/// `NYY 5x16 mm2` for a single cable, `2x(NYY 5x185 mm2)` when the sizer
/// paralleled [runs] cables per phase ([CableResult.runsPerPhase]). A paralleled
/// way pulls N complete cables (and the containment issues N conduits), so a
/// label naming ONE cable under-states the take-off by N. [cores] is
/// `grounding.cores` — live + neutral + PE, i.e. the PE travels INSIDE the
/// cable, exactly as the earthing model sizes it and the BOM procures it — so
/// no separate earth conductor is appended (that would specify the PE twice,
/// audit 2026-10 reports-2 / drafting-1). The ONE notation the board schedule,
/// the overview/riser feeder labels, the live canvas feeder label and the
/// inspector all print, so the formats can never disagree with the take-off.
/// Null / <= 1 [runs] ⇒ exactly `${cableLabel(...)} mm2` (byte-identical).
String cableRunLabel(ElectricalCircuit? circuit, double csaMm2, bool threePhase,
    {int? cores, int? runs, double? peCsaMm2, double? neutralCsaMm2}) {
  final single =
      '${cableLabel(circuit, csaMm2, threePhase, cores: cores, peCsaMm2: peCsaMm2, neutralCsaMm2: neutralCsaMm2)} mm2';
  return (runs != null && runs > 1) ? '${runs}x($single)' : single;
}

/// The cable family a circuit's label/legend should show: its explicit
/// `cableType` when set, else the convention default for its load kind.
String resolvedCableFamily(ElectricalCircuit? circuit) =>
    (circuit?.cableType != null && circuit!.cableType!.isNotEmpty)
        ? circuit.cableType!
        : defaultCableFamily(circuit?.loadKind);

/// The board's METERING token on the schedule header (N11, Round 15
/// elec-props-3-ct-token-two-ladders): driven by the ONE metering spec the
/// advanced study prints ([meterFor] — its CT primary ladder, its revenue
/// accuracy class, its direct-metering limit), so the schedule and the study
/// can never name two different CT ratios / classes for the same board:
/// `CT <ratio>A cl.<class>` when CT-operated, else `kWh direct`.
String _ctLabel(double meteringA, _SldTokens tok) {
  final spec = meterFor(Current(meteringA));
  if (spec.metering == MeteringKind.direct) return tok.kwhDirect;
  return 'CT ${spec.ctRatio}A cl.${spec.ctClass}';
}

/// Resolve the per-device breaking-capacity figure (Icu, kA) to print on a
/// panel's incomer sub-line + every DEVICE cell (N9): (1) the explicit
/// [icuByPanelId] map — the fault study's CHOSEN standard Icu rating — when it
/// carries this panel; else (2) the busbar-withstand prospective fault at this
/// bus (present whenever the Fold-1 withstand ran — the app + dev tool default
/// 16 kA); else (3) the project-wide origin fault level. Returns null when NONE
/// is known (⇒ no kA appended, byte-identical). A device must be selected so its
/// Icu >= the prospective fault at the bus (IEC 60947-2 / 60898-1) — // VERIFY
/// (device-selection rule, not an SNI/PUIL clause) — so the figure reads as the
/// minimum breaking capacity whether it is the chosen rating or the raw fault.
double? _panelIcuKa(
  String panelId,
  ElectricalPanelResult p,
  ElectricalProject project,
  Map<String, double>? icuByPanelId,
) {
  final mapped = icuByPanelId?[panelId];
  if (mapped != null) return mapped;
  final w = p.busbar.withstand?.faultKa;
  if (w != null && w > 0) return w;
  final origin = project.originFaultLevelA;
  if (origin != null && origin.amperes > 0) return origin.amperes / 1000;
  return null;
}

/// Build the professional single-line for [project] / [result]. Pure geometry.
///
/// When [onlyPanelId] is set, emit JUST that one panel's board schedule
/// (re-origined to (0,0), no feeder channel, bounds tightened to the block) —
/// the per-panel DETAIL filter the interactive canvas paints as its deep-zoom
/// LOD. Null ⇒ the full multi-panel single-line (byte-identical to before).
///
/// [breakerIcuKaByPanelId] maps a panel id → the prospective-fault-derived
/// breaking capacity (Icu, kA) at that board (the app feeds it from the fault
/// study — see the class doc). When a panel resolves a kA it is appended
/// (` <n>kA`, integer when whole else one decimal) to that panel's INCOMER
/// sub-line breaker notation AND to each way's DEVICE cell (a way's required Icu
/// equals the prospective fault at its board, so one figure applies to all its
/// devices). Null / empty / a missing panel ⇒ NOTHING appended (byte-identical);
/// the kA is NEVER fabricated here.
///
/// [breakerKaByCircuitId] (E1) maps a CIRCUIT id → that way's OWN device
/// breaking capacity (the fault study's `fault.circuits[id].breakerKa`, snapped
/// to the ladder of the way's own device class). A panel map is one figure for
/// the whole board — the INCOMER's frame ladder — so a board with an MCCB
/// incomer stamped `16kA` on its MCB ways, a rating no MCB is built to. When
/// this map carries the way, it WINS for that way's DEVICE cell; the panel map
/// stays the fallback (and still drives the INCOMER sub-line), so an existing
/// caller that passes only the panel map is byte-identical.
///
/// [containmentByCircuitId] (E2/E8c) maps a CIRCUIT id → the containment
/// study's own `ConduitSpec` for that run. When present, the PENGHANTAR cell
/// prints the STUDY's conduit trade size (or `tray` when the cable exceeds the
/// largest standard conduit at the study's fill limit) instead of the local CSA
/// ladder, so the schedule and the containment take-off can never contradict
/// each other on the same run. Absent ⇒ the (now fill-aware) ladder.
///
/// Round 43 (elec-drawings-6-schedule-silent-on-iz-below-in-and-ads-fail) —
/// [adsFailedCircuitIds] (the fault study's ways with `adsOk == false`,
/// [adsFailedCircuitIdsOf]) marks each such row ` Zs!` in KETERANGAN; a way
/// whose conductor cannot meet `Iz ≥ In` (`CableResult.ampacityReached`
/// false — the `cable-ampacity-inadequate` ERROR) is marked ` Iz!` from the
/// result alone. Both join the legend only when printed. Null / clean ⇒
/// byte-identical.
SldSheet buildElectricalSld({
  required ElectricalProject project,
  required ElectricalSystemResult result,
  String? onlyPanelId,
  Map<String, double>? breakerIcuKaByPanelId,
  Map<String, double>? breakerKaByCircuitId,
  Map<String, ConduitSpec>? containmentByCircuitId,
  ({int lo, int hi})? wayRange,
  Set<String>? adsFailedCircuitIds,
  ({int first, int last})? totalSheets,
  DrawingLanguage language = kDefaultDrawingLanguage,
}) {
  // Consultant-draft round N-2 — every word the schedule prints comes from
  // the drawing string table in [language] (one language per cell: the
  // columns have fixed widths); the legend triggers read [tok].
  final t = DrawingStrings(language);
  final tok = _SldTokens(t);
  final modelById = {for (final p in project.panels) p.id: p};
  final circuitById = <String, ElectricalCircuit>{
    for (final p in project.panels)
      for (final c in p.circuits) c.id: c,
  };

  // Feeder depth: a panel's depth = its parent's depth + 1 (root = 0). Parent =
  // the panel whose circuit feeds it; root-first [order] guarantees parents are
  // seen first, so a single forward pass suffices.
  final parentOf = <String, String>{};
  for (final parent in project.panels) {
    for (final c in parent.circuits) {
      final child = c.feedsPanelId;
      if (child != null) parentOf[child] = parent.id;
    }
  }
  final depth = <String, int>{};
  for (final id in result.order) {
    final p = parentOf[id];
    depth[id] = p == null ? 0 : (depth[p] ?? 0) + 1;
  }

  // Single-panel filter: lay only the requested panel, at depth 0 (origin).
  final order = onlyPanelId == null
      ? result.order
      : [
          for (final id in result.order)
            if (id == onlyPanelId) id
        ];

  final prims = <SldPrim>[];
  // Round 34 (electrical-drawings-4-detail-schedule-no-essential-mark) — the
  // SAME essential set the overview / riser / layout colour red: a board on
  // the genset-backed supply is marked on its own schedule too.
  final essential = essentialPanelIds(project, result);
  var anyEssential = false;
  final usedCurves = <BreakerCurve>{};
  final usedClasses = <BreakerClass>{};
  final usedFamilies = <String>{};
  // Whether any device carried a breaking capacity (N9) / any board drew a
  // metering cluster (N11) — drives the matching KETERANGAN legend entries.
  var anyIcuKa = false;
  var anyMetering = false;
  var anySubmeter = false;
  // drafting-8: the row tokens actually printed (starter / RCD / conduit /
  // tray), so the KETERANGAN keys every abbreviation the schedule uses.
  final usedStarters = <StarterType>{};
  var anyRcd = false;
  var anyRcdS = false;
  var anyConduit = false;
  var anyTray = false;

  // Lay panels top-to-bottom (root-first), indented by depth. Record each box +
  // each way's anchor so feeders can be routed afterward.
  final boxTop = <String, ({double x, double y})>{};
  final boxBottom = <String, double>{};
  // way feeder anchors: childPanelId -> (right edge x, row y) of the feeding way.
  final feederFrom = <String, ({double x, double y})>{};

  var cursorY = 0.0;
  for (final id in order) {
    final p = result.panels[id];
    if (p == null) continue;
    final model = modelById[id];
    final ways = p.circuits.length;
    // Round 34 (electrical-drawings-4-tall-board-schedule-illegible) — a
    // CONTINUATION page of one tall board ([wayRange], with [onlyPanelId]):
    // the first chunk carries the header + incomer, every later chunk a
    // 'LANJUTAN W<a>-W<b>' header, and only the last the spares + TOTAL.
    final range = (onlyPanelId != null && wayRange != null) ? wayRange : null;
    final wayIdx = range == null
        ? [for (var i = 0; i < ways; i++) i]
        : [
            for (var i = range.lo; i <= range.hi && i < ways; i++)
              if (i >= 0) i,
          ];
    final firstChunk = range == null || range.lo <= 0;
    final lastChunk = range == null || range.hi >= ways - 1;
    // Breaking-capacity (Icu, kA) suffix for this board's devices — appended to
    // the incomer sub-line + every way's DEVICE cell. Resolves the fault study's
    // chosen Icu rating when mapped, else the busbar-withstand prospective fault
    // at the bus, else the project origin fault level (N9); empty (⇒ byte-
    // identical) only when NONE of those is known — never fabricated.
    // Round 38 (elec-ui-drawings-5) — a SINGLE-PHASE board's ways all solve
    // to its one line (`l1` locally), but on the issued schedule that line is
    // the phase its 1φ feeder takes on the parent board: print them under that
    // phase (R / S / T), never always under R. Unknown (a root 1φ board, or a
    // feeder not on one line) ⇒ the local assignment as before.
    PhaseAssignment? boardLine;
    if (!p.system.isThreePhase) {
      final par = parentOf[id];
      final parentModel = par == null ? null : modelById[par];
      final feedId = parentModel?.circuits
          .where((c) => c.feedsPanelId == id)
          .firstOrNull
          ?.id;
      final fr = feedId == null
          ? null
          : result.panels[par]?.circuits
              .where((r) => r.circuitId == feedId)
              .firstOrNull;
      if (fr != null && fr.phase != PhaseAssignment.threePhase) {
        boardLine = fr.phase;
      }
    }
    final icuKa = _panelIcuKa(id, p, project, breakerIcuKaByPanelId);
    // Round 40 (elec-drawings-5-schedule-underrated-device-ka-unmarked) —
    // the bus prospective fault the board's devices must break (the Fold-1
    // withstand figure, the fault study's own basis): a device printed below
    // it carries 'kA!', one whose service capacity Ics falls short 'Ics100'.
    final busFaultKa = p.busbar.withstand?.faultKa;
    final kaSuffix = icuKa != null
        ? ' ${_num(icuKa)}kA'
            '${_kaMark(icuKa, p.incomer.breaker.deviceClass, busFaultKa)}'
        : '';
    if (icuKa != null) anyIcuKa = true;
    // Reserved spare ways (CADANGAN) draw as extra schedule rows below the real
    // ways; a footer row carries the panel TOTAL. Both extend the block height
    // so the busbar + rows stay inside the box. 0 reserved + no footer growth ⇒
    // geometry is byte-identical to the pre-enrichment block.
    final spareWays = lastChunk ? p.spareWaysReserved : 0;
    final bodyRows = math.max(1, wayIdx.length) + spareWays;
    const footerH = _rowH; // the TOTAL footer line
    // Full single-line: indent by feeder depth. Single-panel detail filter:
    // re-origin to x=0 so the block frames cleanly in a panel rect.
    final blockX = onlyPanelId != null ? 0.0 : (depth[id] ?? 0) * _indent;
    final blockY = cursorY;
    // +1 row for the column-header band (GRUP / PENGHANTAR / DAYA / R-S-T).
    final blockH = _headerH + (1 + bodyRows) * _rowH + footerH + _bodyPad;
    boxTop[id] = (x: blockX, y: blockY);
    boxBottom[id] = blockY + blockH;

    // Outer block (Round 34: essential boards framed in the essential role).
    final isEssential = essential.contains(id);
    if (isEssential) anyEssential = true;
    final frameRole = isEssential ? SldRole.essential : SldRole.normal;
    prims.add(SldRect(blockX, blockY, _blockW, blockH, role: frameRole));

    // Header: name [tag] + the incomer / system / bus sub-line. The bus make-up
    // reads "Cu bus <csa>mm2" + (when the withstand fold ran) " Icw <kA>kA".
    final tag = (p.tag != null && p.tag!.isNotEmpty) ? '  [${p.tag}]' : '';
    final chunkNote = range == null || wayIdx.isEmpty
        ? ''
        : firstChunk
            ? ' · ${t.note(DwgText.elWaysFirst, {'range': 'W1-W${wayIdx.last + 1}'})}'
            : ' · ${t.note(DwgText.elWaysContinued, {'range': 'W${wayIdx.first + 1}-W${wayIdx.last + 1}'})}';
    prims.add(SldLabel(blockX + 8, blockY + 16,
        '${p.name}$tag${isEssential ? ' · ${t.note(DwgText.elEssentialMark)}' : ''}$chunkNote',
        size: 13, bold: true, role: frameRole));
    final v = model?.voltage.volts ?? (p.system.isThreePhase ? 400 : 230);
    // Round 38 (elec-protection-icw-label-not-1s) — Icw is conventionally
    // declared on a 1 s basis (IEC 61439-1); the withstand fold evaluates it
    // at the device clearing time (0.1 s live), 1/√t larger. The duration is
    // printed whenever it is not 1 s so an assembly is never ordered at a
    // figure 3.16× its 1 s rating.
    final w = p.busbar.withstand;
    final icw = w != null
        ? '  Icw ${_num(w.icwKa)}kA'
            '${(w.durationS - 1).abs() > 1e-9 ? '/${_num(w.durationS)}s' : ''}'
        : '';
    if (firstChunk)
      prims.add(SldLabel(
          blockX + 8,
          blockY + 32,
          t.note(DwgText.elIncomerLine, {
            'breaker': '${breakerLabel(p.incomer.breaker, p.incomer.poles)}'
                '$kaSuffix'
                '${incomerOverRangeSuffix(p.incomer, language: language)}',
            'system': _systemLabel(p.system, t),
            'v': _num(v),
            'bus': '${_busSpec(p.busbar)}$icw',
            'demand': _boardDemandCurrent(p),
          }),
          size: 8));
    // The trip-curve legend is about MCB characteristics only — an MCCB carries
    // no B/C/D curve (N12), so don't seed a curve legend entry from one.
    if (p.incomer.breaker.deviceClass.hasTripCurve) {
      usedCurves.add(p.incomer.breaker.curve);
    }
    usedClasses.add(p.incomer.breaker.deviceClass);

    // Incomer METERING cluster (top-right of the header) — V / A / Hz meters +
    // a CT note, the BRI `Diagram Panel` convention. Only on 3-phase boards
    // (single-phase final boards carry no metering). The meters draw as CIRCLE
    // symbols (the DXF convention), each with a centred letter.
    if (p.system.isThreePhase && firstChunk) {
      anyMetering = true;
      var mx = blockX + _blockW - 220;
      const my = 12.0; // within the header band
      const mr = 9.0; // meter circle radius (fits the old 18px slot)
      for (final m in const ['V', 'A', 'Hz']) {
        final cx = mx + mr, cy = blockY + my + mr;
        prims.add(SldCircle(cx, cy, mr));
        prims.add(SldLabel(cx - m.length * 2.0, cy + 3, m, size: 7));
        mx += 30;
      }
      // The metering CT ratio (N11): the next standard primary above the
      // board's METERING current over a 5 A secondary + the metering accuracy
      // class, e.g. `CT 200/5A cl.1` — replaces the bare `CT` glyph. Round 14:
      // the metering current is the larger of the demand and the current the
      // incomer/busbar were sized for (`meteringCurrent`), so a daya-floored
      // entrance board never prints a CT that saturates at subscribed load.
      prims.add(SldLabel(
          mx + 4, blockY + my + 13, _ctLabel(p.meteringCurrent.amperes, tok),
          size: 8));
    } else if (firstChunk && (model?.submeter ?? false)) {
      // Round 43 (electrical-sim-8-tenant-submeter-flag-ignored) — a
      // sub-metered (tenant) single-phase board carries its revenue kWh
      // meter (no V / A / Hz instruments): the SAME `meterFor` token the
      // BOM buys ('kWh direct' whole-current, else 'CT x/5A cl.').
      anySubmeter = true;
      prims.add(SldLabel(blockX + _blockW - 220, blockY + 25,
          _ctLabel(p.meteringCurrent.amperes, tok),
          size: 8));
    }

    // Header / body divider (full width) for a clean schedule look.
    final busTop = blockY + _headerH;
    prims.add(SldLine(blockX, busTop, blockX + _blockW, busTop));
    // Busbar (two parallel verticals so it reads as a bar). The bar runs the
    // full body (column-header row + real + spare ways), stopping above TOTAL.
    final busBot = busTop + (1 + bodyRows) * _rowH + 6;
    final bx = blockX + _busX;
    prims.add(SldLine(bx, busTop, bx, busBot, weight: SldWeight.thick));
    prims.add(SldLine(bx + 4, busTop, bx + 4, busBot, weight: SldWeight.thick));
    // Incomer breaker straddling the divider at the bus top (the topmost device
    // on the bus; named verbatim by the header sub-line "Incomer ...").
    if (firstChunk) {
      prims.add(SldRect(bx + 2 - _brW / 2, busTop - _brH / 2, _brW, _brH));
    }

    // Column-header band (slot 0): the BRI `Diagram Panel` table columns. The
    // R / S / T headers carry their PHASE role so every renderer colours the
    // three phase columns apart (red / yellow / blue — see [SldRole]).
    //
    // Round 20 (drafting-visual-4-8) — the heads sit with the SAME clearance
    // over their rule as every body row's figures (baseline 7 above the
    // rule): the old busTop + 19 put the 7-pt caps 1 unit above the
    // underline at busTop + 20, so they read as underlined text on it.
    final headY = busTop + _rowH - 7;
    void colHead(double x, String t, {SldRole role = SldRole.normal}) => prims
        .add(SldLabel(blockX + x, headY, t, size: 7, bold: true, role: role));
    colHead(_colGrup, t.note(DwgText.elColWay));
    colHead(_colDevice, t.note(DwgText.elColDevice));
    colHead(_colPenghantar, t.note(DwgText.elColConductor));
    colHead(_colDaya, t.note(DwgText.elColLoad));
    colHead(_colKeterangan, t.note(DwgText.elColRemarks));
    // The R/S/T heads sit centred over their ruled cells, like the figures.
    colHead(_centredInCell(_cellRL, _cellRR, 'R', 7), 'R',
        role: SldRole.phaseR);
    colHead(_centredInCell(_cellSL, _cellSR, 'S', 7), 'S',
        role: SldRole.phaseS);
    colHead(_centredInCell(_cellTL, _cellTR, 'T', 7), 'T',
        role: SldRole.phaseT);
    // Underline under the column-header row.
    prims.add(
        SldLine(bx + 4, busTop + _rowH, blockX + _blockW - 8, busTop + _rowH));
    // Ruled table verticals — the BRI `Diagram Panel` schedule is a fully
    // ruled grid, not whitespace-aligned text. A thin separator 6 px left of
    // each PROSE column, then the phase band's own equal-cell dividers,
    // spanning the header band + every body row.
    for (final ruleX in const [
      _colDevice - 6,
      _colPenghantar - 6,
      _colDaya - 6,
      _colKeterangan - 6,
      _cellRL,
      _cellSL,
      _cellTL,
    ]) {
      prims.add(SldLine(blockX + ruleX, busTop, blockX + ruleX, busBot));
    }

    // One ROW per way, in ALIGNED columns: GRUP (way no) | DEVICE (breaker,
    // rating + phase first) | PENGHANTAR (cable family + cores x CSA — the core
    // count INCLUDES the PE core, so no separate earth conductor is added) | DAYA (connected W/kW) | KETERANGAN (load name / -> sub-panel) |
    // R/S/T (the line current on the way's phase(s) — the phase-loading band).
    const rowSize = 7.5;
    for (var j = 0; j < wayIdx.length; j++) {
      final i = wayIdx[j];
      final c = p.circuits[i];
      final slot = 1 + j; // +1 for the column-header row
      final rowY = busTop + 6 + slot * _rowH + _rowH / 2;
      // Stub from bus to breaker + the breaker symbol.
      prims.add(SldLine(bx + 4, rowY, bx + 28, rowY));
      prims.add(SldRect(bx + 28, rowY - _brH / 2, _brW, _brH));
      // Round 20 (drafting-visual-4-4) — a way's schedule label prints NO
      // curve letter (rating + phase first), so its curve is not keyed; only
      // the incomer sub-line's curve (added where it is printed) is.
      usedClasses.add(c.breaker.deviceClass);
      final circuit = circuitById[c.circuitId];
      // Surface the cable family actually drawn (the explicit type, else the
      // convention default) so the KETERANGAN legend matches the rows.
      usedFamilies.add(resolvedCableFamily(circuit));
      final poles = c.threePhase ? 3 : 1;
      final feeds = circuit?.feedsPanelId;
      final keterangan =
          feeds != null ? '-> ${result.panels[feeds]?.name ?? feeds}' : c.name;
      // G5 — FIRE-DUTY PROTECTION reaches the deliverable. A life-safety
      // motor/pump way is protected differently under fire duty (locked-rotor
      // rated, overload trip disabled / alarm-only); the engine has no data for
      // that controller and will not fabricate one, so the schedule the panel
      // builder works from carries the SPEC token instead. Gated on exactly the
      // condition behind `compute.dart`'s `fire-pump-protection` INFO note
      // (`lifeSafety && motorLike`), so the note and the sheet can never
      // disagree; any other way is byte-identical.
      // VERIFY — notAnSniClause: NFPA 20 fire-pump controller practice.
      final fireDuty = circuit != null &&
              circuit.lifeSafety &&
              (circuit.loadKind == LoadKind.motor ||
                  circuit.loadKind == LoadKind.pump)
          ? ' · ${t.note(DwgText.elNoOlTrip)}'
          : '';
      // `VD!` on the SAME gate as compute.dart's warnings: the way's OWN drop
      // over its limit, OR (a final way, never a feeder — a feeder's cumulative
      // is the sub-bus drop its downstream ways already carry) the CUMULATIVE
      // drop from the origin over the limit (`cumulative-voltage-drop-exceeded`).
      // The schedule must never call a way fine that the calc report fails.
      final vd =
          voltageDropOverLimit(c, isFeeder: feeds != null) ? '  VD!' : '';
      // Round 43 — the two conductor-safety defects a kontraktor would
      // otherwise build exactly as drawn: In above the conductor's Iz
      // (`cable-ampacity-inadequate`) and an earth-fault loop that does not
      // disconnect in time (`ads-disconnection`).
      final izShort = c.loadKind != LoadKind.spare &&
          (!c.cable.ampacityReached ||
              (c.motorLeads != null && !c.motorLeads!.ampacityReached));
      final safety = '${izShort ? '  Iz!' : ''}'
          '${(adsFailedCircuitIds?.contains(c.circuitId) ?? false) ? '  Zs!' : ''}';
      // E2: the containment STUDY's own result for this run wins when supplied
      // (one containment source for the schedule + the take-off); else the
      // fill-aware ladder. Both return null for a cable no standard conduit
      // holds ⇒ `tray`.
      final studySpec = containmentByCircuitId?[c.circuitId];
      // Round 44 — the route follows the method the conductor was SIZED on
      // (the study's route when supplied, else the model's): a tray / air
      // sized cable is issued on tray, a clipped-direct one clipped.
      final ownModel = modelById[p.panelId];
      final route = studySpec?.route ??
          (circuit != null && ownModel != null
              ? routeForInstallMethod(effectiveInstallMethod(circuit, ownModel))
              : ContainmentRoute.conduit);
      final conduitMm = route != ContainmentRoute.conduit
          ? null
          : studySpec != null
              ? _conduitFromSpec(studySpec)
              : _conduitMm(fieldCablesOf(c).csaMm2, c.threePhase);
      final clipped = route == ContainmentRoute.clipped;
      // H6: a way whose conductor exceeds the conduit range runs on cable tray /
      // ladder, not in conduit — print an explicit `tray` route token so EVERY
      // row states a route method (the code's own convention; never a silent
      // blank next to neighbours that show `· PVC NNmm`).
      // // VERIFY — a drawing convention (the model carries no containment field).
      // A way sized as N parallel runs lays N cables, each in its own conduit
      // (the containment study's `CircuitConduit.count`) ⇒ `· 2x PVC 50mm`, so
      // the token can never under-count the conduits to procure. A single run
      // keeps the bare token (byte-identical).
      // Round 42 — the FIELD cable count (a star-delta way's two lead runs).
      final runs = fieldCablesOf(c).count;
      final conduitCount = runs > 1 ? '${runs}x ' : '';
      final conduit = conduitMm != null
          ? ' · ${conduitCount}PVC ${conduitMm}mm'
          : clipped
              ? ' · ${t.note(DwgText.elClipped)}'
              : ' · tray';
      // Round 39 (elec-props-5) — a SPARE (CADANGAN) way has no load and no
      // cable to pull (the BOM buys none): its PENGHANTAR cell is '-', like
      // the headroom CADANGAN rows, and it contributes no conduit / tray.
      final isSpareWay = c.loadKind == LoadKind.spare;
      if (isSpareWay) {
        // no route token
      } else if (conduitMm != null) {
        anyConduit = true;
      } else if (!clipped) {
        anyTray = true;
      }
      // The run LENGTH the solve already used for this way (geo-derived when
      // placed, else the manual circuit length) — the cable-takeoff figure that
      // also drove the printed Vdrop (N8). Printed ONLY when a real length
      // exists (never fabricated); the ` m` suffix disambiguates it from the
      // `mm` conduit token.
      final length =
          c.lengthM > 0 ? ' · ${planLengthLabel(Length(c.lengthM))}' : '';
      final cable = isSpareWay
          ? '-'
          : c.motorLeads != null
              // Round 41/42 — a star-delta way's FIELD run is its TWO
              // motor-lead cables (the starter → motor six-terminal
              // connection, each on Ib/√3); the starter sits in the board,
              // so the breaker → starter link is internal wiring and is not
              // a PENGHANTAR run.
              ? '${t.note(DwgText.elLeads, {'cable': cableRunLabel(circuit, c.motorLeads!.csaMm2, true, cores: 4, runs: 2 * (c.motorLeads!.runsPerPhase ?? 1), peCsaMm2: c.motorLeadsPeCsaMm2)})}'
                  '$conduit$length'
              : '${cableRunLabel(circuit, c.cable.csaMm2, c.threePhase, cores: c.grounding.cores, runs: c.cable.runsPerPhase, peCsaMm2: c.grounding.peCsaMm2, neutralCsaMm2: c.grounding.neutralCsaMm2)}'
                  '$conduit$length';
      // DAYA in WATT (integer, dot thousands separator); a feeder (loadW 0) → '-'.
      // Round 19 — a capacitor way's loadW is its REACTIVE rating, so it prints
      // in kvar, never as WATT.
      final isCapacitor = c.loadKind == LoadKind.capacitor;
      final kvar = isCapacitor ? (circuit?.loadW ?? c.loadW) : 0.0;
      final daya = isCapacitor && kvar > 0
          ? '${_num(kvar / 1000)} kvar'
          // Round 25 — the CONNECTED daya (before the demand factor); the
          // TOTAL footer carries the diversified demand.
          : (c.connectedWOrLoad > 0 && !isCapacitor
              ? _wattsId(c.connectedWOrLoad)
              : '-');
      // DEVICE: breaker label + the motor-control / starter token (DOL / VSD /
      // star-delta) APPENDED only when the way carries a real starterType —
      // most final lighting/socket ways have none, so the cell stays bare.
      // Round 42 — the starter the gear ACTUALLY uses: only on a motor-like
      // way (motor / pump / HVAC — a heater re-kinded from a motor keeps no
      // starter token), and a star-delta on a single-phase way prints DOL
      // (the advanced study's `effectiveStarterType`).
      final rawStarter = circuit?.starterType;
      final starter = rawStarter != null &&
              (c.loadKind == LoadKind.motor ||
                  c.loadKind == LoadKind.pump ||
                  c.loadKind == LoadKind.hvac)
          ? effectiveStarterType(rawStarter, c.threePhase)
          : null;
      if (starter != null) usedStarters.add(starter);
      if (c.rcd.required) anyRcd = true;
      if (c.rcd.required && c.rcd.timeDelayed) anyRcdS = true;
      // The RCD / RCBO protection token (N10) — the SAME `RcdSpec` the calc
      // report prints (schedule + report agree), appended only when the way
      // actually carries an RCD (most sockets / TT finals). e.g. `RCD 30mA A`.
      final rcd = c.rcd.required
          ? ' · RCD ${c.rcd.ratingMa}mA'
              '${c.rcd.type != null ? ' ${c.rcd.type!.name.toUpperCase()}' : ''}'
              // Round 38 — the time-delayed (S-type) marker the BOM orders:
              // the selectivity of a TT feeder RCD above 30 mA finals.
              '${c.rcd.timeDelayed ? ' S' : ''}'
          : '';
      // The breaker cell leads with rating + phase, then the Icu suffix (when
      // fed), then the control / starter token, then the RCD token — so the kA
      // reads as part of the breaker spec, ahead of the control / RCD notes.
      // E1: a per-CIRCUIT kA (the way's OWN device ladder) wins over the
      // board-wide figure; absent ⇒ the panel figure, exactly as before.
      final wayKa = breakerKaByCircuitId?[c.circuitId] ?? icuKa;
      final wayKaSuffix = wayKa != null
          ? ' ${_num(wayKa)}kA'
              '${_kaMark(wayKa, c.breaker.deviceClass, busFaultKa)}'
          : '';
      if (wayKa != null) anyIcuKa = true;
      // E8b: a single-phase FEEDER on a three-phase board is a 2-pole device.
      final feederTwoPole =
          feeds != null && !c.threePhase && p.system.isThreePhase;
      final breakerCell =
          '${breakerScheduleLabel(c.breaker, poles, twoPole: feederTwoPole)}'
          '$wayKaSuffix';
      final device = '$breakerCell'
          '${starter != null ? ' · ${_starterCode(starter)}' : ''}'
          '$rcd';
      // Round 19 (electrical-parity-2-capacitor-feeder-zero-current) — a
      // capacitor way, or a feeder whose only current is a downstream bank
      // (bank-off balance basis ⇒ design current 0), prints the current its
      // conductor REALLY carries when the bank is switched in (the run
      // current the calc report's Ib prints), marked `cap`: excluded from the
      // TOTAL phase balance (bank-off governs), but never a 0 | 0 | 0 under a
      // 2x240 mm2 feeder.
      //
      // Round 20 — gated on the WAY being a capacitor, or a feeder whose fed
      // board carries a capacitor floor; a zero design current alone (a
      // standby pump at demand factor 0) is NOT a capacitor and prints its
      // own (zero) design current.
      final fedHasCapacitor = feeds != null &&
          (result.panels[feeds]?.capacitorCurrentA ?? 0) > 1e-9;
      final capacitorCurrent = isCapacitor ||
          (fedHasCapacitor &&
              c.designCurrent.amperes <= 1e-9 &&
              c.runCurrentA.amperes > 1e-9);
      final ib = capacitorCurrent
          ? '${_amps(c.runCurrentA.amperes)} cap'
          : _amps(c.designCurrent.amperes);
      prims.add(
          SldLabel(blockX + _colGrup, rowY + 3, 'W${i + 1}', size: rowSize));
      prims.add(SldLabel(blockX + _colDevice, rowY + 3, device, size: rowSize));
      prims.add(
          SldLabel(blockX + _colPenghantar, rowY + 3, cable, size: rowSize));
      prims.add(SldLabel(blockX + _colDaya, rowY + 3, daya, size: rowSize));
      prims.add(SldLabel(blockX + _colKeterangan, rowY + 3,
          '$keterangan$fireDuty${_dfMark(c)}$vd$safety',
          size: rowSize));
      // R/S/T loading band — the line current under the way's phase(s), each
      // cell carrying its phase role so the loading reads by colour at a glance.
      // Round 38 (elec-ui-drawings-2) — a 3φ feeder to an imbalanced board
      // prints that board's REAL per-line currents (the figures its phase
      // balance — and so the TOTAL footer — carries), never its worst line
      // on all three phases.
      final lines = c.lineCurrentsA;
      final (r, s, tc) = c.phase == PhaseAssignment.threePhase &&
              lines != null &&
              lines.length == 3 &&
              !capacitorCurrent
          ? (_amps(lines[0]), _amps(lines[1]), _amps(lines[2]))
          : _phaseLoading(
              boardLine != null && c.phase == PhaseAssignment.l1
                  ? boardLine
                  : c.phase,
              ib);
      if (r.isNotEmpty) {
        prims.add(SldLabel(
            blockX + _centredInCell(_cellRL, _cellRR, r, rowSize), rowY + 3, r,
            size: rowSize, role: SldRole.phaseR));
      }
      if (s.isNotEmpty) {
        prims.add(SldLabel(
            blockX + _centredInCell(_cellSL, _cellSR, s, rowSize), rowY + 3, s,
            size: rowSize, role: SldRole.phaseS));
      }
      if (tc.isNotEmpty) {
        prims.add(SldLabel(
            blockX + _centredInCell(_cellTL, _cellTR, tc, rowSize), rowY + 3, tc,
            size: rowSize, role: SldRole.phaseT));
      }
      if (feeds != null) {
        feederFrom[feeds] = (x: blockX + _blockW, y: rowY);
      }
    }

    // CADANGAN (spare) ways — a stub + a GRUP no + a KETERANGAN label each.
    for (var s = 0; s < spareWays; s++) {
      final slot = 1 + wayIdx.length + s;
      final rowY = busTop + 6 + slot * _rowH + _rowH / 2;
      prims.add(SldLine(bx + 4, rowY, bx + 28, rowY));
      prims.add(SldLabel(blockX + _colGrup, rowY + 3, 'W${ways + s + 1}',
          size: rowSize));
      prims.add(SldLabel(
          blockX + _colKeterangan, rowY + 3, t.note(DwgText.elSpare),
          size: rowSize));
    }

    // Ruled table horizontals — one thin rule under every way/spare row (the
    // last coincides with the bus bottom, doubling as the TOTAL divider).
    for (var slot = 1; slot <= bodyRows; slot++) {
      final ruleY = busTop + 6 + (slot + 1) * _rowH;
      prims.add(SldLine(bx + 4, ruleY, blockX + _blockW - 8, ruleY));
    }

    // TOTAL footer — the panel's diversified demand (W/kW + line current) + the
    // per-phase R/S/T line-current totals (the phase balance). H7: a 3-phase
    // board also carries its already-computed phase-IMBALANCE percentage
    // (`ElectricalPanelResult.imbalancePercent`, the same figure the Markdown
    // calc report prints per panel) — never recomputed here, and only appended
    // when the board is genuinely 3-phase (a single-phase board's imbalance is
    // always 0/meaningless — `p.system.isThreePhase` gates it) and the value is
    // a real number (`isFinite` — the engine's own balancer never produces
    // NaN/Infinity, but the drawing layer never trusts that silently).
    final imbalance = p.system.isThreePhase && p.imbalancePercent.isFinite
        ? '  ·  ${t.note(DwgText.elImbalance, {'p': _num(p.imbalancePercent)})}'
        : '';
    final footerY = busBot + _rowH / 2 + 3;
    // Drawing review F8 (2026-11-13, checklist item 21) — the TOTAL line is
    // self-consistent with the rows above it: CONNECTED is the sum of the DAYA
    // cells printed (every way of the board, on every page the total covers),
    // DEMAND the solved diversified figure (ways x their DF x the board's
    // diversity, standby ways out). A continuation page names the ways + the
    // sheets its total covers.
    var connectedRowsW = 0.0;
    for (final c in p.circuits) {
      connectedRowsW += _dayaPrintedW(c);
    }
    final covers = range == null || firstChunk
        ? ''
        : ' (W1-W$ways'
            '${totalSheets != null ? ', ${t.header(DwgText.elSheets)} ${totalSheets.first}-${totalSheets.last}' : ''})';
    final boardDiv =
        p.isDiversified ? ' (div ${_factor(p.diversityFactor)})' : '';
    // The TOTAL line carries the diversified current only; the undiversified
    // worst phase stays on the incomer sub-line (keeps the line inside the
    // column grid, left of the R/S/T totals).
    final totalCurrent = p.isDiversified
        ? '${_amps(p.diversifiedDemandCurrent.amperes)}A div'
        : _boardDemandCurrent(p);
    if (lastChunk)
      prims.add(SldLabel(
          blockX + 8,
          footerY,
          '${tok.total}$covers  ${tok.connected} ${_wattsId(connectedRowsW)}'
          '  ·  ${tok.demand}$boardDiv '
          '${_watts(p.demandW)} / $totalCurrent$imbalance',
          size: 8.5,
          bold: true));
    if (p.system.isThreePhase && lastChunk) {
      final pb = p.phaseBalance;
      final l1 = _amps(pb.l1), l2 = _amps(pb.l2), l3 = _amps(pb.l3);
      prims.add(SldLabel(
          blockX + _centredInCell(_cellRL, _cellRR, l1, rowSize), footerY, l1,
          size: rowSize, bold: true, role: SldRole.phaseR));
      prims.add(SldLabel(
          blockX + _centredInCell(_cellSL, _cellSR, l2, rowSize), footerY, l2,
          size: rowSize, bold: true, role: SldRole.phaseS));
      prims.add(SldLabel(
          blockX + _centredInCell(_cellTL, _cellTR, l3, rowSize), footerY, l3,
          size: rowSize, bold: true, role: SldRole.phaseT));
    } else if (boardLine != null && lastChunk) {
      // The 1φ board's whole current, in its feeder's phase cell.
      final a = _amps(p.phaseBalance.l1);
      final (cl, cr, role) = switch (boardLine) {
        PhaseAssignment.l2 => (_cellSL, _cellSR, SldRole.phaseS),
        PhaseAssignment.l3 => (_cellTL, _cellTR, SldRole.phaseT),
        _ => (_cellRL, _cellRR, SldRole.phaseR),
      };
      prims.add(SldLabel(
          blockX + _centredInCell(cl, cr, a, rowSize), footerY, a,
          size: rowSize, bold: true, role: role));
    }

    cursorY = blockY + blockH + _gapY;
  }

  // ── Bounds over the blocks (before the right-hand feeder channel) ───────────
  var minX = double.infinity, minY = double.infinity;
  var maxX = -double.infinity, maxY = -double.infinity;
  for (final t in boxTop.values) {
    minX = math.min(minX, t.x);
    minY = math.min(minY, t.y);
    maxX = math.max(maxX, t.x + _blockW);
  }
  for (final b in boxBottom.values) {
    maxY = math.max(maxY, b);
  }
  if (!minX.isFinite) {
    minX = 0;
    minY = 0;
    maxX = 1;
    maxY = 1;
  }

  // Feeders: route from the feeding way's right edge down a vertical channel to
  // the RIGHT edge of the sub-panel block (orthogonal, riser-duct style). Skipped
  // for the single-panel detail filter (its sub-panels aren't laid out here) so
  // the block frames tightly.
  if (onlyPanelId == null) {
    final channelX = maxX + 30;
    for (final entry in feederFrom.entries) {
      final child = entry.key;
      final from = entry.value;
      final dst = boxTop[child];
      if (dst == null) continue;
      final dropY = dst.y + 18; // enter a touch below the child header top
      // way right -> channel; channel down; channel -> child RIGHT edge.
      // Round 14 (drafting-visual-2) — the channel runs to the right of every
      // block, so the last leg stops at the child's RIGHT edge: it used to run
      // on to the LEFT edge, striking straight through the sub-panel's name +
      // header text at title height.
      prims.add(
          SldLine(from.x, from.y, channelX, from.y, weight: SldWeight.medium));
      prims.add(
          SldLine(channelX, from.y, channelX, dropY, weight: SldWeight.medium));
      prims.add(SldLine(channelX, dropY, dst.x + _blockW, dropY,
          weight: SldWeight.medium));
    }
    maxX = math.max(maxX, channelX);
  }

  // ── Device legend (KETERANGAN) entries for the symbols actually used ────────
  final legend = <SldLegendEntry>[];
  if (anyEssential) {
    legend.add(SldLegendEntry(t.note(DwgText.elCodeEssential),
        t.note(DwgText.elLgEssentialBoard)));
  }
  if (usedClasses.contains(BreakerClass.mcb)) {
    legend.add(SldLegendEntry('MCB', t.note(DwgText.elLgMcb)));
  }
  if (usedClasses.contains(BreakerClass.mccb)) {
    legend.add(SldLegendEntry('MCCB', t.note(DwgText.elLgMccb)));
  }
  if (usedClasses.contains(BreakerClass.acb)) {
    legend.add(SldLegendEntry('ACB', t.note(DwgText.elLgAcb)));
  }
  for (final cv in [BreakerCurve.b, BreakerCurve.c, BreakerCurve.d]) {
    if (usedCurves.contains(cv)) {
      legend.add(SldLegendEntry(
          t.note(DwgText.elCodeCurve, {'c': _curveCode(cv)}),
          t.note(switch (cv) {
            BreakerCurve.b => DwgText.elLgCurveB,
            BreakerCurve.c => DwgText.elLgCurveC,
            BreakerCurve.d => DwgText.elLgCurveD,
          })));
    }
  }
  for (final f in usedFamilies.toList()..sort()) {
    // N24: each family carries its OWN construction description (voltage / use),
    // never the ambiguous shared "Cable construction" against NYY and NYM alike.
    legend.add(SldLegendEntry(f, _cableFamilyMeaning(f, t)));
  }
  // Round 20 (drafting-visual-4-4) — the remaining keys follow the PRINTED
  // text, never the data behind it: no 'Ib' (the R/S/T cells print bare
  // figures), 'VD!' only when a row printed it, 'CT' only when a board's
  // meter token is CT-operated (a 'kWh direct' board needs no CT key), and
  // the 'div' / 'undiv' + 'cap' abbreviations the header / TOTAL / cells
  // print are keyed whenever they appear.
  final printed = [
    for (final pr in prims)
      if (pr is SldLabel) pr.text,
  ];
  bool printedMatch(RegExp re) => printed.any(re.hasMatch);
  if (printedMatch(RegExp(r'(^|\s)VD!'))) {
    legend.add(SldLegendEntry('VD!', t.note(DwgText.elLgVd)));
  }
  if (printedMatch(RegExp(r'(^|\s)Iz!'))) {
    legend.add(SldLegendEntry('Iz!', t.note(DwgText.elLgIz)));
  }
  if (printedMatch(RegExp(r'(^|\s)Zs!'))) {
    legend.add(SldLegendEntry('Zs!', t.note(DwgText.elLgZs)));
  }
  if (printedMatch(RegExp(r'\bundiv\b'))) {
    legend.add(SldLegendEntry('div / undiv', t.note(DwgText.elLgDiv)));
  }
  // Drawing review F8 — the TOTAL line's two figures + the row markers that
  // let a reader reproduce the demand from the rows.
  if (printedMatch(tok.totalRow)) {
    legend.add(SldLegendEntry(tok.totalsCode,
        t.note(DwgText.elLgTotals, {'load': t.note(DwgText.elColLoad)})));
  }
  if (printedMatch(RegExp(r' DF \d'))) {
    legend.add(SldLegendEntry('DF', t.note(DwgText.elLgDf)));
  }
  if (printedMatch(RegExp(r'\(STANDBY\)'))) {
    legend.add(SldLegendEntry('STANDBY', t.note(DwgText.elLgStandby)));
  }
  if (printedMatch(RegExp(r'\d cap$'))) {
    legend.add(SldLegendEntry('cap', t.note(DwgText.elLgCap)));
  }
  // The breaking-capacity + metering conventions, listed only when they were
  // actually drawn on a device / board (N9 / N11) — the kA source may be the
  // chosen device Icu or the prospective fault, so the note states the
  // selection rule the two share (Icu >= fault). // VERIFY.
  if (anyIcuKa) {
    legend.add(SldLegendEntry('kA', t.note(DwgText.elLgKa)));
  }
  // Round 40 — the device-rating shortfall marks, keyed only when printed.
  if (printedMatch(RegExp(r'\dkA!'))) {
    legend.add(SldLegendEntry('kA!', t.note(DwgText.elLgKaShort)));
  }
  if (printedMatch(RegExp(r'\bIcs100\b'))) {
    legend.add(SldLegendEntry('Ics100', t.note(DwgText.elLgIcs100)));
  }
  if (anySubmeter && printedMatch(tok.kwhDirectOnly)) {
    legend.add(SldLegendEntry(tok.kwhDirect, t.note(DwgText.elLgKwhDirect)));
  }
  if (anyMetering || anySubmeter) {
    if (anyMetering) {
      legend.add(SldLegendEntry('V / A / Hz', t.note(DwgText.elLgMeters)));
    }
    if (printedMatch(RegExp(r'^CT '))) {
      legend.add(SldLegendEntry('CT', t.note(DwgText.elLgCt)));
    }
  }
  // drafting-8: every remaining row abbreviation, keyed only when printed.
  if (anyRcd) {
    legend.add(SldLegendEntry('RCD', t.note(DwgText.elLgRcd)));
  }
  if (anyRcdS) {
    legend.add(SldLegendEntry('S', t.note(DwgText.elLgRcdS)));
  }
  if (anyConduit) {
    legend.add(SldLegendEntry('PVC', t.note(DwgText.elLgPvc)));
  }
  if (anyTray) {
    legend.add(SldLegendEntry('tray', t.note(DwgText.elLgTray)));
  }
  for (final st in StarterType.values) {
    if (usedStarters.contains(st)) {
      legend.add(SldLegendEntry(_starterCode(st), _starterMeaning(st, t)));
    }
  }
  // A separately-run earth conductor family (`NYA` / `BC`) when any label
  // prints one that is not already keyed as a way's cable family.
  final rowTokens = <String>{
    for (final pr in prims)
      if (pr is SldLabel) ...pr.text.split(RegExp(r'[\s\u00B7/+()]+')),
  };
  for (final f in const ['NYA', 'BC']) {
    if (rowTokens.contains(f) && !usedFamilies.contains(f)) {
      legend.add(SldLegendEntry(f, _cableFamilyMeaning(f, t)));
    }
  }

  final supplyNote = _supplyNoteOf(result.supply, t);

  return SldSheet(
    prims: prims,
    minX: minX,
    minY: minY,
    maxX: maxX,
    maxY: maxY,
    legend: legend,
    supplyNote: supplyNote,
  );
}

/// The DETAIL board schedule for ONE panel ([panelId]), re-origined to (0,0)
/// with no feeder channel — the geometry the interactive single-line canvas
/// paints as its deep-zoom LOD (`SldSheetPainter`), the SAME primitives the
/// PDF/DXF export draws. A thin alias over `buildElectricalSld(onlyPanelId:)`.
/// When [panelId] is absent from the result the sheet is empty (no block).
SldSheet buildElectricalPanelDetail({
  required ElectricalProject project,
  required ElectricalSystemResult result,
  required String panelId,
  Map<String, double>? breakerIcuKaByPanelId,
  Map<String, double>? breakerKaByCircuitId,
  Map<String, ConduitSpec>? containmentByCircuitId,
  Set<String>? adsFailedCircuitIds,
  DrawingLanguage language = kDefaultDrawingLanguage,
}) =>
    buildElectricalSld(
      project: project,
      result: result,
      onlyPanelId: panelId,
      breakerIcuKaByPanelId: breakerIcuKaByPanelId,
      breakerKaByCircuitId: breakerKaByCircuitId,
      containmentByCircuitId: containmentByCircuitId,
      adsFailedCircuitIds: adsFailedCircuitIds,
      language: language,
    );

/// The utility SOURCE-SPINE only, as a standalone `SldSheet` for painting a
/// read-only spine strip beside the root panel on the interactive single-line
/// canvas — ONE source-spine geometry shared with the overview / riser /
/// export (the `_buildSourceSpine` body). On a DECLARED MV service (explicit
/// transformer kVA or dual-tx) the chain is PLN MV -> MV main -> TRANSFORMER
/// -> LV main; on an LV (TR) direct service it is the SUPPLY HEAD only — no
/// fabricated substation. Optional GENSET / CAPACITOR / SOLAR / BATTERY hang
/// off either. `isEmpty` is true when there is no demand AND no
/// sources / service fields, so a bare project shows nothing new on the
/// canvas (the existing PLN head stays).
/// [horizontal] lays the chain out LEFT-TO-RIGHT (PLN -> MV -> transformer -> LV
/// main, genset/capacitor dropping BELOW the LV bus) for the left-to-right
/// interactive single-line canvas — the source sits to the LEFT of the root
/// board and flows right into it. The default vertical layout is used by the
/// top-down overview + the floor-stacked riser.
/// Round 14 — a CAPACITOR BANK node is drawn on a source spine only when the
/// project specifies a real bank (`capacitorBankKvar > 0`): a declared genset or
/// solar array no longer implies one (honesty by construction).
/// Round 39 (elec-reports-parity-3) — the LV-bus bank is drawn only when it
/// is the INSTALLED bank ([installedCapacitorBanks]): a capacitor way models
/// the bank on its own board schedule instead (never both — the BOM buys one).
bool _hasCapacitorBank(ElectricalProject project) {
  final banks = installedCapacitorBanks(project);
  return banks.length == 1 && banks.first.panelId == null;
}

/// Round 41 (elec-report-bom-2-apfc-bank-bought-not-scheduled) — the LV-bus
/// capacitor node the source spine draws, from the ONE
/// [capacitorBanksToProcure] list the BOM buys and the schedule tabulates:
/// the installed LV-bus bank ([_hasCapacitorBank]) and/or the PF study's
/// RECOMMENDED APFC bank, labelled distinctly (`APFC (RECOMMENDED)`) so it is
/// never mistaken for installed gear. Null ⇒ no node (byte-identical when no
/// bank is installed on the bus and none is recommended).
({
  String head,
  String sub,
  String compact,
  String? installed,
  String? recommended,
})? _spineCapacitor(
        ElectricalProject project, ElectricalSystemResult result) =>
    // Fix round F7 — the ONE arrangement the power one-line also draws.
    serviceArrangementOf(project, result).capacitor;

/// Consultant-draft round N-2 — the spine capacitor node's three captions in
/// the drawing language, composed from the arrangement's structured twins
/// (the English side of each table entry is the arrangement's own English
/// string, so an English sheet prints exactly what it printed before).
({String head, String sub, String compact})? _spineCapacitorText(
    ElectricalProject project,
    ElectricalSystemResult result,
    DrawingStrings t) {
  final c = _spineCapacitor(project, result);
  if (c == null) return null;
  final inst = c.installed, rec = c.recommended;
  if (inst != null) {
    return (
      head: t.note(DwgText.elCapBank),
      sub: rec == null
          ? inst
          : t.note(DwgText.elCapInstalledPlusRec, {'inst': inst, 'rec': rec}),
      compact: rec == null
          ? 'CAP $inst'
          : t.note(DwgText.elCapCompactPlusRec, {'inst': inst, 'rec': rec}),
    );
  }
  return (
    head: t.note(DwgText.elApfcRecommended),
    sub: rec ?? c.sub,
    compact: t.note(DwgText.elApfcCompact, {'rec': rec ?? c.sub}),
  );
}

SldSheet buildElectricalSourceSpine({
  required ElectricalProject project,
  required ElectricalSystemResult result,
  bool horizontal = false,
  DrawingLanguage language = kDefaultDrawingLanguage,
}) {
  final t = DrawingStrings(language);
  final hasSource = project.sources != null ||
      project.dualTransformer ||
      project.transformerKva != null ||
      _hasCapacitorBank(project) ||
      project.supplyKind != SupplyKind.pln ||
      project.supplyCapacityVa != null;
  final hasDemand = result.supply.demandVa.inKilovoltAmperes > 0;
  if (!hasSource && !hasDemand) {
    return const SldSheet(
      prims: [],
      minX: 0,
      minY: 0,
      maxX: 1,
      maxY: 1,
      legend: [],
      supplyNote: '',
    );
  }

  final spine = horizontal
      ? _buildSourceSpineH(project, result, t)
      : _buildSourceSpine(project, result, _ovW, t);
  // Bounds over the spine prims (it extends right for the GENSET / CAPACITOR
  // side nodes and down to the LV main).
  var minX = double.infinity, minY = double.infinity;
  var maxX = -double.infinity, maxY = -double.infinity;
  for (final pr in spine.prims) {
    switch (pr) {
      case SldRect():
        minX = math.min(minX, pr.x);
        minY = math.min(minY, pr.y);
        maxX = math.max(maxX, pr.x + pr.w);
        maxY = math.max(maxY, pr.y + pr.h);
      case SldLine():
        minX = math.min(minX, math.min(pr.x1, pr.x2));
        minY = math.min(minY, math.min(pr.y1, pr.y2));
        maxX = math.max(maxX, math.max(pr.x1, pr.x2));
        maxY = math.max(maxY, math.max(pr.y1, pr.y2));
      case SldLabel():
        minX = math.min(minX, pr.x);
        minY = math.min(minY, pr.y);
      case SldCircle():
        minX = math.min(minX, pr.cx - pr.r);
        minY = math.min(minY, pr.cy - pr.r);
        maxX = math.max(maxX, pr.cx + pr.r);
        maxY = math.max(maxY, pr.cy + pr.r);
    }
  }
  if (!minX.isFinite) {
    minX = 0;
    minY = 0;
    maxX = 1;
    maxY = 1;
  }

  return SldSheet(
    prims: spine.prims,
    minX: minX,
    minY: minY,
    maxX: maxX,
    maxY: maxY,
    // The spine always draws the system-earthing mark (the earth symbol was
    // drawn ⇒ the 'Earth' legend entry is included).
    legend: [
      SldLegendEntry(
          t.note(DwgText.elCodeSource), t.note(DwgText.elLgSource)),
      SldLegendEntry(t.note(DwgText.elCodeEarth), t.note(DwgText.elLgEarth)),
      // Round 65 r2 — a sectioned service's normally-open bus couplers.
      if (_hasOpenCoupler(spine.prims)) _couplerLegend(t),
    ],
    supplyNote: '',
  );
}

/// Round 65 r2 — the legend key for a sectioned service's bus coupler.
SldLegendEntry _couplerLegend(DrawingStrings t) =>
    SldLegendEntry('N.O.', t.note(DwgText.elLgCoupler));

/// Whether [prims] carry a normally-open bus coupler ([_emitOpenCoupler]).
bool _hasOpenCoupler(List<SldPrim> prims) => prims
    .any((p) => p is SldLabel && p.text == 'N.O.' && p.role == SldRole.source);

// ── ZOOMED-OUT building single-line (the whole distribution hierarchy) ───────

/// Compact-node geometry for the overview / riser.
const double _ovW = 168;
const double _ovH = 46;
const double _ovHGap = 26;
const double _ovTierH = 120;

/// Drawing backlog C-3 — the vertical pitch of the rows of a packed grid
/// tier: the box, its bus + feeder tag above (the first row's 37-unit gap),
/// and a clear margin over the row above.
const double _ovGridRowPitch = _ovH + 58;
const double _ovTableRowH = 12;
const double _ovTableTextSize = 7;
const int _ovTableMaxRows = 16;

/// Text size of an OVERVIEW feeder annotation (the size it has always been
/// drawn at) — shared with the collision pass so the boxes match the ink.
const double _ovFeederLabelSize = 6.5;

/// Vertical pitch + budget of the overview's feeder-annotation stagger ladder.
const double _kOvLabelStackH = 9;
const int _kOvStackSlots = 10;

/// Clearance between a BELOW-line overview annotation's glyph top and the
/// branch line it hangs under (drawing units).
const double _kOvBelowClearance = 2.5;

/// The escape ladder for one overview feeder annotation whose default anchor
/// [def] collides: stagger vertically about the default (down, then up,
/// growing) — the tag stays over its own mid segment and never drifts into a
/// neighbouring tier. // VERIFY: a drafting declutter heuristic, not a standard.
///
/// [def] sits 4 units ABOVE the shared mid horizontal (baseline `midY − 4`), so
/// that line is at `def.y + 4`. A below-line slot must hang its whole glyph box
/// (`baseline − size .. baseline`) UNDER the line, else the branch strikes
/// through the text: the first below slot's baseline is therefore
/// `midY + size + clearance` = `def.y + 4 + 6.5 + 2.5` = `midY + 9` (the old
/// `midY + 5` put the box at `[midY − 1.5, midY + 5]`, straddling the line).
/// Further below slots step down by the stack pitch; the above slots stack up
/// from the default by the same pitch.
List<(double, double)> _ovLabelLadder((double, double) def) {
  const firstBelow = 4 + _ovFeederLabelSize + _kOvBelowClearance;
  return [
    def,
    for (var k = 0; k < _kOvStackSlots; k++)
      (
        def.$1,
        k.isEven
            ? def.$2 + firstBelow + (k ~/ 2) * _kOvLabelStackH
            : def.$2 - ((k + 1) ~/ 2) * _kOvLabelStackH,
      ),
  ];
}

/// Assumed building power factor — only the FALLBACK for a panel result with
/// no recorded per-board VA ([ElectricalPanelResult.demandVa]); mirrors
/// `compute.dart`'s `assumedBuildingPf` but inlined to keep this pure drawing
/// file free of the compute dependency. A representative estimate, NOT an
/// SNI/PUIL clause. // VERIFY
const double _assumedPanelPf = 0.85;

/// Resolve, per CHILD panel id, the PARENT'S feeding circuit (project model, for
/// the cable family) + its sized [ElectricalCircuitResult] (for the cable CSA +
/// breaker). Used to label each feeder run with its real cable + breaker. A
/// child whose feeding circuit or sized result can't be resolved is absent ⇒ its
/// feeder is left UNLABELLED (never fabricated). Shared by the overview + riser.
(Map<String, ElectricalCircuit>, Map<String, ElectricalCircuitResult>)
    _feederLabelLookups(
  ElectricalProject project,
  ElectricalSystemResult result,
  Map<String, String> parentOf,
) {
  final feederCircuitOf = <String, ElectricalCircuit>{};
  for (final parent in project.panels) {
    for (final c in parent.circuits) {
      final child = c.feedsPanelId;
      if (child != null && result.panels.containsKey(child)) {
        feederCircuitOf[child] = c;
      }
    }
  }
  final feederResultOf = <String, ElectricalCircuitResult>{};
  feederCircuitOf.forEach((child, circ) {
    final par = parentOf[child];
    final pr = par == null ? null : result.panels[par];
    if (pr == null) return;
    for (final cr in pr.circuits) {
      if (cr.circuitId == circ.id) {
        feederResultOf[child] = cr;
        break;
      }
    }
  });
  return (feederCircuitOf, feederResultOf);
}

/// The feeder cable + breaker (+ run length) annotation for a resolvable feeder,
/// e.g. `NYY 4x50 mm2 · MCCB 250A 3ph · 24.0 m`. The LENGTH (N8) is the run the
/// solve already used for the feeder (geo-derived when placed, else the manual
/// length) — appended only when a real length exists, never fabricated. Null
/// when the child's feeding circuit or its sized result is unresolved (⇒ omit
/// the label rather than guess). ASCII-safe (the bundled middle dot is allowed).
/// [parentThreePhase] marks a single-phase feeder leaving a THREE-phase board:
/// its device is a 2-pole (L + N) breaker, so the token reads `2P` (E8b) — the
/// same convention the compact overview node already prints. A single-phase
/// feeder from a single-phase board is unchanged.
String? _feederConnLabel(
  Map<String, ElectricalCircuit> feederCircuitOf,
  Map<String, ElectricalCircuitResult> feederResultOf,
  String child, {
  bool parentThreePhase = false,
  bool withLength = true,
  String? lengthOverride,
}) {
  final cr = feederResultOf[child];
  final circ = feederCircuitOf[child];
  if (cr == null || circ == null) return null;
  final poles = cr.threePhase ? 3 : 1;
  // Round 45 — [withLength] false gives the length-free spec the TIPIKAL key
  // groups on; [lengthOverride] prints a typical node's member length range.
  final length = !withLength
      ? ''
      : lengthOverride != null
          ? ' · $lengthOverride'
          : cr.lengthM > 0
              ? ' · ${planLengthLabel(Length(cr.lengthM))}'
              : '';
  final twoPole = parentThreePhase && !cr.threePhase;
  // Round 43 — the conductor-unprotected mark rides the feeder label too.
  final iz = cr.cable.ampacityReached ? '' : ' Iz!';
  return '${cableRunLabel(circ, cr.cable.csaMm2, cr.threePhase, cores: cr.grounding.cores, runs: cr.cable.runsPerPhase, peCsaMm2: cr.grounding.peCsaMm2, neutralCsaMm2: cr.grounding.neutralCsaMm2)} · '
      '${breakerScheduleLabel(cr.breaker, poles, twoPole: twoPole)}$length$iz';
}

/// True when [child]'s PARENT board is three-phase (so a single-phase feeder to
/// it is a 2-pole device — see [_feederConnLabel]). Shared by the overview + the
/// riser so both read identically.
bool _parentIsThreePhase(
  Map<String, String> parentOf,
  ElectricalSystemResult result,
  String child,
) {
  final par = parentOf[child];
  final pr = par == null ? null : result.panels[par];
  return pr?.system.isThreePhase ?? false;
}

/// The compact-node sub-line: `<In>A <poles>P · <kW> kW / <kVA> kVA` (the panel's
/// incomer rating + diversified demand in both kW and kVA). Shared by the
/// overview + riser so they read identically. ASCII-safe.
///
/// Round 15 (drafting-visual-2-3) — the kVA is the board's OWN per-circuit VA
/// (the basis `computeSystem` sums into the supply note), so a single-root
/// sheet prints ONE apparent power for one demand (the node used W / 0.85 =
/// 44.9 kVA beside a 44.1 kVA supply note). The flat PF is the fallback only.
String _compactNodeSubLine(ElectricalPanelResult p,
    {ElectricalPanel? model, DrawingLanguage? language}) {
  // Round 23 (elec-drafting-2-5) — a saturated incomer says so on the node.
  final head = '${_num(p.incomer.breaker.ratingA.amperes)}A '
      '${p.incomer.poles}P'
      '${incomerOverRangeSuffix(p.incomer, withNeeds: false, language: language)}';
  // Round 23 (elec-drafting-2-7) — a capacitor-only board carries no real
  // power (Round 11): print its bank rating, never '0 kW / 0 kVA'. The bank's
  // kvar is the MODEL way's rating (the solved way carries 0 W by design).
  var kvar = 0.0;
  for (final c in model?.circuits ?? const <ElectricalCircuit>[]) {
    if (c.loadKind == LoadKind.capacitor) kvar += c.loadW;
  }
  if (p.demandW <= 0 && kvar > 0) {
    return '$head · ${_num(kvar / 1000)} kvar';
  }
  return '$head · ${_num(p.demandW / 1000)} kW / '
      '${_num(p.demandVaOrEstimate(fallbackPf: _assumedPanelPf) / 1000)} kVA';
}

/// Parent-of map over the feeder graph (childPanelId -> parentPanelId), limited
/// to children that have a result. Shared by the overview + riser layouts.
Map<String, String> _parentOf(
    ElectricalProject project, ElectricalSystemResult result) {
  final parentOf = <String, String>{};
  for (final parent in project.panels) {
    for (final c in parent.circuits) {
      final child = c.feedsPanelId;
      if (child != null && result.panels.containsKey(child)) {
        parentOf[child] = parent.id;
      }
    }
  }
  return parentOf;
}

/// The set of ESSENTIAL panel ids — a panel is essential when it is on the
/// genset-backed (emergency) supply (its explicit [ElectricalPanel.essential]
/// flag), when its name marks it emergency (EMERGENCY / ESSENTIAL / DARURAT), or
/// when its parent is essential (the property propagates DOWN the emergency
/// sub-tree). A single life-safety WAY does NOT make a whole board essential.
/// Shared by the overview + riser so their colour split is derived identically,
/// and PUBLIC so the interactive single-line canvas colours essential boards the
/// same red. `result.order` is root-first ⇒ a parent is decided before children.
Set<String> essentialPanelIds(
    ElectricalProject project, ElectricalSystemResult result) {
  final modelById = {for (final p in project.panels) p.id: p};
  final parentOf = _parentOf(project, result);

  // A panel is ESSENTIAL (red, emergency SUPPLY) when it is on the genset-backed
  // bus — its explicit `essential` flag — or its name marks it emergency. A
  // single life-safety WAY (e.g. a fire-pump feeder) on an otherwise-normal
  // board does NOT make the whole board essential (that would wrongly paint a
  // main board + all its sub-boards red); the emergency-supply flag is the cue.
  bool ownEssential(ElectricalPanelResult p) {
    if (isEssentialByName(p.name)) return true;
    return modelById[p.panelId]?.essential ?? false;
  }

  final essential = <String>{};
  for (final id in result.order) {
    final p = result.panels[id];
    if (p == null) continue;
    final par = parentOf[id];
    if ((par != null && essential.contains(par)) || ownEssential(p)) {
      essential.add(id);
    }
  }
  return essential;
}

// ── Source-chain schematic SYMBOLS (IEC 60617) ───────────────────────────────
// The utility incoming is a real single-line, not a row of boxes: the
// transformer is the two-winding double circle, the genset a circle-G, the
// capacitor bank the two-plate symbol, the utility a supply circle, and a main
// switchboard a busbar. Each emits sealed [SldPrim]s so the PDF / DXF / canvas
// renderers draw them identically (golden rule 5).

/// A DELTA (triangle, pointing up) winding mark inside a circle at ([cx],[cy]).
void _emitDelta(
    List<SldPrim> out, double cx, double cy, double r, SldRole role) {
  final s = r * 0.62;
  final ax = cx, ay = cy - s; // apex
  final bx = cx - s * 0.87, by = cy + s * 0.5;
  final dx = cx + s * 0.87, dy = cy + s * 0.5;
  out
    ..add(SldLine(ax, ay, bx, by, role: role))
    ..add(SldLine(bx, by, dx, dy, role: role))
    ..add(SldLine(dx, dy, ax, ay, role: role));
}

/// A WYE (star, three legs at 90/210/330°) winding mark inside a circle.
void _emitWye(List<SldPrim> out, double cx, double cy, double r, SldRole role) {
  final s = r * 0.62;
  out
    ..add(SldLine(cx, cy, cx, cy - s, role: role)) // up
    ..add(SldLine(cx, cy, cx - s * 0.87, cy + s * 0.5, role: role)) // down-left
    ..add(
        SldLine(cx, cy, cx + s * 0.87, cy + s * 0.5, role: role)); // down-right
}

/// Two-winding TRANSFORMER at the two given circle centres (primary = circle 1
/// with a DELTA winding, secondary = circle 2 with a WYE — the Dyn vector group
/// the project transformers use). The spine connectors enter as the leads.
void _emitTransformerPair(List<SldPrim> out, double c1x, double c1y, double c2x,
    double c2y, double r, SldRole role) {
  out
    ..add(SldCircle(c1x, c1y, r, weight: SldWeight.medium, role: role))
    ..add(SldCircle(c2x, c2y, r, weight: SldWeight.medium, role: role));
  _emitDelta(out, c1x, c1y, r, role);
  _emitWye(out, c2x, c2y, r, role);
}

/// Two-winding TRANSFORMER, circles STACKED vertically (primary above), centred
/// on [cx] within the slot [topY..topY+h] — for the vertical overview/riser spine.
void _emitTransformer(
    List<SldPrim> out, double cx, double topY, double h, SldRole role) {
  final r = (h * 0.28).clamp(8.0, 13.0);
  _emitTransformerPair(
      out, cx, topY + h / 2 - r * 0.65, cx, topY + h / 2 + r * 0.65, r, role);
}

/// Utility / MV-incoming BOWTIE (two triangles meeting at a point) — the
/// isolator/incoming symbol on the far left of the DXF, centred at ([cx],[cy]).
///
/// Round 17 (drafting-visual-3-3) — [vertical] draws the bowtie ALONG a
/// vertical conductor (apexes meeting on the Y axis, bars horizontal at
/// `cy ± r`), so on the vertical source spine the isolator sits IN SERIES
/// with the riser lead instead of across it.
void _emitBowtie(
    List<SldPrim> out, double cx, double cy, double r, SldRole role,
    {bool vertical = false}) {
  final t = r * 0.9;
  if (vertical) {
    out
      ..add(SldLine(cx - t, cy - r, cx + t, cy - r,
          weight: SldWeight.medium, role: role))
      ..add(SldLine(cx - t, cy - r, cx, cy, role: role))
      ..add(SldLine(cx + t, cy - r, cx, cy, role: role))
      ..add(SldLine(cx - t, cy + r, cx + t, cy + r,
          weight: SldWeight.medium, role: role))
      ..add(SldLine(cx - t, cy + r, cx, cy, role: role))
      ..add(SldLine(cx + t, cy + r, cx, cy, role: role));
    return;
  }
  // Left triangle (apex at centre), right triangle (apex at centre).
  out
    ..add(SldLine(cx - r, cy - t, cx - r, cy + t,
        weight: SldWeight.medium, role: role))
    ..add(SldLine(cx - r, cy - t, cx, cy, role: role))
    ..add(SldLine(cx - r, cy + t, cx, cy, role: role))
    ..add(SldLine(cx + r, cy - t, cx + r, cy + t,
        weight: SldWeight.medium, role: role))
    ..add(SldLine(cx + r, cy - t, cx, cy, role: role))
    ..add(SldLine(cx + r, cy + t, cx, cy, role: role));
}

/// A small labelled PANEL BOX (MVMDP / LVMDP) centred on the baseline — the DXF
/// draws each distribution board as a rectangle, not a busbar.
///
/// Round 15 (drafting-visual-2-7) — a label that would not clear the box once
/// the plot fit grows it to the minimum plotted size (allowance
/// [_kPanelBoxLabelGrowth] over the 8-unit size, bold ≈ [_kBoldWidthFactor] ×
/// Helvetica) WRAPS onto two centred lines at the space nearest its middle
/// ('PANEL UTAMA' / 'TEGANGAN MENENGAH') instead of running into the right
/// border. A label that fits keeps the original left-anchored single line.
void _emitPanelBox(List<SldPrim> out, double cx, double cy, double w, double h,
    String label, SldRole role) {
  const pad = 5.0;
  out.add(SldRect(cx - w / 2, cy - h / 2, w, h, role: role));
  double grownW(String s) =>
      helveticaTextWidth(s, 8) * _kBoldWidthFactor * _kPanelBoxLabelGrowth;
  final spaces = [
    for (var i = 0; i < label.length; i++)
      if (label[i] == ' ') i,
  ];
  if (grownW(label) <= w - 2 * pad || spaces.isEmpty || h < 24) {
    out.add(SldLabel(cx - w / 2 + pad, cy + 3, label,
        size: 8, bold: true, role: role));
    return;
  }
  final mid = label.length / 2;
  final cut =
      spaces.reduce((a, b) => (a - mid).abs() <= (b - mid).abs() ? a : b);
  final lines = [label.substring(0, cut), label.substring(cut + 1)];
  for (var i = 0; i < 2; i++) {
    final lw = helveticaTextWidth(lines[i], 8) * _kBoldWidthFactor;
    out.add(SldLabel(cx - lw / 2, cy - 2 + i * 10, lines[i],
        size: 8, bold: true, role: role));
  }
}

/// Helvetica-Bold is ~10 % wider than the regular AFM widths
/// [helveticaTextWidth] measures. // drafting estimate, not a standard value.
const double _kBoldWidthFactor = 1.1;

/// Allowance for the plot fit growing an 8-unit label to the minimum plotted
/// size (8 → ~8.5 on an A3 riser; 25 % covers the denser sheets).
const double _kPanelBoxLabelGrowth = 1.25;

/// GENERATOR (genset): a circle with a centred "G".
void _emitGenerator(
    List<SldPrim> out, double cx, double cy, double r, SldRole role) {
  out.add(SldCircle(cx, cy, r, weight: SldWeight.medium, role: role));
  out.add(SldLabel(cx - 3.5, cy + 4, 'G', size: 11, bold: true, role: role));
}

/// The IEC 60617 EARTH mark: a short vertical drop lead into three SHORTENING
/// horizontal bars (widest at the top), centred on [cx] with the drop starting
/// at [topY]. Pure [SldLine] prims (no new SldPrim subtype) so the PDF / DXF /
/// canvas renderers draw it identically (golden rule 5).
void _emitEarth(List<SldPrim> out, double cx, double topY, SldRole role) {
  const drop = 9.0; // vertical lead into the bars
  const halfWidths = [8.0, 5.0, 2.0]; // bars narrow toward the bottom
  const barGap = 3.0;
  final barY = topY + drop;
  out.add(SldLine(cx, topY, cx, barY, weight: SldWeight.medium, role: role));
  for (var i = 0; i < halfWidths.length; i++) {
    final y = barY + i * barGap;
    out.add(SldLine(cx - halfWidths[i], y, cx + halfWidths[i], y, role: role));
  }
}

/// CAPACITOR: two parallel plates with leads, centred on ([cx],[cy]).
void _emitCapacitor(List<SldPrim> out, double cx, double cy, SldRole role) {
  const pw = 9.0; // half plate width
  out.add(SldLine(cx - pw, cy - 3, cx + pw, cy - 3,
      weight: SldWeight.medium, role: role));
  out.add(SldLine(cx - pw, cy + 3, cx + pw, cy + 3,
      weight: SldWeight.medium, role: role));
  out.add(SldLine(cx, cy - 11, cx, cy - 3, role: role)); // top lead
  out.add(SldLine(cx, cy + 3, cx, cy + 11, role: role)); // bottom lead
}

/// BATTERY (IEC 60617): a long/short plate PAIR (the classic cell) doubled to
/// mark a bank, with leads — pure [SldLine] prims so every renderer draws it
/// identically (golden rule 5). Centred on ([cx],[cy]).
void _emitBattery(List<SldPrim> out, double cx, double cy, SldRole role) {
  const long = 9.0, short = 4.0; // half plate widths
  // Two cells: long/short, long/short, 4 px pitch, centred on cy.
  const ys = [-6.0, -2.0, 2.0, 6.0];
  for (var i = 0; i < ys.length; i++) {
    final half = i.isEven ? long : short;
    out.add(SldLine(cx - half, cy + ys[i], cx + half, cy + ys[i],
        weight: i.isEven ? SldWeight.medium : SldWeight.thin, role: role));
  }
  out.add(SldLine(cx, cy - 13, cx, cy - 6, role: role)); // top lead
  out.add(SldLine(cx, cy + 6, cx, cy + 13, role: role)); // bottom lead
}

/// SOLAR PV ARRAY: a small cell rectangle with its two internal division lines
/// (the panel-grid convention) + a lead — pure prims, no new subtype.
void _emitPvArray(List<SldPrim> out, double cx, double cy, SldRole role) {
  const w = 22.0, h = 14.0;
  final x = cx - w / 2, y = cy - h / 2;
  out.add(SldRect(x, y, w, h, role: role));
  out.add(SldLine(x + w / 3, y, x + w / 3, y + h, role: role));
  out.add(SldLine(x + 2 * w / 3, y, x + 2 * w / 3, y + h, role: role));
  out.add(SldLine(cx, y - 7, cx, y, role: role)); // top lead
}

/// True when the project's service is a DECLARED medium-voltage (TM)
/// connection with a customer substation — an explicit transformer rating or
/// the dual-transformer flag. Everything else is a low-voltage (TR) direct
/// service: PLN metering at 220/380 V with NO customer MV station, no
/// customer transformer and no separate utility-side LV main, so the spine
/// must never fabricate them (a house on a 33 kVA daya tersambung has no
/// TRAFO to draw). Distributed sources (genset / solar / battery /
/// capacitor) do NOT imply an MV service — they hang off the LV side of
/// whichever service exists.
///
/// Round 29 — the engine's ONE predicate ([isDeclaredMvService]): a declared
/// connection capacity above the PLN LV ceiling is a TM (MV) service too.
bool _isMvService(ElectricalProject project) => isDeclaredMvService(project);

/// Drawing backlog C-5 (ii) — the short sheet form of the
/// `service-capacity-below-demand` judge, printed beside the supply head on
/// E-301 / E-401 when (and only when) that warning fired: the declared
/// connection capacity beside the solved demand. Two lines joined by '\n';
/// null when the judge is silent or no capacity is declared (never invented).
///
/// Consultant-draft round N-2 — printed in [language] (the sheet's).
String? supplyCapacityShortfallNote(
    ElectricalProject project, ElectricalSystemResult result,
    {DrawingLanguage language = kDefaultDrawingLanguage}) {
  final t = DrawingStrings(language);
  final cap = project.supplyCapacityVa;
  if (cap == null || !(cap.inKilovoltAmperes > 0)) return null;
  const code = 'service-capacity-below-demand';
  final fired = result.warnings.any((w) => w.code == code) ||
      result.panels.values.any((p) => p.warnings.any((w) => w.code == code));
  if (!fired) return null;
  final capKva = _num(cap.inKilovoltAmperes);
  final demKva = result.supply.demandVa.inKilovoltAmperes;
  final head = demKva > cap.inKilovoltAmperes
      ? t.note(DwgText.elWarnDemand, {'d': _num(demKva), 'c': capKva})
      : t.note(DwgText.elWarnPhase, {'c': capKva});
  return '$head\n${t.note(DwgText.elWarnRaise)}';
}

/// The SUPPLY-head node name for the project's primary supply kind, with the
/// declared connection capacity appended when set (`PLN MV STATION 197 kVA` /
/// compact `PLN 197 kVA`). PLN with no capacity keeps today's exact labels ⇒
/// byte-identical defaults. [mv] marks a declared MV service — only then is
/// the PLN head an "MV STATION"; an LV direct service reads plain `PLN`.
String _supplyHeadLabel(ElectricalProject project, DrawingStrings t,
    {required bool compact, bool mv = true}) {
  final cap = project.supplyCapacityVa == null
      ? ''
      : ' ${_num(project.supplyCapacityVa!.inKilovoltAmperes)} kVA';
  return switch (project.supplyKind) {
    // Drawing backlog C-5 (i) — a DECLARED MV service names its voltage (the
    // supply design's PLN TM figure, `mvVoltageV`, the one the report prints).
    SupplyKind.pln => compact || !mv
        ? 'PLN$cap'
        : t.note(DwgText.elSrcPlnMv,
            {'kv': _num(mvVoltageV / 1000), 'cap': cap}),
    SupplyKind.generator => t.note(
        compact ? DwgText.elSrcGensetCompact : DwgText.elSrcGenset,
        {'cap': cap}),
    SupplyKind.solar => compact
        ? 'PV$cap'
        : t.note(DwgText.elSrcSolar, {'cap': cap}),
  };
}

/// `backs NN% of load` — the declared/sized genset kVA against the building
/// demand kVA, capped at 100 (an oversized set still backs the whole load, it
/// does not back 250% of it). Null when there is no demand or no rating — no
/// honest ratio to print, so nothing is printed.
/// Round 16 — the transformer figure for the drawings: [serviceTransformer]
/// (`n x <kVA>` when the study needs several units).
///
/// Round 65 r2 (elec-convergence-17-sectioned-service-drawn-as-paralleled-
/// transformers) — [perSectionText] is the rating of ONE section's unit(s)
/// on a SECTIONED service ([serviceSections] > 1): the sections are drawn as
/// separate transformers on separate LV sections joined by a normally-open
/// coupler (the fault study rates every device on ONE section), never as
/// `n x kVA` paralleled onto one LV main.
({double totalKva, String text, String perSectionText})? _transformerFig(
    ElectricalProject project, ElectricalSystemResult result) {
  final t = serviceTransformer(project, result);
  if (t == null) return null;
  final sections = serviceSections(project);
  final perSection = math.max(1, t.units ~/ math.max(1, sections));
  return (
    totalKva: t.kva * t.units,
    text: t.units > 1 ? '${t.units} x ${_num(t.kva)}' : _num(t.kva),
    perSectionText:
        perSection > 1 ? '$perSection x ${_num(t.kva)}' : _num(t.kva),
  );
}

/// Round 65 r2 — the label of section [i]'s transformer ('TX-1 1600 kVA').
String _sectionTxName(
        ({double totalKva, String text, String perSectionText})? fig, int i,
        {String prefix = 'TX'}) =>
    (fig != null && fig.totalKva > 0)
        ? '$prefix-${i + 1} ${fig.perSectionText} kVA'
        : '$prefix-${i + 1}';

/// Round 65 r2 — a normally-open bus coupler on a straight tie between two
/// LV sections ([a] to [b] along the run at [at]; [vertical] runs it down a
/// column): the tie with an OPEN blade in its middle and an 'N.O.' mark.
void _emitOpenCoupler(
    List<SldPrim> out, double a, double b, double at, SldRole role,
    {bool vertical = false}) {
  final m = (a + b) / 2;
  if (vertical) {
    out.add(SldLine(at, a, at, m - 7, weight: SldWeight.medium, role: role));
    out.add(SldLine(at, m - 7, at + 8, m + 6,
        weight: SldWeight.medium, role: role));
    out.add(SldLine(at, m + 7, at, b, weight: SldWeight.medium, role: role));
    out.add(SldLabel(at + 11, m + 3, 'N.O.', size: 7, role: role));
  } else {
    out.add(SldLine(a, at, m - 7, at, weight: SldWeight.medium, role: role));
    out.add(SldLine(m - 7, at, m + 6, at - 8,
        weight: SldWeight.medium, role: role));
    out.add(SldLine(m + 7, at, b, at, weight: SldWeight.medium, role: role));
    out.add(SldLabel(m - 8, at - 12, 'N.O.', size: 7, role: role));
  }
}

/// The GENSET figure for the drawings, sized in ONE place (Round 12,
/// report-recompute-genset-prime-kva-mismatch): [sizeGenerator] — the same
/// call the report's power one-line makes — so a PRIME-mode set carries its
/// 1.25× continuous-duty uplift on every drawing too (the drawings used to
/// snap the bare backup demand: 82 kVA drawn vs 100 kVA reported). A forced
/// nameplate is printed verbatim.
///
/// Round 16 — sized on the backup kW as well ([backupW]): a set delivers
/// only 0.8 × its kVA in kW, so a load above cos φ 0.8 is kW-limited.
({double totalKva, String text}) _gensetKva(
    ApparentPower backupVa, GeneratorSource gen, Power backupW,
    {ApparentPower? minKvaForStart, ApparentPower? minKvaForAds}) {
  if (gen.kva != null) {
    // Round 44 — a forced plant of n sets prints `n x <kVA>`.
    final k = gen.kva!.inKilovoltAmperes;
    final n = gen.units;
    return (totalKva: k * n, text: n > 1 ? '$n x ${_num(k)}' : _num(k));
  }
  final r = sizeGenerator(backupVa,
      mode: gen.mode,
      backupPower: backupW,
      // Round 70 — the set that starts its largest motor.
      minKvaForStart: minKvaForStart,
      // Backlog B-3 — and disconnects its auto-sized ways on its own fault.
      minKvaForAds: minKvaForAds);
  final unit = r.ratingKva.inKilovoltAmperes;
  return (
    totalKva: unit * r.units,
    text: r.units > 1 ? '${r.units} x ${_num(unit)}' : _num(unit),
  );
}

/// Fix round 6 (C8, 2026-11-20) — the BACKED SHARE beside the genset: the
/// load the set actually backs ([gensetBackupDemandW], the essential / backed
/// boards — the figure the calc report and E-501's essential bus print)
/// against the building demand, `backs 352.4 of 914.9 kW (39%)`. It used to
/// print the set's RATING against the demand ('backs 70% of load' for an
/// 800 kVA set: 640 kW / 914.9 kW), which no other surface printed and
/// which read as the backed share. Null without a demand or a backed load.
String? _gensetBackupPctLabel(
    double backupW, double demandW, DrawingStrings t) {
  if (demandW <= 0 || backupW <= 0) return null;
  final pct = math.min(100.0, backupW / demandW * 100).round();
  return t.note(DwgText.elBacks, {
    'a': (backupW / 1000).toStringAsFixed(1),
    'b': (demandW / 1000).toStringAsFixed(1),
    'p': '$pct',
  });
}

/// The BATTERY node labels: headline (+ sized bank kWh when the demand gives an
/// honest critical load — the SAME `sizeBattery` basis the power one-line uses)
/// and the chemistry/autonomy sub-line. Zero demand ⇒ headline stays 'BATTERY'
/// (a bank size derived from nothing would be fabricated).
///
/// Round 16 — the critical load is the REAL demand W ([demandW]) when known
/// (the same basis the power one-line now sizes on), not demandVa × 0.8.
(String, String) _batteryNodeLabels(ElectricalProject project,
    ApparentPower demandVa, double demandW, DrawingStrings t) {
  final batt = project.sources!.battery!;
  var head = t.note(DwgText.elBattery);
  if (demandVa.voltAmperes > 0) {
    final sized = sizeBattery(
      Power(demandW > 0 ? demandW : demandVa.voltAmperes * kGeneratorPf),
      autonomyHours: batt.autonomyHours,
      chemistry: batt.chemistry,
    );
    head = t.note(DwgText.elBatteryKwh,
        {'k': _num(sized.installedKwh.inKilowattHours)});
  }
  final chem = batt.chemistry == BatteryChemistry.leadAcid
      ? t.note(DwgText.elChemLeadAcid)
      : batt.chemistry.label;
  final sub = t.note(DwgText.elAutonomy,
      {'chem': chem, 'h': _num(batt.autonomyHours)});
  return (head, sub);
}

/// The SOLAR PV node labels: headline with the installed array kWp (input
/// arithmetic: panels × Wp) and the panel-count sub-line.
(String, String) _solarNodeLabels(ElectricalProject project, DrawingStrings t) {
  final solar = project.sources!.solar!;
  final kwp = solar.panels * solar.panelWp / 1000;
  return (
    t.note(DwgText.elSolarKwp, {'k': _num(kwp)}),
    '${solar.panels} x ${solar.panelWp} Wp',
  );
}

/// Round 10 (elec-drawing-props-1) — how far below a side-source node's
/// centre its drawing reaches: the sub-label baseline at +12 plus its 7.5 pt
/// descent (~1.6), which also clears every side glyph's half-height (≤ 13).
const double _sideNodeBottom = 14;

/// A built source spine: its prims, height, the default feed anchor and —
/// Round 65 r2 — the feed x of each service-entrance board on a SECTIONED
/// service (the column of the LV section [serviceSectionOfRoot] puts it on;
/// empty ⇒ every root feeds from [feedX]).
typedef _Spine = ({
  List<SldPrim> prims,
  double height,
  double feedX,
  double feedY,
  Map<String, double> rootFeedX,
});

/// The feed x a root board's supply lead leaves the spine at.
double _spineFeedX(_Spine s, String rootId) => s.rootFeedX[rootId] ?? s.feedX;

/// Round 65 r2 — the vertical offset of a root's supply-lead ROW on a
/// sectioned spine: each section's horizontal rides its own row (12 units
/// apart, centred on the legacy mid row), so two sections' leads never merge
/// into one line that would read as the sections paralleled. 0 when the
/// spine has one section (byte-identical).
double _spineRowDy(_Spine s, String rootId) {
  final x = s.rootFeedX[rootId];
  if (x == null) return 0;
  final xs = s.rootFeedX.values.toSet().toList()..sort();
  if (xs.length < 2) return 0;
  return (xs.indexOf(x) - (xs.length - 1) / 2) * 12;
}

/// Round 65 r2 — pitch of the per-section transformer / LV-section columns.
const double _sectionColPitch = _ovW + 40;

/// Synthesize the utility source spine drawn ABOVE the panel tree (overview) or
/// the top floor band (riser). On a DECLARED MV service (`_isMvService`):
/// PLN MV STATION -> PANEL UTAMA TEGANGAN MENENGAH -> TRANSFORMER <kVA> ->
/// PANEL UTAMA TEGANGAN RENDAH, with optional GENSET / CAPACITOR / SOLAR /
/// BATTERY hanging off the LV bus. On an LV (TR) direct service — the default
/// — the chain is the SUPPLY HEAD ONLY (no fabricated substation): the side
/// sources drop from a short right-hand trunk off the head, and the earthing
/// mark hangs at the service entrance. All nodes are `SldRole.source`.
/// Returns the prims, the spine HEIGHT (to push the tree/floors down by), and
/// the feed anchor (the bottom-centre of the last chain node) the roots
/// connect up to.
///
/// Sizing is DERIVED from existing sizers only (no invented physics): on an
/// MV service with no explicit rating (dual-tx), the transformer + genset kVA
/// snap to the genset ladder (`selectGeneratorUnits` — `n x 2500` past the
/// top rung, never a silent saturation) against the building demand VA — all
/// `// VERIFY`.
_Spine _buildSourceSpine(
  ElectricalProject project,
  ElectricalSystemResult result,
  double centreX,
  DrawingStrings t,
) {
  final prims = <SldPrim>[];
  final nodeX = centreX - _ovW / 2;
  final demandVa = result.supply.demandVa;
  final isMv = _isMvService(project);
  // Round 65 r2 (elec-convergence-17) — a sectioned service ([serviceSections]
  // > 1): one transformer and one LV section per section, the sections joined
  // by normally-open bus couplers, each service-entrance board hung under the
  // section the loading judge put it on.
  final sections = serviceSections(project);
  final sectioned = isMv && sections > 1;

  // MV-chain transformer kVA — Round 16: the SAME [serviceTransformer] the
  // study and the schedule use (declared rating, else the dual-tx study pick
  // on the transformer ladder). Blank when neither is known.
  final txFig = _transformerFig(project, result);
  // Fix round F7 — the label comes from the ONE arrangement the power
  // one-line (E-501) draws its transformer from.
  // Round N-2 — composed in the drawing language from the arrangement's
  // structured figure (its English side is the arrangement's own label).
  final txKva = serviceArrangementOf(project, result).transformerKva;
  final txLabel = txKva == null
      ? t.note(DwgText.elTransformer)
      : t.note(DwgText.elTransformerKva, {'kva': txKva});
  // Fix round 3 (O3) — the standby genset's transfer switch (ATS / COS) and
  // the board(s) it transfers, from the ONE declared service arrangement the
  // power one-line draws.
  final transfer = serviceArrangementOf(project, result).transfer;
  // Backlog E-3 — the MV transformer feeder's device (HV HRC fuse, or MV CB
  // + relay on its CT), printed beside the MV main.
  final mvDeviceEn =
      isMv ? serviceMvProtection(project, result)?.device : null;
  // Round N-2 — the device text's fixed phrases in the drawing language.
  final mvDevice = mvDeviceEn == null ? null : _P1Text(t).phrases(mvDeviceEn);

  // The vertical spine, top -> bottom. The MV station chain exists ONLY on a
  // declared MV service — an LV direct service is just its supply head.
  // Each spine element carries its SYMBOL kind so it draws as a real
  // single-line device, not a labelled box.
  final spine = <({String name, String? sub, String kind})>[
    (
      name: _supplyHeadLabel(project, t, compact: false, mv: isMv),
      sub: supplyCapacityShortfallNote(project, result,
          language: t.language),
      kind: 'supply'
    ),
    if (isMv) ...[
      (
        name: t.note(DwgText.elMvMainName),
        sub: t.note(DwgText.elMvMainSub),
        kind: 'mvMain'
      ),
      // Round 65 r2 — a SECTIONED service draws one transformer + one LV
      // section per section below the MV main (after this loop), never one
      // 'n x kVA' unit on one LV main.
      if (!sectioned) ...[
        (name: txLabel, sub: null, kind: 'transformer'),
        (
          name: t.note(DwgText.elLvMainName),
          sub: t.note(DwgText.elLvMainSub),
          kind: 'bus'
        ),
      ],
    ],
  ];

  const role = SldRole.source;
  var y = 0.0;
  double? prevBottom;
  for (final node in spine) {
    final midY = y + _ovH / 2;
    // The vertical riser leg from the previous element's bottom into this one.
    if (prevBottom != null) {
      prims.add(SldLine(centreX, prevBottom, centreX, y,
          weight: SldWeight.medium, role: role));
    }
    switch (node.kind) {
      case 'transformer':
        _emitTransformer(prims, centreX, y, _ovH, role);
        // kVA label to the RIGHT of the windings.
        prims.add(SldLabel(centreX + 22, midY + 3, node.name,
            size: 8.5, bold: true, role: role));
      case 'supply':
        // The incoming isolator (bowtie). On an LV head-only chain the label
        // moves ABOVE the symbol — the side-source trunk leaves at mid-height
        // to the right, exactly where the MV label used to sit.
        _emitBowtie(prims, centreX, midY, 11, role, vertical: true);
        // The outgoing lead from the isolator's lower bar down to the band
        // bottom, where the next riser leg / root feeder picks up — the
        // symbol no longer floats 13 units above its conductor.
        prims.add(SldLine(centreX, midY + 11, centreX, y + _ovH,
            weight: SldWeight.medium, role: role));
        prims.add(SldLabel(centreX + 22, isMv ? midY + 3 : midY - 14, node.name,
            size: 8.5, bold: true, role: role));
        // Drawing backlog C-5 (ii) — the declared-capacity shortfall, in the
        // judge's own words (short form): under the head on an MV chain,
        // above it on an LV head (its side-source trunk leaves at mid-height).
        if (node.sub != null) {
          final lines = node.sub!.split('\n');
          for (var k = 0; k < lines.length; k++) {
            final ly = isMv
                ? midY + 14 + 10 * k
                : midY - 25 - 10 * (lines.length - 1 - k);
            prims.add(SldLabel(centreX + 22, ly, lines[k],
                size: 7.5, bold: true, role: SldRole.essential));
          }
        }
      case 'bus':
      case 'mvMain':
      default:
        // A distribution board: a labelled BOX (the DXF convention), with the
        // tier sub below it.
        _emitPanelBox(prims, centreX, midY, _ovW, _ovH - 8, node.name, role);
        if (node.sub != null) {
          // drafting-9: baseline 7 below the band so the caption's capitals
          // clear the box's bottom edge (at y + _ovH - 4) even after the plot
          // fit grows the caption to the minimum plotted size.
          prims.add(
              SldLabel(nodeX, y + _ovH + 7, node.sub!, size: 7.5, role: role));
        }
        // Backlog E-3 — right of the riser leg, under the MV main box.
        if (node.kind == 'mvMain' && mvDevice != null) {
          prims.add(SldLabel(centreX + 6, y + _ovH + 7, mvDevice,
              size: 7.5, role: role));
        }
    }
    prevBottom = y + _ovH;
    y += _ovH + _ovHGap;
  }
  // The LV main's horizontal extent (the earth mark hangs off its left edge,
  // the side sources' collector off its right edge).
  var lvBoxLeft = nodeX;
  var lvBoxRight = nodeX + _ovW;
  var feedX = centreX;
  final rootFeedX = <String, double>{};
  if (sectioned) {
    // MV bus below the MV main, one column per section: a drop into the
    // section's transformer, the transformer, and the section's LV board;
    // adjacent LV sections joined by a normally-open coupler.
    final xs = [
      for (var i = 0; i < sections; i++)
        centreX + (i - (sections - 1) / 2) * _sectionColPitch,
    ];
    final mvBottom = prevBottom!;
    final busY = mvBottom + _ovHGap / 2;
    prims.add(SldLine(centreX, mvBottom, centreX, busY,
        weight: SldWeight.medium, role: role));
    prims.add(SldLine(xs.first, busY, xs.last, busY,
        weight: SldWeight.medium, role: role));
    final txY = y;
    final lvY = txY + _ovH + _ovHGap;
    final lvMid = lvY + _ovH / 2;
    for (var i = 0; i < sections; i++) {
      final x = xs[i];
      prims.add(SldLine(x, busY, x, txY, weight: SldWeight.medium, role: role));
      _emitTransformer(prims, x, txY, _ovH, role);
      prims.add(SldLabel(x + 22, txY + _ovH / 2 + 3, _sectionTxName(txFig, i),
          size: 8.5, bold: true, role: role));
      prims.add(
          SldLine(x, txY + _ovH, x, lvY, weight: SldWeight.medium, role: role));
      _emitPanelBox(prims, x, lvMid, _ovW, _ovH - 8,
          t.note(DwgText.elLvSection, {'n': '${i + 1}'}), role);
      prims.add(SldLabel(
          x - _ovW / 2, lvY + _ovH + 7, t.note(DwgText.elLvSectionSub),
          size: 7.5, role: role));
    }
    // Normally-open bus couplers between adjacent sections: an open blade
    // in the tie, marked N.O. — the sections are never paralleled.
    for (var i = 0; i + 1 < sections; i++) {
      _emitOpenCoupler(
          prims, xs[i] + _ovW / 2, xs[i + 1] - _ovW / 2, lvMid, role);
    }
    lvBoxLeft = xs.first - _ovW / 2;
    lvBoxRight = xs.last + _ovW / 2;
    feedX = xs.first;
    serviceSectionOfRoot(project, result).forEach((id, sec) {
      rootFeedX[id] = xs[sec.clamp(0, sections - 1)];
    });
    y = lvY + _ovH + _ovHGap;
  }
  final lvBottom = y - _ovHGap; // bottom of the last chain band

  final lvMidY = lvBottom - _ovH / 2;
  final sideX = lvBoxRight + 60;
  var stackBottom = lvBottom;
  if (isMv) {
    // MV: GENSET + CAPACITOR BANK hang off the LV-main bus to the right.
    // Round 29 (drawings-3-4) — every side tie starts on a vertical COLLECTOR
    // bus just right of the LV-main box, joined to the box at its mid-height,
    // so the standby genset / PF bank / solar / battery are drawn CONNECTED
    // to the board they serve (the ties used to start 12 units above / below
    // the box, hanging in free air).
    final collX = lvBoxRight + 20;
    final tieYs = <double>[];
    if (project.sources?.generator != null) {
      final gen = project.sources!.generator!;
      final backupVa = gensetBackupDemandVa(project, result);
      final genFig = _gensetKva(
          backupVa, gen, gensetBackupDemandW(project, result),
          minKvaForStart: gensetStartFloorFor(project, result),
          minKvaForAds: gensetAdsFloorFor(result));
      // (genFig.totalKva: the set rating, printed in its own label.)
      final gy = lvMidY - _ovH - 8;
      final gcy = gy + _ovH / 2;
      _emitGenerator(prims, sideX + 14, gcy, 13, SldRole.source);
      prims.add(SldLabel(sideX + 34, gcy - 2,
          t.note(DwgText.elGensetKva, {'kva': genFig.text}),
          size: 8.5, bold: true, role: SldRole.source));
      prims.add(SldLabel(sideX + 34, gcy + 12,
          _gensetModeLine(_gensetModeLabel(gen.mode, t), transfer, t),
          size: 7.5, role: SldRole.source));
      // What fraction of the building's diversified demand this set can carry —
      // the honest coverage figure (capped at 100%), printed only when a demand
      // exists to compare against.
      final pct =
          _gensetBackupPctLabel(gensetBackupDemandW(project, result).watts,
              result.supply.demandW, t);
      if (pct != null) {
        prims.add(SldLabel(sideX + 34, gcy + 24, pct,
            size: 7.5, role: SldRole.source));
      }
      if (transfer != null) {
        // Fix round 3 (O3) — the genset reaches the bus through its
        // transfer switch, as on E-501.
        const tsX = 20.0; // switch centre, right of the collector
        prims.add(SldLine(collX, gcy, collX + tsX - _kTsW / 2, gcy,
            weight: SldWeight.medium, role: SldRole.source));
        _emitTransferSwitch(prims, collX + tsX, gcy, transfer.label);
        prims.add(SldLine(collX + tsX + _kTsW / 2, gcy, sideX + 1, gcy,
            weight: SldWeight.medium, role: SldRole.source));
      } else {
        prims.add(SldLine(collX, gcy, sideX + 1, gcy,
            weight: SldWeight.medium, role: SldRole.source));
      }
      tieYs.add(gcy);
    }
    // CAPACITOR BANK: drawn ONLY when a real bank is specified (kvar > 0).
    // Round 14 (elec-building-sim-5) — the historic "any distributed source ⇒
    // a generic PF-correction bank" proxy is gone: declaring a genset or solar
    // array added a piece of plant to the issued single-line that the design
    // never specified (and the PF study may say none is needed).
    final spineCap = _spineCapacitorText(project, result, t);
    if (spineCap != null) {
      final cy = lvMidY + 8 + _ovH / 2;
      final capSub = spineCap.sub;
      _emitCapacitor(prims, sideX + 14, cy, SldRole.source);
      prims.add(SldLabel(sideX + 34, cy - 2, spineCap.head,
          size: 8.5, bold: true, role: SldRole.source));
      prims.add(SldLabel(sideX + 34, cy + 12, capSub,
          size: 7.5, role: SldRole.source));
      // The tie lands on the bank's TOP LEAD (an L into the lead), never
      // sideways between its plates.
      prims.add(SldLine(collX, cy - 11, sideX + 14, cy - 11,
          weight: SldWeight.medium, role: SldRole.source));
      tieYs.add(cy - 11);
      // Round 10 (elec-drawing-props-1) — the side stack counts toward the
      // spine height (the LV-branch idiom): the sub-label baseline sits at
      // cy + 12 (+ its descent), below the glyph's ±11.
      stackBottom = math.max(stackBottom, cy + _sideNodeBottom);
    }
    // SOLAR PV array + BATTERY bank stack BELOW the capacitor slot (new side
    // nodes — absent sources leave every existing coordinate untouched).
    var sideY = lvMidY + 8 + _ovH / 2 + 54;
    if (project.sources?.solar != null) {
      final (head, sub) = _solarNodeLabels(project, t);
      _emitPvArray(prims, sideX + 14, sideY, SldRole.source);
      prims.add(SldLabel(sideX + 34, sideY - 2, head,
          size: 8.5, bold: true, role: SldRole.source));
      prims.add(SldLabel(sideX + 34, sideY + 12, sub,
          size: 7.5, role: SldRole.source));
      prims.add(SldLine(collX, sideY, sideX + 3, sideY,
          weight: SldWeight.medium, role: SldRole.source));
      tieYs.add(sideY);
      stackBottom = math.max(stackBottom, sideY + _sideNodeBottom);
      sideY += 54;
    }
    if (project.sources?.battery != null) {
      final (head, sub) =
          _batteryNodeLabels(project, demandVa, result.supply.demandW, t);
      _emitBattery(prims, sideX + 14, sideY, SldRole.source);
      prims.add(SldLabel(sideX + 34, sideY - 2, head,
          size: 8.5, bold: true, role: SldRole.source));
      prims.add(SldLabel(sideX + 34, sideY + 12, sub,
          size: 7.5, role: SldRole.source));
      prims.add(SldLine(collX, sideY, sideX + 5, sideY,
          weight: SldWeight.medium, role: SldRole.source));
      tieYs.add(sideY);
      stackBottom = math.max(stackBottom, sideY + _sideNodeBottom);
    }
    if (tieYs.isNotEmpty) {
      // The box -> collector stub at the LV main's mid-height, and the
      // collector spanning every tie (and that stub).
      prims.add(SldLine(lvBoxRight, lvMidY, collX, lvMidY,
          weight: SldWeight.medium, role: SldRole.source));
      final top = math.min(lvMidY, tieYs.reduce(math.min));
      final bottom = math.max(lvMidY, tieYs.reduce(math.max));
      if (bottom > top) {
        prims.add(SldLine(collX, top, collX, bottom,
            weight: SldWeight.medium, role: SldRole.source));
      }
    }
  } else {
    // LV: no LV-main box to hang off — the side sources drop from a short
    // right-hand trunk at the supply head (clear of the feeder tree that
    // leaves the head's bottom-centre). Node order: genset, capacitor,
    // solar, battery; each glyph carries its top/bottom lead offsets so the
    // drop connectors meet the symbols exactly.
    final dropX = sideX + 14;
    final spineCap = _spineCapacitorText(project, result, t);
    final hasCap = spineCap != null;
    final anySide = project.sources?.generator != null ||
        hasCap ||
        project.sources?.solar != null ||
        project.sources?.battery != null;
    if (anySide) {
      // Round 17 — the side trunk TEES off the outgoing lead just below the
      // (now in-line) isolator, never off the symbol's flank.
      final trunkY = lvMidY + 15;
      prims.add(SldLine(centreX, trunkY, dropX, trunkY,
          weight: SldWeight.medium, role: SldRole.source));
      var prevDropBottom = trunkY;
      var cy = lvMidY + 58;
      void connectTo(double topOff, double bottomOff) {
        prims.add(SldLine(dropX, prevDropBottom, dropX, cy - topOff,
            weight: SldWeight.medium, role: SldRole.source));
        prevDropBottom = cy + bottomOff;
      }

      if (project.sources?.generator != null) {
        final gen = project.sources!.generator!;
        final backupVa = gensetBackupDemandVa(project, result);
        final genFig = _gensetKva(
            backupVa, gen, gensetBackupDemandW(project, result),
            minKvaForStart: gensetStartFloorFor(project, result),
            minKvaForAds: gensetAdsFloorFor(result));
        // (genFig.totalKva: the set rating, printed in its own label.)
        if (transfer != null) {
          // Fix round 3 (O3) — the transfer switch on the genset drop.
          final tsY = (prevDropBottom + cy - 13) / 2;
          prims.add(SldLine(dropX, prevDropBottom, dropX, tsY - _kTsH / 2,
              weight: SldWeight.medium, role: SldRole.source));
          _emitTransferSwitch(prims, dropX, tsY, transfer.label);
          prims.add(SldLine(dropX, tsY + _kTsH / 2, dropX, cy - 13,
              weight: SldWeight.medium, role: SldRole.source));
          prevDropBottom = cy + 13;
        } else {
          connectTo(13, 13);
        }
        _emitGenerator(prims, dropX, cy, 13, SldRole.source);
        prims.add(SldLabel(dropX + 20, cy - 2,
            t.note(DwgText.elGensetKva, {'kva': genFig.text}),
            size: 8.5, bold: true, role: SldRole.source));
        prims.add(SldLabel(dropX + 20, cy + 12,
            _gensetModeLine(_gensetModeLabel(gen.mode, t), transfer, t),
            size: 7.5, role: SldRole.source));
        final pct = _gensetBackupPctLabel(
            gensetBackupDemandW(project, result).watts,
            result.supply.demandW,
            t);
        if (pct != null) {
          prims.add(SldLabel(dropX + 20, cy + 24, pct,
              size: 7.5, role: SldRole.source));
        }
        // Round 40 (elec-drawings-5-supply-lead-strikes-genset-label) — the
        // stack ends below its LOWEST printed text (baseline + descent), so
        // the outgoing lead never strikes the 'backs NN% of load' line.
        stackBottom =
            _sideNodeTextBottom(cy + 13, pct != null ? cy + 24 : cy + 12, 7.5);
        cy += 58;
      }
      if (spineCap != null) {
        final capSub = spineCap.sub;
        connectTo(11, 11);
        _emitCapacitor(prims, dropX, cy, SldRole.source);
        prims.add(SldLabel(dropX + 20, cy - 2, spineCap.head,
            size: 8.5, bold: true, role: SldRole.source));
        prims.add(SldLabel(dropX + 20, cy + 12, capSub,
            size: 7.5, role: SldRole.source));
        stackBottom = _sideNodeTextBottom(cy + 11, cy + 12, 7.5);
        cy += 58;
      }
      if (project.sources?.solar != null) {
        final (head, sub) = _solarNodeLabels(project, t);
        connectTo(14, 7);
        _emitPvArray(prims, dropX, cy, SldRole.source);
        prims.add(SldLabel(dropX + 20, cy - 2, head,
            size: 8.5, bold: true, role: SldRole.source));
        prims.add(SldLabel(dropX + 20, cy + 12, sub,
            size: 7.5, role: SldRole.source));
        stackBottom = _sideNodeTextBottom(cy + 7, cy + 12, 7.5);
        cy += 58;
      }
      if (project.sources?.battery != null) {
        final (head, sub) =
            _batteryNodeLabels(project, demandVa, result.supply.demandW, t);
        connectTo(13, 13);
        _emitBattery(prims, dropX, cy, SldRole.source);
        prims.add(SldLabel(dropX + 20, cy - 2, head,
            size: 8.5, bold: true, role: SldRole.source));
        prims.add(SldLabel(dropX + 20, cy + 12, sub,
            size: 7.5, role: SldRole.source));
        stackBottom = _sideNodeTextBottom(cy + 13, cy + 12, 7.5);
      }
    }
  }

  // System-earthing mark — at the LV-main / transformer-secondary on an MV
  // service, at the SERVICE ENTRANCE (the supply head) on an LV one — the IEC
  // earth symbol hung to the LEFT (the side sources take the right side),
  // labelled with the installation earthing-system designation.
  final earthX = isMv ? lvBoxLeft - 34 : centreX - 60;
  prims.add(SldLine(isMv ? lvBoxLeft : centreX - 12, lvMidY, earthX, lvMidY,
      weight: SldWeight.medium, role: SldRole.source));
  _emitEarth(prims, earthX, lvMidY, SldRole.source);
  // drafting-9: the designation hangs below the earth bars, starting 40 to the
  // LEFT of the mark, so it reads under the symbol and keeps clear of the
  // board's tier caption ('LV main') to its right, with room to grow to the
  // minimum plotted size on a scaled-down sheet.
  prims.add(SldLabel(earthX - 40, lvMidY + 28, project.earthingSystem.label,
      size: 7.5, bold: true, role: SldRole.source));

  return (
    prims: prims,
    height: math.max(lvBottom, stackBottom),
    feedX: feedX,
    feedY: lvBottom,
    rootFeedX: rootFeedX,
  );
}

/// HORIZONTAL (left-to-right) source chain for the interactive single-line
/// canvas. On a DECLARED MV service (`_isMvService`): PLN supply -> MVMDP ->
/// two-winding transformer -> LVMDP, flowing rightward. On an LV (TR) direct
/// service — the default — the chain is the SUPPLY HEAD ONLY with a short
/// outgoing lead (no fabricated TRAFO / MVMDP / LVMDP: a house metered at
/// 220/380 V has no customer substation to draw). The GENSET / CAPACITOR /
/// SOLAR / BATTERY drop BELOW the last chain node (so they never collide with
/// the root board placed to the right). The feed anchor is that node at the
/// baseline — the root board connects to it. Uses the compact Indonesian
/// board codes (PLN / MVMDP / LVMDP) since a horizontal chain has no room for
/// the full names; the transformer is the Δ-Y (DyN) two-winding symbol,
/// panels are boxes — matching the EL10011003 DXF.
_Spine _buildSourceSpineH(
  ElectricalProject project,
  ElectricalSystemResult result,
  DrawingStrings t,
) {
  final prims = <SldPrim>[];
  const role = SldRole.source;
  final demandVa = result.supply.demandVa;
  final isMv = _isMvService(project);
  final txFig = _transformerFig(project, result);
  // Round 65 r2 (elec-convergence-17) — a sectioned service: the chain's row
  // is SECTION 1 (its own transformer + LVMDP-1); the further sections are
  // drawn as rows below, off one MV bus, their LV boards joined by
  // normally-open couplers.
  final sections = serviceSections(project);
  final sectioned = isMv && sections > 1;
  final txLabel = sectioned
      ? _sectionTxName(txFig, 0, prefix: 'TRAFO')
      : (txFig != null && txFig.totalKva > 0)
          ? t.note(DwgText.elTrafoKva, {'kva': txFig.text})
          : t.note(DwgText.elTrafo);
  final chain = <({String name, String kind})>[
    (name: _supplyHeadLabel(project, t, compact: true), kind: 'supply'),
    if (isMv) ...[
      (name: 'MVMDP', kind: 'bus'),
      (name: txLabel, kind: 'transformer'),
      (name: sectioned ? 'LVMDP-1' : 'LVMDP', kind: 'bus'),
    ],
  ];

  const pitchX = 132.0;
  const yMid = 0.0;
  const boxW = 58.0, boxH = 24.0;
  var x = 0.0;
  double? prevCx;
  double? txSecondaryX; // the transformer-secondary x (for the earthing mark)
  for (final node in chain) {
    if (prevCx != null) {
      prims.add(
          SldLine(prevCx, yMid, x, yMid, weight: SldWeight.medium, role: role));
    }
    switch (node.kind) {
      case 'transformer':
        const r = 11.0;
        _emitTransformerPair(
            prims, x - r * 0.62, yMid, x + r * 0.62, yMid, r, role);
        txSecondaryX = x + r * 0.62;
        prims.add(SldLabel(x - 30, yMid + 28, node.name,
            size: 8, bold: true, role: role));
      case 'supply':
        // Incoming isolator (bowtie). On the MV chain the label sits below;
        // on the LV head-only chain it moves ABOVE the symbol — the side-
        // source drop line leaves straight down from the head, exactly where
        // the below-label used to sit.
        _emitBowtie(prims, x, yMid, 11, role);
        prims.add(SldLabel(x - 10, isMv ? yMid + 26 : yMid - 20, node.name,
            size: 8.5, bold: true, role: role));
      case 'bus':
      default:
        // A distribution board as a labelled BOX (DXF convention).
        _emitPanelBox(prims, x, yMid, boxW, boxH, node.name, role);
    }
    prevCx = x;
    x += pitchX;
  }
  final lvX = x - pitchX; // the last chain node (feed-out to the root)
  // Round 65 r2 — sections 2..n as rows below section 1.
  var lastRowY = yMid;
  if (sectioned) {
    const rowPitch = 90.0;
    final txX = lvX - pitchX;
    final busX = txX - pitchX / 2; // the MV bus, between MVMDP and the TXs
    lastRowY = yMid + (sections - 1) * rowPitch;
    prims.add(SldLine(busX, yMid, busX, lastRowY,
        weight: SldWeight.medium, role: role));
    for (var i = 1; i < sections; i++) {
      final ry = yMid + i * rowPitch;
      prims.add(
          SldLine(busX, ry, lvX, ry, weight: SldWeight.medium, role: role));
      const r = 11.0;
      _emitTransformerPair(
          prims, txX - r * 0.62, ry, txX + r * 0.62, ry, r, role);
      prims.add(SldLabel(
          txX - 30, ry + 28, _sectionTxName(txFig, i, prefix: 'TRAFO'),
          size: 8, bold: true, role: role));
      _emitPanelBox(prims, lvX, ry, boxW, boxH, 'LVMDP-${i + 1}', role);
    }
    for (var i = 0; i + 1 < sections; i++) {
      _emitOpenCoupler(prims, yMid + i * rowPitch + boxH / 2,
          yMid + (i + 1) * rowPitch - boxH / 2, lvX, role,
          vertical: true);
    }
    // Which service-entrance boards each section feeds (the canvas places
    // the boards themselves to the right of the chain).
    final bySection = <int, List<String>>{};
    serviceSectionOfRoot(project, result).forEach((id, sec) {
      final name = project.panels
          .where((p) => p.id == id)
          .map((p) => p.name)
          .firstOrNull;
      (bySection[sec] ??= []).add(name ?? id);
    });
    for (var i = 0; i < sections; i++) {
      final names = bySection[i];
      if (names == null || names.isEmpty) continue;
      prims.add(SldLabel(lvX + boxW / 2 + 6, yMid + i * rowPitch - 4,
          t.note(DwgText.elFeeds, {'names': names.join(', ')}),
          size: 7, role: role));
    }
  }
  if (!isMv) {
    // A short outgoing service lead so the lone head visibly feeds the root
    // board the canvas places to the right of the chain.
    prims.add(SldLine(lvX + 12, yMid, lvX + 46, yMid,
        weight: SldWeight.medium, role: role));
  }

  // GENSET + CAPACITOR (+ SOLAR PV + BATTERY) drop BELOW the LV bus, STACKED
  // vertically on the bus x with their labels to the LEFT (clear of the root
  // board placed to the right). A running cursor keeps the historic 58-px
  // pitch, so the pre-existing genset/capacitor coordinates are unchanged and
  // the new solar/battery nodes simply extend the stack.
  final hasGen = project.sources?.generator != null;
  var nextCy = lastRowY + 64; // the next side-node centre y
  // Drop-line start: the LV-bus box bottom on the MV chain, the bowtie's
  // lower edge on the LV head-only chain (the LAST section's box on a
  // sectioned service).
  var prevBottom = isMv ? lastRowY + 17 : yMid + 10;
  if (hasGen) {
    final gen = project.sources!.generator!;
    final backupVa = gensetBackupDemandVa(project, result);
    final genFig = _gensetKva(
        backupVa, gen, gensetBackupDemandW(project, result),
        minKvaForStart: gensetStartFloorFor(project, result),
        minKvaForAds: gensetAdsFloorFor(result));
    // (genFig.totalKva: the set rating, printed in its own label.)
    final gcy = nextCy;
    // Fix round 3 (O3) — the transfer switch on the genset drop, from the
    // ONE declared service arrangement E-501 draws.
    final transfer = serviceArrangementOf(project, result).transfer;
    if (transfer != null && gcy - 13 - prevBottom >= _kTsH + 8) {
      final tsY = (prevBottom + gcy - 13) / 2;
      prims.add(SldLine(lvX, prevBottom, lvX, tsY - _kTsH / 2,
          weight: SldWeight.medium, role: role));
      _emitTransferSwitch(prims, lvX, tsY, transfer.label);
      prims.add(SldLine(lvX, tsY + _kTsH / 2, lvX, gcy - 13,
          weight: SldWeight.medium, role: role));
    } else {
      prims.add(SldLine(lvX, prevBottom, lvX, gcy - 13,
          weight: SldWeight.medium, role: role));
    }
    _emitGenerator(prims, lvX, gcy, 13, role);
    prims.add(SldLabel(lvX - 104, gcy - 1,
        t.note(DwgText.elGensetKva, {'kva': genFig.text}),
        size: 7.5, bold: true, role: role));
    prims.add(SldLabel(lvX - 104, gcy + 11,
        _gensetModeLine(_gensetModeLabel(gen.mode, t), transfer, t),
        size: 7, role: role));
    // The honest coverage figure — this set against the building's diversified
    // demand, capped at 100%; printed only when a demand exists.
    final pct = _gensetBackupPctLabel(
        gensetBackupDemandW(project, result).watts, result.supply.demandW, t);
    if (pct != null) {
      prims.add(SldLabel(lvX - 104, gcy + 23, pct, size: 7, role: role));
    }
    prevBottom = gcy + 13;
    nextCy += 58;
  }
  final spineCap = _spineCapacitorText(project, result, t);
  if (spineCap != null) {
    final ccy = nextCy;
    prims.add(SldLine(lvX, prevBottom, lvX, ccy - 11,
        weight: SldWeight.medium, role: role));
    _emitCapacitor(prims, lvX, ccy, role);
    prims.add(SldLabel(lvX - 96, ccy + 2, spineCap.compact,
        size: 7.5, bold: true, role: role));
    prevBottom = ccy + 11;
    nextCy += 58;
  }
  if (project.sources?.solar != null) {
    final (head, sub) = _solarNodeLabels(project, t);
    final scy = nextCy;
    prims.add(SldLine(lvX, prevBottom, lvX, scy - 14,
        weight: SldWeight.medium, role: role));
    _emitPvArray(prims, lvX, scy, role);
    prims.add(
        SldLabel(lvX - 104, scy - 1, head, size: 7.5, bold: true, role: role));
    prims.add(SldLabel(lvX - 104, scy + 11, sub, size: 7, role: role));
    prevBottom = scy + 7;
    nextCy += 58;
  }
  if (project.sources?.battery != null) {
    final (head, sub) =
        _batteryNodeLabels(project, demandVa, result.supply.demandW, t);
    final bcy = nextCy;
    prims.add(SldLine(lvX, prevBottom, lvX, bcy - 13,
        weight: SldWeight.medium, role: role));
    _emitBattery(prims, lvX, bcy, role);
    prims.add(
        SldLabel(lvX - 104, bcy - 1, head, size: 7.5, bold: true, role: role));
    prims.add(SldLabel(lvX - 104, bcy + 11, sub, size: 7, role: role));
  }

  // System-earthing mark — at the transformer secondary on an MV chain (the
  // IEC earth symbol dropping BELOW the secondary winding, clear of the
  // genset / capacitor that hang under the LV bus to the right); on the LV
  // head-only chain it hangs to the LEFT of the supply head (the service
  // entrance — the side sources take the space below). Labelled with the
  // installation earthing-system designation.
  if (txSecondaryX != null) {
    const eTop = yMid + 40; // below the TRAFO label at yMid+28
    prims.add(SldLine(txSecondaryX, yMid + 11, txSecondaryX, eTop,
        weight: SldWeight.medium, role: role));
    _emitEarth(prims, txSecondaryX, eTop, role);
    prims.add(SldLabel(
        txSecondaryX + 12, eTop + 8, project.earthingSystem.label,
        size: 7, bold: true, role: role));
  } else {
    const headX = 0.0; // the supply head is the first chain node, at x = 0
    const earthX = headX - 44;
    prims.add(const SldLine(headX - 11, yMid, earthX, yMid,
        weight: SldWeight.medium, role: role));
    _emitEarth(prims, earthX, yMid, role);
    prims.add(SldLabel(earthX - 16, yMid + 30, project.earthingSystem.label,
        size: 7, bold: true, role: role));
  }

  return (
    prims: prims,
    height: yMid,
    feedX: lvX,
    feedY: yMid,
    rootFeedX: const <String, double>{},
  );
}

/// Build the ZOOMED-OUT building single-line: every panel as a COMPACT node
/// (name + incomer rating + demand), tiered top-down by feeder depth and wired
/// parent→child, with the normal / essential colour split of a real riser
/// single-line. The detail (per-way breakers/cables) lives in
/// [buildElectricalSld]; this is the overview companion.
///
/// A panel is ESSENTIAL (drawn red) when it is on the genset-backed (emergency)
/// supply (its explicit [ElectricalPanel.essential] flag), when its name marks
/// it emergency, or when its parent is essential (the property propagates down
/// the emergency sub-tree). A single life-safety way does NOT make a board
/// essential.
///
/// When [sourceChain] is true, a PLN MV -> (MV main) -> TRANSFORMER -> LV main
/// source spine (+ optional GENSET / CAPACITOR BANK) is PREPENDED above the
/// panel tree (all `SldRole.source`) and the LV main feeds each root. Default
/// false ⇒ the overview is byte-identical to before.
SldSheet buildElectricalOverview({
  required ElectricalProject project,
  required ElectricalSystemResult result,
  bool sourceChain = false,
  String? subtreeRootId,
  int? maxDepth,
  Set<String>? rootChildIds,
  Map<String, List<String>> typicalGroups = const {},
  int? gridColumns,
  DrawingLanguage language = kDefaultDrawingLanguage,
}) {
  final strings = DrawingStrings(language);
  // The page match notes (their text extends the page bounds below).
  final matchNotes = <String>{};
  String matchNote(String t) {
    matchNotes.add(t);
    return t;
  }
  // children map over the feeder graph; parent + essential via shared helpers.
  final fullParentOf = _parentOf(project, result);
  // Drawing backlog C-3 — a TYPICAL group ([electricalOverviewTypicalGroups])
  // is drawn as ONE node (its first board, named '<first>..<last> (TIPIKAL
  // xN)'); the other members are folded into it (never 'cut', never drawn)
  // and their feeders print in the per-board table under the tree.
  final typicalHidden = <String>{
    for (final g in typicalGroups.values) ...g.skip(1),
  };
  // Round 23 (elec-drafting-2-1) — an issuable PAGE of a wide distribution
  // tree: [subtreeRootId] draws only that board + its descendants (the board
  // becomes the page's root, with a 'DARI <parent>' match note above it), and
  // [maxDepth] stops the tree at that depth (a cut board carries a
  // 'LANJUT KE DIAGRAM <board>' note below it). Both null ⇒ the whole tree.
  final fullChildren = <String, List<String>>{};
  for (final entry in fullParentOf.entries) {
    (fullChildren[entry.value] ??= []).add(entry.key);
  }
  Set<String>? include;
  if (subtreeRootId != null) {
    include = <String>{};
    final stack = [subtreeRootId];
    while (stack.isNotEmpty) {
      final id = stack.removeLast();
      if (!include.add(id)) continue;
      stack.addAll(fullChildren[id] ?? const []);
    }
  }
  if (maxDepth != null) {
    final rel = <String, int>{};
    for (final id in result.order) {
      if (include != null && !include.contains(id)) continue;
      final par = fullParentOf[id];
      rel[id] = (par == null || (include != null && !include.contains(par)))
          ? 0
          : (rel[par] ?? 0) + 1;
    }
    include = {
      for (final e in rel.entries)
        if (e.value <= maxDepth) e.key,
    };
  }
  // Round 34 (electrical-drawings-4-overview-pagination-leaves-top-page-
  // below-floor) — [rootChildIds] restricts the page roots' DIRECT sub-boards
  // to a chunk (a wide flat tier split across several top pages); every
  // other sub-board of a root — and its sub-tree — is left to its own page
  // (the root then carries its 'LANJUT KE DIAGRAM' note).
  if (rootChildIds != null) {
    final base = include ?? {for (final id in result.order) id};
    final pageRoots = {
      for (final id in base)
        if (fullParentOf[id] == null || !base.contains(fullParentOf[id])) id,
    };
    final drop = <String>{};
    for (final r in pageRoots) {
      for (final k in fullChildren[r] ?? const <String>[]) {
        if (rootChildIds.contains(k)) continue;
        final stack = [k];
        while (stack.isNotEmpty) {
          final id = stack.removeLast();
          if (!drop.add(id)) continue;
          stack.addAll(fullChildren[id] ?? const []);
        }
      }
    }
    include = base.difference(drop);
  }
  final order = [
    for (final id in result.order)
      if ((include == null || include.contains(id)) &&
          !typicalHidden.contains(id))
        id,
  ];
  final parentOf = <String, String>{
    for (final e in fullParentOf.entries)
      if ((include == null ||
              (include.contains(e.key) && include.contains(e.value))) &&
          !typicalHidden.contains(e.key))
        e.key: e.value,
  };
  // The typical groups actually drawn on this page (representative kept).
  final typicalOnPage = <String, List<String>>{
    for (final e in typicalGroups.entries)
      if (order.contains(e.key)) e.key: e.value,
  };
  String nodeName(String id) {
    final g = typicalOnPage[id];
    if (g == null) return result.panels[id]?.name ?? id;
    return electricalTypicalName(
        [for (final m in g) result.panels[m]?.name ?? m],
        language: language);
  }
  // A sub-tree page never repeats the building's source spine.
  if (subtreeRootId != null) sourceChain = false;
  final (feederCircuitOf, feederResultOf) = _feederLabelLookups(
      project,
      result,
      typicalHidden.isEmpty
          ? parentOf
          : {
              ...parentOf,
              for (final id in typicalHidden)
                if (fullParentOf[id] != null) id: fullParentOf[id]!,
            });
  final children = <String, List<String>>{};
  for (final entry in parentOf.entries) {
    (children[entry.value] ??= []).add(entry.key);
  }
  // Preserve order within each parent's child list (was insertion order
  // over the feeder graph; root-first order is a faithful proxy).
  final essential = essentialPanelIds(project, result);
  final panelModelById = {for (final p in project.panels) p.id: p};

  // ── Tree layout: x by leaf order (in-order), y by depth ─────────────────────
  final depth = <String, int>{};
  for (final id in order) {
    final par = parentOf[id];
    depth[id] = par == null ? 0 : (depth[par] ?? 0) + 1;
  }
  final roots = [
    for (final id in order)
      if (!parentOf.containsKey(id)) id
  ];
  // Round 65 r2 — on a sectioned service the roots are laid out grouped by
  // the LV section that feeds them (stable within a section), so each
  // section's leads stay beside its own column.
  if (sourceChain) {
    final sec = serviceSectionOfRoot(project, result);
    if (sec.isNotEmpty) {
      final rank = {for (var i = 0; i < roots.length; i++) roots[i]: i};
      roots.sort((a, b) {
        final c = (sec[a] ?? 0).compareTo(sec[b] ?? 0);
        return c != 0 ? c : rank[a]!.compareTo(rank[b]!);
      });
    }
  }
  final cx = <String, double>{};
  var nextLeafX = 0.0;
  const pitch = _ovW + _ovHGap;
  // Drawing backlog C-3 — a board whose sub-boards are all LEAVES and more
  // than [gridColumns] packs them into a GRID of rows ([gridRow] ≥ 1 for the
  // rows below the first), fed by a trunk left of the grid ([gridTrunkX])
  // with one bus per row — so a wide flat tier fills the sheet's height
  // instead of spreading over a page per two boards.
  final gridRow = <String, int>{};
  final gridTrunkX = <String, double>{}; // parent id → trunk x
  final cols = gridColumns;

  void place(String id) {
    final kids = children[id] ?? const [];
    if (kids.isEmpty) {
      cx[id] = nextLeafX;
      nextLeafX += pitch;
      return;
    }
    if (cols != null &&
        cols >= 1 &&
        kids.length > cols &&
        kids.every((k) => (children[k] ?? const <String>[]).isEmpty)) {
      final x0 = nextLeafX;
      for (var i = 0; i < kids.length; i++) {
        cx[kids[i]] = x0 + (i % cols) * pitch;
        if (i >= cols) gridRow[kids[i]] = i ~/ cols;
      }
      gridTrunkX[id] = x0 - _ovHGap / 2;
      nextLeafX = x0 + cols * pitch;
      cx[id] = (cx[kids.first]! + cx[kids[cols - 1]]!) / 2;
      return;
    }
    for (final k in kids) {
      place(k);
    }
    cx[id] = (cx[kids.first]! + cx[kids.last]!) / 2; // centre over children
  }

  for (final r in roots) {
    place(r);
  }

  final prims = <SldPrim>[];

  // ── Optional source spine, prepended above the tree ─────────────────────────
  var sourceOffsetY = 0.0;
  _Spine? spine;
  if (sourceChain) {
    // Centre the spine over the placed-tree x-extent (fall back to the node
    // width when empty).
    var cMinX = double.infinity, cMaxX = -double.infinity;
    for (final x in cx.values) {
      cMinX = math.min(cMinX, x);
      cMaxX = math.max(cMaxX, x + _ovW);
    }
    if (!cMinX.isFinite) {
      cMinX = 0;
      cMaxX = _ovW;
    }
    final centreX = (cMinX + cMaxX) / 2;
    spine = _buildSourceSpine(project, result, centreX, strings);
    sourceOffsetY = spine.height + _ovTierH; // push the tree below the LV main
    prims.addAll(spine.prims);
  }

  double nodeY(String id) =>
      (depth[id] ?? 0) * _ovTierH +
      (gridRow[id] ?? 0) * _ovGridRowPitch +
      sourceOffsetY;
  // A child's feeder: the bus row it hangs from and the x it leaves along
  // that row (the parent's drop on the first row, the grid trunk below).
  double busYOf(String child, double ay) {
    final r = gridRow[child];
    return r == null
        ? (ay + nodeY(child)) / 2
        : nodeY(child) - (_ovTierH - _ovH) / 2;
  }

  double feedXOf(String child, double ax) =>
      gridRow[child] == null ? ax : gridTrunkX[parentOf[child]]!;

  // Source -> each root: drop from the LV-main bus bottom into the root top.
  if (spine != null) {
    for (final r in roots) {
      if (!cx.containsKey(r)) continue;
      final zx = cx[r]! + _ovW / 2;
      final zy = nodeY(r);
      final role = essential.contains(r) ? SldRole.essential : SldRole.source;
      // Round 65 r2 — a sectioned service feeds each root from ITS section,
      // on that section's own lead row.
      final midY = (spine.feedY + zy) / 2 + _spineRowDy(spine, r);
      final fx = _spineFeedX(spine, r);
      prims.add(SldLine(fx, spine.feedY, fx, midY,
          weight: SldWeight.medium, role: SldRole.source));
      prims.add(
          SldLine(fx, midY, zx, midY, weight: SldWeight.medium, role: role));
      prims
          .add(SldLine(zx, midY, zx, zy, weight: SldWeight.medium, role: role));
    }
  }

  // ── Feeder annotations: collision-resolved BEFORE anything is emitted ───────
  // X2: two feeders leaving ONE parent share the same mid-segment row, so their
  // annotations printed on top of each other. The riser's placer idiom applies
  // unchanged here: every tag keeps its DEFAULT anchor when that is clear (so a
  // single-feeder parent — and every uncollided sheet — is byte-identical), and
  // a colliding tag walks a bounded stagger ladder, leadering back to the branch
  // it names. A tag is drawing CONTENT: it is never dropped.
  final ovSlot = <String, (double, double)>{};
  final ovLabel = <String, String>{};
  final ovDefault = <String, (double, double)>{};
  final ovCleared = <String, bool>{};
  {
    // Round 34 (electrical-drawings-4-overview-feeder-labels-struck-by-
    // drops) — the vertical feeder lines are obstacles too (thin boxes): the
    // parent's drop and every child's drop (and the source feed), so no tag
    // is struck through by a feeder ('M|CB 63A'). An uncollided tag keeps its
    // default anchor ⇒ sheets without crossings stay byte-identical.
    const halfLine = 0.75;
    _RiserBox vLine(double x, double y0, double y1) => _RiserBox(
        x - halfLine, math.min(y0, y1), x + halfLine, math.max(y0, y1));
    final ovPlacer = _RiserLabelPlacer([
      for (final id in order)
        if (cx.containsKey(id))
          _RiserBox(cx[id]!, nodeY(id), cx[id]! + _ovW, nodeY(id) + _ovH),
      for (final entry in children.entries)
        if (cx.containsKey(entry.key))
          for (final child in entry.value)
            if (cx.containsKey(child)) ...[
              vLine(cx[entry.key]! + _ovW / 2, nodeY(entry.key) + _ovH,
                  busYOf(child, nodeY(entry.key) + _ovH)),
              vLine(cx[child]! + _ovW / 2,
                  busYOf(child, nodeY(entry.key) + _ovH), nodeY(child)),
              if (gridRow[child] != null)
                vLine(gridTrunkX[entry.key]!,
                    (nodeY(entry.key) + _ovH + nodeY(entry.value.first)) / 2,
                    busYOf(child, nodeY(entry.key) + _ovH)),
            ],
      if (spine != null)
        for (final r in roots)
          if (cx.containsKey(r)) ...[
            vLine(_spineFeedX(spine, r), spine.feedY,
                (spine.feedY + nodeY(r)) / 2 + _spineRowDy(spine, r)),
            vLine(cx[r]! + _ovW / 2,
                (spine.feedY + nodeY(r)) / 2 + _spineRowDy(spine, r), nodeY(r)),
          ],
    ]);
    final pending = <String>[];
    for (final entry in children.entries) {
      final ay = nodeY(entry.key) + _ovH;
      for (final child in entry.value) {
        if (!cx.containsKey(child)) continue;
        // Drawing backlog C-3 — a typical node's members' feeders print once
        // each, in the table under the tree; its drop names the table.
        final lbl = typicalOnPage.containsKey(child)
            ? strings.callout(DwgText.feederSeeTable)
            : _feederConnLabel(feederCircuitOf, feederResultOf, child,
                parentThreePhase: _parentIsThreePhase(parentOf, result, child));
        if (lbl == null) continue;
        final zx = cx[child]! + _ovW / 2;
        final midY = busYOf(child, ay);
        final row = gridRow[child];
        // Every sibling's drop on the SAME bus row, so a RIGHT-hand child's
        // tag sits on the bus segment that is its own (Round 23).
        final drops = [
          for (final k in entry.value)
            if (cx.containsKey(k) && gridRow[k] == row) cx[k]! + _ovW / 2,
        ];
        final ax = feedXOf(child, cx[entry.key]! + _ovW / 2);
        // Round 23 (elec-drafting-2-4) — a child LEFT of (or under) its
        // parent keeps the anchor at its own drop; a child to the RIGHT used to
        // anchor at min(ax, zx) = the PARENT's drop, so every right-hand
        // sibling's tag piled over another feeder's drop. It now ends at its
        // OWN drop, on the bus segment only it uses (from the nearest drop to
        // its left — a sibling or the parent's), never starting left of that.
        final double slotX;
        if (zx > ax + 1e-6) {
          var prev = ax;
          for (final d in drops) {
            if (d < zx - 1e-6 && d > prev) prev = d;
          }
          final w = _riserLabelWidth(lbl, _ovFeederLabelSize);
          slotX = math.max(prev + 4, zx - w - 4);
        } else {
          slotX = zx + 4;
        }
        final slot = (slotX, midY - 4);
        ovLabel[child] = lbl;
        ovDefault[child] = slot;
        ovSlot[child] = slot;
        ovCleared[child] = true;
        if (!ovPlacer.reserveIfClear(slot, lbl, _ovFeederLabelSize)) {
          pending.add(child);
        }
      }
    }
    for (final child in pending) {
      final r = ovPlacer.escape(_ovLabelLadder(ovDefault[child]!),
          ovLabel[child]!, _ovFeederLabelSize);
      ovSlot[child] = r.slot;
      ovCleared[child] = r.cleared;
    }
  }
  // The extents of any DISPLACED annotation, folded into the bounds below so an
  // escaped tag is never clipped (no displacement ⇒ the bounds are unchanged).
  var ovLabelMaxX = double.negativeInfinity;
  var ovLabelMinY = double.infinity;
  var ovLabelMaxY = double.negativeInfinity;

  // Feeders parent→child: drop from parent bottom, orthogonal, into child top.
  // Sibling feeders share the parent's drop + bus run; those shared pieces are
  // drawn ONCE (via [_mergeFeederSegments]) instead of once per child on the
  // same coordinates, where the last child's colour won (drafting-3).
  for (final entry in children.entries) {
    final ax = cx[entry.key]! + _ovW / 2;
    final ay = nodeY(entry.key) + _ovH;
    final routes = <_FeederSeg>[];
    for (final child in entry.value) {
      if (!cx.containsKey(child)) continue;
      final zx = cx[child]! + _ovW / 2;
      final zy = nodeY(child);
      final role =
          essential.contains(child) ? SldRole.essential : SldRole.normal;
      final midY = busYOf(child, ay);
      if (gridRow[child] != null) {
        // Grid row below the first: the parent's drop to the first bus row,
        // along it to the trunk, down the trunk to this row's bus.
        final firstBus = busYOf(entry.value.first, ay);
        final tx = gridTrunkX[entry.key]!;
        routes
          ..add(_FeederSeg(ax, ay, ax, firstBus, role))
          ..add(_FeederSeg(ax, firstBus, tx, firstBus, role))
          ..add(_FeederSeg(tx, firstBus, tx, midY, role))
          ..add(_FeederSeg(tx, midY, zx, midY, role))
          ..add(_FeederSeg(zx, midY, zx, zy, role));
        continue;
      }
      routes
        ..add(_FeederSeg(ax, ay, ax, midY, role))
        ..add(_FeederSeg(ax, midY, zx, midY, role))
        ..add(_FeederSeg(zx, midY, zx, zy, role));
    }
    prims.addAll(_mergeFeederSegments(routes,
        parentRole: essential.contains(entry.key)
            ? SldRole.essential
            : SldRole.normal));
    for (final child in entry.value) {
      if (!cx.containsKey(child)) continue;
      final zx = cx[child]! + _ovW / 2;
      final role =
          essential.contains(child) ? SldRole.essential : SldRole.normal;
      final midY = busYOf(child, ay);
      final bax = feedXOf(child, ax);
      // Feeder annotation (cable + breaker) on the mid horizontal segment, just
      // above the line; omitted when the parent feeding circuit can't resolve.
      final lbl = ovLabel[child];
      if (lbl != null) {
        final (lx, ly) = ovSlot[child]!;
        final def = ovDefault[child]!;
        final dx = lx - def.$1, dy = ly - def.$2;
        if (dx != 0 || dy != 0) {
          ovLabelMaxX = math.max(
              ovLabelMaxX, lx + _riserLabelWidth(lbl, _ovFeederLabelSize));
          ovLabelMinY = math.min(ovLabelMinY, ly - _ovFeederLabelSize);
          ovLabelMaxY = math.max(ovLabelMaxY, ly);
        }
        // Pulled well off its anchor — or unable to fully clear — ⇒ a thin
        // leader from the mid segment it annotates back to the tag.
        if (!(ovCleared[child] ?? true) ||
            math.sqrt(dx * dx + dy * dy) > _kRiserLeaderThreshold) {
          final bx =
              math.min(math.max(lx, math.min(bax, zx)), math.max(bax, zx));
          final rx = lx + _riserLabelWidth(lbl, _ovFeederLabelSize);
          prims.add(SldLine(bx, midY, rx < bx ? rx : lx, ly,
              weight: SldWeight.thin, role: role));
        }
        prims.add(SldLabel(lx, ly, lbl, size: _ovFeederLabelSize, role: role));
      }
    }
  }

  // Compact panel nodes.
  for (final id in order) {
    final p = result.panels[id];
    if (p == null || !cx.containsKey(id)) continue;
    final x = cx[id]!;
    final y = nodeY(id);
    final role = essential.contains(id) ? SldRole.essential : SldRole.normal;
    prims.add(SldRect(x, y, _ovW, _ovH, role: role));
    final tag = (p.tag != null && p.tag!.isNotEmpty) ? '  [${p.tag}]' : '';
    final typ = typicalOnPage.containsKey(id);
    prims.add(SldLabel(x + 7, y + 17, typ ? nodeName(id) : '${p.name}$tag',
        size: typ ? 8 : 10, bold: true, role: role));
    prims.add(SldLabel(
        x + 7,
        y + 33,
        _compactNodeSubLine(p,
            model: panelModelById[id], language: strings.language),
        size: 7.5, role: role));
    // Page match notes (Round 23): a board whose sub-tree was cut continues
    // on its own diagram; a sub-tree page's root names the board feeding it.
    // Round 43 (elec-drawings-6-overview-chunk-self-reference) — on a
    // CHUNK page ([rootChildIds]) a page root's sub-boards outside the chunk
    // sit on the SIBLING chunk pages under the same root heading; there is
    // no 'DIAGRAM <root>' sheet, so those are named as a range on the other
    // sheets instead of a cross-reference to a sheet that does not exist.
    final missing = [
      for (final k in fullChildren[id] ?? const <String>[])
        if (result.panels.containsKey(k) &&
            !cx.containsKey(k) &&
            !typicalHidden.contains(k))
          k,
    ];
    final isChunkRoot = rootChildIds != null && !parentOf.containsKey(id);
    final siblingChunk = isChunkRoot
        ? [
            for (final k in missing)
              if (!rootChildIds.contains(k)) k,
          ]
        : const <String>[];
    final cut = missing.any((k) => !siblingChunk.contains(k));
    if (cut) {
      prims.add(SldLine(x + _ovW / 2, y + _ovH, x + _ovW / 2, y + _ovH + 14,
          weight: SldWeight.medium, role: role));
      prims.add(SldLabel(
          x + _ovW / 2 + 4,
          y + _ovH + 12,
          matchNote(strings.callout(DwgText.continuedToDiagram, {'to': p.name})),
          size: _ovFeederLabelSize, role: role));
    } else if (siblingChunk.isNotEmpty) {
      String nm(String k) => typicalGroups.containsKey(k)
          ? electricalTypicalName(
              [for (final m in typicalGroups[k]!) result.panels[m]?.name ?? m],
              language: language)
          : result.panels[k]?.name ?? k;
      final range = siblingChunk.length == 1
          ? nm(siblingChunk.first)
          : '${nm(siblingChunk.first)} .. ${nm(siblingChunk.last)}';
      prims.add(SldLabel(
          x + _ovW + 6,
          y + _ovH / 2 + 3,
          matchNote(strings.callout(DwgText.continuedOther, {'range': range})),
          size: _ovFeederLabelSize, role: role));
    }
    final par = fullParentOf[id];
    if (par != null && !parentOf.containsKey(id)) {
      final parName = result.panels[par]?.name ?? par;
      prims.add(SldLine(x + _ovW / 2, y - 14, x + _ovW / 2, y,
          weight: SldWeight.medium, role: role));
      prims.add(SldLabel(x + _ovW / 2 + 4, y - 6,
          matchNote(strings.callout(DwgText.fromBoard, {'from': parName})),
          size: _ovFeederLabelSize, role: role));
    }
  }

  // ── Bounds ─────────────────────────────────────────────────────────────────
  var minX = double.infinity, minY = double.infinity;
  var maxX = -double.infinity, maxY = -double.infinity;
  for (final id in order) {
    if (!cx.containsKey(id)) continue;
    final x = cx[id]!;
    final y = nodeY(id);
    minX = math.min(minX, x);
    minY = math.min(minY, y);
    maxX = math.max(maxX, x + _ovW);
    maxY = math.max(maxY, y + _ovH);
  }
  // Expand the bounds over the prepended source spine (it sits above + may
  // extend right via the GENSET / CAPACITOR side nodes).
  if (spine != null) {
    for (final pr in spine.prims) {
      switch (pr) {
        case SldRect():
          minX = math.min(minX, pr.x);
          minY = math.min(minY, pr.y);
          maxX = math.max(maxX, pr.x + pr.w);
          maxY = math.max(maxY, pr.y + pr.h);
        case SldLine():
          minX = math.min(minX, math.min(pr.x1, pr.x2));
          minY = math.min(minY, math.min(pr.y1, pr.y2));
          maxX = math.max(maxX, math.max(pr.x1, pr.x2));
          maxY = math.max(maxY, math.max(pr.y1, pr.y2));
        case SldLabel():
          // drafting-9: a label's glyphs rise ABOVE its baseline, so its top
          // (y - size) bounds the sheet, not the baseline.
          minX = math.min(minX, pr.x);
          minY = math.min(minY, pr.y - pr.size);
        case SldCircle():
          minX = math.min(minX, pr.cx - pr.r);
          minY = math.min(minY, pr.cy - pr.r);
          maxX = math.max(maxX, pr.cx + pr.r);
          maxY = math.max(maxY, pr.cy + pr.r);
      }
    }
  }
  if (!minX.isFinite) {
    minX = 0;
    minY = 0;
    maxX = 1;
    maxY = 1;
  }
  // Drawing backlog C-3 — one table per typical node, RIGHT of the tree (the
  // sheet is landscape) and top-aligned with the sheet: each member board
  // with ITS feeder (cable · device · length), printed once. A long table
  // wraps into side-by-side columns as tall as the sheet.
  if (typicalOnPage.isNotEmpty) {
    // Right of every drawn thing, label TEXT included (the spine's genset /
    // capacitor captions reach past the boxes).
    var right = math.max(maxX, ovLabelMaxX);
    for (final pr in prims) {
      if (pr is SldLabel) {
        right = math.max(right, pr.x + _riserLabelWidth(pr.text, pr.size));
      } else if (pr is SldLine) {
        right = math.max(right, math.max(pr.x1, pr.x2));
      }
    }
    var tx = right + 40;
    for (final e in typicalOnPage.entries) {
      final rows = <(String, String)>[
        for (final m in e.value)
          (
            result.panels[m]?.name ?? m,
            _feederConnLabel(feederCircuitOf, feederResultOf, m,
                    parentThreePhase:
                        _parentIsThreePhase(fullParentOf, result, m)) ??
                '-',
          ),
      ];
      // As many rows per column as the sheet's own height holds (never
      // fewer than [_ovTableMaxRows]), so the table adds no height.
      final fit = ((maxY - minY - 2 * _ovTableRowH - 2) / _ovTableRowH).floor();
      final nCols = (rows.length / math.max(fit, _ovTableMaxRows)).ceil();
      final per = (rows.length / nCols).ceil();
      final role =
          essential.contains(e.key) ? SldRole.essential : SldRole.normal;
      // Top of the sheet (beside the source spine, where the paper is free)
      // so the table never adds height to the page.
      final ty = minY;
      for (var c = 0; c < nCols; c++) {
        final part =
            rows.sublist(c * per, math.min(rows.length, (c + 1) * per));
        final (tPrims, tw, th) = _typicalFeederTable(
            tx,
            ty,
            c == 0
                ? strings.note(
                    DwgText.elFeederTableTitle, {'name': nodeName(e.key)})
                : '(${strings.note(DwgText.listContinued)})',
            part,
            strings,
            role: role);
        prims.addAll(tPrims);
        tx += tw + 16;
        maxY = math.max(maxY, ty + th);
      }
      maxX = math.max(maxX, tx - 16);
      tx += 24;
    }
  }
  // X2: a DISPLACED feeder annotation may reach past the tree — widen the sheet
  // so it can't be clipped (no displacement ⇒ -/+infinity ⇒ bounds unchanged).
  maxX = math.max(maxX, ovLabelMaxX);
  minY = math.min(minY, ovLabelMinY);
  maxY = math.max(maxY, ovLabelMaxY);
  // Page match notes (sub-tree / depth-cut pages only) extend the bounds.
  if (subtreeRootId != null || maxDepth != null || rootChildIds != null) {
    for (final pr in prims) {
      if (pr is SldLabel &&
          matchNotes.contains(pr.text)) {
        minY = math.min(minY, pr.y - pr.size - 8);
        maxY = math.max(maxY, pr.y + 2);
        maxX = math.max(maxX, pr.x + _riserLabelWidth(pr.text, pr.size));
      }
    }
  }

  final supplyNote = _supplyNoteOf(result.supply, strings);

  return SldSheet(
    prims: prims,
    minX: minX,
    minY: minY,
    maxX: maxX,
    maxY: maxY,
    legend: [
      if (_anyRolePrim(prims, SldRole.normal))
        SldLegendEntry(strings.note(DwgText.elCodeNormal),
            strings.note(DwgText.elLgNormalSupply)),
      if (_anyEssentialPrim(prims))
        SldLegendEntry(strings.note(DwgText.elCodeEssential),
            strings.note(DwgText.elLgEssentialSupply)),
      // Round 40 (elec-drawings-5-riser-page-legend-keys-unprinted-source) —
      // keyed only when the spine is actually DRAWN on this sheet (a
      // paginated page without the root band carries no source prims).
      if (sourceChain && _anyRolePrim(prims, SldRole.source))
        SldLegendEntry(strings.note(DwgText.elCodeSource),
            _sourceLegendText(project, strings)),
      // The source spine draws the system-earthing mark, so surface it too.
      if (sourceChain && _anyRolePrim(prims, SldRole.source))
        SldLegendEntry(strings.note(DwgText.elCodeEarth),
            strings.note(DwgText.elLgEarth)),
      // Round 65 r2 — a sectioned spine draws its bus couplers on this sheet.
      if (sourceChain && _hasOpenCoupler(prims)) _couplerLegend(strings),
      // Fix round 3 (O3) — the genset's transfer switch, keyed when drawn.
      ..._transferLegend(prims, strings),
    ],
    supplyNote: supplyNote,
  );
}

// ── FLOOR-BY-FLOOR electrical riser (panels by building level) ───────────────

/// Gutter + band geometry for the riser.
const double _riserGutterW = 150;
const double _riserBandH = 167;
const double _riserPanelGap = 24;

/// How far above a band's boxes its BUS ROW runs — the clear gap between the
/// previous band's floor grid line (31 units above the boxes:
/// `_riserBandH − _ovH − _fanColH − _riserPanelGap/2` = 167 − 46 − 78 − 12)
/// and the box tops, where a feeder / supply leg that would otherwise cross a
/// board is routed instead. A drafting choice, not a standard.
const double _riserBusOffset = 12;

/// Several legs can need a band's bus row at once (a parent leg AND a child leg
/// of DIFFERENT feeders, say). Sharing one row would draw them collinear —
/// reading as one connected bus, a false topology — so every leg gets its OWN
/// TRACK in the clear gap above the boxes. Legs leaving ONE parent board share
/// that board's track (one source bus — a truthful common connection). A
/// drafting choice, not a standard.
///
/// Tracks are claimed in GEOMETRIC order — RIGHT-TO-LEFT by jog x — and the
/// offsets rise MONOTONICALLY with the claim index, so a left board's track
/// horizontal always passes ABOVE every right board's jog vertical (which
/// rises from its centre-line to its own, lower track) instead of crossing it:
/// a band draws no feeder crossing however many boards it carries.
///
/// Up to [_riserBusLegacyTracks] tracks keep the legacy rows (12 / 17 / 22 / 27
/// above the box tops ⇒ a band with ≤ 4 jogs is byte-identical). A denser band
/// spreads its n tracks evenly from [_riserBusGapBottom] up to
/// [_riserBusGapTop] (never past the hairline [_riserBusGap] above the boxes,
/// so never into the upper band's fan-out column); once that spacing would
/// drop under [_riserBusMinPitch] the band GROWS ([_riserBusTrackExtra]).
const double _riserBusTrackPitch = 5;
const int _riserBusLegacyTracks = 4;

/// The clear gap between a band's box tops and the floor-grid hairline of the
/// band above (`_riserBandH − _ovH − _fanColH − _riserPanelGap/2` = 31).
const double _riserBusGap = _riserBandH - _ovH - _fanColH - _riserPanelGap / 2;

/// Lowest / highest track offsets above the box tops for a dense band — 4
/// clear of the box edge, 2 clear of the hairline.
const double _riserBusGapBottom = 4;
const double _riserBusGapTop = _riserBusGap - 2;

/// The tightest track spacing a dense band accepts before it grows.
const double _riserBusMinPitch = 3;

/// Offset above the box tops of a band's [k]-th of [n] bus tracks, given the
/// [extra] height the band grew by. Strictly increasing in [k] for every [n].
double _riserBusTrackOffset(int k, int n, double extra) {
  if (n <= _riserBusLegacyTracks) {
    return _riserBusOffset + k * _riserBusTrackPitch;
  }
  final span = _riserBusGapTop + extra - _riserBusGapBottom;
  final pitch = math.min(_riserBusTrackPitch, span / (n - 1));
  return _riserBusGapBottom + k * pitch;
}

/// Extra height a band with [n] bus tracks needs above its boxes so its tracks
/// keep at least [_riserBusMinPitch] apart under the hairline (0 ⇒ fits).
double _riserBusTrackExtra(int n) {
  if (n <= _riserBusLegacyTracks) return 0;
  final need = _riserBusGapBottom + (n - 1) * _riserBusMinPitch;
  return need > _riserBusGapTop ? (need - _riserBusGapTop).ceilToDouble() : 0;
}

/// One feeder's two legs on the riser (child + parent edges, centre lines, and
/// whether each must jog to its band's bus track).
typedef _RiserLeg = ({
  String child,
  String parent,
  double cxx,
  double pxx,
  double pyy,
  double cyy,
  double pjx,
  bool pJog,
  bool cJog,
});

/// Round 46 (drawings-7-riser-subfeeders-on-parent-channel) — a board that is
/// itself fed on the sheet leaves for its OWN feeders this far below its
/// centre-line (and jogs this far right of the incoming jog), so its incoming
/// and outgoing cables never share the entry point or a stretch of line.
const double _kRiserOutLegDy = 8;

/// The step between stacked `LANJUT KE` stubs at one page edge (twice the
/// stub size: room for the plot fit to grow each to [kMinPlotLabelPt]).
const double _kRiserStubPitch = 2 * _fanLabelSize;
const double _kRiserOutJogDx = 4;

/// Two parents' channel spans closer than this (vertically) take separate
/// lanes; further apart they share one.
const double _kRiserLaneSpanMargin = 20;

/// Per-floor branch fan-out: how many outgoing LOAD ways a riser panel shows as
/// labelled stubs before collapsing the remainder to a `+N more` summary, the
/// pitch of each stub row, and the reserved column height that the floor grid
/// line clears (so the densest board never overruns the next band).
///
/// drafting-6: the 13-unit pitch and the 6-unit gap under the box leave room
/// for the plot fit (`sld_plot_fit.dart`) to grow each stub label to the
/// minimum plotted size on a scaled-down sheet without touching the box or the
/// next row (was an 11 pitch with a 4 gap, which boxed the labels in).
/// Round 23 (elec-drafting-2-7) — the first stub starts ONE ROW PITCH below
/// the box (a 6-unit gap left the first row's text touching every board's
/// bottom border once grown); the band grows by the same 7 units so the bus
/// gap above the boxes stays 31.
const int kRiserFanMax = 4;
const double _fanRowH = 13;
const double _fanTopGap = _fanRowH;
const double _fanColH = (kRiserFanMax + 1) * _fanRowH + _fanTopGap;

/// Drawn size of a fan-out stub label — also the font-size term in its
/// name-truncation budget (`kElectricalRiserLabelCharW * _fanLabelSize`),
/// consistent with the feeder-annotation collision boxes' own font-scaled
/// advance.
const double _fanLabelSize = 6;

/// Format a true elevation (m) as an FFL tag like `+12.50` / `-3.00`.
String _ffl(double meters) => signedElevationText(meters);

/// Truncate a fan-out circuit NAME to [maxLen] characters total (the same
/// on-canvas width budget the old bare `substring(0, 14)` used), but cut on a
/// word boundary and append an ASCII ellipsis when the name is shortened —
/// never a bare mid-word chop like the old 'Lighting groun' / 'Power socke'.
/// Falls back to a hard cut (still budgeted so the total stays <= [maxLen])
/// only when no reasonable word boundary exists (e.g. one long unbroken
/// token). (H5)
String _fanOutLabel(String name, {int maxLen = 14}) {
  if (name.length <= maxLen) return name;
  const ellipsis = '...';
  final budget = maxLen - ellipsis.length;
  if (budget <= 0) return name.substring(0, maxLen);
  final lastSpace = name.lastIndexOf(' ', budget);
  // Only honour the word boundary when it keeps a meaningful chunk of the
  // name (else a boundary right at the start would truncate harder than a
  // plain hard cut for no readability gain).
  final cut = lastSpace >= (budget * 0.4).floor() ? lastSpace : budget;
  return '${name.substring(0, cut).trimRight()}$ellipsis';
}

// ── Feeder-annotation collision avoidance (riser only) ──────────────────────
// Several boards packed into ONE floor band sit squarely under the branch a
// feeder annotation rides on, so the default anchor (just right of the child's
// box, on the branch) printed straight over a sibling board. The placer below
// keeps that DEFAULT anchor whenever it is clear — a riser whose bands hold one
// board each is unchanged — and otherwise walks an escape ladder until the tag
// clears every board box and every already-placed tag, leadering back to the
// branch it names. A tag is drawing CONTENT: it is never dropped.

/// Text size of a feeder annotation (the size the tag has always been drawn at).
const double _riserFeederLabelSize = 6.5;

/// A single per-size character advance used to size a feeder annotation's
/// collision box (width = chars x size x this).
/// VERIFY: a representative average glyph advance for the drawing font — a
/// drafting collision metric, not a standard. Public so the collision unit test
/// sizes its boxes with the SAME constant the builder uses.
const double kElectricalRiserLabelCharW = 0.6;

/// A slot pulled more than this far (drawing units) off the default anchor gets
/// a thin leader back to the branch it annotates. // VERIFY: a drafting
/// declutter heuristic, not a standard.
/// Round 40 — the offset (units) of the ESSENTIAL feeder channel lane from
/// the normal one on the building riser.
const double _kRiserLaneGap = 12;

const double _kRiserLeaderThreshold = 14;

/// Vertical pitch of the right-of-channel annotation column and how many stacked
/// slots it offers — the escape budget for one floor band's displaced tags.
const double _kRiserLabelStackH = 10;
const int _kRiserStackSlots = 12;

/// Overlap penalty for a slot reaching into the floor-name GUTTER column, so the
/// ladder always steps past it (an area, to stay comparable with real overlaps).
const double _kRiserGutterPenalty = 1e9;

/// The collision-box width of [text] drawn at [size].
double _riserLabelWidth(String text, double size) =>
    text.length * size * kElectricalRiserLabelCharW;

/// Fix round 3 (S4) — a feeder tag printed in the riser's floor gutter,
/// broken at its ` · ` separators so no line runs past the gutter into the
/// first board column.
List<String> _riserGutterWrap(String text, double size) {
  const maxW = _riserGutterW - 14;
  if (_riserLabelWidth(text, size) <= maxW) return [text];
  final parts = text.split(' · ');
  // The cable rides its own line; device · length stay together below it.
  final out = <String>[parts.first];
  var cur = '';
  for (final p in parts.skip(1)) {
    final next = cur.isEmpty ? p : '$cur · $p';
    if (cur.isNotEmpty && _riserLabelWidth(next, size) > maxW) {
      out.add(cur);
      cur = p;
    } else {
      cur = next;
    }
  }
  if (cur.isNotEmpty) out.add(cur);
  return out;
}

/// An axis-aligned box in drawing space (a label's baseline is its [maxY], the
/// text rising to [minY]).
class _RiserBox {
  final double minX, minY, maxX, maxY;
  const _RiserBox(this.minX, this.minY, this.maxX, this.maxY);

  /// Overlap AREA with [o] (0 when disjoint) — used to rank the least-bad slot.
  double overlap(_RiserBox o) {
    final dx = math.min(maxX, o.maxX) - math.max(minX, o.minX);
    final dy = math.min(maxY, o.maxY) - math.max(minY, o.minY);
    return (dx <= 0 || dy <= 0) ? 0 : dx * dy;
  }
}

/// Greedy placer for the riser's feeder annotations: it knows every board box
/// (fixed) plus every tag it has already reserved, and hands each tag either its
/// default anchor (when clear) or the first ladder slot that clears them all —
/// else the least-overlapping one. Deterministic given a stable feeder order.
class _RiserLabelPlacer {
  final List<_RiserBox> _fixed;

  /// Left margin a slot must stay clear of (the riser's floor-name gutter).
  /// 0 ⇒ no gutter (the overview has none), so the penalty never fires.
  final double _gutterX;
  final List<_RiserBox> _placed = <_RiserBox>[];
  _RiserLabelPlacer(this._fixed, {double gutterX = 0}) : _gutterX = gutterX;

  _RiserBox _boxFor((double, double) slot, String text, double size) =>
      _RiserBox(slot.$1, slot.$2 - size, slot.$1 + _riserLabelWidth(text, size),
          slot.$2);

  /// Total overlap AREA of a tag box at [slot] against every board box and every
  /// reserved tag (plus the gutter penalty).
  double _overlapAt((double, double) slot, String text, double size) {
    final r = _boxFor(slot, text, size);
    var total = slot.$1 < _gutterX ? _kRiserGutterPenalty : 0.0;
    for (final b in _fixed) {
      total += b.overlap(r);
    }
    for (final b in _placed) {
      total += b.overlap(r);
    }
    return total;
  }

  /// Reserve [slot] when nothing collides with it; true ⇒ the tag keeps it.
  bool reserveIfClear((double, double) slot, String text, double size) {
    if (_overlapAt(slot, text, size) > 0) return false;
    _placed.add(_boxFor(slot, text, size));
    return true;
  }

  /// Walk [ladder] (default first) and reserve the first slot that clears every
  /// board box and reserved tag; when NONE clears, the least-overlapping slot is
  /// reserved anyway (a feeder spec is never dropped) and `cleared` is false so
  /// the caller always leaders it back to its branch.
  ({(double, double) slot, bool cleared}) escape(
      List<(double, double)> ladder, String text, double size) {
    var best = ladder.first;
    var bestOverlap = double.infinity;
    var cleared = false;
    for (final slot in ladder) {
      final total = _overlapAt(slot, text, size);
      if (total <= 0) {
        best = slot;
        cleared = true;
        break;
      }
      if (total < bestOverlap) {
        bestOverlap = total;
        best = slot;
      }
    }
    _placed.add(_boxFor(best, text, size));
    return (slot: best, cleared: cleared);
  }
}

/// One drawn feeder run + the annotation slot chosen for it.
class _RiserFeeder {
  final SldRole role;
  final String parent; // the feeding board's id (groups the shared trunk)
  final double px, py; // parent box right edge / its centre-line
  final double cx, cy; // child box right edge / the branch line
  final double bandRight; // rightmost board edge on the CHILD's band
  final String? label;

  /// Bus-row y of the PARENT leg when a board in the parent's band sits between
  /// the parent's right edge and the channel: the leg jogs up into the band's
  /// clear gap above the boxes instead of running THROUGH that board (which read
  /// as if the far board were on this feeder's path). Null ⇒ the straight
  /// legacy leg at [py].
  final double? parentBusY;

  /// The x where a jogged PARENT leg turns (see [jogX]; offset right of the
  /// incoming jog for a board that is itself fed on the sheet).
  final double parentJogX;

  /// Bus-row y of the CHILD leg when a board sits between the channel and the
  /// child's right edge (the same jog, on the child's band). Null ⇒ the
  /// straight legacy branch at [cy].
  final double? childBusY;
  (double, double) slot = (0, 0);
  bool cleared = true; // false ⇒ nothing cleared; always leadered
  _RiserFeeder({
    required this.role,
    required this.parent,
    required this.px,
    required this.py,
    required this.cx,
    required this.cy,
    required this.bandRight,
    required this.label,
    this.parentBusY,
    this.childBusY,
    double? parentJogX,
  }) : parentJogX = parentJogX ?? jogX(px);

  /// The y the branch runs at OUTSIDE the band's boxes (right of the band, up
  /// to the channel): the bus row when the child leg jogs, else [cy].
  double get branchY => childBusY ?? cy;

  /// The x where a jogged leg turns between its bus row and the box centre-line
  /// — the middle of the inter-board gap just right of the box edge [edgeX].
  static double jogX(double edgeX) => edgeX + _riserPanelGap / 2;

  /// The legacy anchor: on the branch, just right of the child's box.
  (double, double) defaultSlot(double channelX) =>
      (math.min(cx, channelX) + 6, cy - 4);

  /// Escape ladder (default first, so an un-collided tag never moves):
  ///   1. the clear span of the branch between the band's RIGHTMOST board edge
  ///      and the channel — above, then below the branch line — offered only
  ///      when the tag actually FITS inside that span;
  ///   2. a right-of-channel annotation column, stacked around the branch height
  ///      (down, then up, growing) so several tags off ONE band never fuse.
  /// Nothing is drawn beyond the channel, so (2) always clears within its slot
  /// budget for a realistic band.
  List<(double, double)> ladder(double channelX, double size) {
    final w = _riserLabelWidth(label!, size);
    final spanFits = bandRight + 8 + w <= channelX - 4;
    // A jogged branch runs at its bus row right of the band, so the clear-span
    // and annotation-column slots ride THAT line (else a tag would float beside
    // a branch segment that is no longer drawn).
    final by = branchY;
    return [
      defaultSlot(channelX),
      if (spanFits) (bandRight + 8, by - 4),
      if (spanFits) (bandRight + 8, by + 12),
      for (var k = 0; k < _kRiserStackSlots; k++)
        (
          channelX + 10,
          by - 4 + (k.isOdd ? 1 : -1) * ((k + 1) ~/ 2) * _kRiserLabelStackH,
        ),
    ];
  }
}

/// One axis-aligned feeder segment a single child's route asks for.
class _FeederSeg {
  final double x1, y1, x2, y2;
  final SldRole role;
  const _FeederSeg(this.x1, this.y1, this.x2, this.y2, this.role);
}

/// Round 46 — every stretch where lines of two DIFFERENT groups (one group
/// per feeding board) lie on one axis line and overlap by more than a hair:
/// `(vertical, at, lo, hi)`.
List<(bool, double, double, double)> _collinearOverlaps(
    List<List<SldLine>> groups) {
  const eps = 1e-6;
  final out = <(bool, double, double, double)>[];
  (bool, double, double, double)? axis(SldLine l) {
    if ((l.x1 - l.x2).abs() < eps && (l.y1 - l.y2).abs() > eps) {
      return (true, l.x1, math.min(l.y1, l.y2), math.max(l.y1, l.y2));
    }
    if ((l.y1 - l.y2).abs() < eps && (l.x1 - l.x2).abs() > eps) {
      return (false, l.y1, math.min(l.x1, l.x2), math.max(l.x1, l.x2));
    }
    return null;
  }

  final axes = [
    for (final g in groups) [...g.map(axis).nonNulls],
  ];
  for (var i = 0; i < axes.length; i++) {
    for (var j = i + 1; j < axes.length; j++) {
      for (final a in axes[i]) {
        for (final b in axes[j]) {
          if (a.$1 != b.$1 || (a.$2 - b.$2).abs() > eps) continue;
          final lo = math.max(a.$3, b.$3), hi = math.min(a.$4, b.$4);
          if (hi - lo > 0.5) out.add((a.$1, a.$2, lo, hi));
        }
      }
    }
  }
  return out;
}

/// Merge ONE parent's per-child feeder routes into non-overlapping lines: every
/// axis line (a vertical at one x / a horizontal at one y) is split at all the
/// route endpoints on it, and each elementary piece is emitted once — in the
/// single role of the routes covering it, or the PARENT's role where normal and
/// essential routes share it (the parent's own outgoing bus). Adjacent pieces of
/// equal role are re-joined, so a lone child's route comes back as its exact
/// legacy three lines. Zero-length segments are dropped.
List<SldLine> _mergeFeederSegments(List<_FeederSeg> segs,
    {required SldRole parentRole}) {
  // key: ('v', x) or ('h', y) → list of (lo, hi, role)
  final lines = <(bool, double), List<(double, double, SldRole)>>{};
  for (final g in segs) {
    if (g.x1 == g.x2 && g.y1 != g.y2) {
      (lines[(true, g.x1)] ??= [])
          .add((math.min(g.y1, g.y2), math.max(g.y1, g.y2), g.role));
    } else if (g.y1 == g.y2 && g.x1 != g.x2) {
      (lines[(false, g.y1)] ??= [])
          .add((math.min(g.x1, g.x2), math.max(g.x1, g.x2), g.role));
    }
  }
  final out = <SldLine>[];
  for (final entry in lines.entries) {
    final (vertical, at) = entry.key;
    final spans = entry.value;
    final cuts = <double>{
      for (final sp in spans) ...[sp.$1, sp.$2]
    }.toList()
      ..sort();
    double? runLo;
    double runHi = 0;
    SldRole? runRole;
    void flush() {
      if (runLo == null || runRole == null) return;
      out.add(vertical
          ? SldLine(at, runLo!, at, runHi,
              weight: SldWeight.medium, role: runRole!)
          : SldLine(runLo!, at, runHi, at,
              weight: SldWeight.medium, role: runRole!));
      runLo = null;
      runRole = null;
    }

    for (var i = 0; i + 1 < cuts.length; i++) {
      final lo = cuts[i], hi = cuts[i + 1];
      final roles = {
        for (final sp in spans)
          if (sp.$1 <= lo && sp.$2 >= hi) sp.$3
      };
      if (roles.isEmpty) {
        flush();
        continue;
      }
      final role = roles.length == 1 ? roles.first : parentRole;
      if (runLo != null && runRole == role && runHi == lo) {
        runHi = hi;
      } else {
        flush();
        runLo = lo;
        runHi = hi;
        runRole = role;
      }
    }
    flush();
  }
  return out;
}

/// Build the FLOOR-BY-FLOOR electrical riser: every panel placed on its building
/// FLOOR (by true elevation — highest floor at the TOP of the y-down sheet),
/// laid left-to-right within its floor band; feeders draw as a vertical riser in
/// a right-hand channel + horizontal branches into each panel; a left GUTTER
/// column carries each floor's name + FFL elevation and a hairline grid line.
///
/// Floor assignment precedence: (1) `panel.layoutPos.floorIndex` when set and in
/// range; (1b) ELSE the board's declared `panel.floorIndex` (backlog C-2);
/// (2) ELSE feeder-depth tier rising from the GROUND (entrance) floor —
/// root at ground, each depth one floor up (Round 15); (3) clamp any
/// out-of-range index. When [building] is null / has no levels it degrades to
/// pure feeder-depth TIERS (gutter shows `Tier n`, no elevation) — never throws.
///
/// When [sourceChain] is true a PLN/MV/transformer/LV-main source spine is
/// drawn: ABOVE the top floor band when a root board sits on the top band,
/// else (Round 23, elec-drafting-2-6) BESIDE the highest root's band — in a
/// column left of the floor gutter, with a short lead into the root — so the
/// PLN / transformer / genset sit at the substation level next to the LV main
/// instead of at roof level with a service cable descending every storey.
/// [mounting] is accepted for signature parity with the mechanical riser; it
/// is unused here.
///
/// [floorRange] (Round 23, elec-drafting-2-1) crops the sheet to those bands
/// (an issuable PAGE of a tall riser): every feeder that leaves the page is
/// cut at the page edge with a `LANJUT KE <floor>` match stub, and the source
/// spine rides the page that carries its root band. Null ⇒ the whole riser.
///
/// Each feeder's cable/breaker annotation keeps its default anchor (on the
/// branch, just right of the child's box) whenever that is clear; when boards
/// share a band it escapes past them (see [_RiserFeeder.ladder]) and is leadered
/// back to its branch, so a tag never prints over a sibling board.
SldSheet buildElectricalRiser({
  required ElectricalProject project,
  required ElectricalSystemResult result,
  BuildingLevels? building,
  MountingHeights mounting = const MountingHeights(),
  bool sourceChain = false,
  ({int lo, int hi})? floorRange,
  Set<String> hidePanelIds = const {},
  Map<String, String> typicalNames = const {},
  Map<int, String> bandNotes = const {},
  Map<int, String> levelNotes = const {},
  Map<String, String> typicalFeederLengths = const {},
  Map<String, String> offPageFeedNotes = const {},
  DrawingLanguage language = kDefaultDrawingLanguage,
}) {
  final strings = DrawingStrings(language);
  final parentOf = _parentOf(project, result);
  final essential = essentialPanelIds(project, result);
  final panelModelById = {for (final p in project.panels) p.id: p};
  final (feederCircuitOf, feederResultOf) =
      _feederLabelLookups(project, result, parentOf);
  // The circuit ids that are FEEDERS (supply a sub-panel) — excluded from a
  // panel's per-floor load-way fan-out (a feeder is drawn as a riser branch,
  // not a hanging stub).
  final feederCircuitIds = <String>{
    for (final p in project.panels)
      for (final c in p.circuits)
        if (c.feedsPanelId != null) c.id
  };

  // Feeder depth per panel (root = 0). result.order is root-first.
  final depth = <String, int>{};
  for (final id in result.order) {
    final par = parentOf[id];
    depth[id] = par == null ? 0 : (depth[par] ?? 0) + 1;
  }
  final maxDepth = depth.values.isEmpty ? 0 : depth.values.reduce(math.max);

  final hasFloors = building != null && building.levelCount > 0;
  final levelCount = hasFloors ? building.levelCount : (maxDepth + 1);

  // Floor index per panel (0 = lowest) — the ONE rule
  // ([electricalRiserFloorOf]) the riser pagination shares.
  final floorIndex = electricalRiserFloorOf(project, result, building);
  int floorOf(String id) => floorIndex[id] ?? 0;

  // Elevation→y: the highest floor maps to the smallest y. With a degenerate
  // (zero-span) building use a fixed band height so we never divide by zero.
  final topIndex = levelCount - 1;
  // Extra height inserted ABOVE a band's boxes when its bus tracks outgrow the
  // clear gap under the hairline (see [_riserBusTrackExtra]); it shifts that
  // band and every band below it down. Empty ⇒ the fixed pitch, byte-identical.
  final bandExtra = <int, double>{};
  double bandY(int floorIndex) {
    var y = (topIndex - floorIndex) * _riserBandH;
    for (var j = floorIndex; j <= topIndex; j++) {
      y += bandExtra[j] ?? 0;
    }
    return y;
  }

  // ── Optional source spine ───────────────────────────────────────────────────
  final prims = <SldPrim>[];
  var contentOffsetY = 0.0;
  _Spine? spine;
  // Round 23 (elec-drafting-2-6) — when every root board sits BELOW the top
  // band the spine is drawn beside the highest root's band (placed once the
  // band positions are final, below); only a top-band root keeps it above.
  final allRootIds = [
    for (final id in result.order)
      if (!parentOf.containsKey(id) && result.panels.containsKey(id)) id,
  ];
  // Round 45 (electrical-sim-10-riser-export-crash-empty-band) — the spine is
  // chosen among DRAWN roots only: a page whose roots are all hidden (another
  // column page of the root band) draws no spine at all (it rides the page
  // that carries its root), never a lead to a board that is not placed.
  final rootIds = [
    for (final id in allRootIds)
      if (!hidePanelIds.contains(id)) id,
  ];
  final rootsAllHidden = allRootIds.isNotEmpty && rootIds.isEmpty;
  final spineBeside = sourceChain &&
      rootIds.isNotEmpty &&
      rootIds.every((r) => floorOf(r) < topIndex);
  String? spineRoot;
  if (spineBeside) {
    for (final r in rootIds) {
      if (spineRoot == null || floorOf(r) > floorOf(spineRoot)) spineRoot = r;
    }
  }
  if (sourceChain && !spineBeside && !rootsAllHidden) {
    // Round 65 r2 — a sectioned spine's leftmost LV section clears the
    // floor gutter (2 sections ⇒ the historic centre, byte-identical).
    final sec = _isMvService(project) ? serviceSections(project) : 1;
    final spineCentreX = math.max(_riserGutterW + 2 * _ovW,
        _riserGutterW + 40 + (sec - 1) / 2 * _sectionColPitch + _ovW / 2);
    spine = _buildSourceSpine(project, result, spineCentreX, strings);
    contentOffsetY = spine.height + _ovTierH;
    prims.addAll(spine.prims);
  }

  // ── Place panels left-to-right within their floor band ──────────────────────
  // Group by floor, ordered by result.order (root-first) for stable packing.
  final byFloor = <int, List<String>>{};
  for (final id in result.order) {
    if (!result.panels.containsKey(id)) continue;
    // Round 44 — a board collapsed into a TYPICAL node, or drawn on another
    // column page of a width-bound band, is not placed here.
    if (hidePanelIds.contains(id)) continue;
    (byFloor[floorOf(id)] ??= []).add(id);
  }

  final panelX = <String, double>{};
  final panelY = <String, double>{};
  const panelPitch = _ovW + _riserPanelGap;
  var sheetMaxX = _riserGutterW + _ovW;
  // Round 46 (elec-props-12-riser-rest-page-inherits-other-band-width) — a
  // PAGE ([floorRange]) is as wide as the bands it PRINTS: a board on a band
  // cropped off the page is still placed (its feeders are cut at the page
  // edge with their LANJUT stub) but never widens the sheet, the channel or
  // the gutter hairlines. Null ⇒ every band ⇒ byte-identical.
  final windowLo =
      floorRange == null ? 0 : floorRange.lo.clamp(0, topIndex).toInt();
  final windowHi = floorRange == null
      ? topIndex
      : floorRange.hi.clamp(windowLo, topIndex).toInt();
  bool bandInWindow(int f) => f >= windowLo && f <= windowHi;
  void placePanels() {
    for (final entry in byFloor.entries) {
      final y = bandY(entry.key) + contentOffsetY;
      var x = _riserGutterW + _riserPanelGap;
      for (final id in entry.value) {
        panelX[id] = x;
        panelY[id] = y;
        x += panelPitch;
      }
      if (bandInWindow(entry.key)) sheetMaxX = math.max(sheetMaxX, x);
    }
  }

  placePanels();

  // ── Feeders: vertical riser in a right-hand channel + horizontal branches ───
  final channelX = sheetMaxX + 40;
  // The rightmost board edge per band bounds the clear span of that band's
  // branches (a displaced annotation's first escape).
  final bandRightEdge = <int, double>{};
  for (final entry in byFloor.entries) {
    var right = _riserGutterW + _riserPanelGap;
    for (final id in entry.value) {
      right = math.max(right, panelX[id]! + _ovW);
    }
    bandRightEdge[entry.key] = right;
  }
  // Topology honesty: a feeder / supply segment must never run THROUGH a board
  // box it does not connect to (it would read as if that board were on its
  // path). These test an axis-aligned segment against every board's INTERIOR
  // (0.5 pt inset, so touching an edge is fine).
  bool hBlocked(double y, double xa, double xb) {
    final lo = math.min(xa, xb), hi = math.max(xa, xb);
    for (final id in panelX.keys) {
      final x0 = panelX[id]! + 0.5, x1 = panelX[id]! + _ovW - 0.5;
      final y0 = panelY[id]! + 0.5, y1 = panelY[id]! + _ovH - 0.5;
      if (y > y0 && y < y1 && lo < x1 && hi > x0) return true;
    }
    return false;
  }

  bool vBlocked(double x, double ya, double yb) {
    final lo = math.min(ya, yb), hi = math.max(ya, yb);
    for (final id in panelX.keys) {
      final x0 = panelX[id]! + 0.5, x1 = panelX[id]! + _ovW - 0.5;
      final y0 = panelY[id]! + 0.5, y1 = panelY[id]! + _ovH - 0.5;
      if (x > x0 && x < x1 && lo < y1 && hi > y0) return true;
    }
    return false;
  }

  // Does a root's source drop need the dedicated left trunk? The root sits
  // below other bands when the legacy three-leg drop at its centre column would
  // run straight through a board in between (see the drawing pass below).
  // Shared by the track pre-claim AND the drawing so the two always agree.
  bool rootNeedsTrunk(String id) {
    final sp = spine;
    if (sp == null || spineBeside) return false;
    final zx = panelX[id]! + _ovW / 2;
    final zy = panelY[id]!;
    final midY = (sp.feedY + zy) / 2 + _spineRowDy(sp, id);
    final fx = _spineFeedX(sp, id);
    return vBlocked(fx, sp.feedY, midY) ||
        hBlocked(midY, fx, zx) ||
        vBlocked(zx, midY, zy);
  }

  // One record per drawn feeder, in the deterministic parent-map order. Which
  // legs must jog is decided first; their bus tracks are then claimed per band
  // in GEOMETRIC order — RIGHT-TO-LEFT by jog x (see [_riserBusTrackOffset]) —
  // so no track horizontal crosses another leg's jog vertical.
  // Boards fed by a DRAWN leg: their own outgoing legs leave below the
  // centre-line (see [_kRiserOutLegDy]).
  bool fedOnSheet(String id) {
    // A board fed from ANOTHER sheet (its same-storey feeder hidden by the
    // page plan) draws its incoming `DARI` stub at the centre-line, so its
    // own outgoing legs leave below it exactly like an on-sheet fed board.
    if (offPageFeedNotes.containsKey(id) && panelX.containsKey(id)) {
      return true;
    }
    final par = parentOf[id];
    return par != null && panelX.containsKey(id) && panelX.containsKey(par);
  }

  List<_RiserLeg> buildLegs() => [
        for (final entry in parentOf.entries)
          if (panelX.containsKey(entry.key) && panelX.containsKey(entry.value))
            (
              child: entry.key,
              parent: entry.value,
              cxx: panelX[entry.key]! + _ovW, // child right edge
              pxx: panelX[entry.value]! + _ovW, // parent right edge
              pyy: panelY[entry.value]! +
                  _ovH / 2 +
                  (fedOnSheet(entry.value) ? _kRiserOutLegDy : 0),
              cyy: panelY[entry.key]! + _ovH / 2,
              pjx: _RiserFeeder.jogX(panelX[entry.value]! + _ovW) +
                  (fedOnSheet(entry.value) ? _kRiserOutJogDx : 0),
              // A board between a leg's box and the channel ⇒ that leg jogs to
              // its band's bus row (the clear gap above the boxes). One board
              // per band ⇒ nothing blocks ⇒ the straight legacy geometry,
              // byte-identical.
              pJog: hBlocked(panelY[entry.value]! + _ovH / 2,
                  panelX[entry.value]! + _ovW, channelX),
              cJog: hBlocked(panelY[entry.key]! + _ovH / 2, channelX,
                  panelX[entry.key]! + _ovW),
            ),
      ];

  // Every bus-track claim, per band, in GEOMETRIC claim order: feeder legs
  // right-to-left by jog x (legs leaving ONE parent board share its key ⇒ one
  // track), then the source rows (`top` / `s:<root>`), which ride the LEFT
  // trunk and so sort last (leftmost) — the root is the first board of its
  // band, so its row crosses no jog.
  List<({String key, int band})> buildClaims(List<_RiserLeg> legs) {
    final claims = <({String key, int band, double jx, int seq})>[];
    final claimed = <String>{};
    void claim(String key, int band, double jx) {
      if (!claimed.add(key)) return;
      claims.add((key: key, band: band, jx: jx, seq: claims.length));
    }

    for (final l in legs) {
      if (l.pJog) {
        claim('p:${l.parent}', floorOf(l.parent), l.pjx);
      }
      if (l.cJog) {
        claim('c:${l.child}', floorOf(l.child), _RiserFeeder.jogX(l.cxx));
      }
    }
    for (final id in result.order) {
      if (parentOf.containsKey(id) || !panelX.containsKey(id)) continue;
      if (spineBeside) {
        // The beside-spine lead rides its own row above the root's boxes.
        claim('s:$id', floorOf(id), double.negativeInfinity);
        continue;
      }
      if (!rootNeedsTrunk(id)) continue;
      claim('top', topIndex, double.negativeInfinity);
      if (floorOf(id) != topIndex) {
        claim('s:$id', floorOf(id), double.negativeInfinity);
      }
    }
    claims.sort((a, b) {
      if (a.band != b.band) return a.band.compareTo(b.band);
      final byX = b.jx.compareTo(a.jx); // rightmost first
      return byX != 0 ? byX : a.seq.compareTo(b.seq);
    });
    return [for (final c in claims) (key: c.key, band: c.band)];
  }

  Map<int, int> perBand(List<({String key, int band})> claims) {
    final n = <int, int>{};
    for (final c in claims) {
      n[c.band] = (n[c.band] ?? 0) + 1;
    }
    return n;
  }

  // A band whose tracks would sit closer than [_riserBusMinPitch] in the clear
  // gap GROWS (extra height above its boxes) rather than letting a track climb
  // past the hairline into the upper band's fan-out column. Growth shifts the
  // bands below, so the legs/claims are re-derived on the final positions.
  var legs = buildLegs();
  var claims = buildClaims(legs);
  var trackCount = perBand(claims);
  for (final e in trackCount.entries) {
    final extra = _riserBusTrackExtra(e.value);
    if (extra > 0) bandExtra[e.key] = extra;
  }
  if (bandExtra.isNotEmpty) {
    placePanels();
    legs = buildLegs();
    claims = buildClaims(legs);
    trackCount = perBand(claims);
  }
  final busTrackOf = <String, double>{};
  final claimedSoFar = <int, int>{};
  for (final c in claims) {
    final k = claimedSoFar[c.band] ?? 0;
    claimedSoFar[c.band] = k + 1;
    busTrackOf[c.key] = bandY(c.band) +
        contentOffsetY -
        _riserBusTrackOffset(k, trackCount[c.band]!, bandExtra[c.band] ?? 0);
  }

  // Prims that belong to the beside-root source spine + its root leads: kept
  // WHOLE on the page that carries the spine root's band (never cropped).
  final spineGroup = <SldPrim>{};
  final spineRowY = spineBeside ? busTrackOf['s:$spineRoot'] : null;
  if (spineBeside && spineRowY != null) {
    final raw = _buildSourceSpine(project, result, 0, strings);
    var sMaxX = -double.infinity;
    for (final pr in raw.prims) {
      sMaxX = math.max(
          sMaxX,
          switch (pr) {
            SldRect() => pr.x + pr.w,
            SldLine() => math.max(pr.x1, pr.x2),
            SldLabel() => pr.x + _riserLabelWidth(pr.text, pr.size),
            SldCircle() => pr.cx + pr.r,
          });
    }
    // The column ends 24 units left of the floor gutter; its feed point sits
    // 10 units above the spine root's own supply row.
    // Round 29 (drawings-3-5) — the WHOLE spine stack (the capacitor / solar
    // / battery side nodes hang below the LV main, to the right of the feed)
    // clears that row: the lead rides 10 units below the stack's lowest
    // glyph, never through the capacitor's plates. A spine with no side node
    // below its LV main (height == feedY) is unchanged.
    final rowY = spineRowY;
    final double dx = -24 - (sMaxX.isFinite ? sMaxX : 0.0);
    final dy = rowY - 10 - math.max(raw.feedY, raw.height);
    final shifted = [for (final pr in raw.prims) _shiftPrim(pr, dx, dy)];
    spine = (
      prims: shifted,
      height: raw.height,
      feedX: raw.feedX + dx,
      feedY: raw.feedY + dy,
      rootFeedX: {
        for (final e in raw.rootFeedX.entries) e.key: e.value + dx,
      },
    );
    spineGroup.addAll(shifted);
    prims.addAll(shifted);
  }

  final feeders = <_RiserFeeder>[];
  for (final l in legs) {
    feeders.add(_RiserFeeder(
      role: essential.contains(l.child) ? SldRole.essential : SldRole.normal,
      parent: l.parent,
      px: l.pxx,
      py: l.pyy,
      cx: l.cxx,
      cy: l.cyy,
      bandRight: bandRightEdge[floorOf(l.child)] ?? l.cxx,
      // Feeder annotation (cable + breaker); null when the feeding circuit
      // can't resolve ⇒ that run is left unlabelled (never fabricated).
      label: _feederConnLabel(feederCircuitOf, feederResultOf, l.child,
          parentThreePhase: _parentIsThreePhase(parentOf, result, l.child),
          lengthOverride: typicalFeederLengths[l.child]),
      parentBusY: l.pJog ? busTrackOf['p:${l.parent}'] : null,
      childBusY: l.cJog ? busTrackOf['c:${l.child}'] : null,
      parentJogX: l.pjx,
    ));
  }
  // Pass 1 — every annotation whose DEFAULT anchor is clear keeps it (so a riser
  // whose bands hold one board each is unchanged); pass 2 walks the escape
  // ladder for the rest, stacking them without mutual overlap.
  // Obstacles: every board box, plus every feeder's CHANNEL VERTICAL (a 1-unit
  // wide strip at channelX over the span that feeder's riser leg occupies) — a
  // long tag whose default slot runs past channelX would otherwise be struck
  // through by the riser line — plus every JOGGED leg's bus-track horizontal
  // (jog x .. channel) and its jog vertical (centre-line .. track): tracks sit
  // only 5 units apart, so a tag escaping onto one feeder's track would
  // otherwise be struck through by a NEIGHBOURING feeder's track above it.
  // (A tag never collides with its own branch: its glyph box ends 4 units
  // above the line it rides.)
  // Round 40 (elec-drawings-5-riser-shared-channel-essential-overprints-
  // normal) — feeders from ESSENTIAL boards ride their own channel lane
  // (outside the normal one) whenever normal boards feed too: a single shared
  // vertical printed the normal sub-mains under the essential red (and drew
  // two separate cables as one line). One role only ⇒ one lane ⇒
  // byte-identical.
  //
  // Round 46 (drawings-7-riser-subfeeders-on-parent-channel) — and every
  // PARENT board rides its own lane wherever its channel span overlaps
  // another parent's: a sub-board's outgoing feeders no longer run down the
  // MDP's riser line (three cables on one line read as fed from the MDP).
  // Lanes are assigned greedily in riser order (normal parents first, the
  // essential ones outside them); parents whose spans are clear of each
  // other share a lane. One parent / disjoint spans ⇒ one lane ⇒
  // byte-identical.
  final spanOf = <String, (double, double)>{};
  for (final f in feeders) {
    final a = math.min(f.parentBusY ?? f.py, f.branchY);
    final b = math.max(f.parentBusY ?? f.py, f.branchY);
    final s0 = spanOf[f.parent];
    spanOf[f.parent] =
        s0 == null ? (a, b) : (math.min(s0.$1, a), math.max(s0.$2, b));
  }
  final orderIdx = {
    for (var i = 0; i < result.order.length; i++) result.order[i]: i,
  };
  final laneParents = spanOf.keys.toList()
    ..sort((a, b) {
      final ea = essential.contains(a) ? 1 : 0;
      final eb = essential.contains(b) ? 1 : 0;
      if (ea != eb) return ea.compareTo(eb);
      return (orderIdx[a] ?? 0).compareTo(orderIdx[b] ?? 0);
    });
  final laneOf = <String, int>{};
  final laneSpans = <List<(double, double)>>[];
  var essentialBase = -1;
  for (final par in laneParents) {
    if (essential.contains(par) && essentialBase < 0) {
      essentialBase = laneSpans.length;
    }
    final sp = spanOf[par]!;
    var lane = essentialBase < 0 ? 0 : essentialBase;
    for (; lane < laneSpans.length; lane++) {
      final clear = laneSpans[lane].every((o) =>
          sp.$1 > o.$2 + _kRiserLaneSpanMargin ||
          sp.$2 < o.$1 - _kRiserLaneSpanMargin);
      if (clear) break;
    }
    if (lane == laneSpans.length) laneSpans.add([]);
    laneSpans[lane].add(sp);
    laneOf[par] = lane;
  }
  double chOf(_RiserFeeder f) =>
      channelX + (laneOf[f.parent] ?? 0) * _kRiserLaneGap;
  final outerChannelX = channelX +
      (laneSpans.isEmpty ? 0 : laneSpans.length - 1) * _kRiserLaneGap;
  final stubLaneXs = <double>{
    for (var k = 0; k < math.max(1, laneSpans.length); k++)
      channelX + k * _kRiserLaneGap,
  };
  final placer = _RiserLabelPlacer([
    for (final id in panelX.keys)
      _RiserBox(
          panelX[id]!, panelY[id]!, panelX[id]! + _ovW, panelY[id]! + _ovH),
    for (final f in feeders)
      _RiserBox(chOf(f) - 0.5, math.min(f.parentBusY ?? f.py, f.branchY),
          chOf(f) + 0.5, math.max(f.parentBusY ?? f.py, f.branchY)),
    for (final f in feeders)
      for (final (jx, centreY, busY) in [
        (f.parentJogX, f.py, f.parentBusY),
        (_RiserFeeder.jogX(f.cx), f.cy, f.childBusY),
      ])
        if (busY != null) ...[
          _RiserBox(jx, busY - 0.5, chOf(f), busY + 0.5),
          _RiserBox(jx - 0.5, math.min(busY, centreY), jx + 0.5,
              math.max(busY, centreY)),
        ],
  ], gutterX: _riserGutterW);
  final needsEscape = <_RiserFeeder>[];
  for (final f in feeders) {
    if (f.label == null) continue;
    f.slot = f.defaultSlot(chOf(f));
    if (!placer.reserveIfClear(f.slot, f.label!, _riserFeederLabelSize)) {
      needsEscape.add(f);
    }
  }
  for (final f in needsEscape) {
    final r = placer.escape(f.ladder(outerChannelX, _riserFeederLabelSize),
        f.label!, _riserFeederLabelSize);
    f.slot = r.slot;
    f.cleared = r.cleared;
  }
  // The right edge of the widest DISPLACED annotation — folded into the sheet
  // bounds below so an escaped tag is never clipped. Labels otherwise don't
  // drive the bounds, so a riser with no displacement keeps its exact extents.
  // Round 46 — keyed by the label prim so a page ([floorRange]) widens only
  // for the displaced tags it actually PRINTS (a cropped band's tag never
  // widens the page).
  final displacedRight = Map<SldPrim, double>.identity();
  // Each feeder tag (+ its leader) by the y of the BRANCH it annotates: a
  // page drops a tag whose branch is cropped off it (an escaped tag can
  // stack into the neighbouring band), never printing a spec — or cutting a
  // leader into a false LANJUT stub — for a run that is not on the page.
  final tagBranchY = Map<SldPrim, double>.identity();
  // Every feeder's route (parent leg + optional jog to its bus track, the
  // channel vertical, the child branch + optional jog) is collected per PARENT
  // and merged by [_mergeFeederSegments], so a piece shared by sibling feeders
  // is drawn ONCE — never once per child on identical coordinates, where the
  // last-drawn child's colour won (a normal board's trunk printed red when its
  // essential feeder came last). A piece carried by one role keeps it; a piece
  // shared by normal AND essential feeders takes the PARENT board's role (its
  // own outgoing bus). A lone feeder comes back as its exact legacy lines.
  final segsByParent = <String, List<_FeederSeg>>{};
  for (final f in feeders) {
    final route = segsByParent[f.parent] ??= [];
    final channelX = chOf(f);
    // parent right -> channel; channel vertical riser (length ∝ elevation
    // delta); channel -> child right. A leg with a board in its way jogs up
    // into its band's bus row (above the boxes) so it never crosses that board.
    final pBus = f.parentBusY;
    final double channelTopY;
    if (pBus == null) {
      route.add(_FeederSeg(f.px, f.py, channelX, f.py, f.role));
      channelTopY = f.py;
    } else {
      final jx = f.parentJogX;
      route.add(_FeederSeg(f.px, f.py, jx, f.py, f.role));
      route.add(_FeederSeg(jx, f.py, jx, pBus, f.role));
      route.add(_FeederSeg(jx, pBus, channelX, pBus, f.role));
      channelTopY = pBus;
    }
    route.add(_FeederSeg(channelX, channelTopY, channelX, f.branchY, f.role));
    final cBus = f.childBusY;
    if (cBus == null) {
      route.add(_FeederSeg(channelX, f.cy, f.cx, f.cy, f.role));
    } else {
      final jx = _RiserFeeder.jogX(f.cx);
      route.add(_FeederSeg(channelX, cBus, jx, cBus, f.role));
      route.add(_FeederSeg(jx, cBus, jx, f.cy, f.role));
      route.add(_FeederSeg(jx, f.cy, f.cx, f.cy, f.role));
    }
    final lbl = f.label;
    if (lbl == null) continue;
    final (lx, ly) = f.slot;
    final def = f.defaultSlot(channelX);
    final dx = lx - def.$1, dy = ly - def.$2;
    final tag =
        SldLabel(lx, ly, lbl, size: _riserFeederLabelSize, role: f.role);
    if (dx != 0 || dy != 0) {
      displacedRight[tag] = lx + _riserLabelWidth(lbl, _riserFeederLabelSize);
    }
    // A tag pulled well off its anchor — or one no slot could fully clear —
    // gets a thin leader from the nearest point on ITS branch, so it still
    // reads as this feeder's spec.
    if (!f.cleared || math.sqrt(dx * dx + dy * dy) > _kRiserLeaderThreshold) {
      // The branch segment the leader lands on: the bus row (jog x .. channel)
      // for a jogged child leg, else the straight branch (child .. channel).
      final segL =
          cBus == null ? math.min(f.cx, channelX) : _RiserFeeder.jogX(f.cx);
      final segR = cBus == null ? math.max(f.cx, channelX) : channelX;
      final bx = math.min(math.max(lx, segL), segR);
      // Land the leader on the NEAR end of the text, so a tag diverted LEFT of
      // its branch is not crossed by the leader that points at it.
      final rx = lx + _riserLabelWidth(lbl, _riserFeederLabelSize);
      final endX = rx < bx ? rx : lx;
      final leader = SldLine(bx, f.branchY, endX, ly,
          weight: SldWeight.thin, role: f.role);
      tagBranchY[leader] = f.branchY;
      prims.add(leader);
    }
    tagBranchY[tag] = f.branchY;
    prims.add(tag);
  }
  final mergedByParent = <String, List<SldLine>>{};
  for (final entry in segsByParent.entries) {
    final lines = _mergeFeederSegments(entry.value,
        parentRole:
            essential.contains(entry.key) ? SldRole.essential : SldRole.normal);
    mergedByParent[entry.key] = lines;
    prims.addAll(lines);
  }
  // Round 46 — two DIFFERENT boards' feeder runs lying on one line (a shared
  // stretch reads as one cable) are counted ([SldSheet.overlapCount] ⇒ the
  // legibility note), never silent. Each overlap as (vertical, at, lo, hi).
  // The incoming `DARI` stub of a board fed from another sheet is its own
  // group, so a stub collinear with any feeder run is counted too.
  final offPageStubs = <String, SldLine>{
    for (final id in offPageFeedNotes.keys)
      if (panelX[id] != null && panelY[id] != null)
        id: SldLine(panelX[id]! + _ovW, panelY[id]! + _ovH / 2,
            panelX[id]! + _ovW + _riserPanelGap / 2 - 2, panelY[id]! + _ovH / 2,
            weight: SldWeight.medium,
            role: essential.contains(id) ? SldRole.essential : SldRole.normal),
  };
  final feederLineOverlaps = _collinearOverlaps([
    ...mergedByParent.values,
    for (final l in offPageStubs.values) [l],
  ]);
  sheetMaxX = math.max(sheetMaxX, outerChannelX);

  // Source -> each root: from the LV-main bus bottom into the root panel.
  if (spine != null && spineBeside) {
    // Beside-root spine: down the spine column to the root's own supply row,
    // across (above its band's boxes), down into the root. The spine root is
    // the HIGHEST root, so every other root's lead runs down, never back up
    // through the spine column.
    for (final id in result.order) {
      if (parentOf.containsKey(id) || !panelX.containsKey(id)) continue;
      final zx = panelX[id]! + _ovW / 2;
      final zy = panelY[id]!;
      final rowY = busTrackOf['s:$id'];
      if (rowY == null) continue;
      final fx = _spineFeedX(spine, id);
      final lead = [
        SldLine(fx, spine.feedY, fx, rowY,
            weight: SldWeight.medium, role: SldRole.source),
        SldLine(fx, rowY, zx, rowY,
            weight: SldWeight.medium, role: SldRole.source),
        SldLine(zx, rowY, zx, zy,
            weight: SldWeight.medium, role: SldRole.source),
      ];
      prims.addAll(lead);
      if (id == spineRoot) spineGroup.addAll(lead);
    }
  } else if (spine != null) {
    for (final id in result.order) {
      if (parentOf.containsKey(id) || !panelX.containsKey(id)) continue;
      final zx = panelX[id]! + _ovW / 2;
      final zy = panelY[id]!;
      final midY = (spine.feedY + zy) / 2 + _spineRowDy(spine, id);
      final straightBlocked = rootNeedsTrunk(id);
      final fx = _spineFeedX(spine, id);
      if (!straightBlocked) {
        // The root sits on (or the drop clears) every band above it: the
        // legacy three-leg drop, byte-identical.
        prims.add(SldLine(fx, spine.feedY, fx, midY,
            weight: SldWeight.medium, role: SldRole.source));
        prims.add(SldLine(fx, midY, zx, midY,
            weight: SldWeight.medium, role: SldRole.source));
        prims.add(SldLine(zx, midY, zx, zy,
            weight: SldWeight.medium, role: SldRole.source));
        continue;
      }
      // A root below other bands: the drop at the root's centre column would
      // run straight through the first board of every band in between (reading
      // as if that board were on the main supply path). Route it down a
      // DEDICATED trunk in the gap left of the first column instead, along the
      // clear bus row above the top band, and enter the root from its own
      // band's bus row.
      const trunkX = _riserGutterW + _riserPanelGap / 2;
      final topRowY = busTrackOf['top']!;
      // A root on the TOP band rides the same source row (one continuous path).
      final rootRowY = floorOf(id) == topIndex ? topRowY : busTrackOf['s:$id']!;
      prims.add(SldLine(fx, spine.feedY, fx, topRowY,
          weight: SldWeight.medium, role: SldRole.source));
      prims.add(SldLine(fx, topRowY, trunkX, topRowY,
          weight: SldWeight.medium, role: SldRole.source));
      prims.add(SldLine(trunkX, topRowY, trunkX, rootRowY,
          weight: SldWeight.medium, role: SldRole.source));
      prims.add(SldLine(trunkX, rootRowY, zx, rootRowY,
          weight: SldWeight.medium, role: SldRole.source));
      prims.add(SldLine(zx, rootRowY, zx, zy,
          weight: SldWeight.medium, role: SldRole.source));
    }
  }

  // ── Floor gutter: per band, name + FFL + a hairline grid line ───────────────
  for (var i = 0; i < levelCount; i++) {
    final y = bandY(i) + contentOffsetY;
    // The hairline sits below the densest board's fan-out column so a board's
    // load-way stubs never cross into the next floor band.
    final gridY = y + _ovH + _fanColH + _riserPanelGap / 2;
    prims.add(SldLine(0, gridY, sheetMaxX, gridY, weight: SldWeight.thin));
    if (hasFloors) {
      final fl = building.floors[i];
      prims.add(SldLabel(6, y + 17, fl.name.isEmpty ? 'L${i + 1}' : fl.name,
          size: 10, bold: true));
      prims.add(SldLabel(
          6, y + 33, 'FFL ${_ffl(building.elevationOf(i).meters)}',
          size: 8));
    } else {
      // Tier-fallback gutter: Tier n, root tier at the top.
      final tier = topIndex - i; // band i is depth `tier`
      prims.add(SldLabel(
          6, y + 17, strings.note(DwgText.elTier, {'n': '${tier + 1}'}),
          size: 10, bold: true));
    }
    // Round 44 — a width-bound band split into board COLUMN pages names the
    // boards drawn on the other sheets.
    final note = bandNotes[i];
    if (note != null) {
      prims.add(SldLabel(
          6, y + 47, strings.callout(DwgText.continuedOtherList),
          size: 7));
      prims.add(SldLabel(6, y + 57, note, size: 7));
    }
    // Round 46 (elec-props-12-riser-same-band-ancestor-chain-illegible) — a
    // drawn board whose feeding board (on this SAME storey) is drawn on
    // another sheet names it here, and its incoming leg is drawn as a short
    // stub at its entry (below), so it never reads as a root.
    final fedFrom = [
      for (final id in byFloor[i] ?? const <String>[])
        if (offPageFeedNotes[id] != null && panelX.containsKey(id))
          (
            text: '${offPageFeedNotes[id]} > '
                '${typicalNames[id] ?? result.panels[id]?.name ?? id}',
            tag: _feederConnLabel(feederCircuitOf, feederResultOf, id,
                parentThreePhase: _parentIsThreePhase(parentOf, result, id),
                lengthOverride: typicalFeederLengths[id]),
            role: essential.contains(id) ? SldRole.essential : SldRole.normal,
          ),
    ];
    // Drawing backlog C-2 — the storeys the riser leaves off (no board, no
    // feeder) listed compactly under the edge band's FFL, TANPA PANEL.
    final levelNote = levelNotes[i];
    final lnDy = levelNote != null ? 20.0 : 0.0;
    if (levelNote != null) {
      final ly = y + 47 + (note != null ? 24.0 : 0.0);
      final parts = levelNote.split('\t');
      for (var k = 0; k < parts.length; k++) {
        prims.add(SldLabel(6, ly + 10 * k, parts[k], size: 7));
      }
    }
    if (fedFrom.isNotEmpty) {
      final dy = (note != null ? 24.0 : 0.0) + lnDy;
      prims.add(SldLabel(
          6, y + 47 + dy, strings.callout(DwgText.fromOtherList),
          size: 7));
      var row = 0;
      for (var k = 0; k < fedFrom.length; k++) {
        prims.add(SldLabel(6, y + 57 + dy + 10.0 * row++, fedFrom[k].text,
            size: 7, role: fedFrom[k].role));
        // Fix round 3 (S4, 2026-11-13) — the feeder whose leg is cut to an
        // off-sheet stub carries its tag HERE (cable · device · length, the
        // same `_feederConnLabel` every drawn leg prints), so every feeder on
        // the riser is labelled once — the parent's sheet names the board
        // only ('LANJUT (lembar lain): ...').
        final tag = fedFrom[k].tag;
        if (tag != null) {
          for (final line in _riserGutterWrap(tag, 7)) {
            prims.add(SldLabel(6, y + 57 + dy + 10.0 * row++, line,
                size: 7, role: fedFrom[k].role));
          }
        }
      }
    }
  }
  prims.addAll(offPageStubs.values);

  // Per-panel horizontal budget for the load-way fan-out stub labels below the
  // box: the clear space from the stub label's x to the NEXT panel's box left
  // edge in the same band (or the sheet's right margin, `sheetMaxX`, for the
  // band's last panel) — so a name only truncates as far as a neighbour
  // actually forces, never shorter than the old fixed 14 chars. `byFloor`'s
  // per-band lists are already in left-to-right x order (panels are placed by
  // walking them in that order above).
  final fanRightLimit = <String, double>{};
  for (final ids in byFloor.values) {
    for (var i = 0; i < ids.length; i++) {
      fanRightLimit[ids[i]] =
          i + 1 < ids.length ? panelX[ids[i + 1]]! : sheetMaxX;
    }
  }

  // ── Panel nodes (drawn last, over the grid) ─────────────────────────────────
  for (final id in result.order) {
    final p = result.panels[id];
    if (p == null || !panelX.containsKey(id)) continue;
    final x = panelX[id]!;
    final y = panelY[id]!;
    final role = essential.contains(id) ? SldRole.essential : SldRole.normal;
    prims.add(SldRect(x, y, _ovW, _ovH, role: role));
    final tag = (p.tag != null && p.tag!.isNotEmpty) ? '  [${p.tag}]' : '';
    prims.add(SldLabel(x + 7, y + 17, typicalNames[id] ?? '${p.name}$tag',
        size: 10, bold: true, role: role));
    prims.add(SldLabel(
        x + 7,
        y + 33,
        _compactNodeSubLine(p,
            model: panelModelById[id], language: strings.language),
        size: 7.5, role: role));

    // Per-floor branch fan-out: the panel's NON-FEEDER outgoing load ways as a
    // compact column of short labelled stubs below the box — the real riser
    // convention (what each board distributes on its floor). Capped at
    // [kRiserFanMax]; the remainder collapses to a `+N more` row (summarised,
    // never silently dropped).
    final loadWays = [
      for (final cr in p.circuits)
        if (!feederCircuitIds.contains(cr.circuitId)) cr
    ];
    final shown = loadWays.length > kRiserFanMax
        ? loadWays.sublist(0, kRiserFanMax)
        : loadWays;
    // The stub label starts at x+26; budget its TOTAL printed width (name +
    // the ' <rating>A[ 3ph]' suffix — the suffix is drawn too, so it must
    // count against the same box) so the label's measured width (chars x
    // size x kElectricalRiserLabelCharW, the SAME per-char advance the
    // feeder-annotation collision boxes use) never crosses the clear space to
    // the next panel/fan column. The NAME portion alone is floored at the
    // original fixed 14 chars so it's never shorter than before.
    const fanClearanceX = 10.0;
    final fanAvailX =
        (fanRightLimit[id] ?? sheetMaxX) - (x + 26) - fanClearanceX;
    const fanCharW = _fanLabelSize * kElectricalRiserLabelCharW;
    final fanTotalBudget = fanCharW <= 0 ? 14 : (fanAvailX / fanCharW).floor();
    var row = 0;
    for (final cr in shown) {
      final sy = y + _ovH + _fanTopGap + row * _fanRowH;
      prims.add(
          SldLine(x + 8, sy, x + 22, sy, weight: SldWeight.thin, role: role));
      final ph = cr.threePhase ? ' 3ph' : '';
      final suffix = ' ${_num(cr.breaker.ratingA.amperes)}A$ph';
      final fanNameBudget = math.max(14, fanTotalBudget - suffix.length);
      final nm = _fanOutLabel(cr.name, maxLen: fanNameBudget);
      prims.add(SldLabel(x + 26, sy + 3, '$nm$suffix',
          size: _fanLabelSize, role: role));
      row++;
    }
    if (loadWays.length > kRiserFanMax) {
      final more = loadWays.length - kRiserFanMax;
      final sy = y + _ovH + _fanTopGap + row * _fanRowH;
      prims.add(
          SldLine(x + 8, sy, x + 22, sy, weight: SldWeight.thin, role: role));
      prims.add(SldLabel(
          x + 26, sy + 3, strings.note(DwgText.elMore, {'n': '$more'}),
          size: _fanLabelSize, role: role));
    }
  }

  // ── Page crop (Round 23, elec-drafting-2-1) ────────────────────────────────
  var stubOverlaps = 0;
  if (floorRange != null) {
    final lo = floorRange.lo.clamp(0, topIndex);
    final hi = floorRange.hi.clamp(lo, topIndex);
    double gridY(int i) =>
        bandY(i) + contentOffsetY + _ovH + _fanColH + _riserPanelGap / 2;
    final top = hi >= topIndex ? double.negativeInfinity : gridY(hi + 1);
    final bottom = lo <= 0 ? double.infinity : gridY(lo);
    String floorName(int i) {
      if (hasFloors) {
        final n = building.floors[i].name;
        return n.isEmpty ? 'L${i + 1}' : n;
      }
      return strings.note(DwgText.elTier, {'n': '${topIndex - i + 1}'});
    }

    final keepSpine = spineRoot != null &&
        floorOf(spineRoot) >= lo &&
        floorOf(spineRoot) <= hi;
    const eps = 1e-6;
    bool inWin(double y) => y >= top - eps && y <= bottom + eps;
    final cropped = <SldPrim>[];
    final stubs = <String>{};
    // Round 43 (elec-drawings-6-riser-lanjut-stub-overprints-feeder-label) —
    // stubs are PLACED after the crop, against every kept label (the feeder
    // cable / breaker annotations the riser placer already put at the top of
    // the window) AND every stub placed before, stepping away from the page
    // edge until clear; a stub with no clear slot inside the window is
    // COUNTED ([SldSheet.overlapCount] ⇒ the legibility note), never silent.
    final stubRequests = <(double, double, int, SldRole, double)>[];
    void stub(double x, double y, int floor, SldRole role, {double dir = 1}) {
      if (!stubs.add('${x.toStringAsFixed(2)}@${y.toStringAsFixed(2)}')) return;
      stubRequests.add((x, y, floor, role, dir));
    }

    for (final pr in prims) {
      if (spineGroup.contains(pr)) {
        if (keepSpine) cropped.add(pr);
        continue;
      }
      final tagY = tagBranchY[pr];
      if (tagY != null && !inWin(tagY)) continue;
      switch (pr) {
        case SldRect():
          if (inWin(pr.y) && inWin(pr.y + pr.h)) cropped.add(pr);
        case SldLabel():
          if (inWin(pr.y)) cropped.add(pr);
        case SldCircle():
          if (inWin(pr.cy)) cropped.add(pr);
        case SldLine():
          final ya = math.min(pr.y1, pr.y2), yb = math.max(pr.y1, pr.y2);
          if (yb < top - eps || ya > bottom + eps) continue;
          if (ya >= top - eps && yb <= bottom + eps) {
            cropped.add(pr);
            continue;
          }
          // Clip a line crossing the page edge(s).
          double xAt(double y) => (pr.y2 - pr.y1).abs() < eps
              ? pr.x1
              : pr.x1 + (pr.x2 - pr.x1) * (y - pr.y1) / (pr.y2 - pr.y1);
          final ca = math.max(ya, top), cb = math.min(yb, bottom);
          cropped.add(SldLine(xAt(ca), ca, xAt(cb), cb,
              weight: pr.weight,
              role: pr.role,
              layer: pr.layer,
              dashed: pr.dashed));
          if (ya < top - eps) {
            stub(xAt(ca), ca + _fanLabelSize + 2, hi + 1, pr.role);
          }
          if (yb > bottom + eps) {
            stub(xAt(cb), cb - 3, lo - 1, pr.role, dir: -1);
          }
      }
    }
    // Place the stubs (see `stub`).
    final keptBoxes = <_RiserBox>[
      for (final l in cropped.whereType<SldLabel>())
        _RiserBox(
            l.x, l.y - l.size, l.x + _riserLabelWidth(l.text, l.size), l.y),
    ];
    bool hits(_RiserBox b) {
      for (final o in keptBoxes) {
        if (b.overlap(o) > 1e-9) return true;
      }
      return false;
    }

    // Round 46 — adjacent LANES crossing one page edge toward one floor
    // (same role) share ONE stub at the leftmost lane: three identical
    // 'LANJUT KE <floor>' tags a lane-gap apart only crowd the edge.
    final merged = <(double, double, int, SldRole, double)>[];
    final byEdge = [...stubRequests]..sort((a, b) {
        final c = a.$2.compareTo(b.$2);
        return c != 0 ? c : a.$1.compareTo(b.$1);
      });
    for (final r in byEdge) {
      final last = merged.isEmpty ? null : merged.last;
      if (last != null &&
          (last.$2 - r.$2).abs() < 1e-6 &&
          last.$3 == r.$3 &&
          last.$4 == r.$4 &&
          r.$1 - last.$1 <= _kRiserLaneGap * 3 + 1e-6 &&
          stubLaneXs.contains(r.$1)) {
        continue;
      }
      merged.add(r);
    }
    for (final (x, y, floor, role, dir) in merged) {
      final text = strings.callout(DwgText.continuedTo, {'to': floorName(floor)});
      final w = _riserLabelWidth(text, _fanLabelSize);
      _RiserBox boxAt(double sy) =>
          _RiserBox(x + 3, sy - _fanLabelSize, x + 3 + w, sy);
      var sy = y;
      var clear = !hits(boxAt(sy));
      for (var k = 0; !clear && k < 40; k++) {
        // Round 46 — one stub PITCH that leaves room for the plot fit to
        // grow a stacked stub to the 7 pt floor (lanes put several stubs a
        // lane-gap apart at one page edge; an 8-unit stack locked them at
        // ~6 pt).
        final next = sy + dir * _kRiserStubPitch;
        if (!inWin(next) || !inWin(next - _fanLabelSize)) break;
        sy = next;
        clear = !hits(boxAt(sy));
      }
      if (!clear) {
        sy = y;
        stubOverlaps++;
      }
      keptBoxes.add(boxAt(sy));
      cropped.add(SldLabel(x + 3, sy, text, size: _fanLabelSize, role: role));
    }
    prims
      ..clear()
      ..addAll(cropped);
    // Only the shared stretches this page prints.
    feederLineOverlaps.removeWhere((o) => o.$1
        ? math.min(o.$4, bottom) - math.max(o.$3, top) <= eps
        : !inWin(o.$2));
  }

  // ── Bounds ─────────────────────────────────────────────────────────────────
  var minX = 0.0,
      minY = double.infinity,
      maxX = sheetMaxX,
      maxY = -double.infinity;
  for (final pr in prims) {
    switch (pr) {
      case SldRect():
        minX = math.min(minX, pr.x);
        minY = math.min(minY, pr.y);
        maxY = math.max(maxY, pr.y + pr.h);
        maxX = math.max(maxX, pr.x + pr.w);
      case SldLine():
        minX = math.min(minX, math.min(pr.x1, pr.x2));
        minY = math.min(minY, math.min(pr.y1, pr.y2));
        maxY = math.max(maxY, math.max(pr.y1, pr.y2));
        maxX = math.max(maxX, math.max(pr.x1, pr.x2));
      case SldLabel():
        // drafting-9: the label's top (y - size), not its baseline.
        minX = math.min(minX, pr.x);
        minY = math.min(minY, pr.y - pr.size);
      case SldCircle():
        minX = math.min(minX, pr.cx - pr.r);
        minY = math.min(minY, pr.cy - pr.r);
        maxY = math.max(maxY, pr.cy + pr.r);
        maxX = math.max(maxX, pr.cx + pr.r);
    }
  }
  // A DISPLACED feeder annotation escapes past the channel — widen the sheet so
  // it can't be clipped (no displacement ⇒ -infinity ⇒ the bounds are unchanged).
  for (final pr in prims) {
    final r = displacedRight[pr];
    if (r != null) maxX = math.max(maxX, r);
  }
  if (!minY.isFinite) {
    minY = 0;
    maxY = 1;
  }
  if (maxX <= minX) maxX = minX + 1;

  final supplyNote = _supplyNoteOf(result.supply, strings);

  return SldSheet(
    prims: prims,
    minX: minX,
    minY: minY,
    maxX: maxX,
    maxY: maxY,
    legend: [
      if (_anyRolePrim(prims, SldRole.normal))
        SldLegendEntry(strings.note(DwgText.elCodeNormal),
            strings.note(DwgText.elLgNormalSupply)),
      if (_anyEssentialPrim(prims))
        SldLegendEntry(strings.note(DwgText.elCodeEssential),
            strings.note(DwgText.elLgEssentialSupply)),
      SldLegendEntry('FFL', strings.note(DwgText.elLgFfl)),
      // Round 40 (elec-drawings-5-riser-page-legend-keys-unprinted-source) —
      // keyed only when the spine is actually DRAWN on this sheet (a
      // paginated page without the root band carries no source prims).
      if (sourceChain && _anyRolePrim(prims, SldRole.source))
        SldLegendEntry(strings.note(DwgText.elCodeSource),
            _sourceLegendText(project, strings)),
      // The source spine draws the system-earthing mark, so surface it too.
      if (sourceChain && _anyRolePrim(prims, SldRole.source))
        SldLegendEntry(strings.note(DwgText.elCodeEarth),
            strings.note(DwgText.elLgEarth)),
      // Round 65 r2 — a sectioned spine draws its bus couplers on this sheet.
      if (sourceChain && _hasOpenCoupler(prims)) _couplerLegend(strings),
      // Fix round 3 (O3) — the genset's transfer switch, keyed when drawn.
      ..._transferLegend(prims, strings),
    ],
    supplyNote: supplyNote,
    overlapCount: stubOverlaps + feederLineOverlaps.length,
  );
}

/// [p] translated by ([dx], [dy]) — every field else verbatim.
SldPrim _shiftPrim(SldPrim p, double dx, double dy) => switch (p) {
      SldLine() => SldLine(p.x1 + dx, p.y1 + dy, p.x2 + dx, p.y2 + dy,
          weight: p.weight,
          role: p.role,
          layer: p.layer,
          dashed: p.dashed,
          dashDot: p.dashDot,
          annotation: p.annotation),
      SldRect() =>
        SldRect(p.x + dx, p.y + dy, p.w, p.h, weight: p.weight, role: p.role),
      SldLabel() => SldLabel(p.x + dx, p.y + dy, p.text,
          size: p.size, bold: p.bold, role: p.role),
      SldCircle() =>
        SldCircle(p.cx + dx, p.cy + dy, p.r,
            weight: p.weight, role: p.role, annotation: p.annotation),
    };

/// The number of floor BANDS [buildElectricalRiser] draws for [project] —
/// the building's levels, else (no [building]) the feeder-depth tiers. The
/// page chunker ([paginatedRiserSheets]) splits on this count.
/// Round 44 — the riser BAND (floor index, 0 = lowest) each board is drawn
/// on: its placed floor (clamped), else a depth tier rising from the
/// service-entrance floor; with no building, the depth tier (root at the top
/// band). The ONE floor rule [buildElectricalRiser] and its pagination share.
Map<String, int> electricalRiserFloorOf(ElectricalProject project,
    ElectricalSystemResult result, BuildingLevels? building) {
  final parentOf = _parentOf(project, result);
  final panelModelById = {for (final p in project.panels) p.id: p};
  final depth = <String, int>{};
  for (final id in result.order) {
    final par = parentOf[id];
    depth[id] = par == null ? 0 : (depth[par] ?? 0) + 1;
  }
  final maxDepth = depth.values.isEmpty ? 0 : depth.values.reduce(math.max);
  final hasFloors = building != null && building.levelCount > 0;
  final levelCount = hasFloors ? building.levelCount : (maxDepth + 1);
  int floorOf(String id) {
    if (hasFloors) {
      final lp = panelModelById[id]?.layoutPos;
      if (lp != null) {
        return lp.floorIndex.clamp(0, levelCount - 1);
      }
      // Drawing backlog C-2 — an unplaced board with a declared floor
      // ([ElectricalPanel.floorIndex]) stands on that floor's band.
      final fi = panelModelById[id]?.floorIndex;
      if (fi != null) return fi.clamp(0, levelCount - 1);
      // Round 15 (drafting-visual-2-4) — unplaced ⇒ a depth tier RISING from
      // the service-entrance (GROUND) floor: the PLN-fed root sits at the
      // entrance and each feeder depth climbs one floor (riser convention).
      // It used to land the root on the TOP floor stamped with that floor's
      // real FFL (+7.50) — a fabricated location — with Ground left empty.
      final d = depth[id] ?? 0;
      return (building.groundIndex + d).clamp(0, levelCount - 1);
    }
    // No floors ⇒ tier mode: root (depth 0) at the top band (highest index).
    final d = depth[id] ?? 0;
    return (levelCount - 1 - d).clamp(0, levelCount - 1);
  }

  return {for (final id in result.order) id: floorOf(id)};
}

/// Round 44 (regression-riser-width-bound-band-still-illegible) — sibling
/// boards a riser band may draw as ONE typical node: leaf boards (feeding
/// nothing) on the same band, fed by the same parent with the same feeder
/// annotation (cable + breaker), with the same incomer rating / poles, role
/// and sorted way make-up (kind, rating, conductor). Each group of ≥ 2 is
/// keyed by its first board (in riser order) → every member, in order.
Map<String, List<String>> electricalRiserTypicalGroups(
    ElectricalProject project,
    ElectricalSystemResult result,
    BuildingLevels? building) {
  final parentOf = _parentOf(project, result);
  final floorOf = electricalRiserFloorOf(project, result, building);
  final essential = essentialPanelIds(project, result);
  final (feederCircuitOf, feederResultOf) =
      _feederLabelLookups(project, result, parentOf);
  final hasChildren = {...parentOf.values};
  final panelModelById = {for (final p in project.panels) p.id: p};
  final feederCircuitIds = <String>{
    for (final p in project.panels)
      for (final c in p.circuits)
        if (c.feedsPanelId != null) c.id
  };
  final groups = <String, List<String>>{};
  for (final id in result.order) {
    final p = result.panels[id];
    final par = parentOf[id];
    if (p == null || par == null || hasChildren.contains(id)) continue;
    // Round 45 — each way's LOAD rides its token, and the node's printed
    // sub-line (incomer + demand kW / kVA) and fan-out rows join the key, so
    // a typical node never prints one member's figures for another.
    final ways = [
      for (final c in p.circuits)
        '${c.loadKind.name}:${_num(c.breaker.ratingA.amperes)}:'
            '${_num(c.cable.csaMm2)}:${c.threePhase}:'
            '${c.connectedWOrLoad.round()}',
    ]..sort();
    final key = [
      par,
      floorOf[id],
      essential.contains(id),
      _num(p.incomer.breaker.ratingA.amperes),
      p.incomer.poles,
      // Round 45 (electrical-sim-10-typical-collapse-never-fires-length-in-
      // key) — the feeder SPEC without its length: identical boards sit at
      // different distances from their DB; the typical node prints the
      // members' length range instead ([electricalRiserTypicalFeederLength]).
      _feederConnLabel(feederCircuitOf, feederResultOf, id,
              parentThreePhase: _parentIsThreePhase(parentOf, result, id),
              withLength: false) ??
          '-',
      _compactNodeSubLine(p, model: panelModelById[id]),
      _riserFanOutRows(p, feederCircuitIds).join(';'),
      ways.join(','),
    ].join('|');
    (groups[key] ??= []).add(id);
  }
  return {
    for (final g in groups.values)
      if (g.length >= 2) g.first: g,
  };
}

/// Drawing backlog C-3 — a typical node's per-board feeder table at
/// ([x], [y] = its top): a title, a PANEL | FEEDER header and one row per
/// member, framed. Returns the prims, width and height (sheet units).
(List<SldPrim>, double, double) _typicalFeederTable(double x, double y,
    String title, List<(String, String)> rows, DrawingStrings t,
    {SldRole role = SldRole.normal}) {
  final colPanel = t.note(DwgText.elColPanel);
  final colFeeder = t.note(DwgText.elColFeeder);
  const pad = 4.0;
  // Cells are sized for the text grown to the plotted floor on a sheet fitted
  // at down to ~0.7 scale ([fitSldSheetForPlot] grows a label only into
  // clear paper, never across the cell rules).
  const sz = _ovTableTextSize * 1.45;
  final c1 = [
        _riserLabelWidth(colPanel, sz),
        for (final r in rows) _riserLabelWidth(r.$1, sz),
      ].reduce(math.max) +
      2 * pad;
  final c2 = [
        _riserLabelWidth(colFeeder, sz),
        for (final r in rows) _riserLabelWidth(r.$2, sz),
      ].reduce(math.max) +
      2 * pad;
  final w = math.max(c1 + c2, _riserLabelWidth(title, sz) + 2 * pad);
  const tsz = _ovTableTextSize;
  final top = y + _ovTableRowH + 2;
  final h = (rows.length + 1) * _ovTableRowH;
  final out = <SldPrim>[
    SldLabel(x, y + tsz, title, size: tsz, bold: true, role: role),
    SldRect(x, top, w, h, role: role),
    SldLine(x + c1, top, x + c1, top + h, weight: SldWeight.thin, role: role),
    SldLine(x, top + _ovTableRowH, x + w, top + _ovTableRowH,
        weight: SldWeight.thin, role: role),
    SldLabel(x + pad, top + _ovTableRowH - 3, colPanel, size: tsz, role: role),
    SldLabel(x + c1 + pad, top + _ovTableRowH - 3, colFeeder,
        size: tsz, role: role),
  ];
  for (var i = 0; i < rows.length; i++) {
    final by = top + (i + 2) * _ovTableRowH - 3;
    out
      ..add(SldLabel(x + pad, by, rows[i].$1, size: tsz, role: role))
      ..add(SldLabel(x + c1 + pad, by, rows[i].$2, size: tsz, role: role));
  }
  return (out, w, h + _ovTableRowH + 2);
}

/// Drawing backlog C-3 — sibling LEAF boards the building single-line may draw
/// as ONE typical node: fed by the same board, the same essential role, and an
/// identical incomer (rating + poles) and way make-up (each way's kind,
/// rating, conductor, phases and load) with the same printed sub-line — their
/// FEEDERS may differ (they are tabulated per board). Groups are runs of ≥ 3
/// consecutive siblings (board order), keyed by their first board → members.
Map<String, List<String>> electricalOverviewTypicalGroups(
    ElectricalProject project, ElectricalSystemResult result) {
  final parentOf = _parentOf(project, result);
  final essential = essentialPanelIds(project, result);
  final hasChildren = {...parentOf.values};
  final panelModelById = {for (final p in project.panels) p.id: p};
  String? keyOf(String id) {
    final p = result.panels[id];
    final par = parentOf[id];
    if (p == null || par == null || hasChildren.contains(id)) return null;
    final ways = [
      for (final c in p.circuits)
        '${c.loadKind.name}:${_num(c.breaker.ratingA.amperes)}:'
            '${_num(c.cable.csaMm2)}:${c.threePhase}:'
            '${c.connectedWOrLoad.round()}',
    ]..sort();
    return [
      par,
      essential.contains(id),
      _num(p.incomer.breaker.ratingA.amperes),
      p.incomer.poles,
      p.system.name,
      _compactNodeSubLine(p, model: panelModelById[id]),
      ways.join(','),
    ].join('|');
  }

  final out = <String, List<String>>{};
  final byParent = <String, List<String>>{};
  for (final id in result.order) {
    final par = parentOf[id];
    if (par != null) (byParent[par] ??= []).add(id);
  }
  for (final kids in byParent.values) {
    var run = <String>[];
    String? runKey;
    void flush() {
      if (run.length >= 3) out[run.first] = run;
      run = <String>[];
    }

    for (final k in kids) {
      final key = keyOf(k);
      if (key == null || key != runKey) {
        flush();
        runKey = key;
        if (key == null) continue;
      }
      run.add(k);
    }
    flush();
  }
  return out;
}

/// Round 45 — the fan-out rows a riser node prints (way name + rating
/// [+ 3ph], the first [kRiserFanMax], then '+N more'), untruncated: the
/// TIPIKAL key compares what the node would print. Round N-2 — a grouping
/// KEY, never printed: the overflow row is the bare count (`+N`), the same
/// in every drawing language.
List<String> _riserFanOutRows(
    ElectricalPanelResult p, Set<String> feederCircuitIds) {
  final ways = [
    for (final cr in p.circuits)
      if (!feederCircuitIds.contains(cr.circuitId)) cr
  ];
  return [
    for (final cr in ways.take(kRiserFanMax))
      '${cr.name} ${_num(cr.breaker.ratingA.amperes)}A'
          '${cr.threePhase ? ' 3ph' : ''}',
    if (ways.length > kRiserFanMax) '+${ways.length - kRiserFanMax}',
  ];
}

/// Round 45 — the feeder LENGTH a typical node prints for its [members]:
/// the single length when they agree, else the `<min>..<max> m` range (the
/// longest member is the voltage-drop basis), so the collapsed node never
/// states one member's run for all of them. Null when no member resolves a
/// positive length.
String? electricalRiserTypicalFeederLength(ElectricalProject project,
    ElectricalSystemResult result, List<String> members) {
  final parentOf = _parentOf(project, result);
  final (_, feederResultOf) = _feederLabelLookups(project, result, parentOf);
  final lengths = [
    for (final id in members)
      if ((feederResultOf[id]?.lengthM ?? 0) > 0) feederResultOf[id]!.lengthM,
  ];
  if (lengths.isEmpty) return null;
  final lo = lengths.reduce(math.min), hi = lengths.reduce(math.max);
  final a = planLengthLabel(Length(lo)), b = planLengthLabel(Length(hi));
  if (a == b) return a;
  return '${a.replaceAll(' m', '')}..$b';
}

/// The typical-node name for [names] (≥ 2, riser order): the shared prefix
/// up to its last space, then `<first>..<last> (TIPIKAL xN)` —
/// 'PHB UNIT 101..116 (TIPIKAL x16)'.
///
/// Round N-2 — the TIPIKAL word prints in [language].
String electricalTypicalName(List<String> names,
    {DrawingLanguage language = kDefaultDrawingLanguage}) {
  final a = names.first, b = names.last;
  var n = 0;
  while (n < a.length && n < b.length && a[n] == b[n]) {
    n++;
  }
  final sp = a.substring(0, n).lastIndexOf(' ');
  final pre = sp < 0 ? 0 : sp + 1;
  final range = pre > 0
      ? '${a.substring(0, pre)}${a.substring(pre)}..${b.substring(pre)}'
      : '$a..$b';
  return DrawingStrings(language)
      .note(DwgText.elTypical, {'range': range, 'n': '${names.length}'});
}

int electricalRiserBandCount(ElectricalProject project,
    ElectricalSystemResult result, BuildingLevels? building) {
  if (building != null && building.levelCount > 0) return building.levelCount;
  final parentOf = _parentOf(project, result);
  final depth = <String, int>{};
  var maxDepth = 0;
  for (final id in result.order) {
    final par = parentOf[id];
    depth[id] = par == null ? 0 : (depth[par] ?? 0) + 1;
    maxDepth = math.max(maxDepth, depth[id]!);
  }
  return maxDepth + 1;
}

// ── Hybrid POWER one-line (C7) ───────────────────────────────────────────────

/// Node footprint + tier geometry for the power one-line.
const double _polW = 172;
const double _polH = 44;
const double _polSymR = 14; // generator / utility symbol radius
const double _polGapX = 44; // horizontal gap between siblings in a tier
const double _polTierH = 120; // vertical pitch between tiers
const double _polLaneGap = 16; // pitch of the skip-tier side lanes (Round 10)
const double _polSubStrip = 14; // the strip a node's sub-label prints in
const double _polEdgeLabelSize = 6.5;

/// An axis-aligned box (left, top, right, bottom) for the one-line label placer.
typedef _PolBox = ({double l, double t, double r, double b});

/// The label (name + optional sub) beside a SYMBOL node (utility / generator),
/// placed to the right of the glyph so all content stays inside the footprint.
void _polSymLabel(List<SldPrim> out, double x, double cy, PowerNode n,
    SldRole role, _P1Text tx,
    {required double maxW}) {
  out.add(
      SldLabel(x, cy - 3, tx.label(n.label), size: 9, bold: true, role: role));
  final sub = tx.subOf(n);
  if (sub != null && sub.isNotEmpty) {
    final lines = wrapPowerOneLineCaption(sub, 7, maxW);
    for (var k = 0; k < lines.length; k++) {
      out.add(SldLabel(x, cy + 9 + 9.0 * k, lines[k], size: 7, role: role));
    }
  }
}

/// Consultant-draft round N-2 — the E-501 sheet's text in the drawing
/// language. A node LABEL reads the calc report's own map
/// ([powerOneLineLabelText] through [ReportStrings.forDrawing]); a SUB the
/// calc report's own sub map ([powerOneLineSubText]); whatever English is
/// left (a composed caption, an edge label) has its FIXED phrases replaced
/// whole-word from the drawing string table ([_kP1Phrases], each entry's
/// English side the model's own phrase). Figures are never parsed, and an
/// English sheet prints the model verbatim.
class _P1Text {
  final DrawingStrings t;
  final ReportStrings rs;
  final List<(RegExp, String)> _phrases;
  _P1Text(this.t)
      : rs = ReportStrings.forDrawing(t.language),
        _phrases = t.language == DrawingLanguage.english
            ? const []
            : _phraseTable();

  static List<(RegExp, String)> _phraseTable() {
    final pairs = [for (final k in _kP1Phrases) kDrawingText[k]!]
      ..sort((a, b) => b.$2.length.compareTo(a.$2.length));
    return [
      for (final (id, en) in pairs)
        (RegExp('(?<![A-Za-z])${RegExp.escape(en)}(?![A-Za-z])'), id),
    ];
  }

  bool get _english => t.language == DrawingLanguage.english;

  /// [s] with every fixed phrase in the drawing language.
  String phrases(String s) {
    var out = s;
    for (final (re, id) in _phrases) {
      out = out.replaceAll(re, id);
    }
    return out;
  }

  String label(String l) =>
      _english ? l : phrases(powerOneLineLabelText(l, rs));

  String? sub(String? s) =>
      s == null || _english ? s : phrases(powerOneLineSubText(s, rs));

  /// Round N fix (2026-11-28) — node [n]'s sub in the drawing language with
  /// its project-data tail ([PowerNode.subData], a user's board name) printed
  /// verbatim: a board named `EV charge` never reads `EV pengisian`.
  String? subOf(PowerNode n) {
    final s = n.sub, data = n.subData;
    if (s == null || _english || data == null || !s.endsWith(data)) {
      return sub(s);
    }
    final head = s.substring(0, s.length - data.length);
    if (head.isEmpty) return data;
    const sep = ' · ';
    if (head.endsWith(sep)) {
      return '${sub(head.substring(0, head.length - sep.length))}$sep$data';
    }
    return '${sub(head)}$data';
  }
}

/// The fixed English phrases the power one-line model composes its labels,
/// captions and edge labels from (the table's English side), replaced
/// whole-word on an Indonesian / bilingual E-501 (and in the E-301 spine's
/// MV device line).
const List<DwgText> _kP1Phrases = [
  DwgText.p1GensetSupply,
  DwgText.p1PvSupply,
  DwgText.p1LvSection,
  DwgText.elTransformer,
  DwgText.elCapBank,
  DwgText.elApfcRecommended,
  DwgText.p1PhMvSupply,
  DwgText.p1PhMvMain,
  DwgText.p1PhMvViaTx,
  DwgText.p1PhVoltsLv,
  DwgText.p1PhDemand,
  DwgText.p1PhGensetBasis,
  DwgText.p1PhStartDip,
  DwgText.p1PhOver,
  DwgText.p1PhManualChangeover,
  DwgText.p1PhTransferSwitch,
  DwgText.p1PhMains,
  DwgText.p1PhNormal,
  DwgText.p1PhSectioned,
  DwgText.p1PhRec,
  DwgText.p1PhAcGrid,
  DwgText.p1PhCharge,
  DwgText.p1PhHvFuse,
  DwgText.p1PhMvCbRelay,
];

/// Fix round 3 (S1, 2026-11-13) — a power one-line caption broken at words
/// so no line is wider than [maxW] at [size] (real Helvetica widths): a long
/// utility caption ('MV supply 20 kV + MV main (MV CB + relay, CT 60/5 A)')
/// wraps under its symbol label instead of running into the next column's
/// symbol. A single word wider than [maxW] keeps its own line. Pure; the PDF
/// and the DXF print the same lines (one [SldSheet]).
List<String> wrapPowerOneLineCaption(String text, double size, double maxW) {
  if (helveticaTextWidth(text, size) <= maxW) return [text];
  // Two named figures (`demand ... · genset basis ...`) break at their ` · `
  // separator first, never leaving a dangling '·'.
  if (text.contains(' · ')) {
    final out = <String>[];
    var cur = '';
    for (final part in text.split(' · ')) {
      final next = cur.isEmpty ? part : '$cur · $part';
      if (cur.isNotEmpty && helveticaTextWidth(next, size) > maxW) {
        out.add(cur);
        cur = part;
      } else {
        cur = next;
      }
    }
    if (cur.isNotEmpty) out.add(cur);
    return [
      for (final l in out)
        ...(l.contains(' · ') || helveticaTextWidth(l, size) <= maxW
            ? [l]
            : wrapPowerOneLineCaption(l, size, maxW)),
    ];
  }
  final out = <String>[];
  var cur = '';
  for (final w in text.split(' ')) {
    final next = cur.isEmpty ? w : '$cur $w';
    if (cur.isNotEmpty && helveticaTextWidth(next, size) > maxW) {
      out.add(cur);
      cur = w;
    } else {
      cur = next;
    }
  }
  if (cur.isNotEmpty) out.add(cur);
  return out;
}

/// Fix round 3 (S1) — the clear width a symbol node's caption may take: from
/// the caption's start (right of the symbol) to the NEXT column's footprint,
/// less a gap.
const double _polSymCaptionX = _polSymR * 2 + 8 + 12;
const double _polSymCaptionW = _polW + _polGapX - _polSymCaptionX - 8;

/// Fix round 3 (S2) — a board node's sub-label wraps left of the node's
/// centre drop (its outgoing edge leaves the box bottom-centre).
const double _polBoxSubW = _polW / 2 - 9;

/// Fix round 3 (O3) — the transfer-switch box on a source spine's genset tie.
const double _kTsW = 24;
const double _kTsH = 14;

void _emitTransferSwitch(
    List<SldPrim> prims, double cx, double cy, String label) {
  prims.add(SldRect(cx - _kTsW / 2, cy - _kTsH / 2, _kTsW, _kTsH,
      weight: SldWeight.medium, role: SldRole.source));
  prims.add(SldLabel(cx - helveticaTextWidth(label, 7) / 2, cy + 2.5, label,
      size: 7, bold: true, role: SldRole.source));
}

/// Fix round 3 (O3) — the legend rows of a transfer switch the sheet draws.
List<SldLegendEntry> _transferLegend(
        List<SldPrim> prims, DrawingStrings t) =>
    [
      if (_printsCode(prims, 'ATS'))
        SldLegendEntry('ATS', t.note(DwgText.elLgAts)),
      if (_printsCode(prims, 'COS'))
        SldLegendEntry('COS', t.note(DwgText.elLgCos)),
    ];

/// Fix round 3 (O3) — the genset's mode line names its transfer switch and
/// the board(s) it transfers (`Standby - ATS ke PP-E`).
String _gensetModeLine(String mode,
    ({String label, List<String> boards})? transfer, DrawingStrings t) {
  if (transfer == null) return mode;
  final to = transfer.boards.isEmpty
      ? ''
      : ' ${t.note(DwgText.elTransferTo, {'boards': transfer.boards.join(', ')})}';
  return '$mode - ${transfer.label}$to';
}

/// Build the hybrid power one-line ([PowerOneLine]) as an [SldSheet] on the
/// shared drawing pipeline (C7) — the fourth electrical output, now rendered
/// identically by the PDF + DXF exporters via their prebuilt-`sheet` params
/// (replacing the old centre-to-centre wireframe grid).
///
/// Nodes are laid out top-down in longest-path TIERS from the supply roots
/// (utility / generator / PV / battery) and wired edge-to-edge with the same
/// orthogonal 3-segment feeder routing the overview uses. Source equipment
/// reuses the IEC symbol emitters — the utility a BOWTIE, a generator the
/// G-in-a-circle — and every other node (buses, inverters, PV/battery, main
/// panel) is a labelled board box. Every SUPPLY node carries `SldRole.source`;
/// only the main panel (the load side) is `normal`, so a renderer's role-colour
/// split reads the supply chain as one.
///
/// Consultant-draft round N-2 — the sheet prints in [language]: the
/// [PowerOneLine] model is NOT changed (it stays English for the app panel,
/// the calc report and the export); its fixed node labels and sub-captions
/// are localized here ([_P1Text]: the calc report's own label / sub map,
/// then the sheet's fixed phrases), and its structural matches (the coupler
/// edge, the TX feeds, `COS`) keep reading the English model.
SldSheet buildPowerOneLineSheet(PowerOneLine oneLine,
    {DrawingLanguage language = kDefaultDrawingLanguage}) {
  final t = DrawingStrings(language);
  final tx = _P1Text(t);
  // Fix round 3 (S1/S2) — the extra caption lines a box node's wrapped
  // sub-label prints below the node's sub strip (symbol captions wrap inside
  // the node's own height).
  int extraSubLines(PowerNode n) {
    final sub = tx.subOf(n);
    if (sub == null || sub.isEmpty) return 0;
    final sym = n.kind == PowerNodeKind.utility ||
        n.kind == PowerNodeKind.generator ||
        n.kind == PowerNodeKind.transformer ||
        n.kind == PowerNodeKind.capacitor;
    if (sym) return 0;
    return wrapPowerOneLineCaption(sub, 7, _polBoxSubW).length - 1;
  }

  final nodes = oneLine.nodes;
  final byId = {for (final n in nodes) n.id: n};

  // Longest-path tier from the roots (a node with no incoming edge). The model
  // is a DAG by construction; a per-node iteration cap guards any accidental
  // cycle so relaxation always terminates.
  final tier = <String, int>{for (final n in nodes) n.id: 0};
  // Round 65 r2 — a bus COUPLER edge ([kPowerCouplerLabel]) is not a feed: it
  // takes no part in the tiering and pulls both sections onto one row.
  bool isCoupler(PowerEdge e) => e.label == kPowerCouplerLabel;
  // Fix round F7 — the LV-bus capacitor bank sits BESIDE its bus (same row,
  // a horizontal tie), so the bank never adds a column to a crowded tier.
  bool isSideTie(PowerEdge e) => byId[e.to]?.kind == PowerNodeKind.capacitor;
  for (var round = 0; round < 2; round++) {
    for (var pass = 0; pass < nodes.length; pass++) {
      var changed = false;
      for (final e in oneLine.edges) {
        if (!byId.containsKey(e.from) || !byId.containsKey(e.to)) continue;
        if (isCoupler(e) || isSideTie(e)) {
          final t = math.max(tier[e.from]!, tier[e.to]!);
          if (tier[e.from] != t || tier[e.to] != t) {
            tier[e.from] = t;
            tier[e.to] = t;
            changed = true;
          }
          continue;
        }
        final want = tier[e.from]! + 1;
        if (want > tier[e.to]!) {
          tier[e.to] = want;
          changed = true;
        }
      }
      if (!changed) break;
    }
  }

  // Group node ids by tier (insertion order preserved for stable packing).
  final maxTier = tier.values.isEmpty ? 0 : tier.values.reduce(math.max);
  final byTier = <int, List<String>>{};
  for (final n in nodes) {
    (byTier[tier[n.id]!] ??= []).add(n.id);
  }

  // Place: x by index within the tier, y by tier (top-left of each footprint).
  final pos = <String, ({double x, double y})>{};
  for (var t = 0; t <= maxTier; t++) {
    final row = byTier[t] ?? const [];
    for (var i = 0; i < row.length; i++) {
      pos[row[i]] = (x: i * (_polW + _polGapX), y: t * _polTierH);
    }
  }

  final prims = <SldPrim>[];

  // Round 10 (elec-drawing-props-2) — obstacle boxes for the edge-label
  // placer: every node footprint plus the strip its sub-label prints in.
  final obstacles = <_PolBox>[
    for (final n in nodes)
      (
        l: pos[n.id]!.x,
        t: pos[n.id]!.y,
        r: pos[n.id]!.x + _polW,
        b: pos[n.id]!.y + _polH + _polSubStrip + 9.0 * extraSubLines(n),
      ),
  ];
  final placedLabels = <_PolBox>[];
  bool clear(_PolBox bx) {
    bool hit(_PolBox o) =>
        math.min(bx.r, o.r) - math.max(bx.l, o.l) > 0 &&
        math.min(bx.b, o.b) - math.max(bx.t, o.t) > 0;
    return !obstacles.any(hit) && !placedLabels.any(hit);
  }

  _PolBox labelBox(double x, double y, double w) =>
      (l: x, t: y - _polEdgeLabelSize, r: x + w, b: y + 2);

  void placeLabel(
      String text, List<(double, double)> candidates, SldRole role) {
    final w = helveticaTextWidth(text, _polEdgeLabelSize);
    var at = candidates.first;
    for (final c in candidates) {
      if (clear(labelBox(c.$1, c.$2, w))) {
        at = c;
        break;
      }
    }
    placedLabels.add(labelBox(at.$1, at.$2, w));
    prims
        .add(SldLabel(at.$1, at.$2, text, size: _polEdgeLabelSize, role: role));
  }

  // Edges first (under the node graphics). An ADJACENT-tier edge takes the
  // overview orthogonal 3-segment route — source bottom-centre down to a mid
  // line, across, then down into the target top-centre (all inside the
  // inter-tier gap, so it never crosses a box). A SKIP-tier edge (e.g. PLN ->
  // bus past the PV-inverter tier) would run that vertical straight THROUGH
  // the intermediate tier's boxes and read as a SERIES connection, so it
  // detours through its own side LANE left of every column (Round 10). The
  // role follows the TARGET: the run into the main panel (the load side) is
  // normal, everything else is a supply run.
  //
  // Round 23 (elec-drafting-2-2) — two skip-tier sources on ONE tier (PLN and
  // the genset) used to turn into their lanes on the SAME y and draw one
  // continuous line between their drops: the utility and the standby genset
  // read as solidly tied upstream of the ATS. Each source now takes the lane
  // on ITS side of the drawing (a source right of the column centre detours
  // right), and every lane on a side gets its own turn rows, so no two edges
  // ever share a collinear segment.
  var colMinX = double.infinity, colMaxX = -double.infinity;
  for (final p in pos.values) {
    colMinX = math.min(colMinX, p.x);
    colMaxX = math.max(colMaxX, p.x + _polW);
  }
  final colMid = colMinX.isFinite ? (colMinX + colMaxX) / 2 : 0.0;
  var laneL = 0, laneR = 0;
  final txLaneOf = <String, ({int k, bool right})>{};
  for (final e in oneLine.edges) {
    final a = pos[e.from];
    final z = pos[e.to];
    if (a == null || z == null) continue;
    // Round 65 r2 — a bus coupler: an OPEN tie between the two section
    // boards' facing edges at mid-height (same row by construction).
    if (isCoupler(e) && a.y == z.y) {
      final left = a.x < z.x ? a : z;
      final right = a.x < z.x ? z : a;
      _emitOpenCoupler(
          prims, left.x + _polW, right.x, left.y + _polH / 2, SldRole.source);
      continue;
    }
    if (isSideTie(e) && a.y == z.y) {
      final left = a.x < z.x ? a : z;
      final right = a.x < z.x ? z : a;
      prims.add(SldLine(
          left.x + _polW, left.y + _polH / 2, right.x, right.y + _polH / 2,
          weight: SldWeight.medium, role: SldRole.source));
      continue;
    }
    final role = byId[e.to]!.kind == PowerNodeKind.mainPanel
        ? SldRole.normal
        : SldRole.source;
    final ax = a.x + _polW / 2;
    final ay = a.y + _polH;
    final zx = z.x + _polW / 2;
    final zy = z.y;
    final modelLabel =
        (e.label != null && e.label!.isNotEmpty) ? e.label! : null;
    final label = modelLabel == null ? null : tx.phrases(modelLabel);
    final skip = tier[e.to]! - tier[e.from]! > 1;
    if (!skip) {
      final midY = (ay + zy) / 2;
      prims
        ..add(SldLine(ax, ay, ax, midY, weight: SldWeight.medium, role: role))
        ..add(SldLine(ax, midY, zx, midY, weight: SldWeight.medium, role: role))
        ..add(SldLine(zx, midY, zx, zy, weight: SldWeight.medium, role: role));
      if (label != null) {
        final w = helveticaTextWidth(label, _polEdgeLabelSize);
        placeLabel(
            label,
            [
              (math.min(ax, zx) + 4, midY - 4),
              (ax + 4, midY - 4),
              (ax - 4 - w, midY - 4),
              (zx + 4, midY - 4),
              (zx - 4 - w, midY - 4),
              for (var k = 1; k <= 3; k++) ...[
                (ax + 4, midY - 4 - 9.0 * k),
                (zx + 4, midY + 9.0 * k + 4),
              ],
            ],
            role);
      }
    } else {
      // Round 65 r2 — the section transformers' MV feeds ('TX-i' into an LV
      // section bus) all leave ONE utility: they share one lane (an MV trunk
      // teeing to each transformer) instead of nesting lanes that cross.
      final txFeed = modelLabel != null &&
          modelLabel.startsWith('TX-') &&
          byId[e.to]!.kind == PowerNodeKind.bus;
      final shared = txFeed ? txLaneOf[e.from] : null;
      final rightSide = shared?.right ?? ax > colMid;
      final k = shared?.k ?? (rightSide ? ++laneR : ++laneL);
      if (txFeed && shared == null) {
        txLaneOf[e.from] = (k: k, right: rightSide);
      }
      final laneX =
          rightSide ? colMaxX + _polLaneGap * k : colMinX - _polLaneGap * k;
      // Clear of the source's sub-label; each lane on a side turns on its own
      // rows (8 units apart), so same-side lanes never run collinear.
      final y1 = ay + _polSubStrip + 6 + 8.0 * (k - 1);
      final y2 = zy - 12 - 8.0 * (k - 1);
      prims
        ..add(SldLine(ax, ay, ax, y1, weight: SldWeight.medium, role: role))
        ..add(SldLine(ax, y1, laneX, y1, weight: SldWeight.medium, role: role))
        ..add(
            SldLine(laneX, y1, laneX, y2, weight: SldWeight.medium, role: role))
        ..add(SldLine(laneX, y2, zx, y2, weight: SldWeight.medium, role: role))
        ..add(SldLine(zx, y2, zx, zy, weight: SldWeight.medium, role: role));
      if (label != null) {
        final w = helveticaTextWidth(label, _polEdgeLabelSize);
        placeLabel(
            label,
            [
              // A shared transformer feed is named at its own drop.
              if (txFeed) (zx + 4, zy - 3),
              for (var yy = y1 + 12; yy < y2; yy += 9)
                (rightSide ? laneX + 3 : laneX - 3 - w, yy),
              (rightSide ? laneX + 3 : laneX - 3 - w, y1 - 3),
            ],
            role);
      }
    }
  }

  // Nodes: source symbols reuse the IEC emitters; every other node is a box.
  for (final n in nodes) {
    final at = pos[n.id]!;
    final role =
        n.kind == PowerNodeKind.mainPanel ? SldRole.normal : SldRole.source;
    final cx = at.x + _polW / 2;
    final cy = at.y + _polH / 2;
    switch (n.kind) {
      case PowerNodeKind.utility:
        final symX = at.x + _polSymR + 8;
        _emitBowtie(prims, symX, cy, _polSymR, role);
        _polSymLabel(prims, symX + _polSymR + 12, cy, n, role, tx,
            maxW: _polSymCaptionW);
      case PowerNodeKind.generator:
        final symX = at.x + _polSymR + 8;
        _emitGenerator(prims, symX, cy, _polSymR, role);
        _polSymLabel(prims, symX + _polSymR + 12, cy, n, role, tx,
            maxW: _polSymCaptionW);
      // Fix round F7 — the MV service transformer and the LV-bus capacitor
      // bank draw as their single-line symbols, as on E-301's spine.
      case PowerNodeKind.transformer:
        final symX = at.x + _polSymR + 8;
        _emitTransformer(prims, symX, at.y, _polH, role);
        _polSymLabel(prims, symX + _polSymR + 12, cy, n, role, tx,
            maxW: _polSymCaptionW);
      case PowerNodeKind.capacitor:
        final symX = at.x + _polSymR + 8;
        _emitCapacitor(prims, symX, cy, role);
        _polSymLabel(prims, symX + _polSymR + 12, cy, n, role, tx,
            maxW: _polSymCaptionW);
      default:
        _emitPanelBox(prims, cx, cy, _polW, _polH, tx.label(n.label), role);
        final sub = tx.subOf(n);
        if (sub != null && sub.isNotEmpty) {
          final lines = wrapPowerOneLineCaption(sub, 7, _polBoxSubW);
          for (var k = 0; k < lines.length; k++) {
            prims.add(SldLabel(at.x + 5, at.y + _polH + 11 + 9.0 * k,
                lines[k],
                size: 7, role: role));
          }
        }
    }
  }

  // ── Bounds ─────────────────────────────────────────────────────────────────
  var minX = double.infinity, minY = double.infinity;
  var maxX = -double.infinity, maxY = -double.infinity;
  for (final pr in prims) {
    switch (pr) {
      case SldRect():
        minX = math.min(minX, pr.x);
        minY = math.min(minY, pr.y);
        maxX = math.max(maxX, pr.x + pr.w);
        maxY = math.max(maxY, pr.y + pr.h);
      case SldLine():
        minX = math.min(minX, math.min(pr.x1, pr.x2));
        minY = math.min(minY, math.min(pr.y1, pr.y2));
        maxX = math.max(maxX, math.max(pr.x1, pr.x2));
        maxY = math.max(maxY, math.max(pr.y1, pr.y2));
      case SldLabel():
        minX = math.min(minX, pr.x);
        minY = math.min(minY, pr.y);
        maxY = math.max(maxY, pr.y);
      case SldCircle():
        minX = math.min(minX, pr.cx - pr.r);
        minY = math.min(minY, pr.cy - pr.r);
        maxX = math.max(maxX, pr.cx + pr.r);
        maxY = math.max(maxY, pr.cy + pr.r);
    }
  }
  if (!minX.isFinite) {
    minX = 0;
    minY = 0;
    maxX = 1;
    maxY = 1;
  }

  // Supply note lists the present sources, honestly (no invented content).
  final present = <String>[
    if (oneLine.nodeOfKind(PowerNodeKind.utility) != null)
      t.note(DwgText.p1PlnUtility),
    if (oneLine.nodeOfKind(PowerNodeKind.generator) != null)
      t.note(DwgText.p1Genset),
    if (oneLine.nodeOfKind(PowerNodeKind.pv) != null) 'PV',
    if (oneLine.nodeOfKind(PowerNodeKind.battery) != null)
      t.note(DwgText.p1Battery),
  ];
  final supplyNote = t.note(DwgText.p1SourcesPresent, {
    'sources':
        present.isEmpty ? t.note(DwgText.p1NoSources) : present.join(' / '),
  });

  return SldSheet(
    prims: prims,
    minX: minX,
    minY: minY,
    maxX: maxX,
    maxY: maxY,
    legend: [
      SldLegendEntry(
          t.note(DwgText.elCodeSource), t.note(DwgText.elLgSupplySource)),
      // Drawing backlog I-4 — a code is keyed only when the sheet prints it
      // (the transformer / capacitor bank are captioned in full since F7).
      if (_printsCode(prims, 'G'))
        SldLegendEntry('G', t.note(DwgText.elLgGenerator)),
      SldLegendEntry(t.note(DwgText.elCodeBoard), t.note(DwgText.elLgBoard)),
      if (oneLine.nodeOfKind(PowerNodeKind.transformer) != null &&
          _printsCode(prims, 'TX'))
        SldLegendEntry('TX', t.note(DwgText.elLgTx)),
      if (oneLine.nodeOfKind(PowerNodeKind.capacitor) != null &&
          _printsCode(prims, 'CAP'))
        SldLegendEntry('CAP', t.note(DwgText.elLgCapBank)),
      if (_hasOpenCoupler(prims)) _couplerLegend(t),
    ],
    supplyNote: supplyNote,
  );
}

/// Round 74 — the schedule's bus spec: `<csa>mm2`, or past the standard table
/// `<n>x(<w>x<t>) <csa>mm2` (n parallel top-rung bars).
String _busSpec(BusbarResult b) => b.parallelBars > 1
    ? '${b.parallelBars}x(${_num(b.widthMm)}x${_num(b.thicknessMm)}) '
        '${_num(b.csaMm2)}mm2'
    : '${_num(b.csaMm2)}mm2';

/// Drawing backlog I-4 — whether a label of [prims] prints [code] as a
/// whole token (so a legend never keys a code the sheet does not show).
bool _printsCode(List<SldPrim> prims, String code) {
  final re = RegExp('(?<![A-Za-z])${RegExp.escape(code)}(?![A-Za-z])');
  return prims.whereType<SldLabel>().any((l) => re.hasMatch(l.text));
}
