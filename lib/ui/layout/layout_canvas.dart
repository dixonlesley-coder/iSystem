/// The UNIFIED Layout canvas — the convergence piece. ONE pannable/zoomable PDF
/// sheet (the shared substrate), with the plumbing, HVAC and electrical
/// disciplines drawn as LAYERS on it. A layer switcher picks the ACTIVE
/// (editable) discipline; the others render faded for coordination (or are
/// hidden when toggled off).
///
/// "Same PDF, work on it at different layers": the active discipline's overlays
/// are interactive (the mechanical drawing/selection/drop overlays scoped to its
/// services, or the electrical palette-drop + drag-to-place); the faded layers
/// are display-only.
///
/// It REUSES the mechanical [CanvasView] + sheet content + the mechanical
/// overlays (driving the shared `sheetsControllerProvider` viewport, so the
/// electrical layer rides the SAME pan/zoom), and the electrical-on-PDF
/// rendering ([ElectricalLayoutLayer]). The electrical edit overlays (the
/// circuit inspector + context menus) are hosted here, mirroring the standalone
/// electrical view.
///
/// Styled with MechXTheme — no Material.
library;

import 'dart:async';

import 'package:flutter/gestures.dart'
    show
        HitTestResult,
        kDoubleTapTimeout,
        kMiddleMouseButton,
        PointerHoverEvent,
        PointerScrollEvent,
        PointerSignalEvent;
import 'package:flutter/rendering.dart' show RenderEditable;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mechx_engine/electrical/load_kind.dart';
import 'package:mechx_engine/geometry/dxf_drawing.dart' show DxfBounds;
import 'package:mechx_engine/network/network.dart' show EdgeKind, Network;

import '../../data/app_settings.dart';
import '../../store/annotation_store.dart';
import '../../store/canvas_modes.dart';
import '../../store/grid_tool_store.dart';
import '../../store/base_point_command_store.dart';
import '../../store/app_state.dart';
import '../../store/calibration_store.dart';
import '../../store/electrical_focus_store.dart';
import '../../store/electrical_store.dart';
import '../../store/history_store.dart';
import '../../store/inspector_store.dart';
import '../../store/layer_store.dart';
import '../../store/network_store.dart';
import '../../store/project_store.dart';
import '../../store/sample_project.dart';
import '../../store/selection_scope.dart';
import '../../store/selection_store.dart';
import '../../store/models/sheet.dart';
import '../../store/sheets_store.dart';
import '../../store/sizing_store.dart' show sizingProvider;
import '../../store/smart_input_store.dart';
import '../../store/snap_settings_store.dart';
import '../../store/solve_store.dart';
import '../canvas/base_point_overlay.dart';
import '../canvas/calibration_overlay.dart';
import '../canvas/canvas_grid.dart' show calibratedGridWorldStep;
import '../canvas/canvas_minimap.dart';
import '../canvas/canvas_tool_cluster.dart';
import '../canvas/canvas_view.dart';
import '../canvas/text_entry_guard.dart';
import '../canvas/drawing_overlay.dart';
import '../canvas/drop_overlay.dart';
import '../canvas/floor_index.dart';
import '../canvas/edge_context_menu.dart'
    show matchPropertiesArmedProvider, trimExtendArmedProvider;
import '../canvas/heatmap_layer.dart';
import '../canvas/measurement_overlay.dart';
import '../canvas/mode_pill.dart';
import '../canvas/grid_overlay.dart';
import '../canvas/reference_line_overlay.dart';
import '../canvas/segment_palette.dart' show armedPlacementProvider;
import '../canvas/smart_input_bar.dart';
import '../canvas/tank_overlay.dart';
import '../canvas/room_overlay.dart';
import '../canvas/network_layer.dart';
import '../canvas/selection_overlay.dart';
import '../canvas/straighten_preview_overlay.dart';
import '../canvas/service_style.dart' show serviceLabel;
import '../canvas/sheet_canvas.dart' show sheetContentBuilderProvider;
import '../canvas/viewport.dart';
import '../canvas/zoom_controls.dart';
import '../electrical/electrical_inspector.dart';
// The panel/circuit menu ACTION helpers, deliberately shared with the standalone
// electrical workspace so the Layout menus can never drift from it.
import '../format/scale_format.dart' show formatScaleShort;
import '../electrical/electrical_view.dart'
    show
        feedingPanelLabel,
        feedPanelFrom,
        pinPanelPhasesTo,
        unplaceCircuitLoad;
import 'service_legend_chip.dart';
import '../strings/app_strings.dart';
import '../strings/plural.dart';
import '../theme/design_tokens.dart';
import '../theme/mechx_theme.dart';
import '../shell/project_io.dart';
import '../shell/templates_dialog.dart';
import '../widgets/canvas_guide_popover.dart';
import '../widgets/mechx_button.dart';
import '../widgets/mechx_empty_state_card.dart';
import 'electrical_layer.dart';
import 'first_run_guide.dart';
import 'layer_switcher.dart';

/// The Layout canvas's per-sheet content cache key — every field the sheet's
/// content widget renders from (Round 24 r2: a DXF -> DXF replace changes the
/// key, so the new plan paints without a remount).
@visibleForTesting
String layoutContentCacheKey(Sheet sheet) {
  String f(DxfBounds? b) =>
      b == null ? '-' : '${b.minX},${b.minY},${b.maxX},${b.maxY}';
  return '${sheet.id}:${sheet.pageIndex}:${sheet.pdfPath}:${sheet.dxfPath}:'
      '${sheet.sizePx.width}x${sheet.sizePx.height}:'
      '${f(sheet.dxfFrame)}:${f(sheet.dxfLiveFrameAck)}';
}

/// The unified Layout workspace: a top bar (layer switcher + sheet/floor
/// selector) over the shared-substrate canvas, with the electrical edit overlays
/// hosted on top.
class LayoutCanvas extends ConsumerStatefulWidget {
  const LayoutCanvas({super.key});

  @override
  ConsumerState<LayoutCanvas> createState() => _LayoutCanvasState();
}

class _LayoutCanvasState extends ConsumerState<LayoutCanvas> {
  /// H1 — the smart input bar's handle: the key handler forwards the drafting
  /// characters to it while a run is pending (and asks it whether anything is
  /// typed before treating Enter / Space / Backspace as RUN actions).
  final GlobalKey<SmartInputBarState> _smartBarKey =
      GlobalKey<SmartInputBarState>();

  /// Whether the persistent "(?) Canvas guide" popover is open. Transient UI
  /// chrome — never persisted; the (?) button is a small edge affordance, so the
  /// idle canvas stays byte-identical.
  bool _showGuide = false;
  void toggleGuide() => setState(() => _showGuide = !_showGuide);
  void closeGuide() => setState(() => _showGuide = false);

  /// The electrical circuit/panel open in a context menu (the on-canvas
  /// popover). The circuit / panel EDITOR itself is no longer a floating drawer
  /// here (C1): a double-click / menu Edit routes through
  /// [electricalInspectorTargetProvider], so the SHARED inspector column shows
  /// the editor inline (like the standalone electrical workspace).
  ElectricalPanelMenuTarget? _panelMenu;
  ElectricalEditTarget? _circuitMenu;
  Offset _menuAt = Offset.zero;

  /// One [CanvasView] key per sheet id (so switching sheets still resets the
  /// per-sheet viewport) — gives the on-canvas zoom controls an imperative
  /// handle to the live canvas transform.
  final Map<String, GlobalKey<CanvasViewState>> _canvasKeys = {};
  GlobalKey<CanvasViewState> canvasKeyFor(String id) =>
      _canvasKeys.putIfAbsent(id, () => GlobalKey<CanvasViewState>());

  /// A STABLE per-sheet 'Fit view' callback (P3: the selection overlay caches
  /// its layers and only rebuilds them when this identity changes).
  final Map<String, VoidCallback> _fitViewFns = {};
  VoidCallback fitViewFor(String id) => _fitViewFns.putIfAbsent(
      id, () => () => canvasKeyFor(id).currentState?.fitView());

  /// The live canvas viewport (transform + size) the [CanvasView] publishes,
  /// listened to by the on-canvas minimap (G1). A single sink for the current
  /// sheet — the minimap only ever shows the active sheet, and switching sheets
  /// re-publishes on the next frame.
  final ValueNotifier<MinimapViewport?> _minimapViewport = ValueNotifier(null);

  /// D2 — arrow-nudge COALESCING. Every arrow-key nudge used to push its own
  /// undo entry, so walking a run 10 steps across a plan ate 10 of the 200-cap
  /// stack and needed 10 Ctrl+Z presses to reverse — while a mouse DRAG of the
  /// same elements correctly collapses to one. A nudge BURST now snapshots once
  /// on its first key and coalesces every further nudge within
  /// [_kNudgeIdleWindow] of the last one into that single undo step; the burst
  /// closes on the idle timeout (or on unmount), so the next arrow key starts a
  /// fresh step. Mirrors the drag-session semantics; at rest (no arrow keys) the
  /// timer never exists, so behaviour is byte-identical.
  Timer? _nudgeIdleTimer;
  bool _nudgeBurstOpen = false;

  /// The network the burst's LAST nudge produced. If the live network is no
  /// longer identical to it, some other edit (or an undo) landed between two
  /// arrow keys, so the burst must not coalesce onto its now-stale snapshot.
  Network? _nudgeLastNetwork;

  /// How long a nudge burst stays open after the last arrow key.
  static const Duration _kNudgeIdleWindow = Duration(milliseconds: 800);

  /// Close the current nudge burst so the next arrow key snapshots again.
  void _endNudgeBurst() {
    _nudgeIdleTimer?.cancel();
    _nudgeIdleTimer = null;
    _nudgeBurstOpen = false;
    _nudgeLastNetwork = null;
  }

  @override
  void dispose() {
    _nudgeIdleTimer?.cancel();
    _minimapViewport.dispose();
    super.dispose();
  }

  // Middle-button PAN, handled here (an ancestor of the sheet's overlays) so it
  // works even though the overlays are opaque and would swallow the drag at the
  // CanvasView below. Drives the live canvas via [canvasKeyFor].
  bool _midPanning = false;
  Offset _midLast = Offset.zero;

  /// Hold-Space pan: while the space bar is held the interactive overlays
  /// ignore pointers, so a plain left-drag falls through to the CanvasView's
  /// pan (with the grab cursor) — the CAD-standard answer to "left-drag never
  /// pans with a mechanical layer active". Tracked from the canvas key handler;
  /// disengaged whenever a text-entry surface could own the space bar
  /// (drawing's smart input bar, calibration's length field, the electrical
  /// edit overlays).
  bool _spaceHeld = false;

  /// L3 — a Space press that is still a TAP (no key-repeat yet, no pointer
  /// press while held) while a run is pending: its key-up FINISHES the run
  /// (M2). Holding Space (auto-repeat) or dragging with it down pans instead.
  bool _spaceTap = false;

  void midPanDown(PointerDownEvent e, String sheetId) {
    // L3 — a pointer press while Space is held makes it a pan, not a tap.
    _spaceTap = false;
    // H5 — every press on the canvas stack hands the keyboard back to the
    // canvas (the node handles / grips above the CanvasView swallow the
    // pointer before its own focus grab), so Delete / tool keys act on the
    // drawing after clicking a node — EXCEPT a press inside a text field on
    // the canvas (the smart input bar, a run-length edit), which keeps it.
    if (!_pressHitsTextField(e)) {
      canvasKeyFor(sheetId).currentState?.requestKeyboardFocus();
    }
    if (e.buttons & kMiddleMouseButton != 0) {
      // Item 5 — a DOUBLE middle-click is AutoCAD's ZOOM EXTENTS: frame the
      // drawn network on this sheet/floor (the whole sheet when none). The
      // second press does not start a pan (a jitter would cancel the ease).
      final now = DateTime.now();
      final last = _lastMidDown;
      if (last != null &&
          now.difference(last.$1) <= kDoubleTapTimeout &&
          (e.localPosition - last.$2).distance <= _kMidDoubleClickSlop) {
        _lastMidDown = null;
        _midPanning = false;
        zoomExtents(sheetId);
        return;
      }
      _lastMidDown = (now, e.localPosition);
      _midPanning = true;
      _midLast = e.localPosition;
    }
  }

