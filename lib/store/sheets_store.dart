import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mechx_engine/geometry/dxf_drawing.dart' show DxfBounds;
import 'package:mechx_engine/network/network.dart';

import '../ui/canvas/viewport.dart';
import 'floor_remap.dart';
import 'grid_store.dart';
import 'history_store.dart';
import 'models/sheet.dart';
import 'network_store.dart';
import 'project_store.dart';

/// Immutable sheet-navigation state: the loaded [sheets], the [currentIndex],
/// and a per-sheet [viewports] map so each sheet's pan/zoom is restored when
/// you switch back to it (§4 viewport restore). Disk persistence of this state
/// lands with the project-file / drift layer.
@immutable
class SheetsState {
  final List<Sheet> sheets;
  final int currentIndex;
  final Map<String, ViewportTransform> viewports;

  /// Explicit sheet → building-floor mapping. When a sheet isn't listed, its
  /// floor defaults to its position in [sheets] (one plan per floor).
  final Map<String, int> sheetFloors;

  const SheetsState({
    this.sheets = const [],
    this.currentIndex = 0,
    this.viewports = const {},
    this.sheetFloors = const {},
  });

  bool get isEmpty => sheets.isEmpty;

  Sheet? get current =>
      sheets.isEmpty ? null : sheets[currentIndex.clamp(0, sheets.length - 1)];

  /// The sheet with [sheetId], or null when it isn't loaded.
  Sheet? sheetById(String sheetId) {
    for (final s in sheets) {
      if (s.id == sheetId) return s;
    }
    return null;
  }

  /// Stored viewport for [sheetId], or `null` if it hasn't been framed yet
  /// (the canvas will fit-to-view on first show).
  ViewportTransform? viewportFor(String sheetId) => viewports[sheetId];

  /// The building floor a sheet maps to: an explicit override, else the sheet's
  /// positional index — both clamped to the building's [levelCount].
  int floorFor(String sheetId, int levelCount) {
    final pos = sheets.indexWhere((s) => s.id == sheetId);
    final base = sheetFloors[sheetId] ?? (pos < 0 ? 0 : pos);
    return base.clamp(0, levelCount - 1);
  }

  SheetsState copyWith({
    List<Sheet>? sheets,
    int? currentIndex,
    Map<String, ViewportTransform>? viewports,
    Map<String, int>? sheetFloors,
  }) =>
      SheetsState(
        sheets: sheets ?? this.sheets,
        currentIndex: currentIndex ?? this.currentIndex,
        viewports: viewports ?? this.viewports,
        sheetFloors: sheetFloors ?? this.sheetFloors,
      );
}

/// The P0 placeholder demo sheets. Production launches EMPTY (A1) — work drawn
/// on placeholder paper is a dead end that Import then discards, and the Layout
/// empty-state card (Import plan… / New from template…) is only reachable when
/// no sheet exists. Kept public so tests and the golden screenshot suite can
/// seed a deterministic multi-sheet project explicitly
/// ([SheetsController.loadDemoSheets]).
const List<Sheet> kDemoSheets = [
  Sheet(id: 's1', name: 'Ground Floor', sizePx: Size(1684, 1190)),
  Sheet(id: 's2', name: 'First Floor', sizePx: Size(1684, 1190)),
  Sheet(id: 's3', name: 'Roof Plan', sizePx: Size(1190, 1684)),
];

class SheetsController extends Notifier<SheetsState> {
  @override
  SheetsState build() => const SheetsState();

  /// Seed the [kDemoSheets] placeholder project — a test/golden hook only (a
  /// real project starts empty and gets its sheets from Import / Open).
  void loadDemoSheets() => loadSheets(kDemoSheets);

  void loadSheets(
    List<Sheet> sheets, {
    Map<String, ViewportTransform> viewports = const {},
    Map<String, int> sheetFloors = const {},
  }) {
    state = SheetsState(
      sheets: sheets,
      currentIndex: 0,
      viewports: viewports,
      sheetFloors: sheetFloors,
    );
  }

  /// Restore a captured [SheetsState] WITHOUT recording undo — the
  /// [StructuralHistoryController]'s restore path for the compound sheet→floor
  /// re-mapping ([setSheetFloor]). Not for widgets.
  void restoreState(SheetsState snapshot) => state = snapshot;

