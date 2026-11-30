// Consultant-draft round K-7 (2026-11-28):
//   * the pipe-key table is cut out of the background and the grid lines
//     BLOCK BY BLOCK — a split table's blocks stand anywhere on the sheet,
//     and one box round all of them cut everything away between them;
//   * G-003 keys the grid line and states the setting-out rule when the set
//     carries a grid.
import 'package:mechx_engine/report/cover_sheet.dart';
import 'package:mechx_engine/report/drawing_chrome.dart'
    show clipSegmentOutsideKnockouts;
import 'package:mechx_engine/report/drawing_strings.dart';
import 'package:mechx_engine/report/plan_annotation_layout.dart';
import 'package:mechx_engine/report/plan_symbols.dart';
import 'package:mechx_engine/report/sld_sheet.dart';
import 'package:test/test.dart';

PlanKeyTable _splitTable() {
  // The round-L-fix-2 arrangement: 15 keys at 9 pt in 400 x 300 bounds cut
  // by an occupied band at y 158..165, so the table splits into a 7-row
  // block above the band and an 8-row block below it.
  final layout = PlanLabelLayout(boxes: [
    (minX: -10, minY: 158, maxX: 500, maxY: 165),
  ]);
  final keys = PlanKeyRegistry();
  for (var i = 1; i <= 15; i++) {
    keys.keyFor('CW-L1 - DN${10 + i} - $i.0 m');
  }
  return placePlanKeyTable(layout, keys,
      textSize: 9, bounds: (minX: 0, minY: 0, maxX: 400, maxY: 300))!;
}