  /// Item 6 — record the cursor's world point on [sheetId] for Shift+Space.
  void publishPickCursor(PointerHoverEvent e, String sheetId, int floorIndex) {
    final t = ref.read(sheetViewportProvider(sheetId)) ??
        const ViewportTransform();
    ref.read(pickCursorProvider.notifier).set((
      sheetId: sheetId,
      floorIndex: floorIndex,
      world: t.screenToWorld(e.localPosition),
    ));
  }

  /// The last middle-button press (time + place), for the double-middle-click.
  (DateTime, Offset)? _lastMidDown;

  /// Item 5 — ZOOM EXTENTS: ease the canvas to the bounds of the drawn
  /// network on [sheetId]'s floor (every node there, incl. riser ends), or
  /// fit the whole sheet when nothing is drawn on it. Reduced motion jumps.
  void zoomExtents(String sheetId) {
    final canvas = canvasKeyFor(sheetId).currentState;
    if (canvas == null) return;
    final levelCount = ref.read(projectControllerProvider).building.levelCount;
    final floor =
        ref.read(sheetsContentProvider).floorFor(sheetId, levelCount);
    final nodes = floorIndexOf(
            ref.read(networkControllerProvider).network, sheetId, floor)
        .nodes;
    if (nodes.isEmpty) {
      canvas.fitView();
      return;
    }
    var minX = double.infinity, minY = double.infinity;
    var maxX = -double.infinity, maxY = -double.infinity;
    for (final n in nodes) {
      if (n.x < minX) minX = n.x;
      if (n.y < minY) minY = n.y;
      if (n.x > maxX) maxX = n.x;
      if (n.y > maxY) maxY = n.y;
    }
    canvas.fitWorldRect(Rect.fromLTRB(minX, minY, maxX, maxY));
  }

  /// Item 6 — the last Shift+Space cycle (where, which sheet, which index), so
  /// repeated presses at the same spot walk on instead of restarting.
  ({String sheetId, Offset world, int index})? _cycle;

  /// Item 6 — Shift+Space: select the NEXT element under the cursor (the plain
  /// click's pick is candidate 0, so the first press selects candidate 1),
  /// wrapping; the hover halo follows it and the status pill says 'k of n'.
  /// Repeated presses with the cursor still (within 4 screen px) keep walking.
  void _cycleSelectionUnderCursor() {
    if (!ref.read(activeDisciplineProvider).isMechanical) return;
    if (!_isIdle() || ref.read(basePointCommandProvider) != null) return;
    final cursor = ref.read(pickCursorProvider);
    final sheet = ref.read(sheetsContentProvider).current;
    final status = ref.read(statusMessageProvider.notifier);
    if (cursor == null || sheet == null || cursor.sheetId != sheet.id) {
      status.showStatus('Point at overlapping elements, then Shift+Space');
      return;
    }
    final transform = ref.read(sheetViewportProvider(sheet.id)) ??
        const ViewportTransform();
    final candidates = pickCandidatesAt(
      ref.read(networkControllerProvider).network,
      transform,
      cursor.world,
      cursor.sheetId,
      cursor.floorIndex,
      sizing: ref.read(sizingProvider),
      metersPerPixel: ref
          .read(projectControllerProvider)
          .calibrationFor(sheet.id)
          ?.metersPerPixel,
      inertServices: ref.read(inertServicesProvider),
    );
    if (candidates.length < 2) {
      status.showStatus(candidates.isEmpty
          ? 'Nothing under the cursor'
          : 'Only one element under the cursor');
      return;
    }
    final prev = _cycle;
    final same = prev != null &&
        prev.sheetId == sheet.id &&
        (prev.world - cursor.world).distance * transform.scale <= 4;
    final index = same ? (prev.index + 1) % candidates.length : 1;
    _cycle = (sheetId: sheet.id, world: cursor.world, index: index);
    final pick = candidates[index];
    final sel = ref.read(selectionProvider.notifier);
    if (pick.nodeId != null) {
      sel.selectNode(pick.nodeId!);
    } else {
      sel.selectEdge(pick.edgeId!);
    }
    ref.read(hoverTargetProvider.notifier).set(pick);
    status.showStatus('${index + 1} of ${candidates.length} under the cursor: '
        '${_pickLabel(pick)}');
  }

  /// A short name for a cycled pick ('cold water run', 'node', 'pump').
  String _pickLabel(HoverTarget pick) {
    final net = ref.read(networkControllerProvider).network;
    if (pick.edgeId != null) {
      final e = net.edgeById(pick.edgeId!);
      if (e == null) return 'run';
      return '${serviceLabel(e.service).toLowerCase()} '
          '${e.kind == EdgeKind.riser ? 'riser' : 'run'}';
    }
    final n = net.nodeById(pick.nodeId!);
    final c = n?.component;
    return c == null
        ? 'node'
        : c.name.replaceAllMapped(
            RegExp('[A-Z]'), (m) => ' ${m[0]!.toLowerCase()}');
  }

  /// Whether [e] lands on an editable text field (its render object is on the
  /// hit path).
  bool _pressHitsTextField(PointerDownEvent e) {
    final result = HitTestResult();
    WidgetsBinding.instance.hitTestInView(result, e.position, e.viewId);
    for (final entry in result.path) {
      if (entry.target is RenderEditable) return true;
    }
    return false;
  }

  /// Hand the keyboard to the current sheet's canvas (after a keyboard action
  /// that unmounts the focused smart input bar — Esc / Enter / Space finishing
  /// a run — so the next key still reaches this handler).
  void _focusCanvas() {
    final id = ref.read(sheetsControllerProvider).current?.id;
    if (id == null) return;
    canvasKeyFor(id).currentState?.requestKeyboardFocus();
  }

  /// M2 — end the pending run chain (Esc semantics: the tool stays armed).
  void _finishRunChain() {
    ref.read(networkControllerProvider.notifier).cancelPending();
    ref.read(orthoRouteKindProvider.notifier).reset();
    _focusCanvas();
  }

  /// H4 — Backspace mid-run: undo the chain's LAST placed point. A laid
  /// segment is reverted through the global timeline (the C8 path keeps the
  /// rubber band, re-anchored at the previous point); with only the start
  /// point clicked, the start itself is dropped. Never touches a selection.
  void _undoLastRunPoint() {
    final net = ref.read(networkControllerProvider.notifier);
    final history = ref.read(historyProvider.notifier);
    if (net.chainSegmentCount > 0 &&
        history.nextUndoDomain == UndoDomain.network) {
      history.undo();
      return;
    }
    _finishRunChain();
  }

  /// The drafting characters the smart input bar accepts from the canvas
  /// (H1): a length (digits, decimal / thousands separators, a sign) and —
  /// M9 — the AutoCAD coordinate marks: `@` (relative), `<` (polar angle) and
  /// `;` (the locale-safe x;y separator).
  static final RegExp _smartInputChar = RegExp(r'^[0-9.,\-@<;]$');

  void midPanMove(PointerMoveEvent e, String sheetId) {
    if (!_midPanning) return;
    // A middle DRAG is a pan, never the first click of a double-click.
    final last = _lastMidDown;
    if (last != null &&
        (e.localPosition - last.$2).distance > _kMidDoubleClickSlop) {
      _lastMidDown = null;
    }
    canvasKeyFor(sheetId).currentState?.panByScreen(e.localPosition - _midLast);
    _midLast = e.localPosition;
  }

  void midPanEnd() => _midPanning = false;

  /// A mouse double-click's travel allowance — a short scrubbing PAN (two
  /// quick middle drags) must never read as zoom-extents (review: the 100-px
  /// touch double-tap slop made it fire). Any press that moved past this is a
  /// drag and can't be the first click either (`midPanMove` clears it).
  static const double _kMidDoubleClickSlop = 6;

  /// Mouse-wheel zoom, handled here (above the overlays) so the wheel signal
  /// isn't swallowed by an opaque overlay before it reaches the canvas.
  void scrollZoom(PointerSignalEvent e, String sheetId) {
    if (e is! PointerScrollEvent) return;
    canvasKeyFor(sheetId)
        .currentState
        ?.zoomByScroll(e.localPosition, e.scrollDelta.dy);
  }