  /// Map [sheetId] to building floor [floorIndex] (explicit override), in ONE
  /// undo step. The mapping change AND the drawn-node remap are recorded as a
  /// SINGLE [UndoDomain.structural] entry (via [structuralHistoryProvider]) so
  /// one Ctrl+Z restores BOTH the mapping and every affected node's floor
  /// together — never the torn state where the nodes moved but the mapping
  /// didn't (or vice-versa).
  ///
  /// B7: the work drawn on the sheet MOVES WITH the mapping — its nodes'
  /// (frozen-at-creation) `floorIndex` shifts by the same amount the effective
  /// floor moved. Without this the canvas — which filters on BOTH sheetId AND
  /// floorIndex — would hide everything drawn on the sheet while it kept feeding
  /// sizing at the old elevation.
  void setSheetFloor(String sheetId, int floorIndex) {
    if (state.sheetFloors[sheetId] == floorIndex) return;
    // Effective floor BEFORE the change (positional default or a prior
    // override, clamped to the live building) — the floorIndex the sheet's
    // drawn nodes currently carry.
    final levelCount = ref.read(projectControllerProvider).building.levelCount;
    final oldFloor = state.floorFor(sheetId, levelCount);
    ref.read(structuralHistoryProvider.notifier).recordSheetMappingChange();
    final next = Map<String, int>.from(state.sheetFloors)
      ..[sheetId] = floorIndex;
    state = state.copyWith(sheetFloors: next);
    // Shift the sheet's nodes by the effective-floor delta WITHOUT a separate
    // network entry (the structural snapshot already captured the network) —
    // no-op when the effective floor is unchanged or the sheet has no nodes.
    final newFloor = state.floorFor(sheetId, levelCount);
    ref.read(networkControllerProvider.notifier).remapSheetFloor(
          sheetId,
          newFloor - oldFloor,
          levelCount: levelCount,
          record: false,
        );
    // The sheet's rooms / tanks / measurements / electrical placements move by
    // the same delta in the same structural step — a room left behind on the
    // old floor stops containing the AC node inside it (its circuit load falls
    // back to the component default) and vanishes from the canvas.
    final delta = newFloor - oldFloor;
    if (delta != 0) {
      remapFloorPlacedWork(
          ref.read,
          (sid, fi) => sid == sheetId
              ? shiftSheetFloorIndex(fi, delta, levelCount: levelCount)
              : fi);
    }
    // Inside the same structural step (it captured the network).
    _rehomeGhostNodes();
  }

  void selectSheet(int index) {
    if (index < 0 || index >= state.sheets.length || index == state.currentIndex) {
      return;
    }
    state = state.copyWith(currentIndex: index);
  }

  void selectSheetById(String id) {
    final i = state.sheets.indexWhere((s) => s.id == id);
    if (i != -1) selectSheet(i);
  }

  /// Persist a sheet's pan/zoom so it restores on return.
  void setViewport(String sheetId, ViewportTransform transform) {
    if (state.viewports[sheetId] == transform) return;
    final next = Map<String, ViewportTransform>.from(state.viewports)
      ..[sheetId] = transform;
    state = state.copyWith(viewports: next);
  }

  /// Round 17 follow-up — after a sheet→floor MAPPING change, re-home every
  /// ghost node (a riser top drawn toward a floor that had no plan) onto the
  /// sheet now mapped to its floor ([NetworkController.rehomeNodesToMappedSheets]).
  ///
  /// Never recorded on the undo timeline (Round 18 review follow-up): the
  /// mapping change that triggers it — a sheet add/import/duplicate, or the
  /// structural [setSheetFloor] step — owns the history, so a recorded re-home
  /// made Ctrl+Z after an import move the riser top back to its ghost sheet
  /// while the new plan stayed in the rail (a torn undo).
  void _rehomeGhostNodes() {
    final levelCount = ref.read(projectControllerProvider).building.levelCount;
    if (levelCount < 1) return;
    final live = {for (final s in state.sheets) s.id};
    String? sheetFor(int floor) {
      for (final s in state.sheets) {
        if (state.floorFor(s.id, levelCount) == floor) return s.id;
      }
      return null;
    }

    ref.read(networkControllerProvider.notifier).rehomeNodesToMappedSheets(
          // A node on a sheet that is not in the rail is an orphan (a separate
          // critical issue), never re-homed.
          floorOfSheet: (id) =>
              live.contains(id) ? state.floorFor(id, levelCount) : null,
          sheetIdForFloor: sheetFor,
          record: false,
        );
  }

