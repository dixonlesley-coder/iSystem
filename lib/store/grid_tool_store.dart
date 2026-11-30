/// Consultant-draft round K — the canvas GRID TOOL's transient state and
/// intents: the mode flag, the selected gridline, the pending first click, the
/// typed offset, the 'Move grid' arming and the last refusal message.
///
/// Session-only (never in `.mechx`), like every other canvas mode. The canvas
/// keeps keyboard focus, so the typed offset lives HERE rather than in a text
/// field: the key handler appends digits, the mode pill and the inspector's
/// Offset field both show the same string.
///
/// The tool arms on the MECHANICAL layers only (the Electrical layer handles
/// keys and gestures first); switching to the Electrical layer disarms it.
library;

import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter/widgets.dart' show Offset, immutable;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mechx_engine/geometry/structural_grid.dart';

import '../data/autosave.dart' show ProviderReader;
import 'app_state.dart' show statusMessageProvider;
import 'canvas_modes.dart';
import 'grid_store.dart';
import 'layer_store.dart';
import 'network_store.dart';
import 'project_store.dart';

/// Whether the grid tool is active. `set(true)` is IGNORED while the active
/// discipline is not mechanical, and the flag drops when the engineer
/// switches to the Electrical layer — at every arming site, by construction.
final gridModeProvider =
    NotifierProvider<GridModeController, bool>(GridModeController.new);

class GridModeController extends Notifier<bool> {
  @override
  bool build() {
    ref.listen<DisciplineLayer>(activeDisciplineProvider, (_, next) {
      if (!next.isMechanical && state) state = false;
    });
    return false;
  }

  void set(bool value) {
    if (value && !ref.read(activeDisciplineProvider).isMechanical) return;
    state = value;
  }

  void toggle() => set(!state);
}

/// The hint shown where the grid tool cannot be armed.
const String kGridToolLayerHint =
    'Switch to a plumbing, fire or HVAC layer to edit the grid';

/// The longest typed offset (digits): 999 999 mm is far beyond any bay.
const int kGridOffsetMaxDigits = 6;

@immutable
class GridToolState {
  /// The selected gridline (the line a typed offset is measured from).
  final String? selectedId;

  /// The first click of a new line (sheet px), or null.
  final Offset? pending;

  /// Which way the pending line would run if committed now — the dominant
  /// direction from [pending] to the cursor. Null until the cursor has moved.
  final GridFamily? pendingFamily;

  /// The typed offset's digits (millimetres), without the sign.
  final String typed;

  /// The offset direction: false = increasing sheet coordinate. Remembered
  /// between entries, so a bay sequence keeps going the same way.
  final bool negative;

  /// 'Move grid' is armed: the next two clicks shift the sheet's grid.
  final bool moveArmed;

  /// The first click of an armed 'Move grid'.
  final Offset? moveFrom;

  /// Why the last intent changed nothing (shown in the mode pill).
  final String? message;

  const GridToolState({
    this.selectedId,
    this.pending,
    this.pendingFamily,
    this.typed = '',
    this.negative = false,
    this.moveArmed = false,
    this.moveFrom,
    this.message,
  });

  /// The typed offset in millimetres with its sign, or null when nothing
  /// (or only zeros) is typed.
  double? get offsetMm {
    final n = int.tryParse(typed);
    if (n == null || n == 0) return null;
    return (negative ? -n : n).toDouble();
  }
}

final gridToolProvider =
    NotifierProvider<GridToolController, GridToolState>(GridToolController.new);

class GridToolController extends Notifier<GridToolState> {
  @override
  GridToolState build() {
    // Leaving the tool drops everything it was in the middle of.
    ref.listen<bool>(gridModeProvider, (_, on) {
      if (!on) state = const GridToolState();
    });
    return const GridToolState();
  }

  GridToolState _with({
    String? Function()? selectedId,
    Offset? Function()? pending,
    GridFamily? Function()? pendingFamily,
    String? typed,
    bool? negative,
    bool? moveArmed,
    Offset? Function()? moveFrom,
    String? Function()? message,
  }) =>
      GridToolState(
        selectedId: selectedId != null ? selectedId() : state.selectedId,
        pending: pending != null ? pending() : state.pending,
        pendingFamily:
            pendingFamily != null ? pendingFamily() : state.pendingFamily,
        typed: typed ?? state.typed,
        negative: negative ?? state.negative,
        moveArmed: moveArmed ?? state.moveArmed,
        moveFrom: moveFrom != null ? moveFrom() : state.moveFrom,
        message: message != null ? message() : state.message,
      );

  void reset() => state = const GridToolState();

  /// Select [id] (null clears). A new selection starts a fresh offset entry.
  void select(String? id) {
    if (id == state.selectedId) return;
    state = _with(selectedId: () => id, typed: '', message: () => null);
  }

  void setPending(Offset? point) => state = _with(
        pending: () => point,
        pendingFamily: () => null,
        message: () => null,
      );