  /// The PDF page widget per sheet, built ONCE and cached. The shared sheet
  /// rebuilds on every viewport change (it watches the sheets controller for
  /// the live transform), and rebuilding the content re-instantiated the pdfrx
  /// page — which flashed its white placeholder while it re-resolved, so any
  /// pan/zoom/edit blanked the drawing. Returning the same instance lets the
  /// framework skip the PDF subtree entirely, so it stays put.
  ///
  /// Round 24 (r2) — keyed on the sheet's whole SOURCE identity (PDF path +
  /// page, DXF path, content size, import frame and acknowledged live frame),
  /// so a DXF -> DXF 'Replace plan...' repaints the new file / Sheet instead
  /// of the cached old one; a superseded entry for the same sheet is evicted.
  final Map<String, Widget> _contentCache = {};
  final Map<String, String> _contentKeyBySheet = {};
  Widget contentFor(Sheet sheet) {
    final key = layoutContentCacheKey(sheet);
    final prev = _contentKeyBySheet[sheet.id];
    if (prev != null && prev != key) _contentCache.remove(prev);
    _contentKeyBySheet[sheet.id] = key;
    return _contentCache.putIfAbsent(
        key, () => ref.read(sheetContentBuilderProvider)(context, sheet));
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    // M3 — the annotation modes armed from ANY path (Draw panel buttons,
    // palette, keys) are recorded as the tool Enter repeats; the run/riser
    // tools record themselves in `NetworkController.setTool`.
    void recordMode(bool? prev, bool next, CanvasToolKind kind) {
      if (next && prev != true) {
        ref.read(lastCanvasToolProvider.notifier).record(kind);
      }
    }

    ref.listen<bool>(measureModeProvider,
        (p, n) => recordMode(p, n, CanvasToolKind.measure));
    ref.listen<bool>(
        tankModeProvider, (p, n) => recordMode(p, n, CanvasToolKind.tank));
    ref.listen<bool>(
        roomModeProvider, (p, n) => recordMode(p, n, CanvasToolKind.room));
    return Focus(
      canRequestFocus: false,
      onKeyEvent: (_, event) => _onKey(event),
      // If focus leaves this subtree while Space is held (a click into an
      // inspector text field, an Alt+Tab away), the KeyUp is delivered
      // elsewhere and the overlays would stay trapped in IgnorePointer with
      // no on-screen cue — release the pan latch whenever focus departs.
      onFocusChange: (has) {
        if (!has && _spaceHeld) setState(() => _spaceHeld = false);
      },
      child: Stack(
        children: [
          Positioned.fill(
            child: ColoredBox(
              color: colors.canvas,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // The chrome bar floats a hair above the sheet: a hairline
                  // separator plus a soft downward shadow (Apple-style depth) so
                  // it never blends into the canvas below.
                  DecoratedBox(
                    decoration: BoxDecoration(
                      border: Border(
                          bottom: BorderSide(color: colors.border)),
                      boxShadow: MechXShadow.card,
                    ),
                    child: const _LayoutTopBar(),
                  ),
                  Expanded(child: _SharedSheet(host: this)),
                ],
              ),
            ),
          ),
          // Electrical context-menu overlays (scrim + menus), hosted here. The
          // circuit / panel editors are no longer floating drawers (C1) — they
          // render inline in the shared inspector column.
          if (_panelMenu != null || _circuitMenu != null)
            Positioned.fill(
              child: Listener(
                behavior: HitTestBehavior.translucent,
                onPointerDown: (_) => _closeOverlays(),
                child: const SizedBox.expand(),
              ),
            ),
          if (_circuitMenu != null) _buildCircuitMenu(),
          if (_panelMenu != null) _buildPanelMenu(),
        ],
      ),
    );
  }

  // ── Electrical edit-overlay callbacks (handed to the electrical layer) ──────

  ElectricalProjectController get _ctrl =>
      ref.read(electricalProjectProvider.notifier);

  Offset _toLocal(Offset global) {
    final box = context.findRenderObject() as RenderBox?;
    return box?.globalToLocal(global) ?? global;
  }

  /// Close the on-canvas context menus, AND the shared inline inspector editor
  /// (its target). Used by the scrim tap and Esc.
  void _closeOverlays() {
    ref.read(electricalInspectorTargetProvider.notifier).clear();
    if (_panelMenu != null || _circuitMenu != null) {
      setState(() {
        _panelMenu = null;
        _circuitMenu = null;
      });
    }
  }

  /// Close only the on-canvas context menus (leaves the inline editor open).
  void _closeMenus() {
    if (_panelMenu != null || _circuitMenu != null) {
      setState(() {
        _panelMenu = null;
        _circuitMenu = null;
      });
    }
  }

  /// Panel double-click opens the panel PROPERTIES editor (name / tag /
  /// diversity / headroom) INLINE in the shared inspector column; a way / load
  /// double-click opens the circuit editor there via [onEditCircuit] (C1).
  void onEditPanel(String panelId) {
    ref.read(electricalInspectorTargetProvider.notifier).editPanel(panelId);
    _closeMenus();
  }

  void onEditCircuit(String panelId, String circuitId) {
    ref
        .read(electricalInspectorTargetProvider.notifier)
        .editCircuit(panelId, circuitId);
    _closeMenus();
  }

  void onPanelMenu(String panelId, Offset globalPos) {
    setState(() {
      _panelMenu = ElectricalPanelMenuTarget(panelId);
      _circuitMenu = null;
      _menuAt = _toLocal(globalPos);
    });
  }

  void onCircuitMenu(String panelId, String circuitId, Offset globalPos) {
    setState(() {
      _circuitMenu = ElectricalEditTarget(panelId, circuitId);
      _panelMenu = null;
      _menuAt = _toLocal(globalPos);
    });
  }

  /// Jump [panelId] (optionally its specific [circuitId] way) from the
  /// Layout canvas's electrical layer to the standalone single-line
  /// workspace: switches the workspace view, then hands the panel/circuit id
  /// to [electricalFocusProvider] — the SAME Review→Electrical locate seam
  /// `electrical_view.dart` already consumes (forces the Single-line tab,
  /// frames the board, and rings the exact way when a circuit id is given).
  /// One tap, no toast — the view change is the feedback.
  void _showInSingleLine(String panelId, {String? circuitId}) {
    _closeMenus();
    ref.read(workspaceViewProvider.notifier).set(WorkspaceView.electrical);
    ref
        .read(electricalFocusProvider.notifier)
        .request(panelId, circuitId: circuitId);
  }

  Widget _buildCircuitMenu() {
    final t = _circuitMenu!;
    final panel = ref
        .read(electricalProjectProvider)
        .panels
        .where((p) => p.id == t.panelId)
        .firstOrNull;
    final circuit =
        panel?.circuits.where((c) => c.id == t.circuitId).firstOrNull;
    // The way's SOLVED figures label the menu's in-place value rows with the
    // same numbers the board schedule prints (nothing fabricated when the
    // solve doesn't carry this way).
    final circuitResult = ref
        .read(electricalResultProvider)
        .panels[t.panelId]
        ?.circuits
        .where((c) => c.circuitId == t.circuitId)
        .firstOrNull;
    return Positioned(
      left: _menuAt.dx,
      top: _menuAt.dy,
      child: _EntranceScaleFade(
        alignment: Alignment.topLeft,
        child: ElectricalCircuitMenu(
          target: t,
          controller: _ctrl,
          circuit: circuit,
          circuitResult: circuitResult,
          panelSystem: panel?.system,
          // C1: Edit routes to the shared inline inspector column.
          onEdit: () => onEditCircuit(t.panelId, t.circuitId),
          // A placed load can be handed back to its manual length — the SAME
          // shared action the standalone electrical workspace's menu and the
          // inline circuit inspector run (one undo step + one toast).
          // Round 31 — an MEP-derived load follows its equipment: the
          // 'Remove from layout' row is hidden for it.
          hasLoadPos: circuit?.loadPos != null &&
              circuit?.sourceEquipmentId == null,
          onUnplace: () => unplaceCircuitLoad(ref, context, t.panelId, t.circuitId),
          onShowInSingleLine: () =>
              _showInSingleLine(t.panelId, circuitId: t.circuitId),
          onDone: () => setState(() => _circuitMenu = null),
        ),
      ),
    );
  }

  Widget _buildPanelMenu() {
    final menu = _panelMenu!;
    final project = ref.read(electricalProjectProvider);
    final panel =
        project.panels.where((p) => p.id == menu.panelId).firstOrNull;
    if (panel == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _closeOverlays());
      return const SizedBox.shrink();
    }
    // Boards this one could be fed FROM — filtered through the SAME pure
    // `feederRefusalReason` the commit applies, so the menu can never offer a
    // source the connect would refuse. 'Feed from…' is the non-drag path for
    // exactly the connection the marker's outlet grip makes.
    final feedCandidates = [
      for (final p in project.panels)
        if (p.id != panel.id &&
            _ctrl.feederRefusalReason(p.id, panel.id) == null)
          (id: p.id, label: p.tag ?? p.name),
    ];
    return Positioned(
      left: _menuAt.dx,
      top: _menuAt.dy,
      child: _EntranceScaleFade(
        alignment: Alignment.topLeft,
        child: ElectricalPanelMenu(
          panel: panel,
          controller: _ctrl,
          // C1: both open the editor inline in the shared inspector column.
          onProperties: () => onEditPanel(panel.id),
          onOpen: () {
            final first = panel.circuits
                .where((c) => c.loadKind != LoadKind.feeder)
                .firstOrNull;
            if (first != null) {
              onEditCircuit(panel.id, first.id);
            } else {
              _closeMenus();
            }
          },
          feedCandidates: feedCandidates,
          fedFromLabel: feedingPanelLabel(project, panel.id),
          onFeedFrom: (fromId) => feedPanelFrom(ref, context, fromId, panel.id),
          onPinPhases: () => pinPanelPhasesTo(ref, context, panel.id),
          onShowInSingleLine: () => _showInSingleLine(panel.id),
          onDone: () => setState(() => _panelMenu = null),
        ),
      ),
    );
  }

  // ── Keyboard (delete / undo / redo / escape), shared with the Plan canvas ───

  KeyEventResult _onKey(KeyEvent event) {
    // Hold-Space pan — tracked on both key-down AND key-up (everything below
    // is key-down only). Space is left alone while a text-entry surface could
    // legitimately want it (the smart input bar while drawing, the calibration
    // length field, the electrical circuit/panel editors).
    final bar = _smartBarKey.currentState;
    final smartBarFocused = bar?.hasKeyboardFocus ?? false;
    // A text field OTHER than the smart input bar owns the keyboard.
    final otherFieldFocused = isTextEntryFocused() && !smartBarFocused;
    final runPending = () {
      final d = ref.read(networkControllerProvider);
      return d.tool == DrawTool.drawRun &&
          d.pendingPoint != null &&
          ref.read(activeDisciplineProvider).isMechanical;
    }();
    // The smart bar's live mode (run / base-point target / angle / stretch):
    // non-null exactly while the bar has something to type for.
    final barMode =
        ref.read(activeDisciplineProvider).isMechanical ? bar?.mode : null;
    // Item 6 — Shift+Space cycles the pick among the elements under the
    // cursor (Select tool, nothing being typed). Checked before the pan latch
    // so it never engages hold-Space pan.
    if (event.logicalKey == LogicalKeyboardKey.space &&
        HardwareKeyboard.instance.isShiftPressed &&
        barMode == null &&
        !otherFieldFocused &&
        !_spaceHeld) {
      if (event is KeyDownEvent) _cycleSelectionUnderCursor();
      return KeyEventResult.handled;
    }
    if (event.logicalKey == LogicalKeyboardKey.space) {
      // The release of a held Space ALWAYS clears the pan latch first — even
      // when a length was typed while it was held (else the draw overlay stayed
      // pointer-dead until the next Space press).
      if (event is KeyUpEvent && _spaceHeld) {
        final tap = _spaceTap;
        _spaceTap = false;
        setState(() => _spaceHeld = false);
        // M2/L3 — a TAP of Space (no repeat, no drag) finishes the run, but
        // never discards a typed length.
        if (tap && runPending && (bar == null || bar.isEmpty)) {
          _finishRunChain();
        }
        return KeyEventResult.handled;
      }
      // A typed length takes its separating space ("3000 90").
      if (barMode != null && bar != null && !bar.isEmpty && !otherFieldFocused) {
        if (event is KeyDownEvent) bar.insertText(' ');
        return KeyEventResult.handled;
      }
      if (event is KeyUpEvent) return KeyEventResult.ignored;
      // D3: Space still PANS while placing the two calibration points; it is
      // blocked ONLY in the distance-entry phase, where the "Known distance"
      // text field is focused and could legitimately want the space bar.
      // L3 — drawing no longer blocks it: hold-Space pans mid-run (the draw
      // overlay stands down while held), a tap finishes the run.
      final textEntryPossible =
          ref.read(electricalInspectorTargetProvider) != null ||
          ref.read(calibrationControllerProvider).isEnteringDistance ||
          otherFieldFocused;
      if (textEntryPossible) return KeyEventResult.ignored;
      if (event is KeyDownEvent) {
        _spaceTap = runPending;
      } else {
        _spaceTap = false; // auto-repeat: the key is HELD — a pan
      }
      if (!_spaceHeld) setState(() => _spaceHeld = true);
      return KeyEventResult.handled; // KeyDownEvent + KeyRepeatEvent
    }
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    final key = event.logicalKey;
    final mod = HardwareKeyboard.instance.isControlPressed ||
        HardwareKeyboard.instance.isMetaPressed;
    final shift = HardwareKeyboard.instance.isShiftPressed;

    // D2 — any NON-arrow key ends an open nudge burst, so the burst can never
    // outlive the edit it snapshotted (an undo, a delete, a tool switch between
    // two nudges must not be folded into the same step). The arrow keys
    // themselves arrive via `handleDirectionalKey` (the CanvasView hook), which
    // keeps the burst alive.
    if (_nudgeBurstOpen) _endNudgeBurst();

    // B17 — while drawing a run with ortho on (Shift off), Tab cycles the
    // two-click route leg order (Auto -> L(H,V) -> L(V,H) -> Z). Consume it so
    // it never traverses focus. Safe even while the smart input bar holds key
    // focus: Tab is not a text-editing key, so cycling can't corrupt the field.
    if (key == LogicalKeyboardKey.tab &&
        !mod &&
        !shift &&
        ref.read(activeDisciplineProvider).isMechanical) {
      final draw = ref.read(networkControllerProvider);
      if (draw.tool == DrawTool.drawRun &&
          draw.pendingPoint != null &&
          ref.read(orthoProvider)) {
        ref.read(orthoRouteKindProvider.notifier).cycle();
        return KeyEventResult.handled;
      }
    }

    // M5 — F8 ortho / F3 snap-to-plan / F9 grid snap (the AutoCAD function
    // keys). Not text keys, so they work with the smart input bar focused.
    if (!mod && ref.read(activeDisciplineProvider).isMechanical) {
      String? toggled;
      if (key == LogicalKeyboardKey.f8) {
        ref.read(orthoProvider.notifier).toggle();
        toggled = 'Ortho ${ref.read(orthoProvider) ? 'on' : 'off'}';
      } else if (key == LogicalKeyboardKey.f3) {
        ref.read(snapToPlanProvider.notifier).toggle();
        toggled =
            'Snap to plan ${ref.read(snapToPlanProvider) ? 'on' : 'off'}';
      } else if (key == LogicalKeyboardKey.f9) {
        ref.read(gridSnapProvider.notifier).toggle();
        toggled = 'Grid snap ${ref.read(gridSnapProvider) ? 'on' : 'off'}';
      }
      if (toggled != null) {
        ref.read(statusMessageProvider.notifier).showStatus(toggled);
        return KeyEventResult.handled;
      }
    }

    // M8 / item 2 — keys while a base-point command is armed or a run end is
    // being stretched by its grip: the drafting characters type the target /
    // angle / length into the smart bar (and are CONSUMED while the base is
    // still being picked, so a digit never re-picks the service); Enter
    // commits a typed entry or, with nothing typed, ENDS the command (AutoCAD
    // COPY-multiple's exit); Backspace edits the typed text; Esc clears it,
    // then backs out of the command; Delete is never destructive mid-command.
    final cmd = ref.read(basePointCommandProvider);
    final stretching = barMode == SmartBarMode.stretch;
    if (!mod &&
        !otherFieldFocused &&
        (cmd != null || stretching) &&
        ref.read(activeDisciplineProvider).isMechanical) {
      final typing = barMode != null && barMode != SmartBarMode.run;
      final ch = event.character;
      if (ch != null && _smartInputChar.hasMatch(ch)) {
        if (typing && bar != null) bar.insertText(ch);
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.enter ||
          key == LogicalKeyboardKey.numpadEnter) {
        if (typing && bar != null && !bar.isEmpty) {
          bar.commit();
        } else if (cmd != null && !stretching) {
          ref.read(basePointCommandProvider.notifier).cancel();
        }
        _focusCanvas();
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.backspace) {
        if (bar != null && !bar.isEmpty) {
          if (smartBarFocused) return KeyEventResult.ignored; // the field's
          bar.deleteBackward();
        }
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.escape) {
        if (bar != null && !bar.isEmpty) {
          bar.clear();
        } else if (!stretching) {
          ref.read(basePointCommandProvider.notifier).cancel();
        }
        _focusCanvas();
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.delete) {
        if (smartBarFocused && bar != null && !bar.isEmpty) {
          return KeyEventResult.ignored; // forward-delete inside the field
        }
        return KeyEventResult.handled;
      }
    }

    // H1/H4/M2 — keys while a DRAW tool is armed (mechanical layer), routed
    // before the text-field guard because the smart input bar is the run's
    // own field: drafting characters type the length (never re-pick the
    // service and drop the chain); Enter places a typed length or FINISHES
    // the run; Backspace edits the typed text or undoes the last placed
    // point; Delete never deletes anything while drafting.
    final drawTool = ref.read(networkControllerProvider).tool;
    if (!mod &&
        !otherFieldFocused &&
        drawTool != DrawTool.select &&
        ref.read(activeDisciplineProvider).isMechanical) {
      final ch = event.character;
      if (runPending &&
          bar != null &&
          ch != null &&
          _smartInputChar.hasMatch(ch)) {
        bar.insertText(ch);
        return KeyEventResult.handled;
      }
      if (runPending &&
          (key == LogicalKeyboardKey.enter ||
              key == LogicalKeyboardKey.numpadEnter)) {
        if (bar != null && !bar.isEmpty) {
          bar.commit();
        } else {
          _finishRunChain();
        }
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.backspace) {
        if (bar != null && !bar.isEmpty && runPending) {
          if (smartBarFocused) return KeyEventResult.ignored; // the field's
          bar.deleteBackward();
        } else if (runPending) {
          _undoLastRunPoint();
        }
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.delete) {
        if (smartBarFocused && bar != null && !bar.isEmpty) {
          return KeyEventResult.ignored; // forward-delete inside the field
        }
        return KeyEventResult.handled; // nothing destructive mid-draft
      }
    }

    // A focused text field owns its editing keys (B4): Backspace/Delete and
    // the select-all/clipboard/undo combos must edit the FIELD, not the
    // drawing. This ancestor Focus sits BELOW the app-root
    // DefaultTextEditingShortcuts on the bubble path, so returning ignored
    // here lets the field's own handling run. (Descendants include the
    // calibration "Known distance" field, the smart input bar and the
    // electrical inspectors.)
    if (isTextEntryFocused() &&
        (key == LogicalKeyboardKey.delete ||
            key == LogicalKeyboardKey.backspace ||
            (mod &&
                (key == LogicalKeyboardKey.keyA ||
                    key == LogicalKeyboardKey.keyC ||
                    key == LogicalKeyboardKey.keyV ||
                    key == LogicalKeyboardKey.keyZ ||
                    key == LogicalKeyboardKey.keyY)))) {
      return KeyEventResult.ignored;
    }

    // Round 12 (ui-journey-undo-redo-double-dispatch) — Ctrl/Cmd+Z / Y /
    // Shift+Z are run ONCE, by the shell's pre-focus HardwareKeyboard handler
    // (AppShell._onHardwareKey). That handler's return value does NOT stop
    // the framework delivering the same key down the focus chain, so acting
    // here too undid / redid TWO steps per press. Consume the combo without
    // acting so nothing further down this handler reacts to it.
    if (mod &&
        (key == LogicalKeyboardKey.keyZ || key == LogicalKeyboardKey.keyY)) {
      return KeyEventResult.handled;
    }

    // E5 — the electrical LAYER's own keys (Ctrl/Cmd+A selects every marker
    // on the sheet, Delete/Backspace removes a MULTI-selection in one undo
    // step); a single selection falls through to the existing branches.
    if (!ref.read(activeDisciplineProvider).isMechanical) {
      final at = _currentSheetFloor();
      if (at != null &&
          handleElectricalLayerKey(ref, event,
              sheetId: at.sheetId, floorIndex: at.floorIndex)) {
        return KeyEventResult.handled;
      }
    }

    // Copy / paste / delete only act on the mechanical selection (the active
    // mechanical layer). The current sheet/floor mirror what _SharedSheet uses.
    final activeMechanical = ref.read(activeDisciplineProvider).isMechanical;
    // Round K — KEY PRECEDENCE: while the grid tool is armed, digits (top row
    // and numpad), '-', Backspace, Delete and Enter belong to it. This runs
    // AHEAD of the selection-delete and service-digit branches (as a pending
    // run pre-empts them), so a typed offset never changes the draw service
    // and Backspace never deletes the drawn selection.
    if (activeMechanical &&
        !mod &&
        !otherFieldFocused &&
        ref.read(gridModeProvider)) {
      final sheetId = ref.read(sheetsControllerProvider).current?.id;
      if (sheetId != null &&
          handleGridToolKey(ref.read, key, sheetId: sheetId)) {
        return KeyEventResult.handled;
      }
    }
    if (activeMechanical && mod && key == LogicalKeyboardKey.keyC) {
      final sel = ref.read(selectionProvider);
      final nodeIds = sel.nodeIds.isEmpty
          ? {if (sel.nodeId != null) sel.nodeId!}
          : sel.nodeIds;
      final edgeIds = sel.edgeIds.isEmpty
          ? {if (sel.edgeId != null) sel.edgeId!}
          : sel.edgeIds;
      if (nodeIds.isEmpty && edgeIds.isEmpty) return KeyEventResult.ignored;
      ref
          .read(networkControllerProvider.notifier)
          .copySelection(nodeIds, edgeIds);
      return KeyEventResult.handled;
    }
    if (activeMechanical && mod && key == LogicalKeyboardKey.keyV) {
      final sheet = ref.read(sheetsControllerProvider).current;
      if (sheet == null) return KeyEventResult.ignored;
      final levelCount =
          ref.read(projectControllerProvider).building.levelCount;
      final floorIndex =
          ref.read(sheetsControllerProvider).floorFor(sheet.id, levelCount);
      ref
          .read(networkControllerProvider.notifier)
          .paste(sheetId: sheet.id, floorIndex: floorIndex);
      return KeyEventResult.handled;
    }
    // Ctrl/Cmd+A — select all on the current sheet/floor, scoped to the ACTIVE
    // discipline's services (Ctrl+A on Plumbing doesn't grab the HVAC ducts).
    if (activeMechanical && mod && key == LogicalKeyboardKey.keyA) {
      final sheet = ref.read(sheetsControllerProvider).current;
      if (sheet == null) return KeyEventResult.ignored;
      final levelCount =
          ref.read(projectControllerProvider).building.levelCount;
      final floorIndex =
          ref.read(sheetsControllerProvider).floorFor(sheet.id, levelCount);
      ref.read(selectionProvider.notifier).selectAllOnFloor(
            sheet.id,
            floorIndex,
            services:
                servicesFor(ref.read(activeDisciplineProvider)).toSet(),
          );
      return KeyEventResult.handled;
    }
    if (activeMechanical &&
        (key == LogicalKeyboardKey.delete ||
            key == LogicalKeyboardKey.backspace)) {
      final sel = ref.read(selectionProvider);
      if (sel.isEmpty) return KeyEventResult.ignored;
      // C3 — the selection outlives sheet + layer switches, so Delete used to
      // fire on elements that may be on ANOTHER floor or a hidden/locked layer:
      // a silent cross-sheet deletion of work the engineer cannot even see. One
      // precondition now guards it (the SAME rule the canvas hit-test uses):
      // every member must be on the current sheet and on a visible, unlocked
      // service. Off-scope members are excluded and, when any were, the status
      // pill says so rather than quietly doing less than asked.
      final scope = scopeSelection(
        net: ref.read(networkControllerProvider).network,
        nodeIds: sel.nodeIds.isEmpty
            ? {if (sel.nodeId != null) sel.nodeId!}
            : sel.nodeIds,
        edgeIds: sel.edgeIds.isEmpty
            ? {if (sel.edgeId != null) sel.edgeId!}
            : sel.edgeIds,
        sheetId: ref.read(sheetsControllerProvider).current?.id,
        inertServices: ref.read(inertServicesProvider),
      );
      if (scope.hasExcluded) {
        ref.read(statusMessageProvider.notifier).showStatus(
              MechXStringsData(ref.read(localeProvider)).format(
                StringKey.selectionOffScopeDeletedTemplate,
                {
                  'count': pluralCount(scope.excludedCount, 'selected element',
                      'selected elements'),
                },
              ),
            );
      }
      if (scope.isEmpty) {
        ref.read(selectionProvider.notifier).clear();
        return KeyEventResult.handled;
      }
      // The three original delete intents are kept as-is (they differ: the
      // single-edge path also prunes the junction it strands) — only their ids
      // are now the SCOPED ones.
      final net = ref.read(networkControllerProvider.notifier);
      if (sel.isMulti) {
        net.deleteMany(scope.nodeIds, scope.edgeIds);
      } else if (scope.nodeIds.isNotEmpty) {
        net.deleteNode(scope.nodeIds.first);
      } else {
        net.deleteEdge(scope.edgeIds.first);
      }
      ref.read(selectionProvider.notifier).clear();
      return KeyEventResult.handled;
    }
    // Electrical layer active: Delete removes the selected circuit (or panel)
    // via the undoable store intents — parity with the mechanical branch.
    if (!activeMechanical &&
        (key == LogicalKeyboardKey.delete ||
            key == LogicalKeyboardKey.backspace)) {
      final sel = ref.read(electricalSelectionProvider);
      if (sel == null) return KeyEventResult.ignored;
      final ctrl = ref.read(electricalProjectProvider.notifier);
      if (sel.isCircuit) {
        ctrl.deleteCircuit(sel.panelId, sel.circuitId!);
      } else {
        ctrl.deletePanel(sel.panelId);
      }
      ref.read(electricalSelectionProvider.notifier).clear();
      return KeyEventResult.handled;
    }

    // C3: single-key tool + service shortcuts — bare keys (no Ctrl/Meta),
    // guarded so a focused text field (calibration / smart input / inspector)
    // types normally. F fits the canvas; the rest are mechanical.
    if (!mod && !otherFieldFocused) {
      // F2 selection transforms — Shift+R / Shift+M (Alt reverses the
      // direction/axis), checked BEFORE the bare-key tool shortcuts so plain
      // R/M keep arming the Run/Measure tools. One undo step per press; the
      // store no-ops (no empty undo entry) on a degenerate selection.
      final shifted = HardwareKeyboard.instance.isShiftPressed;
      if (activeMechanical &&
          shifted &&
          (key == LogicalKeyboardKey.keyR || key == LogicalKeyboardKey.keyM)) {
        final sel = ref.read(selectionProvider);
        final nodeIds = sel.nodeIds.isEmpty
            ? {if (sel.nodeId != null) sel.nodeId!}
            : sel.nodeIds;
        final edgeIds = sel.edgeIds.isEmpty
            ? {if (sel.edgeId != null) sel.edgeId!}
            : sel.edgeIds;
        if (nodeIds.isEmpty && edgeIds.isEmpty) return KeyEventResult.ignored;
        final alt = HardwareKeyboard.instance.isAltPressed;
        final net = ref.read(networkControllerProvider.notifier);
        if (key == LogicalKeyboardKey.keyR) {
          net.rotateSelection(nodeIds, edgeIds, clockwise: !alt);
        } else {
          net.mirrorSelection(nodeIds, edgeIds, horizontal: !alt);
        }
        return KeyEventResult.handled;
      }
      // M8 — G / C / T arm the base-point Move / Copy / Rotate on the
      // selection (AutoCAD MOVE / COPY / ROTATE; M and R already arm the
      // Measure and Run tools). Only from the Select tool (or to restart a
      // live command); with nothing in scope selected the status pill says so.
      if (activeMechanical &&
          !shifted &&
          (key == LogicalKeyboardKey.keyG ||
              key == LogicalKeyboardKey.keyC ||
              key == LogicalKeyboardKey.keyT) &&
          (_isIdle() || ref.read(basePointCommandProvider) != null)) {
        startBasePointCommand(
            ref,
            key == LogicalKeyboardKey.keyG
                ? BasePointCommandKind.move
                : key == LogicalKeyboardKey.keyC
                    ? BasePointCommandKind.copy
                    : BasePointCommandKind.rotate);
        return KeyEventResult.handled;
      }
      // F fits via the shared fit-request seam so it works even when the
      // CanvasView itself doesn't hold focus (W3-P5; the command palette's Fit
      // action bumps the same provider).
      if (key == LogicalKeyboardKey.keyF) {
        ref.read(canvasFitRequestProvider.notifier).request();
        return KeyEventResult.handled;
      }
      // Round K — A arms the grid tool (gridlines = AXES). Mechanical layers
      // only: on the Electrical layer the grid shows but is not edited.
      if (key == LogicalKeyboardKey.keyA && !shifted) {
        ref.read(basePointCommandProvider.notifier).cancel();
        if (!armGridTool(ref.read)) {
          ref
              .read(statusMessageProvider.notifier)
              .showStatus(kGridToolLayerHint);
        }
        return KeyEventResult.handled;
      }
      if (activeMechanical) {
        if (key == LogicalKeyboardKey.keyO) {
          ref.read(orthoProvider.notifier).toggle();
          return KeyEventResult.handled;
        }
        if (key == LogicalKeyboardKey.keyV) {
          _armTool(null);
          return KeyEventResult.handled;
        }
        if (key == LogicalKeyboardKey.keyR) {
          _armTool(CanvasToolKind.run);
          return KeyEventResult.handled;
        }
        if (key == LogicalKeyboardKey.keyE) {
          _armTool(CanvasToolKind.riser);
          return KeyEventResult.handled;
        }
        if (key == LogicalKeyboardKey.keyM) {
          _armTool(CanvasToolKind.measure);
          return KeyEventResult.handled;
        }
        if (key == LogicalKeyboardKey.keyK) {
          _armTool(CanvasToolKind.tank);
          return KeyEventResult.handled;
        }
        if (key == LogicalKeyboardKey.keyB) {
          _armTool(CanvasToolKind.room);
          return KeyEventResult.handled;
        }
        // Enter repeats the last tool when idle (Select, no mode, not drawing)
        // — M3: whichever path armed it (keys, Draw panel, palette, cluster).
        if (key == LogicalKeyboardKey.enter ||
            key == LogicalKeyboardKey.numpadEnter) {
          final last = ref.read(lastCanvasToolProvider);
          if (_isIdle() && last != null) {
            _armTool(last);
            return KeyEventResult.handled;
          }
          return KeyEventResult.ignored;
        }
        // Number keys 1..N pick the active layer's Nth scoped service — only
        // when no run is pending (mid-run a digit types a length, H1).
        final digit = runPending ? null : _serviceDigit(key);
        if (digit != null) {
          final services = servicesFor(ref.read(activeDisciplineProvider));
          if (digit < services.length) {
            ref.read(networkControllerProvider.notifier)
                .setService(services[digit]);
            return KeyEventResult.handled;
          }
        }
      }
    }

    if (key == LogicalKeyboardKey.escape) {
      // F5: Esc first disarms a click-to-place-repeatedly palette selection.
      if (ref.read(armedPlacementProvider) != null) {
        ref.read(armedPlacementProvider.notifier).disarm();
        return KeyEventResult.handled;
      }
      // M4 — an armed trim/extend boundary pick or match-properties brush is
      // backed out of FIRST, alone: the selection it was armed from survives
      // (a second Esc clears it).
      if (activeMechanical &&
          (ref.read(trimExtendArmedProvider) != null ||
              ref.read(matchPropertiesArmedProvider) != null)) {
        ref.read(trimExtendArmedProvider.notifier).disarm();
        ref.read(matchPropertiesArmedProvider.notifier).disarm();
        return KeyEventResult.handled;
      }
      if (ref.read(electricalInspectorTargetProvider) != null ||
          _panelMenu != null ||
          _circuitMenu != null) {
        _closeOverlays();
        return KeyEventResult.handled;
      }
      if (ref.read(electricalSelectionProvider) != null) {
        ref.read(electricalSelectionProvider.notifier).clear();
        return KeyEventResult.handled;
      }
      if (ref.read(calibrationControllerProvider).isActive) {
        ref.read(calibrationControllerProvider.notifier).cancel();
        return KeyEventResult.handled;
      }
      if (ref.read(networkControllerProvider).pendingPoint != null) {
        _finishRunChain();
        return KeyEventResult.handled;
      }
      // Step out of any active canvas MODE back to Select — Esc must always
      // back out (the tool buttons live behind two collapsible layers, so a
      // key path is the only reliable exit).
      // Round K — inside the grid tool Esc first drops what it was in the
      // middle of (a pending first click, 'Move grid', a typed offset); the
      // next Esc leaves the tool.
      if (ref.read(gridModeProvider) && gridToolEscape(ref.read)) {
        return KeyEventResult.handled;
      }
      if (activeCanvasMode(ref.read) != null) {
        clearCanvasModes(ref.read);
        return KeyEventResult.handled;
      }
      if (ref.read(networkControllerProvider).tool != DrawTool.select) {
        ref.read(networkControllerProvider.notifier).setTool(DrawTool.select);
        return KeyEventResult.handled;
      }
      if (!ref.read(selectionProvider).isEmpty) {
        ref.read(selectionProvider.notifier).clear();
        return KeyEventResult.handled;
      }
    }
    return KeyEventResult.ignored;
  }

  /// Arm a canvas tool/mode via its shortcut (C3), enforcing the toolbar's
  /// mutual exclusion (a draw tool clears the measure/tank/room modes and vice
  /// versa). [tool] null = Select. The last non-Select tool is remembered in
  /// [lastCanvasToolProvider] so Enter can repeat it.
  void _armTool(CanvasToolKind? tool) {
    // Any tool switch backs out of a live base-point command (M8).
    ref.read(basePointCommandProvider.notifier).cancel();
    final net = ref.read(networkControllerProvider.notifier);
    // Any keyboard-armed tool clears every other annotation mode (the B12
    // ref-line trace included) through the ONE helper; the armed mode itself
    // is then set.
    switch (tool) {
      case null:
        clearCanvasModes(ref.read);
        net.setTool(DrawTool.select);
      case CanvasToolKind.run:
        clearCanvasModes(ref.read);
        net.setTool(DrawTool.drawRun);
      case CanvasToolKind.riser:
        clearCanvasModes(ref.read);
        net.setTool(DrawTool.drawRiser);
      case CanvasToolKind.measure:
        net.setTool(DrawTool.select);
        clearCanvasModes(ref.read, except: CanvasMode.measure);
        ref.read(measureModeProvider.notifier).set(true);
      case CanvasToolKind.tank:
        net.setTool(DrawTool.select);
        clearCanvasModes(ref.read, except: CanvasMode.tank);
        ref.read(tankModeProvider.notifier).set(true);
      case CanvasToolKind.room:
        net.setTool(DrawTool.select);
        clearCanvasModes(ref.read, except: CanvasMode.room);
        ref.read(roomModeProvider.notifier).set(true);
    }
    // M3 — the last armed tool/mode (the run/riser tools also record
    // themselves in setTool; recording here covers the annotation modes even
    // when they were already on).
    if (tool != null) {
      ref.read(lastCanvasToolProvider.notifier).record(tool);
    }
  }

  /// True when no tool/mode is active (Select, not drawing, no annotation mode)
  /// — the state in which Enter repeats the last tool.
  bool _isIdle() =>
      // Placing the two scale points owns the clicks (review: G/C/T armed a
      // hidden command there that stole the first click after calibration).
      !ref.read(calibrationControllerProvider).isActive &&
      ref.read(networkControllerProvider).tool == DrawTool.select &&
      activeCanvasMode(ref.read) == null;

  /// The 0-based service index for a number key (`1`..`9`, top-row or numpad),
  /// or null for any other key. (A switch, not a const map — [LogicalKeyboardKey]
  /// overrides `==`, so it can't be a const map key.)
  int? _serviceDigit(LogicalKeyboardKey key) => switch (key) {
        LogicalKeyboardKey.digit1 || LogicalKeyboardKey.numpad1 => 0,
        LogicalKeyboardKey.digit2 || LogicalKeyboardKey.numpad2 => 1,
        LogicalKeyboardKey.digit3 || LogicalKeyboardKey.numpad3 => 2,
        LogicalKeyboardKey.digit4 || LogicalKeyboardKey.numpad4 => 3,
        LogicalKeyboardKey.digit5 || LogicalKeyboardKey.numpad5 => 4,
        LogicalKeyboardKey.digit6 || LogicalKeyboardKey.numpad6 => 5,
        LogicalKeyboardKey.digit7 || LogicalKeyboardKey.numpad7 => 6,
        LogicalKeyboardKey.digit8 || LogicalKeyboardKey.numpad8 => 7,
        LogicalKeyboardKey.digit9 || LogicalKeyboardKey.numpad9 => 8,
        _ => null,
      };

  /// The [CanvasView] arrow-key hook (E2): nudge the mechanical selection by the
  /// grid step and consume the key; return false (so the canvas pans) when a
  /// text field owns the keyboard, the active layer isn't mechanical, or nothing
  /// is selected.
  /// The current sheet and the floor it maps to, or null with no sheet.
  ({String sheetId, int floorIndex})? _currentSheetFloor() {
    final sheets = ref.read(sheetsControllerProvider);
    final sheet = sheets.current;
    if (sheet == null) return null;
    final levelCount = ref.read(projectControllerProvider).building.levelCount;
    return (sheetId: sheet.id, floorIndex: sheets.floorFor(sheet.id, levelCount));
  }

  bool handleDirectionalKey(LogicalKeyboardKey key) {
    if (isTextEntryFocused()) return false;
    if (!ref.read(activeDisciplineProvider).isMechanical) {
      // E5 — arrows nudge the electrical layer's selection (one undo step per
      // burst); nothing movable selected ⇒ false, so the canvas pans.
      final at = _currentSheetFloor();
      if (at == null) return false;
      return nudgeElectricalSelection(ref, key,
          sheetId: at.sheetId, floorIndex: at.floorIndex);
    }
    final sel = ref.read(selectionProvider);
    if (!sel.hasSelection) return false;
    final sheet = ref.read(sheetsControllerProvider).current;
    if (sheet == null) return false;
    final cal = ref.read(projectControllerProvider).calibrationFor(sheet.id);
    final step =
        cal == null ? 32.0 : calibratedGridWorldStep(cal.metersPerPixel);
    double dx = 0, dy = 0;
    switch (key) {
      case LogicalKeyboardKey.arrowLeft:
        dx = -step;
      case LogicalKeyboardKey.arrowRight:
        dx = step;
      case LogicalKeyboardKey.arrowUp:
        dy = -step;
      case LogicalKeyboardKey.arrowDown:
        dy = step;
      default:
        return false;
    }
    final net = ref.read(networkControllerProvider).network;
    final ids = <String>{...sel.nodeIds};
    for (final eid in sel.edgeIds) {
      final e = net.edgeById(eid);
      if (e != null) {
        ids.add(e.fromId);
        ids.add(e.toId);
      }
    }
    // A STALE selection (its ids undone / deleted away) moves nothing: let the
    // arrow pan instead of pushing an empty undo step and opening a drag
    // session that no move would ever tick.
    ids.removeWhere((id) => net.nodeById(id) == null);
    if (ids.isEmpty) return false;
    final ctrl = ref.read(networkControllerProvider.notifier);
    // D2 — one undo step per nudge BURST: snapshot only when the burst OPENS,
    // then keep it open while the arrow keys keep coming. The burst also
    // re-opens whenever the network is no longer the one our own last nudge
    // produced (an undo, a delete, any other edit landed in between), so a
    // coalesced step can never sit on a snapshot that has since been popped.
    final continuing = _nudgeBurstOpen && identical(_nudgeLastNetwork, net);
    if (!continuing) {
      ctrl.pushUndoSnapshot();
      _nudgeBurstOpen = true;
    }
    _nudgeIdleTimer?.cancel();
    _nudgeIdleTimer = Timer(_kNudgeIdleWindow, _endNudgeBurst);
    // Drafting-feel perf: a held arrow key auto-repeats ~30x/s — ride the K1
    // drag session so the heavy sizing/solve chain stays frozen while the keys
    // keep coming and re-solves ONCE when they settle (moveMany ticks it),
    // instead of a full multi-floor solve per repeat that lags the cursor.
    // (beginDrag also arms the settle timer, so the session can never stay
    // open without one.)
    final session = ref.read(dragSessionProvider.notifier)..beginDrag();
    ctrl.moveMany(ids, dx, dy);
    _nudgeLastNetwork = ref.read(networkControllerProvider).network;
    if (identical(_nudgeLastNetwork, net)) session.endDrag(); // moved nothing
    return true;
  }
}

