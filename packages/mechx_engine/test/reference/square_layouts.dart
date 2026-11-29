// Round L (stage L-5) — the SQUARE layouts of the five reference buildings.
//
// Position + polyline tables only (no network): every node position of each
// building and the bends of each run, authored so that
//   * every leg lies on an axis or a 45-degree diagonal, and
//   * every run's developed length is its SPEC length exactly.
// Topology and lengths are the specification; positions are free, so each
// building is re-authored here. `reference_square_layouts_test.dart` proves
// each sheet ([squareSheetDefects]) before any fixture file is redrawn; the
// fixture files then read their coordinates and bends from these tables
// ([SqSheet.at], [SqSheet.run]).
//
// A fixture hung from a cold tee and a drain junction is placed by the 2x2
// leg solve ([squareMeet]) from the DIRECTIONS given here, so no coordinate
// of a bent run is typed in by hand. A toilet core is authored once in
// local directions and turned / mirrored into place ([_core]).
//
// All coordinates are sheet pixels at 0.02 m/px (50 px = 1 m), y south.
library;

import 'package:mechx_engine/network/network.dart';

import 'square_layout.dart';

const _cw = ServiceType.coldWater;
const _hw = ServiceType.hotWater;
const _dr = ServiceType.drainage;
const _rw = ServiceType.rainwater;
const _fh = ServiceType.fireHydrant;
const _sp = ServiceType.fireSprinkler;

/// Metres -> pixels.
double _px(double m) => m / 0.02;

Pt _add(Pt a, Pt b) => (a.$1 + b.$1, a.$2 + b.$2);

/// A local direction mirrored east-west (when [mirror]) and then turned
/// [turn] x 45 degrees clockwise.
Dir _orient(Dir d, {required int turn, required bool mirror}) {
  final m = mirror ? Dir.values[(12 - d.index) % 8] : d;
  return m.turned(turn);
}

/// A local offset mirrored / turned like [_orient] ([turn] even: quarter
/// turns only).
Pt _orientPt(Pt p, {required int turn, required bool mirror}) {
  var x = mirror ? -p.$1 : p.$1, y = p.$2;
  for (var i = 0; i < turn ~/ 2; i++) {
    final t = x;
    x = -y;
    y = t;
  }
  return (x, y);
}

/// One fixture of a core: its cold branch from the tee (length m, local
/// directions from the TEE) and its drain to the stack (length m, local
/// directions from the STACK).
class _Fx {
  final String id;
  final double coldM;
  final List<Dir> cold;
  final double drainM;
  final List<Dir> drain;
  const _Fx(this.id, this.coldM, this.cold, this.drainM, this.drain);
}

/// A sheet under construction.
class _Sheet {
  final String name;
  final List<SqNode> nodes = [];
  final List<SqRun> runs = [];
  _Sheet(this.name);

  Pt at(String id) => nodes.firstWhere((n) => n.id == id).at;

  /// A node at the ceiling main level (a bare main / riser node).
  void main(String id, Pt at) => nodes.add(SqNode(id, at));

  /// A fixture or floor-standing plant node (below the ceiling).
  void low(String id, Pt at) => nodes.add(SqNode(id, at, ceiling: false));

  /// A straight run of [m] metres.
  void straight(ServiceType s, String from, String to, double m) =>
      runs.add(SqRun(s, from, to, _px(m)));

  /// A bent run of [m] metres whose legs run along [dirs] from [from].
  void bent(ServiceType s, String from, String to, double m, List<Dir> dirs) =>
      runs.add(SqRun(
          s, from, to, _px(m), squarePolyline(at(from), at(to), _px(m), dirs)));

  /// A LOW node [id] reached from [a] ([ma] metres along [dirsA]) and from
  /// [b] ([mb] metres along [dirsB]); the run a -> id is service [sa], the
  /// run id -> b service [sb] (drawn from [id], so [dirsB] reads from [b]).
  void meet(String id, ServiceType sa, String a, double ma, List<Dir> dirsA,
      ServiceType sb, String b, double mb, List<Dir> dirsB,
      {bool ceiling = false, bool bFirst = false}) {
    final m = squareMeet(at(a), _px(ma), dirsA, at(b), _px(mb), dirsB);
    nodes.add(SqNode(id, m.at, ceiling: ceiling));
    runs.add(SqRun(sa, a, id, _px(ma), m.viaA));
    runs.add(bFirst
        ? SqRun(sb, b, id, _px(mb), m.viaB)
        : SqRun(sb, id, b, _px(mb), m.viaB.reversed.toList()));
  }

