// Consultant-draft round H (2026-11-28) — sheet fill and layout of the
// issued plans: the largest scale from 1 : 50 that fits the viewport, the
// drawing centred in it, legend / notes / scale bar (+ key table) in a
// right-hand strip above the title block, a vector background fitted by its
// drawn extent, the background clipped into each detail window (PDF and DXF
// together), the electrical layout DXF's north arrow, and no lone break mark
// on a window a run only grazes.
import 'dart:convert';

import 'package:mechx_engine/electrical/geo_length.dart' show LayoutPos;
import 'package:mechx_engine/electrical/model.dart';
import 'package:mechx_engine/geometry/dxf_drawing.dart';
import 'package:mechx_engine/network/network.dart';
import 'package:mechx_engine/report/drawing_chrome.dart';
import 'package:mechx_engine/report/dxf_export.dart';
import 'package:mechx_engine/report/electrical_plan_export.dart';
import 'package:mechx_engine/report/plan_annotation_layout.dart'
    show PlanSheetPlot;
import 'package:mechx_engine/report/plan_detail.dart';
import 'package:mechx_engine/report/plan_detail_sheet.dart';
import 'package:mechx_engine/report/plan_pdf_export.dart';
import 'package:mechx_engine/sizing/network_sizing.dart';
import 'package:mechx_engine/units.dart';
import 'package:test/test.dart';

const _mpp = 0.01; // 1 sheet px = 10 mm

Network _net(double w, double h) => Network(nodes: [
      const NetNode(id: 'a', sheetId: 's', x: 0, y: 0, floorIndex: 0),
      NetNode(id: 'b', sheetId: 's', x: w, y: 0, floorIndex: 0),
      NetNode(id: 'c', sheetId: 's', x: w, y: h, floorIndex: 0),
    ], edges: const [
      NetEdge(id: 'e1', fromId: 'a', toId: 'b', service: ServiceType.coldWater),
      NetEdge(id: 'e2', fromId: 'b', toId: 'c', service: ServiceType.coldWater),
    ]);

const _sizing = {
  'e1': EdgeSizing(
      edgeId: 'e1',
      service: ServiceType.coldWater,
      flow: FlowRate(0.001),
      diameter: Diameter(0.025),
      velocity: Velocity(1)),
  'e2': EdgeSizing(
      edgeId: 'e2',
      service: ServiceType.coldWater,
      flow: FlowRate(0.001),
      diameter: Diameter(0.025),
      velocity: Velocity(1)),
};

DrawingChrome _chrome({bool issued = true}) => DrawingChrome(
      drawingNumber: 'M-101',
      drawingTitle: 'DENAH / PLAN - LANTAI 1',
      legendServices: const [ServiceType.coldWater],
      legendNotes: const [
        'Kemiringan pipa buangan: <= DN65 min 1:50, DN75-150 min 1:100, '
            'selainnya 1:100',
      ],
      sheetIndex: 1,
      sheetTotal: 1,
      issuedLayout: issued,
    );

PlanSheetPlot _plot(Network net, {bool issued = true, PlanUnderlay? u}) =>
    planSheetPlot(
      net: net,
      sheetId: 's',
      floorIndex: 0,
      projectName: 'P',
      sheetName: 'Lantai 1',
      dateString: '2026-11-28',
      chrome: _chrome(issued: issued),
      metersPerPixel: _mpp,
      underlay: u,
    )!;

const _pageW = 1190.55, _pageH = 841.89, _margin = 48.0;
const _stripX0 = _pageW - _margin - kSheetStripW;

