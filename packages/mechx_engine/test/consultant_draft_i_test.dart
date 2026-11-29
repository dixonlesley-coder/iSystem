import 'package:mechx_engine/electrical/load_kind.dart';
import 'package:mechx_engine/network/network.dart';
import 'package:mechx_engine/report/cover_sheet.dart';
import 'package:mechx_engine/report/drawing_chrome.dart';
import 'package:mechx_engine/report/electrical_plan_export.dart';
import 'package:mechx_engine/report/plan_annotation_layout.dart';
import 'package:mechx_engine/report/plan_symbols.dart';
import 'package:mechx_engine/report/sld_sheet.dart';
import 'package:mechx_engine/report/symbol_library.dart';
import 'package:mechx_engine/standards/sni.dart';
import 'package:test/test.dart';

/// Consultant-draft round I — the ONE drafting symbol table.
void main() {
  group('the table', () {
    test('every component, fixture and electrical kind has one entry', () {
      for (final c in NodeComponent.values) {
        expect(kSymbolLibrary[componentSymbolKey(c)], isNotNull, reason: '$c');
      }
      for (final f in FixtureSymbol.values) {
        expect(kSymbolLibrary[fixtureSymbolKey(f)], isNotNull, reason: '$f');
      }
      for (final e in ElectricalSymbol.values) {
        expect(kSymbolLibrary[electricalSymbolKey(e)], isNotNull, reason: '$e');
      }
      // Consultant-draft round M — the schematic riser's level datum and
      // take-off dot.
      for (final m in SchematicSymbol.values) {
        expect(kSymbolLibrary[schematicSymbolKey(m)], isNotNull, reason: '$m');
      }
      expect(
          kSymbolLibrary.length,
          NodeComponent.values.length +
              FixtureSymbol.values.length +
              ElectricalSymbol.values.length +
              SchematicSymbol.values.length);
    });

    test('every symbol stays inside its unit box (the reserved box)', () {
      for (final s in kSymbolLibrary.values) {
        final b = symbolUnitExtent(s);
        expect(b.minX, greaterThanOrEqualTo(-1e-9), reason: s.key);
        expect(b.minY, greaterThanOrEqualTo(-1e-9), reason: s.key);
        expect(b.maxX, lessThanOrEqualTo(1 + 1e-9), reason: s.key);
        expect(b.maxY, lessThanOrEqualTo(1 + 1e-9), reason: s.key);
      }
    });

    test('the plan reservation is the stated paper size, half each side', () {
      for (final s in kSymbolLibrary.values) {
        expect(s.paperMm, kPlanGlyphSizeMm, reason: s.key);
      }
      expect(kPlanGlyphClearMm * 2, closeTo(kPlanGlyphSizeMm, 1e-12));
    });

    test('a panel stays in the reserved 0.6-high board box', () {
      final b = symbolUnitExtent(electricalSymbol(ElectricalSymbol.panel));
      expect(b.minY, closeTo(0.2, 1e-9));
      expect(b.maxY, closeTo(0.8, 1e-9));
      // A load at 2.5 x loadR: its extent never passes loadR.
      for (final e in ElectricalSymbol.values) {
        if (e == ElectricalSymbol.panel) continue;
        final x = symbolUnitExtent(electricalSymbol(e));
        for (final v in [x.minX, x.minY]) {
          expect((0.5 - v) * 2.5, lessThanOrEqualTo(1 + 1e-9), reason: '$e');
        }
        for (final v in [x.maxX, x.maxY]) {
          expect((v - 0.5) * 2.5, lessThanOrEqualTo(1 + 1e-9), reason: '$e');
        }
      }
    });

    test('the conventions: pump fill, meter M, sprinkler cross', () {
      final pump = componentSymbol(NodeComponent.pump);
      expect(pump.prims.whereType<SymCircle>(), hasLength(1));
      expect(pump.prims.whereType<SymFill>(), hasLength(1));
      // The solid triangle points the flow way (+x).
      final tri = pump.prims.whereType<SymFill>().single.points;
      final tip = tri.reduce((a, b) => a.$1 > b.$1 ? a : b);
      expect(tip.$2, closeTo(0.5, 1e-9));
      expect(
          componentSymbol(NodeComponent.waterMeter)
              .prims
              .whereType<SymLetters>()
              .single
              .text,
          'M');
      final spr = componentSymbol(NodeComponent.sprinklerHead).prims;
      expect(spr.whereType<SymCircle>(), hasLength(1));
      expect(spr.whereType<SymLine>(), hasLength(2));
      // Return grille: square + ONE diagonal; supply diffuser: two.
      expect(componentSymbol(NodeComponent.returnGrille).prims, hasLength(5));
      expect(componentSymbol(NodeComponent.supplyDiffuser).prims, hasLength(6));
      expect(
          electricalSymbol(ElectricalSymbol.panel).prims.whereType<SymFill>(),
          hasLength(1));
    });

    test('a fill prints solid: hatch pitch under the branch pen', () {
      final prims = planComponentPrims(NodeComponent.pump,
          cx: 0, cy: 0, size: kPlanGlyphSizeMm);
      // 0.28 of the box tall at a 0.04 pitch: at least 6 hatch strokes.
      expect(prims.whereType<SldLine>().length, greaterThanOrEqualTo(3 + 6));
      expect(kSymbolFillPitch * kPlanGlyphSizeMm, lessThan(0.35));
    });

    test('exporters receive lines and circles only, centred and scaled', () {
      for (final s in kSymbolLibrary.values) {
        final p = symbolSldPrims(s, cx: 10, cy: 20, size: 8);
        expect(p, isNotEmpty, reason: s.key);
        expect(p.every((x) => x is SldLine || x is SldCircle), isTrue);
        for (final x in p.whereType<SldLine>()) {
          for (final (px, py) in [(x.x1, x.y1), (x.x2, x.y2)]) {
            expect((px - 10).abs(), lessThanOrEqualTo(4 + 1e-9));
            expect((py - 20).abs(), lessThanOrEqualTo(4 + 1e-9));
          }
        }
      }
    });
  });

  group('kinds', () {
    test('fixtures map to their plan code symbol', () {
      expect(fixtureSymbolOf(PlumbingFixture.waterClosetFlushValve),
          FixtureSymbol.waterCloset);
      expect(fixtureSymbolOf(PlumbingFixture.urinalFlushTank),
          FixtureSymbol.urinal);
      expect(fixtureSymbolOf(null), FixtureSymbol.generic);
      // The symbol's code is the plan code printed beside the fixture.
      for (final f in PlumbingFixture.values) {
        final n = NetNode(
            id: 'n1',
            sheetId: 's',
            x: 0,
            y: 0,
            floorIndex: 0,
            role: NodeRole.fixture,
            fixture: f);
        expect(fixtureSymbolOf(f).code, fixturePlanCode(n));
        expect(planNodeSymbol(n)!.key, fixtureSymbolKey(fixtureSymbolOf(f)));
      }
    });

    test('load kinds map to device symbols', () {
      expect(
          electricalSymbolOfLoad(LoadKind.lighting), ElectricalSymbol.lighting);
      expect(electricalSymbolOfLoad(LoadKind.pump), ElectricalSymbol.motor);
      expect(electricalSymbolOfLoad(LoadKind.general), ElectricalSymbol.load);
    });

    test('every symbol has a legend name in all three languages', () {
      for (final lang in DrawingLanguage.values) {
        final t = DrawingStrings(lang);
        for (final f in FixtureSymbol.values) {
          expect(t.fixtureSymbolName(f.code), isNotEmpty);
        }
        for (final e in ElectricalSymbol.values) {
          expect(t.electricalSymbolName(e.code), isNotEmpty);
        }
      }
    });
  });

  group('every surface draws from the table', () {
    test('the plan legend draws the same prims as the plan body', () {
      const chrome = DrawingChrome(
        legendSymbols: [NodeComponent.pump],
        legendFixtureSymbols: [FixtureSymbol.lavatory],
      );
      expect(chrome.legendSymbolRowCount, 2);
      expect(chrome.legendSymbolGlyph(0),
          same(componentSymbol(NodeComponent.pump)));
      expect(chrome.legendSymbolGlyph(1),
          same(fixtureSymbol(FixtureSymbol.lavatory)));
      expect(chrome.legendSymbolRowText(1), 'Wastafel / Lavatory');
      final pdf = pdfLegend(chrome, originX: 0, originY: 0);
      expect(pdf, contains('(Wastafel / Lavatory) Tj'));
    });

    test('plan legend fixture rows list what the floor draws', () {
      const net = Network(nodes: [
        NetNode(
            id: 'a',
            sheetId: 's',
            x: 0,
            y: 0,
            floorIndex: 0,
            role: NodeRole.fixture,
            fixture: PlumbingFixture.shower),
        NetNode(
            id: 'b',
            sheetId: 's',
            x: 0,
            y: 0,
            floorIndex: 0,
            role: NodeRole.fixture,
            fixture: PlumbingFixture.waterClosetFlushTank),
        NetNode(
            id: 'c',
            sheetId: 's',
            x: 0,
            y: 0,
            floorIndex: 1,
            role: NodeRole.fixture,
            fixture: PlumbingFixture.bathtub),
      ], edges: const []);
      expect(planLegendFixtureSymbols(net, sheetId: 's', floorIndex: 0),
          [FixtureSymbol.waterCloset, FixtureSymbol.shower]);
    });

    test('G-003 keys fixtures and electrical devices with their symbols', () {
      final sections = buildMasterLegendSections(
        fixtureSymbols: const [FixtureSymbol.lavatory, FixtureSymbol.generic],
        electricalSymbols: const [ElectricalSymbol.panel],
      );
      final rows = [for (final s in sections) ...s.entries];
      final lav = rows.singleWhere((r) => r.code == 'LAV');
      expect(lav.kind, LegendGlyphKind.symbol);
      expect(lav.symbol, same(fixtureSymbol(FixtureSymbol.lavatory)));
      expect(rows.singleWhere((r) => r.code == 'E-PNL').symbol,
          same(electricalSymbol(ElectricalSymbol.panel)));
      // The generic drop stays the MARKERS 'FIX' row, keyed once.
      expect(rows.where((r) => r.code == 'FIX'), hasLength(1));
    });

    test('G-003 flows a long legend into the left column', () {
      final sheet = buildGeneralNotesSheet(
        services: ServiceType.values,
        components: NodeComponent.values,
        fixtureSymbols: FixtureSymbol.values,
        electricalSymbols: ElectricalSymbol.values,
        cableFamilies: const ['NYY', 'NYM', 'FRC'],
      );
      final labels = sheet.prims.whereType<SldLabel>();
      // Nothing of the legend prints below the right column foot + a row...
      expect(labels.where((l) => l.x > 560 && l.y > kMasterLegendColumnBottom),
          isEmpty);
      // ...the rest continues on the left.
      expect(labels.any((l) => l.x < 560 && l.text == 'E-PNL'), isTrue);
      // A section split over the columns is re-headed and never leaves a
      // lone row: the first legend row on the left sits under a heading.
      final left = labels.where((l) => l.x < 560 && l.y > 330).toList()
        ..sort((a, b) => a.y.compareTo(b.y));
      expect(left.first.bold, isTrue);
      final codesUnder = <String, int>{};
      String? head;
      for (final l in left) {
        if (l.bold && l.size == 11) {
          head = l.text;
        } else if (l.bold && head != null) {
          codesUnder[head] = (codesUnder[head] ?? 0) + 1;
        }
      }
      for (final e in codesUnder.entries) {
        expect(e.value, greaterThanOrEqualTo(3), reason: e.key);
      }
    });

    test('electrical layout: one legend row per drawn device symbol', () {
      const d = ElectricalPlanData(nodes: [
        ElectricalPlanNode(
            x: 0,
            y: 0,
            tag: 'L1',
            kind: ElectricalPlanNodeKind.load,
            loadSymbol: ElectricalSymbol.lighting),
        ElectricalPlanNode(
            x: 9,
            y: 0,
            tag: 'S1',
            kind: ElectricalPlanNodeKind.load,
            loadSymbol: ElectricalSymbol.socket),
      ], routes: [], risers: []);
      expect(electricalPlanLegendRows(d), [
        ElectricalPlanLegendRow.lighting,
        ElectricalPlanLegendRow.socket,
      ]);
      expect(
          ElectricalPlanLegendRow.socket.text, 'Stop kontak / Socket outlet');
    });
  });
}