  /// A toilet core: each fixture of [fx] hung from [tee] (cold) and draining
  /// to [stack], the local directions mirrored / turned into place. Fixture
  /// ids are `<id><suffix>`.
  void core(String tee, String stack, List<_Fx> fx,
      {int turn = 0, bool mirror = false, String suffix = ''}) {
    for (final f in fx) {
      meet(
          '${f.id}$suffix',
          _cw,
          tee,
          f.coldM,
          [for (final d in f.cold) _orient(d, turn: turn, mirror: mirror)],
          _dr,
          stack,
          f.drainM,
          [for (final d in f.drain) _orient(d, turn: turn, mirror: mirror)]);
    }
  }

  SqSheet build() =>
      SqSheet(name, List.unmodifiable(nodes), List.unmodifiable(runs));
}

// ═══════════════════════════════════════════════════════════════════════════
// 1. HOUSE
// ═══════════════════════════════════════════════════════════════════════════

/// The sheet offset the house fixture applies to every node.
const Pt kHouseOffset = (400, 400);

Pt _h(double x, double y) => _add((x, y), kHouseOffset);

/// Lantai 2 core: the stack top D1 is (-75, +25) px from the tee B1. All
/// three fixtures on right-angle branches (no 45-degree leg).
const List<_Fx> _houseCoreL2 = [
  _Fx('WC1', 1.0, [Dir.n, Dir.w], 1.5, [Dir.e, Dir.n]),
  _Fx('LAV1', 1.5, [Dir.s, Dir.w], 1.5, [Dir.s, Dir.e]),
  _Fx('SH1', 2.0, [Dir.w, Dir.n], 1.5, [Dir.n, Dir.e]),
];

/// Lantai 1 core: the stack foot D0 is (-50, +50) px from the tee B0. B0
/// already carries the trunk (east) and the branch to C0 (south), so the
/// shower leaves on a 45-degree leg; the kitchen sink (from C0) drains on a
/// straight 45-degree run.
const List<_Fx> _houseCoreL1 = [
  _Fx('WC0', 1.0, [Dir.n, Dir.w], 1.5, [Dir.e, Dir.n]),
  _Fx('LAV0', 1.5, [Dir.w], 1.5, [Dir.w, Dir.n]),
  _Fx('SH0', 2.0, [Dir.sw, Dir.s], 1.5, [Dir.s, Dir.e]),
];

/// The house: Lantai 1 (`s_L1`) and Lantai 2 (`s_L2`).
List<SqSheet> houseSquareSheets() {
  final l2 = _Sheet('s_L2')
    ..low('RT', _h(350, -50))
    ..main('A1', _h(250, -50))
    ..main('B1', _h(100, -50))
    ..main('D1', _h(25, -25))
    ..main('VTR', _h(25, -25))
    ..low('RD', _h(600, 300))
    ..main('RW1', _h(650, 300))
    ..straight(_cw, 'RT', 'A1', 2.0)
    ..straight(_cw, 'A1', 'B1', 3.0)
    ..straight(_rw, 'RD', 'RW1', 1.0);
  l2.core('B1', 'D1', _houseCoreL2);

  final l1 = _Sheet('s_L1')
    ..main('A0', _h(250, -50))
    ..main('B0', _h(50, -50))
    ..main('C0', _h(50, 100))
    ..main('D0', _h(0, 0))
    ..main('OUT', _h(0, -300))
    ..low('HB0', _h(-200, 100))
    ..main('RW0', _h(650, 300))
    ..main('RWOUT', _h(650, 500))
    ..straight(_cw, 'A0', 'B0', 4.0)
    ..straight(_cw, 'B0', 'C0', 3.0)
    ..straight(_cw, 'C0', 'HB0', 5.0)
    ..straight(_dr, 'D0', 'OUT', 6.0)
    ..straight(_rw, 'RW0', 'RWOUT', 4.0);
  l1.core('B0', 'D0', _houseCoreL1);
  l1.meet('KS0', _cw, 'C0', 1.0, [Dir.e, Dir.n], _dr, 'D0', 2.0, [Dir.se]);
  return [l1.build(), l2.build()];
}

