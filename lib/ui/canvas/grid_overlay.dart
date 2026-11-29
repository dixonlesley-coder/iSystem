import 'dart:math' as math;

import 'package:flutter/gestures.dart'
    show DragStartBehavior, kPrimaryButton;
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mechx_engine/geometry/structural_grid.dart';

import '../../store/app_state.dart' show statusMessageProvider;
import '../../store/grid_store.dart';
import '../../store/grid_tool_store.dart';
import '../../store/sheets_store.dart';
import '../theme/mechx_theme.dart';
import 'armed_delete.dart';
import 'grid_label_dialog.dart';
import 'underlay_snap_service.dart';
import 'viewport.dart';

/// Screen radius of an on-canvas grid bubble.
const double kGridOverlayBubbleR = 11;

/// How near (screen px) a click must be to a gridline to pick it.
const double kGridOverlayPickPx = 6;

/// A second click nearer than this (screen px) to the first gives no
/// direction, so it places nothing.
const double kGridOverlayMinDirectionPx = 4;

/// The round-K **Grid** tool for one sheet. Always renders the sheet's
/// gridlines (chain-dashed lines across the sheet, bubbles pinned to the
/// visible top / left edge); when [active] it captures the tool's gestures:
///
///  * click 1 fixes a point ON the new line, click 2 gives its direction —
///    the dominant direction from click 1 (|dx| >= |dy| ⇒ a horizontal ROW
///    line, else a vertical COLUMN line);
///  * a click on a line selects it; a drag moves it perpendicular to itself
///    (one undo step on release; a refused drop snaps back);
///  * a double click on a bubble edits the label;
///  * a secondary click is the armed two-click delete;
///  * with 'Move grid' armed, two clicks shift the whole grid.
///
/// With no gridline and the tool off it builds NOTHING (`SizedBox.shrink`),
/// so a grid-free project's canvas is unchanged. When inactive it is
/// pointer-transparent.
class GridOverlay extends ConsumerStatefulWidget {
  final String sheetId;
  final bool active;

  const GridOverlay({super.key, required this.sheetId, required this.active});

  @override
  ConsumerState<GridOverlay> createState() => _GridOverlayState();
}

class _GridOverlayState extends ConsumerState<GridOverlay> {
  Offset? _hover; // cursor (world, snapped)
  String? _dragId;
  double? _dragPos; // the dragged line's live position (sheet px)
  final _armed = ArmedSecondaryDelete();

  // Double-click detection on a bubble (pointer timestamps, so it is exact
  // under a test clock and never delays a single click).
  Duration? _lastBubbleUp;
  String? _lastBubbleId;

