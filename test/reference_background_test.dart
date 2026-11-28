/// Consultant-draft round D (2026-11-28) — the showcase architectural
/// background: the reference loader's pure [referenceBackgroundDxf] writes a
/// small R12 plan registered on the sheet frame, the showcase office sheets
/// load with it as a DXF background, and the export gather turns each into
/// a VECTOR underlay (so both the plan PDF and its DXF twin carry it). A
/// non-showcase load keeps placeholder sheets (no background, every pin
/// byte-identical).
library;

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mechx/data/plan_underlay.dart';
import 'package:mechx/store/sheets_store.dart';
import 'package:mechx_engine/geometry/dxf_drawing.dart';
import 'package:mechx_engine/report/drawing_chrome.dart';

import 'reference_drawing_loader.dart';

void main() {
  test('referenceBackgroundDxf: frame, outline, core and columns', () {
    const size = Size(1000, 500);
    final text = referenceBackgroundDxf(size, const [(200, 100), (600, 300)]);
    // Pure: the same inputs give the same text.
    expect(referenceBackgroundDxf(size, const [(200, 100), (600, 300)]), text);
    final d = parseDxf(text)!;
    // Consultant-draft round H — outline 4 + core 4 LINEs (no frame
    // rectangle beside content), 4 x 3 column CIRCLEs.
    expect(d.polylines.length, 8);
    expect(d.circles.length, 12);
    // The drawing bounds are what it draws: the outline (world x 160..640,
    // y 160..440) grown by the 8 px column radius.
    expect(d.bounds.minX, 152);
    expect(d.bounds.minY, 152);
    expect(d.bounds.maxX, 648);
    expect(d.bounds.maxY, 448);
    // The outline is the content box grown by 40 px: sheet px (160, 60) –
    // (640, 340), i.e. world x 160..640, y 500 − 340 = 160 .. 500 − 60 = 440;
    // the first column sits on its top-left corner (160, 440).
    expect(d.circles.first.center.x, 160);
    expect(d.circles.first.center.y, 440);
    expect(d.circles.first.radius, 8);
    // No content ⇒ the frame alone.
    final bare = parseDxf(referenceBackgroundDxf(size, const []))!;
    expect(bare.polylines.length, 4);
    expect(bare.circles, isEmpty);
  });

  testWidgets('the showcase office sheets carry a vector background',
      (tester) async {
    final office = kRefDrawingSpecs.firstWhere((s) => s.key == 'office');
    final c = ProviderContainer();
    addTearDown(c.dispose);
    await tester.runAsync(() => loadRefDrawingSpec(c, office, showcase: true));
    final sheets = c.read(sheetsControllerProvider).sheets;
    expect(sheets, isNotEmpty);
    for (final s in sheets) {
      expect(s.dxfPath, isNotNull, reason: s.name);
      final u = await tester.runAsync(() => buildPlanUnderlay(s));
      expect(u, isA<VectorPlanUnderlay>(), reason: s.name);
      final v = u! as VectorPlanUnderlay;
      // Registered 1:1 on the sheet frame: world (x, H − y) → sheet (x, y).
      expect(v.worldToSheetScale, 1.0);
      expect(v.sheetWidthPx, office.sheetPx.width);
      expect(v.toSheetPx(0, office.sheetPx.height), (0.0, 0.0));
    }

    final plain = ProviderContainer();
    addTearDown(plain.dispose);
    await tester.runAsync(() => loadRefDrawingSpec(plain, office));
    for (final s in plain.read(sheetsControllerProvider).sheets) {
      expect(s.dxfPath, isNull);
      expect(s.isPlaceholder, isTrue);
    }
  });
}
