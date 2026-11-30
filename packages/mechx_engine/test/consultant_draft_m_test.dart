// Consultant-draft round M (2026-11-28), stage M-1 — the per-SYSTEM riser
// schematics (M-201 .. M-205) are the ONE riser builder fed a system
// sub-network: never a second drawing path. This suite pins
//  * the five systems partition the services, on fixed slots,
//  * the sub-network filter (order kept, input untouched, same instance
//    when nothing is removed, pipe-less AC units on hvac only),
//  * the per-system lane table (defaults byte-identical),
//  * on every reference building: the pipe tags, riser ids and equipment
//    tags the system sheets print are exactly the combined sheet's, and no
//    sheet prints a foreign service code.
import 'dart:math' as math;

import 'package:mechx_engine/network/network.dart';
import 'package:mechx_engine/report/drawing_chrome.dart'
    show riserSystemTitle;
import 'package:mechx_engine/report/drawing_strings.dart';
import 'package:mechx_engine/report/mechanical_sld_drawing.dart';
import 'package:mechx_engine/report/plan_symbols.dart' show equipmentNodeTags;
import 'package:mechx_engine/report/riser_tags.dart';
import 'package:mechx_engine/report/sld_export.dart';
import 'package:mechx_engine/report/sld_sheet.dart';
import 'package:mechx_engine/sizing/network_sizing.dart';
import 'package:mechx_engine/units.dart' show Length;
import 'package:test/test.dart';

import 'reference/apartment.dart' as apt;
import 'reference/house.dart' as house;
import 'reference/office.dart' as office;
import 'reference/reference_building.dart';
import 'reference/shophouse.dart' as shop;
import 'reference/tower.dart' as tower;

NetNode _n(String id, double x, int floor,
        {NodeRole role = NodeRole.main, NodeComponent? component}) =>
    NetNode(
        id: id,
        sheetId: 's1',
        x: x,
        y: 0,
        floorIndex: floor,
        role: role,
        component: component);

NetEdge _e(String id, String from, String to, ServiceType service,
        {EdgeKind kind = EdgeKind.run}) =>
    NetEdge(id: id, fromId: from, toId: to, service: service, kind: kind);

List<String> _texts(SldSheet s) => [
      for (final p in s.prims)
        if (p is SldLabel) p.text,
    ];

/// The head of a printed tag: the text before its ` - x.x m` length (a keyed
/// tag prints head and length in separate key-table cells).
String _head(String t) {
  final i = t.indexOf(' - ');
  return i < 0 ? t : t.substring(0, i);
}

final _pipeTagRe = RegExp(r'^\d+-([A-Z]+)-[A-Za-z0-9]+(-[A-Z]+)?$');
final _ductTagRe = RegExp(r'^(Ø\d+|\d+x\d+)$');
final _riserIdRe = RegExp(r'^([A-Z]+)-R\d+$');
final _nodeTagRe = RegExp(r'^([A-Z]+-\d+)( |$)');

/// The pipe / duct tags a sheet prints (directly or in its key table).
Set<String> _pipeTags(SldSheet s) => {
      for (final t in _texts(s).map(_head))
        if (_pipeTagRe.hasMatch(t) || _ductTagRe.hasMatch(t)) t,
    };

Set<String> _riserIds(SldSheet s) => {
      for (final t in _texts(s))
        if (_riserIdRe.hasMatch(t)) t,
    };

Set<String> _nodeTags(SldSheet s) => {
      for (final t in _texts(s))
        if (_nodeTagRe.hasMatch(t)) _nodeTagRe.firstMatch(t)!.group(1)!,
    };

class _Fx {
  _Fx(this.name, this.b)
      : sizing = autoSizeNetwork(b.network, const SizingContext(),
            leafDemand: const {},
            calibrationBySheet: b.calibrations,
            building: b.building),
        lengths = {
          for (final e in b.network.edges)
            e.id: edgeLength(e, b.network,
                calibrationBySheet: b.calibrations, building: b.building),
        };
  final String name;
  final ReferenceBuilding b;
  final Map<String, EdgeSizing> sizing;
  final Map<String, Length> lengths;

  SldSheet riser({Set<ServiceType>? services, Network? network}) =>
      buildMechanicalRiserSld(
        network: network ?? b.network,
        sizing: sizing,
        building: b.building,
        edgeLengths: lengths,
        detailCallouts: true,
        nodeTags: equipmentNodeTags(b.network),
        services: services,
      );
}

