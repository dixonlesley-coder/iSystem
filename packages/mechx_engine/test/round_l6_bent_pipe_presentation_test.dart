// Round L, stage L-6 — a BENT pipe reads as ONE pipe on every issued sheet:
//   * `planDevelopedEdgeLengths` — the plan prints the developed length;
//   * `runCentrelineLabels` — one set-out label for the whole pipe;
//   * `contractBendChains` — the schematic riser draws a bent pipe as one
//     edge (no junction square at a plan bend), tagged with the summed
//     length.
// Inputs: the square house (12 one-bend runs) and its frozen diagonal twin
// (same topology, same spec lengths, no bend).
import 'package:mechx_engine/network/network.dart';
import 'package:mechx_engine/network/run_chain.dart';
import 'package:mechx_engine/report/mechanical_sld_drawing.dart';
import 'package:mechx_engine/report/plan_annotation_layout.dart';
import 'package:mechx_engine/report/plan_symbols.dart';
import 'package:mechx_engine/report/sld_sheet.dart';
import 'package:mechx_engine/units.dart';
import 'package:test/test.dart';

import 'reference/house.dart';
import 'reference/house_diagonal.dart';

Map<String, Length> _lengths(ReferenceBuilding b) => {
      for (final e in b.network.edges)
        e.id: edgeLength(e, b.network,
            calibrationBySheet: b.calibrations,
            building: b.building,
            mounting: b.mounting),
    };