void main() {
  group('scale and viewport', () {
    test('a small plan prints at 1 : 50, never 1 : 20, centred', () {
      final p = _plot(_net(300, 200));
      expect(p.scaleDenominator, 50);
      // Legacy layout: the same plan snaps to 1 : 20.
      expect(_plot(_net(300, 200), issued: false).scaleDenominator, 20);
      // Centred in the viewport left of the strip (full frame height).
      final f = p.frame!;
      final w = 300 * f.scale, h = 200 * f.scale;
      const vx0 = _margin, vx1 = _stripX0 - kSheetStripGap;
      expect(f.offX - vx0, closeTo(vx1 - (f.offX + w), 1e-6));
      const top = _pageH - _margin;
      final drawnTop = f.ty(0), drawnBottom = f.ty(200);
      expect(top - drawnTop, closeTo(drawnBottom - _margin, 1e-6));
      expect(drawnTop - drawnBottom, closeTo(h, 1e-6));
    });

    test('the LARGEST rung that fits: 1 : 150 fits, 1 : 100 does not', () {
      // Round N-6 — the issued ladder gained the local-practice 1 : 150.
      // Viewport: (1190.55 - 48 - 190 - 8 - 48) pt = 896.55 pt = 316.3 mm
      // wide, (841.89 - 2 x 48) pt = 263.1 mm high, less the 7.5 mm fit
      // margin each side (kIssuedPlanFitMarginPt) = 301.3 x 248.1 mm.
      // 40 m x 20 m: at 1 : 100 it is 400 mm wide (> 301.3); at 1 : 150
      // 266.7 x 133.3 mm (fits) — it used to drop to 1 : 200.
      final p = _plot(_net(4000, 2000));
      expect(p.scaleDenominator, 150);
      const fitMm = kIssuedPlanFitMarginPt * 25.4 / 72;
      const viewW =
          (_stripX0 - kSheetStripGap - _margin) * 25.4 / 72 - 2 * fitMm;
      const viewH = (_pageH - 2 * _margin) * 25.4 / 72 - 2 * fitMm;
      expect(40000 / 150, lessThanOrEqualTo(viewW));
      expect(20000 / 150, lessThanOrEqualTo(viewH));
      expect(40000 / 100, greaterThan(viewW));
    });

    test('a 50 m plan stays at 1 : 200 (333 mm > the viewport at 1 : 150)',
        () {
      // 50 m at 1 : 150 = 333.3 mm > 301.3 mm; at 1 : 200 250 mm fits.
      final p = _plot(_net(5000, 2000));
      expect(p.scaleDenominator, 200);
      // The legacy (non-issued) ladder never plots at 1 : 150.
      expect(kPlanScaleLadder, isNot(contains(150)));
      expect(kIssuedPlanScaleLadder, [50, 100, 150, 200, 250, 500, 1000]);
    });

    test('a vector background joins the fit by what it draws', () {
      // A 2000 x 1400 px sheet whose background draws only a 400 x 300 px
      // building in its corner.
      const drawing = DxfDrawing(polylines: [
        DxfPolyline([
          DxfPoint(100, 1000),
          DxfPoint(500, 1000),
          DxfPoint(500, 1300),
          DxfPoint(100, 1300)
        ], closed: true),
      ], circles: [], arcs: [], bounds: DxfBounds(100, 1000, 500, 1300));
      const u = VectorPlanUnderlay(
          drawing: drawing,
          sheetWidthPx: 2000,
          sheetHeightPx: 1400,
          frame: DxfBounds(0, 0, 2000, 1400));
      expect(planUnderlayDrawnBoundsPx(u),
          (minX: 100.0, minY: 100.0, maxX: 500.0, maxY: 400.0));
      const net = Network(nodes: [
        NetNode(id: 'a', sheetId: 's', x: 150, y: 150, floorIndex: 0),
        NetNode(id: 'b', sheetId: 's', x: 450, y: 150, floorIndex: 0),
      ], edges: const [
        NetEdge(
            id: 'e1', fromId: 'a', toId: 'b', service: ServiceType.coldWater),
      ]);
      // Issued: fitted to 4 m x 3 m (1 : 50); legacy: the whole 20 m frame.
      expect(_plot(net, u: u).scaleDenominator, 50);
      expect(_plot(net, u: u, issued: false).scaleDenominator,
          greaterThan(50));
    });
  });

  group('the right-hand strip', () {
    final pdf = latin1.decode(planToPdf(
      net: _net(300, 200),
      sizing: _sizing,
      edgeLengths: const {'e1': Length(3), 'e2': Length(2)},
      sheetId: 's',
      floorIndex: 0,
      projectName: 'P',
      sheetName: 'Lantai 1',
      dateString: '2026-11-28',
      chrome: _chrome(),
      metersPerPixel: _mpp,
    ));

    test('legend heading, notes and scale bar sit in the strip', () {
      final head = RegExp(r'([0-9.]+) ([0-9.]+) Td \(LEGENDA / LEGEND\) Tj')
          .firstMatch(pdf)!;
      expect(double.parse(head.group(1)!), greaterThanOrEqualTo(_stripX0));
      // The long note wraps inside the strip width: every 7 pt line fits.
      for (final m in RegExp(r'BT /F1 7 Tf 0 0 0 rg ([0-9.]+) [0-9.]+ Td '
              r'\((.*?)\) Tj ET')
          .allMatches(pdf)) {
        final x = double.parse(m.group(1)!);
        expect(x, greaterThanOrEqualTo(_stripX0));
        expect(x + helveticaTextWidth(m.group(2)!, 7),
            lessThanOrEqualTo(_pageW - _margin));
      }
      // The scale-bar figure '0' is in the strip too.
      final zero = RegExp(r'([0-9.]+) ([0-9.]+) Td \(0\) Tj').firstMatch(pdf)!;
      expect(double.parse(zero.group(1)!), greaterThan(_stripX0 - 10));
    });

    test('the printed notes are the same lines in PDF and DXF', () {
      final c = _chrome();
      expect(c.printedLegendNotes.length, greaterThan(1));
      final dxf = networkToDxf(
          net: _net(300, 200),
          sizing: _sizing,
          sheetId: 's',
          floorIndex: 0,
          chrome: c,
          metersPerPixel: _mpp,
          projectName: 'P');
      for (final l in c.printedLegendNotes) {
        expect(pdf, contains('($l) Tj'));
        expect(dxf, contains('\n$l\n'));
      }
      // Legacy chrome keeps each note on one line.
      expect(_chrome(issued: false).printedLegendNotes,
          _chrome(issued: false).legendNotes);
    });
  });

  group('detail sheets', () {
    // A window over (100..300) x (100..300) px of a two-run network whose
    // second run only GRAZES the window's right edge.
    const net = Network(nodes: [
      NetNode(id: 'a', sheetId: 's', x: 120, y: 200, floorIndex: 0),
      NetNode(id: 'b', sheetId: 's', x: 280, y: 200, floorIndex: 0),
    ], edges: const [
      NetEdge(id: 'e1', fromId: 'a', toId: 'b', service: ServiceType.coldWater),
    ]);
    const detail = PlanDetailCallout(
        letter: 'A',
        rectPx: (minX: 100, minY: 100, maxX: 300, maxY: 300),
        sheetRef: 'M-501',
        scale: 50);
    const drawing = DxfDrawing(polylines: [
      DxfPolyline([DxfPoint(0, 1250), DxfPoint(2000, 1250)]),
      DxfPolyline([DxfPoint(200, 0), DxfPoint(200, 1400)]),
    ], circles: [], arcs: [], bounds: DxfBounds(0, 0, 2000, 1400));
    const u = VectorPlanUnderlay(
        drawing: drawing,
        sheetWidthPx: 2000,
        sheetHeightPx: 1400,
        frame: DxfBounds(0, 0, 2000, 1400));

    test('the background is clipped into each window, PDF and DXF', () {
      final plot = planDetailSheetPlot(
          net: net,
          sizing: const {},
          edgeLengths: const {},
          sheetId: 's',
          floorIndex: 0,
          metersPerPixel: _mpp,
          details: const [detail],
          areaMm: (minX: 20, minY: 20, maxX: 300, maxY: 250),
          underlay: u);
      final bg = plot.background!;
      final f = plot.details.single.frameMm;
      expect(bg.drawing.polylines, hasLength(2));
      for (final pl in bg.drawing.polylines) {
        for (final pt in pl.points) {
          final (x, y) = bg.toSheetPx(pt.x, pt.y);
          expect(x, inInclusiveRange(f.minX - 1e-6, f.maxX + 1e-6));
          expect(y, inInclusiveRange(f.minY - 1e-6, f.maxY + 1e-6));
        }
      }
      final args = (
        net: net,
        sizing: <String, EdgeSizing>{},
        lengths: <String, Length>{},
      );
      final pdf = latin1.decode(planDetailSheetToPdf(
          net: args.net,
          sizing: args.sizing,
          edgeLengths: args.lengths,
          sheetId: 's',
          floorIndex: 0,
          projectName: 'P',
          sheetName: 'Lantai 1',
          dateString: '2026-11-28',
          metersPerPixel: _mpp,
          details: const [detail],
          chrome: _chrome(),
          underlay: u));
      final dxf = planDetailSheetToDxf(
          net: args.net,
          sizing: args.sizing,
          edgeLengths: args.lengths,
          sheetId: 's',
          floorIndex: 0,
          projectName: 'P',
          sheetName: 'Lantai 1',
          dateString: '2026-11-28',
          metersPerPixel: _mpp,
          details: const [detail],
          chrome: _chrome(),
          underlay: u);
      expect(pdf, contains('0.75 0.75 0.75 RG'));
      expect(dxf, contains('\n$kDxfLayerUnderlay\n'));
      // Without a background neither format carries one.
      final bare = planDetailSheetToDxf(
          net: args.net,
          sizing: args.sizing,
          edgeLengths: args.lengths,
          sheetId: 's',
          floorIndex: 0,
          projectName: 'P',
          sheetName: 'Lantai 1',
          dateString: '2026-11-28',
          metersPerPixel: _mpp,
          details: const [detail],
          chrome: _chrome());
      expect(bare, isNot(contains('\n$kDxfLayerUnderlay\n')));
    });

    test('a run the window only grazes draws no lone break mark', () {
      // The window's view at 1 : 50 is wider than the box; put a second run
      // crossing just inside one corner of that view.
      final probe = planDetailSheetPlot(
          net: net,
          sizing: const {},
          edgeLengths: const {},
          sheetId: 's',
          floorIndex: 0,
          metersPerPixel: _mpp,
          details: const [detail],
          areaMm: (minX: 20, minY: 20, maxX: 300, maxY: 250));
      final clip = probe.details.single.clipPx;
      final graze = Network(nodes: [
        ...net.nodes,
        NetNode(
            id: 'g1',
            sheetId: 's',
            x: clip.maxX - 0.2,
            y: clip.minY - 50,
            floorIndex: 0),
        NetNode(
            id: 'g2',
            sheetId: 's',
            x: clip.maxX + 50,
            y: clip.minY + 0.2,
            floorIndex: 0),
      ], edges: [
        ...net.edges,
        const NetEdge(
            id: 'g', fromId: 'g1', toId: 'g2', service: ServiceType.drainage),
      ]);
      final plot = planDetailSheetPlot(
          net: graze,
          sizing: const {},
          edgeLengths: const {},
          sheetId: 's',
          floorIndex: 0,
          metersPerPixel: _mpp,
          details: const [detail],
          areaMm: (minX: 20, minY: 20, maxX: 300, maxY: 250));
      expect(plot.breakMarks, probe.breakMarks);
      expect(plot.net.edges.length, probe.net.edges.length);
    });
  });

  test('the electrical layout DXF draws the north arrow its PDF has', () {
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
    final chrome = _chrome();
    final dxf = electricalPlanToDxf(
        data: data,
        projectName: 'P',
        sheetName: 'Lantai 1',
        chrome: chrome,
        metersPerPixel: _mpp);
    expect(dxf, contains('\nSOLID\n'));
    expect(dxf, contains('\nN\n'));
    final pdf = latin1.decode(electricalPlanToPdf(
        data: data,
        projectName: 'P',
        sheetName: 'Lantai 1',
        dateString: '2026-11-28',
        chrome: chrome,
        metersPerPixel: _mpp));
    expect(pdf, contains('(N) Tj'));
    // The device legend sits in the right-hand strip.
    final head =
        RegExp(r'([0-9.]+) ([0-9.]+) Td \(LEGENDA / LEGEND\) Tj').firstMatch(pdf)!;
    expect(double.parse(head.group(1)!), greaterThanOrEqualTo(_stripX0));
  });
}