  @override
  void didUpdateWidget(GridOverlay old) {
    super.didUpdateWidget(old);
    if (!widget.active || old.sheetId != widget.sheetId) {
      _hover = null;
      _dragId = null;
      _dragPos = null;
      _armed.disarm();
      _lastBubbleId = null;
    }
    if (old.sheetId != widget.sheetId) {
      // The tool's selection / pending point belong to the sheet it was on.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) ref.read(gridToolProvider.notifier).reset();
      });
    }
  }

  ViewportTransform get _transform =>
      ref.read(sheetsControllerProvider).viewportFor(widget.sheetId) ??
      const ViewportTransform();

  List<GridLine> get _lines => [
        for (final l in ref.read(gridLinesProvider))
          if (l.sheetId == widget.sheetId) l,
      ];

  /// Snap a world point to the plan (DXF linework / reference lines / PDF
  /// ink) — never to the grid itself.
  Offset _snap(Offset world, ViewportTransform t) =>
      underlaySnapFor(ref, widget.sheetId, t.scale, includeGrid: false)
          ?.call(world) ??
      world;

  double _screenPos(GridLine l, ViewportTransform t) =>
      l.family == GridFamily.column
          ? t.worldToScreen(Offset(l.position, 0)).dx
          : t.worldToScreen(Offset(0, l.position)).dy;

  Offset _bubbleCentre(GridLine l, ViewportTransform t) {
    const edge = kGridOverlayBubbleR + 6;
    final s = _screenPos(l, t);
    return l.family == GridFamily.column ? Offset(s, edge) : Offset(edge, s);
  }

  /// The gridline whose BUBBLE is under [local], or null.
  String? _bubbleAt(Offset local) {
    final t = _transform;
    for (final l in _lines) {
      if ((_bubbleCentre(l, t) - local).distance <= kGridOverlayBubbleR + 2) {
        return l.id;
      }
    }
    return null;
  }

  /// The gridline under [local] (its bubble, else the nearest line within
  /// [kGridOverlayPickPx]), or null.
  String? _lineAt(Offset local) {
    final bubble = _bubbleAt(local);
    if (bubble != null) return bubble;
    final t = _transform;
    String? best;
    var bestD = double.infinity;
    for (final l in _lines) {
      final d = (l.family == GridFamily.column ? local.dx : local.dy) -
          _screenPos(l, t);
      if (d.abs() < bestD) {
        bestD = d.abs();
        best = l.id;
      }
    }
    return bestD <= kGridOverlayPickPx ? best : null;
  }

  GridFamily? _familyBetween(Offset from, Offset to, ViewportTransform t) {
    final d = (to - from) * t.scale;
    if (d.distance < kGridOverlayMinDirectionPx) return null;
    // The dominant direction of the drawn stroke: a mostly-horizontal stroke
    // is a horizontal (ROW) line, a mostly-vertical one a COLUMN line.
    return d.dx.abs() >= d.dy.abs() ? GridFamily.row : GridFamily.column;
  }

  void _onTapUp(TapUpDetails d) {
    final t = _transform;
    final local = d.localPosition;
    final tool = ref.read(gridToolProvider);
    final ctrl = ref.read(gridToolProvider.notifier);
    final world = _snap(t.screenToWorld(local), t);

    if (tool.moveArmed) {
      if (tool.moveFrom == null) {
        ctrl.setMoveFrom(world);
      } else {
        gridShiftSheet(ref.read, widget.sheetId, world - tool.moveFrom!);
      }
      return;
    }
    if (tool.pending != null) {
      final family = _familyBetween(tool.pending!, world, t);
      if (family == null) return; // no direction yet — keep the first point
      gridPlaceLine(
        ref.read,
        sheetId: widget.sheetId,
        family: family,
        position:
            family == GridFamily.column ? tool.pending!.dx : tool.pending!.dy,
      );
      return;
    }
    final hit = _lineAt(local);
    if (hit != null) {
      ctrl.select(hit);
      return;
    }
    ctrl.setPending(world);
  }

  void _onPointerUp(PointerUpEvent e) {
    // Secondary button: the armed two-click delete.
    final outcome = _armed.pointerUp(e, _lineAt(e.localPosition));
    if (outcome.id != null) {
      final status = ref.read(statusMessageProvider.notifier);
      switch (outcome.action) {
        case ArmedDeleteAction.none:
          break;
        case ArmedDeleteAction.armed:
          status.showStatus('Right-click again to delete the grid line');
        case ArmedDeleteAction.deleted:
          ref.read(gridLinesProvider.notifier).remove(outcome.id!);
          if (ref.read(gridToolProvider).selectedId == outcome.id) {
            ref.read(gridToolProvider.notifier).select(null);
          }
          status.showStatus('Grid line deleted');
      }
      return;
    }
    // Primary button on a bubble: a second click within 400 ms edits it.
    if (_primaryDown) {
      final bubble = _bubbleAt(e.localPosition);
      final last = _lastBubbleUp;
      if (bubble != null &&
          bubble == _lastBubbleId &&
          last != null &&
          e.timeStamp - last <= const Duration(milliseconds: 400)) {
        _lastBubbleId = null;
        _lastBubbleUp = null;
        showGridLabelDialog(context, ref, bubble);
      } else {
        _lastBubbleId = bubble;
        _lastBubbleUp = bubble == null ? null : e.timeStamp;
      }
    }
  }

  bool _primaryDown = false;

  void _onPointerDown(PointerDownEvent e) {
    _primaryDown = e.buttons == kPrimaryButton;
    _armed.pointerDown(e);
  }

  void _onPanStart(DragStartDetails d) {
    final tool = ref.read(gridToolProvider);
    if (tool.moveArmed || tool.pending != null) return;
    final hit = _lineAt(d.localPosition);
    if (hit == null) return;
    ref.read(gridToolProvider.notifier).select(hit);
    final line = _lines.firstWhere((l) => l.id == hit);
    setState(() {
      _dragId = hit;
      _dragPos = line.position;
    });
  }

  void _onPanUpdate(DragUpdateDetails d) {
    final id = _dragId;
    if (id == null) return;
    final line = _lines.where((l) => l.id == id).firstOrNull;
    if (line == null) return;
    final t = _transform;
    final world = _snap(t.screenToWorld(d.localPosition), t);
    setState(() => _dragPos =
        line.family == GridFamily.column ? world.dx : world.dy);
  }

  void _onPanEnd([DragEndDetails? _]) {
    final id = _dragId, pos = _dragPos;
    setState(() {
      _dragId = null;
      _dragPos = null;
    });
    if (id == null || pos == null) return;
    // One undo step on release; a refused drop leaves the line where it was.
    gridMoveLine(ref.read, id, pos);
  }

  void _onHover(Offset local) {
    final t = _transform;
    final world = _snap(t.screenToWorld(local), t);
    final pending = ref.read(gridToolProvider).pending;
    if (pending != null) {
      ref
          .read(gridToolProvider.notifier)
          .setPendingFamily(_familyBetween(pending, world, t));
    }
    setState(() => _hover = world);
  }

  @override
  Widget build(BuildContext context) {
    final all = ref.watch(gridLinesProvider);
    final mine = [for (final l in all) if (l.sheetId == widget.sheetId) l];
    if (mine.isEmpty && !widget.active) return const SizedBox.shrink();

    final transform = ref.watch(sheetViewportProvider(widget.sheetId)) ??
        const ViewportTransform();
    final sheetSize = ref.watch(sheetsContentProvider
        .select((s) => s.sheetById(widget.sheetId)?.sizePx));
    final tool = ref.watch(gridToolProvider);
    final colors = context.colors;

    final painter = _GridPainter(
      lines: mine,
      transform: transform,
      sheetSize: sheetSize,
      selectedId: widget.active ? tool.selectedId : null,
      dragId: _dragId,
      dragPos: _dragPos,
      pending: widget.active ? tool.pending : null,
      pendingFamily: widget.active ? tool.pendingFamily : null,
      hover: widget.active ? _hover : null,
      moveFrom: widget.active ? tool.moveFrom : null,
      lineColor: colors.textMuted,
      accent: colors.accent,
      bubbleFill: colors.surface,
      textColor: colors.textPrimary,
    );

    if (!widget.active) {
      return IgnorePointer(
        child: CustomPaint(size: Size.infinite, painter: painter),
      );
    }

    return MouseRegion(
      cursor: SystemMouseCursors.precise,
      onHover: (e) => _onHover(e.localPosition),
      child: Listener(
        onPointerDown: _onPointerDown,
        onPointerUp: _onPointerUp,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          // The drag is hit-tested where the pointer went DOWN (not where
          // the drag was recognised, a few pixels on), so a line is grabbed
          // by the point that was pressed.
          dragStartBehavior: DragStartBehavior.down,
          onTapUp: _onTapUp,
          onPanStart: _onPanStart,
          onPanUpdate: _onPanUpdate,
          onPanEnd: _onPanEnd,
          onPanCancel: _onPanEnd,
          child: CustomPaint(size: Size.infinite, painter: painter),
        ),
      ),
    );
  }
}