// ════════════════════════════════════════════════════════════════════════════
// Top bar: the layer switcher + the sheet/floor selector.
// ════════════════════════════════════════════════════════════════════════════

class _LayoutTopBar extends ConsumerWidget {
  const _LayoutTopBar();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.colors;
    final type = context.type;
    final sheets = ref.watch(sheetsContentProvider);
    final levelCount = ref.watch(projectControllerProvider).building.levelCount;
    final current = sheets.current;

    // Sheet switching lives in the flanking sheet rail (the same multi-sheet
    // rail the mechanical canvas uses); this bar carries the LAYER switcher and
    // the active sheet / floor context. The switcher scrolls horizontally and
    // the trailing context truncates, so the bar never overflows on a narrow
    // canvas column.
    return Container(
      color: colors.surface,
      padding: const EdgeInsets.symmetric(
          horizontal: MechXSpacing.md, vertical: MechXSpacing.xs + 2),
      child: Row(
        children: [
          // The layer switcher gets the available width (and scrolls
          // horizontally if the system layers ever exceed it); the sheet
          // breadcrumb is capped so it can't starve the switcher.
          Flexible(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: const LayerSwitcher(),
            ),
          ),
          const SizedBox(width: MechXSpacing.sm),
          if (current != null)
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 300),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Flexible(
                    child: Text(
                      _floorLabel(
                          sheets, current.id, current.name, levelCount),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.right,
                      style: type.caption.copyWith(color: colors.textMuted),
                    ),
                  ),
                  _BreadcrumbScaleTail(sheet: current),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// Work item 4 (2026-10-17): the sheet's calibration state, stated ONCE beside
/// the floor breadcrumb (the status bar no longer repeats it on Layout).
/// Uncalibrated -> a tappable ' · Not calibrated' (warning) that starts
/// calibration (Round 31: the only on-canvas statement — the top-centre pill
/// and the Scale section's status row were dropped); a stale calibration -> a
/// tappable ' · Re-verify scale' (warning); calibrated -> a quiet ' · 1 : N'.
class _BreadcrumbScaleTail extends ConsumerWidget {
  final Sheet sheet;
  const _BreadcrumbScaleTail({required this.sheet});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.colors;
    final type = context.type;
    final project = ref.watch(projectControllerProvider);
    final calibration = project.calibrationFor(sheet.id);
    final stale = calibration != null && project.isCalibrationStale(sheet.id);
    if (calibration != null && !stale) {
      return Text(
        '  ·  ${formatScaleShort(calibration.metersPerPixel, isPdf: sheet.pdfPath != null)}',
        key: const ValueKey('breadcrumb-scale'),
        maxLines: 1,
        softWrap: false,
        style: type.caption.copyWith(color: colors.textMuted),
      );
    }
    final label = context.strings(stale
        ? StringKey.layoutBreadcrumbReverifyScale
        : StringKey.layoutBreadcrumbNotCalibrated);
    void start() => ref.read(calibrationControllerProvider.notifier).start();
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        onTap: start,
        behavior: HitTestBehavior.opaque,
        child: Semantics(
          button: true,
          excludeSemantics: true,
          label: context.strings(StringKey.inspectorCalibrateScale),
          onTap: start,
          child: Text(
            '  ·  $label',
            key: const ValueKey('breadcrumb-calibrate'),
            maxLines: 1,
            softWrap: false,
            style: type.caption.copyWith(color: colors.warning),
          ),
        ),
      ),
    );
  }
}

