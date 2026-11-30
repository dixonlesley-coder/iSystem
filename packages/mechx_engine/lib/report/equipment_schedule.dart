/// Equipment-schedule report generator — renders a first-class MEP equipment
/// SCHEDULE (the tabular take-off an engineer hands to procurement) as Markdown.
///
/// A schedule row is one line of equipment: a tag, the service it serves, its
/// governing duty (flow/head, airflow/static, or demand), a model/spec
/// placeholder the engineer fills from a datasheet, and a quantity. The engine
/// only TABULATES already-solved results — it adds no sizing physics: the duty
/// figures come straight from the live pump/fan duties, the room-air AHU/FCU/AC
/// selections, and the electrical panel results.
///
/// Pure: takes already-computed typed results in [EquipmentScheduleData] and
/// returns a string. Zero Flutter imports — the app gathers provider values into
/// the data struct and handles file IO.
///
/// The model/spec column is intentionally a placeholder ("—" by default, or a
/// caller-supplied override): iSystem sizes duties, it does not pick a
/// manufacturer's catalogue model. There is therefore no standards value here to
/// flag // VERIFY — a tag and a quantity are bookkeeping, not engineering claims.
library;

import '../electrical/advanced_study.dart'
    show gensetAdsFloorFor, gensetStartFloorFor, serviceTransformer;
import '../electrical/genset_backup.dart'
    show
        effectiveGeneratorBackupFraction,
        gensetBackupDemandVa,
        gensetBackupDemandW;
import '../electrical/model.dart' show ElectricalProject, ElectricalSystem;
import '../electrical/panel_results.dart';
import '../electrical/power_factor.dart'
    show PowerFactorResult, capacitorBanksToProcure, powerFactorCorrection;
import '../electrical/power_oneline.dart'
    show distributedSourceInverters, sizeDistributedSources;
import '../electrical/sources.dart'
    show BatteryChemistryInfo, GeneratorMode, sizeGenerator;
import '../sizing/fan.dart';
import '../sizing/pump.dart';
import '../units.dart' show ApparentPower, Power;
import 'drawing_strings.dart' show DrawingLanguage;
import 'number_format.dart' show formatPumpHead, formatTankCapacity;
import 'report_blocks.dart';
import 'report_strings.dart';

/// The category a schedule row belongs to — drives the section grouping. The
/// source apparatus (transformer / standby generator / capacitor bank) sit AFTER
/// the panel section so an existing (apparatus-free) schedule is byte-identical.
enum EquipmentCategory {
  pump,
  fan,
  airHandling,
  tank,

  /// Backlog G-2 — electric storage water heaters (after the tanks; a
  /// schedule with none is byte-identical).
  waterHeater,
  panel,
  transformer,
  generator,
  capacitorBank,

  /// Round 44 — battery bank, PV array and their inverter(s).
  distributedSource,
}

extension EquipmentCategoryInfo on EquipmentCategory {
  /// The schedule-section heading for this category (English). Round N-5
  /// — the ONE localized heading table ([_categoryHeading]).
  String get heading => _categoryHeading(this, const ReportStrings.en());
}

/// One row of the equipment schedule.
class EquipmentScheduleRow {
  /// The equipment tag (e.g. "P-01", "F-02", "MDP"). Never null in a row — the
  /// builders synthesise a sequential tag ("P-01", "F-01"…) when the source
  /// result carries none.
  final String tag;

  /// The service / role the equipment serves (e.g. "Domestic water supply",
  /// "Exhaust air", "Main distribution").
  final String service;

  /// The governing duty, human-readable (e.g. "20.0 L/s @ 30.0 m",
  /// "150 L/s @ 50 Pa", "12.5 kW demand").
  final String duty;

  /// Selected/recommended size, human-readable (e.g. "4.0 kW motor",
  /// "63 A incomer"). Empty when not applicable.
  final String size;

  /// Model / specification — a placeholder the engineer fills from a datasheet.
  /// "—" unless the caller supplied an override.
  final String modelSpec;

  /// Quantity of this item.
  final int qty;

  final EquipmentCategory category;

  const EquipmentScheduleRow({
    required this.tag,
    required this.service,
    required this.duty,
    required this.size,
    required this.modelSpec,
    required this.qty,
    required this.category,
  });
}