void main() {
  group('systems', () {
    test('riserSystemOf is total and the systems partition the services', () {
      for (final s in ServiceType.values) {
        expect(riserSystemOf(s).services, contains(s));
      }
      final all = [for (final r in RiserSystem.values) ...r.services];
      expect(all.length, ServiceType.values.length);
      expect(all.toSet(), ServiceType.values.toSet());
      expect([for (final r in RiserSystem.values) r.slot], [1, 2, 3, 4, 5]);
      expect([for (final r in RiserSystem.values) r.fileCode],
          ['CW', 'DWV', 'RW', 'FP', 'HVAC']);
    });

    test('riserSystemOfServices matches an exact set only', () {
      for (final r in RiserSystem.values) {
        expect(riserSystemOfServices({...r.services}), r);
      }
      expect(riserSystemOfServices({ServiceType.coldWater}), isNull);
      expect(
          riserSystemOfServices(
              {ServiceType.coldWater, ServiceType.hotWater, ServiceType.vent}),
          isNull);
      expect(riserSystemOfServices(ServiceType.values.toSet()), isNull);
    });

    test('the DXF layer set: fire layers for the fire system only', () {
      expect(SldDxfLayers.forRiserSystem(RiserSystem.fire), SldDxfLayers.fire);
      for (final r in RiserSystem.values.where((r) => r != RiserSystem.fire)) {
        expect(SldDxfLayers.forRiserSystem(r), SldDxfLayers.mechanical);
      }
      expect(SldDxfLayers.forRiserSystem(null), SldDxfLayers.mechanical);
    });

    test('titles come from the drawing string table in all three languages',
        () {
      final keys = {
        (RiserSystem.cleanWater, false): DwgText.titleRiserCleanWater,
        (RiserSystem.cleanWater, true): DwgText.titleRiserCleanHotWater,
        (RiserSystem.wasteVent, false): DwgText.titleRiserWasteVent,
        (RiserSystem.rainwater, false): DwgText.titleRiserRainwater,
        (RiserSystem.fire, false): DwgText.titleRiserFire,
        (RiserSystem.hvac, false): DwgText.titleRiserHvac,
      };
      for (final lang in DrawingLanguage.values) {
        for (final en in keys.entries) {
          expect(
              riserSystemTitle(en.key.$1,
                  hasHotWater: en.key.$2, language: lang),
              DrawingStrings(lang).header(en.value));
        }
      }
      expect(riserSystemTitle(RiserSystem.wasteVent, hasHotWater: false),
          'DIAGRAM SISTEM AIR KOTOR, AIR BEKAS & VEN / '
          'SOIL, WASTE & VENT SCHEMATIC');
      expect(
          riserSystemTitle(RiserSystem.cleanWater,
              hasHotWater: true, language: DrawingLanguage.english),
          'CLEAN & HOT WATER SCHEMATIC');
      expect(
          riserSystemTitle(RiserSystem.hvac,
              hasHotWater: false, language: DrawingLanguage.indonesian),
          'DIAGRAM SISTEM TATA UDARA');
      expect(kDrawingText[DwgText.titleRiserOverview],
          ('DIAGRAM RISER MEKANIKAL - IKHTISAR', 'MECHANICAL RISER - OVERVIEW'));
    });
  });

  group('riserSystemNetwork', () {
    final net = Network(nodes: [
      _n('a', 100, 0),
      _n('ac', 300, 1, component: NodeComponent.acCassette),
      _n('b', 100, 1),
      _n('c', 200, 0),
      _n('orphan', 400, 0),
      _n('d', 200, 1),
      _n('acDucted', 500, 1, component: NodeComponent.acSplitWall),
    ], edges: [
      _e('d1', 'c', 'd', ServiceType.drainage, kind: EdgeKind.riser),
      _e('w1', 'a', 'b', ServiceType.coldWater, kind: EdgeKind.riser),
      _e('w2', 'b', 'd', ServiceType.hotWater),
      // A split-wall unit some pipe touches is not a pipe-less unit.
      _e('w3', 'b', 'acDucted', ServiceType.coldWater),
    ]);

    test('keeps the order, never touches the input, AC units on hvac only',
        () {
      final nodes0 = [...net.nodes], edges0 = [...net.edges];
      final cw = riserSystemNetwork(net, RiserSystem.cleanWater.services);
      expect([for (final e in cw.edges) e.id], ['w1', 'w2', 'w3']);
      expect([for (final n in cw.nodes) n.id], ['a', 'b', 'd', 'acDucted']);
      final dwv = riserSystemNetwork(net, RiserSystem.wasteVent.services);
      expect([for (final e in dwv.edges) e.id], ['d1']);
      expect([for (final n in dwv.nodes) n.id], ['c', 'd']);
      final hvac = riserSystemNetwork(net, RiserSystem.hvac.services);
      expect(hvac.edges, isEmpty);
      // The pipe-less cassette only: the unit on the cold-water pipe and
      // the bare orphan are not on the HVAC sheet.
      expect([for (final n in hvac.nodes) n.id], ['ac']);
      expect(riserSystemNetwork(net, RiserSystem.fire.services).nodes, isEmpty);
      expect(net.nodes, nodes0);
      expect(net.edges, edges0);
      expect(identical(cw.nodes, net.nodes), isFalse);
    });

    test('returns the same instance when nothing is removed', () {
      final cw = riserSystemNetwork(net, RiserSystem.cleanWater.services);
      expect(
          identical(
              riserSystemNetwork(cw, RiserSystem.cleanWater.services), cw),
          isTrue);
      final hvac = riserSystemNetwork(net, RiserSystem.hvac.services);
      expect(
          identical(riserSystemNetwork(hvac, RiserSystem.hvac.services), hvac),
          isTrue);
    });

    test('riserSystemsPresent: slot order; hvac for pipe-less AC units', () {
      expect(riserSystemsPresent(net), [
        RiserSystem.cleanWater,
        RiserSystem.wasteVent,
        RiserSystem.hvac,
      ]);
      expect(riserSystemsPresent(const Network()), isEmpty);
      // The shophouse: two cassettes, no air edge.
      final b = shop.buildShophouse();
      expect(
          b.network.edges.any((e) => RiserSystem.hvac.services
              .contains(e.service)),
          isFalse);
      expect(riserSystemsPresent(b.network), contains(RiserSystem.hvac));
      // The house draws no AC unit and no duct.
      expect(riserSystemsPresent(house.buildHouse().network),
          isNot(contains(RiserSystem.hvac)));
    });
  });

  group('lanes', () {
    test('the per-system table', () {
      double l(RiserSystem r, ServiceType s) => riserSystemLane(r, s);
      expect(l(RiserSystem.cleanWater, ServiceType.coldWater), 0);
      expect(l(RiserSystem.cleanWater, ServiceType.hotWater), -1);
      expect(l(RiserSystem.wasteVent, ServiceType.drainage), 0);
      expect(l(RiserSystem.wasteVent, ServiceType.vent), -1);
      expect(l(RiserSystem.rainwater, ServiceType.rainwater), 0);
      expect(l(RiserSystem.fire, ServiceType.fireSprinkler), -0.7);
      expect(l(RiserSystem.fire, ServiceType.fireHydrant), 0.7);
      expect(l(RiserSystem.hvac, ServiceType.duct), -1);
      expect(l(RiserSystem.hvac, ServiceType.returnAir), 1);
      expect(l(RiserSystem.hvac, ServiceType.exhaust), 2);
      expect(kRiserSystemAcLane, -2);
      // Today's clean-water lanes.
      expect(l(RiserSystem.cleanWater, ServiceType.coldWater),
          riserServiceLane(ServiceType.coldWater));
      expect(l(RiserSystem.cleanWater, ServiceType.hotWater),
          riserServiceLane(ServiceType.hotWater));
    });

    test('default arguments are the combined lanes', () {
      for (final b in [shop.buildShophouse(), office.buildOffice()]) {
        final net = b.network;
        expect(riserServiceLanes(net, laneOf: null, acLane: null),
            riserServiceLanes(net));
        expect(riserEdgeLaneOffsets(net, laneOf: null, acLane: null),
            riserEdgeLaneOffsets(net));
        expect(riserLaneMaxOf(net, laneOf: null, acLane: null),
            riserLaneMaxOf(net));
        // Passing the combined table explicitly changes nothing on a
        // network of two or more services.
        expect(
            riserServiceLanes(net,
                laneOf: riserServiceLane, acLane: kRiserSelfContainedAcLane),
            riserServiceLanes(net));
      }
    });

    test('one air service + an AC unit: the unit is off the centre', () {
      final net = Network(nodes: [
        _n('f', 100, 0),
        _n('t', 200, 0, role: NodeRole.fixture),
        _n('ac', 150, 0, component: NodeComponent.acCassette),
      ], edges: [
        _e('d', 'f', 't', ServiceType.duct),
      ]);
      // The combined table gives up below two services (the T6 gap).
      expect(riserServiceLanes(net), isEmpty);
      double lane(ServiceType s) => riserSystemLane(RiserSystem.hvac, s);
      final lanes =
          riserServiceLanes(net, laneOf: lane, acLane: kRiserSystemAcLane);
      expect(lanes, {'ac': -2.0});
      expect(riserLaneMaxOf(net, laneOf: lane, acLane: kRiserSystemAcLane), 2);
    });

    test('AC units only: laned, and the sheet builds with no edge', () {
      final net = Network(nodes: [
        _n('ac1', 100, 0, component: NodeComponent.acCassette),
        _n('ac2', 200, 1, component: NodeComponent.acSplitWall),
      ]);
      double lane(ServiceType s) => riserSystemLane(RiserSystem.hvac, s);
      expect(riserServiceLanes(net, laneOf: lane, acLane: kRiserSystemAcLane),
          {'ac1': -2.0, 'ac2': -2.0});
      final s = buildMechanicalRiserSld(
          network: net, services: RiserSystem.hvac.services);
      expect(s.prims, isNotEmpty);
      expect(s.glyphClashCount, 0);
      expect(s.riserJogCount, 0);
    });
  });

  group('callout gating', () {
    // A PRV on a hydrant pipe, a water meter on the cold-water pipe.
    final net = Network(nodes: [
      _n('p', 100, 0, role: NodeRole.plant, component: NodeComponent.pump),
      _n('v', 160, 0, component: NodeComponent.prv),
      _n('h', 220, 0, role: NodeRole.fixture),
      _n('wm', 100, 1, component: NodeComponent.waterMeter),
      _n('k', 220, 1, role: NodeRole.fixture),
      _n('rd', 300, 1, component: NodeComponent.roofDrain),
      _n('g', 300, 0),
    ], edges: [
      _e('f1', 'p', 'v', ServiceType.fireHydrant),
      _e('f2', 'v', 'h', ServiceType.fireHydrant),
      _e('c1', 'wm', 'k', ServiceType.coldWater),
      _e('r1', 'rd', 'g', ServiceType.rainwater, kind: EdgeKind.riser),
    ]);
    SldSheet sheet(Set<ServiceType>? services) => buildMechanicalRiserSld(
        language: DrawingLanguage.english,
        network: net,
        detailCallouts: true,
        services: services);

    test('a PRV on a fire pipe gives no DETAIL PRV SET on the fire sheet', () {
      expect(_texts(sheet(null)), contains('DETAIL PRV SET'));
      final fire = _texts(sheet(RiserSystem.fire.services));
      expect(fire, isNot(contains('DETAIL PRV SET')));
      expect(fire, isNot(contains('DETAIL WATER METER')));
      final cw = _texts(sheet(RiserSystem.cleanWater.services));
      expect(cw, contains('DETAIL WATER METER'));
      // The PRV is not on a clean-water pipe: no PRV detail there either.
      expect(cw, isNot(contains('DETAIL PRV SET')));
    });

    test('the rainwater sheet has no disposal terminus', () {
      final rw = sheet(RiserSystem.rainwater.services);
      expect(_texts(rw), isNot(contains('KE SALURAN PEMBUANGAN')));
      expect(_texts(rw).any((t) => t.contains('RW')), isTrue);
    });
  });

  // ── The reference buildings ────────────────────────────────────────────────
  final fixtures = <_Fx>[
    _Fx('house', house.buildHouse()),
    _Fx('shophouse', shop.buildShophouse()),
    _Fx('office', office.buildOffice()),
    _Fx('apartment', apt.buildApartment()),
    _Fx('tower', tower.buildTower()),
  ];

  for (final fx in fixtures) {
    group('reference ${fx.name}', () {
      late final SldSheet combined = fx.riser();
      late final Map<RiserSystem, SldSheet> sheets = {
        for (final r in riserSystemsPresent(fx.b.network))
          r: fx.riser(services: r.services),
      };

      test('the system sheets print exactly the combined pipe tags', () {
        final union = {for (final s in sheets.values) ..._pipeTags(s)};
        expect(union, _pipeTags(combined));
        expect(_pipeTags(combined), isNotEmpty);
      });

      test('the system sheets print exactly the combined riser ids', () {
        final union = {for (final s in sheets.values) ..._riserIds(s)};
        expect(union, _riserIds(combined));
      });

      test('every combined equipment tag is on a system sheet', () {
        final union = {for (final s in sheets.values) ..._nodeTags(s)};
        expect(union.containsAll(_nodeTags(combined)), isTrue,
            reason: '${_nodeTags(combined).difference(union)}');
      });

      test('riser tags and function suffixes equal the full network\'s', () {
        final full = riserTags(fx.b.network, null);
        for (final r in riserSystemsPresent(fx.b.network)) {
          final sub = riserSystemNetwork(fx.b.network, r.services);
          expect(riserTags(sub, null), {
            for (final e in fx.b.network.edges)
              if (r.services.contains(e.service) && full.containsKey(e.id))
                e.id: full[e.id],
          });
          for (final e in sub.edges) {
            expect(riserFunctionFor(sub, e, downfeed: true),
                riserFunctionFor(fx.b.network, e, downfeed: true),
                reason: e.id);
            expect(riserFunctionFor(sub, e, downfeed: false),
                riserFunctionFor(fx.b.network, e, downfeed: false),
                reason: e.id);
          }
        }
      });

      test('no system sheet prints a foreign service code', () {
        for (final en in sheets.entries) {
          final codes = {for (final s in en.key.services) riserServiceCode(s)};
          for (final t in _texts(en.value).map(_head)) {
            final m = _pipeTagRe.firstMatch(t) ?? _riserIdRe.firstMatch(t);
            if (m == null) continue;
            expect(codes, contains(m.group(1)),
                reason: '${en.key.name} prints "$t"');
          }
        }
      });

      test('the rainwater sheet invents no terminus', () {
        final rw = sheets[RiserSystem.rainwater];
        if (rw == null) return;
        expect(_texts(rw), isNot(contains('KE SALURAN PEMBUANGAN')));
      });

      test('every service set at once is the combined sheet', () {
        // The services path alone (no system ⇒ the combined lanes, nothing
        // filtered) moves nothing.
        final all = fx.riser(services: ServiceType.values.toSet());
        expect(all.prims.length, combined.prims.length);
        expect(_texts(all), _texts(combined));
        expect(all.overlapCount, combined.overlapCount);
        expect(all.keyCount, combined.keyCount);
        expect(all.riserJogCount, combined.riserJogCount);
        expect(all.glyphClashCount, combined.glyphClashCount);
      });
    });
  }

  test('an edge shuffle moves no printed tag or id (shophouse)', () {
    final fx = fixtures[1];
    final rnd = math.Random(20261128);
    final shuffled = Network(
        nodes: fx.b.network.nodes,
        edges: [...fx.b.network.edges]..shuffle(rnd));
    for (final r in riserSystemsPresent(fx.b.network)) {
      final a = fx.riser(services: r.services);
      final b = fx.riser(services: r.services, network: shuffled);
      expect(_pipeTags(b), _pipeTags(a), reason: r.name);
      expect(_riserIds(b), _riserIds(a), reason: r.name);
      expect(_nodeTags(b), _nodeTags(a), reason: r.name);
    }
    expect(riserSystemsPresent(shuffled), riserSystemsPresent(fx.b.network));
  });

  test('a sheet with no supply note writes no empty DXF TEXT', () {
    final fx = fixtures[0];
    final sheet = fx.riser(services: RiserSystem.wasteVent.services);
    expect(sheet.supplyNote, isEmpty);
    final dxf = sldSheetToDxf(sheet: sheet, projectName: 'P', diagramTitle: 'T');
    // Group code / value pairs: a group-1 value (a TEXT string) is never
    // empty.
    final lines = dxf.split('\n').map((l) => l.trim()).toList();
    final values = <String>[];
    for (var i = 0; i + 1 < lines.length; i += 2) {
      if (lines[i] == '1') values.add(lines[i + 1]);
    }
    expect(values, isNotEmpty);
    expect(values.where((v) => v.isEmpty), isEmpty);
  });
}
