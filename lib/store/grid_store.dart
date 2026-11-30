/// Consultant-draft round K — the project's STRUCTURAL GRID (column / row
/// gridlines per sheet): the list, its undo, its `.mechx` JSON and the one
/// grid source the exporters read ([sheetGridProvider]).
///
/// The model, label rules and the normaliser live in the engine
/// (`geometry/structural_grid.dart`). This store holds only CANONICAL state:
/// every intent computes a candidate, runs the engine's [normalizedGrid] for
/// the touched sheet and commits only when the normaliser drops nothing —
/// so a sheet can never hold two axes at one position, two axes with one
/// label, an invalid label or an axis outside the allowed range. The state
/// list is a pure function of the SET of lines (sheet id, then columns before
/// rows, then position): no list order survives a load or an edit.
///
/// Mirrors [ReferenceLineController]: local snapshot stacks, every successful
/// intent records exactly one [UndoDomain.gridLine] on the global timeline
/// BEFORE changing state; a refused or no-op intent records nothing.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mechx_engine/geometry/scale_calibration.dart';
import 'package:mechx_engine/geometry/structural_grid.dart';
import 'package:mechx_engine/report/plan_setting_out.dart';
import 'package:mechx_engine/report/plan_symbols.dart' show ReferenceGrid;

import '../report/reference_grid_builder.dart';
import 'history_store.dart';
import 'models/sheet.dart';
import 'project_store.dart' show gridTransferBetween;
import 'reference_line_store.dart';
import 'sheets_store.dart';

/// Why a grid intent changed nothing.
enum GridRefusal {
  /// The line / sheet the intent names does not exist.
  unknownLine,

  /// A typed offset needs the sheet's scale.
  uncalibrated,

  /// The position is further outside the sheet than the grid allows.
  outOfRange,

  /// Another line of the family is at (within 1 px of) that position.
  tooClose,

  /// Not 1..3 letters / digits.
  invalidLabel,

  /// Another line of the family already carries the label.
  duplicateLabel,

  /// The family's label sequence (A..ZZZ / 1..999) is used up.
  labelsExhausted,
}

/// The outcome of one grid intent. [ok] ⇒ the state changed by exactly one
/// undo step (or, with [unchanged], the request already held and nothing was
/// recorded).
class GridEditResult {
  /// The line the intent created / touched (null when refused).
  final String? id;
  final GridRefusal? refusal;

  /// With [GridRefusal.tooClose] / [GridRefusal.duplicateLabel]: the label of
  /// the line in the way.
  final String? conflictLabel;

  /// True when the request already held (same label, same position).
  final bool unchanged;

  const GridEditResult.ok(this.id, {this.unchanged = false})
      : refusal = null,
        conflictLabel = null;
  const GridEditResult.refused(GridRefusal this.refusal, {this.conflictLabel})
      : id = null,
        unchanged = false;

  bool get ok => refusal == null;
}

/// Why a target sheet took no copy of the grid.
enum GridCopySkip {
  /// Not a live sheet.
  unknownSheet,

  /// No honest map between the two sheets (different sources and not both
  /// calibrated).
  notTransferable,
}

/// What [GridLineController.copyToSheets] did.
typedef GridCopyResult = ({
  /// Target sheets whose grid was replaced.
  int copied,

  /// Of those, the sheets copied by SCALE about the pixel origin (no shared
  /// frame) — their grid may need 'Move grid'.
  int copiedByScale,
  List<({String sheetId, GridCopySkip reason})> skipped,

  /// Lines the target sheets could not take (outside the sheet, or merged
  /// with a neighbour after the transform).
  int droppedLines,
});

Map<String, dynamic> gridLineToJson(GridLine l) => {
      'id': l.id,
      'sheetId': l.sheetId,
      'axis': l.family == GridFamily.column ? 'col' : 'row',
      'pos': l.position,
      'label': l.label,
    };

