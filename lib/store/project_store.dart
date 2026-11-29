import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mechx_engine/geometry/building.dart';
import 'package:mechx_engine/geometry/dxf_drawing.dart' show dxfUnitMetres;
import 'package:mechx_engine/geometry/scale_calibration.dart';
import 'package:mechx_engine/geometry/structural_grid.dart' show GridTransfer;
import 'package:mechx_engine/units.dart';

import 'floor_remap.dart';
import 'history_store.dart';
import 'models/sheet.dart';
import 'network_store.dart';
import 'sheets_store.dart';

/// Editable project: name, the building's [floors] (the source of truth for
/// riser/vertical length, §10), and per-sheet [calibrations] (px → real length,
/// §10 horizontal length). Sizing reads elevations + calibration from here.
@immutable
class ProjectState {
  final String name;
  final List<Floor> floors; // lowest first
  final Map<String, ScaleCalibration> calibrations; // by sheet id

  /// J1 — sheet ids whose calibration is STALE: the sheet's plan source was
  /// swapped (`SheetsController.replaceSheetSource`, the "Replace plan…"
  /// revision workflow) while an existing calibration survived — it may no
  /// longer match the revised plan's DPI/plot scale/title block. Cleared by
  /// re-calibrating ([ProjectController.setCalibration]) or the explicit
  /// "Scale confirmed" action ([ProjectController.confirmCalibration]).
  /// Additive; tolerant round-trip in `.mechx` (absent ⇒ empty).
  final Set<String> staleCalibrations;

  /// Index of the GROUND floor in [floors] — the elevation datum (its surface
  /// reads 0.0; basements below it are negative, upper floors positive). Default
  /// 0 (the lowest floor is ground) ⇒ elevations measured from the bottom, as
  /// before basements existed. Kept in `[0, floors.length)`; round-trips
  /// additively in `.mechx` (absent ⇒ 0, byte-identical).
  final int groundIndex;

  /// F8 — the project's mounting-height assumptions (how far a distribution main
  /// hangs below the slab above; how high a fixture connection sits above its
  /// own floor). They turn a node's floor + role into a TRUE elevation (§10), so
  /// they shape every riser length and static lift — a real per-project input,
  /// not a hard-coded engine constant. Defaults to the engine's own
  /// `MountingHeights()` (0.3 / 1.1 m) ⇒ an untouched project is unchanged, and
  /// they round-trip additively in `.mechx`.
  final MountingHeights mounting;

  const ProjectState({
    required this.name,
    required this.floors,
    this.calibrations = const {},
    this.staleCalibrations = const {},
    this.groundIndex = 0,
    this.mounting = const MountingHeights(),
  });

  BuildingLevels get building =>
      BuildingLevels(floors, groundIndex: groundIndex);

  ScaleCalibration? calibrationFor(String sheetId) => calibrations[sheetId];

  /// J1 — whether [sheetId]'s calibration needs re-verification since its
  /// plan was last replaced.
  bool isCalibrationStale(String sheetId) =>
      staleCalibrations.contains(sheetId);

  /// Sheet ids in [candidates] that carry NO calibration yet (optionally
  /// excluding the source sheet). The SAFE default target set for "apply scale
  /// to all sheets" (D2) — stamping these overwrites nothing.
  Set<String> uncalibratedAmong(Iterable<String> candidates, {String? exclude}) {
    final out = <String>{};
    for (final id in candidates) {
      if (id == exclude) continue;
      if (!calibrations.containsKey(id)) out.add(id);
    }
    return out;
  }

  /// Sheet ids in [candidates] that already carry a calibration DIFFERENT from
  /// [fromSheetId]'s (so overwriting them with the source scale needs an
  /// explicit confirm, D2). Empty when the source is uncalibrated.
  Set<String> differentlyCalibratedFrom(
      String fromSheetId, Iterable<String> candidates) {
    final source = calibrationFor(fromSheetId);
    if (source == null) return const {};
    final out = <String>{};
    for (final id in candidates) {
      if (id == fromSheetId) continue;
      final c = calibrations[id];
      if (c != null && c != source) out.add(id);
    }
    return out;
  }

  ProjectState copyWith({
    String? name,
    List<Floor>? floors,
    Map<String, ScaleCalibration>? calibrations,
    Set<String>? staleCalibrations,
    int? groundIndex,
    MountingHeights? mounting,
  }) =>
      ProjectState(
        name: name ?? this.name,
        floors: floors ?? this.floors,
        calibrations: calibrations ?? this.calibrations,
        staleCalibrations: staleCalibrations ?? this.staleCalibrations,
        groundIndex: groundIndex ?? this.groundIndex,
        mounting: mounting ?? this.mounting,
      );
}

