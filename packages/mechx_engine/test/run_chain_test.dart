// Round L — the ONE bend-chain primitive (`network/run_chain.dart`).
//
// Building: one 4.0 m storey, ceiling drop 0.3 m, fixtures at 1.1 m (the
// engine defaults), so on floor 0:
//   bare main (ceiling)  z = 4.0 - 0.3 = 3.7 m
//   plumbing fixture     z = 1.1 m
//   pump / ground tank   z = 0.0 m
//   water meter          z = 0.5 m (kWaterMeterHeightM)
import 'package:mechx_engine/geometry/building.dart';
import 'package:mechx_engine/network/network.dart';
import 'package:mechx_engine/network/run_chain.dart';
import 'package:mechx_engine/standards/sni.dart';
import 'package:mechx_engine/units.dart';
import 'package:test/test.dart';

const _b = BuildingLevels([Floor('L1', Length(4.0))]);
const _m = MountingHeights();

NetNode _n(String id, double x, double y,
        {NodeRole role = NodeRole.main,
        NodeComponent? component,
        PlumbingFixture? fixture,
        Length? mountHeight}) =>
    NetNode(
        id: id,
        sheetId: 's',
        x: x,
        y: y,
        floorIndex: 0,
        role: role,
        component: component,
        fixture: fixture,
        mountHeight: mountHeight);

NetEdge _e(String id, String a, String b,
        [ServiceType s = ServiceType.coldWater,
        EdgeKind kind = EdgeKind.run]) =>
    NetEdge(id: id, fromId: a, toId: b, service: s, kind: kind);

double _leg(NetEdge e, Network net) =>
    runVerticalLeg(e, net, building: _b, mounting: _m).meters;