// ═══════════════════════════════════════════════════════════════════════════
// 2. SHOPHOUSE ROW
// ═══════════════════════════════════════════════════════════════════════════

/// The sheet offset and the unit pitch (px) of the shophouse fixture.
const Pt kShopOffset = (400, 400);
const double kShopPitchPx = 300;

/// One unit's core: the stack D is 1.5 m due east of the tee B (the trunk
/// arrives from the west). The Lantai-1 kitchen sink drains on a 45-degree
/// first leg.
const List<_Fx> _shopCore = [
  _Fx('WC', 1.0, [Dir.e, Dir.n], 1.5, [Dir.n, Dir.w]),
  _Fx('LAV', 1.5, [Dir.s, Dir.e], 1.5, [Dir.w, Dir.s]),
];
const _shopSink = _Fx('KS', 4.0, [Dir.n, Dir.e], 2.0, [Dir.ne, Dir.n]);

/// The shophouse row: Lantai 1 / 2 / 3 (`s_L1`..`s_L3`), units A, B, C. Node
/// ids are `<base>_<unit>` as in the fixture.
List<SqSheet> shophouseSquareSheets() {
  final sheets = [for (var f = 0; f < 3; f++) _Sheet('s_L${f + 1}')];
  const units = ['A', 'B', 'C'];
  for (var i = 0; i < units.length; i++) {
    final u = units[i];
    Pt p(double x, double y) => _add((x + i * kShopPitchPx, y), kShopOffset);
    String id(String b) => '${b}_$u';
    for (var f = 0; f < 3; f++) {
      final s = sheets[f];
      s
        ..main(id('U$f'), p(40, 0))
        ..main(id('A$f'), p(90, -150))
        ..main(id('B$f'), p(190, -150))
        ..main(id('D$f'), p(265, -150))
        ..main(id('RW$f'), p(220, 150))
        ..straight(_cw, id('A$f'), id('B$f'), 2.0);
      s.core(
          id('B$f'),
          id('D$f'),
          [
            for (final x in _shopCore)
              _Fx('${x.id}$f', x.coldM, x.cold, x.drainM, x.drain),
            if (f == 0)
              _Fx('${_shopSink.id}0', _shopSink.coldM, _shopSink.cold,
                  _shopSink.drainM, _shopSink.drain),
          ],
          suffix: '_$u');
    }
    sheets[0]
      ..low(id('WM'), p(40, 250))
      ..low(id('GT'), p(40, 100))
      ..low(id('TP'), p(40, 50))
      ..main(id('OUT'), p(265, 250))
      ..main(id('RWOUT'), p(220, 400))
      ..straight(_cw, id('WM'), id('GT'), 3.0)
      ..straight(_cw, id('GT'), id('TP'), 1.0)
      ..straight(_cw, id('TP'), id('U0'), 1.0)
      ..straight(_dr, id('D0'), id('OUT'), 8.0)
      ..straight(_rw, id('RW0'), id('RWOUT'), 5.0);
    if (u == 'A') {
      sheets[0]
        ..main(id('AC0'), p(125, -50))
        ..main(id('AC1'), p(125, 250));
    }
    sheets[2]
      ..low(id('RT'), p(40, -100))
      ..low(id('BS'), p(40, -150))
      ..main(id('VTR'), p(265, -150))
      ..low(id('RD'), p(220, 100))
      ..straight(_cw, id('U2'), id('RT'), 2.0)
      ..straight(_cw, id('RT'), id('BS'), 1.0)
      ..straight(_cw, id('BS'), id('A2'), 1.0)
      ..straight(_rw, id('RD'), id('RW2'), 1.0);
  }
  return [for (final s in sheets) s.build()];
}

// ═══════════════════════════════════════════════════════════════════════════
// 3. OFFICE  (and the tower's typical floor: the same public toilet core)
// ═══════════════════════════════════════════════════════════════════════════

