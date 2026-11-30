// R3 report-integrity fixes — what the ISSUED electrical documents print must
// agree with the engine's own solve and with each other:
//   reports-2  the PENGHANTAR cell states PE once (core count incl. PE, no
//              separate `+ NYA/BC` earth conductor on top);
//   reports-3  the schedule `VD!` honours the CUMULATIVE drop the engine warns on;
//   reports-5  the calc report never prints a trip-curve letter on an MCCB.
import 'package:mechx_engine/electrical/bom.dart';
import 'package:mechx_engine/electrical/catalog.dart';
import 'package:mechx_engine/electrical/compute.dart';
import 'package:mechx_engine/electrical/load_kind.dart';
import 'package:mechx_engine/electrical/model.dart';
import 'package:mechx_engine/electrical/panel_results.dart';
import 'package:mechx_engine/electrical/sources.dart';
import 'package:mechx_engine/report/electrical_calc_report.dart';
import 'package:mechx_engine/report/electrical_sld_drawing.dart';
import 'package:mechx_engine/report/equipment_schedule.dart';
import 'package:mechx_engine/report/report_strings.dart';
import 'package:mechx_engine/standards/puil.dart';
import 'package:mechx_engine/units.dart';
import 'package:test/test.dart';

/// MDP (3ph 400 V) → long 1ph feeder → LP-1 (1ph 220 V) with one lighting way.
/// The feeder is long enough to drop ~1-2 % and the lighting run ~2 %, so the
/// way is inside the 3 % lighting limit on its OWN drop but over it
/// CUMULATIVELY — exactly the case the schedule used to call fine.
/// Reference tower T3 (2026-11-13): an AUTO-sized feeder is now raised until
/// that cumulative drop is cured, so the VD! scenario fixes the feeder cable
/// by hand ([fixedFeederMm2], the 2.5 mm² trunk minimum — a floor that
/// leaves the load-sized section as it was, but marks the cable user-set).
ElectricalProject _twoLevel({
  double feederM = 60,
  double lightingM = 30,
  double? fixedFeederMm2,
  ApparentPower? transformerKva,
  double? capacitorBankKvar,
  ElectricalSources? sources,
}) =>
    ElectricalProject(
      id: 'p-vd',
      name: 'Cumulative VD',
      transformerKva: transformerKva,
      capacitorBankKvar: capacitorBankKvar,
      sources: sources,
      panels: [
        ElectricalPanel(
          id: 'MDP',
          name: 'MDP',
          circuits: [
            ElectricalCircuit(
              id: 'f-lp1',
              name: 'Feeder to LP-1',
              loadKind: LoadKind.feeder,
              feedsPanelId: 'LP1',
              length: Length(feederM),
              cableOverrideMm2: fixedFeederMm2,
            ),
            const ElectricalCircuit(
              id: 'm-1',
              name: 'Chiller',
              loadKind: LoadKind.motor,
              motorKw: 55,
              cableType: 'NYY',
              length: Length(25),
            ),
          ],
        ),
        ElectricalPanel(
          id: 'LP1',
          name: 'LP-1',
          system: ElectricalSystem.singlePhase,
          voltage: const Voltage(220),
          sourceType: PanelSource.feeder,
          fedByCircuitId: 'f-lp1',
          circuits: [
            ElectricalCircuit(
              id: 'lp1-l1',
              name: 'Lighting L.2',
              loadKind: LoadKind.lighting,
              isLighting: true,
              loadW: 1500,
              cableType: 'NYM',
              length: Length(lightingM),
            ),
          ],
        ),
      ],
    );

String _rowText(ElectricalProject project, String panelId) {
  final result = computeSystem(const PuilProfile(), project);
  final sheet = buildElectricalPanelDetail(
      project: project, result: result, panelId: panelId);
  return sheet.prims.whereType<SldLabel>().map((l) => l.text).join(' | ');
}