/// One pump duty to schedule, with its labelling context.
class PumpScheduleItem {
  final PumpDuty duty;

  /// Equipment tag override (e.g. "P-01"). Null ⇒ a sequential tag is assigned.
  final String? tag;

  /// Service the pump serves (e.g. "Domestic water supply", "Fire pump").
  final String service;

  /// Model/spec datasheet placeholder override. Null ⇒ "—".
  final String? modelSpec;

  final int qty;

  const PumpScheduleItem({
    required this.duty,
    required this.service,
    this.tag,
    this.modelSpec,
    this.qty = 1,
  });
}

/// One fan duty to schedule (covers both ventilation fans and AHU/FCU/AC supply
/// fans — [airHandling] flags the latter so it lands in the air-handling
/// section). Its labelling context mirrors [PumpScheduleItem].
class FanScheduleItem {
  final FanDuty duty;

  /// Equipment tag override (e.g. "F-01", "AHU-1"). Null ⇒ a sequential tag.
  final String? tag;

  /// Service the fan serves (e.g. "Exhaust air", "Office AHU").
  final String service;

  final String? modelSpec;

  final int qty;

  /// When true this duty is an AHU / FCU / packaged-AC air mover and is grouped
  /// under "Air-handling" rather than "Fans".
  final bool airHandling;

  /// Backlog F-3 — the duty is a room-air ESTIMATE (`sizeRoomAir`: an assumed
  /// 15 m run), not a drawn-duct solve: [FanDutyBasis.estimateNoDucts] when
  /// no drawn system serves the room, [FanDutyBasis.estimateRoomOnly] when
  /// ducts from a unit outside the room serve it. The duty cell says so.
  /// Null (default) ⇒ a solved duty, byte-identical.
  final FanDutyBasis? estimate;

  const FanScheduleItem({
    required this.duty,
    required this.service,
    this.tag,
    this.modelSpec,
    this.qty = 1,
    this.airHandling = false,
    this.estimate,
  });
}

/// Backlog F-3 — which room-air ESTIMATE a scheduled fan duty is (see
/// [FanScheduleItem.estimate]).
enum FanDutyBasis {
  /// No drawn duct system serves the room: the 15 m assumed-run estimate is
  /// the only statement of its air handling.
  estimateNoDucts,

  /// Drawn ducts reach the room from a unit outside it; the room's own unit
  /// is still costed on the room estimate.
  estimateRoomOnly,
}

/// One placed AC unit (cassette / split-wall / ducted) to schedule — the same
/// per-unit cooling share and electrical input the MEP→electrical feed sizes
/// its panel way on, so every scheduled unit has exactly one electrical way
/// (audit r8 coupling-6). Lands in the air-handling section.
class AcScheduleItem {
  final String tag;

  /// Service / room the unit serves (e.g. "Room 1").
  final String service;

  /// The unit's share of the room cooling load (BTU/h).
  final double coolingBtuPerHr;

  /// Selected nominal capacity (PK).
  final double pk;

  /// Electrical input (W) — cooling ÷ COP, the panel way's load.
  final double inputW;

  final String? modelSpec;
  final int qty;

  const AcScheduleItem({
    required this.tag,
    required this.service,
    required this.coolingBtuPerHr,
    required this.pk,
    required this.inputW,
    this.modelSpec,
    this.qty = 1,
  });
}

/// Round 25 — one drawn storage tank (roof / ground) to schedule. The BOM
/// leaves plant out because it is scheduled EQUIPMENT, so a drawn, tagged tank
/// must reach the schedule (it used to reach no procurement surface at all).
/// The capacity is the node's own [NetNode.tankCapacityLitres] — never
/// fabricated (null ⇒ the row says 'capacity not set').
class TankScheduleItem {
  final String tag;

  /// True for a roof tank, false for a ground tank.
  final bool roof;

  /// Effective capacity (litres); null ⇒ not set on the drawn node.
  final double? capacityLitres;

  final String? modelSpec;
  final int qty;

  /// Backlog Z-4 — a fire ZONE BREAK tank (the zone chain's fill tank):
  /// scheduled as 'Fire break tank', whatever its drawn tank typing.
  final bool fireBreak;

  /// Backlog T-2 — the capacity is the app's auto capacity (W-5): the duty
  /// cell prints '(auto)' and one note explains it.
  final bool auto;

