// Round P (2026-11-28) — typical installation details M-701 / E-701, the
// app side.
//
// P-3 persistence: the per-detail mode (auto / always / never) and the
// engineer's value per `<detail>.<letter>` live in Document control — ONE
// settings undo step per setter, an equal edit records none (whatever the
// insertion order of the stored maps), and both round-trip additively in
// `.mechx` and the autosave document; an older file loads with the
// defaults, and unknown detail tokens / letters are dropped.
//
// P-4 wiring: the package lists M-701 (after M-601) and E-701 (after E-601)
// and writes `<stem>-mechanical-typical.*` / `-electrical-typical.*` exactly
// when a detail of that drawing is issued; E-701 only with the rest of the
// electrical set; turning every detail Never removes the rows and prunes
// the files; the Document control card switches a detail.
import 'dart:convert' show latin1;
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mechx/data/autosave.dart';
import 'package:mechx/data/project_document.dart';
import 'package:mechx/store/document_control_store.dart';
import 'package:mechx/store/history_store.dart';
import 'package:mechx/store/typical_details_store.dart';
import 'package:mechx/ui/inspector/project_panel.dart'
    show writeSubmittalPackageToDir;
import 'package:mechx/ui/shell/document_control_card.dart';
import 'package:mechx/ui/theme/mechx_theme.dart';
import 'package:mechx_engine/geometry/building.dart';
import 'package:mechx_engine/network/network.dart';
import 'package:mechx_engine/report/typical_details.dart';
import 'package:mechx_engine/report/file_names.dart' show safeFileStem;
import 'package:mechx_engine/units.dart';

import 'reference_drawing_loader.dart';

ProviderContainer _c() {
  final c = ProviderContainer();
  addTearDown(c.dispose);
  return c;
}

