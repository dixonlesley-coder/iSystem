// Round L, stages L-7 / L-8 — what the square redraw of the shophouse row,
// the office, the apartment and the tower changes in the take-off: one elbow per bend, on the bent pipe's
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
    // Apartment. Cold DN15: per unit the LAV, SH and KS branches (3 x 2
    // units x 12 floors = 72). Cold DN20: the M -> Kb branch on 12 floors
    // + the BR -> M trunk on floors 10, 11 = 14 bends, + 1 that is not a
    // bend: the foot GR0 of the gravity riser under the 0 px PRV splice
    // counts the riser-to-floor-run elbow in the drawn network, and the
    // contraction merges GR0 into the PRV node (which counts none).
    // Drainage: the LAV drains (DN40, 24), the WC drains (DN75, 24), the two
    // stack bases to the junction J (DN100, 2). Fire: the standby pump's two
    // legs (DN125) and the jockey pump's two (DN25).
    'apartment': {
      'coldWater/elbow/15': 72,
      'coldWater/elbow/20': 14 + 1,
      'drainage/elbow/40': 24,
      'drainage/elbow/75': 24,
      'drainage/elbow/100': 2,
      'fireHydrant/elbow/125': 2,
      'fireHydrant/elbow/25': 2,
    },
    // Tower (the PRV feet GRk carry the riser on, so none is a degree-2
    // node). Cold: per floor UR and LAVa (DN15, 60) and WCa, WCb (DN25,
    // 60) — LAVb's branch is straight; the BR -> T trunk on floors 27..29
    // (DN32, 3); the standby transfer pump's two legs (DN80, 2). Hot (DN15):
    // the LAVb branch on three floors + the heater's outlet = 4. Drainage:
    // LAVa, LAVb (DN40, 60), UR (DN50, 30), WCa, WCb (DN75, 60). Fire: the
    // standby legs of both pump rooms (DN150, 4), the jockey legs (DN25,
    // 4), the break-tank fill (DN125, 1). 60 + 60 + 3 + 2 + 4 + 150 + 9 =
    // 288.
    'tower': {
      'coldWater/elbow/15': 60,
      'coldWater/elbow/25': 60,
      'coldWater/elbow/32': 3,
      'coldWater/elbow/80': 2,
      'hotWater/elbow/15': 4,
      'drainage/elbow/40': 60,
      'drainage/elbow/50': 30,
      'drainage/elbow/75': 60,
      'fireHydrant/elbow/150': 4,
      'fireHydrant/elbow/25': 4,
      'fireHydrant/elbow/125': 1,
    },
  };
  const bends = {
    'shophouse': 42,
    'office': 36,
    'apartment': 140,
    'tower': 288,
  };
  // The non-turning degree-2 nodes the contraction also removes.
  const splices = {'apartment': 1};
  // The levelled bends (between two below-ceiling ends); every other bend
  // is bare.
  const levelled = <String, Set<String>>{
    'apartment': {'FT_FPS_k1', 'FT_FJ_k1'},
    'tower': {
      'GT_TPS_k1',
      'FT_FPS_k1',
      'FT_FJ_k1',
      'BT_FP2S_k1',
      'BT_FJ2_k1',
    },
  };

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
        // A degree-2 bare node that does not turn is not a drawn bend: the
        // riser foot under a 0 px PRV splice (apartment GR0) is one.
        final bendIds = [
          for (final n in net.nodes)
            if (isBendNode(net, n.id) && bendTurns(net, n.id)) n.id,
        ];
        expect(bendIds.length, bends[spec.key]);
        for (final id in bendIds) {
          // A bend is bare (the run hangs from a ceiling main or is a
          // gravity drain) unless both its ends sit below the ceiling.
          expect(net.nodeById(id)!.mountHeight != null,
              levelled[spec.key]?.contains(id) ?? false,
              reason: id);
        }

        final bent = _fittings(c);
        final spine = contractBendChains(net);
        expect(spine.legsByEdge.length,
            bends[spec.key]! + (splices[spec.key] ?? 0));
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
