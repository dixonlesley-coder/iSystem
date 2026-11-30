/// Consultant-draft round O (2026-11-28) — an architectural background is a
/// DISPLAY substrate. Loading a reference building with its generated
/// background changes no calibration, length, size, flow, design issue, BOM
/// line or electrical figure, and flags no calibration stale: the two loads
/// (plain, with background) produce the same engineering dump.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mechx/store/design_issues_store.dart';
import 'package:mechx/store/electrical_store.dart';
import 'package:mechx/store/network_store.dart';
import 'package:mechx/store/project_store.dart';
import 'package:mechx/store/sheets_store.dart';
import 'package:mechx/store/sizing_store.dart';
import 'package:mechx/store/solve_store.dart';

import 'reference_drawing_loader.dart';

/// Everything engineering the app derives, as text lines.
List<String> _dump(ProviderContainer c) {
  final out = <String>[];
  final net = c.read(sizingNetworkProvider);
  final project = c.read(projectControllerProvider);
  out.add('nodes=${net.nodes.length} edges=${net.edges.length}');
  for (final e in project.calibrations.entries.toList()
    ..sort((a, b) => a.key.compareTo(b.key))) {
    out.add('cal ${e.key} ${e.value.metersPerPixel}');
  }
  out.add('stale=${project.staleCalibrations.toList()..sort()}');
  final sizing = c.read(sizingProvider);
  for (final id in sizing.keys.toList()..sort()) {
    final s = sizing[id]!;
    out.add('size $id ${s.diameter.inMillimeters} '
        '${s.flow.inLitersPerSecond} ${s.velocity.metersPerSecond} '
        '${s.width?.meters} ${s.height?.meters}');
  }
  final lengths = projectEdgeLengths(net, project);
  for (final id in lengths.keys.toList()..sort()) {
    out.add('len $id ${lengths[id]!.meters}');
  }
  for (final i in c.read(designIssuesProvider)) {
    out.add('issue ${i.severity.name} ${i.kind} | ${i.title} | ${i.message} | '
        '${i.locate?.sheetId} ${i.locate?.nodeId} ${i.locate?.edgeId} '
        '${i.locate?.panelId} ${i.locate?.circuitId}');
  }
  for (final b in c.read(bomProvider)) {
    out.add('bom ${b.service.name} ${b.kind.name} ${b.diameterMm} '
        '${b.totalLength.meters} ${b.segmentCount} ${b.material} ${b.tag} '
        '${b.floorIndex} ${b.unmeasuredSegments}');
  }
  for (final f in c.read(fittingsProvider)) {
    out.add('fitting $f');
  }
  final sys = c.read(electricalResultProvider);
  for (final pid in sys.order) {
    final p = sys.panels[pid]!;
    out.add('panel $pid demandW=${p.demandW} '
        'incomer=${p.incomer.breaker.ratingA.amperes}');
    for (final r in p.circuits) {
      out.add('way ${r.circuitId} ${r.cable.csaMm2} ${r.lengthM} '
          '${r.breaker.ratingA.amperes} ${r.designCurrent.amperes} '
          '${r.voltageDrop.dropPercent} ${r.cumulativeDropPercent}');
    }
  }
  // A way the loader connects at run time (the MEP board's feeder on the
  // apartment / tower) gets an id from the clock (`c-<microseconds>-<n>`):
  // it differs between any two loads, with or without a background.
  final clockId = RegExp(r'\bc-\d{10,}-\d+\b');
  return [for (final l in out) l.replaceAll(clockId, 'c-<clock>')];
}

void main() {
  // All five fixtures: the three with rooms the fixture drew, wall gaps and
  // typical floors (shophouse, apartment, tower) included.
  for (final key in ['house', 'shophouse', 'office', 'apartment', 'tower']) {
    testWidgets('$key: a background changes no engineering result',
        (tester) async {
      final spec = kRefDrawingSpecs.firstWhere((s) => s.key == key);
      final plain = ProviderContainer();
      addTearDown(plain.dispose);
      await tester.runAsync(() => loadRefDrawingSpec(plain, spec));
      final dressed = ProviderContainer();
      addTearDown(dressed.dispose);
      await tester
          .runAsync(() => loadRefDrawingSpec(dressed, spec, background: true));

      // The two loads differ in the sheets' background, and only there.
      for (final s in plain.read(sheetsControllerProvider).sheets) {
        expect(s.dxfPath, isNull);
      }
      for (final s in dressed.read(sheetsControllerProvider).sheets) {
        expect(s.dxfPath, isNotNull);
      }
      final a = _dump(plain), b = _dump(dressed);
      expect(a.length, greaterThan(40), reason: 'the dump is not empty');
      expect(a.any((l) => l.startsWith('size ')), isTrue);
      expect(a.any((l) => l.startsWith('way ')), isTrue);
      expect(b, a);
      expect(dressed.read(projectControllerProvider).staleCalibrations,
          isEmpty);
    });
  }
}
