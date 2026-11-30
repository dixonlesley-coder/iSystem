// Consultant-draft round N — remaining language gaps and sheet composition.
//
// N-1: the table mechanics. Every [DwgText] key has an (Indonesian,
// English) pair, both sides non-empty and carrying the SAME `{placeholder}`
// set, whichever part file holds it; the untranslated tokens are words a
// sheet prints the same in every language, so none of them is a table side.
//
// N-2: the electrical single-line family (E-201 / E-601 board schedule, the
// E-301 / E-401 source spine, overview and riser, E-501) prints in the
// drawing language: no residual word of the other language, the same
// primitives and labels in every language (only the words differ), the same
// legend rows, the same page counts, and the power one-line MODEL untouched.
//
// N-3: the mechanical riser (M-201..M-205 schematics, the classic overview)
// prints its captions, node / fixture words and glossary meanings in the
// drawing language; the riser function words stay tokens; page counts and
// the printed legibility do not depend on the language; the pump-set
// captions name movers and tanks as M-601 does.
//
// N-4: the plan's centreline drop word, the typical detail name, the
// overlap / legibility stamps, the sheet counter (one spelling for the PDF
// and the three DXF title blocks) and the electrical layout's riser verbs
// and placement list follow the drawing language.
//
// N-4b: a bilingual title block prints the Indonesian row labels; every
// Indonesian label fits the label cell, the block height is the same in
// three languages.
import 'dart:convert';
import 'dart:math' as math;

import 'package:mechx_engine/electrical/advanced_study.dart';
import 'package:mechx_engine/electrical/cable_family.dart';
import 'package:mechx_engine/electrical/compute.dart';
import 'package:mechx_engine/electrical/fault.dart';
import 'package:mechx_engine/electrical/geo_length.dart';
import 'package:mechx_engine/electrical/load_kind.dart';
import 'package:mechx_engine/electrical/model.dart';
import 'package:mechx_engine/electrical/panel_results.dart';
import 'package:mechx_engine/geometry/building.dart';
import 'package:mechx_engine/geometry/scale_calibration.dart';
import 'package:mechx_engine/network/network.dart';
import 'package:mechx_engine/report/cover_sheet.dart';
import 'package:mechx_engine/report/drawing_chrome.dart';
import 'package:mechx_engine/report/electrical_pagination.dart';
import 'package:mechx_engine/report/electrical_pdf_export.dart';
import 'package:mechx_engine/report/electrical_plan_export.dart';
import 'package:mechx_engine/report/electrical_sld_drawing.dart';
import 'package:mechx_engine/report/equipment_schedule.dart';
import 'package:mechx_engine/report/general_notes.dart';
import 'package:mechx_engine/report/mechanical_sld_drawing.dart';
import 'package:mechx_engine/report/plan_annotation_layout.dart'
    show planBentPipeElevationLabels, planOverlapWarning;
import 'package:mechx_engine/report/plan_detail_sheet.dart'
    show planDetailTypicalName;
import 'package:mechx_engine/report/plan_pdf_export.dart' show planToPdf;
import 'package:mechx_engine/report/plan_symbols.dart'
    show equipmentNodeTags, issuedRunCentrelineLabels, runCentrelineLabels;
import 'package:mechx_engine/report/report_strings.dart';
import 'package:mechx_engine/report/riser_pagination.dart';
import 'package:mechx_engine/report/riser_tags.dart';
import 'package:mechx_engine/sizing/network_sizing.dart';
import 'package:mechx_engine/standards/puil.dart';
import 'package:mechx_engine/units.dart';
import 'package:test/test.dart';

import 'reference/apartment.dart' as apt;
import 'reference/house.dart' as house;
import 'reference/office.dart' as office;
import 'reference/reference_building.dart';
import 'reference/shophouse.dart' as shophouse;
import 'reference/tower.dart' as tower;

Set<String> _placeholders(String s) =>
    {for (final m in RegExp(r'\{(\w+)\}').allMatches(s)) m.group(1)!};

ElectricalSystemResult _solve(ReferenceBuilding b) {
  final fault = estimatedServiceFaultLevelA(b.electrical) ??
      const Current(defaultLvUtilityFaultKa * 1000);
  return computeSystem(const PuilProfile(), b.electrical,
      calibrationBySheet: b.calibrations,
      building: b.building,
      originFaultLevel: fault,
      busbarClearingTimeS: 0.1,
      phaseReassignThresholdA: 1.0);
}

/// English words the N-2 builders composed before the round; none may print
/// on an Indonesian sheet (project data excluded: the reference fixtures'
/// board / way names carry none of these).
const List<String> _kEnglishResidue = [
  'Incomer', 'Cu bus', 'demand', 'imbalance', 'clipped', 'leads ',
  'no-OL', 'backs ', 'autonomy', 'SPARE', 'CONNECTED', 'DEMAND',
  'Essential', 'Source', 'Earth', 'Board', 'Curve', 'Normal supply',
  'supply chain', 'earthing point', 'Finished floor', 'circuit breaker',
  'Breaking capacity', 'Voltage drop', 'Residual current', 'outer diameter',
  'cable tray', 'metering', 'Tier ', ' more', 'TYPICAL', 'STATION',
  'SUPPLY', 'SOLAR PV', 'BATTERY', 'TRANSFORMER', 'LV main', 'MV main',
  'SECTION', 'feeds ', 'Power one-line', 'Standby', 'NO BOARDS',
  'FEEDERS PER', 'CABLE · PROTECTION', 'REMARKS', 'CONDUCTOR',
];

/// Indonesian words the N-2 table prints; none may print on an English
/// sheet.
const List<String> _kIndonesianResidue = [
  'Incoming', 'Busbar Cu', 'kebutuhan', 'selisih fasa', 'klem',
  'kabel motor', 'mencadangkan', 'otonomi', 'CADANGAN', 'TERPASANG',
  'KEBUTUHAN', 'Esensial', 'Sumber', 'Pembumian', 'Kurva', 'Suplai',
  'pembumian', 'Elevasi', 'Pemutus', 'Jatuh tegangan', 'Pengaman',
  'Tingkat', ' lagi', 'TIPIKAL', 'GARDU', 'SUPLAI', 'PLTS', 'BATERAI',
  'TRAFO 6', 'panel utama', 'PUTM', 'PUTR', 'SEKSI', 'memasok', 'Diagram daya', 'Siaga',
  'TANPA PANEL', 'FEEDER PER PANEL', 'KABEL · PENGAMAN', 'KETERANGAN',
  'PENGHANTAR', 'GRUP', 'LANJUT',
];

List<String> _texts(SldSheet s) => [
      for (final p in s.prims)
        if (p is SldLabel) p.text,
      for (final e in s.legend) ...[e.code, e.meaning],
      s.supplyNote,
    ];

List<String> _residue(SldSheet s, List<String> words) => [
      for (final t in _texts(s))
        for (final w in words)
          if (t.contains(w)) '$w in "$t"',
    ];