  void addSheet(Sheet sheet) {
    state = state.copyWith(sheets: [...state.sheets, sheet]);
    // Round K fix — an import is no undo step: it survives structural undo.
    ref.read(structuralHistoryProvider.notifier).noteSheetsAdded([sheet]);
    _rehomeGhostNodes();
  }

  /// F6: reuse an ALREADY-imported plan on another building floor — create a new
  /// rail entry that SHARES [sheetId]'s source (pdf/dxf/dwg path + page + natural
  /// size) and a COPY of its calibration, mapped to [floorIndex], with NO
  /// re-import and NO re-calibration (the repetitive-tower "typical floor"
  /// workflow). The new sheet gets a fresh unique id and its own name, so it is
  /// an ordinary independent sheet: the shared-source relationship is plain
  /// DUPLICATION, not a live link — a later recalibration or plan-replace on
  /// either sheet leaves the other untouched. It is selected on creation.
  ///
  /// Round K — ONE undo step for the whole duplicate: the sheet, the copied
  /// calibration and the copied structural grid (the same frame, so the grid
  /// carries over unchanged) are captured by a single structural snapshot
  /// ([StructuralHistoryController.recordSheetMappingChange]) and written
  /// through the controllers' NON-recording setters, so one Ctrl+Z removes
  /// the duplicate entirely. (Before round K the sheet-add was not undoable
  /// and Ctrl+Z cleared only the copied scale, leaving an uncalibrated copy.)
  /// A sheet IMPORTED after the duplicate survives that undo: an import is
  /// not an undo step, and it joins every stored structural snapshot
  /// ([StructuralHistoryController.noteSheetsAdded]).
  ///
  /// Portability is unaffected: the `.mechx` embed dedupes by source path
  /// (`gatherSheetAssets`), so two sheets sharing one plan store that plan ONCE.
  /// Returns the new sheet id, or null when [sheetId] is unknown.
  String? duplicateSheetToFloor(String sheetId, int floorIndex) {
    final source = state.sheetById(sheetId);
    if (source == null) return null;
    // Fresh unique id — mirrors [addSheets]' collision-avoidance so a second
    // duplicate onto the same floor never reuses the id.
    final used = state.sheets.map((s) => s.id).toSet();
    final base = '$sheetId-f${floorIndex + 1}';
    var id = base;
    var n = 2;
    while (used.contains(id)) {
      id = '$base-$n';
      n++;
    }
    // Name after the target floor so the rail reads at a glance.
    final floors = ref.read(projectControllerProvider).floors;
    final floorName = (floorIndex >= 0 && floorIndex < floors.length)
        ? floors[floorIndex].name
        : 'Floor ${floorIndex + 1}';
    final duplicate = Sheet(
      id: id,
      name: '${source.name} - $floorName',
      pdfPath: source.pdfPath,
      dxfPath: source.dxfPath,
      dwgPath: source.dwgPath,
      pageIndex: source.pageIndex,
      sizePx: source.sizePx,
      dxfFrame: source.dxfFrame,
      dxfLiveFrameAck: source.dxfLiveFrameAck,
      // Round 34 — the SAME file declares the SAME units; dropping them made
      // [transferCalibration] refuse a sheet's own duplicate.
      dxfInsUnits: source.dxfInsUnits,
    );
    ref
        .read(structuralHistoryProvider.notifier)
        .recordSheetMappingChange(project: true);
    final sheets = [...state.sheets, duplicate];
    final sheetFloors = Map<String, int>.from(state.sheetFloors)
      ..[id] = floorIndex;
    state = state.copyWith(
      sheets: sheets,
      currentIndex: sheets.length - 1,
      sheetFloors: sheetFloors,
    );
    // Copy the source's calibration onto the new sheet — a COPY (ScaleCalibration
    // is immutable, so a shared reference can never couple the two). A no-op when
    // the source is uncalibrated (the new sheet then reads "not calibrated").
    // Non-recording: the structural step above owns the undo.
    final project = ref.read(projectControllerProvider);
    final cal = project.calibrationFor(sheetId);
    if (cal != null) {
      ref.read(projectControllerProvider.notifier).restoreState(
            project.copyWith(calibrations: {...project.calibrations, id: cal}),
          );
    }
    // The structural grid: the duplicate shares the source's frame, so every
    // gridline carries over at its own position (an identity transfer).
    final grid = ref.read(gridLinesProvider.notifier);
    final copies = grid.duplicatedFor(sheetId, id);
    if (copies.isNotEmpty) {
      grid.restoreState([...ref.read(gridLinesProvider), ...copies]);
    }
    _rehomeGhostNodes();
    return id;
  }

