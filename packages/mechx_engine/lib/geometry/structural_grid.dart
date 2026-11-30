// Consultant-draft round K (2026-11-28) — the STRUCTURAL GRID model.
//
// A gridline is a first-class object: one labelled axis of one sheet, either
// a COLUMN line (vertical, constant sheet-x) or a ROW line (horizontal,
// constant sheet-y), in sheet pixels — the space the drawn nodes live in.
// Axis-aligned to the sheet in this version (no skewed or radial grids).
//
// This file holds everything that decides WHAT a sheet's grid is, so every
// surface (the store intents, the load path, the print adapter) goes through
// one rule set:
//
//   * the label rules ([isValidGridLabel], [compareGridLabels],
//     [gridLabelSuccessor], [nextGridLabel]);
//   * the range rule ([gridPositionAllowed]);
//   * the ONE normaliser ([normalizedGrid]) — a sheet can never hold or print
//     two axes at one position, two axes with one label, an invalid label or
//     an axis outside the allowed range;
//   * the transfer math for copying a grid to another sheet ([transferGrid]).
//
// Nothing here reads an id or a list position to break a tie: shuffling the
// lines or renaming their ids gives the same grid.
// Pure Dart, no Flutter, no report imports.
library;

/// Which way a gridline runs.
enum GridFamily {
  /// A vertical line at a constant sheet-x (lettered A, B, C left to right).
  column,

  /// A horizontal line at a constant sheet-y (numbered 1, 2, 3 top to bottom).
  row,
}

/// One labelled gridline of one sheet.
class GridLine {
  final String id;
  final String sheetId;
  final GridFamily family;

  /// Sheet pixels: x for a [GridFamily.column], y for a [GridFamily.row].
  final double position;

  /// 1..[kGridLabelMaxLength] letters / digits, upper-case.
  final String label;

  const GridLine({
    required this.id,
    required this.sheetId,
    required this.family,
    required this.position,
    required this.label,
  });

  GridLine copyWith({
    String? id,
    String? sheetId,
    GridFamily? family,
    double? position,
    String? label,
  }) =>
      GridLine(
        id: id ?? this.id,
        sheetId: sheetId ?? this.sheetId,
        family: family ?? this.family,
        position: position ?? this.position,
        label: label ?? this.label,
      );
}

/// The longest label a grid bubble carries.
const int kGridLabelMaxLength = 3;

/// Two same-family lines closer than this (sheet px) are ONE line.
const double kGridMinSeparationPx = 1.0;

/// An axis may lie up to this fraction of the sheet dimension outside the
/// sheet (a real grid's outer axis often sits just beyond the imported frame;
/// anything further is a mistyped offset that would shrink the printed plan).
const double kGridOutsideSheetFraction = 0.10;

bool _isDigit(int c) => c >= 0x30 && c <= 0x39;
bool _isUpper(int c) => c >= 0x41 && c <= 0x5A;
bool _isLower(int c) => c >= 0x61 && c <= 0x7A;

/// True when [s], trimmed, is 1..[kGridLabelMaxLength] characters of
/// `[A-Za-z0-9]`. No punctuation (no `A'`), no spaces inside.
bool isValidGridLabel(String s) {
  final t = s.trim();
  if (t.isEmpty || t.length > kGridLabelMaxLength) return false;
  for (final c in t.codeUnits) {
    if (!_isDigit(c) && !_isUpper(c) && !_isLower(c)) return false;
  }
  return true;
}

/// The stored form of a label: trimmed and upper-case, or null when it is not
/// a valid label ([isValidGridLabel]).
String? canonicalGridLabel(String s) =>
    isValidGridLabel(s) ? s.trim().toUpperCase() : null;

bool _allDigits(String s) =>
    s.isNotEmpty && s.codeUnits.every(_isDigit);
bool _allUpper(String s) => s.isNotEmpty && s.codeUnits.every(_isUpper);

/// A total order on labels: every all-digit label before every other; two
/// all-digit labels by NUMBER (`2` before `10`), then the shorter first, then
/// code-unit order (`1` before `01`); two other labels the shorter first,
/// then code-unit order (`Z` before `AA`). Only identical strings compare
/// equal, and the order is transitive (round K fix: number order between
/// digits and length order across kinds made `010` < `11` < `ZZ` < `010`).
int compareGridLabels(String a, String b) {
  final da = _allDigits(a), db = _allDigits(b);
  if (da != db) return da ? -1 : 1;
  if (da) {
    final n = int.parse(a).compareTo(int.parse(b));
    if (n != 0) return n;
  }
  final l = a.length.compareTo(b.length);
  if (l != 0) return l;
  return a.compareTo(b);
}