/// The public toilet core, drawn in place (no turn): the riser trunk arrives
/// at the tee from the WEST and the stack sits (+75, +25) px from the tee
/// (1.5 m east, 0.5 m south); its SOUTH port stays free (the outfall). The
/// tee carries six pipes (trunk + five branches) and the stack five drains,
/// so two branches (WCa, UR) and two drains (UR, LAVa) leave on a 45-degree
/// leg; LAVb's 2.5 m branch is straight. Chosen by search over the one-bend
/// cores (round L-7) for two things at once: every riser page of the office
/// places every tag (with the stack amid the fixtures the whole-building
/// riser had no clear slot for the stack's vent / riser tags), and the
/// tower's hot branches to the two lavatories close without a diagonal.
const List<_Fx> _toiletCore = [
  _Fx('WCa', 1.0, [Dir.ne, Dir.e], 1.5, [Dir.w, Dir.n]),
  _Fx('WCb', 2.0, [Dir.n, Dir.e], 1.5, [Dir.n, Dir.w]),
  _Fx('UR', 3.0, [Dir.se, Dir.e], 1.5, [Dir.se, Dir.s]),
  _Fx('LAVa', 1.5, [Dir.s, Dir.e], 1.5, [Dir.sw, Dir.w]),
  _Fx('LAVb', 2.5, [Dir.e], 1.5, [Dir.e, Dir.n]),
];

const int _toiletTurn = 0;
const Pt _toiletStackOffset = (75, 25);

/// The office: `s_L1`..`s_L4` (floor index 0..3).
List<SqSheet> officeSquareSheets() {
  const r = (100.0, 700.0), t = (250.0, 700.0);
  final d = _add(t, _toiletStackOffset);
  final out = <SqSheet>[];
  for (var f = 0; f < 4; f++) {
    final s = _Sheet('s_L${f + 1}')
      ..main('R$f', r)
      ..main('T$f', t)
      ..main('D$f', d)
      ..main('RW$f', (600, 700))
      ..main('H$f', (1150, 900))
      ..low('HYD$f', (1250, 900))
      ..main('S$f', (1000, 700))
      ..straight(_cw, 'R$f', 'T$f', 3.0)
      ..straight(_fh, 'H$f', 'HYD$f', 2.0);
    s.core('T$f', 'D$f', _toiletCore, turn: _toiletTurn, suffix: '$f');
    if (f == 0) {
      s
        ..low('WM', (100, 1000))
        ..low('GT', (100, 850))
        ..low('P1', (100, 800))
        ..main('OUT', (d.$1, d.$2 + 500))
        ..main('RWOUT', (600, 1000))
        ..low('FT', (1000, 1000))
        ..low('FP', (1000, 900))
        ..straight(_cw, 'WM', 'GT', 3.0)
        ..straight(_cw, 'GT', 'P1', 1.0)
        ..straight(_cw, 'P1', 'R0', 2.0)
        ..straight(_dr, 'D0', 'OUT', 10.0)
        ..straight(_rw, 'RW0', 'RWOUT', 6.0)
        ..straight(_fh, 'FT', 'FP', 2.0)
        ..straight(_fh, 'FP', 'H0', 3.0)
        ..straight(_sp, 'FP', 'S0', 4.0);
    }
    if (f == 1) {
      s.main('FCU1', (1350, 250));
      for (var i = 1; i <= 4; i++) {
        s
          ..main('SD$i', (1350, 250 + 150.0 * i))
          ..straight(
              ServiceType.duct, i == 1 ? 'FCU1' : 'SD${i - 1}', 'SD$i', 3.0);
      }
      s
        ..main('RG1', (1450, 250))
        ..main('RG2', (1600, 250))
        ..straight(ServiceType.returnAir, 'RG2', 'RG1', 3.0)
        ..straight(ServiceType.returnAir, 'RG1', 'FCU1', 2.0);
    }
    if (f == 3) {
      s
        ..main('VTR', d)
        ..low('RDa', (600, 600))
        ..low('RDb', (700, 700))
        ..straight(_rw, 'RDa', 'RW3', 2.0)
        ..straight(_rw, 'RDb', 'RW3', 2.0);
      for (var i = 1; i <= 6; i++) {
        s
          ..main('SP$i', (1000 + 150.0 * i, 700))
          ..straight(_sp, i == 1 ? 'S3' : 'SP${i - 1}', 'SP$i', 3.0);
      }
    }
    out.add(s.build());
  }
  return out;
}

// ═══════════════════════════════════════════════════════════════════════════
// The fire pump room shared by the apartment and the tower
// ═══════════════════════════════════════════════════════════════════════════