/// Tolerant decode: null for a non-map, a missing or wrong-typed field, an
/// unknown `axis`, a non-finite `pos` or an invalid label — a malformed entry
/// is dropped rather than throwing.
GridLine? gridLineFromJson(Object? raw) {
  if (raw is! Map) return null;
  final id = raw['id'], sheetId = raw['sheetId'];
  final axis = raw['axis'], pos = raw['pos'], label = raw['label'];
  if (id is! String || sheetId is! String || pos is! num || label is! String) {
    return null;
  }
  final family = switch (axis) {
    'col' => GridFamily.column,
    'row' => GridFamily.row,
    _ => null,
  };
  final canonical = canonicalGridLabel(label);
  if (family == null || !pos.toDouble().isFinite || canonical == null) {
    return null;
  }
  return GridLine(
    id: id,
    sheetId: sheetId,
    family: family,
    position: pos.toDouble(),
    label: canonical,
  );
}

/// The canonical state list for a set of per-sheet canonical grids: sheets by
/// id, columns before rows, each by position.
List<GridLine> _canonicalList(Map<String, List<GridLine>> bySheet) {
  final ids = bySheet.keys.toList()..sort();
  return List.unmodifiable([for (final id in ids) ...bySheet[id]!]);
}

Map<String, List<GridLine>> _bySheet(Iterable<GridLine> lines) {
  final out = <String, List<GridLine>>{};
  for (final l in lines) {
    (out[l.sheetId] ??= []).add(l);
  }
  return out;
}

/// The project's gridlines, canonical (see the library comment).
final gridLinesProvider =
    NotifierProvider<GridLineController, List<GridLine>>(
  GridLineController.new,
);

class GridLineController extends Notifier<List<GridLine>> {
  int _seq = 0;
  final List<List<GridLine>> _undo = [];
  final List<List<GridLine>> _redo = [];

  @override
  List<GridLine> build() => const [];

  bool get canUndo => _undo.isNotEmpty;
  bool get canRedo => _redo.isNotEmpty;

  void _record() {
    _undo.add(state);
    if (_undo.length > 200) _undo.removeAt(0);
    _redo.clear();
    ref.read(historyProvider.notifier).record(UndoDomain.gridLine);
  }

  String _freshId() => 'gl${_seq++}';

  ({double? w, double? h}) _sizeOf(String sheetId) {
    final s = ref.read(sheetsControllerProvider).sheetById(sheetId);
    return (w: s?.sizePx.width, h: s?.sizePx.height);
  }

  NormalizedGrid _normalize(Iterable<GridLine> lines, String sheetId) {
    final size = _sizeOf(sheetId);
    return normalizedGrid(lines, sheetId,
        sheetWidthPx: size.w, sheetHeightPx: size.h);
  }

  /// The sheet's grid as it IS (normalised against the sheet's current size —
  /// a sheet whose source shrank may have lost an outer axis).
  List<GridLine> _sheetLines(String sheetId) =>
      _normalize(state, sheetId).lines;

  /// Commit [candidate] as [sheetId]'s whole grid when the normaliser drops
  /// nothing from it; otherwise report why. [touched] is the line the intent
  /// is about (for the refusal's reason).
  GridRefusal? _tryCommit(
    String sheetId,
    List<GridLine> candidate, {
    GridLine? touched,
  }) {
    final n = _normalize(candidate, sheetId);
    if (n.dropped != 0) {
      if (touched != null && !isValidGridLabel(touched.label)) {
        return GridRefusal.invalidLabel;
      }
      if (n.droppedOutOfRange > 0) return GridRefusal.outOfRange;
      if (n.droppedCoincident > 0) return GridRefusal.tooClose;
      return GridRefusal.duplicateLabel;
    }
    final by = _bySheet(state)..remove(sheetId);
    if (n.lines.isNotEmpty) by[sheetId] = n.lines;
    final next = _canonicalList(by);
    if (_sameLines(next, state)) return null;
    _record();
    state = next;
    return null;
  }