  /// Append every sheet in [incoming] to the current set in ONE action (A6
  /// multi-file add), remapping any id that would collide with a live sheet — or
  /// a sibling earlier in this same batch — to a fresh unique one (`<id>-1`,
  /// `<id>-2`, …). Filename-derived ids (`stem#i`) can otherwise repeat across
  /// files (two `denah.pdf`s) or against an existing sheet, silently sharing its
  /// calibration + floor mapping; a fresh id is safe because no drawn node
  /// references the new sheets yet. Returns how many were appended. Not undoable
  /// — an additive load, like [addSheet] (the autosave signature picks up the
  /// change on its next tick, as with every non-recording sheet mutation).
  int addSheets(Iterable<Sheet> incoming) {
    final list = incoming.toList();
    if (list.isEmpty) return 0;
    // An id that still carries state (a calibration, drawn work, annotations,
    // electrical placements — e.g. left by an older file) is 'used' too: a new
    // sheet taking it would silently inherit that scale / work.
    final used = {
      ...state.sheets.map((s) => s.id),
      ...sheetIdsWithState(ref.read),
    };
    final added = <Sheet>[];
    for (final s in list) {
      var id = s.id;
      var n = 1;
      while (used.contains(id)) {
        id = '${s.id}-$n';
        n++;
      }
      used.add(id);
      added.add(id == s.id ? s : s.copyWith(id: id));
    }
    state = state.copyWith(sheets: [...state.sheets, ...added]);
    // Round K fix — an import is no undo step: it survives structural undo.
    ref.read(structuralHistoryProvider.notifier).noteSheetsAdded(added);
    _rehomeGhostNodes();
    return added.length;
  }

  /// Rename the sheet with [sheetId] to [name] (A6 rail context menu). The id is
  /// untouched, so calibration and every drawn node stay married to the sheet —
  /// only its display label changes. Trimmed; a no-op for an empty/unchanged
  /// name or an unknown id. Not undoable (a label edit, like [addSheet] /
  /// [replaceSheetSource]).
  void renameSheet(String sheetId, String name) {
    final idx = state.sheets.indexWhere((s) => s.id == sheetId);
    if (idx < 0) return;
    final trimmed = name.trim();
    if (trimmed.isEmpty || trimmed == state.sheets[idx].name) return;
    final sheets = [...state.sheets];
    sheets[idx] = sheets[idx].copyWith(name: trimmed);
    state = state.copyWith(sheets: sheets);
  }

  /// Swap the SOURCE of the sheet with [sheetId] — its pdf/dxf/dwg path, page
  /// index and natural size — for [source]'s, KEEPING the existing id and
  /// display name (the plan-revision workflow, A5). Calibration and drawn nodes
  /// reference a sheet by its id, so revising the source in place preserves both
  /// (they re-marry to the new plan). The source fields are taken WHOLESALE from
  /// [source], so a PDF→DXF swap clears the stale pdfPath. No-op when [sheetId]
  /// is gone or the source is already identical. Not undoable — a source swap,
  /// like [loadSheets].
  ///
  /// J1: the swapped-in plan can silently carry the OLD calibration (keyed by
  /// sheet id) even though a revised drawing may have a different DPI/plot
  /// scale/title block — so this flags the sheet's calibration STALE via
  /// [ProjectController.markCalibrationStale] (a no-op when the sheet has no
  /// calibration yet), surfaced as a Design Issue + a warning-state rail dot
  /// until the engineer re-calibrates or explicitly confirms the old scale.
  void replaceSheetSource(String sheetId, Sheet source) {
    final idx = state.sheets.indexWhere((s) => s.id == sheetId);
    if (idx < 0) return;
    final old = state.sheets[idx];
    // Round 24 (import-2-3) — a DXF revised by another DXF keeps the OLD
    // world → content mapping (frame + content size): a revision in the same
    // CAD coordinates then stays registered with the drawn work, instead of
    // being re-normalised to its new extent under the old calibration. The
    // calibration is still flagged stale below.
    final keepFrame = old.dxfPath != null &&
        old.dxfFrame != null &&
        source.dxfPath != null;
    final replaced = Sheet(
      id: old.id,
      name: old.name,
      pdfPath: source.pdfPath,
      dxfPath: source.dxfPath,
      dwgPath: source.dwgPath,
      pageIndex: source.pageIndex,
      sizePx: keepFrame ? old.sizePx : source.sizePx,
      dxfFrame: keepFrame ? old.dxfFrame : source.dxfFrame,
      // Round 34 — the replacement DXF's declared units (else, when the old
      // frame is kept, the old file's), never silently dropped.
      dxfInsUnits: source.dxfInsUnits ?? (keepFrame ? old.dxfInsUnits : null),
    );
    if (replaced == old) return;
    final sheets = [...state.sheets];
    sheets[idx] = replaced;
    state = state.copyWith(sheets: sheets);
    ref.read(projectControllerProvider.notifier).markCalibrationStale(sheetId);
    // Round K fix — a smaller plan may leave a gridline outside the range a
    // sheet can hold: it is dropped HERE, with the swap that caused it, never
    // by the next unrelated grid edit.
    ref.read(gridLinesProvider.notifier).pruneToSheet(sheetId);
  }

