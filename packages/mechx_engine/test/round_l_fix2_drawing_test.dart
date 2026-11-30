// Round L fix 2 (2026-11-28) — the second review of the square drawing set:
//   * an issued plan keeps 7.5 mm between its fitted extent and the viewport
//     when the scale is chosen (never hard against the frame);
//   * a detail WINDOW (the callout box plus its label pad) cuts no symbol and
//     carries no run along its frame — an edge moves out, or in when the
//     sheet has no room;
//   * a break mark is drawn only where the window really cuts a run;
//   * a near-vertical tag reads bottom-to-top whichever side of vertical its
//     rounding noise falls on;
//   * a plan's several detail sheets are titled `name (i/n)`.
import 'package:mechx_engine/network/network.dart';
import 'package:mechx_engine/report/drawing_chrome.dart';
import 'package:mechx_engine/report/plan_annotation_layout.dart'
    show PlanSheetPlot, kPlanGlyphClearMm;
import 'package:mechx_engine/report/plan_detail.dart';
import 'package:mechx_engine/report/plan_detail_sheet.dart';
import 'package:mechx_engine/report/plan_pdf_export.dart';
import 'package:mechx_engine/report/plan_symbols.dart';
import 'package:mechx_engine/standards/sni.dart' show PlumbingFixture;
import 'package:test/test.dart';

const _mpp = 0.01; // 1 sheet px = 10 mm

const _chrome = DrawingChrome(
  drawingNumber: 'M-101',
  drawingTitle: 'DENAH / PLAN - LANTAI 1',
  legendServices: [ServiceType.coldWater],
  sheetIndex: 1,
  sheetTotal: 1,
  issuedLayout: true,
);

PlanSheetPlot _plot(double wPx, double hPx) => planSheetPlot(
      net: Network(nodes: [
        const NetNode(id: 'a', sheetId: 's', x: 0, y: 0, floorIndex: 0),
        NetNode(id: 'b', sheetId: 's', x: wPx, y: 0, floorIndex: 0),
        NetNode(id: 'c', sheetId: 's', x: wPx, y: hPx, floorIndex: 0),
      ], edges: const [
        NetEdge(
            id: 'e1', fromId: 'a', toId: 'b', service: ServiceType.coldWater),
        NetEdge(
            id: 'e2', fromId: 'b', toId: 'c', service: ServiceType.coldWater),
      ]),
      sheetId: 's',
      floorIndex: 0,
      projectName: 'P',
      sheetName: 'Lantai 1',
      dateString: '2026-11-28',
      chrome: _chrome,
      metersPerPixel: _mpp,
    )!;