/// The first label of a family: columns `A`, rows `1`.
String firstGridLabel(GridFamily f) => f == GridFamily.column ? 'A' : '1';

/// `7` -> `8`, `9` -> `10` (a zero-padded number keeps its width: `07` ->
/// `08`); `A` -> `B`, `Z` -> `AA`, `AZ` -> `BA`; `A1` -> `A2` (letters then
/// digits: the digits advance). NULL when the result would be longer than
/// [kGridLabelMaxLength] (`999`, `ZZZ`, `A99`) or [label] is not one of those
/// three shapes (`1A`).
String? gridLabelSuccessor(String label) {
  final s = canonicalGridLabel(label);
  if (s == null) return null;
  String bumpDigits(String d) {
    final next = (int.parse(d) + 1).toString();
    return next.length >= d.length ? next : next.padLeft(d.length, '0');
  }

  final String out;
  if (_allDigits(s)) {
    out = bumpDigits(s);
  } else if (_allUpper(s)) {
    // Bijective base 26: A..Z, AA..ZZ, AAA..ZZZ.
    final cu = s.codeUnits.toList();
    var i = cu.length - 1;
    while (i >= 0 && cu[i] == 0x5A) {
      cu[i] = 0x41;
      i--;
    }
    if (i >= 0) {
      cu[i] += 1;
      out = String.fromCharCodes(cu);
    } else {
      out = 'A${String.fromCharCodes(cu)}';
    }
  } else {
    var split = 0;
    while (split < s.length && _isUpper(s.codeUnitAt(split))) {
      split++;
    }
    final head = s.substring(0, split);
    final tail = s.substring(split);
    if (head.isEmpty || !_allDigits(tail)) return null;
    out = '$head${bumpDigits(tail)}';
  }
  return out.length > kGridLabelMaxLength ? null : out;
}

/// The family's canonical label sequence, in order: columns `A`..`Z`,
/// `AA`..`ZZ`, `AAA`..`ZZZ`; rows `1`..`999`.
Iterable<String> canonicalGridLabels(GridFamily f) sync* {
  String? s = firstGridLabel(f);
  while (s != null) {
    yield s;
    s = gridLabelSuccessor(s);
  }
}

/// The label a NEW line of family [f] takes beside [existing] labels.
///
/// Empty ⇒ [firstGridLabel]. Otherwise the successor of the maximum label
/// under [compareGridLabels], stepped on while it is already used. When that
/// overflows ([gridLabelSuccessor] null), the SMALLEST unused label of the
/// family's canonical sequence. Null only when that sequence is exhausted.
/// Never returns an invalid or a used label.
String? nextGridLabel(Iterable<String> existing, GridFamily f) {
  final used = <String>{
    for (final e in existing)
      if (canonicalGridLabel(e) != null) canonicalGridLabel(e)!,
  };
  if (used.isEmpty) return firstGridLabel(f);
  var max = used.first;
  for (final u in used) {
    if (compareGridLabels(u, max) > 0) max = u;
  }
  var next = gridLabelSuccessor(max);
  while (next != null && used.contains(next)) {
    next = gridLabelSuccessor(next);
  }
  if (next != null) return next;
  for (final c in canonicalGridLabels(f)) {
    if (!used.contains(c)) return c;
  }
  return null;
}

/// True when an axis may sit at [position] on a sheet [sheetExtent] px across
/// (its width for a column, its height for a row): finite and within
/// `[-f * extent, (1 + f) * extent]`, f = [kGridOutsideSheetFraction]. An
/// unknown extent (null / not positive) allows any finite position.
bool gridPositionAllowed(double position, double? sheetExtent) {
  if (!position.isFinite) return false;
  if (sheetExtent == null || !sheetExtent.isFinite || sheetExtent <= 0) {
    return true;
  }
  final f = kGridOutsideSheetFraction * sheetExtent;
  return position >= -f && position <= sheetExtent + f;
}

/// A real offset of [offsetMm] millimetres in sheet px, or null when the
/// sheet is uncalibrated ([metersPerPixel] null / not positive) or the offset
/// is not finite — an offset without a scale would be fabricated.
double? gridOffsetPx(double offsetMm, double? metersPerPixel) {
  if (metersPerPixel == null ||
      !metersPerPixel.isFinite ||
      metersPerPixel <= 0 ||
      !offsetMm.isFinite) {
    return null;
  }
  return offsetMm / 1000 / metersPerPixel;
}