class _GridPainter extends CustomPainter {
  final List<GridLine> lines;
  final ViewportTransform transform;
  final Size? sheetSize;
  final String? selectedId;
  final String? dragId;
  final double? dragPos;
  final Offset? pending;
  final GridFamily? pendingFamily;
  final Offset? hover;
  final Offset? moveFrom;
  final Color lineColor;
  final Color accent;
  final Color bubbleFill;
  final Color textColor;

  _GridPainter({
    required this.lines,
    required this.transform,
    required this.sheetSize,
    required this.selectedId,
    required this.dragId,
    required this.dragPos,
    required this.pending,
    required this.pendingFamily,
    required this.hover,
    required this.moveFrom,
    required this.lineColor,
    required this.accent,
    required this.bubbleFill,
    required this.textColor,
  });

  /// A chain line: long dash, gap, short dash, gap.
  void _chain(Canvas canvas, Offset a, Offset b, Paint paint) {
    final delta = b - a;
    final len = delta.distance;
    if (len < 0.5) return;
    final dir = delta / len;
    const pattern = [14.0, 4.0, 3.0, 4.0];
    var d = 0.0;
    var i = 0;
    while (d < len) {
      final seg = pattern[i % pattern.length];
      if (i.isEven) {
        canvas.drawLine(a + dir * d, a + dir * math.min(d + seg, len), paint);
      }
      d += seg;
      i++;
    }
  }