/// The duty / standby / jockey pump room between the tank [tank] and the
/// header [header] (200 px due north of the tank): the duty pump on the
/// straight 2.0 + 2.0 m line; the standby (east) and the jockey (west) each
/// on 3.0 + 3.0 m legs — suction east / west then north, discharge north
/// then on a 45-degree leg into the header, so the header's east and west
/// ports stay free for the riser mains.
void _firePumpRoom(_Sheet s,
    {required String tank,
    required String header,
    required String duty,
    required String standby,
    required String jockey}) {
  final ft = s.at(tank);
  s
    ..low(duty, (ft.$1, ft.$2 - 100))
    ..straight(_fh, tank, duty, 2.0)
    ..straight(_fh, duty, header, 2.0)
    ..meet(standby, _fh, tank, 3.0, [Dir.e, Dir.n], _fh, header, 3.0,
        [Dir.se, Dir.s])
    ..meet(jockey, _fh, tank, 3.0, [Dir.w, Dir.n], _fh, header, 3.0,
        [Dir.sw, Dir.s]);
}

// ═══════════════════════════════════════════════════════════════════════════
// 4. APARTMENT
// ═══════════════════════════════════════════════════════════════════════════

/// One apartment unit's wet core in LOCAL directions: the stack is
/// (+50, +75) px from the unit tee K; K's north port stays free (the branch
/// from the floor main). Only the lavatory needs 45-degree legs.
const List<_Fx> _aptCore = [
  _Fx('WC', 1.0, [Dir.s], 1.5, [Dir.n, Dir.w]),
  _Fx('LAV', 1.5, [Dir.se, Dir.e], 1.5, [Dir.ne, Dir.n]),
  _Fx('SH', 2.0, [Dir.w, Dir.s], 1.5, [Dir.w]),
  _Fx('KS', 4.0, [Dir.e, Dir.s], 1.5, [Dir.e]),
];
const Pt _aptStackOffset = (50, 75);

/// Apartment plan positions (px). The floor main M; the gravity riser GR
/// 2.0 m west of it; the booster riser BR reached from M by 85.36 px south
/// + 14.64 px west (= 2.0 m), which puts it exactly 1.0 m on a 45-degree
/// leg from the booster set BS.
const Pt kAptM = (300, 800);
const Pt kAptGr = (200, 800);
const Pt kAptA = (200, 850);
const Pt kAptBs = (250, 850);
final Pt kAptBr = (kAptBs.$1 + 50 * Dir.se.dx, kAptBs.$2 + 50 * Dir.se.dy);
const Pt kAptRt = (100, 850);
const Pt kAptU = (100, 950);
const Map<String, Pt> kAptK = {'a': (300, 650), 'b': (450, 650)};