/// One sheet's canonical grid: [columns] and [rows] sorted by position, with
/// strictly separated positions and distinct labels per family. The `dropped*`
/// counts say what the normaliser removed (diagnostics; a store intent
/// commits only when all three are zero).
class NormalizedGrid {
  final List<GridLine> columns;
  final List<GridLine> rows;

  /// Lines within [kGridMinSeparationPx] of a kept line of their family.
  final int droppedCoincident;

  /// Lines with an invalid label, or a label a kept line already carries.
  final int droppedLabel;

  /// Lines at a position [gridPositionAllowed] refuses.
  final int droppedOutOfRange;

  const NormalizedGrid({
    this.columns = const [],
    this.rows = const [],
    this.droppedCoincident = 0,
    this.droppedLabel = 0,
    this.droppedOutOfRange = 0,
  });

  bool get isEmpty => columns.isEmpty && rows.isEmpty;
  int get dropped => droppedCoincident + droppedLabel + droppedOutOfRange;
  List<GridLine> get lines => [...columns, ...rows];
}

/// THE grid of [sheetId] out of [lines] (lines of other sheets are ignored).
///
/// Per family:
///  1. drop a line whose label is invalid or whose position is not allowed
///     ([gridPositionAllowed] against [sheetWidthPx] for columns,
///     [sheetHeightPx] for rows);
///  2. sort by (position, label under [compareGridLabels]);
///  3. of lines within [kGridMinSeparationPx] of the previously kept line,
///     keep the first;
///  4. of lines sharing a label, keep the first in that order.
///
/// Kept labels are in their stored form (trimmed, upper-case). No step reads
/// an id or the input order, so the result is the same for any shuffle or
/// renaming of [lines] (two lines equal in family, position and label are
/// interchangeable). Idempotent.
NormalizedGrid normalizedGrid(
  Iterable<GridLine> lines,
  String sheetId, {
  double? sheetWidthPx,
  double? sheetHeightPx,
}) {
  var coincident = 0, badLabel = 0, outOfRange = 0;
  List<GridLine> family(GridFamily f, double? extent) {
    final valid = <GridLine>[];
    for (final l in lines) {
      if (l.sheetId != sheetId || l.family != f) continue;
      final label = canonicalGridLabel(l.label);
      if (label == null) {
        badLabel++;
        continue;
      }
      if (!gridPositionAllowed(l.position, extent)) {
        outOfRange++;
        continue;
      }
      valid.add(label == l.label ? l : l.copyWith(label: label));
    }
    valid.sort((a, b) {
      final p = a.position.compareTo(b.position);
      return p != 0 ? p : compareGridLabels(a.label, b.label);
    });
    final separated = <GridLine>[];
    for (final l in valid) {
      if (separated.isNotEmpty &&
          l.position - separated.last.position < kGridMinSeparationPx) {
        coincident++;
        continue;
      }
      separated.add(l);
    }
    final seen = <String>{};
    final out = <GridLine>[];
    for (final l in separated) {
      if (!seen.add(l.label)) {
        badLabel++;
        continue;
      }
      out.add(l);
    }
    return out;
  }

  final columns = family(GridFamily.column, sheetWidthPx);
  final rows = family(GridFamily.row, sheetHeightPx);
  return NormalizedGrid(
    columns: columns,
    rows: rows,
    droppedCoincident: coincident,
    droppedLabel: badLabel,
    droppedOutOfRange: outOfRange,
  );
}

/// A sheet-to-sheet map for grid positions: `target = source * scale +
/// offset`, per axis (columns use the x pair, rows the y pair).
class GridTransfer {
  final double scaleX, offsetX, scaleY, offsetY;
  const GridTransfer({
    this.scaleX = 1,
    this.offsetX = 0,
    this.scaleY = 1,
    this.offsetY = 0,
  });

  /// The same sheet frame: positions carry over unchanged.
  static const GridTransfer identity = GridTransfer();

  bool get isIdentity =>
      scaleX == 1 && offsetX == 0 && scaleY == 1 && offsetY == 0;
}

/// [source] lines mapped through [t] (family and label kept; ids are the
/// caller's to mint). The result is NOT normalised — the target sheet's own
/// range and separation rules apply afterwards ([normalizedGrid]).
List<({GridFamily family, double position, String label})> transferGrid(
  Iterable<GridLine> source,
  GridTransfer t,
) =>
    [
      for (final l in source)
        (
          family: l.family,
          position: l.family == GridFamily.column
              ? l.position * t.scaleX + t.offsetX
              : l.position * t.scaleY + t.offsetY,
          label: l.label,
        ),
    ];