  void setPendingFamily(GridFamily? family) {
    if (family == state.pendingFamily) return;
    state = _with(pendingFamily: () => family);
  }

  /// Append a typed digit (ignored past [kGridOffsetMaxDigits]).
  void typeDigit(int digit) {
    if (state.typed.length >= kGridOffsetMaxDigits) return;
    state = _with(typed: '${state.typed}$digit', message: () => null);
  }

  /// Replace the typed digits (the inspector's Offset field): non-digits are
  /// dropped, a leading `-` sets the direction.
  void setTyped(String text) {
    final t = text.trim();
    final digits = t.replaceAll(RegExp(r'[^0-9]'), '');
    state = _with(
      typed: digits.length > kGridOffsetMaxDigits
          ? digits.substring(0, kGridOffsetMaxDigits)
          : digits,
      negative: t.startsWith('-'),
      message: () => null,
    );
  }

  void toggleSign() =>
      state = _with(negative: !state.negative, message: () => null);

  void backspace() {
    if (state.typed.isEmpty) return;
    state = _with(
      typed: state.typed.substring(0, state.typed.length - 1),
      message: () => null,
    );
  }

  void clearTyped() => state = _with(typed: '', message: () => null);

  void armMove(bool on) => state = _with(
        moveArmed: on,
        moveFrom: () => null,
        pending: () => null,
        pendingFamily: () => null,
        message: () => null,
      );

  void setMoveFrom(Offset? p) => state = _with(moveFrom: () => p);

  void setMessage(String? message) => state = _with(message: () => message);
}

/// The selected gridline, or null when none is selected or it is gone.
final selectedGridLineProvider = Provider<GridLine?>((ref) {
  final id = ref.watch(gridToolProvider.select((s) => s.selectedId));
  if (id == null) return null;
  for (final l in ref.watch(gridLinesProvider)) {
    if (l.id == id) return l;
  }
  return null;
});

/// What to tell the engineer when a grid intent was refused.
String gridRefusalText(GridEditResult r) => switch (r.refusal) {
      null => '',
      GridRefusal.unknownLine => 'Select a grid line first',
      GridRefusal.uncalibrated => 'Calibrate the sheet to type offsets',
      GridRefusal.outOfRange => 'Outside the sheet',
      GridRefusal.tooClose => r.conflictLabel == null
          ? 'Too close to another grid line'
          : 'Too close to grid line ${r.conflictLabel}',
      GridRefusal.invalidLabel => 'Use 1 to 3 letters or digits',
      GridRefusal.duplicateLabel => r.conflictLabel == null
          ? 'Label already used'
          : 'Label ${r.conflictLabel} is already used',
      GridRefusal.labelsExhausted => 'No free grid label left',
    };

/// Report [r] where the engineer is looking: the tool state (mode pill) and
/// the status bar. Returns [r].
GridEditResult _report(ProviderReader read, GridEditResult r) {
  if (!r.ok) {
    final text = gridRefusalText(r);
    read(gridToolProvider.notifier).setMessage(text);
    read(statusMessageProvider.notifier).showStatus(text);
  }
  return r;
}

/// Place a new line of [family] at [position] on [sheetId]; the new line is
/// selected (so a typed offset continues from it).
GridEditResult gridPlaceLine(
  ProviderReader read, {
  required String sheetId,
  required GridFamily family,
  required double position,
}) {
  final r = read(gridLinesProvider.notifier)
      .add(sheetId: sheetId, family: family, position: position);
  final tool = read(gridToolProvider.notifier);
  tool.setPending(null);
  if (r.ok) tool.select(r.id);
  return _report(read, r);
}

/// Commit the typed offset from the selected line: a parallel line that far
/// away, which becomes the selection — so `6000 Enter 6000 Enter 7200 Enter`
/// lays a bay sequence. The direction is remembered. A refusal changes
/// nothing and keeps the typed digits for correction.
GridEditResult gridCommitTypedOffset(ProviderReader read) {
  final tool = read(gridToolProvider);
  final from = read(selectedGridLineProvider);
  final mm = tool.offsetMm;
  if (from == null || mm == null) {
    return _report(
        read, const GridEditResult.refused(GridRefusal.unknownLine));
  }
  final mpp = read(projectControllerProvider)
      .calibrationFor(from.sheetId)
      ?.metersPerPixel;
  final r = read(gridLinesProvider.notifier)
      .addAtOffset(fromLineId: from.id, offsetMm: mm, metersPerPixel: mpp);
  if (r.ok) {
    // select() starts a fresh entry (typed cleared); the sign stays.
    read(gridToolProvider.notifier).select(r.id);
  }
  return _report(read, r);
}

/// Delete the selected gridline (one undo step). False when none is selected.
bool gridDeleteSelected(ProviderReader read) {
  final line = read(selectedGridLineProvider);
  if (line == null) return false;
  read(gridLinesProvider.notifier).remove(line.id);
  read(gridToolProvider.notifier).select(null);
  return true;
}