  /// Round 24 (r2) — a DXF sheet's file was seen revised IN PLACE: its live
  /// extent [live] no longer matches the import frame. Records [live] as the
  /// acknowledged extent ([Sheet.dxfLiveFrameAck]) and flags the calibration
  /// stale, so the detector fires ONCE per real change — 'Scale confirmed'
  /// then sticks across remounts and reopens until the file changes again.
  /// Not undoable (bookkeeping, like [replaceSheetSource]).
  void reportDxfFrameChanged(String sheetId, DxfBounds live) {
    final idx = state.sheets.indexWhere((s) => s.id == sheetId);
    if (idx < 0) return;
    final old = state.sheets[idx];
    final ack = old.dxfLiveFrameAck;
    if (ack == null || ack.differsFrom(live)) {
      final sheets = [...state.sheets];
      sheets[idx] = old.copyWith(dxfLiveFrameAck: live);
      state = state.copyWith(sheets: sheets);
    }
    ref.read(projectControllerProvider.notifier).markCalibrationStale(sheetId);
  }

  /// Remove the sheet with [sheetId] from the project AND prune every drawn node
  /// that lived on it (plus the edges touching them) — in ONE undo-safe step
  /// (A6 rail context menu). The sheet removal + the node prune are captured as a
  /// SINGLE [UndoDomain.structural] entry via [structuralHistoryProvider] (the
  /// same coordinator [setSheetFloor] uses), so one Ctrl+Z restores the sheet,
  /// its per-sheet viewport/floor entries AND the pruned network together — never
  /// a torn state, and orphaned pipes on the gone sheet can't invisibly pad the
  /// BOM / pressures / reports (the active analogue of the Replace-all prune on
  /// [NetworkController.pruneNodesNotOnSheets]).
  ///
  /// Everything else keyed to the sheet goes with it in the same step: its
  /// CALIBRATION (+ stale flag) — import ids are filename-derived (`stem#i`),
  /// so a later re-import of a same-named revised plan would otherwise inherit
  /// the old scale with no stale flag — its rooms / tanks / measurements /
  /// reference lines (an orphan room still fed the equipment schedule), and
  /// any electrical placement on it is un-placed. The structural snapshot
  /// captures the project too, so one Ctrl+Z brings all of it back. The current index is
  /// shifted so the selection stays put when an earlier sheet is removed, and
  /// clamped into range. No-op when [sheetId] is unknown.
  ///
  /// C5 — returns the COLLATERAL: how many drawn elements (nodes on the sheet
  /// plus every edge touching them) were pruned with it, so the caller's status
  /// pill can state what went instead of a bare "Sheet removed". 0 when the
  /// sheet carried no drawn work, or when [sheetId] is unknown (a no-op).
  int removeSheet(String sheetId) {
    final idx = state.sheets.indexWhere((s) => s.id == sheetId);
    if (idx < 0) return 0;
    final levelCount = ref.read(projectControllerProvider).building.levelCount;
    // Snapshot the effective floor of every OTHER sheet BEFORE removal — their
    // drawn nodes carry this as their frozen floorIndex. Removing a non-last
    // sheet shifts every later sheet's POSITIONAL-default floor down by one, so
    // their work must be remapped (B7 hazard) or the canvas — which filters on
    // BOTH sheetId AND floorIndex — would silently hide it while it kept feeding
    // sizing at the old elevation. Sheets with an explicit floor override are
    // position-independent (delta 0).
    final oldFloors = <String, int>{
      for (final s in state.sheets)
        if (s.id != sheetId) s.id: state.floorFor(s.id, levelCount),
    };
    // Capture project (calibrations) + sheets + network + annotations +
    // electrical as ONE structural snapshot BEFORE mutating.
    ref
        .read(structuralHistoryProvider.notifier)
        .recordSheetMappingChange(project: true);
    // Prune the removed sheet's nodes (+ their edges) WITHOUT a separate network
    // entry — the structural snapshot already holds the pre-removal network, so
    // undo/redo swap both halves atomically (mirrors [remapSheetFloor]'s
    // record:false path used by [setSheetFloor]).
    final net = ref.read(networkControllerProvider).network;
    final orphans = <String>{
      for (final n in net.nodes)
        if (n.sheetId == sheetId) n.id,
    };
    var pruned = 0;
    if (orphans.isNotEmpty) {
      final nodes = net.nodes.where((n) => !orphans.contains(n.id)).toList();
      final edges = net.edges
          .where((e) =>
              !orphans.contains(e.fromId) && !orphans.contains(e.toId))
          .toList();
      // The collateral the caller reports: the nodes that went plus the edges
      // that went with them (an edge is a drawn element in its own right).
      pruned = orphans.length + (net.edges.length - edges.length);
      ref
          .read(networkControllerProvider.notifier)
          .restoreNetwork(Network(nodes: nodes, edges: edges));
    }
    // Drop the sheet and its per-sheet viewport/floor entries.
    final sheets = [...state.sheets]..removeAt(idx);
    final viewports = Map<String, ViewportTransform>.from(state.viewports)
      ..remove(sheetId);
    final sheetFloors = Map<String, int>.from(state.sheetFloors)
      ..remove(sheetId);
    // Keep the selection on the same sheet when an earlier one is removed, then
    // clamp into the shrunken range.
    var current = state.currentIndex;
    if (idx < current) current -= 1;
    if (current >= sheets.length) current = sheets.length - 1;
    if (current < 0) current = 0;
    state = SheetsState(
      sheets: sheets,
      currentIndex: current,
      viewports: viewports,
      sheetFloors: sheetFloors,
    );
    // Now that the list has shrunk, remap each sibling whose effective floor
    // moved by the delta — no separate network entry (the structural snapshot
    // above already holds the pre-removal network, so one Ctrl+Z reverts the
    // sheet removal, the node prune AND every sibling shift together).
    final netCtrl = ref.read(networkControllerProvider.notifier);
    final deltas = <String, int>{};
    oldFloors.forEach((id, oldFloor) {
      final newFloor = state.floorFor(id, levelCount);
      if (newFloor != oldFloor) {
        deltas[id] = newFloor - oldFloor;
        netCtrl.remapSheetFloor(id, newFloor - oldFloor,
            levelCount: levelCount, record: false);
      }
    });
    // The removed sheet's leftovers go; the siblings' annotations / electrical
    // placements shift with their nodes.
    pruneWorkOnSheets(ref.read, (id) => id == sheetId);
    if (deltas.isNotEmpty) {
      remapFloorPlacedWork(ref.read, (sid, fi) {
        final d = deltas[sid];
        return d == null
            ? fi
            : shiftSheetFloorIndex(fi, d, levelCount: levelCount);
      });
    }
    return pruned;
  }