void main() {
  group('P3 — persistence', () {
    test('each setter is one undo step; an equal edit records none', () {
      final c = _c();
      final dc = c.read(documentControlProvider.notifier);
      DocumentControl s() => c.read(documentControlProvider);
      void undo() => c.read(historyProvider.notifier).undo();
      bool canUndo() => c.read(historyProvider.notifier).canUndo;

      expect(canUndo(), isFalse);
      dc.setTypicalDetailMode(TypicalDetail.pumpSet, TypicalDetailMode.never);
      dc.setTypicalDetailMode(TypicalDetail.pumpSet, TypicalDetailMode.never);
      dc.setTypicalDetailValue(TypicalDetail.pipeHanger, 'S', '  2 m ');
      dc.setTypicalDetailValue(TypicalDetail.pipeHanger, 'S', '2 m');
      dc.setTypicalDetailValue(TypicalDetail.pipeHanger, 'Q', 'x'); // no letter
      dc.setTypicalDetailMode(TypicalDetail.pipeHanger, TypicalDetailMode.auto);
      expect(s().typicalDetailModes, {
        TypicalDetail.pumpSet: TypicalDetailMode.never,
      });
      expect(s().typicalDetailValues, {'pipeHanger.S': '2 m'});
      expect(
        s().typicalDetailOptions.valueOf(TypicalDetail.pipeHanger, 'S'),
        '2 m',
      );

      undo();
      expect(s().typicalDetailValues, isEmpty);
      undo();
      expect(s().typicalDetailModes, isEmpty);
      expect(canUndo(), isFalse);

      // Clearing a value removes it (one step).
      dc.setTypicalDetailValue(TypicalDetail.sleeveFireStop, 'A', '25 mm');
      dc.setTypicalDetailValue(TypicalDetail.sleeveFireStop, 'A', '   ');
      expect(s().typicalDetailValues, isEmpty);
      undo();
      expect(s().typicalDetailValues, {'sleeveFireStop.A': '25 mm'});
    });

    test('an equal state in another insertion order records nothing', () {
      final c = _c();
      final dc = c.read(documentControlProvider.notifier);
      dc.set(
        const DocumentControl(
          typicalDetailModes: {
            TypicalDetail.pumpSet: TypicalDetailMode.never,
            TypicalDetail.hydrantBox: TypicalDetailMode.always,
          },
          typicalDetailValues: {'pipeHanger.S': 'a', 'pipeHanger.R': 'b'},
        ),
      );
      // Re-setting a member to its current value builds the maps in a new
      // order; the signature is sorted, so no step is recorded.
      dc.setTypicalDetailMode(TypicalDetail.pumpSet, TypicalDetailMode.never);
      dc.setTypicalDetailValue(TypicalDetail.pipeHanger, 'S', 'a');
      expect(c.read(historyProvider.notifier).canUndo, isFalse);
    });

    test('round-trips through .mechx / autosave; defaults write no key', () {
      final a = _c();
      final plain = buildDocument(a.read).toJson()['settings'] as Map;
      expect(plain.containsKey('typicalDetailModes'), isFalse);
      expect(plain.containsKey('typicalDetailValues'), isFalse);

      a.read(documentControlProvider.notifier)
        ..setTypicalDetailMode(
          TypicalDetail.sprinklerHead,
          TypicalDetailMode.never,
        )
        ..setTypicalDetailMode(
          TypicalDetail.panelEarthing,
          TypicalDetailMode.always,
        )
        ..setTypicalDetailValue(TypicalDetail.panelEarthing, 'R', '5 ohm');
      final json = buildDocument(a.read).toJson()['settings'] as Map;
      expect(json['typicalDetailModes'], {
        'sprinklerHead': 'never',
        'panelEarthing': 'always',
      });
      expect(json['typicalDetailValues'], {'panelEarthing.R': '5 ohm'});
      final doc = ProjectDocument.decode(buildDocument(a.read).encode());
      final b = _c();
      applyDocument(b.read, doc);
      final s = b.read(documentControlProvider);
      expect(s.typicalDetailModes, {
        TypicalDetail.sprinklerHead: TypicalDetailMode.never,
        TypicalDetail.panelEarthing: TypicalDetailMode.always,
      });
      expect(s.typicalDetailValues, {'panelEarthing.R': '5 ohm'});
    });

    test('an older file loads with the defaults; unknown entries drop', () {
      const doc = ProjectDocument(
        projectName: 'X',
        floors: [Floor('G', Length(3))],
        calibrations: {},
        sheets: [],
        network: Network(),
        settings: DesignSettings(),
      );
      final json = doc.toJson();
      final s = ProjectDocument.fromJson(json).settings;
      expect(s.typicalDetailModes, isEmpty);
      expect(s.typicalDetailValues, isEmpty);
      (json['settings'] as Map)['typicalDetailModes'] = {
        'pumpSet': 'never',
        'ductHanger': 'always',
        'hydrantBox': 'sometimes',
      };
      (json['settings'] as Map)['typicalDetailValues'] = {
        'pipeHanger.S': '2 m',
        'pipeHanger.Z': 'x',
        'ductHanger.S': 'y',
      };
      final s2 = ProjectDocument.fromJson(json).settings;
      expect(s2.typicalDetailModes, {
        TypicalDetail.pumpSet: TypicalDetailMode.never,
      });
      expect(s2.typicalDetailValues, {'pipeHanger.S': '2 m'});
    });
  });

  group('P4 — wiring', () {
    Future<WidgetRef> mount(WidgetTester tester, ProviderContainer c) async {
      late WidgetRef ref;
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: c,
          child: Directionality(
            textDirection: TextDirection.ltr,
            child: Consumer(
              builder: (context, r, _) {
                ref = r;
                return const SizedBox.shrink();
              },
            ),
          ),
        ),
      );
      await tester.pump();
      return ref;
    }

    testWidgets('the package issues M-701 / E-701 exactly when issued', (
      tester,
    ) async {
      final spec = kRefDrawingSpecs.firstWhere((s) => s.key == 'shophouse');
      final c = ProviderContainer();
      addTearDown(c.dispose);
      await tester.runAsync(() => loadRefDrawingSpec(c, spec));
      final ref = await mount(tester, c);
      final tmp = Directory.systemTemp.createTempSync('p4_pkg_');
      addTearDown(() => tmp.deleteSync(recursive: true));
      final stem = safeFileStem(spec.projectName);
      String cover() => latin1.decode(
        File('${tmp.path}/$stem-00-cover-sheets.pdf').readAsBytesSync(),
      );
      bool has(String suffix) => File('${tmp.path}/$stem-$suffix').existsSync();

      final hasElectrical = c.read(typicalDetailsHasElectricalProvider);
      expect(
        c.read(issuedTypicalDetailsProvider(TypicalDetailSheet.mechanical)),
        isNotEmpty,
      );
      await tester.runAsync(() => writeSubmittalPackageToDir(ref, tmp.path));
      expect(has('mechanical-typical.pdf'), isTrue);
      expect(has('mechanical-typical.dxf'), isTrue);
      expect(cover(), contains('M-701'));
      // Round P fix — the register reads by discipline: M-701 is listed
      // after M-601 and before every E sheet.
      final reg = cover();
      expect(reg.indexOf('M-701'), greaterThan(reg.indexOf('M-601')));
      if (hasElectrical) {
        expect(reg.indexOf('M-701'), lessThan(reg.indexOf('E-101')));
      }
      // P-6 — G-004 points to the issued typical-detail drawings.
      expect(cover(), contains('Detail tipikal pemasangan sesuai lembar M-701'));
      // E-701 travels with the rest of the electrical set.
      expect(has('electrical-typical.pdf'), hasElectrical);
      expect(has('electrical-sld.pdf'), hasElectrical);
      expect(cover().contains('E-701'), hasElectrical);

      // Every detail Never: no rows, the files of the earlier issue pruned.
      final dc = c.read(documentControlProvider.notifier);
      for (final d in TypicalDetail.values) {
        dc.setTypicalDetailMode(d, TypicalDetailMode.never);
      }
      final removed = <String>[];
      await tester.runAsync(
        () => writeSubmittalPackageToDir(ref, tmp.path, removedOut: removed),
      );
      expect(has('mechanical-typical.pdf'), isFalse);
      expect(has('mechanical-typical.dxf'), isFalse);
      expect(has('electrical-typical.pdf'), isFalse);
      expect(cover(), isNot(contains('M-701')));
      expect(cover(), isNot(contains('E-701')));
      expect(cover(), isNot(contains('Detail tipikal pemasangan')));
      expect(
        removed.where((p) => p.contains('-typical.')).length,
        hasElectrical ? 4 : 2,
      );

      // Always prints a detail the model does not draw — but never E-701
      // without the electrical set.
      dc.setTypicalDetailMode(TypicalDetail.pumpSet, TypicalDetailMode.always);
      expect(
        c.read(issuedTypicalDetailsProvider(TypicalDetailSheet.mechanical)),
        [TypicalDetail.pumpSet],
      );
    });

    test('E-701 never issues without the electrical set', () {
      final c = _c();
      c
          .read(documentControlProvider.notifier)
          .setTypicalDetailMode(
            TypicalDetail.panelEarthing,
            TypicalDetailMode.always,
          );
      expect(c.read(typicalDetailsHasElectricalProvider), isFalse);
      expect(
        c.read(issuedTypicalDetailsProvider(TypicalDetailSheet.electrical)),
        isEmpty,
      );
      expect(
        c.read(issuedTypicalDetailsProvider(TypicalDetailSheet.mechanical)),
        isEmpty,
      );
    });

    testWidgets('the Document control card switches a detail', (tester) async {
      final c = ProviderContainer();
      addTearDown(c.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: c,
          child: MediaQuery(
            data: const MediaQueryData(),
            child: Directionality(
              textDirection: TextDirection.ltr,
              child: MechXTheme(
                data: MechXThemeData.dark,
                child: const Align(
                  alignment: Alignment.topLeft,
                  child: SizedBox(
                    width: 320,
                    height: 600,
                    child: SingleChildScrollView(child: TypicalDetailsEditor()),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final never = find.byKey(const ValueKey('doc-typical-pumpSet-never'));
      await tester.ensureVisible(never);
      await tester.pumpAndSettle();
      await tester.tap(never);
      await tester.pumpAndSettle();
      expect(c.read(documentControlProvider).typicalDetailModes, {
        TypicalDetail.pumpSet: TypicalDetailMode.never,
      });
      // Round P fix — an Always earthing detail without the electrical set
      // says it is not issued (E-701 travels with the electrical set).
      const notIssued = ValueKey('doc-typical-panelEarthing-not-issued');
      expect(find.byKey(notIssued), findsNothing);
      final always = find.byKey(
        const ValueKey('doc-typical-panelEarthing-always'),
      );
      await tester.ensureVisible(always);
      await tester.pumpAndSettle();
      await tester.tap(always);
      await tester.pumpAndSettle();
      expect(find.byKey(notIssued), findsOneWidget);
    });
  });
}
