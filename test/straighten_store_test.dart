// Round L, stage L-2 — the store side of Straighten:
// `NetworkController.straightenRuns` / `flipElbow`, the ONE bend rule shared
// with the auto-elbow and the two-click route, and the delete pruning of a
// dangling bend leg.
//
// Building: one 4.0 m storey, the default mounting (ceiling drop 0.3 m), so
//   bare main (ceiling) 4.0 - 0.3 = 3.7 m · fixture 1.1 m ·
//   pump / ground tank 0.0 m · water meter 0.5 m.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mechx/store/annotation_store.dart';
import 'package:mechx/store/history_store.dart';
import 'package:mechx/store/network_store.dart';
import 'package:mechx/store/project_store.dart';
import 'package:mechx_engine/geometry/building.dart';
import 'package:mechx_engine/geometry/run_straighten.dart';
import 'package:mechx_engine/geometry/scale_calibration.dart';
import 'package:mechx_engine/network/network.dart';
import 'package:mechx_engine/network/run_chain.dart';
import 'package:mechx_engine/standards/pipe_products.dart';
import 'package:mechx_engine/standards/sni.dart';
import 'package:mechx_engine/units.dart';

NetNode _n(String id, double x, double y,
        {NodeRole role = NodeRole.main,
        NodeComponent? component,
        PlumbingFixture? fixture}) =>
    NetNode(
        id: id,
        sheetId: 's1',
        x: x,
        y: y,
        floorIndex: 0,
        role: role,
        component: component,
        fixture: fixture);

NetNode _lav(String id, double x, double y) =>
    _n(id, x, y, role: NodeRole.fixture, fixture: PlumbingFixture.lavatory);

NetEdge _cw(String id, String a, String b) =>
    NetEdge(id: id, fromId: a, toId: b, service: ServiceType.coldWater);

ProviderContainer _container(Network net) {
  final c = ProviderContainer();
  addTearDown(c.dispose);
  c
      .read(projectControllerProvider.notifier)
      .setFloors(const [Floor('L0', Length(4.0))]);
  c.read(networkControllerProvider.notifier).loadNetwork(net);
  return c;
}

Network _net(ProviderContainer c) => c.read(networkControllerProvider).network;

Set<String> _all(Network net) => {for (final e in net.edges) e.id};

double _vertical(ProviderContainer c, String edgeId) {
  final p = c.read(projectControllerProvider);
  final net = _net(c);
  return runVerticalLeg(net.edgeById(edgeId)!, net,
          building: p.building, mounting: p.mounting)
      .meters;
}

