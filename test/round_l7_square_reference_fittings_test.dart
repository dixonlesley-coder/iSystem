// Round L, stage L-7 — what the square redraw of the shophouse row and the
// office changes in the take-off: one elbow per bend, on the bent pipe's
// bore, and nothing else.
//
// The building is loaded twice into the SAME project: as drawn (bent), and
// with every bent pipe contracted to one straight edge between its two real
// ends (`contractBendChains` — the spec topology). The fittings of the two
// differ by elbows only, and the totals are the bends counted by hand from
// the layout. (The BOM metres are pinned unchanged by the building's own
// test, `reference_<building>_app_test.dart`, which this stage does not
// touch; the contracted network is not a length reference: its edges are
// the straight chords.)
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mechx/store/network_store.dart';
import 'package:mechx/store/solve_store.dart';
import 'package:mechx_engine/geometry/run_straighten.dart';
import 'package:mechx_engine/network/run_chain.dart';
import 'package:mechx_engine/sizing/bom.dart';

import 'reference_drawing_loader.dart';

Map<String, int> _fittings(ProviderContainer c) => {
  for (final l in c.read(fittingsProvider))
    '${l.service.name}/${l.type.name}/${l.diameterMm}': l.count,
};

void main() {
  // The elbows the square drawing adds, by hand from the layout
  // (`square_layouts.dart`), keyed service/elbow/DN:
  const added = <String, Map<String, int>>{
    // Shophouse, per unit (x 3 units): on each of 3 floors the WC and LAV
    // cold branches (DN15) = 6, + the KS0 cold branch (DN15) = 7 cold;
    // drains: 3 WC (DN75), 3 LAV (DN40) + KS0 (DN40) = 4.
    'shophouse': {
      'coldWater/elbow/15': 3 * 7,
      'drainage/elbow/75': 3 * 3,
      'drainage/elbow/40': 3 * 4,
    },
    // Office, per floor (x 4 floors): cold branches WCa, WCb (DN25) and
    // LAVa, LAVb (DN15) bend once — the urinal's branch is straight; drains
    // WCa, WCb (DN75), UR (DN50), LAVa, LAVb (DN40) bend once.
    'office': {
      'coldWater/elbow/25': 4 * 2,
      'coldWater/elbow/15': 4 * 2,
      'drainage/elbow/75': 4 * 2,
      'drainage/elbow/50': 4 * 1,
      'drainage/elbow/40': 4 * 2,
    },
  };
  const bends = {'shophouse': 42, 'office': 36};

  for (final spec in kRefDrawingSpecs.where((s) => added.containsKey(s.key))) {
    testWidgets(
      '${spec.key}: the square drawing adds one elbow per bend, on the '
      'bent pipe\'s bore',
      (t) async {
        final c = ProviderContainer();
        addTearDown(c.dispose);
        await t.runAsync(() => loadRefDrawingSpec(c, spec));
        final net = c.read(networkControllerProvider).network;

        expect(offSquareRunIds(net), isEmpty);
        final bendIds = [
          for (final n in net.nodes)
            if (isBendNode(net, n.id)) n.id,
        ];
        expect(bendIds.length, bends[spec.key]);
        for (final id in bendIds) {
          expect(bendTurns(net, id), isTrue, reason: id);
          // No bend is levelled: every bent run hangs from a ceiling main or
          // is a gravity drain.
          expect(net.nodeById(id)!.mountHeight, isNull, reason: id);
        }

        final bent = _fittings(c);
        final spine = contractBendChains(net);
        expect(spine.legsByEdge.length, bends[spec.key]);
        c.read(networkControllerProvider.notifier).loadNetwork(spine.network);
        await t.pump();
        final straight = _fittings(c);

        final diff = <String, int>{
          for (final k in {...bent.keys, ...straight.keys})
            if ((bent[k] ?? 0) != (straight[k] ?? 0))
              k: (bent[k] ?? 0) - (straight[k] ?? 0),
        };
        expect(diff, added[spec.key]);
        expect(
          diff.keys.every((k) => k.contains('/${FittingType.elbow.name}/')),
          isTrue,
        );
      },
    );
  }
}