/// Move [id] to [position]; a refused drop (onto another line, outside the
/// sheet) changes nothing and says why.
GridEditResult gridMoveLine(ProviderReader read, String id, double position) =>
    _report(read, read(gridLinesProvider.notifier).setPosition(id, position));

/// Shift the whole grid of [sheetId] by [delta] (the two 'Move grid' clicks).
GridEditResult gridShiftSheet(
  ProviderReader read,
  String sheetId,
  Offset delta,
) {
  final r = read(gridLinesProvider.notifier)
      .shiftSheet(sheetId, delta.dx, delta.dy);
  read(gridToolProvider.notifier).armMove(false);
  return _report(read, r);
}

/// Arm the grid tool from any site (key A, the Grid section, the palette):
/// the draw tool drops to Select and every other canvas mode is cleared.
/// Returns false — arming nothing — when the active layer is not mechanical
/// (the caller shows [kGridToolLayerHint]).
bool armGridTool(ProviderReader read) {
  if (!read(activeDisciplineProvider).isMechanical) return false;
  if (read(networkControllerProvider).tool != DrawTool.select) {
    read(networkControllerProvider.notifier).setTool(DrawTool.select);
  }
  clearCanvasModes(read, except: CanvasMode.grid);
  read(gridModeProvider.notifier).set(true);
  return true;
}

int? _digitOf(LogicalKeyboardKey key) => switch (key) {
      LogicalKeyboardKey.digit0 || LogicalKeyboardKey.numpad0 => 0,
      LogicalKeyboardKey.digit1 || LogicalKeyboardKey.numpad1 => 1,
      LogicalKeyboardKey.digit2 || LogicalKeyboardKey.numpad2 => 2,
      LogicalKeyboardKey.digit3 || LogicalKeyboardKey.numpad3 => 3,
      LogicalKeyboardKey.digit4 || LogicalKeyboardKey.numpad4 => 4,
      LogicalKeyboardKey.digit5 || LogicalKeyboardKey.numpad5 => 5,
      LogicalKeyboardKey.digit6 || LogicalKeyboardKey.numpad6 => 6,
      LogicalKeyboardKey.digit7 || LogicalKeyboardKey.numpad7 => 7,
      LogicalKeyboardKey.digit8 || LogicalKeyboardKey.numpad8 => 8,
      LogicalKeyboardKey.digit9 || LogicalKeyboardKey.numpad9 => 9,
      _ => null,
    };

/// The grid tool's keys, while it is armed. Digits (top row and numpad), `-`,
/// Backspace, Delete and Enter BELONG to the tool — the caller runs this
/// ahead of the service-digit and selection-delete branches, so a typed
/// offset never changes the draw service and Backspace never deletes the
/// drawn selection. Returns true when the key was the tool's.
///
///  * digit: appended to the typed offset (needs a selected line);
///  * `-`: reverses the offset direction;
///  * Backspace: removes the last typed digit;
///  * Delete: removes the selected gridline;
///  * Enter: commits a pending first click (in the direction the cursor
///    shows), else the typed offset; with neither it is NOT the tool's key.
bool handleGridToolKey(
  ProviderReader read,
  LogicalKeyboardKey key, {
  required String sheetId,
}) {
  final tool = read(gridToolProvider);
  final ctrl = read(gridToolProvider.notifier);
  final digit = _digitOf(key);
  if (digit != null) {
    if (read(selectedGridLineProvider) == null) {
      _report(read, const GridEditResult.refused(GridRefusal.unknownLine));
    } else {
      ctrl.typeDigit(digit);
    }
    return true;
  }
  if (key == LogicalKeyboardKey.minus ||
      key == LogicalKeyboardKey.numpadSubtract) {
    ctrl.toggleSign();
    return true;
  }
  if (key == LogicalKeyboardKey.backspace) {
    ctrl.backspace();
    return true;
  }
  if (key == LogicalKeyboardKey.delete) {
    gridDeleteSelected(read);
    return true;
  }
  if (key == LogicalKeyboardKey.enter ||
      key == LogicalKeyboardKey.numpadEnter) {
    final p = tool.pending, f = tool.pendingFamily;
    if (p != null && f != null) {
      gridPlaceLine(read,
          sheetId: sheetId,
          family: f,
          position: f == GridFamily.column ? p.dx : p.dy);
      return true;
    }
    if (tool.typed.isNotEmpty) {
      gridCommitTypedOffset(read);
      return true;
    }
  }
  return false;
}

/// One Esc inside the grid tool: drop the pending first click, else disarm
/// 'Move grid', else clear the typed offset. False when none applied — the
/// next Esc leaves the tool.
bool gridToolEscape(ProviderReader read) {
  final tool = read(gridToolProvider);
  final ctrl = read(gridToolProvider.notifier);
  if (tool.pending != null) {
    ctrl.setPending(null);
    return true;
  }
  if (tool.moveArmed) {
    ctrl.armMove(false);
    return true;
  }
  if (tool.typed.isNotEmpty) {
    ctrl.clearTyped();
    return true;
  }
  return false;
}