  static bool _sameLines(List<GridLine> a, List<GridLine> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      final x = a[i], y = b[i];
      if (x.id != y.id ||
          x.sheetId != y.sheetId ||
          x.family != y.family ||
          x.position != y.position ||
          x.label != y.label) {
        return false;
      }
    }
    return true;
  }

  /// The label of the [family] line of [lines] nearest [position] (other than
  /// [exceptId]) — what a `tooClose` refusal names.
  static String? _nearestLabel(
    List<GridLine> lines,
    GridFamily family,
    double position, {
    String? exceptId,
  }) {
    GridLine? best;
    for (final l in lines) {
      if (l.family != family || l.id == exceptId) continue;
      if (best == null ||
          (l.position - position).abs() < (best.position - position).abs() ||
          ((l.position - position).abs() ==
                  (best.position - position).abs() &&
              l.position < best.position)) {
        best = l;
      }
    }
    return best?.label;
  }

  GridEditResult _refuse(
    GridRefusal r,
    List<GridLine> lines,
    GridLine touched,
  ) =>
      GridEditResult.refused(
        r,
        conflictLabel: switch (r) {
          GridRefusal.tooClose => _nearestLabel(
              lines, touched.family, touched.position,
              exceptId: touched.id),
          GridRefusal.duplicateLabel => canonicalGridLabel(touched.label),
          _ => null,
        },
      );

  /// Add a line of [family] at [position] (sheet px) on [sheetId]. Without a
  /// [label] it takes the family's next one ([nextGridLabel]).
  GridEditResult add({
    required String sheetId,
    required GridFamily family,
    required double position,
    String? label,
  }) {
    final lines = _sheetLines(sheetId);
    final String? chosen;
    if (label != null) {
      chosen = canonicalGridLabel(label);
      if (chosen == null) {
        return const GridEditResult.refused(GridRefusal.invalidLabel);
      }
    } else {
      chosen = nextGridLabel(
          [for (final l in lines) if (l.family == family) l.label], family);
      if (chosen == null) {
        return const GridEditResult.refused(GridRefusal.labelsExhausted);
      }
    }
    final line = GridLine(
      id: 'gl$_seq', // minted for real only when the intent commits
      sheetId: sheetId,
      family: family,
      position: position,
      label: chosen,
    );
    final refusal = _tryCommit(sheetId, [...lines, line], touched: line);
    if (refusal != null) return _refuse(refusal, lines, line);
    _seq++;
    return GridEditResult.ok(line.id);
  }

  /// Add a line parallel to [fromLineId], [offsetMm] real millimetres from it
  /// (positive = increasing sheet coordinate). Needs the sheet's scale.
  GridEditResult addAtOffset({
    required String fromLineId,
    required double offsetMm,
    required double? metersPerPixel,
  }) {
    final from = _byId(fromLineId);
    if (from == null) {
      return const GridEditResult.refused(GridRefusal.unknownLine);
    }
    final px = gridOffsetPx(offsetMm, metersPerPixel);
    if (px == null) {
      return const GridEditResult.refused(GridRefusal.uncalibrated);
    }
    return add(
      sheetId: from.sheetId,
      family: from.family,
      position: from.position + px,
    );
  }

  GridLine? _byId(String id) {
    for (final l in state) {
      if (l.id == id) return l;
    }
    return null;
  }

  /// Relabel a line.
  GridEditResult rename(String id, String label) {
    final line = _byId(id);
    if (line == null) {
      return const GridEditResult.refused(GridRefusal.unknownLine);
    }
    final canonical = canonicalGridLabel(label);
    if (canonical == null) {
      return const GridEditResult.refused(GridRefusal.invalidLabel);
    }
    if (canonical == line.label) {
      return GridEditResult.ok(id, unchanged: true);
    }
    final lines = _sheetLines(line.sheetId);
    final next = line.copyWith(label: canonical);
    final refusal = _tryCommit(
      line.sheetId,
      [for (final l in lines) l.id == id ? next : l],
      touched: next,
    );
    if (refusal != null) return _refuse(refusal, lines, next);
    return GridEditResult.ok(id);
  }

  /// Move a line to [position] (sheet px). A drop onto another line of the
  /// family is refused — the caller snaps the line back.
  GridEditResult setPosition(String id, double position) {
    final line = _byId(id);
    if (line == null) {
      return const GridEditResult.refused(GridRefusal.unknownLine);
    }
    if (position == line.position) {
      return GridEditResult.ok(id, unchanged: true);
    }
    final lines = _sheetLines(line.sheetId);
    final next = line.copyWith(position: position);
    final refusal = _tryCommit(
      line.sheetId,
      [for (final l in lines) l.id == id ? next : l],
      touched: next,
    );
    if (refusal != null) return _refuse(refusal, lines, next);
    return GridEditResult.ok(id);
  }

  /// Delete a line. Unknown id ⇒ nothing (no undo step).
  void remove(String id) {
    final line = _byId(id);
    if (line == null) return;
    _tryCommit(line.sheetId,
        [for (final l in _sheetLines(line.sheetId)) if (l.id != id) l]);
  }

  /// Delete every line of [sheetId] (one undo step; nothing when it has none).
  void clearSheet(String sheetId) {
    if (!state.any((l) => l.sheetId == sheetId)) return;
    _tryCommit(sheetId, const []);
  }

  /// Relabel [sheetId]'s [family] in position order with the family's
  /// canonical sequence (A, B, C… / 1, 2, 3…). One step; nothing when the
  /// labels already read that way.
  void renumber(String sheetId, GridFamily family) {
    final lines = _sheetLines(sheetId);
    final labels = canonicalGridLabels(family).iterator;
    final next = <GridLine>[];
    for (final l in lines) {
      if (l.family != family) {
        next.add(l);
      } else {
        if (!labels.moveNext()) return; // more lines than labels: leave as is
        next.add(l.copyWith(label: labels.current));
      }
    }
    _tryCommit(sheetId, next);
  }

  /// Shift every line of [sheetId] by ([dxPx], [dyPx]) — columns by dx, rows
  /// by dy. Refused AS A WHOLE when any line would leave the allowed range.
  GridEditResult shiftSheet(String sheetId, double dxPx, double dyPx) {
    final lines = _sheetLines(sheetId);
    if (lines.isEmpty) {
      return const GridEditResult.refused(GridRefusal.unknownLine);
    }
    if (!dxPx.isFinite || !dyPx.isFinite) {
      return const GridEditResult.refused(GridRefusal.outOfRange);
    }
    final refusal = _tryCommit(sheetId, [
      for (final l in lines)
        l.copyWith(
            position: l.position +
                (l.family == GridFamily.column ? dxPx : dyPx)),
    ]);
    if (refusal != null) return GridEditResult.refused(refusal);
    return const GridEditResult.ok(null);
  }

  /// REPLACE the grid of each of [toSheetIds] with [fromSheetId]'s, mapped
  /// through [gridTransferBetween] — ONE undo step for all targets. A target
  /// with no honest map is skipped; lines a target cannot take (outside its
  /// sheet, or merged by the transform) are counted in `droppedLines`, never
  /// silently kept.
  GridCopyResult copyToSheets({
    required String fromSheetId,
    required Iterable<String> toSheetIds,
    required Map<String, ScaleCalibration> calibrations,
    required Map<String, Sheet> sheets,
  }) {
    final source = _sheetLines(fromSheetId);
    final from = sheets[fromSheetId];
    final skipped = <({String sheetId, GridCopySkip reason})>[];
    // Round K fix — a sheet with no grid has nothing to copy: the targets
    // keep theirs (a "copy" of nothing must never clear a grid).
    if (source.isEmpty) {
      return (copied: 0, copiedByScale: 0, skipped: skipped, droppedLines: 0);
    }
    final by = _bySheet(state);
    var copied = 0, byScale = 0, dropped = 0;
    final targets = toSheetIds.toSet().toList()..sort();
    var seq = _seq;
    for (final id in targets) {
      if (id == fromSheetId) continue;
      final to = sheets[id];
      if (from == null || to == null) {
        skipped.add((sheetId: id, reason: GridCopySkip.unknownSheet));
        continue;
      }
      final t = gridTransferBetween(
          from, to, calibrations[fromSheetId], calibrations[id]);
      if (t == null) {
        skipped.add((sheetId: id, reason: GridCopySkip.notTransferable));
        continue;
      }
      final moved = [
        for (final m in transferGrid(source, t.transfer))
          GridLine(
            id: 'gl${seq++}',
            sheetId: id,
            family: m.family,
            position: m.position,
            label: m.label,
          ),
      ];
      final n = normalizedGrid(moved, id,
          sheetWidthPx: to.sizePx.width, sheetHeightPx: to.sizePx.height);
      dropped += n.dropped;
      if (n.lines.isEmpty) {
        by.remove(id);
      } else {
        by[id] = n.lines;
      }
      copied++;
      if (!t.registered) byScale++;
    }
    final next = _canonicalList(by);
    if (copied > 0 && !_sameShape(next, state)) {
      _record();
      _seq = seq;
      state = next;
    }
    return (
      copied: copied,
      copiedByScale: byScale,
      skipped: skipped,
      droppedLines: dropped,
    );
  }

  /// Equal as grids (sheet, family, position, label) whatever the ids — a
  /// copy that reproduces the target's grid is no edit.
  static bool _sameShape(List<GridLine> a, List<GridLine> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      final x = a[i], y = b[i];
      if (x.sheetId != y.sheetId ||
          x.family != y.family ||
          x.position != y.position ||
          x.label != y.label) {
        return false;
      }
    }
    return true;
  }

  /// Turn [sheetId]'s legacy grid (the axis-aligned reference lines,
  /// [buildReferenceGrid]) into gridlines — only when the sheet has none. A
  /// label that is invalid or repeats is replaced by the family's next one.
  /// Returns the number of lines created (one undo step; 0 ⇒ nothing).
  int adoptReferenceLines(String sheetId, ReferenceGrid grid) {
    if (state.any((l) => l.sheetId == sheetId)) return 0;
    final size = _sizeOf(sheetId);
    var seq = _seq;
    final lines = <GridLine>[];
    void family(GridFamily f, double? extent) {
      final axes = [...(f == GridFamily.column ? grid.columns : grid.rows)]
        ..sort((a, b) => a.position.compareTo(b.position));
      final used = <String>{};
      double? last;
      for (final a in axes) {
        if (!gridPositionAllowed(a.position, extent)) continue;
        if (last != null && a.position - last < kGridMinSeparationPx) continue;
        var label = canonicalGridLabel(a.label);
        if (label == null || used.contains(label)) {
          label = nextGridLabel(used, f);
          if (label == null) continue;
        }
        used.add(label);
        last = a.position;
        lines.add(GridLine(
          id: 'gl${seq++}',
          sheetId: sheetId,
          family: f,
          position: a.position,
          label: label,
        ));
      }
    }

    family(GridFamily.column, size.w);
    family(GridFamily.row, size.h);
    if (lines.isEmpty) return 0;
    if (_tryCommit(sheetId, lines) != null) return 0;
    _seq = seq;
    return lines.length;
  }

  /// Revert the most recent grid edit. Driven by the global [historyProvider].
  void undo() {
    if (_undo.isEmpty) return;
    _redo.add(state);
    state = _undo.removeLast();
  }

  /// Replay the most recently undone edit (see [undo]).
  void redo() {
    if (_redo.isEmpty) return;
    _undo.add(state);
    state = _redo.removeLast();
  }

  /// Round K fix — drop the gridlines of [sheetId] the sheet can no longer
  /// hold (its plan was replaced by a smaller one: an axis beyond the allowed
  /// range). Bookkeeping of the source swap, like the swap itself: nothing is
  /// recorded. Returns how many lines were dropped.
  int pruneToSheet(String sheetId) {
    final n = _normalize(state, sheetId);
    if (n.dropped == 0) return 0;
    final by = _bySheet(state)..remove(sheetId);
    if (n.lines.isNotEmpty) by[sheetId] = n.lines;
    state = _canonicalList(by);
    return n.dropped;
  }

  /// Restore a captured list WITHOUT recording undo and WITHOUT clearing the
  /// local stacks — the structural coordinator's restore path for a compound
  /// sheet edit (a removed sheet prunes its gridlines; a duplicated sheet
  /// receives its source's). Not for widgets.
  void restoreState(List<GridLine> lines) {
    state = _canonicalList(_bySheet(lines));
    _bumpSeq(lines);
  }

  /// The gridlines [sheetId] would give a duplicate of itself ([newSheetId],
  /// the same frame ⇒ an identity transfer), with fresh ids — for the
  /// structural 'duplicate sheet to floor' step, which writes them through
  /// [restoreState].
  List<GridLine> duplicatedFor(String sheetId, String newSheetId) => [
        for (final l in _sheetLines(sheetId))
          l.copyWith(id: _freshId(), sheetId: newSheetId),
      ];

  void _bumpSeq(Iterable<GridLine> lines) {
    for (final l in lines) {
      final n = int.tryParse(l.id.replaceFirst('gl', ''));
      if (n != null && n >= _seq) _seq = n + 1;
    }
  }

  /// Replace the whole set (the `.mechx` load path): a fresh baseline, so
  /// both stacks clear and nothing is recorded. The stored state is the
  /// NORMALISER's output per sheet (sizes from [sheets]; an unknown sheet
  /// allows any finite position) — file order never reaches the state, and a
  /// duplicate-label, coincident or out-of-range entry is dropped (tolerant
  /// load). Returns the number of dropped entries.
  int set(List<GridLine> lines, {Iterable<Sheet> sheets = const []}) {
    _undo.clear();
    _redo.clear();
    final size = {for (final s in sheets) s.id: s.sizePx};
    final by = <String, List<GridLine>>{};
    var dropped = 0;
    for (final id in {for (final l in lines) l.sheetId}) {
      final n = normalizedGrid(lines, id,
          sheetWidthPx: size[id]?.width, sheetHeightPx: size[id]?.height);
      dropped += n.dropped;
      if (n.lines.isNotEmpty) by[id] = n.lines;
    }
    state = _canonicalList(by);
    _seq = 0;
    _bumpSeq(lines);
    return dropped;
  }
}