void main() {
  test('a split key table states one extent per block', () {
    final t = _splitTable();
    expect(t.blocks, hasLength(2));
    // Each block is the box of ITS rules and text: 7 rules (3 horizontal,
    // 4 vertical) per block, and the two boxes lie either side of the band.
    expect(t.rules, hasLength(14));
    final upper = t.blocks.firstWhere((b) => b.minY > 165);
    final lower = t.blocks.firstWhere((b) => b.maxY < 158);
    expect(upper.minY, greaterThan(lower.maxY));
    // Together they bound the whole table.
    final all = planKeyTableExtent(t.texts, t.rules, t.textSize);
    expect([upper.minX, lower.minX].reduce((a, b) => a < b ? a : b), all.minX);
    expect(upper.maxY, all.maxY);
    expect(lower.minY, all.minY);
  });

  test('the knockouts cut under each block, never between two blocks', () {
    final t = _splitTable();
    final quads = planKnockoutQuads(PlanAnnotations(keyTable: t));
    expect(quads, hasLength(2));
    // A horizontal line along the occupied band (y = 161.5, between the two
    // blocks) survives whole; before K-7 the one box round both blocks cut
    // it away over the table's whole width.
    expect(clipSegmentOutsideKnockouts(-50, 161.5, 450, 161.5, quads),
        [(-50.0, 161.5, 450.0, 161.5)]);
    // A line through the upper block is cut at that block (padded by 0.15
    // text heights = 1.35).
    final upper = t.blocks.firstWhere((b) => b.minY > 165);
    final y = (upper.minY + upper.maxY) / 2;
    final kept = clipSegmentOutsideKnockouts(-50, y, 450, y, quads);
    expect(kept, hasLength(2));
    expect(kept.first.$3, closeTo(upper.minX - 1.35, 1e-9));
    expect(kept.last.$1, closeTo(upper.maxX + 1.35, 1e-9));
  });

  test('a one-block table keeps the knockout it always had', () {
    final keys = PlanKeyRegistry()..keyFor('CW-L1 - DN15 - 1.0 m');
    final t = placePlanKeyTable(PlanLabelLayout(), keys,
        textSize: 9, bounds: (minX: 0, minY: 0, maxX: 400, maxY: 300))!;
    expect(t.blocks, hasLength(1));
    // The block's box IS the box of every rule and text of the table, which
    // is what the single pre-K-7 knockout was built from.
    final all = planKeyTableExtent(t.texts, t.rules, t.textSize);
    expect(t.blocks.single, all);
    final q = planKnockoutQuads(PlanAnnotations(keyTable: t)).single;
    // Padded by 0.15 text heights (0.15 x 9 pt = 1.35 pt).
    expect(q[0].$1, closeTo(all.minX - 1.35, 1e-9));
    expect(q[0].$2, closeTo(all.minY - 1.35, 1e-9));
    expect(q[2].$1, closeTo(all.maxX + 1.35, 1e-9));
    expect(q[2].$2, closeTo(all.maxY + 1.35, 1e-9));
    // A table built without block boxes falls back to that same box.
    final bare = PlanKeyTable(t.texts, t.rules, t.textSize);
    expect(planKnockoutQuads(PlanAnnotations(keyTable: bare)).single, q);
  });

  test('mapPlanAnnotations maps the block boxes with the table', () {
    final t = _splitTable();
    final m = mapPlanAnnotations(PlanAnnotations(keyTable: t),
        k: 2, ox: 10, oy: 500);
    final blocks = m.keyTable!.blocks;
    expect(blocks, hasLength(2));
    for (var i = 0; i < 2; i++) {
      expect(blocks[i].minX, closeTo(10 + 2 * t.blocks[i].minX, 1e-9));
      expect(blocks[i].maxX, closeTo(10 + 2 * t.blocks[i].maxX, 1e-9));
      expect(blocks[i].minY, closeTo(500 + 2 * t.blocks[i].minY, 1e-9));
      expect(blocks[i].maxY, closeTo(500 + 2 * t.blocks[i].maxY, 1e-9));
    }
  });

  group('the key table on a gridded sheet', () {
    PlanKeyRegistry keys() {
      final k = PlanKeyRegistry();
      for (var i = 1; i <= 4; i++) {
        k.keyFor('CW-L1 - DN${10 + i} - $i.0 m');
      }
      return k;
    }

    const bounds = (minX: 0.0, minY: 0.0, maxX: 400.0, maxY: 300.0);

    test('a bay clear of every grid line is still preferred', () {
      // One column axis at x = 300: the table (well under 300 wide) keeps
      // the spot it takes on a grid-free sheet — the top-left of the bounds.
      final plain = placePlanKeyTable(PlanLabelLayout(), keys(),
          textSize: 9, bounds: bounds)!;
      final layout = PlanLabelLayout()..addGridLine(300, -50, 300, 350);
      final t =
          placePlanKeyTable(layout, keys(), textSize: 9, bounds: bounds)!;
      expect(t.blocks, plain.blocks);
      expect(layout.unresolvedCount, 0);
      expect(layout.hitsGrid(t.blocks.single), isFalse);
    });

    test('a grid that crosses every spot no longer throws the table off '
        'the sheet', () {
      // Column axes every 40 across the bounds: no spot as wide as the
      // table is clear of them. Before K-7 the table went below the bounds
      // and the sheet was stamped with an overlap; the grid is cut away
      // under the table now, so it stands on the grid, inside the bounds,
      // where it would stand on a grid-free sheet.
      final plain = placePlanKeyTable(PlanLabelLayout(), keys(),
          textSize: 9, bounds: bounds)!;
      final layout = PlanLabelLayout();
      for (var x = 0.0; x <= 400; x += 40) {
        layout.addGridLine(x, -50, x, 350);
      }
      final t =
          placePlanKeyTable(layout, keys(), textSize: 9, bounds: bounds)!;
      expect(layout.unresolvedCount, 0);
      expect(t.blocks, plain.blocks);
      expect(t.blocks.single.minY, greaterThanOrEqualTo(0));
      // ... and the grid lines are cut under it.
      final quads = planKnockoutQuads(PlanAnnotations(keyTable: t));
      final b = t.blocks.single;
      final kept = clipSegmentOutsideKnockouts(40, -50, 40, 350, quads);
      expect(kept, hasLength(2));
      expect(kept.first.$4, closeTo(b.minY - 1.35, 1e-9));
      expect(kept.last.$2, closeTo(b.maxY + 1.35, 1e-9));
    });
  });

  group('G-003 master legend', () {
    List<String> codes(bool grid) => [
          for (final s in buildMasterLegendSections(gridLine: grid))
            for (final e in s.entries) e.code,
        ];

    test('no grid in the set: the legend is unchanged', () {
      expect(codes(false), ['UP', 'DN', '>', 'FIX']);
      final a = buildGeneralNotesSheet(legendOnly: true);
      final b = buildGeneralNotesSheet(legendOnly: true, gridLine: false);
      expect(a.prims.length, b.prims.length);
    });

    test('a grid in the set keys the grid line and the setting-out rule', () {
      expect(codes(true),
          ['UP', 'DN', '>', 'FIX', kGridLineLegendCode, kSettingOutLegendCode]);
      final rows = buildMasterLegendSections(gridLine: true).single.entries;
      expect(rows[4].kind, LegendGlyphKind.gridLine);
      expect(rows[4].meaning, 'Garis as / Grid line');
      // Round K fix — a G-003 row reads `ID / EN` like its neighbours (the
      // plans' legend NOTE keeps the upper-case Indonesian line).
      expect(rows[5].meaning,
          'Dimensi setting-out (mm dari as terdekat) / '
          'Setting-out dimension (mm from nearest grid line)');
      expect(const DrawingStrings().note(DwgText.settingOutNote),
          'DIMENSI SETTING-OUT DALAM mm DARI AS TERDEKAT');
      expect(
          buildMasterLegendSections(
                  gridLine: true, language: DrawingLanguage.indonesian)
              .single
              .entries[5]
              .meaning,
          'Dimensi setting-out (mm dari as terdekat)');
      // English-only set.
      expect(
          buildMasterLegendSections(
                  gridLine: true, language: DrawingLanguage.english)
              .single
              .entries[4]
              .meaning,
          'Grid line');
      // The swatch: one chain (dash-dot) line into one bubble circle.
      final sheet = buildGeneralNotesSheet(legendOnly: true, gridLine: true);
      final plain = buildGeneralNotesSheet(legendOnly: true);
      expect(
          sheet.prims.whereType<SldLine>().where((l) => l.dashDot).length -
              plain.prims.whereType<SldLine>().where((l) => l.dashDot).length,
          1);
      expect(
          sheet.prims.whereType<SldCircle>().length -
              plain.prims.whereType<SldCircle>().length,
          1);
    });
  });
}