  const TankScheduleItem({
    required this.tag,
    required this.roof,
    this.capacityLitres,
    this.modelSpec,
    this.qty = 1,
    this.fireBreak = false,
    this.auto = false,
  });
}

/// Backlog G-2 (2026-11-13) — one placed water heater to schedule: its
/// sized duty (`sizeWaterHeater`, the SAME design the panel way and the
/// calc report read).
class WaterHeaterScheduleItem {
  final String tag;

  /// Hot-water fixtures it serves (rated in the fixture-demand table).
  final int fixtureCount;

  /// Required recovery (probable maximum demand, L/h at 60 °C).
  final double recoveryLph;

  /// Required storage (L) and the selected standard tank (L).
  final double storageRequiredL;
  final double tankL;

  /// The selected heating element (kW) and its supply phases.
  final double elementKw;
  final int phases;

  final String? modelSpec;
  final int qty;

  const WaterHeaterScheduleItem({
    required this.tag,
    required this.fixtureCount,
    required this.recoveryLph,
    required this.storageRequiredL,
    required this.tankL,
    required this.elementKw,
    required this.phases,
    this.modelSpec,
    this.qty = 1,
  });
}

/// All inputs the equipment schedule tabulates. Empty lists ⇒ the section is
/// skipped; an all-empty data set yields an "(no equipment scheduled)" note.
class EquipmentScheduleData {
  final String projectName;
  final String date;

  final List<PumpScheduleItem> pumps;
  final List<FanScheduleItem> fans;

  /// Placed AC units (air-handling section, after the fan-duty rows). Empty ⇒
  /// byte-identical.
  final List<AcScheduleItem> acUnits;

  /// Round 25 — drawn storage tanks (tanks section). Empty ⇒ byte-identical.
  final List<TankScheduleItem> tanks;

  /// Backlog G-2 — placed water heaters. Empty ⇒ byte-identical.
  final List<WaterHeaterScheduleItem> waterHeaters;

  /// Solved electrical system whose panels become one schedule row each. Null ⇒
  /// the panel section is skipped.
  final ElectricalSystemResult? electrical;

  /// The electrical project the source apparatus (transformer / standby genset /
  /// PF-correction bank) is read from (N22): a transformer row from
  /// [ElectricalProject.transformerKva], a genset row from
  /// `sources.generator` (kVA snapped up the standard ladder against the
  /// backup fraction × the diversified demand — the SAME derivation the building
  /// single-line source spine draws), and a capacitor row from
  /// `capacitorBankKvar`. Null (or an apparatus the project doesn't carry) ⇒ no
  /// such row — the highest-value long-lead apparatus is never fabricated, but
  /// no longer omitted from the tender schedule when the model does carry it.
  final ElectricalProject? electricalProject;

  /// N23 (residual) — engineer-entered "Model / spec" datasheet strings for the
  /// PANEL + source-apparatus rows (which, unlike pumps/fans, carry no per-item
  /// override), keyed by the row's STABLE tag: a panel's `tag`/`name`, and the
  /// fixed apparatus tags `TX-01` / `G-01` / `CB-01`. A missing/empty entry ⇒
  /// the engine's `'—'` placeholder (byte-identical to before). Never used for
  /// pump/fan rows (those keep their per-item [PumpScheduleItem.modelSpec]).
  final Map<String, String> modelSpecs;

  /// Round 41 — the advanced study's power-factor result, so the schedule
  /// lists the RECOMMENDED APFC bank the BOM buys ([capacitorBanksToProcure]).
  /// Null ⇒ re-derived from [electrical] + [electricalProject] (the same
  /// `powerFactorCorrection`, without the harmonic-rich detuning flag).
  final PowerFactorResult? powerFactor;

  const EquipmentScheduleData({
    required this.projectName,
    required this.date,
    this.pumps = const [],
    this.fans = const [],
    this.acUnits = const [],
    this.tanks = const [],
    this.waterHeaters = const [],
    this.electrical,
    this.electricalProject,
    this.modelSpecs = const {},
    this.powerFactor,
  });
}

String _fmt(double v, {int dp = 1}) => v.toStringAsFixed(dp);