/// THE grid of a sheet as the exporters read it: the normalised explicit
/// gridlines when the sheet has any, else the legacy grid of its axis-aligned
/// reference lines ([buildReferenceGrid]) — so once a sheet has one gridline
/// its reference lines stop printing as grid.
final sheetGridProvider = Provider.family<ReferenceGrid, String>((ref, sheetId) {
  final lines = ref.watch(gridLinesProvider);
  if (lines.any((l) => l.sheetId == sheetId)) {
    final size = ref.watch(sheetsControllerProvider
        .select((s) => s.sheetById(sheetId)?.sizePx));
    return referenceGridOf(normalizedGrid(lines, sheetId,
        sheetWidthPx: size?.width, sheetHeightPx: size?.height));
  }
  return buildReferenceGrid(ref.watch(referenceLinesProvider), sheetId);
});

/// The explicit gridlines of [sheetId] AS THE SHEET HOLDS THEM — normalised
/// against its current size, the list every issued sheet prints
/// ([sheetGridProvider]) — for the canvas overlay and the Grid section, so
/// the screen never shows an axis that no longer prints (round K fix).
final sheetGridLinesProvider =
    Provider.family<List<GridLine>, String>((ref, sheetId) {
  final lines = ref.watch(gridLinesProvider);
  if (!lines.any((l) => l.sheetId == sheetId)) return const [];
  final size = ref.watch(
      sheetsControllerProvider.select((s) => s.sheetById(sheetId)?.sizePx));
  return normalizedGrid(lines, sheetId,
          sheetWidthPx: size?.width, sheetHeightPx: size?.height)
      .lines;
});

