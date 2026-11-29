// Consultant-draft round N — remaining language gaps and sheet composition.
//
// N-1: the table mechanics. Every [DwgText] key has an (Indonesian,
// English) pair, both sides non-empty and carrying the SAME `{placeholder}`
// set, whichever part file holds it; the untranslated tokens are words a
// sheet prints the same in every language, so none of them is a table side.
//
// N-2: the electrical single-line family (E-201 / E-601 board schedule, the
// E-301 / E-401 source spine, overview and riser, E-501) prints in the
// drawing language: no residual word of the other language, the same
// primitives and labels in every language (only the words differ), the same
// legend rows, the same page counts, and the power one-line MODEL untouched.
import 'package:mechx_engine/electrical/advanced_study.dart';
import 'package:mechx_engine/electrical/cable_family.dart';
import 'package:mechx_engine/electrical/compute.dart';
import 'package:mechx_engine/electrical/fault.dart';
import 'package:mechx_engine/electrical/panel_results.dart';
import 'package:mechx_engine/report/drawing_chrome.dart';
import 'package:mechx_engine/report/electrical_pagination.dart';
import 'package:mechx_engine/report/electrical_pdf_export.dart';
import 'package:mechx_engine/report/electrical_sld_drawing.dart';
import 'package:mechx_engine/standards/puil.dart';
import 'package:mechx_engine/units.dart';
import 'package:test/test.dart';

import 'reference/apartment.dart' as apt;
import 'reference/house.dart' as house;
import 'reference/office.dart' as office;
import 'reference/reference_building.dart';
import 'reference/shophouse.dart' as shophouse;
import 'reference/tower.dart' as tower;

Set<String> _placeholders(String s) =>
    {for (final m in RegExp(r'\{(\w+)\}').allMatches(s)) m.group(1)!};

ElectricalSystemResult _solve(ReferenceBuilding b) {
  final fault = estimatedServiceFaultLevelA(b.electrical) ??
      const Current(defaultLvUtilityFaultKa * 1000);
  return computeSystem(const PuilProfile(), b.electrical,
      calibrationBySheet: b.calibrations,
      building: b.building,
      originFaultLevel: fault,
      busbarClearingTimeS: 0.1,
      phaseReassignThresholdA: 1.0);
}

/// English words the N-2 builders composed before the round; none may print
/// on an Indonesian sheet (project data excluded: the reference fixtures'
/// board / way names carry none of these).
const List<String> _kEnglishResidue = [
  'Incomer', 'Cu bus', 'demand', 'imbalance', 'clipped', 'leads ',
  'no-OL', 'backs ', 'autonomy', 'SPARE', 'CONNECTED', 'DEMAND',
  'Essential', 'Source', 'Earth', 'Board', 'Curve', 'Normal supply',
  'supply chain', 'earthing point', 'Finished floor', 'circuit breaker',
  'Breaking capacity', 'Voltage drop', 'Residual current', 'outer diameter',
  'cable tray', 'metering', 'Tier ', ' more', 'TYPICAL', 'STATION',
  'SUPPLY', 'SOLAR PV', 'BATTERY', 'TRANSFORMER', 'LV main', 'MV main',
  'SECTION', 'feeds ', 'Power one-line', 'Standby', 'NO BOARDS',
  'FEEDERS PER', 'CABLE · PROTECTION', 'REMARKS', 'CONDUCTOR',
];

/// Indonesian words the N-2 table prints; none may print on an English
/// sheet.
const List<String> _kIndonesianResidue = [
  'Incoming', 'Busbar Cu', 'kebutuhan', 'selisih fasa', 'klem',
  'kabel motor', 'mem-backup', 'otonomi', 'CADANGAN', 'TERPASANG',
  'KEBUTUHAN', 'Esensial', 'Sumber', 'Pembumian', 'Kurva', 'Suplai',
  'pembumian', 'Elevasi', 'Pemutus', 'Jatuh tegangan', 'Pengaman',
  'Tingkat', ' lagi', 'TIPIKAL', 'GARDU', 'SUPLAI', 'PLTS', 'BATERAI',
  'TRAFO 6', 'panel utama', 'SEKSI', 'memasok', 'Diagram daya', 'Siaga',
  'TANPA PANEL', 'FEEDER PER PANEL', 'KABEL · PENGAMAN', 'KETERANGAN',
  'PENGHANTAR', 'GRUP', 'LANJUT',
];

List<String> _texts(SldSheet s) => [
      for (final p in s.prims)
        if (p is SldLabel) p.text,
      for (final e in s.legend) ...[e.code, e.meaning],
      s.supplyNote,
    ];

List<String> _residue(SldSheet s, List<String> words) => [
      for (final t in _texts(s))
        for (final w in words)
          if (t.contains(w)) '$w in "$t"',
    ];