/// Round 17 (report-recompute-2-schedule-flow-1dp) — a pump FLOW / HEAD cell:
/// 1 dp at or above 1 (unchanged), 2 dp below it, so a 0.0709 L/s HW
/// circulator no longer prints '0.1 L/s' (+41 %) nor a 0.036 L/s loop
/// '0.0 L/s' — the calc report prints these at 2 dp too.
String _fmtSmall(double v) => _fmt(v, dp: v.abs() < 1 ? 2 : 1);

/// Sequential tag like "P-01", "F-02" — used when a source result carries none.
String _seqTag(String prefix, int oneBasedIndex) =>
    '$prefix-${oneBasedIndex.toString().padLeft(2, '0')}';

/// The localized system label (`3-phase` / `3 fasa`) for a schedule cell.
String _systemLabel(ElectricalSystem s, ReportStrings strings) =>
    s == ElectricalSystem.threePhase
        ? strings(RptStringKey.sysThreePhase)
        : strings(RptStringKey.sysSinglePhase);

/// Build the ordered list of schedule rows from [data]. Pure — the same list
/// backs both the Markdown renderer and any future PDF/CSV emitter. The cell
/// literals resolve through [strings] (default EN ⇒ byte-identical CSV/MD).
List<EquipmentScheduleRow> buildEquipmentScheduleRows(
  EquipmentScheduleData data, [
  ReportStrings strings = const ReportStrings.en(),
]) {
  final rows = <EquipmentScheduleRow>[];

  // N23 (residual): the engineer-entered model/spec for a PANEL / apparatus row
  // by its stable tag, else the engine's '—' placeholder. Whitespace-only ⇒ '—'.
  String specFor(String tag) {
    final v = data.modelSpecs[tag];
    return (v != null && v.trim().isNotEmpty) ? v.trim() : '—';
  }

  // ── Pumps ────────────────────────────────────────────────────────────────
  for (var i = 0; i < data.pumps.length; i++) {
    final item = data.pumps[i];
    final d = item.duty;
    rows.add(EquipmentScheduleRow(
      tag: item.tag ?? _seqTag('P', i + 1),
      service: item.service,
      duty: '${_fmtSmall(d.flow.inLitersPerSecond)} L/s @ '
          '${formatPumpHead(d.head.meters)} m',
      size: strings.format(RptStringKey.esMotorSize,
          {'kw': _fmt(d.selectedMotor.inKiloWatts, dp: 2)}),
      modelSpec: item.modelSpec ?? '—',
      qty: item.qty,
      category: EquipmentCategory.pump,
    ));
  }

  // ── Fans + AHU/FCU/AC ──────────────────────────────────────────────────────
  // Separate sequential counters so fans read F-01.. and air-handling AHU-01..
  var fanSeq = 0;
  var ahuSeq = 0;
  for (final item in data.fans) {
    final d = item.duty;
    final isAhu = item.airHandling;
    final tag =
        item.tag ?? (isAhu ? _seqTag('AHU', ++ahuSeq) : _seqTag('F', ++fanSeq));
    rows.add(EquipmentScheduleRow(
      tag: tag,
      service: item.service,
      duty: '${_fmt(d.airflow.inLitersPerSecond, dp: 0)} L/s @ '
          '${_fmt(d.totalStaticPressure.pascals, dp: 0)} Pa'
          '${switch (item.estimate) {
        null => '',
        FanDutyBasis.estimateNoDucts =>
          ' · ${strings(RptStringKey.esRoomEstimateNoDucts)}',
        FanDutyBasis.estimateRoomOnly =>
          ' · ${strings(RptStringKey.esRoomEstimateRoomOnly)}',
      }}',
      size: strings.format(RptStringKey.esMotorSize,
          {'kw': _fmt(d.selectedMotor.inKiloWatts, dp: 2)}),
      modelSpec: item.modelSpec ?? '—',
      qty: item.qty,
      category: isAhu ? EquipmentCategory.airHandling : EquipmentCategory.fan,
    ));
  }

  // ── Placed AC units (air-handling) ─────────────────────────────────────────
  for (final ac in data.acUnits) {
    rows.add(EquipmentScheduleRow(
      tag: ac.tag,
      service: ac.service,
      duty: strings.format(RptStringKey.esAcDuty, {
        'btu': _fmt(ac.coolingBtuPerHr, dp: 0),
        'pk': _fmt(ac.pk, dp: 1),
      }),
      size: strings.format(
          RptStringKey.esAcSize, {'kw': _fmt(ac.inputW / 1000.0, dp: 2)}),
      modelSpec: ac.modelSpec ?? '—',
      qty: ac.qty,
      category: EquipmentCategory.airHandling,
    ));
  }

  // ── Storage tanks (Round 25) ─────────────────────────────────────────────
  for (final t in data.tanks) {
    final cap = t.capacityLitres;
    rows.add(EquipmentScheduleRow(
      tag: t.tag,
      service: strings(t.fireBreak
          ? RptStringKey.esFireBreakTankService
          : t.roof
              ? RptStringKey.esRoofTankService
              : RptStringKey.esGroundTankService),
      // ASCII 'm3' (WinAnsi PDF + Roboto-safe).
      duty: cap != null && cap > 0
          ? '${formatTankCapacity(cap)}${t.auto ? ' (auto)' : ''}'
          : strings(RptStringKey.esTankCapacityUnset),
      size: '',
      modelSpec: t.modelSpec ?? specFor(t.tag),
      qty: t.qty,
      category: EquipmentCategory.tank,
    ));
  }

  // ── Water heaters (backlog G-2) ──────────────────────────────────────────
  for (final h in data.waterHeaters) {
    rows.add(EquipmentScheduleRow(
      tag: h.tag,
      service: strings.format(
          RptStringKey.esWaterHeaterService, {'fixtures': '${h.fixtureCount}'}),
      duty: strings.format(RptStringKey.esWaterHeaterDuty, {
        'recovery': _fmt(h.recoveryLph, dp: 1),
        'storage': _fmt(h.storageRequiredL, dp: 1),
      }),
      size: strings.format(RptStringKey.esWaterHeaterSize, {
        'tank': _fmt(h.tankL, dp: 0),
        'kw': _fmt(h.elementKw, dp: 1),
        'phases': strings(h.phases == 3
            ? RptStringKey.sysThreePhase
            : RptStringKey.sysSinglePhase),
      }),
      modelSpec: h.modelSpec ?? specFor(h.tag),
      qty: h.qty,
      category: EquipmentCategory.waterHeater,
    ));
  }

  // ── Electrical panels ──────────────────────────────────────────────────────
  final e = data.electrical;
  if (e != null) {
    for (final id in e.order) {
      final p = e.panels[id];
      if (p == null) continue;
      final tag = (p.tag != null && p.tag!.isNotEmpty) ? p.tag! : p.name;
      rows.add(EquipmentScheduleRow(
        tag: tag,
        service: strings.format(RptStringKey.esPanelService,
            {'system': _systemLabel(p.system, strings)}),
        duty: strings.format(
            RptStringKey.esPanelDuty, {'kw': _fmt(p.demandW / 1000.0, dp: 1)}),
        // Round 24 — a saturated incomer says so on the procurement schedule.
        size: strings.format(RptStringKey.esPanelSize,
                {'a': _fmt(p.incomer.breaker.ratingA.amperes, dp: 0)}) +
            incomerOverRangeSuffix(p.incomer),
        modelSpec: specFor(tag),
        qty: 1,
        category: EquipmentCategory.panel,
      ));
    }
  }

  // ── Source apparatus (transformer / standby genset / PF bank) ──────────────
  // The longest-lead, highest-value apparatus, tabulated from the project (no
  // new physics — the genset kVA is a ladder SELECTION mirroring the source
  // spine). Each is emitted only when the model actually carries it.
  final ep = data.electricalProject;
  if (ep != null) {
    // Round 16 — the SAME [serviceTransformer] the study + the spine use: the
    // declared rating, else an undeclared dual-tx service's study pick.
    final tx = serviceTransformer(ep, data.electrical);
    if (tx != null) {
      rows.add(EquipmentScheduleRow(
        tag: 'TX-01',
        service: strings(RptStringKey.esTransformerService),
        duty: '${_fmt(tx.kva, dp: 0)} kVA',
        size: '',
        modelSpec: specFor('TX-01'),
        qty: tx.units,
        category: EquipmentCategory.transformer,
      ));
    }

    final gen = ep.sources?.generator;
    if (gen != null) {
      // Forced nameplate wins; else snap the backup demand up the genset ladder
      // (backupFraction × diversified demand), exactly as the source spine does.
      // No result / no demand and no forced kVA ⇒ can't size ⇒ no row.
      final demandVa = data.electrical?.supply.demandVa;
      // Past the top rung the requirement is n PARALLELED sets of the largest
      // genset (audit r8-5) — the row carries the per-set kVA with qty = n,
      // never one set silently below the requirement.
      // Round 12 — sized by the SAME `sizeGenerator` the report's power
      // one-line uses, so a PRIME-mode set carries its 1.25× uplift here too.
      final sel = gen.kva != null
          ? (unitKva: gen.kva!, units: gen.units)
          : (demandVa != null && demandVa.inKilovoltAmperes > 0
              ? (() {
                  // Round 13 — max(fraction × demand, essential demand).
                  final r = sizeGenerator(
                      data.electrical != null
                          ? gensetBackupDemandVa(ep, data.electrical!)
                          : ApparentPower(demandVa.voltAmperes *
                              effectiveGeneratorBackupFraction(ep)),
                      mode: gen.mode,
                      // Round 16 — the set's kW limit (0.8 × kVA).
                      backupPower: data.electrical != null
                          ? gensetBackupDemandW(ep, data.electrical!)
                          : null,
                      // Round 70 — the set that starts its largest motor.
                      minKvaForStart: data.electrical != null
                          ? gensetStartFloorFor(ep, data.electrical!)
                          : null,
                      // Backlog B-3 — the disconnection floor.
                      minKvaForAds: data.electrical != null
                          ? gensetAdsFloorFor(data.electrical!)
                          : null);
                  return (unitKva: r.ratingKva, units: r.units);
                })()
              : null);
      final genKva = sel?.unitKva;
      if (sel != null && genKva != null && genKva.inKilovoltAmperes > 0) {
        rows.add(EquipmentScheduleRow(
          tag: 'G-01',
          // Round 47 — a PRIME set is scheduled as a prime generator: prime
          // and standby are different nameplate ratings of one set, and the
          // kVA here already carries the prime uplift.
          service: strings(gen.mode == GeneratorMode.prime
              ? RptStringKey.esGeneratorPrimeService
              : RptStringKey.esGeneratorService),
          duty: '${_fmt(genKva.inKilovoltAmperes, dp: 0)} kVA',
          size: '',
          modelSpec: specFor('G-01'),
          qty: sel.units,
          category: EquipmentCategory.generator,
        ));
      }
    }

    // Round 39 (elec-reports-parity-3) — one CB-nn row per INSTALLED bank
    // ([installedCapacitorBanks]: the capacitor ways per board, else the
    // declared LV-bus bank) — the same kvar the BOM buys and the PF study
    // credits. Round 41 (elec-report-bom-2-apfc-bank-bought-not-scheduled) —
    // plus the PF study's RECOMMENDED APFC bank, labelled as recommended, from
    // the ONE [capacitorBanksToProcure] list the BOM and the spines read.
    final pf = data.powerFactor ??
        (data.electrical != null
            ? powerFactorCorrection(data.electrical!, ep)
            : null);
    final banks = capacitorBanksToProcure(ep, pf);
    final boardName = {for (final p in ep.panels) p.id: p.name};
    for (var i = 0; i < banks.length; i++) {
      final b = banks[i];
      final tag = 'CB-${(i + 1).toString().padLeft(2, '0')}';
      final kv = b.kvar;
      final kvText = '${_fmt(kv, dp: kv == kv.roundToDouble() ? 0 : 1)} kvar';
      rows.add(EquipmentScheduleRow(
        tag: tag,
        service: strings(b.recommended
            ? RptStringKey.esCapBankRecommendedService
            : RptStringKey.esCapBankService),
        duty: b.recommended
            ? strings.format(RptStringKey.esCapBankApfcDuty, {
                'kvar': kvText,
                'steps': b.steps,
                'detuned':
                    b.detuned ? strings(RptStringKey.esCapBankDetuned) : '',
              })
            : kvText,
        size: b.panelId == null ? '' : (boardName[b.panelId] ?? b.panelId!),
        modelSpec: specFor(tag),
        qty: b.units,
        category: EquipmentCategory.capacitorBank,
      ));
    }

    // Round 44 — BAT-01 / PV-01 / INV-01 from the ONE distributed-source
    // sizing the power one-line draws and the BOM buys.
    final src = ep.sources;
    final sys = data.electrical;
    if (src != null &&
        sys != null &&
        (src.solar != null || src.battery != null)) {
      final ds = sizeDistributedSources(src,
          demand: sys.supply.demandVa, demandPower: Power(sys.supply.demandW));
      final b = ds.battery;
      if (b != null && b.installedKwh.inKilowattHours > 0) {
        rows.add(EquipmentScheduleRow(
          tag: 'BAT-01',
          service: strings(RptStringKey.esBatteryService),
          duty: '${_fmt(b.installedKwh.inKilowattHours, dp: 1)} kWh '
              '${b.chemistry.label}',
          size: '${b.moduleCount} x '
              '${_fmt(b.moduleKwh.inKilowattHours, dp: 2)} kWh',
          modelSpec: specFor('BAT-01'),
          qty: 1,
          category: EquipmentCategory.distributedSource,
        ));
      }
      final s = ds.solar;
      if (s != null && s.panelCount > 0) {
        rows.add(EquipmentScheduleRow(
          tag: 'PV-01',
          service: strings(RptStringKey.esPvService),
          duty: '${_fmt(s.arrayKwp.inKiloWatts, dp: 1)} kWp',
          size: '${s.panelCount} x ${s.panelWp} Wp',
          modelSpec: specFor('PV-01'),
          qty: 1,
          category: EquipmentCategory.distributedSource,
        ));
      }
      final invs = distributedSourceInverters(ds);
      for (var i = 0; i < invs.length; i++) {
        final inv = invs[i];
        final tag = 'INV-${(i + 1).toString().padLeft(2, '0')}';
        rows.add(EquipmentScheduleRow(
          tag: tag,
          service: '${strings(RptStringKey.esInverterService)} '
              '(${inv.kind})',
          duty: '${_fmt(inv.unitKw.inKiloWatts, dp: 0)} kW',
          size: '',
          modelSpec: specFor(tag),
          qty: inv.units,
          category: EquipmentCategory.distributedSource,
        ));
      }
    }
  }

  return rows;
}