/// True when [sheetId] has at least one explicit gridline.
final sheetHasExplicitGridProvider = Provider.family<bool, String>(
    (ref, sheetId) =>
        ref.watch(gridLinesProvider).any((l) => l.sheetId == sheetId));

/// The construction lines the canvas SNAPS to: the traced reference lines
/// plus every gridline as a full-sheet segment (10 % past the sheet each way,
/// the range a gridline may lie in). One list for every snap consumer. A
/// synthetic segment's id carries its position, so a moved gridline rebuilds
/// the snap index.
final snapLinesProvider = Provider<List<ReferenceLine>>((ref) {
  final grid = ref.watch(gridLinesProvider);
  final refs = ref.watch(referenceLinesProvider);
  if (grid.isEmpty) return refs;
  final sizes = {
    for (final s in ref.watch(sheetsControllerProvider.select((s) => s.sheets)))
      s.id: s.sizePx,
  };
  return [
    ...refs,
    for (final l in grid)
      if (sizes[l.sheetId] case final size?)
        l.family == GridFamily.column
            ? ReferenceLine(
                id: 'grid:${l.id}@${l.position}',
                sheetId: l.sheetId,
                x1: l.position,
                y1: -kGridOutsideSheetFraction * size.height,
                x2: l.position,
                y2: (1 + kGridOutsideSheetFraction) * size.height,
              )
            : ReferenceLine(
                id: 'grid:${l.id}@${l.position}',
                sheetId: l.sheetId,
                x1: -kGridOutsideSheetFraction * size.width,
                y1: l.position,
                x2: (1 + kGridOutsideSheetFraction) * size.width,
                y2: l.position,
              ),
  ];
});
