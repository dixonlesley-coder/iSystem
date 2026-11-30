// Consultant-draft round N — the review fix round (2026-11-28).
//
//  * a terminal standing INSIDE a true-width duct (a diffuser mid-trunk)
//    leads its tag / key out across the duct's own outline: the outline is
//    no obstacle to that terminal's leader (office M-102 at 1 : 150 opened a
//    detail window round one diffuser because no slot was legal);
//  * E-501 prints a user's board name verbatim (`EV charge` never reads
//    `EV pengisian`): only the model's words before it are translated;
//  * the typical detail name collapses any `<word> N` run that shares one
//    word, and joins mixed words;
//  * a setting-out dimension line keeps the descender band of a tag clear
//    (it moves to the other side, it is not dropped);
//  * ONE fallback rule for chrome-less exports (frame text English, stamps
//    the default drawing language);
//  * a plan legend and G-003 name a component from ONE entry;
//  * the Daftar Gambar carries at least three rows onto a continuation page.
import 'package:mechx_engine/electrical/power_oneline.dart';
import 'package:mechx_engine/electrical/sources.dart';
import 'package:mechx_engine/network/network.dart';
import 'package:mechx_engine/report/cover_sheet.dart';
import 'package:mechx_engine/report/drawing_chrome.dart';
import 'package:mechx_engine/report/electrical_sld_drawing.dart';
import 'package:mechx_engine/report/plan_detail_sheet.dart'
    show planDetailTypicalName;
import 'package:mechx_engine/report/plan_setting_out.dart';
import 'package:mechx_engine/report/plan_symbols.dart';
import 'package:mechx_engine/sizing/fire_zones.dart' show kFireBreakTankLabel;
import 'package:mechx_engine/units.dart';
import 'package:test/test.dart';

const double _u = 1 / kPlanPaperMmPerPt;

NetNode _n(String id, double x, double y, {int floor = 0}) => NetNode(
    id: id,
    sheetId: floor == 0 ? 's' : 's$floor',
    x: x,
    y: y,
    floorIndex: floor);

List<String> _texts(SldSheet s) => [
      for (final p in s.prims)
        if (p is SldLabel) p.text,
    ];