void main() {
  test('the datum figures the cases below rest on', () {
    expect(_b.ceilingElevationOf(0, _m).meters, closeTo(3.7, 1e-12));
    expect(
        nodeElevation(
                _n('f', 0, 0,
                    role: NodeRole.fixture, fixture: PlumbingFixture.lavatory),
                _b,
                _m)
            .meters,
        closeTo(1.1, 1e-12));
  });

  group('isBendNode', () {
    final net = Network(nodes: [
      _n('T', 0, 0),
      _n('K', 100, 0),
      _n('F', 100, 100,
          role: NodeRole.fixture, fixture: PlumbingFixture.lavatory),
      _n('X', 0, 100),
      _n('V', 200, 0, component: NodeComponent.gateValve),
      _n('W', 300, 0),
      _n('L', 300, 100, mountHeight: const Length(1.0)),
      _n('M', 400, 100),
    ], edges: [
      _e('a', 'T', 'K'),
      _e('b', 'K', 'F'),
      _e('c', 'T', 'X'),
      _e('d', 'T', 'V'),
      _e('f', 'V', 'W'),
      _e('g', 'W', 'L'),
      _e('h', 'L', 'M'),
    ]);

    test('a bare main with two runs of one service is a bend', () {
      expect(isBendNode(net, 'K'), isTrue);
      expect(bendTurns(net, 'K'), isTrue);
    });
    test('a tee (three edges), a loose end and a fixture are not', () {
      expect(isBendNode(net, 'T'), isFalse);
      expect(isBendNode(net, 'X'), isFalse);
      expect(isBendNode(net, 'F'), isFalse);
      expect(isBendNode(net, 'nope'), isFalse);
    });
    test('an inline device is a bend only when asked', () {
      expect(isBendNode(net, 'V'), isFalse);
      expect(isBendNode(net, 'V', allowInlineDevice: true), isTrue);
      // T - V - W is straight: the valve does not turn the pipe.
      expect(bendTurns(net, 'V'), isFalse);
    });
    test('a levelled bend (a stored mounting height) is still a bend', () {
      expect(isBendNode(net, 'L'), isTrue);
      expect(nodeCarriesContent(net.nodeById('L')!), isTrue);
    });
    test('two services, a riser or another floor at the node: no bend', () {
      final mixed = Network(nodes: [
        _n('A', 0, 0),
        _n('K', 10, 0),
        _n('B', 20, 0),
      ], edges: [
        _e('a', 'A', 'K'),
        _e('b', 'K', 'B', ServiceType.hotWater),
      ]);
      expect(isBendNode(mixed, 'K'), isFalse);
      final riser = Network(nodes: mixed.nodes, edges: [
        _e('a', 'A', 'K'),
        _e('b', 'K', 'B', ServiceType.coldWater, EdgeKind.riser),
      ]);
      expect(isBendNode(riser, 'K'), isFalse);
      final floors = Network(nodes: [
        _n('A', 0, 0),
        _n('K', 10, 0),
        const NetNode(id: 'B', sheetId: 's2', x: 20, y: 0, floorIndex: 1),
      ], edges: [
        _e('a', 'A', 'K'),
        _e('b', 'K', 'B'),
      ]);
      expect(isBendNode(floors, 'K'), isFalse);
    });
  });

  group('runBendChains', () {
    // T(0,0) -a- K1(100,0) -b- K2(100,100) -c- F(200,100) and a straight
    // tee branch T -d- X(0,100).
    List<NetNode> nodes() => [
          _n('T', 0, 0),
          _n('K1', 100, 0),
          _n('K2', 100, 100),
          _n('F', 200, 100,
              role: NodeRole.fixture, fixture: PlumbingFixture.lavatory),
          _n('X', 0, 100),
          _n('Y', -100, 0),
        ];
    List<NetEdge> edges() => [
          _e('a', 'T', 'K1'),
          _e('b', 'K1', 'K2'),
          _e('c', 'K2', 'F'),
          _e('d', 'T', 'X'),
          _e('r', 'T', 'Y'),
        ];

    test('a bent pipe is one chain; its head is the leg at the fixture', () {
      final net = Network(nodes: nodes(), edges: edges());
      final chains = runBendChains(net);
      expect(chains.length, 3);
      final bent = chains.firstWhere((c) => c.edgeIds.length == 3);
      expect(bent.edgeIds, ['a', 'b', 'c']);
      expect(bent.nodeIds, ['T', 'K1', 'K2', 'F']);
      expect(bent.bendIds, ['K1', 'K2']);
      expect(chainHeadEdgeId(bent, net), 'c');
      expect(chainHeadByEdge(net),
          {'a': 'c', 'b': 'c', 'c': 'c', 'd': 'd', 'r': 'r'});
      expect(pipeEndsByEdge(net)['b'], ('T', 'F'));
      expect(neighboursThroughBends(net, 'F'), {'T'});
      expect(neighboursThroughBends(net, 'T'), {'F', 'X', 'Y'});
    });

    test('neither end carries content: the head is the geometrically '
        'smallest leg, whatever the ids and the list order', () {
      // A(0,0) - K(100,0) - B(100,100): legs (0,0)-(100,0) and
      // (100,0)-(100,100); the first has the smaller first point.
      Network make(String e1, String e2, bool reversed) {
        final ns = [_n('A', 0, 0), _n('K', 100, 0), _n('B', 100, 100)];
        final es = [_e(e1, 'A', 'K'), _e(e2, 'K', 'B')];
        // Keep A and B from being loose-end-only: they are still non-bends
        // (degree 1), which is all the chain needs.
        return Network(
            nodes: reversed ? ns.reversed.toList() : ns,
            edges: reversed ? es.reversed.toList() : es);
      }

      for (final reversed in [false, true]) {
        final n1 = make('p', 'q', reversed);
        expect(chainHeadEdgeId(runBendChains(n1).single, n1), 'p');
        final n2 = make('q', 'p', reversed);
        expect(chainHeadEdgeId(runBendChains(n2).single, n2), 'q');
        // Oriented from the smaller (x, y) end.
        expect(runBendChains(n1).single.endA, 'A');
      }
    });

    test('a closed loop made only of bends is one chain', () {
      final net = Network(nodes: [
        _n('A', 0, 0),
        _n('B', 100, 0),
        _n('C', 100, 100),
      ], edges: [
        _e('ab', 'A', 'B'),
        _e('bc', 'B', 'C'),
        _e('ca', 'C', 'A'),
      ]);
      final chains = runBendChains(net);
      expect(chains.length, 1);
      expect(chains.single.edgeIds.toSet(), {'ab', 'bc', 'ca'});
    });

    test('a riser belongs to no chain', () {
      final net = Network(nodes: [
        _n('A', 0, 0),
        _n('B', 0, 0),
      ], edges: [
        _e('r', 'A', 'B', ServiceType.coldWater, EdgeKind.riser),
      ]);
      expect(runBendChains(net), isEmpty);
      expect(pipeEndsByEdge(net)['r'], ('A', 'B'));
    });
  });

  group('bendNodeBetween', () {
    NetNode bend(NetNode a, NetNode b, ServiceType s) => bendNodeBetween(
        id: 'k', a: a, b: b, x: 50, y: 50, service: s, building: _b);

    void expectOneLeg(NetNode a, NetNode b, ServiceType s, double runLeg) {
      final k = bend(a, b, s);
      final whole = Network(nodes: [a, b], edges: [_e('e', a.id, b.id, s)]);
      final split = Network(
          nodes: [a, b, k],
          edges: [_e('e', a.id, 'k', s), _e('e2', 'k', b.id, s)]);
      expect(_leg(whole.edges.single, whole), closeTo(runLeg, 1e-12));
      final l1 = _leg(split.edges[0], split);
      final l2 = _leg(split.edges[1], split);
      expect(l1 + l2, closeTo(runLeg, 1e-12));
      // Exactly one leg (or none) carries it: the elbow count is unchanged.
      expect(l1 == 0 || l2 == 0, isTrue, reason: '$l1 / $l2');
      expect(isBendNode(split, 'k'), isTrue);
    }

    test('ceiling tee to a fixture: bare, the 2.6 m drop stays on the '
        'fixture leg (3.7 - 1.1)', () {
      final t = _n('T', 0, 0);
      final f = _n('F', 100, 100,
          role: NodeRole.fixture, fixture: PlumbingFixture.lavatory);
      final k = bend(t, f, ServiceType.coldWater);
      expect(k.mountHeight, isNull);
      expect(k.elevation, isNull);
      expect(nodeCarriesContent(k), isFalse);
      expectOneLeg(t, f, ServiceType.coldWater, 2.6);
    });

    test('pump to ground tank (both on the slab, 0.0 m): levelled at 0.0 m, '
        'no false 3.7 m rise and drop', () {
      final p = _n('P', 0, 0, role: NodeRole.plant, component: NodeComponent.pump);
      final g = _n('G', 100, 100,
          role: NodeRole.plant, component: NodeComponent.groundTank);
      final k = bend(p, g, ServiceType.coldWater);
      expect(k.mountHeight!.meters, closeTo(0.0, 1e-12));
      expectOneLeg(p, g, ServiceType.coldWater, 0.0);
    });

    test('meter (0.5 m) to ground tank (0.0 m): levelled with the meter, '
        'the 0.5 m drop stays at the tank', () {
      final m = _n('M', 0, 0,
          role: NodeRole.fixture, component: NodeComponent.waterMeter);
      final g = _n('G', 100, 100,
          role: NodeRole.plant, component: NodeComponent.groundTank);
      final k = bend(m, g, ServiceType.coldWater);
      expect(k.mountHeight!.meters, closeTo(0.5, 1e-12));
      expectOneLeg(m, g, ServiceType.coldWater, 0.5);
    });

    test('fixture to fixture (both 1.1 m): levelled at 1.1 m', () {
      final a = _n('A', 0, 0,
          role: NodeRole.fixture, fixture: PlumbingFixture.lavatory);
      final c = _n('C', 100, 100,
          role: NodeRole.fixture, fixture: PlumbingFixture.kitchenSink);
      expect(bend(a, c, ServiceType.coldWater).mountHeight!.meters,
          closeTo(1.1, 1e-12));
      expectOneLeg(a, c, ServiceType.coldWater, 0.0);
    });

    test('the ceiling strictly between the ends (pump 0.0 m, a node set at '
        '5.0 m): levelled with the higher end, one 5.0 m leg not two', () {
      final p = _n('P', 0, 0, role: NodeRole.plant, component: NodeComponent.pump);
      final h = _n('H', 100, 100, mountHeight: const Length(5.0));
      expect(bend(p, h, ServiceType.coldWater).mountHeight!.meters,
          closeTo(5.0, 1e-12));
      expectOneLeg(p, h, ServiceType.coldWater, 5.0);
    });

    test('a basement whose slab is at -1.64 m, the higher end set at an '
        'absolute 2.0 m: the stored level reads back EXACTLY 2.0 m (round L '
        'fix), so the level leg has no 2e-16 m vertical leg', () {
      // Floors: basement 1.64 m (surface -1.64, ground-relative), ground 4 m.
      //   plain subtraction: 2.0 - (-1.64) = 3.64, and -1.64 + 3.64 reads
      //   1.9999999999999998 in IEEE doubles — one unit in the last place
      //   short of 2.0. The rule steps the stored height until
      //   surface + mount == 2.0 exactly.
      const b = BuildingLevels(
          [Floor('B1', Length(1.64)), Floor('L1', Length(4.0))],
          groundIndex: 1);
      expect(b.elevationOf(0).meters, -1.64);
      expect(-1.64 + (2.0 - -1.64), isNot(2.0)); // the trap being guarded
      const hiEnd = NetNode(
          id: 'H',
          sheetId: 's',
          x: 100,
          y: 100,
          floorIndex: 0,
          elevation: Length(2.0));
      final p = _n('P', 0, 0, role: NodeRole.plant, component: NodeComponent.pump);
      final k = bendNodeBetween(
          id: 'k',
          a: p,
          b: hiEnd,
          x: 50,
          y: 50,
          service: ServiceType.coldWater,
          building: b);
      expect(nodeElevation(k, b, _m).meters, 2.0); // exact, not closeTo
      final split = Network(nodes: [
        p,
        hiEnd,
        k
      ], edges: [
        _e('e', 'P', 'k'),
        _e('e2', 'k', 'H'),
      ]);
      double leg(NetEdge e) =>
          runVerticalLeg(e, split, building: b, mounting: _m).meters;
      // The pump sits on the basement slab (-1.64 m): the whole 3.64 m rise
      // is on the pump leg, the level leg is exactly zero.
      expect(leg(split.edges[0]), closeTo(3.64, 1e-12));
      expect(leg(split.edges[1]), 0.0);
    });

    test('an air run AHU (casing top) to a supply fan: levelled, no leg', () {
      final a = _n('A', 0, 0, role: NodeRole.plant, component: NodeComponent.ahu);
      final f = _n('F', 100, 100,
          role: NodeRole.plant, component: NodeComponent.supplyFan);
      expect(bend(a, f, ServiceType.duct).mountHeight, isNotNull);
      expectOneLeg(a, f, ServiceType.duct, 0.0);
    });

    test('a gravity bend is bare and datum-less, and a roof drain leader '
        'keeps its drop to the bare junction', () {
      final d = _n('D', 0, 0,
          role: NodeRole.fixture, component: NodeComponent.roofDrain);
      final j = _n('J', 100, 100);
      final k = bend(d, j, ServiceType.rainwater);
      expect(nodeCarriesContent(k), isFalse);
      final whole =
          Network(nodes: [d, j], edges: [_e('e', 'D', 'J', ServiceType.rainwater)]);
      final split = Network(nodes: [
        d,
        j,
        k
      ], edges: [
        _e('e', 'D', 'k', ServiceType.rainwater),
        _e('e2', 'k', 'J', ServiceType.rainwater),
      ]);
      final want = _leg(whole.edges.single, whole);
      expect(want, greaterThan(0));
      expect(_leg(split.edges[0], split) + _leg(split.edges[1], split),
          closeTo(want, 1e-12));
      // A drainage bend between two fixtures: no datum, no leg.
      final a = _n('A', 0, 0,
          role: NodeRole.fixture, fixture: PlumbingFixture.lavatory);
      expect(nodeCarriesContent(bend(a, j, ServiceType.drainage)), isFalse);
    });
  });
}
