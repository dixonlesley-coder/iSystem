/// Wave-2 export WIRING tests — the app-side threading of the D3 document
/// control into the drawing chrome + report heads, the C5 breaking-capacity
/// map from the live fault study, and the B3 riser drawing-set service loop.
/// (The engine-side rendering of each is covered by the engine suites; these
/// pin the APP gathers the right live state.)
library;

import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mechx/store/annotation_store.dart';
import 'package:mechx/store/app_state.dart';
import 'package:mechx/store/document_control_store.dart';
import 'package:mechx/store/electrical_store.dart';
import 'package:mechx/store/equipment_spec_store.dart';
import 'package:mechx/store/fire_store.dart';
import 'package:mechx/store/network_store.dart';
import 'package:mechx/store/project_store.dart';
import 'package:mechx/store/sizing_store.dart';
import 'package:mechx/ui/electrical/electrical_export.dart';
import 'package:mechx/ui/inspector/project_panel.dart';
import 'package:mechx/ui/schematic/schematic_export.dart';
import 'package:mechx/ui/shell/issued_sld_drawings.dart'
    show issuedMechanicalRiserHeaders;
import 'package:mechx_engine/electrical/model.dart' show ElectricalProject;
import 'package:mechx_engine/electrical/sources.dart'
    show ElectricalSources, GeneratorSource;
import 'package:mechx_engine/geometry/scale_calibration.dart';
import 'package:mechx_engine/network/network.dart';
import 'package:mechx_engine/report/calc_report.dart'
    show buildCalcReportBlocks;
import 'package:mechx_engine/report/electrical_sld_drawing.dart'
    show buildElectricalSld;
import 'package:mechx_engine/report/equipment_schedule.dart'
    show
        EquipmentCategory,
        buildEquipmentScheduleBlocks,
        buildEquipmentScheduleRows,
        equipmentScheduleToCsv;
import 'package:mechx_engine/report/mep_report.dart'
    show buildMepUnifiedReportBlocks;
import 'package:mechx_engine/report/plan_symbols.dart' show equipmentNodeTags;
import 'package:mechx_engine/report/report_blocks.dart';
import 'package:mechx_engine/report/report_pdf.dart' show reportBlocksToPdf;
import 'package:mechx_engine/report/riser_tags.dart'
    show RiserSystem, riserSystemsPresent;
import 'package:mechx_engine/report/sld_sheet.dart' show SldLabel;
import 'package:mechx_engine/sizing/bom.dart';
import 'package:mechx_engine/sizing/pipe_optimizer.dart';
import 'package:mechx_engine/standards/sni.dart' show Revision;
import 'package:mechx_engine/units.dart';

import 'test_util.dart';