/// The default 3-level stack a brand-new project starts with — also the
/// fallback for a document whose floor list is empty (Round 28
/// persist-undo-2-5: never the previously open project's floors).
const List<Floor> kDefaultProjectFloors = [
  Floor('Ground', Length(4.0)),
  Floor('Level 1', Length(3.5)),
  Floor('Level 2', Length(3.5)),
];

/// The storey-height band every setter clamps to (m); a loaded document is
/// clamped into it too (Round 28).
const double kMinFloorHeightM = 0.5;
const double kMaxFloorHeightM = 20.0;

class ProjectController extends Notifier<ProjectState> {
  static const double _minHeight = kMinFloorHeightM;
  static const double _maxHeight = kMaxFloorHeightM;
  // F8 — sane bounds for the two mounting heights (a main can hang from flush
  // with the slab to 1.5 m below it; a fixture connection sits between the
  // floor and head height). They bound typing, not physics.
  static const double _minCeilingDrop = 0.0;
  static const double _maxCeilingDrop = 1.5;
  static const double _minFixtureHeight = 0.0;
  static const double _maxFixtureHeight = 2.5;

  final List<ProjectState> _undo = [];
  final List<ProjectState> _redo = [];

  @override
  ProjectState build() => const ProjectState(
        name: 'Untitled project',
        floors: kDefaultProjectFloors,
      );

  bool get canUndo => _undo.isNotEmpty;
  bool get canRedo => _redo.isNotEmpty;

  /// Snapshot the current state before a mutation so it can be undone, and
  /// record the action on the global timeline (so a unified undo reverts the
  /// most-recent edit across domains, not all project edits first).
  void _snapshot() {
    _undo.add(state);
    if (_undo.length > 200) _undo.removeAt(0);
    _redo.clear();
    ref.read(historyProvider.notifier).record(UndoDomain.project);
  }

  void undo() {
    if (_undo.isEmpty) return;
    _redo.add(state);
    state = _undo.removeLast();
  }

  void redo() {
    if (_redo.isEmpty) return;
    _undo.add(state);
    state = _redo.removeLast();
  }

  /// Restore a captured [ProjectState] WITHOUT recording undo or touching the
  /// local snapshot stacks — the [StructuralHistoryController]'s restore path for
  /// the compound floor-stack edits ([setFloors]/[removeFloor]). Not for widgets.
  void restoreState(ProjectState snapshot) => state = snapshot;

  void setName(String name) {
    if (name == state.name) return;
    _snapshot();
    state = state.copyWith(name: name);
  }

  /// Replace the whole project (used when opening a saved document). Clears
  /// history — an opened document is a fresh baseline.
  void load({
    required String name,
    required List<Floor> floors,
    required Map<String, ScaleCalibration> calibrations,
    Set<String> staleCalibrations = const {},
    int groundIndex = 0,
    MountingHeights mounting = const MountingHeights(),
  }) {
    _undo.clear();
    _redo.clear();
    // Round 28 (persist-undo-2-5) — a damaged (empty) floor list falls back
    // to the DEFAULT stack, never the previously open project's floors (the
    // same file used to load different elevations depending on what was open
    // before), and every height is clamped into the setter band (a negative
    // storey put the floor above below the one beneath it).
    final f = floors.isEmpty
        ? kDefaultProjectFloors
        : [
            for (final fl in floors)
              Floor(
                fl.name,
                Length(fl.height.meters.isFinite && fl.height.meters > 0
                    ? fl.height.meters.clamp(_minHeight, _maxHeight).toDouble()
                    : 3.5),
              ),
          ];
    state = ProjectState(
      name: name,
      floors: f,
      calibrations: calibrations,
      staleCalibrations: staleCalibrations,
      groundIndex: groundIndex.clamp(0, f.length - 1),
      // F8 — absent on an older document ⇒ the engine defaults, so an opened
      // pre-F8 project keeps exactly the elevations it was designed with.
      mounting: mounting,
    );
  }

  /// F8 — set how far a horizontal distribution main hangs below the slab above
  /// (m). Clamped to a sane build range; one undo step, like any other project
  /// input. A no-op when the value is unchanged (so a stepper held at its limit
  /// doesn't pile up empty undo entries).
  void setCeilingDrop(double meters) {
    final m = meters.clamp(_minCeilingDrop, _maxCeilingDrop).toDouble();
    if (m == state.mounting.ceilingDrop.meters) return;
    _snapshot();
    state =
        state.copyWith(mounting: state.mounting.copyWith(ceilingDrop: Length(m)));
  }