void main() {
  group('N-1 table mechanics', () {
    test('every key has a pair with the same placeholders on both sides',
        () {
      for (final k in DwgText.values) {
        final pair = kDrawingText[k];
        expect(pair, isNotNull, reason: '$k has no table entry');
        final (id, en) = pair!;
        expect(id.trim(), isNotEmpty, reason: '$k ID side');
        expect(en.trim(), isNotEmpty, reason: '$k EN side');
        expect(_placeholders(id), _placeholders(en), reason: '$k');
      }
      expect(kDrawingText.length, DwgText.values.length);
    });

    test('untranslated tokens are tokens, not sentences', () {
      for (final t in kDrawingUntranslatedTokens) {
        expect(t.contains(' '), isFalse, reason: t);
      }
      // The riser function words stay tokens (part of the pipe tag).
      expect(kDrawingUntranslatedTokens,
          containsAll(['GRAVITASI', 'BOOSTER', 'TRANSFER']));
    });
  });

  group('N-2 electrical single-line family', () {
    test('the English side of each moved literal is the old literal', () {
      // The literals the builders printed before round N-2 (English ones
      // byte for byte; the formerly Indonesian ones on the ID side).
      const en = {
        DwgText.elIncomerLine:
            'Incomer {breaker}  {system}  {v}V  Cu bus {bus}  demand {demand}',
        DwgText.elNoOlTrip: 'no-OL trip (fire)',
        DwgText.elKwhDirect: 'kWh direct',
        DwgText.elBacks: 'backs {a} of {b} kW ({p}%)',
        DwgText.elSrcPlnMv: 'PLN MV STATION {kv} kV{cap}',
        DwgText.elLgTx: 'Service transformer (MV / LV)',
        DwgText.elWarnRaise: 'RAISE THE SUBSCRIBED DAYA',
        DwgText.elStarterDol: 'Direct-on-line starter',
        DwgText.p1SourcesPresent: 'Power one-line - {sources}',
      };
      en.forEach((k, v) => expect(kDrawingText[k]!.$2, v, reason: '$k'));
      const id = {
        DwgText.elColWay: 'GRUP',
        DwgText.elColConductor: 'PENGHANTAR',
        DwgText.elColLoad: 'DAYA',
        DwgText.elColRemarks: 'KETERANGAN',
        DwgText.elSpare: 'CADANGAN',
        DwgText.elConnected: 'TERPASANG',
        DwgText.elDemandHead: 'KEBUTUHAN',
        DwgText.elTypical: '{range} (TIPIKAL x{n})',
        DwgText.elNoPanelAbove: 'TANPA PANEL, DI ATAS:',
      };
      id.forEach((k, v) => expect(kDrawingText[k]!.$1, v, reason: '$k'));
    });

    test('cable families: one table, the English side the old description',
        () {
      for (final f in ['NYY', 'NYM', 'NYA', 'NYAF', 'FRC', 'BC', 'XYZ']) {
        expect(cableFamilyDescription(f), drawingCableFamilyDescription(f).$2);
      }
      expect(cableFamilyDescription('NYY'),
          'Power cable, PVC 0.6/1 kV (feeders / sub-mains)');
      expect(cableFamilyDescription('XYZ'), 'Cable construction (XYZ)');
    });

    final buildings = <String, ReferenceBuilding Function()>{
      'house': house.buildHouse,
      'shophouse': shophouse.buildShophouse,
      'office': office.buildOffice,
      'apartment': apt.buildApartment,
      'tower': tower.buildTower,
    };
    for (final MapEntry(key: name, value: build) in buildings.entries) {
      group(name, () {
        final b = build();
        final r = _solve(b);
        final adv = computeAdvancedStudy(const PuilProfile(), b.electrical, r);
        Map<DrawingLanguage, List<SldSheet>> perLanguage(
                List<SldSheet> Function(DrawingLanguage) f) =>
            {for (final l in DrawingLanguage.values) l: f(l)};
        final families = <String, Map<DrawingLanguage, List<SldSheet>>>{
          'E-201 detail': perLanguage((l) => [
                buildElectricalSld(
                    project: b.electrical, result: r, language: l),
              ]),
          'E-301 overview': perLanguage((l) => [
                buildElectricalOverview(
                    project: b.electrical,
                    result: r,
                    sourceChain: true,
                    language: l),
              ]),
          'E-401 riser': perLanguage((l) => [
                buildElectricalRiser(
                    project: b.electrical,
                    result: r,
                    building: b.building,
                    sourceChain: true,
                    language: l),
              ]),
          'spine (canvas)': perLanguage((l) => [
                buildElectricalSourceSpine(
                    project: b.electrical,
                    result: r,
                    horizontal: true,
                    language: l),
              ]),
          if (adv.powerOneLine != null)
            'E-501 power one-line': perLanguage((l) => [
                  buildPowerOneLineSheet(adv.powerOneLine!, language: l),
                ]),
          for (final id in r.order.take(3))
            'E-601 $id': perLanguage((l) => [
                  buildElectricalPanelDetail(
                      project: b.electrical,
                      result: r,
                      panelId: id,
                      language: l),
                ]),
        };

        test('no residual word of the other language', () {
          for (final MapEntry(key: f, value: m) in families.entries) {
            for (final s in m[DrawingLanguage.indonesian]!) {
              expect(_residue(s, _kEnglishResidue), isEmpty, reason: f);
            }
            for (final s in m[DrawingLanguage.english]!) {
              expect(_residue(s, _kIndonesianResidue), isEmpty, reason: f);
            }
          }
        });

        test('same geometry and legend rows in every language', () {
          for (final MapEntry(key: f, value: m) in families.entries) {
            final en = m[DrawingLanguage.english]!.single;
            for (final l in DrawingLanguage.values) {
              final s = m[l]!.single;
              // (A label count may differ only where a longer name wraps in
              // its box onto two lines — the box itself is unchanged.)
              // Legend triggers read the composed strings: a translated body
              // keeps every row it triggers in English.
              expect(s.legend.length, en.legend.length, reason: '$f $l');
              // Geometry is language-free: every non-label primitive equal.
              expect(
                  [for (final p in s.prims) if (p is! SldLabel) '$p'],
                  [for (final p in en.prims) if (p is! SldLabel) '$p'],
                  reason: '$f $l');
            }
            // Bilingual body text is the Indonesian (one language per cell).
            expect(
                _texts(m[DrawingLanguage.bilingual]!.single)
                    .where((t) => t.contains(' / ') == false)
                    .toSet()
                    .difference(
                        _texts(m[DrawingLanguage.indonesian]!.single).toSet()),
                isEmpty,
                reason: f);
          }
        });

        test('E-201 / E-301 / E-401 page counts and legibility per language',
            () {
          final counts = <DrawingLanguage, List<Object?>>{};
          for (final l in DrawingLanguage.values) {
            final chrome = DrawingChrome(language: l);
            final detail = electricalSldDetailSheets(
                project: b.electrical, result: r, chrome: chrome);
            final ov = paginatedElectricalOverviewSheets(
                project: b.electrical,
                result: r,
                sourceChain: true,
                chrome: chrome);
            final rs = paginatedElectricalRiserSheets(
                project: b.electrical,
                result: r,
                building: b.building,
                sourceChain: true,
                chrome: chrome);
            counts[l] = [
              detail.length,
              ov.length,
              rs.length,
              for (final s in [...ov, ...rs]) s.belowMinLabelPt,
            ];
          }
          // The bilingual set (the issued default, whose body text IS the
          // Indonesian) and the Indonesian set issue the same pages. An
          // English set never issues MORE: a shorter English word can only
          // grow further (the tower's LVMDP schedule: its 'GRUP' head prints
          // at 6.26 pt on one page — the pre-round-N bilingual sheet did
          // too — where 'WAY' reaches 7 pt, so the English E-201 is one page
          // shorter).
          expect(counts[DrawingLanguage.bilingual],
              counts[DrawingLanguage.indonesian]);
          final en = counts[DrawingLanguage.english]!;
          final id = counts[DrawingLanguage.indonesian]!;
          expect(en.length, id.length);
          expect(en[0] as int, lessThanOrEqualTo(id[0] as int));
          expect(en.sublist(1), id.sublist(1));
        });
      });
    }

    test('the power one-line MODEL stays English; an English E-501 prints it '
        'verbatim', () {
      final b = tower.buildTower();
      final r = _solve(b);
      final ol = computeAdvancedStudy(const PuilProfile(), b.electrical, r)
          .powerOneLine!;
      expect(ol.nodes.map((n) => n.label), contains('Main LV bus'));
      final en = _texts(
          buildPowerOneLineSheet(ol, language: DrawingLanguage.english));
      for (final n in ol.nodes) {
        expect(en, contains(n.label), reason: n.label);
      }
      final id = _texts(buildPowerOneLineSheet(ol));
      expect(id, isNot(contains('Main LV bus')));
    });

    test('the legend trigger strings are the printed strings', () {
      // A 1-phase sub-metered board prints the whole-current meter token;
      // its legend row keys it in the sheet's own language.
      final b = house.buildHouse();
      final r = _solve(b);
      for (final l in DrawingLanguage.values) {
        final s = buildElectricalSld(project: b.electrical, result: r, language: l);
        final printed = {
          for (final p in s.prims)
            if (p is SldLabel) p.text,
        };
        final total = DrawingStrings(l);
        // The TOTAL row is keyed with the composed TOTAL code.
        expect(
            s.legend.map((e) => e.code),
            contains('${total.note(DwgText.elConnected)} / '
                '${total.note(DwgText.elDemandHead)}'),
            reason: '$l');
        expect(
            printed.any((t) => t.startsWith(
                '${total.note(DwgText.elTotal)}  '
                '${total.header(DwgText.elConnected)} ')),
            isTrue,
            reason: '$l');
      }
    });
  });

  group('N-3 mechanical riser', () {
    test('the English side of each moved literal is the old literal', () {
      const en = {
        DwgText.rsGroundTank: 'GROUND TANK',
        DwgText.rsRoofTank: 'ROOF TANK',
        DwgText.rsBoosterPump: 'BOOSTER PUMP',
        DwgText.rsTransferPump: 'TRANSFER PUMP',
        DwgText.rsHwrPump: 'HWR PUMP',
        DwgText.rsPumpSetDetail: 'PUMP-SET DETAIL',
        DwgText.rsDetailWaterMeter: 'DETAIL WATER METER',
        DwgText.rsDetailPrvSet: 'DETAIL PRV SET',
        DwgText.rsMoreTypes: '+{n} types',
        DwgText.rsFixture: 'Fixture',
        DwgText.rsFxLavatory: 'Lavatory',
        DwgText.rsFxSink: 'Sink',
        DwgText.rsLgGravity: 'Gravity feed from the roof tank',
        DwgText.rsLgGateValve: 'Gate valve',
        DwgText.rsLgVtr: 'Vent through roof',
        DwgText.rsLgRiserTag: 'Riser tag: service code + riser no.',
        DwgText.autoMarkMeaning:
            'Sized by the app from daily demand; not entered',
        DwgText.levelPlantSuffix: '{name} - PLANT',
        DwgText.levelFallback: 'Level {n}',
        DwgText.plantBand: 'PLANT',
        DwgText.branchesHeader: 'BRANCHES',
      };
      en.forEach((k, v) => expect(kDrawingText[k]!.$2, v, reason: '$k'));
      // The formerly Indonesian literals keep their Indonesian side (a
      // bilingual sheet prints them as before).
      const id = {
        DwgText.rsToDrain: 'KE SALURAN PEMBUANGAN',
        DwgText.levelRoof: 'ATAP',
        DwgText.rsLgPpr: 'Pipa PPR (polypropylene random)',
        DwgText.rsLgPvc: 'Pipa PVC',
        DwgText.rsLgGi: 'Pipa baja galvanis (galvanised iron)',
      };
      id.forEach((k, v) => expect(kDrawingText[k]!.$1, v, reason: '$k'));
      // A component glossary row's Indonesian is the plan legend's name.
      kRiserGlossaryComponents.forEach((k, c) =>
          expect(kDrawingText[k]!.$1, kDrawingComponentNamesId[c],
              reason: '$k'));
    });

    test('the riser function words stay tokens on every glossary', () {
      for (final w in ['GRAVITASI', 'BOOSTER', 'TRANSFER']) {
        expect(kRiserTagGlossaryCodes, contains(w));
        expect(kDrawingUntranslatedTokens, contains(w));
      }
    });

    test('the pump-set captions name movers and tanks as M-601 does', () {
      // M-601's service name up to its explanation in brackets, upper-case,
      // is the riser caption, in both languages.
      for (final l in [DrawingLanguage.english, DrawingLanguage.indonesian]) {
        final t = DrawingStrings(l);
        final rs = ReportStrings.forDrawing(l);
        String head(RptStringKey k) =>
            drawingUpper(rs(k).split(' (').first);
        expect(t.callout(DwgText.rsTransferPump),
            head(RptStringKey.esSvcTransferPump),
            reason: '$l');
        expect(t.callout(DwgText.rsGroundTank),
            head(RptStringKey.esGroundTankService),
            reason: '$l');
        expect(t.callout(DwgText.rsRoofTank),
            head(RptStringKey.esRoofTankService),
            reason: '$l');
      }
      // The pump-set caption itself (the canvas helper keeps English).
      const net = Network(nodes: [
        NetNode(
            id: 'TP',
            sheetId: 's',
            x: 0,
            y: 0,
            floorIndex: 0,
            role: NodeRole.plant,
            component: NodeComponent.pump),
        NetNode(
            id: 'F',
            sheetId: 's',
            x: 10,
            y: 0,
            floorIndex: 0,
            role: NodeRole.fixture),
      ], edges: [
        NetEdge(id: 'e', fromId: 'TP', toId: 'F', service: ServiceType.coldWater),
      ]);
      expect(
          plantMoverCaptions(net,
              detailByNodeId: const {'TP': '1 kW'},
              transferPumpNodeIds: const {'TP'}),
          ['TRANSFER PUMP 1 kW']);
      expect(
          plantMoverCaptions(net,
              detailByNodeId: const {'TP': '1 kW'},
              transferPumpNodeIds: const {'TP'},
              language: DrawingLanguage.bilingual),
          ['POMPA TRANSFER 1 kW']);
    });

    // English words the riser composed before N-3; none may print on an
    // Indonesian sheet (the reference floor names are 'Lantai n').
    const enResidue = [
      'GROUND TANK', 'ROOF TANK', 'BOOSTER PUMP', 'TRANSFER PUMP',
      'HWR PUMP', 'PUMP-SET', 'BRANCHES', 'PLANT', 'TO DRAIN', ' types',
      'Fixture', 'Lavatory', 'Shower', 'Bathtub', 'Hose bibb', 'Pump',
      'Ground tank', 'Roof tank', 'Gate valve', 'Check valve', 'Strainer',
      'Water meter', 'Flexible joint', 'Vent through', 'Riser tag',
      'Sized by the app', ' pipe', 'Hot water return', 'Sprinkler head',
      'Booster set', 'Fire break tank', 'Level ', 'ROOF',
    ];
    // Indonesian words the N-3 table prints; none on an English sheet.
    const idResidue = [
      'TANGKI', 'POMPA', 'CABANG', 'RUANG MESIN', 'SALURAN', ' jenis',
      'Titik alat', 'Wastafel', 'Pancuran', 'Bak ', 'Kran ', 'Katup',
      'Saringan', 'Meter air', 'Sambungan', 'Pipa ', 'Suplai', 'Dihitung',
      'Tag riser', 'ATAP', 'BAGIAN', 'LANJUT', 'Air panas', 'Pompa',
      'Tangki', 'Kepala sprinkler',
    ];

    final buildings = <String, ReferenceBuilding Function()>{
      'house': house.buildHouse,
      'shophouse': shophouse.buildShophouse,
      'office': office.buildOffice,
      'apartment': apt.buildApartment,
      'tower': tower.buildTower,
    };
    for (final MapEntry(key: name, value: build) in buildings.entries) {
      group(name, () {
        final b = build();
        final sizing = autoSizeNetwork(b.network, const SizingContext(),
            leafDemand: const {},
            calibrationBySheet: b.calibrations,
            building: b.building);
        final lengths = {
          for (final e in b.network.edges)
            e.id: edgeLength(e, b.network,
                calibrationBySheet: b.calibrations, building: b.building),
        };
        // Every plant item carries a detail, so every caption prints.
        final detail = {
          for (final n in b.network.nodes)
            if (n.component == NodeComponent.roofTank ||
                n.component == NodeComponent.groundTank)
              n.id: '10 m3'
            else if (n.component == NodeComponent.pump ||
                n.component == NodeComponent.boosterSet)
              n.id: '2.2 kW',
        };
        SldSheet sheet(RiserSystem? system, DrawingLanguage l,
                {({int lo, int hi})? floorRange,
                MechRiserExtras extras = MechRiserExtras.auto,
                int? columnPart,
                MechRiserPlant plant = MechRiserPlant.auto}) =>
            buildMechanicalRiserSld(
              network: b.network,
              sizing: sizing,
              building: b.building,
              edgeLengths: lengths,
              detailCallouts: true,
              hotWaterRecirc: true,
              equipmentDetailByNodeId: detail,
              nodeTags: equipmentNodeTags(b.network),
              services: system?.services,
              style: system == null
                  ? MechRiserStyle.classic
                  : MechRiserStyle.schematic,
              floorRange: floorRange,
              extras: extras,
              columnPart: columnPart,
              plant: plant,
              language: l,
            );
        List<SldSheet> pages(RiserSystem system, DrawingLanguage l) {
          final span = riserSheetFloorSpan(
              riserSystemNetwork(b.network, system.services), b.building);
          final first = span?.lo ?? 0;
          return paginatedRiserSheets(
            build: (r) => sheet(system, l, floorRange: r),
            buildWithoutExtras: (r) => sheet(system, l,
                floorRange: r, extras: MechRiserExtras.none),
            buildExtrasOnly: () => sheet(system, l,
                floorRange: (lo: first, hi: first),
                extras: MechRiserExtras.only),
            buildColumnPart: (r, part, bare) => sheet(system, l,
                floorRange: r,
                columnPart: part,
                extras: bare ? MechRiserExtras.none : MechRiserExtras.auto),
            buildPlantRow: (r, bare) => sheet(system, l,
                floorRange: r,
                plant: MechRiserPlant.row,
                extras: bare ? MechRiserExtras.none : MechRiserExtras.auto),
            buildPlantPart: (r, part, bare) => sheet(system, l,
                floorRange: r,
                columnPart: part,
                plant: MechRiserPlant.split,
                extras: bare ? MechRiserExtras.none : MechRiserExtras.auto),
            levelCount: span == null ? b.building.levelCount : span.hi + 1,
            firstLevel: first,
            chrome: DrawingChrome(language: l),
          );
        }

        final systems = [
          for (final s in RiserSystem.values)
            if (riserSystemNetwork(b.network, s.services).edges.isNotEmpty) s,
        ];
        final perLanguage = {
          for (final l in DrawingLanguage.values)
            l: {for (final s in systems) s: pages(s, l)},
        };

        test('no residual word of the other language', () {
          for (final s in systems) {
            for (final p in perLanguage[DrawingLanguage.indonesian]![s]!) {
              expect(_residue(p, enResidue), isEmpty, reason: '$s');
            }
            for (final p in perLanguage[DrawingLanguage.english]![s]!) {
              expect(_residue(p, idResidue), isEmpty, reason: '$s');
            }
          }
          // The classic overview too.
          expect(_residue(sheet(null, DrawingLanguage.indonesian), enResidue),
              isEmpty);
          expect(_residue(sheet(null, DrawingLanguage.english), idResidue),
              isEmpty);
        });

        test('page counts, legibility and legend rows per language', () {
          for (final s in systems) {
            List<Object?> shape(DrawingLanguage l) => [
                  for (final p in perLanguage[l]![s]!)
                    (p.belowMinLabelPt, p.legend.length),
                ];
            final id = shape(DrawingLanguage.indonesian);
            expect(shape(DrawingLanguage.bilingual), id, reason: '$s');
            expect(shape(DrawingLanguage.english), id, reason: '$s');
          }
        });

        test('a split part-2 page never overprints two vertical run legs', () {
          // Round N-3 fix — the phantoms of a column-split part 2 each get
          // their own x (three transfer runs into the shophouse's plant page
          // used to share one vertical stroke).
          for (final sys in systems) {
            final span = riserSheetFloorSpan(
                riserSystemNetwork(b.network, sys.services), b.building);
            final f = span?.lo ?? 0;
            for (final l in DrawingLanguage.values) {
              for (final plant in [MechRiserPlant.split, MechRiserPlant.auto]) {
                final p = sheet(sys, l,
                    floorRange: (lo: f, hi: f), columnPart: 2, plant: plant);
                final v = [
                  for (final x in p.prims)
                    if (x is SldLine &&
                        x.layer != null &&
                        x.weight != SldWeight.thin &&
                        (x.x1 - x.x2).abs() < 1e-6 &&
                        (x.y1 - x.y2).abs() > 0.5 &&
                        // The phantom column: the band's left edge (gutter
                        // 132 + 6) and the pitches of several phantoms.
                        x.x1 >= 137 &&
                        x.x1 < 200)
                      (x.x1, math.min(x.y1, x.y2), math.max(x.y1, x.y2)),
                ];
                for (var i = 0; i < v.length; i++) {
                  for (var j = i + 1; j < v.length; j++) {
                    if ((v[i].$1 - v[j].$1).abs() > 0.3) continue;
                    // Two runs out of ONE phantom share its first leg (a
                    // header and its tee), starting at the same point.
                    if ((v[i].$2 - v[j].$2).abs() < 1e-6) continue;
                    final overlap = math.min(v[i].$3, v[j].$3) -
                        math.max(v[i].$2, v[j].$2);
                    expect(overlap, lessThanOrEqualTo(0.5),
                        reason: "$sys $l $plant ${v[i]} ${v[j]}");
                  }
                }
              }
            }
          }
        });

        test('bilingual body text is the Indonesian', () {
          for (final s in systems) {
            final bi = perLanguage[DrawingLanguage.bilingual]![s]!;
            final id = perLanguage[DrawingLanguage.indonesian]![s]!;
            for (var i = 0; i < bi.length; i++) {
              expect(
                  _texts(bi[i])
                      .where((t) => !t.contains(' / '))
                      .toSet()
                      .difference(_texts(id[i]).toSet()),
                  isEmpty,
                  reason: '$s p$i');
            }
          }
        });
      });
    }
  });

  group('N-4 plan tags, stamps, counter, electrical layout', () {
    test('issued centreline labels: the same figures, the drop word in the '
        'language', () {
      var drops = 0;
      for (final MapEntry(key: name, value: build) in {
        'house': house.buildHouse,
        'office': office.buildOffice,
        'tower': tower.buildTower,
      }.entries) {
        final b = build();
        final canvas = runCentrelineLabels(b.network, b.building);
        drops += canvas.values.where((v) => v.contains(' drop ')).length;
        final en = issuedRunCentrelineLabels(b.network, b.building,
            language: DrawingLanguage.english);
        final id = issuedRunCentrelineLabels(b.network, b.building,
            language: DrawingLanguage.indonesian);
        final bi = issuedRunCentrelineLabels(b.network, b.building,
            language: DrawingLanguage.bilingual);
        // The canvas keeps English; an English issued plan reads the same.
        expect(en, canvas, reason: name);
        expect(id.keys.toSet(), en.keys.toSet(), reason: name);
        expect(bi, id, reason: name);
        for (final k in en.keys) {
          expect(id[k], en[k]!.replaceAll(' drop ', ' turun '),
              reason: '$name $k');
          expect(id[k]!.contains('drop'), isFalse, reason: '$name $k');
        }
      }
      // Not vacuous: the reference buildings print drop clauses.
      expect(drops, greaterThan(0));
    });

    test('a bent pipe merges its legs with an Indonesian drop clause', () {
      expect(DrawingStrings.dropClauseIndex('CL +3.20 drop 1.20 m'), 8);
      expect(DrawingStrings.dropClauseIndex('CL +3.20 turun 1.20 m'), 8);
      expect(DrawingStrings.dropClauseIndex('CL +3.20'), -1);
      // The merge reads the drop clause in either language: the same edges
      // merge to the same label shape.
      final b = tower.buildTower();
      final lengths = {
        for (final e in b.network.edges)
          e.id: edgeLength(e, b.network,
              calibrationBySheet: b.calibrations, building: b.building),
      };
      Map<String, String> merged(DrawingLanguage l) =>
          planBentPipeElevationLabels(
              net: b.network,
              labels: issuedRunCentrelineLabels(b.network, b.building,
                  language: l),
              edgeLengths: lengths);
      final en = merged(DrawingLanguage.english);
      final id = merged(DrawingLanguage.indonesian);
      expect(id.keys.toSet(), en.keys.toSet());
      for (final k in en.keys) {
        expect(id[k], en[k]!.replaceAll(' drop ', ' turun '), reason: k);
      }
    });

    test('the typical detail name: TIPIKAL / TYPICAL, the floor word kept',
        () {
      const floors = ['Lantai 2', 'Lantai 3', 'Lantai 4', 'Lantai 7'];
      expect(planDetailTypicalName(floors), 'TIPIKAL - Lantai 2..4, 7');
      expect(planDetailTypicalName(floors, language: DrawingLanguage.english),
          'TYPICAL - Lantai 2..4, 7');
      expect(
          planDetailTypicalName(const ['Level 2', 'Level 3'],
              language: DrawingLanguage.english),
          'TYPICAL - Level 2..3');
      expect(planDetailTypicalName(const ['GF', 'L1']), 'TIPIKAL - GF, L1');
    });

    test('stamps: ID / EN on a bilingual set, one language otherwise', () {
      final bi = planOverlapWarning(3)!;
      final id = planOverlapWarning(3, language: DrawingLanguage.indonesian)!;
      final en = planOverlapWarning(3, language: DrawingLanguage.english)!;
      expect(bi, '$id / $en');
      expect(id, startsWith('PERHATIAN: 3 label bertumpuk'));
      expect(en, startsWith('WARNING: 3 labels overlap'));
      expect(id.contains('WARNING'), isFalse);
      expect(en.contains('PERHATIAN'), isFalse);
      expect(planOverlapWarning(0), isNull);
      final lb = sldLegibilityWarning(6.4)!;
      final li = sldLegibilityWarning(6.4, language: DrawingLanguage.indonesian)!;
      final le = sldLegibilityWarning(6.4, language: DrawingLanguage.english)!;
      expect(lb, '$li / $le');
      expect(li, contains('6.4 pt (< 7 pt)'));
      expect(le, contains('6.4 pt (< 7 pt)'));
      expect(sldLegibilityWarning(7.0), isNull);
    });

    test('the sheet counter is the SHEET row value in the chrome language',
        () {
      for (final (l, want) in [
        (DrawingLanguage.bilingual, '3 dari 12'),
        (DrawingLanguage.indonesian, '3 dari 12'),
        (DrawingLanguage.english, '3 of 12'),
      ]) {
        final chrome =
            DrawingChrome(sheetIndex: 3, sheetTotal: 12, language: l);
        expect(chrome.sheetCounter, want, reason: '$l');
        // The ONE row model the PDF and the three DXF writers print.
        final rows = titleBlockRows(chrome, 'P', null);
        expect(rows.firstWhere((r) => r.$1 == 'SHEET').$2, want,
            reason: '$l');
      }
    });

    test('the electrical layout riser verbs and placement list', () {
      LayoutPos at(double x, double y, {String s = 's0', int f = 0}) =>
          LayoutPos(sheetId: s, floorIndex: f, x: x, y: y);
      final project = ElectricalProject(id: 'p', name: 'P', panels: [
        ElectricalPanel(
          id: 'MDP',
          name: 'MDP',
          tag: 'MDP',
          layoutPos: at(100, 100),
          circuits: const [
            ElectricalCircuit(
                id: 'f2',
                name: 'Feeder LP-2',
                loadKind: LoadKind.feeder,
                feedsPanelId: 'LP2'),
            ElectricalCircuit(
                id: 'u1', name: 'Socket', loadKind: LoadKind.socket,
                loadW: 1000),
          ],
        ),
        ElectricalPanel(
          id: 'LP2',
          name: 'LP-2',
          tag: 'LP-2',
          sourceType: PanelSource.feeder,
          fedByCircuitId: 'f2',
          layoutPos: at(100, 100, s: 's1', f: 1),
        ),
      ]);
      const building =
          BuildingLevels([Floor('Lantai 1', Length(4)), Floor('Lantai 2', Length(4))]);
      ElectricalPlanData data(String sheet, int floor, DrawingLanguage l) =>
          buildElectricalPlanData(
              project: project,
              sheetId: sheet,
              floorIndex: floor,
              building: building,
              language: l);
      for (final (l, to, from) in [
        (DrawingLanguage.english, 'to LP-2', 'from MDP'),
        (DrawingLanguage.indonesian, 'ke LP-2', 'dari MDP'),
        (DrawingLanguage.bilingual, 'ke LP-2', 'dari MDP'),
      ]) {
        final down = data('s0', 0, l);
        final up = data('s1', 1, l);
        expect(down.risers.map((r) => r.text),
            contains(startsWith(to)), reason: '$l');
        expect(up.risers.map((r) => r.text),
            contains(startsWith(from)), reason: '$l');
      }
      expect(data('s0', 0, DrawingLanguage.english).unplaced,
          contains('1 loads not placed (board on this sheet)'));
      expect(data('s0', 0, DrawingLanguage.bilingual).unplaced,
          contains('1 beban belum ditempatkan (panel di lembar ini)'));
    });
  });

  group('N-4b title-block labels', () {
    const tbKeys = [
      DwgText.tbProject, DwgText.tbAddress, DwgText.tbOwner, DwgText.tbClient,
      DwgText.tbConsultant, DwgText.tbTitle, DwgText.tbDwgNo, DwgText.tbRev,
      DwgText.tbStatus, DwgText.tbScale, DwgText.tbDate, DwgText.tbDrawn,
      DwgText.tbChecked, DwgText.tbApproved, DwgText.tbSheet,
      DwgText.tbRevDate, DwgText.tbRevDescription,
    ];

    test('a bilingual block prints the Indonesian label', () {
      for (final k in tbKeys) {
        final (id, en) = kDrawingText[k]!;
        expect(const DrawingStrings().titleBlockLabel(k), id, reason: '$k');
        expect(
            const DrawingStrings(DrawingLanguage.indonesian)
                .titleBlockLabel(k),
            id,
            reason: '$k');
        expect(
            const DrawingStrings(DrawingLanguage.english).titleBlockLabel(k),
            en,
            reason: '$k');
      }
    });

    test('every Indonesian label fits the label cell at the 7 pt floor', () {
      // The cell is kTitleBlockLabelCellW wide: a 3 pt left inset and 4 pt
      // before the value leave kTitleBlockLabelCellW - 7 for the label.
      for (final k in tbKeys) {
        final id = kDrawingText[k]!.$1;
        expect(helveticaTextWidth(id, kMinPlotLabelPt),
            lessThanOrEqualTo(kTitleBlockLabelCellW - 7),
            reason: id);
      }
    });

    test('the block height does not depend on the language', () {
      final heights = {
        for (final l in DrawingLanguage.values)
          l: pdfTitleBlockHeight(
              DrawingChrome(
                drawingNumber: 'M-101',
                revisionNumber: 'B',
                sheetIndex: 2,
                sheetTotal: 12,
                clientName: 'PT Klien',
                ownerName: 'PT Pemilik',
                consultantName: 'PT Konsultan',
                projectAddress: 'Jl. Contoh 1, Jakarta',
                issueStatus: 'UNTUK TENDER',
                drawnBy: 'AB',
                dateString: '2026-11-28',
                revisions: const [
                  ChromeRevision(rev: 'A', date: '2026-11-01', description: 'D'),
                ],
                language: l,
              ),
              projectName: 'P'),
      };
      expect(heights.values.toSet().length, 1, reason: '$heights');
    });
  });

  group('N-5 front matter, G-003 rows, M-601 headings', () {
    List<String> coverTexts(DrawingLanguage l) => [
          for (final p in buildCoverSheet(
            projectName: 'P',
            clientName: 'C',
            ownerName: 'O',
            consultantName: 'K',
            projectAddress: 'Jl. A',
            issueStatus: 'S',
            drawingNumber: 'G-001',
            revision: 'A',
            date: '2026-11-28',
            drawingCount: 3,
            preparedBy: 'AB',
            language: l,
          ).prims)
            if (p is SldLabel) p.text,
        ];

    test('the cover register and discipline line follow the language', () {
      final id = coverTexts(DrawingLanguage.indonesian);
      final en = coverTexts(DrawingLanguage.english);
      final bi = coverTexts(DrawingLanguage.bilingual);
      expect(id, containsAll(['ALAMAT', 'PEMILIK', 'JUMLAH GAMBAR']));
      expect(en, containsAll(['ADDRESS', 'OWNER', 'DRAWINGS', 'PREPARED BY']));
      expect(bi, containsAll(['ALAMAT / ADDRESS', 'DIGAMBAR / PREPARED BY']));
      // The discipline line is a note: Indonesian when bilingual (the line
      // the cover always printed), English only on an English set.
      expect(bi, contains('MEP (Mekanikal - Elektrikal - Plambing)'));
      expect(en, contains('MEP (Mechanical - Electrical - Plumbing)'));
      for (final w in ['ALAMAT', 'PEMILIK', 'Mekanikal', 'TANGGAL']) {
        expect(en.where((t) => t.contains(w)), isEmpty, reason: w);
      }
      for (final w in ['ADDRESS', 'OWNER', 'Mechanical', 'PREPARED']) {
        expect(id.where((t) => t.contains(w)), isEmpty, reason: w);
      }
      // Same register rows in every language.
      expect(id.length, en.length);
      expect(bi.length, en.length);
    });

    test('G-003 cable and (auto) rows: ID / EN on bilingual, EN = old text',
        () {
      String? meaning(DrawingLanguage l, String code) => [
            for (final s in buildMasterLegendSections(
                cableFamilies: const ['NYY', 'FRC'],
                autoMark: true,
                language: l))
              for (final e in s.entries)
                if (e.code == code) e.meaning,
          ].firstOrNull;
      for (final f in ['NYY', 'FRC']) {
        final (id, en) = kDrawingCableFamilyDescriptions[f]!;
        expect(meaning(DrawingLanguage.english, f), cableFamilyDescription(f));
        expect(meaning(DrawingLanguage.indonesian, f), id);
        expect(meaning(DrawingLanguage.bilingual, f), '$id / $en');
      }
      final (aid, aen) = kDrawingText[DwgText.autoMarkMeaning]!;
      expect(meaning(DrawingLanguage.english, '(auto)'),
          'Sized by the app from daily demand; not entered');
      expect(meaning(DrawingLanguage.bilingual, '(auto)'), '$aid / $aen');
    });

    test('moved tables are unchanged: legend names, legacy and G-004 notes',
        () {
      expect(componentLegendName(NodeComponent.fireDamper), 'Fire damper');
      expect(componentLegendName(NodeComponent.acSplitWall),
          'AC split (wall)');
      for (final c in NodeComponent.values) {
        expect(kDrawingComponentLegendNamesEn[c], isNotNull, reason: '$c');
      }
      expect(kDefaultGeneralNotes.first,
          'All dimensions are in millimetres (mm) unless noted otherwise.');
      expect(kDefaultGeneralNotesId.length, kDefaultGeneralNotes.length);
      expect(GeneralNoteGroup.drainage.id, 'AIR KOTOR, AIR BEKAS & AIR HUJAN');
      expect(GeneralNoteGroup.hvac.en, 'HVAC');
      // Every discipline group but PROJECT has default notes.
      expect(kDefaultGeneralNoteTable.keys.toSet(),
          GeneralNoteGroup.values.toSet()..remove(GeneralNoteGroup.project));
      final en = buildGeneralNotesPages(
          groups: generalNoteGroups(
              disciplines: {GeneralNoteGroup.fire},
              language: DrawingLanguage.english),
          language: DrawingLanguage.english);
      final enTexts = [
        for (final p in en.first.prims)
          if (p is SldLabel) p.text
      ];
      expect(enTexts, containsAll(['GENERAL', 'FIRE PROTECTION']));
      expect(enTexts.where((t) => t.contains('PROTEKSI')), isEmpty);
    });

    test('M-601 headings: bilingual ID / EN, one language as before', () {
      expect(
          ReportStrings.drawingHeading(
              RptStringKey.headingEquipmentSchedule, DrawingLanguage.bilingual),
          'JADWAL PERALATAN / EQUIPMENT SCHEDULE');
      expect(
          ReportStrings.drawingHeading(
              RptStringKey.catPumps, DrawingLanguage.english),
          'Pumps');
      expect(
          ReportStrings.drawingHeading(
              RptStringKey.catPumps, DrawingLanguage.indonesian),
          'Pompa');
      // The category getter reads the ONE heading table (English).
      expect(EquipmentCategory.airHandling.heading,
          'Air-handling (AHU / FCU / AC)');
    });

    test('M-601 APFC duty: English byte-identical, Indonesian keyed', () {
      String duty(ReportStrings s, bool detuned) => s.format(
              RptStringKey.esCapBankApfcDuty, {
            'kvar': '50 kvar',
            'steps': 6,
            'detuned': detuned ? s(RptStringKey.esCapBankDetuned) : '',
          });
      // The pre-N-5 literal: '$kvText APFC, ${b.steps} steps${detuned}'.
      expect(duty(const ReportStrings.en(), true),
          '50 kvar APFC, 6 steps, detuned');
      expect(duty(const ReportStrings.en(), false), '50 kvar APFC, 6 steps');
      expect(duty(const ReportStrings.id(), false), '50 kvar APFC, 6 tahap');
      expect(acUnitKindLabel(NodeComponent.acCassette, const ReportStrings.en()),
          NodeComponent.acCassette.label);
      expect(acUnitKindLabel(NodeComponent.acDucted, const ReportStrings.id()),
          'AC ducted');
    });
  });

  group('N-6 the issued scale ladder', () {
    // An issued A3 electrical layout's fit area (round O fix arithmetic):
    //   W = 1190.55 - 96 - 190 - 8 - 2 x 21.26 = 854.03 pt = 301.3 mm
    //   H = 841.89 - 96 - 2 x 21.26           = 703.37 pt = 248.1 mm
    int? layoutScale(double spanPx) {
      const mpp = 0.02;
      final data = buildElectricalPlanData(
        project: ElectricalProject(
          id: 'p',
          name: 'P',
          panels: [
            ElectricalPanel(
              id: 'MDP',
              name: 'MDP',
              tag: 'MDP',
              layoutPos:
                  const LayoutPos(sheetId: 's0', floorIndex: 0, x: 0, y: 0),
              circuits: [
                ElectricalCircuit(
                    id: 'c',
                    name: 'General power',
                    loadKind: LoadKind.general,
                    loadW: 3000,
                    loadPos: LayoutPos(
                        sheetId: 's0', floorIndex: 0, x: spanPx, y: 0)),
              ],
            ),
          ],
        ),
        sheetId: 's0',
        floorIndex: 0,
        calibrations: const {'s0': ScaleCalibration(mpp)},
        building: const BuildingLevels([Floor('Ground', Length(4.0))]),
      );
      return electricalPlanPlottedScaleDenominator(
          data: data,
          projectName: 'P',
          sheetName: 'Ground',
          dateString: '2026-11-28',
          chrome: const DrawingChrome(drawingNumber: 'E-101', issuedLayout: true),
          metersPerPixel: mpp);
    }

    test('the electrical layout snaps through the same ladder as the plan',
        () {
      // 2000 px x 0.02 = 40 m: 40000 / 301.3 = 132.8 -> 1 : 150 (was 200),
      // the plan's 40 m case (consultant_draft_h_test).
      expect(layoutScale(2000), 150);
      // 2500 px = 50 m: 50000 / 301.3 = 166.0 -> 1 : 200.
      expect(layoutScale(2500), 200);
      // 1000 px = 20 m: 66.4 -> 1 : 100 (unchanged).
      expect(layoutScale(1000), 100);
    });
  });

  group('N-7 the issued strip', () {
    // A3 landscape (points) and the issued frame margin.
    const pageW = 1190.55, pageH = 841.89, margin = 48.0;
    const stripX0 = pageW - margin - kSheetStripW; // 952.55

    test('the north arrow box is inside the strip and the frame', () {
      for (final (w, h) in [(pageW, pageH), (2383.94, 1683.78)]) {
        final l = issuedStripLayout(
            pageW: w, pageH: h, margin: margin, blockH: 150);
        final x0 = w - margin - kSheetStripW;
        // reach = r + 7 + 9 = 16 + 16 = 32; the centre is reach + 2 in from
        // the strip's left edge and the frame's top line:
        //   cx = x0 + 34, cy = h - 48 - 34.
        expect(l.northR, 16);
        expect(l.northAt.x, closeTo(x0 + 34, 1e-9));
        expect(l.northAt.y, closeTo(h - margin - 34, 1e-9));
        expect(l.northBox,
            pdfNorthArrowBox(cx: l.northAt.x, cy: l.northAt.y, r: 16));
        expect(l.northBox.minX, closeTo(x0 + 2, 1e-9));
        expect(l.northBox.maxX, lessThan(w - margin));
        expect(l.northBox.maxY, closeTo(h - margin - 2, 1e-9));
        expect(l.strip, (minX: x0, minY: margin, maxX: w - margin, maxY: h - margin));
        expect(l.viewport.maxX, x0 - kSheetStripGap);
        // The scale bar and legend anchors of round H, unchanged.
        expect(l.scaleBarAt, (x: x0 + kSheetStripW / 2 - 10, y: margin + 150 + 18));
        expect(l.legendOrigin, (x: x0 + kLegendFrameInset, y: margin + 150 + 40));
      }
    });

    test('the key room runs from the legend top + 8 to the arrow box - 6', () {
      final l = issuedStripLayout(
          pageW: pageW, pageH: pageH, margin: margin, blockH: 150);
      final room = issuedStripKeyRoom(l,
          margin: margin, blockH: 150, legendTop: 400)!;
      // top = (841.89 - 48 - 66) - 6 = 721.89; bottom = 400 + 8.
      expect(room.maxY, closeTo(721.89, 1e-9));
      expect(room.minY, 408);
      expect(room.minX, stripX0);
      expect(room.maxX, pageW - margin - 2);
      // No legend: from the title block's top (48 + 150) + 8.
      expect(issuedStripKeyRoom(l, margin: margin, blockH: 150)!.minY, 206);
      // 40 pt or less of room: none.
      expect(
          issuedStripKeyRoom(l, margin: margin, blockH: 150, legendTop: 675),
          isNull);
    });

    test('a plan and an electrical layout draw the arrow and legend alike', () {
      const chrome = DrawingChrome(
          drawingNumber: 'M-101',
          legendServices: [ServiceType.coldWater],
          issuedLayout: true);
      const net = Network(nodes: [
        NetNode(id: 'a', sheetId: 's', x: 0, y: 0, floorIndex: 0),
        NetNode(id: 'b', sheetId: 's', x: 300, y: 200, floorIndex: 0),
      ], edges: [
        NetEdge(
            id: 'e', fromId: 'a', toId: 'b', service: ServiceType.coldWater),
      ]);
      final plan = latin1.decode(planToPdf(
          net: net,
          sizing: const {},
          edgeLengths: const {'e': Length(3.6)},
          sheetId: 's',
          floorIndex: 0,
          projectName: 'P',
          sheetName: 'Lantai 1',
          dateString: '2026-11-28',
          chrome: chrome,
          metersPerPixel: 0.01));
      final data = buildElectricalPlanData(
        project: const ElectricalProject(panels: [
          ElectricalPanel(
              id: 'p',
              name: 'PP-1',
              tag: 'PP-1',
              layoutPos:
                  LayoutPos(sheetId: 's', floorIndex: 0, x: 100, y: 100)),
        ]),
        result: null,
        sheetId: 's',
        floorIndex: 0,
      );
      final elec = latin1.decode(electricalPlanToPdf(
          data: data,
          projectName: 'P',
          sheetName: 'Lantai 1',
          dateString: '2026-11-28',
          chrome: chrome,
          metersPerPixel: 0.01));
      ({double x, double y}) at(String pdf, String text) {
        final m = RegExp(r'(-?[0-9.]+) (-?[0-9.]+) Td \(' +
                RegExp.escape(text) +
                r'\) Tj')
            .firstMatch(pdf)!;
        return (x: double.parse(m.group(1)!), y: double.parse(m.group(2)!));
      }

      final n1 = at(plan, 'N'), n2 = at(elec, 'N');
      // The 'N' prints at the tip + 7 (bearing 0), offset (-3, -3):
      //   (cx - 3, cy + 23 - 3) = (952.55 + 31, 841.89 - 82 + 20).
      expect(n1.x, closeTo(stripX0 + 31, 0.01));
      expect(n1.y, closeTo(pageH - margin - 34 + 20, 0.01));
      expect(n2.x, closeTo(n1.x, 0.01));
      expect(n2.y, closeTo(n1.y, 0.01));
      final l1 = at(plan, 'LEGENDA / LEGEND'),
          l2 = at(elec, 'LEGENDA / LEGEND');
      expect(l1.x, closeTo(stripX0 + kLegendFrameInset, 0.01));
      expect(l2.x, closeTo(l1.x, 0.01));
    });

    test('a legend row that overruns at 7 pt wraps after its " / "', () {
      // A custom row name (printed as given) in the bilingual form.
      const long = 'Pelepas udara otomatis dan katup bola / '
          'Automatic air release valve with ball valve';
      DrawingChrome c(String? name) => DrawingChrome(
          drawingNumber: 'M-101',
          issuedLayout: true,
          legendServices: const [ServiceType.coldWater],
          legendSymbols: const [NodeComponent.airVent],
          legendSymbolNames: name == null ? null : [name]);
      final short = c(null), wide = c(long);
      // A row that fits is one line at its round-H size.
      final one = legendRowLines(short, short.legendSymbolRowText(0), 34);
      expect(one.lines, [short.legendSymbolRowText(0)]);
      expect(one.pt,
          legendRowPt(short, short.legendSymbolRowText(0), 34));
      // The long bilingual row breaks after the slash; every line fits the
      // strip room 190 - 2 x 8 - 34 - 6 = 134 pt at the row size >= 7 pt.
      final text = wide.legendSymbolRowText(0);
      expect(text, contains(' / '));
      final w = legendRowLines(wide, text, 34);
      expect(w.lines.length, greaterThan(1));
      expect(w.lines.first, endsWith(' /'));
      expect(w.pt, greaterThanOrEqualTo(7));
      for (final l in w.lines) {
        expect(helveticaTextWidth(l, w.pt), lessThanOrEqualTo(134 + 1e-6));
      }
      expect(w.lines.join(' '), text);
      // The box grows 8 pt per extra line and holds every drawn line.
      final b1 = pdfLegendBox(short,
          originX: stripX0 + 8, originY: 300, inlineCodes: true)!;
      final b2 = pdfLegendBox(wide,
          originX: stripX0 + 8, originY: 300, inlineCodes: true)!;
      expect(b2.maxY - b1.maxY, closeTo(8.0 * (w.lines.length - 1), 1e-9));
      final ops = pdfLegend(wide,
          originX: stripX0 + 8, originY: 300, inlineCodes: true);
      for (final m in RegExp(r'BT /F1 ([0-9.]+) Tf 0 0 0 rg ([0-9.]+) '
              r'([0-9.]+) Td \((.*?)\) Tj ET')
          .allMatches(ops)) {
        final x = double.parse(m.group(2)!);
        final y = double.parse(m.group(3)!);
        expect(x, greaterThanOrEqualTo(stripX0));
        expect(x + helveticaTextWidth(m.group(4)!, double.parse(m.group(1)!)),
            lessThanOrEqualTo(pageW - margin));
        expect(y, inInclusiveRange(b2.minY, b2.maxY));
      }
      // Off an issued sheet: one line at 8 pt, as before.
      const legacy = DrawingChrome(
          drawingNumber: 'M-101',
          legendSymbols: [NodeComponent.airVent],
          legendSymbolNames: [long]);
      expect(legendRowLines(legacy, legacy.legendSymbolRowText(0), 18).lines,
          hasLength(1));
    });
  });
}