/// The apartment's sheet of floor index [f] (`s_L<f+1>`): the typical
/// two-unit floor, plus on floor 0 the fill line, the drainage junction +
/// outfall and the fire pump room; on the boosted floors (10, 11) the BR
/// trunk; on [prvFloor] the zero-length PRV splice on the gravity riser; on
/// floor 5 the two bedroom AC nodes; on floor 11 the roof plant.
SqSheet apartmentSquareSheet(int f, {int? prvFloor}) {
  const top = 11;
  final s = _Sheet('s_L${f + 1}')
    ..main('M$f', kAptM)
    ..main('GR$f', kAptGr)
    ..main('U$f', kAptU)
    ..main('RW$f', (1000, 300))
    ..main('H$f', (1450, 1100))
    ..low('HYD$f', (1550, 1100))
    ..main('S$f', (1300, 900))
    ..straight(_fh, 'H$f', 'HYD$f', 2.0);
  if (f >= 10) {
    s
      ..main('BR$f', kAptBr)
      ..bent(_cw, 'BR$f', 'M$f', 2.0, [Dir.e, Dir.n]);
  } else {
    s.straight(_cw, 'GR$f', 'M$f', 2.0);
  }
  for (final u in ['a', 'b']) {
    final mirror = u == 'b';
    final k = kAptK[u]!;
    s
      ..main('K$u$f', k)
      ..main('D$u$f',
          _add(k, _orientPt(_aptStackOffset, turn: 4, mirror: mirror)));
    if (u == 'a') {
      s.straight(_cw, 'M$f', 'K$u$f', 3.0);
    } else {
      s.bent(_cw, 'M$f', 'K$u$f', 6.0, [Dir.e, Dir.n]);
    }
    s.core('K$u$f', 'D$u$f', _aptCore, turn: 4, mirror: mirror, suffix: '$u$f');
  }
  if (prvFloor == f) {
    // The PRV station: a node on the riser point and a 0 px run to GR.
    s
      ..main('PRV$f', kAptGr)
      ..runs.add(SqRun(_cw, 'PRV$f', 'GR$f', 0));
  }
  if (f == 0) {
    // The fill line, the drainage junction + outfall, the fire pump room.
    s
      ..low('WM', (100, 1200))
      ..low('GT', (100, 1050))
      ..low('TP', (100, 1000))
      ..straight(_cw, 'WM', 'GT', 3.0)
      ..straight(_cw, 'GT', 'TP', 1.0)
      ..straight(_cw, 'TP', 'U0', 1.0)
      ..main('J', (375, 500))
      ..main('OUT', (375, 0))
      ..bent(_dr, 'Da0', 'J', 4.0, [Dir.n, Dir.e])
      ..bent(_dr, 'Db0', 'J', 4.0, [Dir.n, Dir.w])
      ..straight(_dr, 'J', 'OUT', 10.0)
      ..main('RWOUT', (1000, 600))
      ..straight(_rw, 'RW0', 'RWOUT', 6.0)
      ..low('FT', (1300, 1300))
      ..main('FH', (1300, 1100));
    _firePumpRoom(s,
        tank: 'FT', header: 'FH', duty: 'FP', standby: 'FPS', jockey: 'FJ');
    s
      ..straight(_fh, 'FH', 'H0', 3.0)
      ..straight(_sp, 'FH', 'S0', 4.0);
  }
  if (f == 5) {
    s
      ..main('AC6a', (1775, 300))
      ..main('AC6b', (1975, 300));
  }
  if (f == top) {
    // Roof tank, top main A, booster set, vent terminals, roof drains,
    // sprinkler heads.
    s
      ..low('RT', kAptRt)
      ..main('A', kAptA)
      ..low('BS', kAptBs)
      ..straight(_cw, 'U$top', 'RT', 2.0)
      ..straight(_cw, 'RT', 'A', 2.0)
      ..straight(_cw, 'A', 'BS', 1.0)
      ..straight(_cw, 'BS', 'BR$top', 1.0)
      ..straight(_cw, 'A', 'GR$top', 1.0)
      ..main('VTRa', s.at('Da$top'))
      ..main('VTRb', s.at('Db$top'))
      ..low('RDa', (900, 300))
      ..low('RDb', (1100, 300))
      ..straight(_rw, 'RDa', 'RW$top', 2.0)
      ..straight(_rw, 'RDb', 'RW$top', 2.0);
    for (var i = 1; i <= 6; i++) {
      s
        ..main('SP$i', (1300 + 150.0 * i, 900))
        ..straight(_sp, i == 1 ? 'S$top' : 'SP${i - 1}', 'SP$i', 3.0);
    }
  }
  return s.build();
}

/// The apartment: all twelve sheets `s_L1`..`s_L12`.
List<SqSheet> apartmentSquareSheets({int? prvFloor}) => [
      for (var f = 0; f < 12; f++) apartmentSquareSheet(f, prvFloor: prvFloor),
    ];

// ═══════════════════════════════════════════════════════════════════════════
// 5. TOWER
// ═══════════════════════════════════════════════════════════════════════════

/// Tower plan positions (px). The floor tee T; the gravity riser GR 3.0 m
/// west of it; the top main A 1.0 m south of GR; the booster set BS 1.0 m
/// east of A; the booster riser BR 1.0 m from BS on a 45-degree leg — which
/// puts it 85.36 px south + 64.64 px west of T: a right-angle 3.0 m.
const Pt kTowerT = (400, 700);
const Pt kTowerGr = (250, 700);
const Pt kTowerA = (250, 650);
const Pt kTowerBs = (300, 650);
final Pt kTowerBr =
    (kTowerBs.$1 + 50 * Dir.ne.dx, kTowerBs.$2 + 50 * Dir.ne.dy);
const Pt kTowerRt = (150, 650);
const Pt kTowerU = (150, 750);

/// The upper fire zone (relay room, risers, boxes, sprinkler riser, heads)
/// is the ground layout translated 4.4 m (220 px) NORTH: the break tank BT
/// then sits 150 px west + 20 px north of riser a's top, a right-angle
/// 3.4 m fill.
const Pt kTowerUpperShift = (0, -220);

