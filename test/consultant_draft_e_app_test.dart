/// Consultant-draft round E (2026-11-28) — the unplaced electrical items the
/// issued layout no longer lists are a typed, locatable design issue
/// (`electrical-unplaced:<panel>`, info), and placing them clears it.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mechx/store/design_issues_store.dart';
import 'package:mechx/store/electrical_store.dart';
import 'package:mechx_engine/electrical/geo_length.dart';
import 'package:mechx_engine/electrical/load_kind.dart';
import 'package:mechx_engine/electrical/model.dart';

ProviderContainer _container() {
  final c = ProviderContainer();
  addTearDown(c.dispose);
  return c;
}

const _pos = LayoutPos(sheetId: 's1', floorIndex: 0, x: 100, y: 100);

/// MDP placed with one placed and one unplaced load; DB-1 (fed by MDP)
/// placed nowhere.
ElectricalProject _project() => const ElectricalProject(
  id: 'p',
  name: 'P',
  panels: [
    ElectricalPanel(
      id: 'MDP',
      name: 'MDP',
      layoutPos: _pos,
      circuits: [
        ElectricalCircuit(
          id: 'f',
          name: 'Feeder DB-1',
          loadKind: LoadKind.feeder,
          feedsPanelId: 'DB1',
        ),
        ElectricalCircuit(
          id: 'a',
          name: 'Lighting',
          loadKind: LoadKind.lighting,
          isLighting: true,
          loadW: 500,
          loadPos: LayoutPos(sheetId: 's1', floorIndex: 0, x: 300, y: 100),
        ),
        ElectricalCircuit(
          id: 'b',
          name: 'Socket',
          loadKind: LoadKind.socket,
          loadW: 1000,
        ),
      ],
    ),
    ElectricalPanel(
      id: 'DB1',
      name: 'DB-1',
      sourceType: PanelSource.feeder,
      fedByCircuitId: 'f',
    ),
  ],
);

List<DesignIssue> _unplaced(ProviderContainer c) => c
    .read(designIssuesProvider)
    .where((i) => i.kind.startsWith('electrical-unplaced:'))
    .toList();

void main() {
  test('the issue appears per board, info, located on the panel', () {
    final c = _container();
    c.read(electricalProjectProvider.notifier).setProject(_project());
    final issues = _unplaced(c);
    expect(issues.map((i) => i.kind).toList(), [
      'electrical-unplaced:DB1',
      'electrical-unplaced:MDP',
    ]);
    for (final i in issues) {
      expect(i.severity, IssueSeverity.info);
      expect(i.locate?.panelId, i.kind.split(':').last);
      expect(i.locate?.sheetId, '');
    }
    expect(issues.first.message, contains('DB-1'));
    expect(issues.last.message, contains('1 load'));
    expect(issues.last.message, isNot(contains('1 loads')));
  });

  test('placing every item clears the issue', () {
    final c = _container();
    final ctrl = c.read(electricalProjectProvider.notifier)
      ..setProject(_project());
    expect(_unplaced(c), hasLength(2));
    ctrl.setPanelLayoutPos(
      'DB1',
      const LayoutPos(sheetId: 's1', floorIndex: 0, x: 100, y: 400),
    );
    expect(_unplaced(c).map((i) => i.kind), ['electrical-unplaced:MDP']);
    ctrl.setLoadPos(
      'MDP',
      'b',
      const LayoutPos(sheetId: 's1', floorIndex: 0, x: 300, y: 400),
    );
    expect(_unplaced(c), isEmpty);
  });

  test('no issue while nothing is placed (layout not started)', () {
    final c = _container();
    c
        .read(electricalProjectProvider.notifier)
        .setProject(
          const ElectricalProject(
            panels: [
              ElectricalPanel(
                id: 'MDP',
                name: 'MDP',
                circuits: [ElectricalCircuit(id: 'a', name: 'A', loadW: 100)],
              ),
            ],
          ),
        );
    expect(_unplaced(c), isEmpty);
  });

  test('never claimed by the electrical: compliance prefix', () {
    final c = _container();
    c.read(electricalProjectProvider.notifier).setProject(_project());
    for (final i in _unplaced(c)) {
      expect(i.kind.startsWith('electrical:'), isFalse);
    }
  });
}
