// Consultant-draft round B (2026-11-28) — the ONE line-weight hierarchy of
// the issued plans: five named pens, a presentation-only line class per run,
// and a DXF layer that states the same class as the PDF stroke.
import 'dart:convert';
import 'dart:math' as math;

import 'package:mechx_engine/geometry/dxf_drawing.dart';
import 'package:mechx_engine/network/network.dart';
import 'package:mechx_engine/report/drawing_chrome.dart';
import 'package:mechx_engine/report/dxf_export.dart';
import 'package:mechx_engine/report/line_weights.dart';
import 'package:mechx_engine/report/plan_pdf_export.dart';
import 'package:mechx_engine/sizing/network_sizing.dart' show EdgeSizing;
import 'package:mechx_engine/units.dart';
import 'package:test/test.dart';

import '../tool/generate_export_samples.dart'
    show
        buildNetwork,
        sizeNetwork,
        calibrations,
        building,
        planSheetChrome,
        projectName,
        dateString;

EdgeSizing _pipe(String id, double dnMm,
        {ServiceType s = ServiceType.coldWater}) =>
    EdgeSizing(
      edgeId: id,
      service: s,
      flow: const FlowRate(0.001),
      diameter: Diameter(dnMm / 1000),
      velocity: const Velocity(1.0),
    );

EdgeSizing _rect(String id, double wMm, double hMm) => EdgeSizing(
      edgeId: id,
      service: ServiceType.duct,
      flow: const FlowRate(0.1),
      diameter: Diameter(math.max(wMm, hMm) / 1000),
      velocity: const Velocity(4.0),
      width: Length(wMm / 1000),
      height: Length(hMm / 1000),
    );

/// Every DXF entity in the ENTITIES section as a `code → values` map.
List<Map<String, List<String>>> _entities(String dxf) {
  final lines = dxf.split('\n').map((l) => l.trim()).toList();
  final out = <Map<String, List<String>>>[];
  Map<String, List<String>>? cur;
  var inEntities = false;
  for (var i = 0; i + 1 < lines.length; i += 2) {
    final code = lines[i], value = lines[i + 1];
    if (code == '2' && value == 'ENTITIES') inEntities = true;
    if (!inEntities) continue;
    if (code == '0') {
      if (value == 'ENDSEC') break;
      cur = {
        '0': [value]
      };
      out.add(cur);
    } else {
      cur?.putIfAbsent(code, () => []).add(value);
    }
  }
  return out;
}

/// The LAYER names declared in [dxf]'s TABLES section, in order.
List<String> _declaredLayers(String dxf) {
  final lines = dxf.split('\n').map((l) => l.trim()).toList();
  final out = <String>[];
  for (var i = 0; i + 3 < lines.length; i += 2) {
    if (lines[i] == '0' && lines[i + 1] == 'LAYER' && lines[i + 2] == '2') {
      out.add(lines[i + 3]);
    }
  }
  return out;
}

