// Consultant-draft round K (2026-11-28), stage K-6 — the electrical layout
// carries the sheet's setting-out grid (chain lines + bubbles, the plan's
// own marks) and names its rooms. No dimensions. A sheet without a grid and
// without rooms is byte-identical.
import 'dart:convert';

import 'package:mechx_engine/report/drawing_chrome.dart';
import 'package:mechx_engine/report/electrical_plan_export.dart';
import 'package:mechx_engine/report/plan_setting_out.dart';
import 'package:mechx_engine/report/plan_symbols.dart';
import 'package:test/test.dart';

// The fixture, 0.02 m/px (one px is 20 mm): a board at (200, 200) feeding a
// lighting point at (500, 200) along one route, and a second load at
// (500, 420). Columns A / B at x = 150 / 450, row 1 at y = 150.
const _mpp = 0.02;
const _data = ElectricalPlanData(nodes: [
  ElectricalPlanNode(
      x: 200, y: 200, tag: 'MDP', sub: '63 A', kind: ElectricalPlanNodeKind.panel),
  ElectricalPlanNode(x: 500, y: 200, tag: 'L1', kind: ElectricalPlanNodeKind.load),
  ElectricalPlanNode(x: 500, y: 420, tag: 'S1', kind: ElectricalPlanNodeKind.load),
], routes: [
  ElectricalPlanRoute(x1: 200, y1: 200, x2: 500, y2: 200, label: '6.0 m'),
]);
const _grid = ReferenceGrid(
    columns: [GridAxis('A', 150), GridAxis('B', 450)],
    rows: [GridAxis('1', 150)]);

// A 5.0 m x 3.0 m room below the route, clear of every device:
// (220, 260) - (470, 410) px, net 15.0 m2.
const _room = PlanRoomTag(
    name: 'Panel room', areaM2: 15.0, ax: 220, ay: 260, bx: 470, by: 410);

String _pdf({ReferenceGrid? grid, List<PlanRoomTag> rooms = const []}) =>
    latin1.decode(electricalPlanToPdf(
        data: _data,
        projectName: 'P',
        sheetName: 'Lantai 1',
        dateString: '2026-11-28',
        metersPerPixel: _mpp,
        grid: grid,
        rooms: rooms));

String _dxf({ReferenceGrid? grid, List<PlanRoomTag> rooms = const []}) =>
    electricalPlanToDxf(
        data: _data,
        projectName: 'P',
        sheetName: 'Lantai 1',
        metersPerPixel: _mpp,
        plottedScaleDenominator: electricalPlanPlottedScaleDenominator(
            data: _data,
            projectName: 'P',
            sheetName: 'Lantai 1',
            dateString: '2026-11-28',
            metersPerPixel: _mpp,
            grid: grid),
        grid: grid,
        roomLabels: electricalPlanRoomLabelsPx(
            data: _data,
            projectName: 'P',
            sheetName: 'Lantai 1',
            dateString: '2026-11-28',
            metersPerPixel: _mpp,
            grid: grid,
            rooms: rooms));

List<Map<String, String>> _entities(String dxf) {
  final lines = dxf.split('\n').map((l) => l.trim()).toList();
  final i0 = lines.indexOf('ENTITIES');
  final out = <Map<String, String>>[];
  Map<String, String>? cur;
  for (var i = i0 + 1; i + 1 < lines.length; i += 2) {
    final code = lines[i], value = lines[i + 1];
    if (code == '0') {
      if (value == 'ENDSEC') break;
      cur = {'0': value};
      out.add(cur);
    } else {
      cur?[code] = value;
    }
  }
  return out;
}