  /// The Replace-all import (an empty project, or the explicit Replace choice):
  /// swap the WHOLE sheet list for [sheets] and drop everything orphaned onto a
  /// sheet that no longer exists — drawn nodes (+ their edges), rooms, tanks,
  /// measurements, reference lines, calibrations — and un-place electrical
  /// placements there. A sheet whose id SURVIVES (a same-named file: import
  /// ids are `stem#i`) keeps its calibration and drawn work but is a NEW plan,
  /// so its calibration is flagged STALE exactly like
  /// [SheetsController.replaceSheetSource] (J1) — never silently trusted.
  ///
  /// When anything is actually discarded the whole swap is ONE structural
  /// undo step (project + sheets + network + annotations + electrical), so one
  /// Ctrl+Z brings the old plan set back with its work. With nothing to
  /// discard (the first import into an empty project) it is the plain,
  /// non-recording [SheetsController.loadSheets] it always was.
  void replaceAllSheets(List<Sheet> sheets) {
    final live = {for (final s in sheets) s.id};
    final orphaned = sheetIdsWithState(ref.read).difference(live);
    final project = ref.read(projectControllerProvider);
    final survivingCalibrated = [
      for (final id in live)
        if (project.calibrations.containsKey(id)) id,
    ];
    // Round 24 (import-2-2) — a SURVIVING sheet keeps its drawn work, whose
    // nodes carry the sheet's frozen floor. `loadSheets` re-derives every
    // floor from the NEW list position (and drops explicit overrides), so the
    // effective floor each surviving sheet had is carried forward as an
    // explicit mapping — otherwise its work is hidden (the canvas filters on
    // sheet AND floor) while it keeps feeding sizing at the old elevation.
    final levelCount = project.building.levelCount;
    final withWork = sheetIdsWithState(ref.read);
    final oldFloors = <String, int>{
      for (final s in state.sheets)
        if (live.contains(s.id) && withWork.contains(s.id))
          s.id: state.floorFor(s.id, levelCount),
    };
    final discards = orphaned.isNotEmpty || survivingCalibrated.isNotEmpty;
    final previewFloors = SheetsState(sheets: sheets);
    final carry = <String, int>{
      for (final e in oldFloors.entries)
        if (previewFloors.floorFor(e.key, levelCount) != e.value)
          e.key: e.value,
    };
    final records = discards || carry.isNotEmpty;
    if (records) {
      ref
          .read(structuralHistoryProvider.notifier)
          .recordSheetMappingChange(project: true);
    }
    loadSheets(sheets);
    if (carry.isNotEmpty) {
      state = state.copyWith(sheetFloors: {...state.sheetFloors, ...carry});
    }
    if (!records) return;
    _rehomeGhostNodes();
    if (!discards) return;
    final net = ref.read(networkControllerProvider).network;
    final gone = <String>{
      for (final n in net.nodes)
        if (!live.contains(n.sheetId)) n.id,
    };
    if (gone.isNotEmpty) {
      ref.read(networkControllerProvider.notifier).restoreNetwork(Network(
            nodes: [
              for (final n in net.nodes)
                if (!gone.contains(n.id)) n,
            ],
            edges: [
              for (final e in net.edges)
                if (!gone.contains(e.fromId) && !gone.contains(e.toId)) e,
            ],
          ));
    }
    pruneWorkOnSheets(ref.read, (id) => !live.contains(id));
    final projectCtrl = ref.read(projectControllerProvider.notifier);
    for (final id in survivingCalibrated) {
      projectCtrl.markCalibrationStale(id);
    }
  }
}

