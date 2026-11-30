/// Consultant-draft round O (2026-11-28) — the generated architectural
/// backgrounds through the reference LOADER: `referenceBackgroundTexts`
/// serializes the engine-side generator's part plans
/// (`packages/mechx_engine/test/reference/arch_background.dart`), a load
/// with `background: true` (or the showcase) writes them as
/// content-addressed DXF files registered 1:1 on the sheet frame, and the
/// export gather turns each into a VECTOR underlay (so the plan PDF and its
/// DXF twin carry it together). A default load keeps placeholder sheets —
/// no background, every pin byte-identical.
library;

import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mechx/data/plan_underlay.dart';
import 'package:mechx/store/document_control_store.dart';
import 'package:mechx/store/sheets_store.dart';
import 'package:mechx_engine/geometry/dxf_drawing.dart';
import 'package:mechx_engine/report/drawing_chrome.dart';

import '../packages/mechx_engine/test/reference/arch_inputs.dart';
import 'reference_drawing_loader.dart';

RefDrawingSpec _spec(String key) =>
    kRefDrawingSpecs.firstWhere((s) => s.key == key);

void main() {
  test('the loader and the engine-side inputs describe the same buildings',
      () {
    expect([for (final s in kRefDrawingSpecs) s.key], kReferenceArchKeys);
    for (final s in kRefDrawingSpecs) {
      final size = kReferenceArchSheetPx[s.key]!;
      expect(s.sheetPx.width, size.w, reason: s.key);
      expect(s.sheetPx.height, size.h, reason: s.key);
      expect([
        for (final r in s.rooms) (r.name, r.sheetId, r.ax, r.ay, r.bx, r.by),
      ], [
        for (final r in referenceArchRooms(s.key))
          (r.name, r.sheetId, r.ax, r.ay, r.bx, r.by),
      ], reason: s.key);
    }
  });

  test('referenceBackgroundTexts(office) parses to the generator\'s model',
      () {
    final office = _spec('office');
    final texts = referenceBackgroundTexts(office);
    final set = referenceArchPlans(office);
    expect(texts.keys, set.bySheet.keys);
    // Pure: the same spec gives the same texts.
    expect(referenceBackgroundTexts(office), texts);
    for (final e in texts.entries) {
      final plan = set.bySheet[e.key]!;
      final d = parseDxf(e.value)!;
      expect(d.truncated, isFalse, reason: e.key);
      expect(d.polylines.length + d.circles.length + d.arcs.length,
          plan.entityCount,
          reason: e.key);
      expect(d.circles.length, plan.columns.length, reason: e.key);
      expect(d.arcs.length, plan.doorSwings.length, reason: e.key);
      // World y is up (wy = H - y): the drawing spans the part-plan window
      // on x, to the pixel.
      expect(d.bounds.minX, lessThanOrEqualTo(plan.view.x0), reason: e.key);
      expect(d.bounds.maxX, greaterThanOrEqualTo(plan.view.x1), reason: e.key);
      expect(d.bounds.minY, greaterThanOrEqualTo(0), reason: e.key);
      expect(d.bounds.maxY, lessThanOrEqualTo(office.sheetPx.height),
          reason: e.key);
    }
  });

  testWidgets('the showcase office sheets carry a vector background',
      (tester) async {
    final office = _spec('office');
    final c = ProviderContainer();
    addTearDown(c.dispose);
    await tester.runAsync(() => loadRefDrawingSpec(c, office, showcase: true));
    final sheets = c.read(sheetsControllerProvider).sheets;
    expect(sheets, isNotEmpty);
    for (final s in sheets) {
      expect(s.dxfPath, isNotNull, reason: s.name);
      final u = await tester.runAsync(() => buildPlanUnderlay(s));
      expect(u, isA<VectorPlanUnderlay>(), reason: s.name);
      final v = u! as VectorPlanUnderlay;
      // Registered 1:1 on the sheet frame: world (x, H − y) → sheet (x, y).
      expect(v.worldToSheetScale, 1.0);
      expect(v.sheetWidthPx, office.sheetPx.width);
      expect(v.toSheetPx(0, office.sheetPx.height), (0.0, 0.0));
    }
    expect(c.read(documentControlProvider).ownerName, isNotNull);

    final plain = ProviderContainer();
    addTearDown(plain.dispose);
    await tester.runAsync(() => loadRefDrawingSpec(plain, office));
    for (final s in plain.read(sheetsControllerProvider).sheets) {
      expect(s.dxfPath, isNull);
      expect(s.dxfFrame, isNull);
      expect(s.isPlaceholder, isTrue);
    }
  });

  testWidgets('background: true alone dresses the sheets, not the identity',
      (tester) async {
    final house = _spec('house');
    final c = ProviderContainer();
    addTearDown(c.dispose);
    await tester.runAsync(() => loadRefDrawingSpec(c, house, background: true));
    final texts = referenceBackgroundTexts(house);
    for (final s in c.read(sheetsControllerProvider).sheets) {
      expect(s.dxfPath, isNotNull, reason: s.name);
      expect(File(s.dxfPath!).readAsStringSync(), texts[s.id], reason: s.name);
      expect(s.dxfFrame!.maxX, house.sheetPx.width);
      expect(s.dxfFrame!.maxY, house.sheetPx.height);
    }
    final dc = c.read(documentControlProvider);
    expect(dc.ownerName ?? '', isEmpty);
    expect(dc.revisions, isEmpty);

    // showcase: true, background: false — the identity without a background.
    final bare = ProviderContainer();
    addTearDown(bare.dispose);
    await tester.runAsync(() =>
        loadRefDrawingSpec(bare, house, showcase: true, background: false));
    for (final s in bare.read(sheetsControllerProvider).sheets) {
      expect(s.dxfPath, isNull);
    }
    expect(bare.read(documentControlProvider).ownerName, isNotNull);
  });

  testWidgets('equal backgrounds share one content-addressed file',
      (tester) async {
    final apt = _spec('apartment');
    final texts = referenceBackgroundTexts(apt);
    // Lantai 2 and 3 are one typical floor: one text.
    expect(texts['s_L2'], texts['s_L3']);
    final c = ProviderContainer();
    addTearDown(c.dispose);
    await tester.runAsync(() => loadRefDrawingSpec(c, apt, background: true));
    final paths = {
      for (final s in c.read(sheetsControllerProvider).sheets) s.id: s.dxfPath!,
    };
    expect(paths['s_L2'], paths['s_L3']);
    expect(paths['s_L1'], isNot(paths['s_L2']));
    expect(paths.values.toSet().length, texts.values.toSet().length);
    // The name states the content: 16 hex digits of the SHA-256 and the
    // byte length.
    for (final e in paths.entries) {
      final name = e.value.split(Platform.pathSeparator).last.split('/').last;
      expect(name, referenceBackgroundFileName(texts[e.key]!));
      final m = RegExp(r'^bg-([0-9a-f]{16})-(\d+)\.dxf$').firstMatch(name);
      expect(m, isNotNull, reason: name);
      expect(int.parse(m!.group(2)!), File(e.value).lengthSync());
    }
    // A second load reuses the files (same paths, nothing rewritten: no
    // stray tmp file is left beside them).
    final again = ProviderContainer();
    addTearDown(again.dispose);
    await tester
        .runAsync(() => loadRefDrawingSpec(again, apt, background: true));
    expect({
      for (final s in again.read(sheetsControllerProvider).sheets)
        s.id: s.dxfPath!,
    }, paths);
    final dir = referenceBackgroundDir('apartment');
    expect(
        dir.listSync().where((f) => f.path.endsWith('.tmp')
            && f.path.contains('.$pid.')),
        isEmpty);
  });

  test('a reused background file is touched, so no sweep can take it', () {
    // The housekeeping pass of a parallel test process deletes files
    // untouched for 2 days. A file about to be reused is therefore given a
    // fresh modified time first (whole seconds: Windows reads no finer).
    final dir = Directory(
        '${Directory.systemTemp.path}/mechx_ref_background/zz-touch-$pid');
    addTearDown(() {
      if (dir.existsSync()) dir.deleteSync(recursive: true);
    });
    const text = '0\nSECTION\n2\nENTITIES\n0\nENDSEC\n0\nEOF\n';
    final path = writeReferenceBackground(dir, text);
    final old = DateTime.now().subtract(const Duration(days: 3));
    File(path).setLastModifiedSync(old);
    expect(DateTime.now().difference(File(path).lastModifiedSync()).inHours,
        greaterThan(48));
    expect(writeReferenceBackground(dir, text), path);
    expect(
        DateTime.now().difference(File(path).lastModifiedSync()).inMinutes,
        lessThan(5));
    expect(File(path).readAsStringSync(), text);
  });
}