  /// F8 — set the height of a fixture connection above its own floor surface
  /// (m). Clamped; one undo step; no-op when unchanged.
  void setFixtureHeight(double meters) {
    final m = meters.clamp(_minFixtureHeight, _maxFixtureHeight).toDouble();
    if (m == state.mounting.fixtureHeight.meters) return;
    _snapshot();
    state = state.copyWith(
        mounting: state.mounting.copyWith(fixtureHeight: Length(m)));
  }

  void addFloor() {
    _snapshot();
    final next = Floor('Level ${state.floors.length}', const Length(3.5));
    state = state.copyWith(floors: [...state.floors, next]);
  }

  /// Add [count] typical levels on TOP of the stack in ONE structural undo step
  /// (the consolidated "Add on top"). The ground datum is unchanged and no drawn
  /// node moves — the stack only grows upward. New levels are numbered from the
  /// current top-above-ground ("Level N"). No-op for count <= 0.
  void addFloorsOnTop(int count, double heightM) {
    if (count <= 0) return;
    final h = Length(heightM.clamp(_minHeight, _maxHeight).toDouble());
    // Level number above ground: Ground is "Level 0", so the next number is the
    // count of floors from ground up (== floors.length − groundIndex). With no
    // basement this is floors.length (byte-identical to the old bulk-add name).
    final base = state.floors.length - state.groundIndex;
    final added = [
      for (var k = 0; k < count; k++) Floor('Level ${base + k}', h),
    ];
    ref
        .read(structuralHistoryProvider.notifier)
        .recordFloorStackChange(sheets: true);
    final oldLevels = state.floors.length;
    state = state.copyWith(floors: [...state.floors, ...added]);
    // Round 9 (mech-store-fuzz-1) — a sheet sitting on its rail position was
    // CLAMPED to the old top floor; growing the stack would re-map it upward
    // while its drawn work kept the old index (vanishing from its own plan,
    // sizing at the wrong elevation). Pin it where its work is.
    _pinSheetFloors(oldLevels);
    ref.read(networkControllerProvider.notifier).remapNodesForFloorChange(
          levelCount: state.floors.length,
          record: false,
        );
  }

  /// Add [count] BASEMENT levels below the ground floor in ONE structural undo
  /// step: [count] new floors are inserted at the BOTTOM of the stack, the
  /// ground datum shifts up by [count] (so the ground keeps reading elevation
  /// 0.0 and the new levels read NEGATIVE), and every drawn node shifts up
  /// [count] floors to stay on its own physical level. Named "Basement N",
  /// counting DOWN from the ground (the deepest gets the largest N). No-op for
  /// count <= 0.
  void addBasement(int count, double heightM) {
    if (count <= 0) return;
    final h = Length(heightM.clamp(_minHeight, _maxHeight).toDouble());
    final existing = state.groundIndex; // basements already below ground
    // Lowest first: the deepest new basement (largest number) leads the list.
    final added = [
      for (var k = 0; k < count; k++)
        Floor('Basement ${existing + count - k}', h),
    ];
    ref
        .read(structuralHistoryProvider.notifier)
        .recordFloorStackChange(sheets: true);
    final oldLevels = state.floors.length;
    state = state.copyWith(
      floors: [...added, ...state.floors],
      groundIndex: state.groundIndex + count,
    );
    _remapSheetFloors(oldLevels, insertedIndex: 0, insertedCount: count);
    ref.read(networkControllerProvider.notifier).remapNodesForFloorChange(
          levelCount: state.floors.length,
          insertedIndex: 0,
          insertedCount: count,
          record: false,
        );
    // Rooms / tanks / measurements / electrical placements shift with the
    // drawn work, inside the same structural snapshot.
    final levels = state.floors.length;
    remapFloorPlacedWork(
        ref.read,
        (_, fi) => shiftFloorIndex(fi,
            levelCount: levels, insertedIndex: 0, insertedCount: count));
  }

