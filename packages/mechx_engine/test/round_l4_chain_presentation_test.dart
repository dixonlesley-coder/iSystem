// Round L, stage L-4 — ONE pen and ONE tag per bent pipe (engine side):
// `runChainOf` / `pipeEndsOf`, `planLineClassFor` on the pipe's ends, and
// `planChainSilencedTagIds` in the shared plan layout.
import 'package:mechx_engine/network/network.dart';
import 'package:mechx_engine/network/run_chain.dart';
import 'package:mechx_engine/report/line_weights.dart';
import 'package:mechx_engine/report/plan_annotation_layout.dart';
import 'package:mechx_engine/standards/sni.dart';
import 'package:test/test.dart';

import 'reference/house.dart';
import 'reference/split_runs.dart';
import 'reference/tower.dart';

NetNode _n(String id, double x, double y,
        {NodeRole role = NodeRole.main,
        NodeComponent? component,
        PlumbingFixture? fixture,
        int floor = 0}) =>
    NetNode(
        id: id,
        sheetId: 's',
        x: x,
        y: y,
        floorIndex: floor,
        role: role,
        component: component,
        fixture: fixture);

NetEdge _e(String id, String a, String b,
        [ServiceType s = ServiceType.coldWater,
        EdgeKind kind = EdgeKind.run]) =>
    NetEdge(id: id, fromId: a, toId: b, service: s, kind: kind);

PlanEdgeLabelText _t(String text) => (text: text, split: null);