void main() {
  group('round K-6 — nothing changes without a grid and without rooms', () {
    test('the PDF and the DXF are byte-identical to a call without them', () {
      final pdf = latin1.decode(electricalPlanToPdf(
          data: _data,
          projectName: 'P',
          sheetName: 'Lantai 1',
          dateString: '2026-11-28',
          metersPerPixel: _mpp));
      expect(_pdf(), pdf);
      expect(_pdf(grid: const ReferenceGrid()), pdf);
      final dxf = electricalPlanToDxf(
          data: _data,
          projectName: 'P',
          sheetName: 'Lantai 1',
          metersPerPixel: _mpp,
          plottedScaleDenominator: electricalPlanPlottedScaleDenominator(
              data: _data,
              projectName: 'P',
              sheetName: 'Lantai 1',
              dateString: '2026-11-28',
              metersPerPixel: _mpp));
      expect(_dxf(), dxf);
      expect(_dxf(grid: const ReferenceGrid()), dxf);
      expect(dxf, isNot(contains(kDxfLayerGrid)));
      expect(dxf, isNot(contains(r'$LTSCALE')));
    });

    test('a grid on a sheet with nothing placed draws nothing', () {
      const empty = ElectricalPlanData();
      String pdfOf(ReferenceGrid? g) => latin1.decode(
          electricalPlanToPdf(
              data: empty,
              projectName: 'P',
              sheetName: 'S',
              dateString: 'd',
              metersPerPixel: _mpp,
              grid: g));
      expect(pdfOf(_grid), pdfOf(null));
    });
  });

  group('round K-6 — the grid', () {
    test('every axis prints as a chain line and a bubble in both formats', () {
      final pdf = _pdf(grid: _grid);
      expect(pdf, contains('[8 3 2 3] 0 d'));
      expect(pdf, contains('0.55 0.55 0.55 RG'));
      expect(pdf, contains('0.25 0.25 0.25 RG'));
      for (final l in ['A', 'B', '1']) {
        // The label at the grid-bubble height (2.5 mm = 7.09 pt).
        expect(
            RegExp('BT /F1 7\\.09 Tf 0 0 0 rg [-\\d. ]+ Td \\($l\\) Tj ET')
                .hasMatch(pdf),
            isTrue,
            reason: l);
      }
      final ents = _entities(_dxf(grid: _grid));
      final onGrid = ents.where((e) => e['8'] == kDxfLayerGrid).toList();
      expect({
        for (final e in onGrid)
          if (e['0'] == 'TEXT') e['1']
      }, {
        'A',
        'B',
        '1'
      });
      final circles = onGrid.where((e) => e['0'] == 'CIRCLE').toList();
      expect(circles, hasLength(3));
      expect(circles.every((c) => c['6'] == 'CONTINUOUS'), isTrue);
      expect(onGrid.where((e) => e['0'] == 'LINE'), isNotEmpty);
      // The layer is declared with the chain linetype and the dash scale.
      final dxf = _dxf(grid: _grid);
      expect(dxf, contains('$kDxfLayerGrid\n'));
      expect(dxf, contains('DASHDOT'));
      expect(dxf, contains(r'$LTSCALE'));
    });

    test('the axes join the fit: an axis beyond the devices is on the sheet',
        () {
      // Column C at x = 900 px is 400 px (8 m) right of the last device.
      const wide = ReferenceGrid(columns: [
        GridAxis('A', 150),
        GridAxis('C', 900),
      ]);
      final ann = _layout(wide);
      final c = ann.grid.firstWhere((g) => g.label == 'C');
      final a = ann.grid.firstWhere((g) => g.label == 'A');
      // 750 px between them at one scale; both bubbles above the extent.
      expect(c.bubbleX, greaterThan(a.bubbleX));
      expect(c.bubbleY, closeTo(a.bubbleY, 1e-9));
      // The whole bubble row is inside the A3 page (1190.55 pt wide).
      expect(c.bubbleX + c.bubbleR, lessThan(1190.55 - 48));
      expect(a.bubbleX - a.bubbleR, greaterThan(48));
    });

    test('a grid line is cut away under a device tag', () {
      // Column T straight through the board's tag: the chain line is
      // several pieces, and no piece crosses the tag's baseline.
      // Its position is read off the drawing itself: the middle of the
      // printed 'MDP' (world mm / 20 mm per px).
      // (Read with a one-column grid elsewhere, so the bubble strip — and
      // with it the plotted scale and the tag's paper offset — is the same.)
      final bare = _entities(
              _dxf(grid: const ReferenceGrid(
                  columns: [GridAxis('T', 400)], rows: [GridAxis('0', 100)])))
          .firstWhere((e) => e['0'] == 'TEXT' && e['1'] == 'MDP');
      final mid = double.parse(bare['10']!) +
          helveticaTextWidth('MDP', double.parse(bare['40']!)) / 2;
      // Row 0 at y = 100 carries the column line above the board's row, so
      // the tag sits in the middle of the line, not at its end.
      final through = ReferenceGrid(
          columns: [GridAxis('T', mid / 20)],
          rows: const [GridAxis('0', 100)]);
      final dxf = _dxf(grid: through);
      final ents = _entities(dxf);
      // The column's pieces (vertical: equal x at both ends).
      final lines = ents
          .where((e) =>
              e['8'] == kDxfLayerGrid && e['0'] == 'LINE' && e['10'] == e['11'])
          .toList();
      expect(lines.length, greaterThan(1));
      final tag = ents.firstWhere((e) => e['0'] == 'TEXT' && e['1'] == 'MDP');
      final ty = double.parse(tag['20']!);
      for (final l in lines) {
        final y1 = double.parse(l['20']!), y2 = double.parse(l['21']!);
        final lo = y1 < y2 ? y1 : y2, hi = y1 < y2 ? y2 : y1;
        expect(lo <= ty && ty <= hi, isFalse,
            reason: 'a grid piece spans the tag baseline');
      }
    });
  });

  group('round K-6 — room names', () {
    test('the room prints its name over its net area in both formats', () {
      final pdf = _pdf(grid: _grid, rooms: const [_room]);
      expect(pdf, contains('(PANEL ROOM) Tj'));
      expect(pdf, contains('(15.0 m2) Tj'));
      final ents = _entities(_dxf(grid: _grid, rooms: const [_room]));
      final texts = [
        for (final e in ents)
          if (e['8'] == kDxfLayerRoomName) e['1']
      ];
      expect(texts, ['PANEL ROOM', '15.0 m2']);
    });

    test('the DXF names the room where the PDF does', () {
      final px = electricalPlanRoomLabelsPx(
          data: _data,
          projectName: 'P',
          sheetName: 'Lantai 1',
          dateString: '2026-11-28',
          metersPerPixel: _mpp,
          grid: _grid,
          rooms: const [_room]);
      // The room's centre: ((220 + 470) / 2, (260 + 410) / 2) = (345, 335).
      expect(px.single.name, 'PANEL ROOM');
      expect(px.single.area, '15.0 m2');
      expect(px.single.xPx, closeTo(345, 1e-6));
      expect(px.single.yPx, closeTo(335, 1e-6));
      // In the DXF (world mm, y up) the block is centred on
      // (345 x 20, -335 x 20) = (6900, -6700).
      final ents = _entities(_dxf(grid: _grid, rooms: const [_room]));
      final name = ents.firstWhere((e) => e['1'] == 'PANEL ROOM');
      final h = double.parse(name['40']!);
      final cx = double.parse(name['10']!) +
          helveticaTextWidth('PANEL ROOM', h) / 2;
      expect(cx, closeTo(6900, 1e-6));
      final l = planRoomLabelAt(
          name: 'PANEL ROOM',
          area: '15.0 m2',
          cx: 6900,
          cy: -6700,
          ts: h,
          fs: double.parse(
              ents.firstWhere((e) => e['1'] == '15.0 m2')['40']!));
      expect(double.parse(name['20']!), closeTo(l.nameY, 1e-6));
    });

    test('a room with no clear slot prints nothing, in either format', () {
      // A room no larger than the board's own symbol and tag: every one of
      // the nine candidates is on the board, its tag or the route.
      const tight = PlanRoomTag(
          name: 'Riser cupboard',
          areaM2: 1.0,
          ax: 190,
          ay: 190,
          bx: 240,
          by: 210);
      expect(_pdf(rooms: const [tight]), isNot(contains('RISER CUPBOARD')));
      expect(_dxf(rooms: const [tight]), isNot(contains('RISER CUPBOARD')));
      expect(_dxf(rooms: const [tight]), isNot(contains(kDxfLayerRoomName)));
    });

    test('room names are never counted in the overlap stamp', () {
      final a = _layout(_grid);
      final b = _layout(_grid, rooms: const [_room]);
      expect(b.overlapCount, a.overlapCount);
      expect(b.rooms, hasLength(1));
      // No tag moved for the room: it is placed last.
      expect([for (final t in b.nodeTags.values) (t.tagX, t.tagY)],
          [for (final t in a.nodeTags.values) (t.tagX, t.tagY)]);
    });

    test('planRoomLabelAt and planRoomLabelCentre are inverse', () {
      for (final area in ['15.0 m2', null]) {
        final l = planRoomLabelAt(
            name: 'PANEL ROOM', area: area, cx: 123.4, cy: -56.7, ts: 9, fs: 7);
        final c = planRoomLabelCentre(l);
        expect(c.x, closeTo(123.4, 1e-9));
        expect(c.y, closeTo(-56.7, 1e-9));
        final b = planRoomLabelBox(l);
        expect((b.minX + b.maxX) / 2, closeTo(123.4, 1e-9));
        expect((b.minY + b.maxY) / 2, closeTo(-56.7, 1e-9));
      }
    });
  });
}