void main() {
  group('the five pens', () {
    test('mm → pt and the PDF operand (mm × 72 / 25.4)', () {
      expect(lwPt(25.4), closeTo(72, 1e-12));
      expect(pdfLineWidthOp(kLwMainMm), '1.42 w');
      expect(pdfLineWidthOp(kLwBranchMm), '0.99 w');
      expect(pdfLineWidthOp(kLwConnectionMm), '0.71 w');
      expect(pdfLineWidthOp(kLwAnnotationMm), '0.51 w');
      expect(pdfLineWidthOp(kLwBackgroundMm), '0.37 w');
      expect(kLineWeightLadderMm, [0.50, 0.35, 0.25, 0.18, 0.13]);
    });
  });

  group('planLineClassFor (the class table)', () {
    const nodes = [
      NetNode(
          id: 'pl',
          sheetId: 's',
          x: 0,
          y: 0,
          floorIndex: 0,
          role: NodeRole.plant,
          component: NodeComponent.pump),
      NetNode(
          id: 'fx',
          sheetId: 's',
          x: 100,
          y: 0,
          floorIndex: 0,
          role: NodeRole.fixture),
      NetNode(
          id: 'tm',
          sheetId: 's',
          x: 100,
          y: 50,
          floorIndex: 0,
          role: NodeRole.fixture,
          component: NodeComponent.supplyDiffuser),
      NetNode(id: 'j1', sheetId: 's', x: 0, y: 100, floorIndex: 0),
      NetNode(id: 'j2', sheetId: 's', x: 100, y: 100, floorIndex: 0),
      NetNode(id: 'j3', sheetId: 's', x: 200, y: 100, floorIndex: 0),
      NetNode(id: 'up', sheetId: 's', x: 0, y: 100, floorIndex: 1),
    ];
    const edges = [
      NetEdge(
          id: 'riser',
          fromId: 'j1',
          toId: 'up',
          service: ServiceType.coldWater,
          kind: EdgeKind.riser),
      NetEdge(
          id: 'toFix',
          fromId: 'j1',
          toId: 'fx',
          service: ServiceType.coldWater),
      NetEdge(
          id: 'plantFix',
          fromId: 'pl',
          toId: 'fx',
          service: ServiceType.coldWater),
      NetEdge(
          id: 'toTerm', fromId: 'j2', toId: 'tm', service: ServiceType.duct),
      NetEdge(
          id: 'offPlant',
          fromId: 'pl',
          toId: 'j1',
          service: ServiceType.coldWater),
      NetEdge(
          id: 'dn65', fromId: 'j1', toId: 'j2', service: ServiceType.coldWater),
      NetEdge(
          id: 'dn50', fromId: 'j2', toId: 'j3', service: ServiceType.coldWater),
      NetEdge(
          id: 'unsized',
          fromId: 'j3',
          toId: 'j1',
          service: ServiceType.coldWater),
      NetEdge(id: 'd300', fromId: 'j1', toId: 'j3', service: ServiceType.duct),
      NetEdge(id: 'd250', fromId: 'j2', toId: 'j1', service: ServiceType.duct),
      NetEdge(
          id: 'r300x200', fromId: 'j3', toId: 'j2', service: ServiceType.duct),
    ];
    const net = Network(nodes: nodes, edges: edges);
    final sizing = {
      'riser': _pipe('riser', 25),
      'toFix': _pipe('toFix', 100), // rule 2 beats the size band
      'toTerm': _rect('toTerm', 600, 300), // rule 2 beats the size band
      'dn65': _pipe('dn65', 65),
      'dn50': _pipe('dn50', 50),
      'd300': _pipe('d300', 300, s: ServiceType.duct),
      'd250': _pipe('d250', 250, s: ServiceType.duct),
      'r300x200': _rect('r300x200', 300, 200),
    };
    const expected = {
      'riser': PlanLineClass.main, // rule 1
      'toFix': PlanLineClass.connection, // rule 2 (fixture)
      'plantFix': PlanLineClass.connection, // rule 2 before rule 3
      'toTerm': PlanLineClass.connection, // rule 2 (air terminal)
      'offPlant': PlanLineClass.main, // rule 3, unsized
      'dn65': PlanLineClass.main, // rule 4: DN > 50
      'dn50': PlanLineClass.branch, // rule 5: DN <= 50
      'unsized': PlanLineClass.branch, // rule 5: unsized
      'd300': PlanLineClass.main, // rule 4: duct > 250
      'd250': PlanLineClass.branch, // rule 5: duct <= 250
      'r300x200': PlanLineClass.main, // rule 4: the larger side
    };

    test('each rule, in order', () {
      for (final e in edges) {
        expect(planLineClassFor(e, net, sizing), expected[e.id], reason: e.id);
      }
      expect(planLineClassMm(PlanLineClass.main), kLwMainMm);
      expect(planLineClassMm(PlanLineClass.branch), kLwBranchMm);
      expect(planLineClassMm(PlanLineClass.connection), kLwConnectionMm);
    });

    test('order- and id-invariant (shuffled + renamed, seeded)', () {
      final rng = math.Random(20261128);
      for (var round = 0; round < 25; round++) {
        String rn(String id) => 'x$round-$id';
        final ns = [
          for (final n in nodes)
            NetNode(
                id: rn(n.id),
                sheetId: n.sheetId,
                x: n.x,
                y: n.y,
                floorIndex: n.floorIndex,
                role: n.role,
                component: n.component),
        ]..shuffle(rng);
        final es = [
          for (final e in edges)
            NetEdge(
                id: rn(e.id),
                fromId: rn(e.fromId),
                toId: rn(e.toId),
                service: e.service,
                kind: e.kind),
        ]..shuffle(rng);
        final sz = {
          for (final MapEntry(:key, :value) in sizing.entries) rn(key): value,
        };
        final shuffled = Network(nodes: ns, edges: es);
        for (final e in es) {
          expect(planLineClassFor(e, shuffled, sz),
              expected[e.id.substring('x$round-'.length)],
              reason: e.id);
        }
      }
    });
  });

  group('DXF class layers + the 999 LINEWEIGHT block', () {
    test('suffixes, one weight per layer, and the defaults', () {
      expect(dxfClassLayerName('P-DOM-CWS', PlanLineClass.branch), 'P-DOM-CWS');
      expect(
          dxfClassLayerName('P-DOM-CWS', PlanLineClass.main), 'P-DOM-CWS-MAIN');
      expect(dxfClassLayerName('P-DOM-CWS', PlanLineClass.connection),
          'P-DOM-CWS-CONN');
      expect(dxfLayerLineweightMm('P-DOM-CWS'), kLwBranchMm);
      expect(dxfLayerLineweightMm('P-DOM-CWS-MAIN'), kLwMainMm);
      expect(dxfLayerLineweightMm('P-DOM-CWS-CONN'), kLwConnectionMm);
      expect(dxfLayerLineweightMm(kDxfLayerAnno), kLwAnnotationMm);
      expect(dxfLayerLineweightMm(kDxfLayerDims), kLwBackgroundMm);
      expect(dxfLayerLineweightMm(kDxfLayerUnderlay), kLwBackgroundMm);
      expect(dxfLineweightComments(['A', 'A-MAIN']),
          '999\nLINEWEIGHT A = 0.35 mm\n999\nLINEWEIGHT A-MAIN = 0.50 mm\n');
    });

    const branchOnly = Network(nodes: [
      NetNode(id: 'a', sheetId: 's', x: 0, y: 0, floorIndex: 0),
      NetNode(id: 'b', sheetId: 's', x: 300, y: 0, floorIndex: 0),
    ], edges: [
      NetEdge(id: 'e', fromId: 'a', toId: 'b', service: ServiceType.coldWater),
    ]);

    test('a branch-only network declares no suffixed layer', () {
      final dxf = networkToDxf(
          net: branchOnly,
          sizing: {'e': _pipe('e', 25)},
          sheetId: 's',
          floorIndex: 0,
          metersPerPixel: 0.02);
      final layers = _declaredLayers(dxf);
      expect(layers, contains('P-DOM-CWS'));
      expect(layers.where((l) => l.endsWith('-MAIN') || l.endsWith('-CONN')),
          isEmpty);
      // Every declared layer states its pen in the 999 block (before TABLES).
      final tablesAt = dxf.indexOf('TABLES');
      for (final l in layers) {
        final c = 'LINEWEIGHT $l = '
            '${dxfLayerLineweightMm(l).toStringAsFixed(2)} mm';
        expect(dxf.indexOf(c), allOf(greaterThan(0), lessThan(tablesAt)),
            reason: l);
      }
      expect(dxf, isNot(contains('\n370\n'))); // still no R2000 lineweight
    });

    test('the app\'s parseDxf reads a file carrying 999 comments', () {
      final dxf = networkToDxf(
          net: branchOnly,
          sizing: {'e': _pipe('e', 25)},
          sheetId: 's',
          floorIndex: 0,
          metersPerPixel: 0.02);
      expect(dxf, contains('999\nLINEWEIGHT '));
      final d = parseDxf(dxf);
      expect(d, isNotNull);
      expect(d!.incomplete, isFalse);
      expect(d.polylines, isNotEmpty); // the run LINE was read
    });
  });

  group('PDF stroke == DXF layer pen over the harness fixture', () {
    final net = buildNetwork();
    final sizing = sizeNetwork(net);
    final lengths = {
      for (final e in net.edges)
        e.id: edgeLength(e, net,
            calibrationBySheet: calibrations, building: building),
    };
    const mpp = 0.02;
    for (final (sid, floor, title) in [
      ('s0', 0, 'GROUND FLOOR'),
      ('s1', 1, 'LANTAI 1'),
    ]) {
      test('$sid: every single-line run and riser marker', () {
        final chrome = planSheetChrome(net, sid, floor, floor + 1, title);
        final pdf = latin1.decode(planToPdf(
          net: net,
          sizing: sizing,
          edgeLengths: lengths,
          sheetId: sid,
          floorIndex: floor,
          projectName: projectName,
          sheetName: title,
          dateString: dateString,
          metersPerPixel: mpp,
          chrome: chrome,
        ));
        final plot = planSheetPlot(
          net: net,
          sheetId: sid,
          floorIndex: floor,
          projectName: projectName,
          sheetName: title,
          dateString: dateString,
          metersPerPixel: mpp,
          chrome: chrome,
        );
        final dxf = networkToDxf(
          net: net,
          sizing: sizing,
          sheetId: sid,
          floorIndex: floor,
          metersPerPixel: mpp,
          edgeLengths: lengths,
          chrome: chrome,
          sheetPlot: plot,
        );
        final f = plot!.frame!;
        final ents = _entities(dxf);
        String n2(double v) => v.toStringAsFixed(2);
        bool near(String? s, double v) =>
            s != null && (double.parse(s) - v).abs() < 1e-6;
        bool onFloor(NetNode n) => n.sheetId == sid && n.floorIndex == floor;
        final widthOp = RegExp(r'([\d.]+) w\n');
        var runs = 0, classes = <PlanLineClass>{};
        for (final e in net.edges) {
          final a = net.nodeById(e.fromId)!, c = net.nodeById(e.toId)!;
          if (e.kind != EdgeKind.run || !onFloor(a) || !onFloor(c)) continue;
          final seg = '${n2(f.tx(a.x))} ${n2(f.ty(a.y))} m '
              '${n2(f.tx(c.x))} ${n2(f.ty(c.y))} l S';
          final at = pdf.indexOf(seg);
          if (at < 0) continue; // a true-width (double-line) duct
          final w = widthOp.allMatches(pdf.substring(0, at)).last.group(1)!;
          final line = ents.singleWhere((x) =>
              x['0']!.first == 'LINE' &&
              near(x['10']?.first, a.x * mpp * 1000) &&
              near(x['20']?.first, -a.y * mpp * 1000) &&
              near(x['11']?.first, c.x * mpp * 1000) &&
              near(x['21']?.first, -c.y * mpp * 1000));
          final layer = line['8']!.first;
          expect(w, lwPt(dxfLayerLineweightMm(layer)).toStringAsFixed(2),
              reason: '${e.id} on $layer');
          final cls = planLineClassFor(e, net, sizing);
          expect(w, lwPt(planLineClassMm(cls)).toStringAsFixed(2),
              reason: e.id);
          classes.add(cls);
          runs++;
        }
        expect(runs, greaterThanOrEqualTo(3));
        // The plumbing + HVAC floor exercises more than one class, so the
        // parity is not vacuous (the ground floor's runs are all one class).
        if (sid == 's1') expect(classes.length, greaterThan(1));
        // Riser marker circles: the main pen in both formats.
        for (final x in ents.where((x) => x['0']!.first == 'CIRCLE')) {
          final layer = x['8']!.first;
          if (layer.endsWith(kDxfMainLayerSuffix)) {
            expect(dxfLayerLineweightMm(layer), kLwMainMm);
          }
        }
        if (net.edges.any((e) =>
            e.kind == EdgeKind.riser &&
            (onFloor(net.nodeById(e.fromId)!) ||
                onFloor(net.nodeById(e.toId)!)))) {
          expect(
              ents.any((x) =>
                  x['0']!.first == 'CIRCLE' &&
                  x['8']!.first.endsWith(kDxfMainLayerSuffix)),
              isTrue);
          expect(pdf, contains(pdfLineWidthOp(kLwMainMm)));
        }
      });
    }
  });
}
