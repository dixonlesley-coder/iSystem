// Round L, stage L-9 — the Review info issue `runs-off-square:<sheetId>`.
//
// Judge-only and locatable: one row per sheet carrying a run that lies on
// neither an axis nor a 45-degree diagonal (the pure `offSquareRunIds`). A
// run under the sheet's minimum Straighten leg is not counted, so the row can
// always be cleared; Straighten clears it. The five reference buildings are
// square and raise none.
import 'dart:ui' show Size;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mechx/store/design_issues_store.dart';
import 'package:mechx/store/models/sheet.dart';
import 'package:mechx/store/network_store.dart';
import 'package:mechx/store/project_store.dart';
import 'package:mechx/store/sheets_store.dart';
import 'package:mechx_engine/geometry/building.dart';
import 'package:mechx_engine/geometry/scale_calibration.dart';
import 'package:mechx_engine/network/network.dart';
import 'package:mechx_engine/standards/sni.dart';
import 'package:mechx_engine/units.dart';

import 'reference_drawing_loader.dart';

NetNode _n(String id, String sheet, double x, double y,
        {PlumbingFixture? fixture}) =>
    NetNode(
        id: id,
        sheetId: sheet,
        x: x,
        y: y,
        floorIndex: sheet == 's1' ? 0 : 1,
        role: fixture != null ? NodeRole.fixture : NodeRole.main,
        fixture: fixture);

NetEdge _cw(String id, String a, String b, {EdgeKind kind = EdgeKind.run}) =>
    NetEdge(
        id: id, fromId: a, toId: b, service: ServiceType.coldWater, kind: kind);

ProviderContainer _container(Network net) {
  final c = ProviderContainer();
  addTearDown(c.dispose);
  c.read(sheetsControllerProvider.notifier).loadSheets(
    const [
      Sheet(id: 's1', name: 'Lantai 1', sizePx: Size(1000, 1000)),
      Sheet(id: 's2', name: 'Lantai 2', sizePx: Size(1000, 1000)),
    ],
    sheetFloors: const {'s1': 0, 's2': 1},
  );
  c.read(projectControllerProvider.notifier)
    ..setFloors(const [Floor('L1', Length(4.0)), Floor('L2', Length(4.0))])
    // 0.02 m/px: the minimum Straighten leg 0.10 m is 5 px.
    ..setCalibration('s1', const ScaleCalibration(0.02))
    ..setCalibration('s2', const ScaleCalibration(0.02));
  c.read(networkControllerProvider.notifier).loadNetwork(net);
  return c;
}

List<DesignIssue> _offSquare(ProviderContainer c) => [
      for (final i in c.read(designIssuesProvider))
        if (i.kind.startsWith('runs-off-square')) i,
    ];