/// Build the equipment schedule as the neutral block list — the one content
/// model behind the Markdown render ([buildEquipmentScheduleMarkdown]) and the
/// PDF typesetter.
/// The localized schedule-section heading for [cat] (the [EquipmentCategoryInfo]
/// extension getter stays the EN default for callers that don't localize).
String _categoryHeading(EquipmentCategory cat, ReportStrings strings) =>
    strings(_categoryHeadingKey(cat));

/// The report-string key of [cat]'s section heading.
RptStringKey _categoryHeadingKey(EquipmentCategory cat) => switch (cat) {
      EquipmentCategory.pump => RptStringKey.catPumps,
      EquipmentCategory.fan => RptStringKey.catFans,
      EquipmentCategory.airHandling => RptStringKey.catAirHandling,
      EquipmentCategory.tank => RptStringKey.catTanks,
      EquipmentCategory.waterHeater => RptStringKey.catWaterHeaters,
      EquipmentCategory.panel => RptStringKey.catPanels,
      EquipmentCategory.transformer => RptStringKey.catTransformer,
      EquipmentCategory.generator => RptStringKey.catGenerator,
      EquipmentCategory.capacitorBank => RptStringKey.catCapacitorBank,
      EquipmentCategory.distributedSource => RptStringKey.catDistributedSource,
    };