/// The honest on-canvas floor label (A7). The building seeds three default
/// levels, so a single imported plan otherwise reads "Floor 1 of 3" against two
/// phantom, unmapped floors. Count only the floors a sheet actually OCCUPIES as
/// the denominator (never below the current floor number, so it can't undercount
/// a genuinely tall building), and drop the "Floor N of M" breadcrumb entirely
/// when there is effectively a single floor — showing just the sheet name. For a
/// fully-mapped building (every level carries a sheet, e.g. the demo project)
/// this is byte-identical to the old `<name>  ·  Floor N of levelCount`.
String _floorLabel(
    SheetsState sheets, String sheetId, String sheetName, int levelCount) {
  final n = sheets.floorFor(sheetId, levelCount) + 1;
  final occupied = sheets.sheets
      .map((s) => sheets.floorFor(s.id, levelCount))
      .toSet()
      .length;
  final m = occupied > n ? occupied : n;
  return m <= 1 ? sheetName : '$sheetName  ·  Floor $n of $m';
}

// ════════════════════════════════════════════════════════════════════════════
// The shared sheet: ONE CanvasView + the mechanical overlays (layer-filtered) +
// the electrical layer, all on the same `sheetsControllerProvider` viewport.
// ════════════════════════════════════════════════════════════════════════════