  /// The screen span of a line of [family] at world [pos], clipped to the
  /// canvas: the whole sheet plus the allowed outside margin (the whole
  /// canvas when the sheet size is unknown).
  (Offset, Offset) _span(GridFamily family, double pos, Size size) {
    final s = sheetSize;
    if (family == GridFamily.column) {
      final x = transform.worldToScreen(Offset(pos, 0)).dx;
      var y0 = 0.0, y1 = size.height;
      if (s != null) {
        final m = s.height * kGridOutsideSheetFraction;
        y0 = math.max(y0, transform.worldToScreen(Offset(0, -m)).dy);
        y1 = math.min(y1, transform.worldToScreen(Offset(0, s.height + m)).dy);
      }
      return (Offset(x, y0), Offset(x, y1));
    }
    final y = transform.worldToScreen(Offset(0, pos)).dy;
    var x0 = 0.0, x1 = size.width;
    if (s != null) {
      final m = s.width * kGridOutsideSheetFraction;
      x0 = math.max(x0, transform.worldToScreen(Offset(-m, 0)).dx);
      x1 = math.min(x1, transform.worldToScreen(Offset(s.width + m, 0)).dx);
    }
    return (Offset(x0, y), Offset(x1, y));
  }

  void _bubble(Canvas canvas, Offset c, String label, Color stroke) {
    canvas.drawCircle(c, kGridOverlayBubbleR, Paint()..color = bubbleFill);
    canvas.drawCircle(
      c,
      kGridOverlayBubbleR,
      Paint()
        ..color = stroke
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2,
    );
    final tp = TextPainter(
      text: TextSpan(
        text: label,
        style: TextStyle(
          fontFamily: 'Roboto',
          fontSize: label.length >= 3 ? 8.5 : 10.5,
          fontWeight: FontWeight.w600,
          color: stroke == accent ? accent : textColor,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, c - Offset(tp.width / 2, tp.height / 2));
  }

  @override
  void paint(Canvas canvas, Size size) {
    const edge = kGridOverlayBubbleR + 6;
    for (final l in lines) {
      final selected = l.id == selectedId;
      final pos = (l.id == dragId && dragPos != null) ? dragPos! : l.position;
      final color = selected ? accent : lineColor;
      final (a, b) = _span(l.family, pos, size);
      _chain(
        canvas,
        a,
        b,
        Paint()
          ..color = color
          ..strokeWidth = selected ? 1.6 : 1.0
          ..style = PaintingStyle.stroke,
      );
      final c = l.family == GridFamily.column
          ? Offset(a.dx, edge)
          : Offset(edge, a.dy);
      _bubble(canvas, c, l.label, color);
    }
    final preview = Paint()
      ..color = accent
      ..strokeWidth = 1.2
      ..style = PaintingStyle.stroke;
    final p = pending;
    if (p != null) {
      canvas.drawCircle(transform.worldToScreen(p), 3.5, Paint()..color = accent);
      final f = pendingFamily;
      if (f != null) {
        final (a, b) =
            _span(f, f == GridFamily.column ? p.dx : p.dy, size);
        _chain(canvas, a, b, preview);
      }
    }
    final m = moveFrom;
    if (m != null) {
      final ms = transform.worldToScreen(m);
      canvas.drawCircle(ms, 3.5, Paint()..color = accent);
      final h = hover;
      if (h != null) canvas.drawLine(ms, transform.worldToScreen(h), preview);
    }
  }

  @override
  bool shouldRepaint(_GridPainter old) =>
      old.lines != lines ||
      old.transform != transform ||
      old.sheetSize != sheetSize ||
      old.selectedId != selectedId ||
      old.dragId != dragId ||
      old.dragPos != dragPos ||
      old.pending != pending ||
      old.pendingFamily != pendingFamily ||
      old.hover != hover ||
      old.moveFrom != moveFrom ||
      old.lineColor != lineColor ||
      old.accent != accent ||
      old.bubbleFill != bubbleFill ||
      old.textColor != textColor;
}
