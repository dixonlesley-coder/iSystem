// Consultant-draft round K (2026-11-28) — setting-out inputs of the issued
// plans: the structural grid as the exporters read it.
//
// The exporters keep their input type ([ReferenceGrid], axes in sheet px);
// this file is the one adapter from the canonical grid model
// (`geometry/structural_grid.dart` [NormalizedGrid]) to it, so a printed grid
// is always a normalised one.
// Pure Dart, no Flutter.
library;

import '../geometry/structural_grid.dart';
import 'plan_symbols.dart';

/// The exporters' grid for a canonical [g]: columns and rows in position
/// order, each axis carrying its stored label.
ReferenceGrid referenceGridOf(NormalizedGrid g) => ReferenceGrid(
      columns: [for (final l in g.columns) GridAxis(l.label, l.position)],
      rows: [for (final l in g.rows) GridAxis(l.label, l.position)],
    );

/// A room's floor area as it is WRITTEN — on the issued plan under the room
/// name and in the Rooms inspector — one decimal, plain `m2` (no superscript:
/// the DXF R12 dialect and the plan font carry ASCII only).
String roomAreaLabel(double m2) => '${m2.toStringAsFixed(1)} m2';