/// Round N-5 — [drawingLanguage] set (the issued M-601): the H1 / H2
/// section headings follow the drawing language
/// ([ReportStrings.drawingHeading]: `ID / EN` on bilingual); column headers
/// and cells stay in [strings] (pass `ReportStrings.forDrawing`). Null (the
/// MD / report path) ⇒ unchanged.
List<RptBlock> buildEquipmentScheduleBlocks(EquipmentScheduleData data,
    [ReportStrings strings = const ReportStrings.en(),
    DrawingLanguage? drawingLanguage]) {
  final rows = buildEquipmentScheduleRows(data, strings);
  String heading(RptStringKey k) => drawingLanguage == null
      ? strings(k)
      : ReportStrings.drawingHeading(k, drawingLanguage);
  final blocks = <RptBlock>[
    RptHeading(1, heading(RptStringKey.headingEquipmentSchedule)),
    // The project/date pair uses a Markdown two-space hard break between the
    // lines — a stubborn legacy construct, kept verbatim via RptMarkdown.
    RptMarkdown(strings.format(RptStringKey.esProjectDate,
        {'name': data.projectName, 'date': data.date})),
  ];

  if (rows.isEmpty) {
    blocks.add(RptNote(strings(RptStringKey.esNoEquipment)));
    return blocks;
  }

  // Drawing backlog C-5 (iii) — a tank with no capacity prints a dash in
  // its duty cell, keyed '(*)' to ONE footnote; the notes print under the
  // project line, so the issued sheet never ends on a page holding only
  // the tail of a footnote (shophouse M-601 p3). The row model (CSV) keeps
  // the words.
  final unset = strings(RptStringKey.esTankCapacityUnset);
  final anyUnset = rows.any(
      (r) => r.category == EquipmentCategory.tank && r.duty == unset);
  blocks.add(RptNote(strings(RptStringKey.esClosingNote)));
  if (anyUnset) {
    blocks.add(RptNote(strings(RptStringKey.esTankCapacityUnsetNote)));
  }
  // Backlog T-2 — one note explaining an auto-sized capacity.
  if (rows.any((r) =>
      r.category == EquipmentCategory.tank && r.duty.endsWith(' (auto)'))) {
    blocks.add(RptNote(strings(RptStringKey.esTankCapacityAutoNote)));
  }

  // One section per non-empty category, in enum order.
  for (final cat in EquipmentCategory.values) {
    final inCat = [
      for (final r in rows)
        if (r.category == cat) r
    ];
    if (inCat.isEmpty) continue;
    blocks
      ..add(RptHeading(
          2,
          drawingLanguage == null
              ? _categoryHeading(cat, strings)
              : ReportStrings.drawingHeading(
                  _categoryHeadingKey(cat), drawingLanguage)))
      ..add(RptTable(
        [
          strings(RptStringKey.tblTag),
          strings(RptStringKey.tblService),
          strings(RptStringKey.tblDuty),
          strings(RptStringKey.tblSize),
          strings(RptStringKey.tblModelSpec),
          strings(RptStringKey.tblQty),
        ],
        [
          for (final r in inCat)
            [
              r.tag,
              r.service,
              r.category == EquipmentCategory.tank && r.duty == unset
                  ? '- (*)'
                  : r.duty,
              r.size,
              r.modelSpec,
              '${r.qty}',
            ],
        ],
        mdSeparator: '| --- | --- | --- | --- | --- | --- |',
      ));
  }

  return blocks;
}