  /// Replace the whole floor stack in ONE undo step (used by project templates /
  /// smart defaults to prefill a building's levels). A no-op for an empty list —
  /// a building must always have at least one floor.
  ///
  /// The floor swap AND the drawn-node floor-index remap are recorded as a
  /// SINGLE [UndoDomain.structural] entry (via [structuralHistoryProvider]) so
  /// one Ctrl+Z restores BOTH the stack and every node's floor together — never
  /// the torn state where nodes are remapped against a still-changed stack. The
  /// remap keeps drawn work in range (a template with fewer floors than the
  /// drawing can't strand nodes above the new top); it is byte-identical for an
  /// empty network or a stack that only grew.
  void setFloors(List<Floor> floors) {
    if (floors.isEmpty) return;
    // Round 9 (mech-store-fuzz-8) — re-applying the identical stack is a no-op,
    // not a phantom undo step that also marks the project edited.
    if (state.groundIndex == 0 && _sameFloors(floors, state.floors)) return;
    ref
        .read(structuralHistoryProvider.notifier)
        .recordFloorStackChange(sheets: true);
    // Round 9 (mech-store-fuzz-4) — a stack with FEWER floors drops the top
    // floors exactly as [removeFloor] does (C2): the work drawn ON a dropped
    // floor is deleted with it (callers count it with
    // [NetworkController.elementsAboveFloor] and CONFIRM first), instead of
    // being clamped onto the new top floor — which fused two floors' work at
    // one elevation and collapsed every riser between them to zero length.
    // Removing the TOP index shifts nothing below it, so each step is a pure
    // delete; sheets on a dropped floor fall to the floor below.
    for (var idx = state.floors.length - 1; idx >= floors.length; idx--) {
      state = state.copyWith(
        floors: state.floors.sublist(0, idx),
        groundIndex: state.groundIndex.clamp(0, idx - 1),
      );
      _remapSheetFloors(idx + 1, removedIndex: idx);
      ref.read(networkControllerProvider.notifier).remapNodesForFloorChange(
            levelCount: idx,
            removedIndex: idx,
            record: false,
          );
      final levels = idx;
      final removed = idx;
      remapFloorPlacedWork(
          ref.read,
          (_, fi) => shiftFloorIndex(fi,
              levelCount: levels, removedIndex: removed));
    }
    final oldLevels = state.floors.length;
    // A wholesale replace (template / sample / opened doc) is a fresh building —
    // reset the ground datum to the bottom (no basements). Callers that keep a
    // basement stack use [addFloorsOnTop] / [addBasement] instead.
    state = state.copyWith(floors: List<Floor>.from(floors), groundIndex: 0);
    // Round 9 (mech-store-fuzz-1) — a growing stack must not re-map clamped
    // sheets away from their drawn work.
    _pinSheetFloors(oldLevels);
    ref.read(networkControllerProvider.notifier).remapNodesForFloorChange(
          levelCount: state.floors.length,
          record: false,
        );
    final levels = state.floors.length;
    remapFloorPlacedWork(
        ref.read, (_, fi) => shiftFloorIndex(fi, levelCount: levels));
  }

