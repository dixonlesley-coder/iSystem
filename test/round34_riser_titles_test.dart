// Round 34 (fire-hvac-drawings-no-discipline-split) — every riser drawing
// carries a DISTINCT register title (two sheets of one riser set never share
// a title), and a fire riser DXF lands on its own F-* layer namespace.
//
// Consultant-draft round M (2026-11-28) — the riser set is one schematic per
// SYSTEM (M-201 .. M-205), titled from the drawing string table
// (`riserSystemTitle`); the per-service titles are gone with the per-service
// sheets.
import 'package:flutter_test/flutter_test.dart';
import 'package:mechx_engine/network/network.dart';
import 'package:mechx_engine/report/drawing_chrome.dart' show riserSystemTitle;
import 'package:mechx_engine/report/drawing_strings.dart';
import 'package:mechx_engine/report/riser_tags.dart' show RiserSystem;
import 'package:mechx_engine/report/sld_export.dart';
import 'package:mechx_engine/report/sld_sheet.dart';

void main() {
  test('one distinct, ASCII riser title per system (and the overview)', () {
    for (final lang in DrawingLanguage.values) {
      final titles = [
        DrawingStrings(lang).header(DwgText.titleRiserOverview),
        for (final s in RiserSystem.values)
          riserSystemTitle(s, hasHotWater: false, language: lang),
        riserSystemTitle(RiserSystem.cleanWater,
            hasHotWater: true, language: lang),
      ];
      expect(titles.toSet().length, titles.length, reason: titles.join(' | '));
      for (final t in titles) {
        expect(RegExp(r'^[\x20-\x7E]+$').hasMatch(t), isTrue, reason: t);
      }
    }
    expect(
        riserSystemTitle(RiserSystem.fire,
            hasHotWater: false, language: DrawingLanguage.indonesian),
        'DIAGRAM SISTEM PEMADAM KEBAKARAN');
  });

  test('a fire riser DXF uses F-*, a plumbing riser keeps M-*', () {
    expect(SldDxfLayers.forRiserSystem(RiserSystem.fire), SldDxfLayers.fire);
    expect(SldDxfLayers.forRiserSystem(RiserSystem.cleanWater),
        SldDxfLayers.mechanical);
    expect(SldDxfLayers.forRiserSystem(null), SldDxfLayers.mechanical);
    // The per-service selector (kept until the classic path is retired).
    expect(SldDxfLayers.forRiser(ServiceType.fireSprinkler), SldDxfLayers.fire);
    expect(SldDxfLayers.forRiser(ServiceType.fireHydrant), SldDxfLayers.fire);
    expect(SldDxfLayers.forRiser(ServiceType.coldWater),
        SldDxfLayers.mechanical);
    expect(SldDxfLayers.forRiser(null), SldDxfLayers.mechanical);
    const sheet = SldSheet(
      prims: [SldLabel(0, 10, 'SP-R1'), SldRect(0, 0, 20, 20)],
      minX: 0,
      minY: 0,
      maxX: 100,
      maxY: 100,
      legend: [],
      supplyNote: '',
    );
    final dxf = sldSheetToDxf(
        sheet: sheet,
        diagramTitle: riserSystemTitle(RiserSystem.fire, hasHotWater: false),
        layers: SldDxfLayers.forRiserSystem(RiserSystem.fire));
    expect(dxf, contains('F-TEXT'));
    expect(dxf, contains('F-DETAIL'));
    expect(dxf.contains('M-TEXT'), isFalse);
  });
}