/// Render the full equipment schedule as Markdown.
String buildEquipmentScheduleMarkdown(EquipmentScheduleData data,
        [ReportStrings strings = const ReportStrings.en()]) =>
    renderRptMarkdown(buildEquipmentScheduleBlocks(data, strings));

/// Escape a value for a CSV cell: wrap in quotes and double any embedded
/// quotes when it contains a comma, quote or newline (mirrors
/// `electrical/commercial_export.dart`).
String _csv(String v) {
  if (v.contains(',') || v.contains('"') || v.contains('\n')) {
    return '"${v.replaceAll('"', '""')}"';
  }
  return v;
}

/// Render [rows] (from [buildEquipmentScheduleRows]) as CSV — the spreadsheet
/// deliverable the row model was designed for. One header line, then one line
/// per row: `tag,category,service,duty,size,model_spec,qty`.
String equipmentScheduleToCsv(List<EquipmentScheduleRow> rows) {
  final b = StringBuffer('tag,category,service,duty,size,model_spec,qty\n');
  for (final r in rows) {
    b
      ..write(_csv(r.tag))
      ..write(',')
      ..write(_csv(r.category.name))
      ..write(',')
      ..write(_csv(r.service))
      ..write(',')
      ..write(_csv(r.duty))
      ..write(',')
      ..write(_csv(r.size))
      ..write(',')
      ..write(_csv(r.modelSpec))
      ..write(',')
      ..write(r.qty)
      ..write('\n');
  }
  return b.toString();
}