void main() {
  final square = buildHouse();
  final diagonal = buildDiagonalHouse();
  final net = square.network;

  group('planDevelopedEdgeLengths', () {
    test(
        'every leg of a bent pipe carries the developed length; straight '
        'runs and risers are unchanged', () {
      final raw = _lengths(square);
      final dev = planDevelopedEdgeLengths(net: net, edgeLengths: raw);
      // B1 -> WC1: 1.0 m plan (two legs) + the 2.1 m drop = 3.1 m.
      expect(dev['e_cw_B1_WC1']!.meters, closeTo(3.1, 1e-9));
      expect(dev['e_cw_B1_WC1_a']!.meters, closeTo(3.1, 1e-9));
      // The legs themselves: 0.25 m north on the ceiling, then 0.75 m west
      // + the 2.1 m drop at the fixture.
      expect(raw['e_cw_B1_WC1_a']!.meters, closeTo(0.25, 1e-9));
      expect(raw['e_cw_B1_WC1']!.meters, closeTo(0.75 + 2.1, 1e-9));
      // WC1 -> D1 drain: 1.5 m.
      expect(dev['e_dr_WC1_D1']!.meters, closeTo(1.5, 1e-9));
      expect(dev['e_dr_WC1_D1_a']!.meters, closeTo(1.5, 1e-9));
      // Straight runs and risers keep their own length.
      for (final id in [
        'e_cw_A1_B1',
        'e_cw_B0_LAV0',
        'e_dr_KS0_D0',
        'e_cw_A1_A0',
        'e_dr_D0_OUT'
      ]) {
        expect(dev[id], raw[id], reason: id);
      }
      expect(dev.keys.toSet(), raw.keys.toSet());
    });

    test('a network without bends returns the given map itself', () {
      final raw = _lengths(diagonal);
      expect(
          identical(
              planDevelopedEdgeLengths(net: diagonal.network, edgeLengths: raw),
              raw),
          isTrue);
    });

    test(
        'a pipe whose legs differ (tag, or an unmeasured leg) keeps each '
        'leg\'s own length', () {
      final raw = _lengths(square);
      final tagged = planDevelopedEdgeLengths(
          net: net,
          edgeLengths: raw,
          edgeTags: {'e_cw_B1_WC1': 'X', 'e_cw_B1_WC1_a': 'Y'});
      expect(tagged['e_cw_B1_WC1'], raw['e_cw_B1_WC1']);
      expect(tagged['e_cw_B1_WC1_a'], raw['e_cw_B1_WC1_a']);
      // The other bent pipes are still developed.
      expect(tagged['e_dr_WC1_D1']!.meters, closeTo(1.5, 1e-9));
      final partial = {...raw}..remove('e_cw_B1_WC1_a');
      expect(
          planDevelopedEdgeLengths(
              net: net, edgeLengths: partial)['e_cw_B1_WC1'],
          raw['e_cw_B1_WC1']);
    });
  });

  group('planBentPipeElevationLabels', () {
    final raw = _lengths(square);
    final perLeg =
        runCentrelineLabels(net, square.building, mounting: square.mounting);
    final di = runCentrelineLabels(diagonal.network, diagonal.building,
        mounting: diagonal.mounting);

    test(
        'both legs of a bent branch print the label of the whole pipe — '
        'the straight run\'s own label', () {
      // Per leg: the first leg hangs level on the ceiling main, the second
      // carries the one 2.10 m drop (ceiling 3.5 - 0.3 = 3.20 m above FFL;
      // fixture at 1.1 m).
      expect(perLeg['e_cw_B1_WC1_a'], 'CL +3.20');
      expect(perLeg['e_cw_B1_WC1'], 'CL +3.20 drop 2.10 m');
      final pipe = planBentPipeElevationLabels(
          net: net, labels: perLeg, edgeLengths: raw);
      expect(pipe['e_cw_B1_WC1'], 'CL +3.20 drop 2.10 m');
      expect(pipe['e_cw_B1_WC1_a'], 'CL +3.20 drop 2.10 m');
      // Same topology, same levels: every run of the diagonal house prints
      // the label its (bent or straight) twin prints.
      for (final MapEntry(:key, :value) in di.entries) {
        expect(pipe[key], value, reason: key);
      }
      // Gravity runs print no CL, bent or not.
      expect(pipe.containsKey('e_dr_WC1_D1'), isFalse);
      expect(pipe.containsKey('e_dr_WC1_D1_a'), isFalse);
    });

    test('no bent pipe: the given map itself', () {
      expect(
          identical(
              planBentPipeElevationLabels(
                  net: diagonal.network,
                  labels: di,
                  edgeLengths: _lengths(diagonal)),
              di),
          isTrue);
    });

    test(
        'legs that disagree on the hanging height, carry two drops or lack '
        'a label keep their own labels', () {
      for (final a in ['CL +1.10', 'CL +3.20 drop 0.50 m', null]) {
        final labels = {...perLeg};
        if (a == null) {
          labels.remove('e_cw_B1_WC1_a');
        } else {
          labels['e_cw_B1_WC1_a'] = a;
        }
        final pipe = planBentPipeElevationLabels(
            net: net, labels: labels, edgeLengths: raw);
        expect(pipe['e_cw_B1_WC1'], 'CL +3.20 drop 2.10 m', reason: '$a');
        expect(pipe['e_cw_B1_WC1_a'], a, reason: '$a');
      }
    });
  });

  group('contractBendChains', () {
    test(
        'the square house contracts to the spec topology: 22 nodes, 26 '
        'edges, each run between its two real ends, orientation kept', () {
      final c = contractBendChains(net);
      expect(c.network.nodes.length, 22);
      expect(c.network.edges.length, 26);
      expect([for (final e in c.network.edges) e.id],
          [for (final e in diagonal.network.edges) e.id]);
      for (final e in diagonal.network.edges) {
        final k = c.network.edgeById(e.id)!;
        expect((
          k.fromId,
          k.toId,
          k.service,
          k.kind
        ), (
          e.fromId,
          e.toId,
          e.service,
          e.kind
        ), reason: e.id);
      }
      expect(c.legsByEdge.length, 12);
      expect(c.legsByEdge['e_cw_B1_WC1']!.toSet(),
          {'e_cw_B1_WC1_a', 'e_cw_B1_WC1'});
      expect(c.endOfBend['B1_WC1_k1'], 'B1');
      expect(c.endOfBend['WC1_D1_k1'], 'D1');
    });

    test('a network without bends is returned as is', () {
      final c = contractBendChains(diagonal.network);
      expect(identical(c.network, diagonal.network), isTrue);
      expect(c.legsByEdge, isEmpty);
    });

    test('a leg with its own hand size is a different pipe: not contracted',
        () {
      final edges = [
        for (final e in net.edges)
          e.id == 'e_cw_B1_WC1_a'
              ? e.copyWith(sizeOverride: const Diameter(0.025))
              : e,
      ];
      final c = contractBendChains(Network(nodes: net.nodes, edges: edges));
      expect(c.legsByEdge.containsKey('e_cw_B1_WC1'), isFalse);
      expect(c.network.nodeById('B1_WC1_k1'), isNotNull);
      expect(c.legsByEdge.length, 11);
    });
  });

  test(
      'the mechanical riser draws the bent house exactly as it draws the '
      'network contracted by hand with the summed lengths, and tags each '
      'bent pipe once with its developed length', () {
    final raw = _lengths(square);
    final sheet = buildMechanicalRiserSld(
        network: net, building: square.building, edgeLengths: raw);
    final c = contractBendChains(net);
    final summed = <String, Length>{
      for (final e in c.network.edges)
        e.id: Length((c.legsByEdge[e.id] ?? [e.id])
            .fold(0.0, (s, id) => s + raw[id]!.meters)),
    };
    final byHand = buildMechanicalRiserSld(
        network: c.network, building: square.building, edgeLengths: summed);
    List<String> texts(SldSheet s) => [
          for (final p in s.prims)
            if (p is SldLabel) '${p.x},${p.y},${p.text}',
        ];
    expect(texts(sheet), texts(byHand));
    expect(sheet.prims.length, byHand.prims.length);
    // The developed lengths, not the legs': 3.1 m (WC branches), never the
    // 0.3 m / 2.9 m legs.
    final all = texts(sheet).join('\n');
    expect(all, contains('3.1 m'));
    expect(all, isNot(contains('2.9 m')));
  });
}