/// The layout as the PDF calls it, at one point per sheet px.
ElectricalPlanAnnotations _layout(ReferenceGrid grid,
    {List<PlanRoomTag> rooms = const []}) {
  var minX = 200.0, maxX = 500.0, minY = 200.0, maxY = 420.0;
  for (final a in grid.columns) {
    if (a.position < minX) minX = a.position;
    if (a.position > maxX) maxX = a.position;
  }
  for (final a in grid.rows) {
    if (a.position < minY) minY = a.position;
    if (a.position > maxY) maxY = a.position;
  }
  // Fit the extent across the page width less the margins and the bubble
  // strip, as the PDF does.
  final pad = planGridBubbleStripMm(grid) / kPlanPaperMmPerPt;
  final scale = (1190.55 - 96 - pad) / (maxX - minX) > 1
      ? 1.0
      : (1190.55 - 96 - pad) / (maxX - minX);
  return layoutElectricalPlanAnnotations(_data,
      map: (x, y) => (x: 48 + pad + (x - minX) * scale, y: 700 - (y - minY) * scale),
      sizes: kElectricalPlanPdfSizes,
      grid: grid,
      gridExtentPx: (minX: minX, minY: minY, maxX: maxX, maxY: maxY),
      unitsPerMm: 1 / kPlanPaperMmPerPt,
      rooms: rooms);
}
