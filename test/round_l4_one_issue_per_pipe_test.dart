// Round L, stage L-4 — ONE issue per bent pipe (app side):
// `collapseIssuesPerPipe` at the design-issue fan-in and the laid-steeper
// drainage advisory raised once per bend chain.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mechx/store/app_state.dart' show drainageSlopeProvider;
import 'package:mechx/store/design_issues_store.dart';
import 'package:mechx/store/network_store.dart';
import 'package:mechx/store/project_store.dart';
import 'package:mechx/store/sizing_store.dart';
import 'package:mechx_engine/geometry/building.dart';
import 'package:mechx_engine/geometry/scale_calibration.dart';
import 'package:mechx_engine/network/network.dart';
import 'package:mechx_engine/sizing/drainage_advisory.dart';
import 'package:mechx_engine/standards/sni.dart';
import 'package:mechx_engine/units.dart';

NetNode _n(String id, double x, double y,
        {NodeRole role = NodeRole.main, PlumbingFixture? fixture}) =>
    NetNode(
        id: id,
        sheetId: 's1',
        x: x,
        y: y,
        floorIndex: 0,
        role: role,
        fixture: fixture);

NetEdge _e(String id, String a, String b, ServiceType s) =>
    NetEdge(id: id, fromId: a, toId: b, service: s);

DesignIssue _issue(String kind, String? edgeId,
        {String message = 'm',
        IssueSeverity severity = IssueSeverity.warning,
        String? nodeId}) =>
    DesignIssue(
        severity: severity,
        title: 't',
        message: message,
        kind: kind,
        locate: edgeId == null && nodeId == null
            ? null
            : IssueLocation('s1', edgeId: edgeId, nodeId: nodeId));