void main() {
  // A main W-T-E on the x axis and a branch from the tee T to a lavatory.
  Network teeAndBranch({bool reversed = false}) => Network(nodes: [
        _n('W', -200, 0),
        _n('T', 0, 0),
        _n('E', 200, 0),
        _lav('F', 100, 40),
      ], edges: [
        _cw('w', 'W', 'T'),
        _cw('e', 'T', 'E'),
        NetEdge(
            id: 'b',
            fromId: reversed ? 'F' : 'T',
            toId: reversed ? 'T' : 'F',
            service: ServiceType.coldWater,
            pipeProduct: PipeProduct.pprPn16,
            sizeOverride: const Diameter(0.020)),
      ]);

  group('straightenRuns', () {
    test('one bend, no node moved, the original edge on the fixture leg, the '
        'other leg a full clone, one undo step', () {
      final c = _container(teeAndBranch());
      final before = _net(c);
      final ctl = c.read(networkControllerProvider.notifier);
      final plan = ctl.straightenRuns(_all(before))!;
      // The main already leaves T eastward, so the branch drops first:
      // bend at (0, 40), then 100 px east to the fixture.
      expect(plan.runs.single.edgeId, 'b');
      expect((plan.runs.single.bendX, plan.runs.single.bendY), (0.0, 40.0));

      final net = _net(c);
      for (final n in before.nodes) {
        final m = net.nodeById(n.id)!;
        expect((m.x, m.y), (n.x, n.y), reason: n.id);
      }
      expect(net.nodes.length, before.nodes.length + 1);
      expect(net.edges.length, before.edges.length + 1);
      final k = net.nodes.firstWhere((n) => before.nodeById(n.id) == null);
      expect((k.x, k.y), (0.0, 40.0));
      // T is a ceiling main: the bend is bare (the 2.6 m drop stays on the
      // fixture leg: 3.7 - 1.1).
      expect(k.mountHeight, isNull);
      expect(k.elevation, isNull);
      expect(isBendNode(net, k.id), isTrue);
      // The original id stays on the leg at the fixture, orientation kept.
      final b = net.edgeById('b')!;
      expect((b.fromId, b.toId), (k.id, 'F'));
      final clone = net.edges.firstWhere((e) => before.edgeById(e.id) == null);
      expect((clone.fromId, clone.toId), ('T', k.id));
      expect(clone.service, ServiceType.coldWater);
      expect(clone.kind, EdgeKind.run);
      expect(clone.pipeProduct, PipeProduct.pprPn16);
      expect(clone.sizeOverride, const Diameter(0.020));
      expect(_vertical(c, clone.id), closeTo(0.0, 1e-12));
      expect(_vertical(c, 'b'), closeTo(2.6, 1e-12));
      // Every run is now square.
      expect(offSquareRunIds(net), isEmpty);
      // ONE undo step back to the very network it started from.
      c.read(historyProvider.notifier).undo();
      expect(identical(_net(c), before), isTrue);
      expect(c.read(networkControllerProvider.notifier).canUndo, isFalse);
    });

    test('a run drawn fixture -> tee keeps its orientation: the original '
        'stays on the fixture leg', () {
      final c = _container(teeAndBranch(reversed: true));
      final before = _net(c);
      c.read(networkControllerProvider.notifier).straightenRuns(_all(before));
      final net = _net(c);
      final k = net.nodes.firstWhere((n) => before.nodeById(n.id) == null);
      final b = net.edgeById('b')!;
      expect((b.fromId, b.toId), ('F', k.id));
      final clone = net.edges.firstWhere((e) => before.edgeById(e.id) == null);
      expect((clone.fromId, clone.toId), (k.id, 'T'));
    });

    test('nothing to straighten: null, nothing recorded', () {
      final c = _container(Network(
          nodes: [_n('A', 0, 0), _n('B', 100, 0), _n('C', 160, 60)],
          edges: [_cw('a', 'A', 'B'), _cw('d', 'B', 'C')]));
      final ctl = c.read(networkControllerProvider.notifier);
      expect(ctl.straightenRuns({'a', 'd'}), isNull);
      expect(ctl.canUndo, isFalse);
    });

    test('a locked service is left as drawn', () {
      final c = _container(teeAndBranch());
      final before = _net(c);
      final ctl = c.read(networkControllerProvider.notifier);
      expect(
          ctl.straightenRuns(_all(before),
              lockedServices: {ServiceType.coldWater}),
          isNull);
      expect(identical(_net(c), before), isTrue);
      expect(
          ctl
              .planStraightenPreview(_all(before),
                  lockedServices: {ServiceType.coldWater})
              .skipped,
          {'b': StraightenSkip.locked});
    });

    test('pump to ground tank (both on the slab): the bend is levelled at '
        '0.0 m and no vertical leg appears', () {
      final c = _container(Network(nodes: [
        _n('P', 0, 0, role: NodeRole.plant, component: NodeComponent.pump),
        _n('G', 100, 40,
            role: NodeRole.plant, component: NodeComponent.groundTank),
      ], edges: [
        _cw('pg', 'P', 'G'),
      ]));
      expect(_vertical(c, 'pg'), closeTo(0.0, 1e-12));
      c.read(networkControllerProvider.notifier).straightenRuns({'pg'});
      final net = _net(c);
      final k = net.nodes.firstWhere((n) => n.id != 'P' && n.id != 'G');
      expect(k.mountHeight!.meters, closeTo(0.0, 1e-12));
      for (final e in net.edges) {
        expect(_vertical(c, e.id), closeTo(0.0, 1e-12), reason: e.id);
      }
    });

    test('meter (0.5 m) to ground tank: levelled with the meter, the 0.5 m '
        'drop stays one leg', () {
      final c = _container(Network(nodes: [
        _n('M', 0, 0,
            role: NodeRole.fixture, component: NodeComponent.waterMeter),
        _n('G', 100, 40,
            role: NodeRole.plant, component: NodeComponent.groundTank),
      ], edges: [
        _cw('mg', 'M', 'G'),
      ]));
      expect(_vertical(c, 'mg'), closeTo(0.5, 1e-12));
      c.read(networkControllerProvider.notifier).straightenRuns({'mg'});
      final net = _net(c);
      final k = net.nodes.firstWhere((n) => n.id != 'M' && n.id != 'G');
      expect(k.mountHeight!.meters, closeTo(0.5, 1e-12));
      final legs = [for (final e in net.edges) _vertical(c, e.id)]..sort();
      expect(legs[0], closeTo(0.0, 1e-12));
      expect(legs[1], closeTo(0.5, 1e-12));
    });

    test('the minimum leg follows the sheet calibration (0.10 m), 4 px on an '
        'uncalibrated sheet', () {
      // The run is 4.5 px off axis.
      Network net() => Network(
          nodes: [_n('A', 0, 0), _n('B', 100, 4.5)],
          edges: [_cw('ab', 'A', 'B')]);
      // 0.02 m per pixel: 0.10 m = 5 px > 4.5 px, so it is left as drawn.
      final cal = _container(net());
      cal
          .read(projectControllerProvider.notifier)
          .setCalibration('s1', const ScaleCalibration(0.02));
      final ctl = cal.read(networkControllerProvider.notifier);
      expect(ctl.straightenRuns({'ab'}), isNull);
      expect(ctl.planStraightenPreview({'ab'}).skipped,
          {'ab': StraightenSkip.tooShallow});
      // Uncalibrated: 4 px < 4.5 px, so it is squared.
      final raw = _container(net());
      expect(
          raw.read(networkControllerProvider.notifier).straightenRuns({'ab'}),
          isNotNull);
    });
  });

  group('flipElbow', () {
    test('moves the bend to the opposite corner and back, one undo step each',
        () {
      final c = _container(Network(
          nodes: [_n('A', 0, 0), _lav('B', 100, 40)],
          edges: [_cw('ab', 'A', 'B')]));
      final ctl = c.read(networkControllerProvider.notifier);
      ctl.straightenRuns({'ab'});
      final k = _net(c).nodes.firstWhere((n) => n.id != 'A' && n.id != 'B');
      expect((k.x, k.y), (100.0, 0.0));
      final straightened = _net(c);
      expect(ctl.flipElbow(k.id), isTrue);
      var f = _net(c).nodeById(k.id)!;
      expect((f.x, f.y), (0.0, 40.0));
      // Only the bend moved.
      expect(_net(c).edges, straightened.edges);
      c.read(historyProvider.notifier).undo();
      expect(identical(_net(c), straightened), isTrue);
      ctl.flipElbow(k.id);
      expect(ctl.flipElbow(k.id), isTrue);
      f = _net(c).nodeById(k.id)!;
      expect((f.x, f.y), (100.0, 0.0));
    });

    test('refused when the opposite corner breaks a hard constraint, and for '
        'a node that is not a turning bend', () {
      final c = _container(teeAndBranch());
      final ctl = c.read(networkControllerProvider.notifier);
      ctl.straightenRuns({'b'});
      final net = _net(c);
      final k = net.nodes
          .firstWhere((n) => !{'W', 'T', 'E', 'F'}.contains(n.id));
      // The other corner (100, 0) lies on the main T-E.
      expect(ctl.flipElbow(k.id), isFalse);
      expect(identical(_net(c), net), isTrue);
      expect(ctl.flipElbow('T'), isFalse);
      expect(ctl.flipElbow('F'), isFalse);
      expect(ctl.flipElbow('nope'), isFalse);
    });

    test('a levelled bend keeps its level through a flip', () {
      final c = _container(Network(nodes: [
        _n('P', 0, 0, role: NodeRole.plant, component: NodeComponent.pump),
        _n('G', 100, 40,
            role: NodeRole.plant, component: NodeComponent.groundTank),
      ], edges: [
        _cw('pg', 'P', 'G'),
      ]));
      final ctl = c.read(networkControllerProvider.notifier);
      ctl.straightenRuns({'pg'});
      final k = _net(c).nodes.firstWhere((n) => n.id != 'P' && n.id != 'G');
      expect(ctl.flipElbow(k.id), isTrue);
      expect(_net(c).nodeById(k.id)!.mountHeight!.meters,
          closeTo(0.0, 1e-12));
    });
  });

  group('one bend rule for every bend the controller mints', () {
    Network plant() => Network(nodes: [
          _n('P', 0, 0, role: NodeRole.plant, component: NodeComponent.pump),
          _n('G', 300, 8,
              role: NodeRole.plant, component: NodeComponent.groundTank),
        ]);

    test('the auto-elbow between a pump and a ground tank is levelled: no '
        'false rise to the ceiling and back', () {
      final c = _container(plant());
      c.read(networkControllerProvider.notifier).drawRunFromNode(
          'P', const Offset(300, 0),
          service: ServiceType.coldWater, ortho: true);
      final net = _net(c);
      expect(net.edges, hasLength(2));
      final k = net.nodes.firstWhere((n) => n.id != 'P' && n.id != 'G');
      expect((k.x, k.y), (300.0, 0.0));
      expect(k.mountHeight!.meters, closeTo(0.0, 1e-12));
      for (final e in net.edges) {
        expect(_vertical(c, e.id), closeTo(0.0, 1e-12), reason: e.id);
      }
    });

    test('the auto-elbow from a ceiling main to a fixture stays bare', () {
      final c = _container(
          Network(nodes: [_n('T', 0, 0), _lav('F', 300, 8)]));
      c.read(networkControllerProvider.notifier).drawRunFromNode(
          'T', const Offset(300, 0),
          service: ServiceType.coldWater, ortho: true);
      final k = _net(c).nodes.firstWhere((n) => n.id != 'T' && n.id != 'F');
      expect(k.mountHeight, isNull);
    });

    test('the two-click route between a pump and a ground tank levels its '
        'bend', () {
      final c = _container(Network(nodes: [
        _n('P', 0, 0, role: NodeRole.plant, component: NodeComponent.pump),
        _n('G', 300, 200,
            role: NodeRole.plant, component: NodeComponent.groundTank),
      ]));
      c.read(networkControllerProvider.notifier).commitRoute(
          's1',
          0,
          const [Offset(0, 0), Offset(300, 0), Offset(300, 200)],
          ServiceType.coldWater);
      final net = _net(c);
      expect(net.edges, hasLength(2));
      final k = net.nodes.firstWhere((n) => n.id != 'P' && n.id != 'G');
      expect((k.x, k.y), (300.0, 0.0));
      expect(k.mountHeight!.meters, closeTo(0.0, 1e-12));
      for (final e in net.edges) {
        expect(_vertical(c, e.id), closeTo(0.0, 1e-12), reason: e.id);
      }
    });
  });

  group('delete prunes the bend leg that only served the deleted end', () {
    ProviderContainer straightened() {
      final c = _container(teeAndBranch());
      c.read(networkControllerProvider.notifier).straightenRuns({'b'});
      return c;
    }

    test('deleting the fixture removes its bend and both legs, one undo step',
        () {
      final c = straightened();
      final before = _net(c);
      c.read(networkControllerProvider.notifier).deleteNode('F');
      final net = _net(c);
      expect(net.nodes.map((n) => n.id).toSet(), {'W', 'T', 'E'});
      expect(net.edges.map((e) => e.id).toSet(), {'w', 'e'});
      c.read(historyProvider.notifier).undo();
      expect(identical(_net(c), before), isTrue);
    });

    test('deleting the leg at the fixture keeps the fixture, removes the '
        'stub', () {
      final c = straightened();
      c.read(networkControllerProvider.notifier).deleteEdge('b');
      final net = _net(c);
      expect(net.nodes.map((n) => n.id).toSet(), {'W', 'T', 'E', 'F'});
      expect(net.edges.map((e) => e.id).toSet(), {'w', 'e'});
    });

    test('a multi-delete prunes too', () {
      final c = straightened();
      c.read(networkControllerProvider.notifier).deleteMany({'F'}, const {});
      expect(_net(c).nodes.map((n) => n.id).toSet(), {'W', 'T', 'E'});
    });

    test('a collinear vertex is not a bend to prune: the stub stays', () {
      final c = _container(Network(
          nodes: [_n('A', 0, 0), _n('M', 100, 0), _lav('F', 200, 0)],
          edges: [_cw('am', 'A', 'M'), _cw('mf', 'M', 'F')]));
      c.read(networkControllerProvider.notifier).deleteNode('F');
      final net = _net(c);
      expect(net.nodes.map((n) => n.id).toSet(), {'A', 'M'});
      expect(net.edges.map((e) => e.id).toSet(), {'am'});
    });

    test('a two-bend pipe is pruned along its whole length', () {
      // T - K1 - K2 - F drawn square by hand.
      final c = _container(Network(nodes: [
        _n('W', -200, 0),
        _n('T', 0, 0),
        _n('E', 200, 0),
        _n('K1', 0, 50),
        _n('K2', 80, 50),
        _lav('F', 80, 90),
      ], edges: [
        _cw('w', 'W', 'T'),
        _cw('e', 'T', 'E'),
        _cw('a', 'T', 'K1'),
        _cw('b', 'K1', 'K2'),
        _cw('c', 'K2', 'F'),
      ]));
      c.read(networkControllerProvider.notifier).deleteNode('F');
      expect(_net(c).nodes.map((n) => n.id).toSet(), {'W', 'T', 'E'});
      expect(_net(c).edges.map((e) => e.id).toSet(), {'w', 'e'});
    });
  });

  test('re-running Auto-place diffusers after straightening leaves no bend '
      'stub behind', () {
    // A 20 x 10 m office at 0.01 m/px.
    const office = RoomArea(
        id: 'office',
        sheetId: 's1',
        floorIndex: 0,
        ax: 0,
        ay: 0,
        bx: 2000,
        by: 1000);
    final c = _container(const Network());
    c
        .read(projectControllerProvider.notifier)
        .setCalibration('s1', const ScaleCalibration(0.01));
    c.read(roomAreasProvider.notifier).set(const [office]);
    final ctl = c.read(networkControllerProvider.notifier);
    final first = ctl.autoPlaceRoomTerminals(room: office, metersPerPixel: 0.01);
    expect(first, isNotEmpty);
    // Duct each diffuser from a trunk end J outside the room, off-square.
    final placed = _net(c);
    ctl.loadNetwork(Network(nodes: [
      ...placed.nodes,
      _n('J0', -400, 37),
      _n('J', -100, 37),
    ], edges: [
      const NetEdge(
          id: 'trunk', fromId: 'J0', toId: 'J', service: ServiceType.duct),
      for (final id in first)
        NetEdge(
            id: 'd_$id', fromId: 'J', toId: id, service: ServiceType.duct),
    ]));
    final plan = ctl.straightenRuns(_all(_net(c)))!;
    expect(plan.runs, isNotEmpty);
    final bends = {
      for (final n in _net(c).nodes)
        if (isBendNode(_net(c), n.id) && bendTurns(_net(c), n.id)) n.id,
    };
    expect(bends, hasLength(plan.runs.length));

    ctl.autoPlaceRoomTerminals(room: office, metersPerPixel: 0.01);
    final net = _net(c);
    // The old diffusers, their ducts and every bend that served them are
    // gone; the trunk stays, the new generation is unconnected.
    for (final id in bends) {
      expect(net.nodeById(id), isNull, reason: id);
    }
    expect(net.edges.map((e) => e.id).toList(), ['trunk']);
    expect(net.nodes.where((n) => n.component == null).map((n) => n.id).toSet(),
        {'J0', 'J'});
  });
}