  static bool _sameFloors(List<Floor> a, List<Floor> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  /// Round 9 (mech-store-fuzz-1) — after the stack grew from [oldLevelCount]
  /// to the current size, PIN every sheet whose effective floor would change
  /// (a rail-positional sheet that was clamped to the old top floor) as an
  /// explicit mapping at its OLD floor, so the canvas (which filters on
  /// sheetId AND floorIndex) keeps showing the work drawn on it and that work
  /// keeps its elevation. Sheets whose floor does not move are untouched (no
  /// spurious explicit entries). No undo entry — the caller's structural
  /// snapshot captured the sheets. No sheets ⇒ no-op.
  ///
  /// Round 33 (engineer-walkthrough-sheet-floors-pinned-on-stack-growth) — only
  /// a sheet carrying WORK ([sheetIdsWithWork]) is pinned: an EMPTY sheet keeps
  /// its rail-positional mapping, so importing a 5-page set onto a 3-level
  /// project and then adding levels maps pages 4-5 onto the new floors 4-5
  /// (it used to pin them all onto the old top floor).
  void _pinSheetFloors(int oldLevelCount) {
    final sheets = ref.read(sheetsControllerProvider);
    if (sheets.sheets.isEmpty) return;
    final levels = state.floors.length;
    final next = Map<String, int>.from(sheets.sheetFloors);
    final withWork = sheetIdsWithWork(ref.read);
    var changed = false;
    for (final sheet in sheets.sheets) {
      final old = sheets.floorFor(sheet.id, oldLevelCount);
      final now = sheets.floorFor(sheet.id, levels);
      if (old != now && withWork.contains(sheet.id)) {
        next[sheet.id] = old;
        changed = true;
      }
    }
    if (!changed) return;
    ref
        .read(sheetsControllerProvider.notifier)
        .restoreState(sheets.copyWith(sheetFloors: next));
  }

  /// Remove the floor at [index] in ONE undo step. The floor removal AND the
  /// drawn-node remap are a SINGLE [UndoDomain.structural] entry (see
  /// [setFloors]), so one Ctrl+Z restores the stack, every node's floor AND the
  /// work deleted with the floor together. Removing a MIDDLE floor shifts higher
  /// nodes down one index to keep their own physical floor (no silent
  /// re-elevation). Byte-identical remap for an empty network.
  ///
  /// C2 — the work drawn ON the removed floor is DELETED with it (nodes + every
  /// edge touching them; see [NetworkController.remapNodesForFloorChange]). It
  /// used to keep its index while the floor above slid down into that slot, so
  /// two floors' drawn work silently FUSED at the wrong elevation — in range, so
  /// no orphan check fired and nothing warned. Callers should count the affected
  /// elements with [NetworkController.elementsOnFloor] and CONFIRM before
  /// calling this (the Building page does).
  void removeFloor(int index) {
    if (index < 0 || index >= state.floors.length || state.floors.length <= 1) {
      return;
    }
    ref
        .read(structuralHistoryProvider.notifier)
        .recordFloorStackChange(sheets: true);
    final oldLevels = state.floors.length;
    final floors = [...state.floors]..removeAt(index);
    // Removing a BELOW-ground floor slides the datum down one slot so the same
    // physical floor stays "ground"; removing ground-or-above leaves the datum
    // pinned (then clamped into the shrunk range).
    final nextGround = (index < state.groundIndex
            ? state.groundIndex - 1
            : state.groundIndex)
        .clamp(0, floors.length - 1);
    state = state.copyWith(floors: floors, groundIndex: nextGround);
    _remapSheetFloors(oldLevels, removedIndex: index);
    ref.read(networkControllerProvider.notifier).remapNodesForFloorChange(
          levelCount: state.floors.length,
          removedIndex: index,
          record: false,
        );
    // Annotations ON the removed floor are deleted with it (and electrical
    // placements there un-placed); everything above drops one index.
    final levels = state.floors.length;
    remapFloorPlacedWork(
        ref.read,
        (_, fi) =>
            shiftFloorIndex(fi, levelCount: levels, removedIndex: index));
  }

  /// roundtrip-1 — a stack edit that SHIFTS existing floor indices (a basement
  /// insert, a floor removal) moves every drawn node with its physical floor;
  /// each sheet's floor mapping must move the SAME way, or the canvas (which
  /// matches sheetId AND floorIndex) and every per-sheet plan export lose the
  /// sheet's work and relabel it a storey off. Applies [shiftFloorIndex] to each
  /// sheet's effective floor (explicit override or rail position, against the
  /// PRE-edit [oldLevelCount]) and writes the result as an explicit mapping,
  /// WITHOUT a separate undo entry (the caller's structural snapshot captured
  /// the sheets). A sheet whose own floor was removed falls to the floor below
  /// (its drawn work went with the floor). No sheets ⇒ no-op.
  void _remapSheetFloors(
    int oldLevelCount, {
    int? removedIndex,
    int? insertedIndex,
    int insertedCount = 0,
  }) {
    final sheets = ref.read(sheetsControllerProvider);
    if (sheets.sheets.isEmpty) return;
    final levels = state.floors.length;
    final next = Map<String, int>.from(sheets.sheetFloors);
    var changed = false;
    for (final sheet in sheets.sheets) {
      final old = sheets.floorFor(sheet.id, oldLevelCount);
      final moved = shiftFloorIndex(old,
              levelCount: levels,
              removedIndex: removedIndex,
              insertedIndex: insertedIndex,
              insertedCount: insertedCount) ??
          (old - 1).clamp(0, levels - 1);
      if (moved != old || next.containsKey(sheet.id)) {
        if (next[sheet.id] != moved) changed = true;
        next[sheet.id] = moved;
      }
    }
    if (!changed) return;
    ref
        .read(sheetsControllerProvider.notifier)
        .restoreState(sheets.copyWith(sheetFloors: next));
  }

  void renameFloor(int index, String name) {
    if (index < 0 || index >= state.floors.length) return;
    _snapshot();
    final floors = [...state.floors];
    floors[index] = floors[index].copyWith(name: name);
    state = state.copyWith(floors: floors);
  }

  void setFloorHeight(int index, Length height) {
    if (index < 0 || index >= state.floors.length) return;
    _snapshot();
    final clamped =
        height.meters.clamp(_minHeight, _maxHeight).toDouble();
    final floors = [...state.floors];
    floors[index] = floors[index].copyWith(height: Length(clamped));
    state = state.copyWith(floors: floors);
  }

  /// Adjust a floor's height by [deltaMeters] (clamped to a sane range).
  void nudgeFloorHeight(int index, double deltaMeters) {
    if (index < 0 || index >= state.floors.length) return;
    setFloorHeight(index, Length(state.floors[index].height.meters + deltaMeters));
  }

  void setCalibration(String sheetId, ScaleCalibration calibration) {
    // Round 10 — the single calibration chokepoint refuses a non-finite or
    // non-positive scale: an Infinity/NaN metres-per-pixel turns every run
    // length on the sheet non-finite and makes the project unsaveable (the
    // JSON encoder rejects non-finite doubles).
    final mpp = calibration.metersPerPixel;
    if (!mpp.isFinite || !(mpp > 0)) return;
    // Round 9 (mech-store-fuzz-8) — re-applying the same, non-stale scale is a
    // no-op (no phantom undo step, no dirty flag).
    if (state.calibrations[sheetId] == calibration &&
        !state.staleCalibrations.contains(sheetId)) {
      return;
    }
    _snapshot();
    final next = Map<String, ScaleCalibration>.from(state.calibrations)
      ..[sheetId] = calibration;
    // J1: an explicit (re-)calibration IS the re-verification — clear any
    // stale flag the sheet was carrying.
    final nextStale = state.staleCalibrations.contains(sheetId)
        ? (Set<String>.from(state.staleCalibrations)..remove(sheetId))
        : state.staleCalibrations;
    state = state.copyWith(calibrations: next, staleCalibrations: nextStale);
  }

  /// J1 — flag [sheetId]'s calibration STALE: its plan source was just
  /// replaced (`SheetsController.replaceSheetSource`) while an existing
  /// calibration survived (calibration is keyed by sheet id, so it silently
  /// carries over to the revised plan). A no-op when the sheet has no
  /// calibration yet (already surfaced as "not calibrated") or is already
  /// flagged. Not undoable — a bookkeeping flag alongside the (also
  /// not-undoable) source swap itself.
  void markCalibrationStale(String sheetId) {
    if (!state.calibrations.containsKey(sheetId)) return;
    if (state.staleCalibrations.contains(sheetId)) return;
    state = state.copyWith(
        staleCalibrations: {...state.staleCalibrations, sheetId});
  }

  /// Drop every calibration (and stale flag) whose sheet id satisfies
  /// [isGone], WITHOUT recording undo — a removed / replaced sheet must not
  /// leave its scale behind for a later sheet that reuses its id (import ids
  /// are filename-derived `stem#i`, so a re-import of a same-named revised plan
  /// would otherwise inherit the OLD scale with no stale flag). Called from
  /// compound sheet edits whose structural snapshot already captured the
  /// project, so undo restores the scale. No-op when nothing matches.
  void dropCalibrationsWhere(bool Function(String sheetId) isGone) {
    if (!state.calibrations.keys.any(isGone) &&
        !state.staleCalibrations.any(isGone)) {
      return;
    }
    final next = Map<String, ScaleCalibration>.from(state.calibrations)
      ..removeWhere((id, _) => isGone(id));
    final nextStale = Set<String>.from(state.staleCalibrations)
      ..removeWhere(isGone);
    state = state.copyWith(calibrations: next, staleCalibrations: nextStale);
  }

  /// J1 — clear [sheetId]'s stale-calibration flag WITHOUT changing its
  /// scale: the "Scale confirmed" action for an engineer who checked the
  /// replaced plan and confirmed the old scale still holds. Not undoable,
  /// like [markCalibrationStale].
  void confirmCalibration(String sheetId) {
    if (!state.staleCalibrations.contains(sheetId)) return;
    final next = Set<String>.from(state.staleCalibrations)..remove(sheetId);
    state = state.copyWith(staleCalibrations: next);
  }

  /// Copy [fromSheetId]'s calibration onto the [toSheetIds] sheets, as ONE undo
  /// step — a per-sheet calibration QoL shortcut (one sheet measured ⇒ apply
  /// that scale to others). [toSheetIds] is the set of sheets to stamp (the
  /// caller passes the live sheet ids, since the sheet list lives in
  /// `SheetsState`, not here); when null it falls back to every sheet that
  /// already has a calibration.
  ///
  /// Returns the number of OTHER sheets whose scale actually changed (so the UI
  /// can report "Scale applied to N sheets", D2). No-op — returning 0, recording
  /// nothing — when the source is uncalibrated or nothing would change (so the
  /// caller can default to the safe uncalibrated-only target set and confirm
  /// before overwriting a differing scale; see [uncalibratedAmong] /
  /// [differentlyCalibratedFrom]).
  ///
  /// Round 24 (import-2-1) — with [sheets] (id → [Sheet]) the scale is
  /// TRANSFERRED per target through [transferCalibration]: a DXF sheet's pixel
  /// is file-specific (each DXF is normalised so its longest extent is
  /// `kDxfTargetExtent`), so a DXF → DXF copy is rescaled by the two content
  /// frames, a PDF → PDF copy stays verbatim, and a mixed PDF ↔ DXF (or a DXF
  /// with no recorded frame) is SKIPPED — its id added to [skippedOut] so the
  /// caller can say so. Without [sheets] every target takes the figure
  /// verbatim (legacy behaviour).
  int applyCalibrationToAllSheets(
    String fromSheetId, {
    Set<String>? toSheetIds,
    Map<String, Sheet> sheets = const {},
    Set<String>? skippedOut,
  }) {
    final source = state.calibrationFor(fromSheetId);
    if (source == null) return 0;
    final targets = toSheetIds ?? state.calibrations.keys.toSet();
    final next = Map<String, ScaleCalibration>.from(state.calibrations);
    // J1: a freshly-stamped calibration is a re-verification too — clear any
    // stale flag on a sheet this actually changes.
    final nextStale = Set<String>.from(state.staleCalibrations);
    final fromSheet = sheets[fromSheetId];
    var changed = 0;
    for (final id in targets) {
      if (id == fromSheetId) continue;
      ScaleCalibration? cal = source;
      if (sheets.isNotEmpty) {
        final to = sheets[id];
        cal = (fromSheet == null || to == null)
            ? null
            : transferCalibration(source, from: fromSheet, to: to);
        if (cal == null) {
          skippedOut?.add(id);
          continue;
        }
      }
      if (next[id] == cal) continue; // already this scale — no change
      next[id] = cal;
      nextStale.remove(id);
      changed++;
    }
    if (changed == 0) return 0;
    _snapshot();
    state = state.copyWith(calibrations: next, staleCalibrations: nextStale);
    return changed;
  }
}

final projectControllerProvider =
    NotifierProvider<ProjectController, ProjectState>(ProjectController.new);

/// F8 — the project's live [MountingHeights], as a provider every consumer can
/// watch instead of constructing `const MountingHeights()` at the call site.
/// Derived (read-only): the project state owns the value; this is the ONE place
/// a widget/store reads it from, so the role-aware node elevations, the riser
/// lengths and the report's design-basis rows can never disagree.
final mountingProvider = Provider<MountingHeights>(
    (ref) => ref.watch(projectControllerProvider).mounting);

/// Round 24 (import-2-1) — the scale [source] (measured on sheet [from])
/// expressed on sheet [to], or null when it cannot be transferred honestly:
///   * PDF / placeholder → PDF / placeholder: verbatim (both pixels are page
///     points — the long-standing 'same plot scale' assumption);
///   * DXF → DXF with both import frames known: `mpp_to = mpp_from ×
///     k_from / k_to`, k = content px per DXF world unit (each DXF is
///     normalised to its own extent, so the same CAD drawing unit maps to a
///     different pixel). Round 33 (import-robustness-2-1): when BOTH files
///     declare a `$INSUNITS` drawing unit the scale is converted between them
///     (`× u_to / u_from`, u = metres per drawing unit — a metre DXF beside
///     a millimetre one is no longer 1000× off); when exactly ONE declares a
///     unit the transfer is refused (null). With neither declared both files
///     are assumed to share the unit (mm on an architectural plan) — unless
///     their content frames differ WILDLY (Round 33 r2: one drawing's world
///     extent >= [kUnitlessFrameRatioLimit] × the other's, the signature of a
///     metre file beside a millimetre one), which is refused rather than
///     guessed. // VERIFY
///   * anything mixed (PDF ↔ DXF), or a DXF without a recorded frame: null.
/// Round 33 r2 (import-robustness-2-1) — the world-extent ratio between two
/// UNITLESS DXF sheets at or beyond which [transferCalibration] refuses to
/// assume a shared drawing unit: a metre file beside a millimetre one differs
/// 1000×, metre / centimetre 100×, foot / mm ~305×, while two floors of one
/// plan (or a plan beside a part plan) stay well inside 100×. A heuristic
/// boundary, `// VERIFY notAnSniClause` — never a unit claim.
const double kUnitlessFrameRatioLimit = 100.0;

ScaleCalibration? transferCalibration(
  ScaleCalibration source, {
  required Sheet from,
  required Sheet to,
}) {
  final fromDxf = from.dxfPath != null, toDxf = to.dxfPath != null;
  if (!fromDxf && !toDxf) return source;
  if (fromDxf != toDxf) return null;
  final pair = _dxfPair(from, to);
  if (pair == null) return null;
  final mpp =
      source.metersPerPixel * pair.kFrom / pair.kTo * pair.unitRatio;
  if (!mpp.isFinite || mpp <= 0) return null;
  return ScaleCalibration(mpp);
}

/// The ONE test for "these two DXF sheets can be related through their import
/// frames" — shared by [transferCalibration] and [gridTransferBetween], so a
/// scale and a grid are never transferred under different rules. Returns the
/// two content-px-per-world-unit factors and `unitRatio` = metres per drawing
/// unit of [to] over that of [from] (1 when neither declares a unit), or null
/// when the pair is refused: a missing frame, exactly one declared
/// `$INSUNITS`, or two unitless frames whose extents differ by
/// [kUnitlessFrameRatioLimit] or more.
({double kFrom, double kTo, double unitRatio})? _dxfPair(Sheet from, Sheet to) {
  final kFrom = from.dxfContentPerWorld, kTo = to.dxfContentPerWorld;
  if (kFrom == null || kTo == null) return null;
  final uFrom = dxfUnitMetres(from.dxfInsUnits ?? 0);
  final uTo = dxfUnitMetres(to.dxfInsUnits ?? 0);
  if ((uFrom == null) != (uTo == null)) return null;
  if (uFrom == null && uTo == null) {
    // k = content px per world unit, so kFrom / kTo is the ratio of the two
    // drawings' world extents (to / from) — 1000 for m beside mm.
    final frameRatio = kFrom / kTo;
    if (!frameRatio.isFinite ||
        frameRatio <= 0 ||
        frameRatio >= kUnitlessFrameRatioLimit ||
        frameRatio <= 1 / kUnitlessFrameRatioLimit) {
      return null;
    }
  }
  final unitRatio = (uFrom != null && uTo != null) ? uTo / uFrom : 1.0;
  return (kFrom: kFrom, kTo: kTo, unitRatio: unitRatio);
}

/// Consultant-draft round K — the map that carries a structural grid from
/// sheet [from] to sheet [to] (`target px = source px x scale + offset`), or
/// null when there is no honest one. `registered` says the two sheets share a
/// frame, so the copied grid lands exactly; false means it was only SCALED
/// about the pixel origin and may need 'Move grid'.
///
///  (a) the same source file and page (a sheet's own duplicate): identity;
///  (b) two DXF sheets that pass the [transferCalibration] pair test: source
///      px -> CAD world -> target px through each sheet's import frame — the
///      mapping the canvas draws with (`ui/canvas/dxf_sheet_page.dart`:
///      `x' = (x - minX) k`, `y' = (maxY - y) k`), a declared drawing unit
///      converted between the files. Floors sharing one CAD origin register
///      exactly;
///  (c) otherwise, both sheets calibrated: scale by `mppFrom / mppTo` about
///      the pixel origin (the real spacing is right, the origin is not known);
///  (d) anything else: null.
({GridTransfer transfer, bool registered})? gridTransferBetween(
  Sheet from,
  Sheet to,
  ScaleCalibration? calFrom,
  ScaleCalibration? calTo,
) {
  final fa = from.dxfFrame, fb = to.dxfFrame;
  final sameFrame = (fa == null && fb == null) ||
      (fa != null &&
          fb != null &&
          fa.minX == fb.minX &&
          fa.minY == fb.minY &&
          fa.maxX == fb.maxX &&
          fa.maxY == fb.maxY);
  final sameSource = !from.isPlaceholder &&
      from.pdfPath == to.pdfPath &&
      from.dxfPath == to.dxfPath &&
      from.pageIndex == to.pageIndex &&
      from.sizePx == to.sizePx &&
      sameFrame;
  if (sameSource) {
    return (transfer: GridTransfer.identity, registered: true);
  }
  if (from.dxfPath != null && to.dxfPath != null) {
    final pair = _dxfPair(from, to);
    final fF = from.dxfFrame, fT = to.dxfFrame;
    if (pair != null && fF != null && fT != null) {
      // World coordinate of the target file per world coordinate of the
      // source file: metres per source unit over metres per target unit.
      final r = 1 / pair.unitRatio;
      final scale = r * pair.kTo / pair.kFrom;
      final t = GridTransfer(
        scaleX: scale,
        offsetX: (fF.minX * r - fT.minX) * pair.kTo,
        scaleY: scale,
        offsetY: (fT.maxY - fF.maxY * r) * pair.kTo,
      );
      if (scale.isFinite &&
          scale > 0 &&
          t.offsetX.isFinite &&
          t.offsetY.isFinite) {
        return (transfer: t, registered: true);
      }
    }
  }
  if (calFrom != null && calTo != null) {
    final scale = calFrom.metersPerPixel / calTo.metersPerPixel;
    if (scale.isFinite && scale > 0) {
      return (
        transfer: GridTransfer(scaleX: scale, scaleY: scale),
        registered: false,
      );
    }
  }
  return null;
}