const Pt _tFt = (1300, 1300);
const Pt _tFh = (1300, 1100);
const Map<String, Pt> _tRiser = {'a': (1450, 1100), 'b': (1000, 1100)};
const Map<String, Pt> _tBox = {'a': (1550, 1100), 'b': (900, 1100)};
const Pt _tS = (1300, 900);

/// The hot branches (top three floors), as directions FROM each lavatory:
/// LAVa on a straight 4.5 m run north, LAVb north then west (5.5 m, one
/// bend) — the hot riser HW lands 4.5 m (225 px) north of LAVa. The heater WH: cold
/// feed from BR straight north (2.0 m), hot outlet (read from HW) north
/// then west (2.0 m). No diagonal leg.
const List<Dir> _tHotA = [Dir.n];
const List<Dir> _tHotB = [Dir.n, Dir.w];
const List<Dir> _tWhCold = [Dir.n];
const List<Dir> _tWhHot = [Dir.n, Dir.w];

/// The tower's sheet of floor index [f] (`s_L<f+1>`): the typical toilet
/// core; on floor 0 the fill line (with the standby transfer pump), the
/// outfall and the ground fire room; on the fire break floor
/// [fireBreakFloor] the break tank + relay room (above it the fire layout is
/// shifted by [kTowerUpperShift]; `null` draws the single-zone network); on
/// a [prvFloors] floor the zero-length PRV splice; on floor 15 the HVAC; on
/// the boosted floors (27..29) the BR trunk and the hot riser + branches; on
/// floor 29 the roof plant.
SqSheet towerSquareSheet(int f,
    {List<int> prvFloors = const [], int? fireBreakFloor = 14}) {
  const top = 29;
  final brk = fireBreakFloor;
  final d = _add(kTowerT, _toiletStackOffset);
  Pt up(Pt p) => _add(p, kTowerUpperShift);
  Pt fire(Pt p) => brk != null && f > brk ? up(p) : p;
  final sAt = brk == null ? _tS : up(_tS);

  final s = _Sheet('s_L${f + 1}')
    ..main('T$f', kTowerT)
    ..main('D$f', d)
    ..main('GR$f', kTowerGr)
    ..main('U$f', kTowerU)
    ..main('RW$f', (1000, 300));
  for (final r in ['a', 'b']) {
    s
      ..main('H$r$f', fire(_tRiser[r]!))
      ..low('HYD$r$f', fire(_tBox[r]!))
      ..straight(_fh, 'H$r$f', 'HYD$r$f', 2.0);
  }
  if (brk == null || f >= brk) s.main('S$f', sAt);
  if (f >= 27) {
    s
      ..main('BR$f', kTowerBr)
      ..bent(_cw, 'BR$f', 'T$f', 3.0, [Dir.s, Dir.e]);
  } else {
    s.straight(_cw, 'GR$f', 'T$f', 3.0);
  }
  s.core('T$f', 'D$f', _toiletCore, turn: _toiletTurn, suffix: '$f');
  if (prvFloors.contains(f)) {
    s
      ..main('PRV$f', kTowerGr)
      ..runs.add(SqRun(_cw, 'PRV$f', 'GR$f', 0));
  }

  if (f == 0) {
    // Fill line with the standby transfer pump, outfall, ground fire room.
    s
      ..low('WM', (150, 1000))
      ..low('GT', (150, 850))
      ..low('TP', (150, 800))
      ..low('TPS', (125, 800))
      ..straight(_cw, 'WM', 'GT', 3.0)
      ..straight(_cw, 'GT', 'TP', 1.0)
      ..straight(_cw, 'TP', 'U0', 1.0)
      ..bent(_cw, 'GT', 'TPS', 1.5, [Dir.w, Dir.n])
      ..bent(_cw, 'TPS', 'U0', 1.5, [Dir.n, Dir.e])
      ..main('OUT', (d.$1, d.$2 + 500))
      ..straight(_dr, 'D0', 'OUT', 10.0)
      ..main('RWOUT', (1000, 600))
      ..straight(_rw, 'RW0', 'RWOUT', 6.0)
      ..low('FT', _tFt)
      ..main('FH', _tFh);
    _firePumpRoom(s,
        tank: 'FT', header: 'FH', duty: 'FP', standby: 'FPS', jockey: 'FJ');
    s
      ..straight(_fh, 'FH', 'Ha0', 3.0)
      ..straight(_fh, 'FH', 'Hb0', 6.0);
    if (brk == null) s.straight(_sp, 'FH', 'S0', 4.0);
  }
  if (brk != null && f == brk) {
    // The lower risers' top boxes, the break tank + relay room, the upper
    // risers' bases.
    s
      ..low('BT', up(_tFt))
      ..main('FH2', up(_tFh))
      ..main('H2a', up(_tRiser['a']!))
      ..main('H2b', up(_tRiser['b']!))
      ..bent(_fh, 'Ha$brk', 'BT', 3.4, [Dir.w, Dir.n]);
    _firePumpRoom(s,
        tank: 'BT', header: 'FH2', duty: 'FP2', standby: 'FP2S', jockey: 'FJ2');
    s
      ..straight(_fh, 'FH2', 'H2a', 3.0)
      ..straight(_fh, 'FH2', 'H2b', 6.0)
      ..straight(_sp, 'FH2', 'S$brk', 4.0);
  }
  if (f == 15) {
    // HVAC: supply and return on axis lines; the toilet exhaust fan ->
    // grille -> grille as a right-angle pair of 3.0 m ducts.
    s.low('AHU1', (2600, 300));
    for (var i = 1; i <= 8; i++) {
      s
        ..main('SD$i', (2600, 300 + 150.0 * i))
        ..straight(
            ServiceType.duct, i == 1 ? 'AHU1' : 'SD${i - 1}', 'SD$i', 3.0);
    }
    for (var i = 1; i <= 5; i++) {
      s
        ..main('RG$i', (2600 + 150.0 * i, 300))
        ..straight(
            ServiceType.returnAir, 'RG$i', i == 1 ? 'AHU1' : 'RG${i - 1}', 3.0);
    }
    s
      ..low('EF1', (3705, 155))
      ..main('EG1', (3705, 305))
      ..main('EG2', (3855, 305))
      ..straight(ServiceType.exhaust, 'EF1', 'EG1', 3.0)
      ..straight(ServiceType.exhaust, 'EG1', 'EG2', 3.0);
  }
  if (f >= 27) {
    // The hot riser HW, placed by the leg solve from both lavatories.
    final m = squareMeet(
        s.at('LAVa$f'), _px(4.5), _tHotA, s.at('LAVb$f'), _px(5.5), _tHotB);
    s
      ..main('HW$f', m.at)
      ..runs
          .add(SqRun(_hw, 'HW$f', 'LAVa$f', _px(4.5), m.viaA.reversed.toList()))
      ..runs.add(
          SqRun(_hw, 'HW$f', 'LAVb$f', _px(5.5), m.viaB.reversed.toList()));
  }
  if (f == top) {
    s
      ..low('RT', kTowerRt)
      ..main('A', kTowerA)
      ..low('BS', kTowerBs)
      ..straight(_cw, 'U$top', 'RT', 2.0)
      ..straight(_cw, 'RT', 'A', 2.0)
      ..straight(_cw, 'A', 'BS', 1.0)
      ..straight(_cw, 'BS', 'BR$top', 1.0)
      ..straight(_cw, 'A', 'GR$top', 1.0)
      ..meet('WH', _cw, 'BR$top', 2.0, _tWhCold, _hw, 'HW$top', 2.0, _tWhHot,
          ceiling: true)
      ..main('VTR', d);
    const rd = {
      'RDa': (900.0, 300.0),
      'RDb': (1100.0, 300.0),
      'RDc': (1000.0, 200.0),
      'RDd': (1000.0, 400.0),
    };
    for (final e in rd.entries) {
      s
        ..low(e.key, e.value)
        ..straight(_rw, e.key, 'RW$top', 2.0);
    }
    for (var i = 1; i <= 6; i++) {
      s
        ..main('SP$i', (sAt.$1 + 150.0 * i, sAt.$2))
        ..straight(_sp, i == 1 ? 'S$top' : 'SP${i - 1}', 'SP$i', 3.0);
    }
  }
  return s.build();
}

/// The tower: all thirty sheets `s_L1`..`s_L30`.
List<SqSheet> towerSquareSheets(
        {List<int> prvFloors = const [], int? fireBreakFloor = 14}) =>
    [
      for (var f = 0; f < 30; f++)
        towerSquareSheet(f,
            prvFloors: prvFloors, fireBreakFloor: fireBreakFloor),
    ];