final sheetsControllerProvider =
    NotifierProvider<SheetsController, SheetsState>(SheetsController.new);

/// The sheets state with VIEWPORT churn filtered out (drafting-feel perf):
/// every pan / zoom frame writes [SheetsState.viewports], so a consumer that
/// watched the whole [sheetsControllerProvider] for the sheet list / current
/// sheet / floor mapping re-ran on every frame (the Design-Issues fan-in alone
/// cost ~60 ms per pan frame on a 30-storey building). This provider notifies
/// only when the sheet list, the current index or the sheet → floor mapping
/// changes. Its [SheetsState.viewports] may lag the live view — read the live
/// viewport through [sheetViewportProvider] instead.
final sheetsContentProvider = Provider<SheetsState>((ref) {
  ref.watch(sheetsControllerProvider
      .select((s) => (s.sheets, s.currentIndex, s.sheetFloors)));
  return ref.read(sheetsControllerProvider);
});

/// The live pan / zoom of ONE sheet (null until it has been framed). The
/// fine-grained channel the canvas overlays map screen <-> world through, so a
/// pan frame rebuilds only the viewport-dependent overlays, never the whole
/// workspace.
final sheetViewportProvider =
    Provider.family<ViewportTransform?, String>((ref, sheetId) => ref.watch(
        sheetsControllerProvider.select((s) => s.viewportFor(sheetId))));