void main() {
  /// Pump a minimal ProviderScope and capture a live [WidgetRef] + its
  /// container (the same harness as the export-gate test — the export helpers
  /// take a WidgetRef).
  Future<(WidgetRef, ProviderContainer)> harness(WidgetTester tester) async {
    late WidgetRef capturedRef;
    await tester.pumpWidget(
      ProviderScope(
        child: Directionality(
          textDirection: TextDirection.ltr,
          child: Consumer(
            builder: (context, ref, _) {
              capturedRef = ref;
              return const SizedBox.shrink();
            },
          ),
        ),
      ),
    );
    await tester.pump();
    final container = ProviderScope.containerOf(
      tester.element(find.byType(Consumer)),
      listen: false,
    );
    return (capturedRef, container);
  }

  String today() => DateTime.now().toIso8601String().split('T').first;

  testWidgets('issuableChrome carries the document-control identity + date', (
    tester,
  ) async {
    final (ref, container) = await harness(tester);
    final docCtrl = container.read(documentControlProvider.notifier);
    docCtrl.setDocumentNumber('BRI-01');
    docCtrl.setRevisionTag('B');
    docCtrl.setClientName('PT Contoh');
    docCtrl.setPreparedBy('AR');
    docCtrl.setCheckedBy('DS');
    docCtrl.setApprovedBy('LW');

    final chrome = issuableChrome(ref, sheetId: 's1', floorIndex: 0);
    // Round 13 — the project-wide document number PREFIXES the derived
    // per-sheet code (never one number on every sheet).
    expect(chrome.drawingNumber, 'BRI-01-M-101');
    expect(chrome.revisionNumber, 'B');
    expect(chrome.clientName, 'PT Contoh');
    expect(chrome.drawnBy, 'AR');
    expect(chrome.checkedBy, 'DS');
    expect(chrome.approvedBy, 'LW');
    // The app formats today's date (the engine never reads the clock).
    expect(chrome.dateString, today());
  });

  testWidgets(
    'issuableChrome leaves unset document-control fields null (rows omitted)',
    (tester) async {
      final (ref, _) = await harness(tester);
      final chrome = issuableChrome(ref, sheetId: 's1', floorIndex: 0);
      // N19: the drawing NUMBER is always DERIVED (never blank) — with no rail
      // position (this bare harness loads no sheets) it falls back to index 1 ⇒
      // the mechanical plan band M-101. Every OTHER unset field stays null so its
      // title-block row is omitted.
      expect(chrome.drawingNumber, 'M-101');
      expect(chrome.revisionNumber, isNull);
      expect(chrome.clientName, isNull);
      expect(chrome.drawnBy, isNull);
      expect(chrome.checkedBy, isNull);
      expect(chrome.approvedBy, isNull);
      // The date is always stamped — an issued drawing carries its issue date.
      expect(chrome.dateString, today());
    },
  );

  testWidgets('the calc-report data carries the document-control revisions', (
    tester,
  ) async {
    final (ref, container) = await harness(tester);
    container
        .read(documentControlProvider.notifier)
        .addRevision('2026-07-01', 'First issue');
    container
        .read(documentControlProvider.notifier)
        .addRevision('2026-07-02', 'Client comments');

    final data = buildMechanicalReportData(ref);
    expect(data.revisions, hasLength(2));
    expect(data.revisions.first.date, '2026-07-01');
    expect(data.revisions.first.description, 'First issue');
    expect(data.revisions.last, isA<Revision>());
    expect(data.revisions.last.date, '2026-07-02');
  });

  testWidgets('wiring-6: the calc-report data carries the per-run sizing-basis '
      'schedule (one row per sized edge, real length)', (tester) async {
    final (ref, container) = await harness(tester);
    container
        .read(projectControllerProvider.notifier)
        .setCalibration('s1', const ScaleCalibration(0.02));
    final n = container.read(networkControllerProvider.notifier);
    n.setService(ServiceType.coldWater);
    n.setTool(DrawTool.drawRun);
    n.placeRunPoint('s1', 0, const Offset(0, 0));
    n.placeRunPoint('s1', 0, const Offset(1000, 0)); // 1000 px × 0.02 = 20 m

    final sized = container.read(sizingProvider);
    expect(sized, hasLength(1));
    final data = buildMechanicalReportData(ref);
    expect(data.runSchedule, hasLength(sized.length));
    expect(data.runSchedule.single.service, ServiceType.coldWater);
    // The MD and PDF share ONE block list, so both carry the section.
    final blocks = buildCalcReportBlocks(data);
    expect(
      blocks.whereType<RptHeading>().map((h) => h.text).join('|'),
      contains('Run / riser schedule'),
    );
  });

  testWidgets(
    'wiring-2: the schedule FP-01 motor is the NFPA 20 selected motor',
    (tester) async {
      final (ref, container) = await harness(tester);
      // Round 15 — the fire pump exists only once a fire service is drawn.
      drawFireHydrantRun(container);
      final rating = container.read(firePumpRatingProvider);
      final rows = gatherEquipmentScheduleData(ref).pumps;
      final fp = rows.singleWhere((p) => p.tag == 'FP-01');
      expect(fp.duty.selectedMotor.watts, rating.selectedMotor.watts);
    },
  );

  testWidgets(
    'drafting-7: the schedule keys pump rows by the SAME stable tag the plan '
    'prints beside each drawn pump',
    (tester) async {
      final (ref, container) = await harness(tester);
      NetNode pump(String id, double x) => NetNode(
        id: id,
        sheetId: 's1',
        x: x,
        y: 0,
        floorIndex: 0,
        role: NodeRole.plant,
        component: NodeComponent.pump,
      );
      NetNode tap(String id, double x) => NetNode(
        id: id,
        sheetId: 's1',
        x: x,
        y: 100,
        floorIndex: 0,
        role: NodeRole.fixture,
      );
      final net = Network(
        nodes: [pump('pw', 0), tap('tw', 0), pump('pf', 400), tap('tf', 400)],
        edges: const [
          NetEdge(
            id: 'ew',
            fromId: 'pw',
            toId: 'tw',
            service: ServiceType.coldWater,
          ),
          NetEdge(
            id: 'ef',
            fromId: 'pf',
            toId: 'tf',
            service: ServiceType.fireHydrant,
          ),
        ],
      );
      container.read(networkControllerProvider.notifier).loadNetwork(net);
      final tags = equipmentNodeTags(net);
      // Two drawn pumps ⇒ P-01 (domestic) and P-02 (fire) on the plan.
      expect(tags['pw'], isNotNull);
      expect(tags['pf'], isNotNull);
      expect(tags['pw'], isNot(tags['pf']));
      final pumps = gatherEquipmentScheduleData(ref).pumps;
      final fire = pumps.singleWhere((p) => p.service == 'Fire standpipe pump');
      // The fire-pump row prints the fire-service pump's PLAN tag, not a fixed
      // 'FP-01' that matches nothing drawn.
      expect(fire.tag, tags['pf']);
      container.read(statusMessageProvider.notifier).clear();
    },
  );

  testWidgets(
    'R4: an UNPIPED fire pump never steals the domestic row tag (both picks '
    'need a positive service match)',
    (tester) async {
      final (ref, container) = await harness(tester);
      NetNode pump(String id, double x) => NetNode(
        id: id,
        sheetId: 's1',
        x: x,
        y: 0,
        floorIndex: 0,
        role: NodeRole.plant,
        component: NodeComponent.pump,
      );
      // The unconnected fire pump PRECEDES the piped booster in node order.
      final net = Network(
        nodes: [
          pump('pf', 400),
          pump('pw', 0),
          const NetNode(
            id: 'tw',
            sheetId: 's1',
            x: 0,
            y: 100,
            floorIndex: 0,
            role: NodeRole.fixture,
          ),
        ],
        edges: const [
          NetEdge(
            id: 'ew',
            fromId: 'pw',
            toId: 'tw',
            service: ServiceType.coldWater,
          ),
        ],
      );
      // Upfeed + calibrated so the booster's run sizes and its duty solves.
      container.read(feedStrategyProvider.notifier).set(FeedStrategy.upfeed);
      container
          .read(projectControllerProvider.notifier)
          .setCalibration('s1', const ScaleCalibration(0.02));
      // Round 15 — a (separate) hydrant run so the standpipe fire pump row
      // exists; the drawn fire pump `pf` stays UNPIPED.
      container
          .read(networkControllerProvider.notifier)
          .loadNetwork(withFireHydrantRun(net));
      final tags = equipmentNodeTags(net);
      final pumps = gatherEquipmentScheduleData(ref).pumps;
      final domestic = pumps.singleWhere(
        (p) => p.service == 'Domestic water supply',
      );
      final fire = pumps.singleWhere((p) => p.service == 'Fire standpipe pump');
      // The domestic row prints the PIPED booster's plan tag, never the
      // unpiped fire pump's.
      expect(domestic.tag, tags['pw']);
      expect(domestic.tag, isNot(tags['pf']));
      // The unpiped pump matches neither pick ⇒ the fixed fallback tag.
      expect(fire.tag, 'FP-01');
      container.read(statusMessageProvider.notifier).clear();
    },
  );

  testWidgets(
    'breakerIcuKaByPanel maps every solved panel to a positive Icu (kA) '
    'from the fault study',
    (tester) async {
      final (ref, container) = await harness(tester);
      // A2: the sample switchboard is no longer auto-seeded — load it explicitly
      // so the fault study has panels to map.
      container
          .read(electricalProjectProvider.notifier)
          .setProject(sampleElectricalProject());
      final result = container.read(electricalResultProvider);
      expect(
        result.order,
        isNotEmpty,
        reason: 'the sample electrical project must carry panels',
      );

      final map = breakerIcuKaByPanel(ref);
      final fault = container.read(electricalAdvancedProvider).fault;
      for (final id in result.order) {
        final panelFault = fault.panels[id];
        if (panelFault == null) continue; // not studied ⇒ honestly absent
        // Forwarded value = the CHOSEN breaking-capacity rating (incomerKa),
        // NOT the raw prospective fault magnitude.
        expect(map[id], panelFault.incomerKa);
        expect(map[id], greaterThan(0));
      }
      expect(map, isNotEmpty);
    },
  );

  testWidgets(
    'the issued riser set lists the drawn SYSTEMS once, in slot order',
    (tester) async {
      final (ref, container) = await harness(tester);
      // Drainage drawn before cold water — the set order must still be the
      // slot order (clean water M-201 first), one schematic per system
      // (consultant-draft round M).
      const net = Network(
        nodes: [
          NetNode(id: 'a', sheetId: 's1', x: 0, y: 0, floorIndex: 0),
          NetNode(id: 'b', sheetId: 's1', x: 10, y: 0, floorIndex: 0),
          NetNode(id: 'c', sheetId: 's1', x: 0, y: 10, floorIndex: 0),
        ],
        edges: [
          NetEdge(
            id: 'e1',
            fromId: 'a',
            toId: 'b',
            service: ServiceType.drainage,
          ),
          NetEdge(
            id: 'e2',
            fromId: 'a',
            toId: 'c',
            service: ServiceType.coldWater,
          ),
          NetEdge(
            id: 'e3',
            fromId: 'b',
            toId: 'c',
            service: ServiceType.drainage,
          ),
        ],
      );
      container.read(networkControllerProvider.notifier).loadNetwork(net);
      expect(riserSystemsPresent(net), [
        RiserSystem.cleanWater,
        RiserSystem.wasteVent,
      ]);
      await tester.pump();
      final headers = issuedMechanicalRiserHeaders(ref);
      expect([for (final h in headers) h.system],
          [RiserSystem.cleanWater, RiserSystem.wasteVent]);
      expect([for (final h in headers) h.number], ['M-201', 'M-202']);
      expect([for (final h in headers) h.fileSuffix],
          ['m201-CW-riser-sld', 'm202-DWV-riser-sld']);
      // A network with no edges issues no riser schematic.
      expect(riserSystemsPresent(const Network(nodes: [], edges: [])), isEmpty);
    },
  );

  testWidgets('buildLiveRiserSheet carries the B1 canvas-parity extras (equipment '
      'detail suffix + KETERANGAN notes + detail callouts)', (tester) async {
    final (ref, container) = await harness(tester);
    // A roof tank with a REAL stored capacity feeding a ground-floor main that
    // ALSO carries a water meter + a PRV — the exported sheet must carry at
    // least what the Auto canvas draws, and the G7-gated valve callouts only
    // ride when the drawn network actually has those devices.
    const net = Network(
      nodes: [
        NetNode(
          id: 'rt',
          sheetId: 's1',
          x: 0,
          y: 0,
          floorIndex: 1,
          role: NodeRole.plant,
          component: NodeComponent.roofTank,
          tankCapacityLitres: 5000,
        ),
        NetNode(id: 'm', sheetId: 's1', x: 0, y: 100, floorIndex: 0),
        NetNode(
          id: 'wm',
          sheetId: 's1',
          x: 40,
          y: 100,
          floorIndex: 0,
          component: NodeComponent.waterMeter,
        ),
        NetNode(
          id: 'prv',
          sheetId: 's1',
          x: 80,
          y: 100,
          floorIndex: 0,
          component: NodeComponent.prv,
        ),
      ],
      edges: [
        NetEdge(
          id: 'r1',
          fromId: 'rt',
          toId: 'm',
          service: ServiceType.coldWater,
          kind: EdgeKind.riser,
        ),
        NetEdge(
          id: 'em',
          fromId: 'm',
          toId: 'wm',
          service: ServiceType.coldWater,
        ),
        NetEdge(
          id: 'ep',
          fromId: 'm',
          toId: 'prv',
          service: ServiceType.coldWater,
        ),
      ],
    );
    container.read(networkControllerProvider.notifier).loadNetwork(net);
    final sheet = buildLiveRiserSheet(ref, null);
    final labels = sheet.prims
        .whereType<SldLabel>()
        .map((l) => l.text)
        .join('\n');
    // Equipment detail suffix from the live node value (5000 L => 5 m3), led
    // by the SAME stable tag the plan + schedule print (drafting-7).
    expect(
      labels,
      // Round N-3 — a bilingual set's node words are Indonesian.
      contains('${equipmentNodeTags(net)['rt']!} Tangki atap · 5 m3'),
    );
    // The KETERANGAN system-notes block echoes the live feed strategy.
    expect(labels, contains('KETERANGAN'));
    expect(labels, contains('Suplai:'));
    // The G7-gated H101 detail callouts ride the export when the devices exist.
    expect(labels, contains('DETAIL METER AIR'));
    expect(labels, contains('DETAIL SET PRV'));
    expect(labels, contains('TANGKI ATAP 5 m3'));
  });

  testWidgets(
    'the riser drawing-set export routes through the shared zero-length '
    'guard (blocks + raises loadError, no success pill)',
    (tester) async {
      final (ref, container) = await harness(tester);
      // A run on the UNCALIBRATED demo sheet sizes to ZERO length, so the
      // shared export gate must fire before any file dialog.
      const net = Network(
        nodes: [
          NetNode(id: 'na', sheetId: 's1', x: 0, y: 0, floorIndex: 0),
          NetNode(id: 'nb', sheetId: 's1', x: 100, y: 0, floorIndex: 0),
        ],
        edges: [
          NetEdge(
            id: 'e1',
            fromId: 'na',
            toId: 'nb',
            service: ServiceType.coldWater,
          ),
        ],
      );
      container.read(networkControllerProvider.notifier).loadNetwork(net);
      await tester.pump();
      expect(container.read(loadErrorProvider), isNull);

      await exportMechanicalRiserSetPdf(ref, null);
      await tester.pump();

      final err = container.read(loadErrorProvider);
      expect(err, isNotNull);
      expect(err, contains('zero length'));
      expect(err, contains('riser drawing set'));
      expect(container.read(statusMessageProvider), isNull);
    },
  );

  // ── D6/D5: floor-grouped BOM CSV + joined cut-plan columns ─────────────────
  //
  // bomCsvWithCutPlan is a pure seam (no widget needed): a floor-grouped BOM
  // (built with groupByFloor:true) joined with the pipeCutPlan output.
  //
  // BOM (hand-built, already sorted):
  //   coldWater run  floor 0 (human 1) DN25  5.00 m ×1
  //   coldWater run  floor 1 (human 2) DN25  3.00 m ×1
  //   coldWater riser (null floor)      DN50  3.50 m ×1
  //
  // Cut plan for (coldWater, DN25): stock 4.0 m, fullBars 2, one packed bar
  // holding a 1.0 m remainder, requiredM 9.0.
  //   totalBars     = 2 + 1                 = 3
  //   purchasedM    = 3 × 4.0               = 12.0 m
  //   wasteM        = 12.0 − 9.0            = 3.0 m
  //   wastePercent  = 100 × 3.0 / 12.0      = 25.0 %
  // No plan entry for DN50 (a riser-only size — excluded from the chains).
  test('bomCsvWithCutPlan: floor column + cut-plan columns joined per '
      '(service, DN), emitted once, empty when no plan entry', () {
    final bom = [
      BomLine(
        service: ServiceType.coldWater,
        kind: EdgeKind.run,
        diameterMm: 25,
        tag: 'CW-F1',
        totalLength: const Length(5.0),
        segmentCount: 1,
        floorIndex: 0,
      ),
      BomLine(
        service: ServiceType.coldWater,
        kind: EdgeKind.run,
        diameterMm: 25,
        tag: 'CW-F2',
        totalLength: const Length(3.0),
        segmentCount: 1,
        floorIndex: 1,
      ),
      const BomLine(
        service: ServiceType.coldWater,
        kind: EdgeKind.riser,
        diameterMm: 50,
        tag: 'CW-R1',
        totalLength: Length(3.5),
        segmentCount: 1,
      ),
    ];
    final cutPlan = [
      const PipeCutGroup(
        service: ServiceType.coldWater,
        diameterMm: 25,
        stockLengthM: 4.0,
        plan: StockCutPlan(
          stockLengthM: 4.0,
          fullBars: 2,
          packedBars: [
            CutBar([1.0]),
          ],
          requiredM: 9.0,
        ),
      ),
    ];

    final lines = bomCsvWithCutPlan(bom, cutPlan).trim().split('\n');
    // N13: a tag column sits right after kind (run → CW-F<floor>, riser → CW-R1).
    //
    // RE-DERIVED 2026-07-30 (audit R2): the takeoff columns are now the engine's
    // own `bomToCsv` verbatim, so the pipe-implying `nominal_dn_mm` became the
    // neutral `nominal_size_mm` and a `material` column follows it (this
    // fixture's hand-built lines set no material ⇒ the cell is empty, which is
    // itself the honest rendering). The three cut-plan columns are unchanged
    // and still trail every row. Column count 10 → 11.
    expect(
      lines.first,
      'service,kind,tag,floor,nominal_size_mm,material,length_m,segments,'
      'stock_length_m,bars_purchased,waste_pct',
    );
    // First DN25 run row carries the plan; the 1-based floor is 1.
    expect(lines[1], 'coldWater,run,CW-F1,1,25,,5.00,1,4.0,3,25.0');
    // Second DN25 row (same group) leaves the plan columns EMPTY (sum-safe).
    expect(lines[2], 'coldWater,run,CW-F2,2,25,,3.00,1,,,');
    // The riser: its stack tag CW-R1, null floor → empty, and no plan entry →
    // empty plan columns.
    expect(lines[3], 'coldWater,riser,CW-R1,,50,,3.50,1,,,');
  });

  // ── D1: the typeset-PDF report seams (Wave 4) ──────────────────────────────
  //
  // The full export fns pop the OS file picker (no platform in a headless
  // test), so — exactly as the existing seam tests do — these pin the APP
  // GATHER + assembly the export fn runs internally: the live report data +
  // the embedded figure(s) rendered by `reportBlocksToPdf`. A conforming PDF
  // begins with the `%PDF` magic.
  String magic(List<int> bytes) => latin1.decode(bytes.sublist(0, 4));

  testWidgets(
    'the calc-report PDF seam renders %PDF bytes with the riser figure '
    'appended',
    (tester) async {
      final (ref, container) = await harness(tester);
      // A roof-tank riser so the embedded figure has real prims (mirrors the
      // buildLiveRiserSheet parity test).
      const net = Network(
        nodes: [
          NetNode(
            id: 'rt',
            sheetId: 's1',
            x: 0,
            y: 0,
            floorIndex: 1,
            role: NodeRole.plant,
            component: NodeComponent.roofTank,
            tankCapacityLitres: 5000,
          ),
          NetNode(id: 'm', sheetId: 's1', x: 0, y: 100, floorIndex: 0),
        ],
        edges: [
          NetEdge(
            id: 'r1',
            fromId: 'rt',
            toId: 'm',
            service: ServiceType.coldWater,
            kind: EdgeKind.riser,
          ),
        ],
      );
      container.read(networkControllerProvider.notifier).loadNetwork(net);

      final data = buildMechanicalReportData(ref);
      final blocks = [
        ...buildCalcReportBlocks(data),
        RptFigure(
          buildLiveRiserSheet(ref, null),
          caption: 'Mechanical riser single-line diagram',
        ),
      ];
      // The riser figure is the LAST block (appended after the report body).
      expect(blocks.last, isA<RptFigure>());
      final bytes = reportBlocksToPdf(
        blocks,
        docTitle: 'MEP Calculation Report',
        projectName: 'P',
        standardsLine: '${data.standardsName} (${data.standardsRevision})',
      );
      expect(magic(bytes), '%PDF');
      expect(bytes.length, greaterThan(1000));
    },
  );

  testWidgets(
    'the unified-MEP PDF seam renders %PDF bytes with BOTH single-line '
    'figures appended',
    (tester) async {
      final (ref, container) = await harness(tester);
      // A2: seed the sample switchboard so the unified report carries an
      // electrical body + single-line figure.
      container
          .read(electricalProjectProvider.notifier)
          .setProject(sampleElectricalProject());
      expect(
        container.read(electricalResultProvider).order,
        isNotEmpty,
        reason: 'the sample electrical project must carry panels',
      );

      final mechanical = buildMechanicalReportData(ref);
      final electrical = buildElectricalReportData(ref);
      final blocks = [
        ...buildMepUnifiedReportBlocks(
          mechanical: mechanical,
          electrical: electrical,
          compliance: buildComplianceSummary(ref),
        ),
        const RptHeading(1, 'Drawings'),
        RptFigure(
          buildLiveRiserSheet(ref, null),
          caption: 'Mechanical riser single-line diagram',
        ),
        RptFigure(
          buildElectricalSld(
            project: container.read(electricalProjectProvider),
            result: container.read(electricalResultProvider),
            breakerIcuKaByPanelId: breakerIcuKaByPanel(ref),
          ),
          caption: 'Electrical single-line diagram',
        ),
      ];
      // Two figures ride the PDF — the mechanical riser + the electrical SLD.
      expect(blocks.whereType<RptFigure>().length, 2);
      final bytes = reportBlocksToPdf(
        blocks,
        docTitle: 'MEP Building-Services Report',
        projectName: 'P',
      );
      expect(magic(bytes), '%PDF');
    },
  );

  testWidgets('the equipment-schedule PDF seam renders %PDF bytes', (
    tester,
  ) async {
    final (ref, _) = await harness(tester);
    final data = gatherEquipmentScheduleData(ref);
    final bytes = reportBlocksToPdf(
      buildEquipmentScheduleBlocks(data),
      docTitle: 'Equipment Schedule',
      projectName: 'P',
    );
    expect(magic(bytes), '%PDF');
  });

  // ── D5: the equipment-schedule CSV sibling (Wave 4) ────────────────────────
  testWidgets(
    'the equipment-schedule CSV seam emits the header row + one line per '
    'scheduled item',
    (tester) async {
      final (ref, container) = await harness(tester);
      // A2: seed the sample switchboard so the schedule has electrical panels.
      container
          .read(electricalProjectProvider.notifier)
          .setProject(sampleElectricalProject());
      expect(
        container.read(electricalResultProvider).order,
        isNotEmpty,
        reason: 'the sample electrical project must carry panels',
      );
      final data = gatherEquipmentScheduleData(ref);
      final rows = buildEquipmentScheduleRows(data);
      expect(
        rows,
        isNotEmpty,
        reason: 'the sample project schedules at least the electrical panels',
      );

      final csv = equipmentScheduleToCsv(rows);
      expect(csv, isNotEmpty);
      final lines = csv.trim().split('\n');
      expect(lines.first, 'tag,category,service,duty,size,model_spec,qty');
      // Header + one line per scheduled row.
      expect(lines.length, rows.length + 1);
    },
  );

  // ── J3: equipment-schedule AHU tags are STABLE across a room deletion ───────
  testWidgets(
    'J3: deleting a middle room never renumbers another room\'s AHU tag',
    (tester) async {
      final (ref, container) = await harness(tester);
      // Calibrate a sheet so every room's air sizing resolves (100 px = 1 m).
      const sheetId = 's1';
      container
          .read(projectControllerProvider.notifier)
          .setCalibration(sheetId, const ScaleCalibration(0.01));
      final roomsCtrl = container.read(roomAreasProvider.notifier);
      // Three sized rooms (ids r0, r1, r2 → 'Room 1/2/3').
      for (var i = 0; i < 3; i++) {
        roomsCtrl.add(
          sheetId: sheetId,
          floorIndex: 0,
          ax: 0,
          ay: 0,
          bx: 500,
          by: 500,
        );
      }
      final rooms = container.read(roomAreasProvider);
      expect(rooms, hasLength(3));

      // Rev A: capture each room's AHU tag, keyed by its (stable) name.
      Map<String, String> ahuTags() => {
        for (final f in gatherEquipmentScheduleData(
          ref,
        ).fans.where((f) => f.airHandling))
          f.service: f.tag!,
      };
      final revA = ahuTags();
      expect(revA, {
        'Room 1': 'AHU-01',
        'Room 2': 'AHU-02',
        'Room 3': 'AHU-03',
      });

      // Delete the MIDDLE room (Room 2 / id r1) and regenerate.
      roomsCtrl.removeById(rooms[1].id);
      final revB = ahuTags();

      // The surviving rooms keep their exact tags — Room 3 stays AHU-03 (the old
      // positional counter would have silently renumbered it to AHU-02).
      expect(revB['Room 1'], revA['Room 1']);
      expect(revB['Room 3'], revA['Room 3']);
      expect(revB, {'Room 1': 'AHU-01', 'Room 3': 'AHU-03'});
    },
  );

  // ── N23: the entered model/spec threads through by TAG ─────────────────────
  testWidgets(
    'N23: gatherEquipmentScheduleData threads an entered model/spec through '
    'to its schedule row by the equipment tag',
    (tester) async {
      final (ref, container) = await harness(tester);
      // Calibrate a sheet so the room's AHU sizing resolves (100 px = 1 m) and
      // synthesises the stable tag "AHU-01".
      const sheetId = 's1';
      container
          .read(projectControllerProvider.notifier)
          .setCalibration(sheetId, const ScaleCalibration(0.01));
      container
          .read(roomAreasProvider.notifier)
          .add(sheetId: sheetId, floorIndex: 0, ax: 0, ay: 0, bx: 500, by: 500);

      // No spec entered yet ⇒ the row still carries the engine's own '—'.
      final before = buildEquipmentScheduleRows(
        gatherEquipmentScheduleData(ref),
      ).firstWhere((r) => r.tag == 'AHU-01');
      expect(before.modelSpec, '—');

      // Enter a spec keyed by that exact tag.
      container
          .read(equipmentModelSpecProvider.notifier)
          .setSpec('AHU-01', 'Daikin FXAQ25AVM');

      final data = gatherEquipmentScheduleData(ref);
      final item = data.fans.firstWhere((f) => f.tag == 'AHU-01');
      expect(item.modelSpec, 'Daikin FXAQ25AVM');
      final row = buildEquipmentScheduleRows(
        data,
      ).firstWhere((r) => r.tag == 'AHU-01');
      expect(row.modelSpec, 'Daikin FXAQ25AVM');

      // Clearing the field (empty string) removes the override — back to '—'.
      container.read(equipmentModelSpecProvider.notifier).setSpec('AHU-01', '');
      final cleared = buildEquipmentScheduleRows(
        gatherEquipmentScheduleData(ref),
      ).firstWhere((r) => r.tag == 'AHU-01');
      expect(cleared.modelSpec, '—');
    },
  );

  // ── N22 (app half): source apparatus reaches the gathered schedule data ────
  testWidgets(
    'N22 app half: the electrical project (transformer/genset/capacitor '
    'bank) is threaded into EquipmentScheduleData so the schedule can '
    'tabulate the source apparatus',
    (tester) async {
      final (ref, container) = await harness(tester);
      final project = ElectricalProject(
        transformerKva: ApparentPower.kilovoltAmperes(630),
        capacitorBankKvar: 50,
        sources: ElectricalSources(
          generator: GeneratorSource(kva: ApparentPower.kilovoltAmperes(40)),
        ),
      );
      container.read(electricalProjectProvider.notifier).setProject(project);

      final data = gatherEquipmentScheduleData(ref);
      expect(data.electricalProject, same(project));

      final rows = buildEquipmentScheduleRows(data);
      final tx = rows.firstWhere(
        (r) => r.category == EquipmentCategory.transformer,
      );
      expect(tx.duty, contains('630'));
      final gen = rows.firstWhere(
        (r) => r.category == EquipmentCategory.generator,
      );
      expect(gen.duty, contains('40'));
      final cb = rows.firstWhere(
        (r) => r.category == EquipmentCategory.capacitorBank,
      );
      expect(cb.duty, contains('50'));
    },
  );
}
