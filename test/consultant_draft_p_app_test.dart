// Round P (2026-11-28) — typical installation details M-701 / E-701, the
// app side.
//
// P-3 persistence: the per-detail mode (auto / always / never) and the
// engineer's value per `<detail>.<letter>` live in Document control — ONE
// settings undo step per setter, an equal edit records none (whatever the
// insertion order of the stored maps), and both round-trip additively in
// `.mechx` and the autosave document; an older file loads with the
// defaults, and unknown detail tokens / letters are dropped.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mechx/data/autosave.dart';
import 'package:mechx/data/project_document.dart';
import 'package:mechx/store/document_control_store.dart';
import 'package:mechx/store/history_store.dart';
import 'package:mechx_engine/geometry/building.dart';
import 'package:mechx_engine/network/network.dart';
import 'package:mechx_engine/report/typical_details.dart';
import 'package:mechx_engine/units.dart';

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
}