void main() {
  group('reports-3 — schedule VD! honours the cumulative drop', () {
    test('own drop within limit but cumulative over ⇒ VD! on the row', () {
      final project = _twoLevel(fixedFeederMm2: 2.5);
      final result = computeSystem(const PuilProfile(), project);
      final lp1 = result.panels['LP1']!;
      final way = lp1.circuits.single;
      final feeder = result.panels['MDP']!.circuits
          .firstWhere((c) => c.circuitId == 'f-lp1');

      // First principles: cumulative = upstream feeder drop + the way's own
      // drop (the root board's origin drop is 0).
      expect(way.cumulativeDropPercent,
          closeTo(feeder.voltageDrop.dropPercent + way.voltageDrop.dropPercent,
              0.011));
      // Preconditions of the scenario (computed, not assumed).
      expect(way.voltageDrop.withinLimit, isTrue,
          reason: 'own drop ${way.voltageDrop.dropPercent}% must be inside '
              'the ${way.voltageDrop.limitPercent}% limit');
      expect(way.cumulativeDropPercent,
          greaterThan(way.voltageDrop.limitPercent));
      // The engine warns on it…
      expect(
          result.warnings.any((w) =>
              w.code == 'cumulative-voltage-drop-exceeded' &&
              w.circuitId == 'lp1-l1'),
          isTrue);
      // …so the shared gate and the issued schedule must say so too.
      expect(voltageDropOverLimit(way, isFeeder: false), isTrue);
      expect(_rowText(project, 'LP1'), contains('Lighting L.2  VD!'));
    });

    test('a short feed stays clean (no VD!)', () {
      final project = _twoLevel(feederM: 5, lightingM: 5);
      final result = computeSystem(const PuilProfile(), project);
      final way = result.panels['LP1']!.circuits.single;
      expect(way.cumulativeDropPercent,
          lessThanOrEqualTo(way.voltageDrop.limitPercent));
      expect(_rowText(project, 'LP1'), isNot(contains('VD!')));
    });

    test('a feeder is judged on its own drop only', () {
      final project = _twoLevel();
      final result = computeSystem(const PuilProfile(), project);
      final feeder = result.panels['MDP']!.circuits
          .firstWhere((c) => c.circuitId == 'f-lp1');
      expect(voltageDropOverLimit(feeder, isFeeder: true),
          !feeder.voltageDrop.withinLimit);
    });

    test('the calc report Vdrop verdict uses the same gate', () {
      final project = _twoLevel(fixedFeederMm2: 2.5);
      final result = computeSystem(const PuilProfile(), project);
      final md = buildElectricalCalcReport(ElectricalCalcReportData(
        projectName: 'p',
        date: '2026-10-17',
        standardsName: 'PUIL',
        standardsRevision: '2011',
        project: project,
        result: result,
      ));
      final row = md
          .split('\n')
          .firstWhere((l) => l.startsWith('| Lighting L.2 |'));
      expect(row, contains('OVER'));
    });
  });

  test('reference tower T3 — the AUTO-sized feeder is raised for the '
      'downstream cumulative drop (no VD!)', () {
    final project = _twoLevel();
    final result = computeSystem(const PuilProfile(), project);
    final way = result.panels['LP1']!.circuits.single;
    final feeder = result.panels['MDP']!.circuits
        .firstWhere((c) => c.circuitId == 'f-lp1');
    expect(feeder.cableRaisedForDownstreamVd, isTrue);
    expect(way.cumulativeDropPercent,
        lessThanOrEqualTo(way.voltageDrop.limitPercent));
    expect(
        result.warnings
            .any((w) => w.code == 'cumulative-voltage-drop-exceeded'),
        isFalse);
  });

  group('reports-2 — PE is stated once in PENGHANTAR', () {
    test('the PE-inclusive core count carries no extra + NYA / + BC earth', () {
      final project = _twoLevel();
      final result = computeSystem(const PuilProfile(), project);
      final text = _rowText(project, 'MDP');
      expect(text, isNot(contains('+ NYA')));
      expect(text, isNot(contains('+ BC')));
      // The 3ph motor way: 3 L + PE = 4 cores (no neutral), PE INSIDE.
      final motor = result.panels['MDP']!.circuits
          .firstWhere((c) => c.circuitId == 'm-1');
      expect(motor.grounding.cores, 4);
      // Round 19 — the make-up the BOM orders: above 35 mm² the PE is the next
      // standard section ≥ S/2 (50 → 25 mm²), so `NYY 3x50+25`, never `4x50`.
      expect(motor.cable.csaMm2, 50);
      expect(motor.grounding.peCsaMm2, 25);
      expect(text, contains('NYY 3x50+25 mm2 · '));
      // BC only reaches the legend if a way actually uses a BC conductor.
      expect(text, isNot(contains('Bare copper')));
    });
  });

  group('reports-5 — no trip curve on an MCCB in the calc report', () {
    test('MCCB rows print the class only; MCB rows keep the curve', () {
      final project = _twoLevel();
      final result = computeSystem(const PuilProfile(), project);
      final motor = result.panels['MDP']!.circuits
          .firstWhere((c) => c.circuitId == 'm-1');
      final lighting = result.panels['LP1']!.circuits.single;
      expect(motor.breaker.deviceClass, BreakerClass.mccb);
      expect(lighting.breaker.deviceClass, BreakerClass.mcb);
      final md = buildElectricalCalcReport(ElectricalCalcReportData(
        projectName: 'p',
        date: '2026-10-17',
        standardsName: 'PUIL',
        standardsRevision: '2011',
        project: project,
        result: result,
      ));
      expect(md, isNot(contains('MCCB/')));
      final motorRow =
          md.split('\n').firstWhere((l) => l.startsWith('| Chiller |'));
      expect(motorRow,
          contains('${motor.breaker.ratingA.amperes.round()} A MCCB |'));
      final lightRow =
          md.split('\n').firstWhere((l) => l.startsWith('| Lighting L.2 |'));
      expect(lightRow, contains('A MCB/'));
    });
  });

  group('reports-1 — BOM cables keep their core count + the drawing family', () {
    // Three ways of the SAME family-agnostic section (each small enough to size
    // at the 2.5 mm² minimum): a 3ph `general` way (3L+N+PE = 5 cores), a 3ph
    // motor (3L+PE = 4 cores) and a 1ph pump (L+N+PE = 3 cores). Explicit NYY
    // on all three so they share ONE SKU (`NYY-2.5`).
    const project = ElectricalProject(
      id: 'p-bom',
      name: 'BOM cores',
      panels: [
        ElectricalPanel(
          id: 'MDP',
          name: 'MDP',
          circuits: [
            ElectricalCircuit(
                id: 'g',
                name: 'General power',
                loadKind: LoadKind.general,
                loadW: 3000,
                phases: 3,
                cableType: 'NYY',
                length: Length(20)),
            ElectricalCircuit(
                id: 'm',
                name: 'Domestic pump',
                loadKind: LoadKind.motor,
                motorKw: 1.5,
                phases: 3,
                cableType: 'NYY',
                length: Length(12)),
            ElectricalCircuit(
                id: 'p',
                name: 'Booster pump',
                loadKind: LoadKind.pump,
                motorKw: 1.1,
                phases: 1,
                cableType: 'NYY',
                length: Length(14)),
          ],
        ),
      ],
    );

    test('3-, 4- and 5-core runs of one SKU stay separate lines', () {
      final r = computeSystem(const PuilProfile(), project);
      final ways = {for (final c in r.panels['MDP']!.circuits) c.circuitId: c};
      // Preconditions: one section, distinct core counts (computed).
      expect(ways.values.map((c) => c.cable.csaMm2).toSet(), {2.5});
      expect(ways['g']!.grounding.cores, 5);
      expect(ways['m']!.grounding.cores, 4);
      expect(ways['p']!.grounding.cores, 3);

      final cables = buildBom(r)
          .lines
          .where((l) => l.category == PartCategory.cable)
          .toList();
      // One line per make-up, each carrying exactly ITS run length (ceil m).
      expect(cables, hasLength(3));
      for (final id in ['g', 'm', 'p']) {
        final w = ways[id]!;
        final line = cables.singleWhere(
            (l) => l.description == 'Cable ${w.grounding.cableSpec}');
        expect(line.sku, 'NYY-2.5');
        expect(line.qty, w.lengthM.ceilToDouble());
      }
      // Σ metres conserved: 20 + 12 + 14 = 46 m, no longer all "5-core".
      expect(cables.fold<double>(0, (s, l) => s + l.qty), 46);
    });

    test('an untyped way names the SAME family as the board schedule', () {
      const untyped = ElectricalProject(
        id: 'p-fam',
        name: 'Family',
        panels: [
          ElectricalPanel(id: 'MDP', name: 'MDP', circuits: [
            // 3ph general → the schedule convention says NYM.
            ElectricalCircuit(
                id: 'g',
                name: 'General power',
                loadKind: LoadKind.general,
                loadW: 3000,
                phases: 3,
                length: Length(20)),
            // 1ph feeder → the schedule convention says NYY.
            ElectricalCircuit(
                id: 'f',
                name: 'Feeder to LP-1',
                loadKind: LoadKind.feeder,
                feedsPanelId: 'LP1',
                length: Length(18)),
          ]),
          ElectricalPanel(
            id: 'LP1',
            name: 'LP-1',
            system: ElectricalSystem.singlePhase,
            voltage: Voltage(220),
            sourceType: PanelSource.feeder,
            fedByCircuitId: 'f',
            circuits: [
              ElectricalCircuit(
                  id: 'l',
                  name: 'Lighting',
                  loadKind: LoadKind.lighting,
                  isLighting: true,
                  loadW: 1500,
                  length: Length(18)),
            ],
          ),
        ],
      );
      final r = computeSystem(const PuilProfile(), untyped);
      final mdp = {for (final c in r.panels['MDP']!.circuits) c.circuitId: c};
      final circuitById = {
        for (final p in untyped.panels)
          for (final c in p.circuits) c.id: c
      };
      for (final id in ['g', 'f']) {
        expect(mdp[id]!.grounding.cableType,
            resolvedCableFamily(circuitById[id]),
            reason: 'way $id: BOM/label family must match the schedule');
      }
      expect(mdp['g']!.grounding.cableType, 'NYM');
      expect(mdp['g']!.grounding.cableSpec, startsWith('NYM '));
      expect(mdp['f']!.grounding.cableType, 'NYY');
      expect(mdp['f']!.grounding.cableSpec, startsWith('NYY '));
      // The schedule prints the same family for the same ways.
      final text = _rowText(untyped, 'MDP');
      expect(text, contains('NYM 5x${_csa(mdp['g']!.cable.csaMm2)} mm2'));
      expect(text, contains('NYY 3x${_csa(mdp['f']!.cable.csaMm2)} mm2'));
    });
  });

  group('reports-6 — ID report bodies localize the procurement/calc cells', () {
    final project = _twoLevel(
      transformerKva: const ApparentPower(630000),
      capacitorBankKvar: 100,
      sources: const ElectricalSources(
          generator: GeneratorSource(kva: ApparentPower(250000))),
    );
    final result = computeSystem(const PuilProfile(), project);
    final data = EquipmentScheduleData(
      projectName: 'p',
      date: '2026-10-17',
      electrical: result,
      electricalProject: project,
    );

    test('equipment schedule: ID cells, EN unchanged', () {
      final en = buildEquipmentScheduleMarkdown(data);
      for (final lit in [
        '3-phase distribution',
        'kW demand',
        'A incomer',
        'Distribution transformer',
        'Standby generator',
        'PF-correction bank',
      ]) {
        expect(en, contains(lit), reason: 'EN keeps $lit');
      }
      final id = buildEquipmentScheduleMarkdown(data, const ReportStrings.id());
      for (final lit in [
        'distribution',
        'kW demand',
        'A incomer',
        'Distribution transformer',
        'Standby generator',
        'PF-correction bank',
      ]) {
        expect(id, isNot(contains(lit)), reason: 'ID must not print "$lit"');
      }
      expect(id, contains('Distribusi 3 fasa'));
      expect(id, contains('Distribusi 1 fasa'));
      expect(id, contains('Transformator distribusi'));
      expect(id, contains('Genset cadangan'));
      // The same incomer rating, localized wording.
      final mdp = result.panels['MDP']!;
      expect(id,
          contains('Incoming ${mdp.incomer.breaker.ratingA.amperes.round()} A'));
      // Round N fix — 'Incoming', the E-201 word for the incomer (one term).
    });

    test('electrical calc report: ID prefixes + earthing note', () {
      ElectricalCalcReportData d() => ElectricalCalcReportData(
            projectName: 'p',
            date: '2026-10-17',
            standardsName: 'PUIL',
            standardsRevision: '2011',
            project: project,
            result: result,
          );
      final en = buildElectricalCalcReport(d());
      expect(en, contains('- Incomer:'));
      expect(en, contains('ampacity'));
      expect(en, contains('3-phase, 400 V'));
      expect(en, contains(result.earthing.note));
      final id = buildElectricalCalcReport(d(), const ReportStrings.id());
      expect(id, isNot(contains('- Incomer:')));
      expect(id, isNot(contains('ampacity')));
      expect(id, isNot(contains('3-phase')));
      expect(id, isNot(contains(result.earthing.note)));
      expect(id, contains('3 fasa, 400 V'));
      expect(id, contains('- Pemutus masuk:'));
      expect(id, contains('KHA'));
      expect(id, contains('PEN gabungan dari sumber'));
    });

    test('mechanical ID rainfall templates carry no EN fragments', () {
      const id = ReportStrings.id();
      final basis = id.format(
          RptStringKey.dbDesignRainfallValue, {'mm': 120, 'c': '0.90'});
      expect(basis, isNot(contains('runoff')));
      expect(basis, isNot(contains('mm/hr')));
      expect(id.format(RptStringKey.stormRainfallValue, {'mm': 120}),
          '**120 mm/jam**');
      // EN template is the legacy literal, byte for byte.
      expect(
          const ReportStrings.en()
              .format(RptStringKey.stormRainfallValue, {'mm': 120}),
          '**120 mm/hr**');
    });
  });
}

String _csa(double v) =>
    v == v.roundToDouble() ? v.toInt().toString() : v.toString();