void main() {
  group('issued plan fit margin', () {
    // The viewport: the frame left of the right-hand strip.
    //   width  = 1190.55 - 2 x 48 - 190 (strip) - 8 (gap) = 896.55 pt
    //          = 896.55 x 25.4 / 72 = 316.283 mm
    // At 0.01 m/px and 1 : 100 one sheet px plots 0.1 mm.
    const viewWmm = (1190.55 - 2 * 48 - kSheetStripW - kSheetStripGap) *
        25.4 /
        72;

    test('the margin is 7.5 paper mm', () {
      expect(kIssuedPlanFitMarginPt * 25.4 / 72, closeTo(7.5, 1e-12));
    });

    test('an extent 16 mm narrower than the viewport prints at 1 : 100', () {
      // (316.283 - 16) mm wide at 1 : 100 leaves 8 mm each side (>= 7.5).
      final p = _plot((viewWmm - 16) * 10, 500);
      expect(p.scaleDenominator, 100);
      final f = p.frame!;
      const vx0 = 48.0;
      expect((f.offX - vx0) * 25.4 / 72, closeTo(8, 1e-6));
    });

    test('an extent that would fit only hard against the frame drops to '
        'the next rung, 1 : 150', () {
      // (316.283 - 10) mm wide at 1 : 100 would leave 5 mm each side: under
      // the 7.5 mm margin, so the next coarser rung is taken. Round N-6 —
      // that rung is now the local-practice 1 : 150 (was 1 : 200): the
      // extent plots 306.283 x 100 / 150 = 204.2 mm wide there, leaving
      // (316.283 - 204.2) / 2 = 56.0 mm each side (>= 7.5).
      final p = _plot((viewWmm - 10) * 10, 500);
      expect(p.scaleDenominator, 150);
      // The same rule on the height: 841.89 - 96 = 745.89 pt = 263.133 mm.
      const viewHmm = (841.89 - 2 * 48) * 25.4 / 72;
      expect(_plot(500, (viewHmm - 16) * 10).scaleDenominator, 100);
      expect(_plot(500, (viewHmm - 10) * 10).scaleDenominator, 150);
    });
  });

  group('planDetailWindowClear', () {
    const box = (minX: 0.0, minY: 0.0, maxX: 100.0, maxY: 100.0);
    test('outward: a cut symbol is taken in whole', () {
      // A symbol of half-side 5 centred on the right edge: 95..105.
      final r = planDetailWindowClear(box,
          nodesPx: const [(x: 100, y: 50)], nodeRadiusPx: 5, outward: true);
      expect(r, (minX: 0.0, minY: 0.0, maxX: 105.0, maxY: 100.0));
    });

    test('inward: the cut symbol leaves the window, never into keep', () {
      final r = planDetailWindowClear(box,
          nodesPx: const [(x: 100, y: 50)],
          nodeRadiusPx: 5,
          outward: false,
          keep: (minX: 20, minY: 20, maxX: 80, maxY: 80));
      // The right edge steps back to the symbol's near side, 100 - 5 = 95.
      expect(r, (minX: 0.0, minY: 0.0, maxX: 95.0, maxY: 100.0));
      // A symbol that could only be excluded by cutting into keep stays.
      final kept = planDetailWindowClear(box,
          nodesPx: const [(x: 100, y: 50)],
          nodeRadiusPx: 5,
          outward: false,
          keep: (minX: 20, minY: 20, maxX: 97, maxY: 80));
      expect(kept, box);
    });

    test('a run on the frame: out by the clear distance, or in past it', () {
      const runs = [(x1: 100.0, y1: 10.0, x2: 100.0, y2: 90.0)];
      final out = planDetailWindowClear(box,
          nodesPx: const [],
          nodeRadiusPx: 0,
          runsPx: runs,
          runClearPx: 3,
          outward: true);
      expect(out.maxX, 103);
      final inw = planDetailWindowClear(box,
          nodesPx: const [],
          nodeRadiusPx: 0,
          runsPx: runs,
          runClearPx: 3,
          outward: false);
      expect(inw.maxX, 97);
      // A run beside the window with no shared span is ignored.
      final miss = planDetailWindowClear(box,
          nodesPx: const [],
          nodeRadiusPx: 0,
          runsPx: const [(x1: 100.0, y1: 200.0, x2: 100.0, y2: 300.0)],
          runClearPx: 3,
          outward: true);
      expect(miss, box);
    });
  });

  group('detail sheet window', () {
    // Callout box (100..300)^2 at 1 : 50 with 0.01 m/px: 1 px plots 0.2 mm,
    // the 18 mm label pad is 90 px, so the window is (10..390)^2. A symbol's
    // half-side is 7 pt = 2.4694 mm = 12.347 px; the run clear distance
    // 1.5 mm = 7.5 px.
    const detail = PlanDetailCallout(
        letter: 'A',
        rectPx: (minX: 100, minY: 100, maxX: 300, maxY: 300),
        sheetRef: 'M-501',
        scale: 50);
    const rPx = kPlanGlyphClearMm / 0.2;
    Network net({double fx = 395}) => Network(nodes: [
          const NetNode(id: 'a', sheetId: 's', x: 120, y: 200, floorIndex: 0),
          NetNode(
              id: 'w',
              sheetId: 's',
              x: fx,
              y: 200,
              floorIndex: 0,
              role: NodeRole.fixture,
              fixture: PlumbingFixture.lavatory),
        ], edges: const [
          NetEdge(
              id: 'e1', fromId: 'a', toId: 'w', service: ServiceType.coldWater),
        ]);
    PlanDetailSheetPlot plot(Network n,
            {({double minX, double minY, double maxX, double maxY}) area =
                (minX: 20, minY: 20, maxX: 300, maxY: 250),
            List<PlanDetailCallout> details = const [detail]}) =>
        planDetailSheetPlot(
            net: n,
            sizing: const {},
            edgeLengths: const {},
            sheetId: 's',
            floorIndex: 0,
            metersPerPixel: _mpp,
            details: details,
            areaMm: area);

    test('a symbol on the window edge is taken in whole when the sheet has '
        'room', () {
      // Alone on a roomy sheet the detail plots at the largest scale that
      // fits; read its window from a probe, then put a lavatory ON the
      // window's right edge: the edge moves out by the symbol's half-side
      // (2.4694 mm on paper) plus the 4 mm symbol clearance (a break
      // mark's reach), and the frame grows with it.
      final probe = plot(net(fx: 250)).details.single;
      final k = _mpp * 1000 / probe.scaleDenominator; // paper mm per px
      final edge = probe.clipPx.maxX;
      final d = plot(net(fx: edge)).details.single;
      expect(d.scaleDenominator, probe.scaleDenominator);
      const grow = kPlanGlyphClearMm + kPlanDetailSymbolClearMm;
      expect(kPlanDetailSymbolClearMm, 4.0);
      expect(d.clipPx.maxX, closeTo(edge + grow / k, 1e-9));
      expect(d.clipPx.minX, closeTo(probe.clipPx.minX, 1e-9));
      expect(d.frameMm.maxX - probe.frameMm.maxX, closeTo(grow, 1e-9));
    });

    test('with no room on the sheet the edge moves in past the symbol', () {
      // The drawing area is exactly the packed frame (76 mm) and its 16 mm
      // caption: nothing may grow, so the right edge steps back past the
      // lavatory and its 1.5 mm clearance, 395 - (12.347 + 7.5) px, and the
      // lavatory is not drawn in this window.
      final p =
          plot(net(), area: (minX: 20, minY: 20, maxX: 96, maxY: 112));
      final d = p.details.single;
      expect(d.clipPx.maxX, closeTo(395 - rPx - 7.5, 1e-9));
      expect(p.net.nodes.where((n) => n.fixture != null), isEmpty);
      // The run is cut at the new edge: one break mark.
      expect(p.breakMarks, 1);
    });

    test('a run along the window edge comes 1.5 mm inside', () {
      final probe = plot(net(fx: 250)).details.single;
      final k = _mpp * 1000 / probe.scaleDenominator;
      final edge = probe.clipPx.maxX;
      final n = Network(nodes: [
        ...net(fx: 250).nodes,
        NetNode(id: 'p', sheetId: 's', x: edge, y: 100, floorIndex: 0),
        NetNode(id: 'q', sheetId: 's', x: edge, y: 300, floorIndex: 0),
      ], edges: [
        ...net(fx: 250).edges,
        const NetEdge(
            id: 'v', fromId: 'p', toId: 'q', service: ServiceType.drainage),
      ]);
      final d = plot(n).details.single;
      expect(d.clipPx.maxX, closeTo(edge + kPlanDetailRunClearMm / k, 1e-9));
      expect(d.frameMm.maxX - probe.frameMm.maxX,
          closeTo(kPlanDetailRunClearMm, 1e-9));
    });

    test('no break mark at a node inside the window that another detail '
        'owns', () {
      // Detail B's box (320..520) lies wholly right of A's (100..300), so
      // A's window steps back to x = 320 and B's to x = 300. The run a -> b
      // (b at 350, inside B's box) is cut ONCE by each window (A at 320, B
      // at 300) and b -> c lies wholly in B: two break marks in all. Before,
      // A drew the run on to b, which B owns, and marked a break INSIDE its
      // frame there.
      const b = PlanDetailCallout(
          letter: 'B',
          rectPx: (minX: 320, minY: 100, maxX: 520, maxY: 300),
          sheetRef: 'M-501',
          scale: 50);
      const n = Network(nodes: [
        NetNode(id: 'a', sheetId: 's', x: 120, y: 200, floorIndex: 0),
        NetNode(id: 'b', sheetId: 's', x: 350, y: 200, floorIndex: 0),
        NetNode(id: 'c', sheetId: 's', x: 500, y: 200, floorIndex: 0),
      ], edges: [
        NetEdge(
            id: 'e1', fromId: 'a', toId: 'b', service: ServiceType.coldWater),
        NetEdge(
            id: 'e2', fromId: 'b', toId: 'c', service: ServiceType.coldWater),
      ]);
      final p = plot(n, details: const [detail, b]);
      expect(p.details[0].clipPx.maxX, 320);
      expect(p.details[1].clipPx.minX, 300);
      expect(p.breakMarks, 2);
    });
  });

  test('a near-vertical run tag reads bottom-to-top on either side of '
      'vertical', () {
    for (final dx in [0.0, 1e-12, -1e-12]) {
      for (final up in [true, false]) {
        final p = placePlanLabel(
            ax: 100,
            ay: up ? 100 : 300,
            bx: 100 + dx,
            by: up ? 300 : 100,
            text: 'D-L1 - DN40',
            textSize: 9,
            layout: PlanLabelLayout(),
            beyondEnds: false);
        expect(p.angleDeg, closeTo(90, 1e-6), reason: 'dx $dx up $up');
      }
    }
  });

  test('a split pipe-key table numbers its blocks in reading order', () {
    // 15 keys at 9 pt: one block is (15 + 2) x 13.5 + 4.5 = 234 pt tall, an
    // 8-row block 139.5 pt, a 7-row block 126 pt. The 300 pt bounds are cut
    // by an occupied band at y 158..165 (y-up) into a 135 pt top region and
    // a 158 pt bottom one, so the table splits in two; the 8-row block is
    // placed first and only fits in the bottom region, the 7-row block then
    // takes the top one.
    // The keys must still read 1.. in the TOP block.
    final layout = PlanLabelLayout(boxes: [
      (minX: -10, minY: 158, maxX: 500, maxY: 165),
    ]);
    final keys = PlanKeyRegistry();
    for (var i = 1; i <= 15; i++) {
      keys.keyFor('CW-L1 - DN${10 + i} - $i.0 m');
    }
    final t = placePlanKeyTable(layout, keys,
        textSize: 9, bounds: (minX: 0, minY: 0, maxX: 400, maxY: 300))!;
    final title = pipeKeyTableTitle(kDefaultDrawingLanguage);
    final titles = t.texts.where((x) => x.text == title).toList();
    expect(titles, hasLength(2));
    double yOf(String key) => t.texts.firstWhere((x) => x.text == key).y;
    // Key 1 sits in the upper block, key 15 in the lower one, and the keys
    // descend the page in order within and across the blocks.
    expect(yOf('1'), greaterThan(165));
    expect(yOf('15'), lessThan(158));
    final upper = [for (var i = 1; i <= 15; i++) if (yOf('$i') > 165) i];
    expect(upper, [for (var i = 1; i <= upper.length; i++) i]);
    expect(upper.length, 7);
  });

  test('several detail sheets of one plan are titled name (i/n)', () {
    expect(detailSheetTitleName('Lantai 2', 0, 1), 'Lantai 2');
    expect(detailSheetTitleName('Lantai 2', 0, 2), 'Lantai 2 (1/2)');
    expect(detailSheetTitleName('Lantai 2', 1, 2), 'Lantai 2 (2/2)');
  });
}