/// The Layout zoom read-out ('57%'), or null before the sheet's first viewport
/// is known (the label is then omitted rather than guessed).
/// The minimap's node landmarks for one sheet/floor, value-compared so the
/// minimap rebuilds only when a landmark on THIS sheet/floor actually moves.
final _minimapMarkersProvider =
    Provider.autoDispose.family<_Markers, (String, int)>((ref, key) {
  final net = ref.watch(networkControllerProvider.select((d) => d.network));
  return _Markers([
    for (final n in net.nodes)
      if (n.sheetId == key.$1 && n.floorIndex == key.$2) Offset(n.x, n.y),
  ]);
});

/// A marker list with value equality (an unrelated edit — another floor, a
/// property change — does not rebuild the minimap).
class _Markers {
  final List<Offset> points;
  const _Markers(this.points);

  @override
  bool operator ==(Object other) {
    if (other is! _Markers || other.points.length != points.length) {
      return false;
    }
    for (var i = 0; i < points.length; i++) {
      if (other.points[i] != points[i]) return false;
    }
    return true;
  }

  @override
  int get hashCode => Object.hashAll(points);
}

String? _zoomPercent(ViewportTransform? vt) =>
    vt == null ? null : '${(vt.scale * 100).round()}%';

class _SharedSheet extends ConsumerWidget {
  final _LayoutCanvasState host;
  const _SharedSheet({required this.host});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.colors;
    // Drafting-feel perf: the CONTENT of the sheets state only — a pan / zoom
    // frame must not rebuild this whole stack (the live viewport is read by the
    // small consumers below that actually need it).
    final sheetsState = ref.watch(sheetsContentProvider);
    final sheet = sheetsState.current;