void main() {
  // Lantai 1: a main W-T on the x axis, a riser T-U to Lantai 2, and three
  // branches from T: `d1` (100, 40) and `d2` (-80, 60) off square, `k` on
  // the 45-degree diagonal, `sh` 3 px off the axis (under the 5 px minimum
  // leg). Lantai 2: an axis run only.
  Network net() => Network(nodes: [
        _n('W', 's1', 100, 500),
        _n('T', 's1', 300, 500),
        _n('F1', 's1', 400, 540, fixture: PlumbingFixture.lavatory),
        _n('F2', 's1', 220, 560, fixture: PlumbingFixture.lavatory),
        _n('F3', 's1', 360, 440, fixture: PlumbingFixture.lavatory),
        _n('F4', 's1', 303, 700, fixture: PlumbingFixture.lavatory),
        _n('U', 's2', 300, 500),
        _n('F5', 's2', 500, 500, fixture: PlumbingFixture.lavatory),
      ], edges: [
        _cw('w', 'W', 'T'),
        _cw('d1', 'T', 'F1'),
        _cw('d2', 'T', 'F2'),
        _cw('k', 'T', 'F3'),
        _cw('sh', 'T', 'F4'),
        _cw('r', 'T', 'U', kind: EdgeKind.riser),
        _cw('u', 'U', 'F5'),
      ]);

  test('one info row per sheet with off-square runs: count, first run, '
      'stable kind; the shallow run, the 45 run and the riser do not count',
      () {
    final c = _container(net());
    final rows = _offSquare(c);
    expect(rows, hasLength(1));
    final row = rows.single;
    expect(row.kind, 'runs-off-square:s1');
    expect(row.severity, IssueSeverity.info);
    expect(row.isAcknowledgeable, isTrue);
    expect(row.message, startsWith('2 runs on "Lantai 1"'));
    expect(row.locate!.sheetId, 's1');
    // The jump target is the run whose ends come first geometrically:
    // d2 starts at F2 (x = 220), d1 at T (x = 300).
    expect(row.locate!.edgeId, 'd2');
  });

  test('judge-only: reading the issue changes nothing', () {
    final c = _container(net());
    final before = c.read(networkControllerProvider).network;
    _offSquare(c);
    final after = c.read(networkControllerProvider).network;
    expect(identical(before, after), isTrue);
  });

  test('order-independent: shuffled lists give the same row', () {
    final n = net();
    final c = _container(Network(
        nodes: n.nodes.reversed.toList(), edges: n.edges.reversed.toList()));
    final row = _offSquare(c).single;
    expect(row.kind, 'runs-off-square:s1');
    expect(row.message, startsWith('2 runs on "Lantai 1"'));
    expect(row.locate!.edgeId, 'd2');
  });

  test('Straighten clears the row (the shallow run stays as drawn)', () {
    final c = _container(net());
    final ctl = c.read(networkControllerProvider.notifier);
    final plan = ctl.straightenRuns(
        {for (final e in c.read(networkControllerProvider).network.edges) e.id});
    expect(plan, isNotNull);
    expect(plan!.runs.map((r) => r.edgeId).toSet(), {'d1', 'd2'});
    expect(_offSquare(c), isEmpty);
    // One run left: the singular noun.
    ctl.undo();
    ctl.straightenRuns({'d1'});
    expect(_offSquare(c).single.message, startsWith('1 run on "Lantai 1"'));
  });

  test('round L fix 2: the acknowledgement follows the sheet and its count, '
      'not the jump target', () {
    final row = _offSquare(_container(net())).single;
    expect(row.ackScope, 's1|n=2');
    expect(row.key, 'runs-off-square:s1 s1|n=2');
    // Fixing the jump-target run d2 changes the count (2 -> 1): the row
    // re-surfaces under a new key.
    final c = _container(net());
    c.read(networkControllerProvider.notifier).straightenRuns({'d2'});
    final one = _offSquare(c).single;
    expect(one.locate!.edgeId, 'd1');
    expect(one.key, 'runs-off-square:s1 s1|n=1');
    // A third off-square run that sorts FIRST (it starts further west)
    // moves the jump target but an unchanged count keeps the key — and a
    // changed count changes it, whichever run the row points at.
    final n = net();
    final more = Network(nodes: [
      ...n.nodes,
      _n('F6', 's1', 150, 590, fixture: PlumbingFixture.lavatory),
    ], edges: [
      ...n.edges,
      _cw('d3', 'W', 'F6'),
    ]);
    final three = _offSquare(_container(more)).single;
    expect(three.locate!.edgeId, 'd3');
    expect(three.key, 'runs-off-square:s1 s1|n=3');
  });

  test('round L fix 2: two off-square runs on the same two points (hot over '
      'cold) give the same jump target under any list order', () {
    // Both runs W -> X (200, 60 px): the geometric key falls to the service
    // index (cold before hot), never the list order.
    Network twin(bool flip) {
      final edges = [
        _cw('c', 'W', 'X'),
        const NetEdge(
            id: 'h', fromId: 'W', toId: 'X', service: ServiceType.hotWater),
      ];
      return Network(nodes: [
        _n('W', 's1', 100, 500),
        _n('X', 's1', 300, 560),
      ], edges: flip ? edges.reversed.toList() : edges);
    }

    final a = _offSquare(_container(twin(false))).single;
    final b = _offSquare(_container(twin(true))).single;
    expect(a.locate!.edgeId, 'c');
    expect(b.locate!.edgeId, 'c');
    expect(a.key, b.key);
  });

  for (final spec in kRefDrawingSpecs) {
    testWidgets('${spec.key}: the square reference building raises none',
        (t) async {
      final c = ProviderContainer();
      addTearDown(c.dispose);
      await t.runAsync(() => loadRefDrawingSpec(c, spec));
      expect(_offSquare(c), isEmpty);
    });
  }
}