void main() {
  group('a terminal inside its duct leads out across the outline', () {
    // A horizontal duct centreline y = 0 (x -200..200) drawn true-width:
    // outlines at y = +-10 pt. A key tag (9 pt text) for a terminal at the
    // origin: r = max(0.75 x 9, w/2 + 0.25 x 9) = 6.75 pt (one digit,
    // w = 5.0 pt). Leader-less ring (gap 0.3 x 9 = 2.7): centre 9.45 pt out,
    // its 0.85 r ink box (+-5.74) reaches 3.71..15.19 — across the outline
    // at 10. Every led ring (gap >= 0.8 x 9 = 7.2) clears the outline only
    // beyond it, so its leader from the origin crosses y = +-10: before the
    // fix every slot cost >= 1 and the key was counted unresolved.
    PlanLabelLayout duct() => PlanLabelLayout()
      ..addRun('d', -200, 0, 200, 0)
      ..addRun('d', -200, -10, 200, -10, outline: true)
      ..addRun('d', -200, 10, 200, 10, outline: true);

    LeaderedLabelPlacement key(PlanLabelLayout l, Set<String> carriers) =>
        placePlanLabel(
            ax: 3,
            ay: 0,
            bx: 40,
            by: 0,
            text: '231 L/s 450x300',
            textSize: 9,
            layout: l,
            anchorPoint: (x: 0, y: 0),
            keys: PlanKeyRegistry(),
            keyOnly: true,
            carrierRunIds: carriers);

    test('a foreign terminal cannot cross the outline: counted', () {
      final l = duct();
      key(l, const {});
      expect(l.unresolvedCount, 1);
    });

    test('the terminal standing in duct d leads out clear', () {
      final l = duct();
      final p = key(l, const {'d'});
      expect(l.unresolvedCount, 0);
      // The circle sits outside the duct, its leader across the outline.
      expect(p.keyCircle!.y.abs() - p.keyCircle!.r, greaterThan(10));
      expect(p.leaderAnchor, (x: 0.0, y: 0.0));
    });

    test('the circle itself still clears the outline ink', () {
      // Only the LEADER is exempt: a circle centred on the outline is
      // never taken (the ring at 9.45 pt whose ink box spans the outline).
      final l = duct();
      final p = key(l, const {'d'});
      final c = p.keyCircle!;
      expect((c.y.abs() - 10).abs(), greaterThan(0.85 * c.r));
    });
  });

  group('E-501 prints a user board name verbatim', () {
    // A root board named 'EV charge' and a backed board 'LVMDP mains':
    // both words are fixed English phrases of the one-line table
    // ('charge' -> 'pengisian', 'mains' -> 'PLN'), which the sheet must
    // not apply to project data.
    final ol = buildPowerOneLine(
        const ElectricalSources(generator: GeneratorSource()),
        demand: const ApparentPower(120000),
        mainPanelSub: 'EV charge 250A 4P',
        transferSub: 'LVMDP mains 630A 4P');

    test('the model keeps the data tail beside its sub', () {
      final main = ol.nodeOfKind(PowerNodeKind.mainPanel)!;
      expect(main.sub, 'EV charge 250A 4P');
      expect(main.subData, 'EV charge 250A 4P');
      final ats = ol.nodeOfKind(PowerNodeKind.ats)!;
      expect(ats.sub, 'transfer switch · LVMDP mains 630A 4P');
      expect(ats.subData, 'LVMDP mains 630A 4P');
    });

    for (final l in DrawingLanguage.values) {
      test('${l.name}: the board names print as entered', () {
        final all = _texts(buildPowerOneLineSheet(ol, language: l)).join('|');
        expect(all, contains('EV charge 250A 4P'));
        expect(all, contains('LVMDP mains 630A 4P'));
        expect(all, isNot(contains('EV pengisian')));
        expect(all, isNot(contains('LVMDP PLN')));
      });
    }

    test('the model words before the name are still translated', () {
      final id = _texts(buildPowerOneLineSheet(ol,
              language: DrawingLanguage.indonesian))
          .join('|');
      // The ATS caption wraps at its ' · ' separator: the translated
      // switch word on one line, the board name verbatim on the next.
      final (sw, _) = kDrawingText[DwgText.p1PhTransferSwitch]!;
      expect(id, contains('|$sw|LVMDP mains 630A 4P'));
    });
  });

  group('the typical detail name', () {
    test('any shared <word> collapses to a range', () {
      expect(planDetailTypicalName(const ['Basement 1', 'Basement 2']),
          'TIPIKAL - Basement 1..2');
      expect(
          planDetailTypicalName(const ['Level 2', 'Level 3', 'Level 5'],
              language: DrawingLanguage.english),
          'TYPICAL - Level 2..3, 5');
    });

    test('mixed words fall back to the joined names', () {
      expect(planDetailTypicalName(const ['Lantai 2', 'Level 3']),
          'TIPIKAL - Lantai 2, Level 3');
    });
  });

  group('a dimension line keeps a tag descender band clear', () {
    // The K-4 frame: 1 sheet px = 1 pt, y flipped, 0.02 m/px. A riser at
    // (160, 200) tied to column A at x = 100: (160 - 100) x 0.02 = 1.2 m ->
    // '1200'; its first dimension line is y = -210, the other side -190.
    // A text box (a tag) over x 104..112 whose baseline (its maxY) sits
    // 0.5 pt above the line: within the descender band 0.15 em x 9 pt =
    // 1.35 pt, so the line takes the other side (placed, not dropped). The
    // box clears both extension lines (x = 100 and 160) by more than 1.35.
    const cols = ReferenceGrid(columns: [GridAxis('A', 100)]);
    final rn = [_n('r', 160, 200), _n('ru', 160, 200, floor: 1)];
    const re = NetEdge(
        id: 'rr',
        fromId: 'r',
        toId: 'ru',
        service: ServiceType.coldWater,
        kind: EdgeKind.riser);
    ({List<PlanTieDimension> dims, int skipped}) place(double baseline) =>
        placeSettingOutDimensions(
            net: Network(nodes: rn, edges: [re]),
            sheetId: 's',
            floorIndex: 0,
            map: (x, y) => (x: x, y: -y),
            unitsPerMm: _u,
            grid: cols,
            metersPerPixel: 0.02,
            layout: PlanLabelLayout()
              ..addTextBox(
                  (minX: 104, minY: baseline - 7, maxX: 112, maxY: baseline)));

    test('the band constant', () {
      expect(kPlanDimTagDescenderEm, 0.15);
    });

    test('a tag foot 0.5 pt above the line: the other side', () {
      final r = place(-210.5);
      expect(r.dims.single.text, '1200');
      expect(r.dims.single.dimension.y1, -190.0);
    });

    test('a tag foot 2 pt above the line: the line stays', () {
      // 2.0 pt > 1.35 pt band.
      final r = place(-212.0);
      expect(r.dims.single.dimension.y1, -210.0);
    });
  });

  group('one fallback rule for a chrome-less export', () {
    test('frame text English, stamps the default language', () {
      expect(chromeFrameStrings(null).language, DrawingLanguage.english);
      expect(chromeStampLanguage(null), kDefaultDrawingLanguage);
      const id = DrawingChrome(language: DrawingLanguage.indonesian);
      expect(chromeFrameStrings(id).language, DrawingLanguage.indonesian);
      expect(chromeStampLanguage(id), DrawingLanguage.indonesian);
    });
  });

  group('a plan legend and G-003 name a component alike', () {
    for (final c in NodeComponent.values) {
      test(c.name, () {
        const t = DrawingStrings(DrawingLanguage.english);
        expect(t.componentName(c), componentLegendName(c));
        // The canvas label, passed as the row's English, is the same entry.
        expect(t.componentName(c, en: c.label), componentLegendName(c));
      });
    }

    test('a derived name prints as given', () {
      const t = DrawingStrings(DrawingLanguage.english);
      expect(t.componentName(NodeComponent.roofTank, en: kFireBreakTankLabel),
          kFireBreakTankLabel);
    });
  });

  group('the Daftar Gambar carry rule', () {
    DrawingListEntry e(int i) =>
        DrawingListEntry(number: 'M-$i', title: 'T$i', revision: 'A', date: '');

    test('a 26-row register carries five rows onto page 2', () {
      // 24 rows of one unit fill page 1; rows 25, 26 would print alone.
      // Round P fix — the register's carry rule is 5 drawings
      // ([kDrawingListMinCarryRows]; a 3-row continuation page printed as a
      // near-empty sheet): the last page takes rows 22-24, page 1 keeps 21.
      final pages = drawingListPages([for (var i = 1; i <= 26; i++) e(i)]);
      expect([for (final p in pages) p.length], [21, kDrawingListMinCarryRows]);
    });

    test('a register that fills one page is untouched', () {
      final pages = drawingListPages([for (var i = 1; i <= 24; i++) e(i)]);
      expect([for (final p in pages) p.length], [24]);
    });
  });
}
