/// Round O fix (2026-11-28) — the pipe-key table stands BESIDE an
/// architectural background when a clear spot exists there (it used to take
/// the first clear spot, which could cover the building's outline), and is
/// placed exactly as before when no such spot exists.
library;

import 'package:mechx_engine/report/drawing_chrome.dart' show LabelBox;
import 'package:mechx_engine/report/plan_symbols.dart';
import 'package:test/test.dart';

LabelBox _extent(PlanKeyTable t) {
  var x0 = double.infinity, y0 = double.infinity;
  var x1 = -double.infinity, y1 = -double.infinity;
  for (final r in t.rules) {
    for (final (x, y) in [(r.x1, r.y1), (r.x2, r.y2)]) {
      if (x < x0) x0 = x;
      if (y < y0) y0 = y;
      if (x > x1) x1 = x;
      if (y > y1) y1 = y;
    }
  }
  return (minX: x0, minY: y0, maxX: x1, maxY: y1);
}

bool _overlap(LabelBox a, LabelBox b) =>
    a.minX < b.maxX && b.minX < a.maxX && a.minY < b.maxY && b.minY < a.maxY;

void main() {
  const ts = 9.0;
  const bounds = (minX: 0.0, minY: 0.0, maxX: 1200.0, maxY: 800.0);
  PlanKeyRegistry keys() => PlanKeyRegistry()
    ..keyFor('CW-L3 · DN15 - 4.1 m - CL +3.70')
    ..keyFor('D-L3 · DN100 - 2.0 m - 1:100');

  test('with no background the table takes the first clear spot: top-left',
      () {
    final t = placePlanKeyTable(PlanLabelLayout(), keys(),
        textSize: ts, bounds: bounds)!;
    final e = _extent(t);
    expect(e.minX, closeTo(0, 1e-9));
    expect(e.maxY, lessThanOrEqualTo(800));
    expect(e.maxY, greaterThan(800 - 3 * ts));
  });

  test('a background over the top-left sends the table beside it', () {
    // The building draws x 0..700, y 300..800 (y up): the scan's first
    // spot (top-left) lies on it, the first spot clear of it is to its
    // right, at the top.
    const building = (minX: 0.0, minY: 300.0, maxX: 700.0, maxY: 800.0);
    final t = placePlanKeyTable(PlanLabelLayout(), keys(),
        textSize: ts, bounds: bounds, softAvoid: const [building])!;
    final e = _extent(t);
    expect(_overlap(e, building), isFalse);
    // The table keeps its one-text-height margin from the building.
    expect(e.minX, greaterThanOrEqualTo(700 + ts - 1e-9));
    expect(e.maxY, greaterThan(800 - 3 * ts));
  });

  test('a background over every spot changes nothing', () {
    final plain = placePlanKeyTable(PlanLabelLayout(), keys(),
        textSize: ts, bounds: bounds)!;
    final layout = PlanLabelLayout();
    final covered = placePlanKeyTable(layout, keys(),
        textSize: ts,
        bounds: bounds,
        softAvoid: const [(minX: -50.0, minY: -50.0, maxX: 1300.0, maxY: 900.0)])!;
    expect(_extent(covered), _extent(plain));
    expect(layout.unresolvedCount, 0);
  });
}