    if (sheet == null) {
      // A1: on a genuinely empty project, lead with a one-time, dismissible
      // orientation card naming the five-step workflow. It sits ABOVE the
      // branded empty-state card (which keeps carrying its own Import / template
      // actions), and disappears for good once the machine-local "seen" flag is
      // latched — so a returning user just sees the empty state.
      final seenFirstRun = ref.watch(appSettingsProvider).seenFirstRun;
      return ColoredBox(
        color: colors.canvas,
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(MechXSpacing.lg),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (!seenFirstRun) ...[
                  FirstRunOrientationCard(
                    // Latch on BOTH paths so the one-time card never returns —
                    // taking the primary "Import a plan" action counts as
                    // having seen the orientation just as much as dismissing it
                    // (otherwise a later File -> New re-shows it).
                    onImport: () {
                      ref.read(appSettingsProvider.notifier).markFirstRunSeen();
                      importPlan(context, ref);
                    },
                    onDismiss: () => ref
                        .read(appSettingsProvider.notifier)
                        .markFirstRunSeen(),
                  ),
                  const SizedBox(height: MechXSpacing.md),
                ],
                // A branded empty-state card (the shared one, matching the
                // electrical workspace's), not bare text — and it CARRIES its
                // actions (the Apple empty-state rule) instead of describing
                // buttons that live elsewhere.
                MechXEmptyStateCard(
                  title: 'No sheet loaded',
                  body: 'Import a PDF floor plan to begin — then calibrate its '
                      'scale and draw on the Plumbing, HVAC and Electrical '
                      'layers.',
                  actions: [
                    MechXButton(
                      label: 'Import plan...',
                      primary: true,
                      onPressed: () => importPlan(context, ref),
                    ),
                    MechXButton(
                      label: 'New from template...',
                      onPressed: () => showTemplatesDialog(context),
                    ),
                    // A1: a zero-file way to try the app — mirrors the
                    // electrical workspace's 'Load sample project'. Latches
                    // the first-run flag too (same reasoning as onImport
                    // above), since loading the sample is just as much
                    // "having seen the orientation" as importing a real plan.
                    MechXButton(
                      label: context.strings(StringKey.layoutLoadSampleProject),
                      onPressed: () {
                        ref.read(appSettingsProvider.notifier).markFirstRunSeen();
                        loadSampleLayoutProject(ref);
                      },
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      );
    }

    final content = host.contentFor(sheet);
    final calibrating = ref.watch(calibrationControllerProvider).isActive;
    final drawing =
        ref.watch(networkControllerProvider.select((d) => d.isDrawing));
    // A4: has anything been drawn yet? The first-draw hint teaches the primary
    // gesture only until the very first node lands anywhere in the network.
    final hasDrawing = ref.watch(networkControllerProvider
        .select((d) => d.network.nodes.isNotEmpty));
    final showHeatmap = ref.watch(showHeatmapProvider);
    final calibration =
        ref.watch(projectControllerProvider).calibrationFor(sheet.id);
    final calibrated = calibration != null;

    final levelCount = ref.watch(projectControllerProvider).building.levelCount;
    final floorIndex = sheetsState.floorFor(sheet.id, levelCount);

    final active = ref.watch(activeDisciplineProvider);
    final visible = ref.watch(layerVisibilityProvider);
    final mechanicalActive = active.isMechanical;
    final electricalActive = active == DisciplineLayer.electrical;
    final electricalVisible = visible.contains(DisciplineLayer.electrical);
    // Any mechanical layer visible? (Plumbing or HVAC.)
    final mechanicalVisible = visible.any((l) => l.isMechanical);
    final measureMode = ref.watch(measureModeProvider);
    final tankMode = ref.watch(tankModeProvider);
    final roomMode = ref.watch(roomModeProvider);
    final refLineMode = ref.watch(refLineModeProvider);
    final gridMode = ref.watch(gridModeProvider);
    // ANY annotation mode (measure / tank / room / ref line / grid) owns the
    // clicks: the selection + drop overlays and the first-draw hint stand down.
    final anyMode = ref.watch(canvasModeActiveProvider) != null;
    final commandActive =
        ref.watch(basePointCommandProvider.select((c) => c != null));

    // G3/F3: the on-canvas tool cluster appears whenever the drawing TOOLS are
    // not otherwise reachable — the inspector collapsed (the canvas-focus state)
    // OR its DRAW section collapsed. Those two fixes used to compose into a dead
    // state: DRAW auto-collapses the instant the first element lands
    // (`defaultExpanded: !networkExists`), while the cluster mounted only for a
    // collapsed inspector, so the everyday Layout state had NO visible tool. The
    // Draw key/default mirrors `project_panel`'s `DisclosureSection` exactly, so
    // the two can never disagree about what "expanded" means.
    // G1: the network nodes on THIS sheet/floor are the minimap's content
    // landmarks (content-pixel space, mapped like the sheet substrate).
    final inspectorCollapsed = ref.watch(inspectorCollapsedProvider);
    // Drafting-feel perf: watch only the facts this stack branches on, so a
    // drag frame (which replaces the network) does not rebuild every overlay.
    final networkExists = ref.watch(networkControllerProvider.select(
        (d) => d.network.nodes.isNotEmpty || d.network.edges.isNotEmpty));
    final drawSectionExpanded =
        ref.watch(sectionExpandedProvider(SectionKey('Draw', !networkExists)));
    final showToolCluster = inspectorCollapsed || !drawSectionExpanded;

    // Hold-Space pan: the interactive overlays stand down (IgnorePointer) so a
    // left-drag reaches the CanvasView's pan, with the default grab cursor.
    final spaceHeld = host._spaceHeld;
    // The honest cursor for the active mode (the canvas otherwise advertises a
    // grab-pan that the overlays repurpose): precise while a placement/measure
    // tool or calibration owns the click, the plain arrow in Select mode, and
    // the default grab affordance only while Space-pan actually pans.
    final MouseCursor? canvasCursor = spaceHeld
        ? null
        : (calibrating ||
                (mechanicalActive &&
                    (drawing || measureMode || tankMode || roomMode || gridMode))
            ? SystemMouseCursors.precise
            : SystemMouseCursors.basic);

    return Listener(
      // Middle-button drag pans, mouse-wheel zooms — both handled above the
      // opaque overlays that would otherwise swallow the events.
      onPointerSignal: (e) => host.scrollZoom(e, sheet.id),
      onPointerDown: (e) => host.midPanDown(e, sheet.id),
      onPointerMove: (e) => host.midPanMove(e, sheet.id),
      // Item 6 — where Shift+Space cycles the pick. Published from HERE (an
      // ancestor of every overlay) because the opaque node handles would
      // hide a hover from the selection layer exactly where elements overlap.
      // Read, never watched: a pointer move rebuilds nothing.
      onPointerHover: (e) => host.publishPickCursor(e, sheet.id, floorIndex),
      onPointerUp: (_) => host.midPanEnd(),
      onPointerCancel: (_) => host.midPanEnd(),
      child: Stack(
      children: [
        // The PDF sheet, pannable/zoomable — drives the shared viewport.
        Positioned.fill(
          child: CanvasView(
            key: host.canvasKeyFor(sheet.id),
            contentSize: sheet.sizePx,
            // The LIVE viewport (consumed only in CanvasView.initState): the
            // content snapshot's viewports are stale by design (pan frames
            // never rebuild it), so a remount after Layout -> Riser -> Layout
            // must restore the user's last zoom/pan — never re-fit, and never
            // paint the substrate at an old transform while the overlays map
            // through the live `sheetViewportProvider`.
            initialTransform:
                ref.read(sheetsControllerProvider).viewportFor(sheet.id),
            background: colors.canvas,
            gridColor: colors.gridLine,
            // A calibrated sheet snaps the grid minors to a round 1-2-5 metre
            // ladder (majors on the 4x multiple); uncalibrated keeps the
            // default 32 px texture.
            gridWorldStep: calibration == null
                ? null
                : calibratedGridWorldStep(calibration.metersPerPixel),
            cursor: canvasCursor,
            // E2: arrows nudge the mechanical selection by the grid step; with
            // nothing selected the host returns false and the canvas pans.
            onDirectionalKey: host.handleDirectionalKey,
            // The ancestor Listener pans middle-drags (above the overlays).
            externalMiddlePan: true,
            // G1: publish the live viewport for the on-canvas minimap.
            viewportSink: host._minimapViewport,
            onTransformChanged: (t) => ref
                .read(sheetsControllerProvider.notifier)
                .setViewport(sheet.id, t),
            child: content,
          ),
        ),
        // Heatmap (mechanical solve) — only when a mechanical layer is visible.
        if (showHeatmap && mechanicalVisible)
          Positioned.fill(
            // P1 — every canvas layer paints into its OWN layer, so a repaint
            // in one (a marquee frame, the rubber band, a hover chip) never
            // re-runs another's painter (they used to share the app root's
            // boundary: any repaint re-painted the whole floor's network).
            child: RepaintBoundary(
              child: HeatmapLayer(
                sheetId: sheet.id,
                floorIndex: floorIndex,
                contentSize: sheet.sizePx,
              ),
            ),
          ),
        // Mechanical network — layer-filtered (faded/hidden per discipline).
        if (mechanicalVisible)
          Positioned.fill(
            child: RepaintBoundary(
              child: NetworkLayer(
                sheetId: sheet.id,
                floorIndex: floorIndex,
                layerFiltered: true,
              ),
            ),
          ),
        // Electrical layer — interactive when active, faded when a coordination
        // layer, hidden when toggled off.
        if (electricalVisible)
          Positioned.fill(
            child: IgnorePointer(
              ignoring: spaceHeld,
              // The shared viewport transform (persisted per-sheet) is what the
              // electrical layer reads, so both disciplines ride the SAME
              // pan/zoom — watched HERE so only this layer follows a pan frame.
              child: Consumer(builder: (context, ref, _) => ElectricalLayoutLayer(
                transform: ref.watch(sheetViewportProvider(sheet.id)) ??
                    const ViewportTransform(),
                sheetId: sheet.id,
                floorIndex: floorIndex,
                interactive: electricalActive,
                onEditPanel: host.onEditPanel,
                onEditCircuit: host.onEditCircuit,
                onPanelMenu: host.onPanelMenu,
                onCircuitMenu: host.onCircuitMenu,
              )),
            ),
          ),
        // Measurement annotations — saved dimensions always render (when a
        // mechanical layer is visible); the measure tool captures taps only when
        // active (and never while drawing/calibrating).
        if (mechanicalVisible && !calibrating)
          Positioned.fill(
            child: RepaintBoundary(
              child: IgnorePointer(
              ignoring: spaceHeld,
              child: MeasurementOverlay(
                sheetId: sheet.id,
                floorIndex: floorIndex,
                active: mechanicalActive && measureMode && !drawing,
              ),
            )),
          ),
        // Tank areas — saved footprints always render (mechanical layer visible);
        // the tank tool captures a drag only when active.
        if (mechanicalVisible && !calibrating)
          Positioned.fill(
            child: RepaintBoundary(
              child: IgnorePointer(
              ignoring: spaceHeld,
              child: TankOverlay(
                sheetId: sheet.id,
                floorIndex: floorIndex,
                active: mechanicalActive && tankMode && !drawing,
              ),
            )),
          ),
        // Room/zone areas — saved footprints always render (mechanical layer
        // visible); the room tool captures a drag only when active.
        if (mechanicalVisible && !calibrating)
          Positioned.fill(
            child: RepaintBoundary(
              child: IgnorePointer(
              ignoring: spaceHeld,
              child: RoomOverlay(
                sheetId: sheet.id,
                floorIndex: floorIndex,
                active: mechanicalActive && roomMode && !drawing,
              ),
            )),
          ),
        // Reference lines (B12) — saved construction lines always render (a
        // mechanical layer visible); the Ref line trace tool captures clicks only
        // when active. They double as the plan snap surface + the N4 grid seed.
        if (mechanicalVisible && !calibrating)
          Positioned.fill(
            child: RepaintBoundary(
              child: IgnorePointer(
              ignoring: spaceHeld,
              child: ReferenceLineOverlay(
                sheetId: sheet.id,
                active: mechanicalActive && refLineMode && !drawing,
              ),
            )),
          ),
        // Round K — the structural grid. Its lines + bubbles show on EVERY
        // Layout layer (it is the setting-out reference of the whole sheet);
        // the tool captures clicks only on a mechanical layer. With no
        // gridline and the tool off the overlay builds nothing.
        if (!calibrating)
          Positioned.fill(
            child: RepaintBoundary(
              child: IgnorePointer(
              ignoring: spaceHeld,
              child: GridOverlay(
                sheetId: sheet.id,
                active: mechanicalActive && gridMode && !drawing,
              ),
            )),
          ),
        // Mechanical drawing / drop / selection overlays — ONLY when a mechanical
        // layer is active (so editing routes to the active discipline). The
        // selection/drop overlays stand down while the measure tool is on.
        if (mechanicalActive && drawing)
          Positioned.fill(
            // L3 — hold-Space pans mid-draw: the draw overlay stands down so
            // the drag reaches the CanvasView (the pending run is kept).
            child: RepaintBoundary(
              child: IgnorePointer(
                ignoring: spaceHeld,
                child: DrawingOverlay(
                  sheetId: sheet.id,
                  floorIndex: floorIndex,
                  levelCount: levelCount,
                ),
              ),
            ),
          ),
        if (mechanicalActive &&
            !drawing &&
            !calibrating &&
            !anyMode)
          Positioned.fill(
            child: RepaintBoundary(
              child: IgnorePointer(
                ignoring: spaceHeld,
                child: NetworkSelectionOverlay(
                  sheetId: sheet.id,
                  floorIndex: floorIndex,
                  onFitView: host.fitViewFor(sheet.id),
                ),
              ),
            ),
          ),
        // The drop target sits ABOVE the selection overlay so a dragged palette
        // card is hit-tested before the (opaque-handle-bearing) selection layer
        // swallows it. It IgnorePointer's itself when nothing is being dragged,
        // so normal taps still fall through to selection underneath.
        if (mechanicalActive &&
            !drawing &&
            !calibrating &&
            !anyMode)
          Positioned.fill(
            child: RepaintBoundary(
              child: IgnorePointer(
                ignoring: spaceHeld,
                child:
                    DropOverlay(sheetId: sheet.id, floorIndex: floorIndex),
              ),
            ),
          ),
        // M8 — a live base-point Move / Copy / Rotate owns the clicks (above
        // the selection + drop overlays): base / target picks, the ghost and
        // the rubber band. Mounted only while a command is armed.
        if (mechanicalActive && commandActive && !drawing && !calibrating)
          Positioned.fill(
            child: RepaintBoundary(
              child: IgnorePointer(
                ignoring: spaceHeld,
                child: BasePointOverlay(
                    sheetId: sheet.id, floorIndex: floorIndex),
              ),
            ),
          ),
        if (calibrating)
          Positioned.fill(child: CalibrationOverlay(sheetId: sheet.id)),
        // Round L — the Straighten preview (dashed proposed legs + bend
        // dots); renders nothing while no preview is open.
        if (mechanicalVisible && !calibrating)
          Positioned.fill(
              child: StraightenPreviewOverlay(sheetId: sheet.id)),
        // Round 31 (ui-simplicity-4) — the top-centre 'Set drawing scale'
        // pill is gone from Layout: the floor breadcrumb's tappable
        // ' · Not calibrated' tail (rendered beside every Layout sheet) states
        // the same condition and starts the same calibration.
        // A4: first-draw hint — a quiet, non-interactive nudge over a
        // calibrated-but-empty mechanical canvas teaching the primary draw
        // gesture. Shown only while idle (Select, no active mode) so it never
        // collides with the mode pill, and gated off the moment anything is
        // drawn. IgnorePointer so it never eats a drawing tap.
        if (mechanicalActive &&
            calibrated &&
            !calibrating &&
            !drawing &&
            !anyMode &&
            !hasDrawing)
          const Positioned(
            top: MechXSpacing.md,
            left: 0,
            right: 0,
            child: Center(child: IgnorePointer(child: FirstDrawHint())),
          ),
        // On-canvas mode pill — the active tool made visible on the canvas
        // itself (renders nothing in Select mode). Drops below the calibrate
        // nudge when both are up.
        if (mechanicalActive && !calibrating)
          Positioned(
            top: (!calibrated) ? MechXSpacing.md + 40 : MechXSpacing.md,
            left: 0,
            right: 0,
            child: const Center(child: ModePill()),
          ),
        // On-canvas service-colour legend chip (bottom-left, above the zoom
        // cluster) — the colour key for the ACTIVE layer's services while
        // drawing (E5). Self-hides on the electrical layer (no service colours);
        // default ON, so the plumbing key is always in reach.
        Positioned(
          left: MechXSpacing.md,
          bottom: MechXSpacing.md + 44,
          child: const ServiceLegendChip(),
        ),
        // On-canvas zoom controls (bottom-left) — the same cluster the
        // electrical canvas shows, so both workspaces share the affordance.
        Positioned(
          left: MechXSpacing.md,
          bottom: MechXSpacing.md,
          child: Consumer(builder: (context, ref, _) => ZoomControls(
            onIn: () => host.canvasKeyFor(sheet.id).currentState?.zoomIn(),
            onOut: () => host.canvasKeyFor(sheet.id).currentState?.zoomOut(),
            onFit: () => host.canvasKeyFor(sheet.id).currentState?.fitView(),
            // Work item 9: the live zoom read-out (moved off the top bar);
            // tapping it eases back to 100%.
            // P13 — only the rounded % read-out: a pan frame (same zoom) no
            // longer rebuilds the zoom cluster.
            percentLabel: ref.watch(sheetViewportProvider(sheet.id)
                .select(_zoomPercent)),
            onResetZoom: () =>
                host.canvasKeyFor(sheet.id).currentState?.zoomTo(1.0),
          )),
        ),
        // Persistent "(?) Canvas guide" (top-left) — the same affordance the
        // electrical canvas advertises, now lifted to the mechanical Layout
        // canvas so right-click size/material + drag gestures are discoverable.
        // The gesture list is scoped to the active layer.
        Positioned(
          left: MechXSpacing.md,
          top: MechXSpacing.sm,
          child: CanvasGuideButton(
            open: host._showGuide,
            onToggle: host.toggleGuide,
          ),
        ),
        if (host._showGuide)
          Positioned(
            left: MechXSpacing.md,
            top: 48,
            child: CanvasGuideLegend(
              items: electricalActive
                  ? _electricalLayerGuideItems
                  : _mechanicalLayerGuideItems,
              onClose: host.closeGuide,
            ),
          ),
        // On-canvas minimap (top-right) — a scaled overview of the sheet + drawn
        // content + the live viewport rectangle; tap/drag to recenter (G1).
        // Placed top-right, clear of every other overlay: the zoom cluster
        // (bottom-left), the (?) guide (top-left), the mode pill (top-centre),
        // the inspector-collapse chevron (which sits OUTSIDE the canvas, to its
        // right) and the heatmap legend (bottom-right, on golden 03).
        Positioned(
          right: MechXSpacing.md,
          top: MechXSpacing.sm,
          child: ValueListenableBuilder<MinimapViewport?>(
            valueListenable: host._minimapViewport,
            builder: (context, vp, _) => Consumer(
                builder: (context, ref, _) => CanvasMinimap(
              contentSize: sheet.sizePx,
              // G1: the network nodes on THIS sheet/floor are the minimap's
              // content landmarks (content-pixel space).
              markers: ref
                  .watch(_minimapMarkersProvider((sheet.id, floorIndex)))
                  .points,
              viewport: vp,
              onRecenter: (world) => host
                  .canvasKeyFor(sheet.id)
                  .currentState
                  ?.centreOnWorld(world),
            )),
          ),
        ),
        // On-canvas tool cluster (left edge, vertically centred) — SWITCH the
        // primary draw tools (Select / Run / Riser) + the active-layer service
        // without the inspector (G3/F3). Shown when a mechanical layer is active
        // (and calibration isn't owning the click) AND the tools are not already
        // reachable in the inspector — i.e. the inspector is collapsed OR its
        // DRAW section is. Its tool taps route through the same `_armTool` the
        // single-key shortcuts use (shared mutual exclusion).
        if (mechanicalActive && !calibrating && showToolCluster)
          Positioned(
            left: MechXSpacing.md,
            top: 0,
            bottom: 0,
            child: Align(
              alignment: Alignment.centerLeft,
              child: CanvasToolCluster(
                onSelect: () => host._armTool(null),
                onRun: () => host._armTool(CanvasToolKind.run),
                onRiser: () => host._armTool(CanvasToolKind.riser),
              ),
            ),
          ),
        // Smart input bar (bottom-centre) — precise entry while drawing a run,
        // placing a base-point Move / Copy / Rotate, or stretching a run end
        // by its grip. Renders nothing unless one of those is live, so idle is
        // unchanged.
        if (mechanicalActive)
          Positioned(
            left: 0,
            right: 0,
            bottom: MechXSpacing.md,
            child: Center(
              child: SmartInputBar(
                key: host._smartBarKey,
                sheetId: sheet.id,
                floorIndex: floorIndex,
              ),
            ),
          ),
      ],
      ),
    );
  }
}

/// Gesture-help for the mechanical (Plumbing / HVAC) layer of the Layout canvas.
const _mechanicalLayerGuideItems = <String>[
  'Tool keys: V select · R run · E riser · M measure · K tank · B room',
  'Number keys 1-N pick the active layer service; Enter repeats the last tool',
  'O / F8 toggles ortho; hold Shift while drawing for a free angle',
  'While drawing: type a length + Enter (or @x,y / length<angle, mm, 0 = east, CCW +); Enter or Space ends the run; Backspace undoes the last point',
  'G / C / T move, copy or rotate the selection from a picked base point; click the target or type @x,y, length<angle or an angle + Enter',
  'Dragging a run end? Type its length + Enter to set it exactly',
  'Shift+Space cycles the pick among overlapping elements under the cursor',
  'Drag the blue outlet out of a hovered/selected node to lay a run',
  'Drag a Terminal onto a main to branch it (it tees into the run)',
  'Right-click a segment to set its size (inches) or material',
  'Drag a segment endpoint to resize it — it snaps to nearby fittings',
  'Left-click to select; Shift+click or rubber-band for multi-select',
  'Arrow keys nudge the selection; drag a selected node to move the group',
  'Middle-drag or hold Space to pan; scroll to zoom; F fits the view; double middle-click zooms to the drawing',
  'Risers drawn here stack vertically in the Riser view (left nav)',
];

/// Gesture-help for the electrical layer of the Layout canvas.
const _electricalLayerGuideItems = <String>[
  'Drag a Load card onto a panel to wire it (creates the MCB)',
  'Double-click a panel or circuit to edit it',
  'Right-click a panel or circuit for Edit / Duplicate / Delete',
  'Drag a placed panel or load to move it on the plan',
  'Drag the empty canvas to pan; scroll to zoom',
  // D7: cross-reference to the standalone Electrical workspace, mirroring the
  // mechanical list's Riser cross-reference — both read/write the SAME
  // electrical model, just two different projections of it.
  'Panels and loads placed here also appear in the Electrical workspace (left nav)',
];

/// A one-shot entrance: scales from ~0.94 → 1.0 and fades 0 → 1 over
/// [MechXMotion.appear] the first (and only) time it's built. Transient motion
/// — no at-rest pixel change once settled.
class _EntranceScaleFade extends StatelessWidget {
  final Widget child;
  final Alignment alignment;
  const _EntranceScaleFade({
    required this.child,
    this.alignment = Alignment.center,
  });

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0.0, end: 1.0),
      duration: MechXMotion.appear,
      curve: MechXMotion.standard,
      child: child,
      builder: (context, t, child) => Opacity(
        opacity: t.clamp(0.0, 1.0),
        child: Transform.scale(
          scale: 0.94 + 0.06 * t,
          alignment: alignment,
          child: child,
        ),
      ),
    );
  }
}