void main() {
  group('N-1 table mechanics', () {
    test('every key has a pair with the same placeholders on both sides',
        () {
      for (final k in DwgText.values) {
        final pair = kDrawingText[k];
        expect(pair, isNotNull, reason: '$k has no table entry');
        final (id, en) = pair!;
        expect(id.trim(), isNotEmpty, reason: '$k ID side');
        expect(en.trim(), isNotEmpty, reason: '$k EN side');
        expect(_placeholders(id), _placeholders(en), reason: '$k');
      }
      expect(kDrawingText.length, DwgText.values.length);
    });

    test('untranslated tokens are tokens, not sentences', () {
      for (final t in kDrawingUntranslatedTokens) {
        expect(t.contains(' '), isFalse, reason: t);
      }
      // The riser function words stay tokens (part of the pipe tag).
      expect(kDrawingUntranslatedTokens,
          containsAll(['GRAVITASI', 'BOOSTER', 'TRANSFER']));
    });
  });

  group('N-2 electrical single-line family', () {
    test('the English side of each moved literal is the old literal', () {
      // The literals the builders printed before round N-2 (English ones
      // byte for byte; the formerly Indonesian ones on the ID side).
      const en = {
        DwgText.elIncomerLine:
            'Incomer {breaker}  {system}  {v}V  Cu bus {bus}  demand {demand}',
        DwgText.elNoOlTrip: 'no-OL trip (fire)',
        DwgText.elKwhDirect: 'kWh direct',
        DwgText.elBacks: 'backs {a} of {b} kW ({p}%)',
        DwgText.elSrcPlnMv: 'PLN MV STATION {kv} kV{cap}',
        DwgText.elLgTx: 'Service transformer (MV / LV)',
        DwgText.elWarnRaise: 'RAISE THE SUBSCRIBED DAYA',
        DwgText.elStarterDol: 'Direct-on-line starter',
        DwgText.p1SourcesPresent: 'Power one-line - {sources}',
      };
      en.forEach((k, v) => expect(kDrawingText[k]!.$2, v, reason: '$k'));
      const id = {
        DwgText.elColWay: 'GRUP',
        DwgText.elColConductor: 'PENGHANTAR',
        DwgText.elColLoad: 'DAYA',
        DwgText.elColRemarks: 'KETERANGAN',
        DwgText.elSpare: 'CADANGAN',
        DwgText.elConnected: 'TERPASANG',
        DwgText.elDemandHead: 'KEBUTUHAN',
        DwgText.elTypical: '{range} (TIPIKAL x{n})',
        DwgText.elNoPanelAbove: 'TANPA PANEL, DI ATAS:',
      };
      id.forEach((k, v) => expect(kDrawingText[k]!.$1, v, reason: '$k'));
    });

    test('cable families: one table, the English side the old description',
        () {
      for (final f in ['NYY', 'NYM', 'NYA', 'NYAF', 'FRC', 'BC', 'XYZ']) {
        expect(cableFamilyDescription(f), drawingCableFamilyDescription(f).$2);
      }
      expect(cableFamilyDescription('NYY'),
          'Power cable, PVC 0.6/1 kV (feeders / sub-mains)');
      expect(cableFamilyDescription('XYZ'), 'Cable construction (XYZ)');
    });

    final buildings = <String, ReferenceBuilding Function()>{
      'house': house.buildHouse,
      'shophouse': shophouse.buildShophouse,
      'office': office.buildOffice,
      'apartment': apt.buildApartment,
      'tower': tower.buildTower,
    };
    for (final MapEntry(key: name, value: build) in buildings.entries) {
      group(name, () {
        final b = build();
        final r = _solve(b);
        final adv = computeAdvancedStudy(const PuilProfile(), b.electrical, r);
        Map<DrawingLanguage, List<SldSheet>> perLanguage(
                List<SldSheet> Function(DrawingLanguage) f) =>
            {for (final l in DrawingLanguage.values) l: f(l)};
        final families = <String, Map<DrawingLanguage, List<SldSheet>>>{
          'E-201 detail': perLanguage((l) => [
                buildElectricalSld(
                    project: b.electrical, result: r, language: l),
              ]),
          'E-301 overview': perLanguage((l) => [
                buildElectricalOverview(
                    project: b.electrical,
                    result: r,
                    sourceChain: true,
                    language: l),
              ]),
          'E-401 riser': perLanguage((l) => [
                buildElectricalRiser(
                    project: b.electrical,
                    result: r,
                    building: b.building,
                    sourceChain: true,
                    language: l),
              ]),
          'spine (canvas)': perLanguage((l) => [
                buildElectricalSourceSpine(
                    project: b.electrical,
                    result: r,
                    horizontal: true,
                    language: l),
              ]),
          if (adv.powerOneLine != null)
            'E-501 power one-line': perLanguage((l) => [
                  buildPowerOneLineSheet(adv.powerOneLine!, language: l),
                ]),
          for (final id in r.order.take(3))
            'E-601 $id': perLanguage((l) => [
                  buildElectricalPanelDetail(
                      project: b.electrical,
                      result: r,
                      panelId: id,
                      language: l),
                ]),
        };

        test('no residual word of the other language', () {
          for (final MapEntry(key: f, value: m) in families.entries) {
            for (final s in m[DrawingLanguage.indonesian]!) {
              expect(_residue(s, _kEnglishResidue), isEmpty, reason: f);
            }
            for (final s in m[DrawingLanguage.english]!) {
              expect(_residue(s, _kIndonesianResidue), isEmpty, reason: f);
            }
          }
        });

        test('same geometry and legend rows in every language', () {
          for (final MapEntry(key: f, value: m) in families.entries) {
            final en = m[DrawingLanguage.english]!.single;
            for (final l in DrawingLanguage.values) {
              final s = m[l]!.single;
              // (A label count may differ only where a longer name wraps in
              // its box onto two lines — the box itself is unchanged.)
              // Legend triggers read the composed strings: a translated body
              // keeps every row it triggers in English.
              expect(s.legend.length, en.legend.length, reason: '$f $l');
              // Geometry is language-free: every non-label primitive equal.
              expect(
                  [for (final p in s.prims) if (p is! SldLabel) '$p'],
                  [for (final p in en.prims) if (p is! SldLabel) '$p'],
                  reason: '$f $l');
            }
            // Bilingual body text is the Indonesian (one language per cell).
            expect(
                _texts(m[DrawingLanguage.bilingual]!.single)
                    .where((t) => t.contains(' / ') == false)
                    .toSet()
                    .difference(
                        _texts(m[DrawingLanguage.indonesian]!.single).toSet()),
                isEmpty,
                reason: f);
          }
        });

        test('E-201 / E-301 / E-401 page counts and legibility per language',
            () {
          final counts = <DrawingLanguage, List<Object?>>{};
          for (final l in DrawingLanguage.values) {
            final chrome = DrawingChrome(language: l);
            final detail = electricalSldDetailSheets(
                project: b.electrical, result: r, chrome: chrome);
            final ov = paginatedElectricalOverviewSheets(
                project: b.electrical,
                result: r,
                sourceChain: true,
                chrome: chrome);
            final rs = paginatedElectricalRiserSheets(
                project: b.electrical,
                result: r,
                building: b.building,
                sourceChain: true,
                chrome: chrome);
            counts[l] = [
              detail.length,
              ov.length,
              rs.length,
              for (final s in [...ov, ...rs]) s.belowMinLabelPt,
            ];
          }
          // The bilingual set (the issued default, whose body text IS the
          // Indonesian) and the Indonesian set issue the same pages. An
          // English set never issues MORE: a shorter English word can only
          // grow further (the tower's LVMDP schedule: its 'GRUP' head prints
          // at 6.26 pt on one page — the pre-round-N bilingual sheet did
          // too — where 'WAY' reaches 7 pt, so the English E-201 is one page
          // shorter).
          expect(counts[DrawingLanguage.bilingual],
              counts[DrawingLanguage.indonesian]);
          final en = counts[DrawingLanguage.english]!;
          final id = counts[DrawingLanguage.indonesian]!;
          expect(en.length, id.length);
          expect(en[0] as int, lessThanOrEqualTo(id[0] as int));
          expect(en.sublist(1), id.sublist(1));
        });
      });
    }

    test('the power one-line MODEL stays English; an English E-501 prints it '
        'verbatim', () {
      final b = tower.buildTower();
      final r = _solve(b);
      final ol = computeAdvancedStudy(const PuilProfile(), b.electrical, r)
          .powerOneLine!;
      expect(ol.nodes.map((n) => n.label), contains('Main LV bus'));
      final en = _texts(
          buildPowerOneLineSheet(ol, language: DrawingLanguage.english));
      for (final n in ol.nodes) {
        expect(en, contains(n.label), reason: n.label);
      }
      final id = _texts(buildPowerOneLineSheet(ol));
      expect(id, isNot(contains('Main LV bus')));
    });

    test('the legend trigger strings are the printed strings', () {
      // A 1-phase sub-metered board prints the whole-current meter token;
      // its legend row keys it in the sheet's own language.
      final b = house.buildHouse();
      final r = _solve(b);
      for (final l in DrawingLanguage.values) {
        final s = buildElectricalSld(project: b.electrical, result: r, language: l);
        final printed = {
          for (final p in s.prims)
            if (p is SldLabel) p.text,
        };
        final total = DrawingStrings(l);
        // The TOTAL row is keyed with the composed TOTAL code.
        expect(
            s.legend.map((e) => e.code),
            contains('${total.note(DwgText.elConnected)} / '
                '${total.note(DwgText.elDemandHead)}'),
            reason: '$l');
        expect(
            printed.any((t) => t.startsWith(
                '${total.note(DwgText.elTotal)}  '
                '${total.header(DwgText.elConnected)} ')),
            isTrue,
            reason: '$l');
      }
    });
  });
}