void main() {
  group('runChainOf is the chain runBendChains returns, found locally', () {
    for (final (name, build) in [('house', buildHouse), ('tower', buildTower)]) {
      test('$name, every run split at a bend', () {
        final b = build();
        final net = splitEveryRun(b.network, b.building, b.mounting);
        final byEdge = <String, RunChain>{
          for (final c in runBendChains(net))
            for (final id in c.edgeIds) id: c,
        };
        for (final e in net.edges) {
          final local = runChainOf(net, e);
          final want = byEdge[e.id];
          if (want == null) {
            expect(e.kind, EdgeKind.riser);
            expect(local.edgeIds, [e.id]);
            continue;
          }
          expect(local.edgeIds, want.edgeIds, reason: e.id);
          expect(local.nodeIds, want.nodeIds, reason: e.id);
          expect(pipeEndsOf(net, e), (want.endA, want.endB));
        }
      });
    }

    test('a closed loop of bends is one chain from any of its legs', () {
      final net = Network(nodes: [
        _n('A', 0, 0),
        _n('B', 100, 0),
        _n('C', 100, 100),
        _n('D', 0, 100),
      ], edges: [
        _e('ab', 'A', 'B'),
        _e('bc', 'B', 'C'),
        _e('cd', 'C', 'D'),
        _e('da', 'D', 'A'),
      ]);
      for (final e in net.edges) {
        expect(runChainOf(net, e).edgeIds.toSet(), {'ab', 'bc', 'cd', 'da'});
        expect(runChainOf(net, e).edgeIds, hasLength(4));
      }
    });
  });

  group('planLineClassFor reads the ends of the PIPE', () {
    // A tee T on a main W-T-E; a branch T - K - F bent at K to a lavatory;
    // a pump P - K2 - M bent at K2 onto the main's far end.
    final net = Network(nodes: [
      _n('W', -200, 0),
      _n('T', 0, 0),
      _n('E', 200, 0),
      _n('K', 0, 50),
      _n('F', 80, 50, role: NodeRole.fixture, fixture: PlumbingFixture.lavatory),
      _n('P', -300, 80, role: NodeRole.plant, component: NodeComponent.pump),
      _n('K2', -200, 80),
      _n('X', -200, -80),
    ], edges: [
      _e('x', 'W', 'X'),
      _e('w', 'W', 'T'),
      _e('e', 'T', 'E'),
      _e('tk', 'T', 'K'),
      _e('kf', 'K', 'F'),
      _e('pk', 'P', 'K2'),
      _e('kw', 'K2', 'W'),
    ]);
    PlanLineClass cls(String id) =>
        planLineClassFor(net.edgeById(id)!, net, const {});

    test('both legs of the branch to a fixture are a connection', () {
      expect(cls('kf'), PlanLineClass.connection);
      expect(cls('tk'), PlanLineClass.connection);
    });

    test('both legs of the pump discharge are main', () {
      expect(cls('pk'), PlanLineClass.main);
      expect(cls('kw'), PlanLineClass.main);
    });

    test('a bend-free run reads its own ends, as before', () {
      // W carries three runs (w, x and the pump pipe's leg kw), so it is a
      // tee, not a bend: w and e are plain unsized branches.
      expect(cls('w'), PlanLineClass.branch);
      expect(cls('e'), PlanLineClass.branch);
    });
  });

  group('one tag per bent pipe', () {
    // T(0,0) - K(0,50) - F(80,50): legs 50 px and 80 px.
    Network bent({double fx = 80}) => Network(nodes: [
          _n('W', -200, 0),
          _n('T', 0, 0),
          _n('E', 200, 0),
          _n('K', 0, 50),
          _n('F', fx, 50,
              role: NodeRole.fixture, fixture: PlumbingFixture.lavatory),
        ], edges: [
          _e('w', 'W', 'T'),
          _e('e', 'T', 'E'),
          _e('tk', 'T', 'K'),
          _e('kf', 'K', 'F'),
        ]);
    bool onFloor(NetNode n) => n.sheetId == 's' && n.floorIndex == 0;
    Set<String> silenced(Network net, Map<String, PlanEdgeLabelText> labels) =>
        planChainSilencedTagIds(net: net, edgeLabels: labels, onFloor: onFloor);

    test('identical tags: only the longest leg keeps its tag', () {
      final net = bent();
      expect(
          silenced(net, {
            'w': _t('DN25 CW'),
            'e': _t('DN25 CW'),
            'tk': _t('DN15 CW'),
            'kf': _t('DN15 CW'),
          }),
          {'tk'});
    });

    test('equal legs: the geometrically smallest keeps it (never an id)', () {
      // Both legs 50 px. Keys: tk spans (0,0)-(0,50), kf spans (0,50)-(50,50);
      // tk's first point (0,0) sorts before kf's (0,50).
      final net = bent(fx: 50);
      expect(silenced(net, {'tk': _t('DN15 CW'), 'kf': _t('DN15 CW')}), {'kf'});
    });

    test('legs that would print different tags (a hand size on one leg) keep '
        'both; an untagged leg keeps the other', () {
      final net = bent();
      expect(silenced(net, {'tk': _t('DN20 CW'), 'kf': _t('DN15 CW')}), isEmpty);
      expect(silenced(net, {'kf': _t('DN15 CW')}), isEmpty);
    });

    test('a floor without a bend silences nothing', () {
      final net = Network(
          nodes: [_n('A', 0, 0), _n('B', 100, 0)], edges: [_e('ab', 'A', 'B')]);
      expect(silenced(net, {'ab': _t('DN15 CW')}), isEmpty);
    });

    test('the plan layout places one run tag for the bent pipe', () {
      final net = bent();
      PlanAnnotations lay(Map<String, PlanEdgeLabelText> labels) =>
          layoutPlanAnnotations(
              net: net,
              sheetId: 's',
              floorIndex: 0,
              map: (x, y) => (x: x, y: y),
              unitsPerMm: 1 / kPlanPaperMmPerPt,
              edgeLabels: labels);
      final a = lay({
        'w': _t('DN25 CW'),
        'e': _t('DN25 CW'),
        'tk': _t('DN15 CW'),
        'kf': _t('DN15 CW'),
      });
      final runIds = [
        for (final l in a.labels)
          if (l.kind == PlanLabelKind.run) l.id,
      ]..sort();
      // w and e are separate pipes (T is a tee); the branch is tagged once,
      // on its longer leg kf.
      expect(runIds, ['e', 'kf', 'w']);
      // With differing leg tags every leg is tagged.
      final b = lay({'tk': _t('DN20 CW'), 'kf': _t('DN15 CW')});
      expect([
        for (final l in b.labels)
          if (l.kind == PlanLabelKind.run) l.id,
      ]..sort(), ['kf', 'tk']);
    });
  });
}