void main() {
  group('collapseIssuesPerPipe', () {
    // A duct T - K - D bent at K (legs tk, kd) to a diffuser D, and a
    // separate straight duct T - X.
    final net = Network(nodes: [
      _n('W', -200, 0),
      _n('T', 0, 0),
      _n('K', 0, 50),
      _n('D', 80, 50, role: NodeRole.fixture),
      _n('X', 200, 0),
    ], edges: [
      _e('w', 'W', 'T', ServiceType.duct),
      _e('tk', 'T', 'K', ServiceType.duct),
      _e('kd', 'K', 'D', ServiceType.duct),
      _e('tx', 'T', 'X', ServiceType.duct),
    ]);

    test('the same finding on both legs of one pipe is one issue, the one on '
        'the head edge (the leg at the terminal)', () {
      final a = _issue('duct-velocity', 'tk');
      final b = _issue('duct-velocity', 'kd');
      final c = _issue('duct-velocity', 'tx');
      final out = collapseIssuesPerPipe(net, [a, b, c]);
      expect(out, [b, c]);
      expect(identical(out.first, b), isTrue);
    });

    test('a kind that carries the edge id (water-velocity:<edge>) collapses '
        'on its family; the survivor keeps its own kind', () {
      final a = _issue('water-velocity:tk', 'tk');
      final b = _issue('water-velocity:kd', 'kd');
      final out = collapseIssuesPerPipe(net, [a, b]);
      expect(out.single.kind, 'water-velocity:kd');
    });

    test('different kinds, messages or severities on one pipe stay separate',
        () {
      final issues = [
        _issue('duct-velocity', 'tk'),
        _issue('air-duct-unsized', 'kd', severity: IssueSeverity.info),
        _issue('duct-velocity', 'kd', message: 'other'),
      ];
      expect(collapseIssuesPerPipe(net, issues), issues);
    });

    test('issues on a bend-free run, on a node or with no location are '
        'untouched (the identical list)', () {
      final issues = [
        _issue('duct-velocity', 'tx'),
        _issue('duct-velocity', 'w'),
        _issue('terminal-velocity', null, nodeId: 'D'),
        _issue('daily-demand-unset', null),
      ];
      expect(identical(collapseIssuesPerPipe(net, issues), issues), isTrue);
    });

    test('when only the non-head leg carries the finding it is kept', () {
      final a = _issue('duct-velocity', 'tk');
      expect(collapseIssuesPerPipe(net, [a]), [a]);
    });
  });

  test('a bent drainage branch raises its laid-steeper advisory once, on the '
      'leg at the fixture', () {
    // A lavatory drains F - K - J into a stack base J; drawn bent at K.
    // The project fall is 1:200, flatter than a small branch's own
    // self-cleansing minimum, so the run is laid steeper and says so.
    ProviderContainer build(Network net) {
      final c = ProviderContainer();
      addTearDown(c.dispose);
      c.read(projectControllerProvider.notifier)
        ..setFloors(const [Floor('L0', Length(3.5))])
        ..setCalibration('s1', const ScaleCalibration(0.01));
      c.read(drainageSlopeProvider.notifier).set(0.005);
      c.read(networkControllerProvider.notifier).loadNetwork(net);
      return c;
    }

    List<DrainageAdvisory> steeper(ProviderContainer c) => [
          for (final a in c.read(drainageAdvisoryProvider))
            if (a.kind == DrainageAdvisoryKind.laidSteeperThanProject) a,
        ];
    final nodes = [
      _n('F', 0, 0, role: NodeRole.fixture, fixture: PlumbingFixture.lavatory),
      _n('J', 200, 100),
      _n('J2', 400, 100),
      _n('F2', 400, 0,
          role: NodeRole.fixture, fixture: PlumbingFixture.lavatory),
    ];
    final straight = build(Network(nodes: nodes, edges: [
      _e('fj', 'F', 'J', ServiceType.drainage),
      _e('jj', 'J', 'J2', ServiceType.drainage),
      _e('f2', 'F2', 'J2', ServiceType.drainage),
    ]));
    final want = steeper(straight);
    expect(want.map((a) => a.edgeId), contains('fj'));

    final bent = build(Network(nodes: [
      ...nodes,
      _n('K', 0, 100),
    ], edges: [
      _e('fj', 'F', 'K', ServiceType.drainage),
      _e('kj', 'K', 'J', ServiceType.drainage),
      _e('jj', 'J', 'J2', ServiceType.drainage),
      _e('f2', 'F2', 'J2', ServiceType.drainage),
    ]));
    final got = steeper(bent);
    // The same advisories, on the same edges: no second one for the leg kj.
    expect(got.map((a) => a.edgeId).toList(),
        want.map((a) => a.edgeId).toList());
    expect(got.map((a) => a.message).toList(),
        want.map((a) => a.message).toList());
    // And the Review list carries one laid-steeper issue for that pipe.
    final issues = bent
        .read(designIssuesProvider)
        .where((i) =>
            i.kind == 'drainage-laid-steeper' &&
            (i.locate?.edgeId == 'fj' || i.locate?.edgeId == 'kj'))
        .toList();
    expect(issues, hasLength(1));
    expect(issues.single.locate!.edgeId, 'fj');
  });
  test('round L fix: a leg hand-sized to another bore has its OWN laid-steeper '
      'finding, though it is not the chain head', () {
    // A WC drains F - K - J, bent at K. Project fall 1:100 (0.01).
    //   head leg fk (at the fixture): auto-sized for a WC, >= DN75, whose
    //     own minimum fall is 1:100 -> laid at the project fall, no finding;
    //   leg kj hand-sized DN50 (<= DN65 lays at 1:50 = 0.02 > 0.01) -> laid
    //     steeper than the project fall: its own finding, on kj.
    final c = ProviderContainer();
    addTearDown(c.dispose);
    c.read(projectControllerProvider.notifier)
      ..setFloors(const [Floor('L0', Length(3.5))])
      ..setCalibration('s1', const ScaleCalibration(0.01));
    c.read(drainageSlopeProvider.notifier).set(0.01);
    c.read(networkControllerProvider.notifier).loadNetwork(Network(nodes: [
          _n('F', 0, 0,
              role: NodeRole.fixture, fixture: PlumbingFixture.waterClosetFlushTank),
          _n('K', 0, 100),
          _n('J', 200, 100),
          _n('J2', 400, 100),
          _n('F2', 400, 0,
              role: NodeRole.fixture, fixture: PlumbingFixture.waterClosetFlushTank),
        ], edges: [
          _e('fk', 'F', 'K', ServiceType.drainage),
          const NetEdge(
              id: 'kj',
              fromId: 'K',
              toId: 'J',
              service: ServiceType.drainage,
              sizeOverride: Diameter(0.05)),
          _e('jj', 'J', 'J2', ServiceType.drainage),
          _e('f2', 'F2', 'J2', ServiceType.drainage),
        ]));
    final sizing = c.read(sizingProvider);
    expect(sizing['fk']!.diameter.inMillimeters, greaterThanOrEqualTo(75));
    expect(sizing['kj']!.diameter.inMillimeters, closeTo(50, 1e-9));
    final steeper = [
      for (final a in c.read(drainageAdvisoryProvider))
        if (a.kind == DrainageAdvisoryKind.laidSteeperThanProject) a.edgeId,
    ];
    expect(steeper, ['kj']);
  });
}
