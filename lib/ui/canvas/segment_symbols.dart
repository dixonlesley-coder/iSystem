import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:mechx_engine/network/network.dart';
import 'package:mechx_engine/report/symbol_library.dart';

import 'segment_palette.dart';

/// Industry-style glyphs for the mechanical palette's node/segment kinds, drawn
/// from primitives (no icon font, so they never tofu) — the mechanical analogue
/// of the electrical `LoadSymbol`, so both palettes read as one node language.
void paintSegmentSymbol(
  Canvas canvas,
  Size size,
  PaletteItemKind kind,
  Color color, {
  double stroke = 1.6,
}) {
  final p = Paint()
    ..color = color
    ..style = PaintingStyle.stroke
    ..strokeWidth = stroke
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round;
  final fill = Paint()
    ..color = color
    ..style = PaintingStyle.fill;
  final w = size.width;
  final h = size.height;
  final cy = h / 2;

  switch (kind) {
    case PaletteItemKind.pipeSegment:
      // A run of pipe: a horizontal line capped by two junction nodes.
      canvas.drawLine(Offset(w * 0.16, cy), Offset(w * 0.84, cy), p);
      canvas.drawCircle(Offset(w * 0.16, cy), w * 0.08, fill);
      canvas.drawCircle(Offset(w * 0.84, cy), w * 0.08, fill);
    case PaletteItemKind.ductSegment:
      // A duct: a double-walled rectangle (two parallel rails).
      canvas.drawLine(
        Offset(w * 0.16, h * 0.34),
        Offset(w * 0.84, h * 0.34),
        p,
      );
      canvas.drawLine(
        Offset(w * 0.16, h * 0.66),
        Offset(w * 0.84, h * 0.66),
        p,
      );
      canvas.drawLine(
        Offset(w * 0.16, h * 0.34),
        Offset(w * 0.16, h * 0.66),
        p,
      );
      canvas.drawLine(
        Offset(w * 0.84, h * 0.34),
        Offset(w * 0.84, h * 0.66),
        p,
      );
    case PaletteItemKind.fitting:
      // A fitting / junction: a filled elbow node.
      final path = Path()
        ..moveTo(w * 0.22, h * 0.78)
        ..lineTo(w * 0.22, cy)
        ..lineTo(w * 0.78, cy);
      canvas.drawPath(path, p);
      canvas.drawCircle(Offset(w * 0.22, cy), w * 0.11, fill);
    case PaletteItemKind.terminal:
      // A terminal / outlet: a hollow square (a fixture/diffuser endpoint).
      final r = Rect.fromCenter(
        center: Offset(w / 2, cy),
        width: w * 0.5,
        height: h * 0.5,
      );
      canvas.drawRect(r, p);
      canvas.drawLine(Offset(w * 0.5, h * 0.1), Offset(w * 0.5, h * 0.25), p);
    case PaletteItemKind.component:
      // Equipment uses its own [paintComponentSymbol]; this is only a fallback
      // (a generic node dot) so the switch stays exhaustive.
      canvas.drawCircle(Offset(w / 2, cy), w * 0.12, fill);
  }
}

/// Schematic glyphs for an equipment [NodeComponent] (pump, tank, valve, drain,
/// meter…). Consultant-draft round I — drawn from the ONE engine symbol table
/// (`symbol_library.dart` [componentSymbol]), the same primitives the issued
/// plans, legends and riser print: lines and circles stroked, arcs as paths,
/// solid fills filled natively, stroke letters as lines. One source for both
/// the palette card and the on-canvas node marker; hit-testing never reads it.
void paintComponentSymbol(
  Canvas canvas,
  Size size,
  NodeComponent c,
  Color color, {
  double stroke = 1.6,
}) => paintTableSymbol(canvas, size, componentSymbol(c), color, stroke: stroke);

/// Paint table symbol [sym] into a [size] box (its unit box scaled to the
/// box's width / height).
void paintTableSymbol(
  Canvas canvas,
  Size size,
  DrawingSymbol sym,
  Color color, {
  double stroke = 1.6,
}) {
  final p = Paint()
    ..color = color
    ..style = PaintingStyle.stroke
    ..strokeWidth = stroke
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round;
  final fill = Paint()
    ..color = color
    ..style = PaintingStyle.fill;
  final w = size.width;
  final h = size.height;
  Offset at(double x, double y) => Offset(x * w, y * h);
  for (final pr in sym.prims) {
    switch (pr) {
      case SymLine():
        canvas.drawLine(at(pr.x1, pr.y1), at(pr.x2, pr.y2), p);
      case SymCircle():
        canvas.drawCircle(at(pr.cx, pr.cy), pr.r * w, p);
      case SymArc():
        canvas.drawArc(
          Rect.fromCenter(
            center: at(pr.cx, pr.cy),
            width: 2 * pr.rx * w,
            height: 2 * pr.ry * h,
          ),
          pr.startDeg * math.pi / 180,
          pr.sweepDeg * math.pi / 180,
          false,
          p,
        );
      case SymFill():
        final path = Path()
          ..moveTo(pr.points.first.$1 * w, pr.points.first.$2 * h);
        for (final (x, y) in pr.points.skip(1)) {
          path.lineTo(x * w, y * h);
        }
        path.close();
        canvas.drawPath(path, fill);
        canvas.drawPath(path, p);
      case SymLetters():
        // The table's stroke letters (the exporters' own segments).
        for (final l in symbolUnitStrokes(
          DrawingSymbol(sym.key, [pr], description: ''),
        )) {
          if (l is SymLine) {
            canvas.drawLine(at(l.x1, l.y1), at(l.x2, l.y2), p);
          }
        }
    }
  }
}

/// A small widget rendering [paintComponentSymbol] for [component].
class ComponentSymbol extends StatelessWidget {
  final NodeComponent component;
  final Color color;
  final double size;
  final double stroke;

  const ComponentSymbol({
    super.key,
    required this.component,
    required this.color,
    this.size = 16,
    this.stroke = 1.6,
  });

  @override
  Widget build(BuildContext context) => CustomPaint(
    size: Size(size, size),
    painter: _ComponentSymbolPainter(component, color, stroke),
  );
}

class _ComponentSymbolPainter extends CustomPainter {
  final NodeComponent component;
  final Color color;
  final double stroke;
  _ComponentSymbolPainter(this.component, this.color, this.stroke);

  @override
  void paint(Canvas canvas, Size size) =>
      paintComponentSymbol(canvas, size, component, color, stroke: stroke);

  @override
  bool shouldRepaint(_ComponentSymbolPainter old) =>
      old.component != component || old.color != color || old.stroke != stroke;
}

/// A small widget rendering [paintSegmentSymbol] for [kind].
class SegmentSymbol extends StatelessWidget {
  final PaletteItemKind kind;
  final Color color;
  final double size;
  final double stroke;

  const SegmentSymbol({
    super.key,
    required this.kind,
    required this.color,
    this.size = 16,
    this.stroke = 1.6,
  });

  @override
  Widget build(BuildContext context) => CustomPaint(
    size: Size(size, size),
    painter: _SegmentSymbolPainter(kind, color, stroke),
  );
}

class _SegmentSymbolPainter extends CustomPainter {
  final PaletteItemKind kind;
  final Color color;
  final double stroke;
  _SegmentSymbolPainter(this.kind, this.color, this.stroke);

  @override
  void paint(Canvas canvas, Size size) =>
      paintSegmentSymbol(canvas, size, kind, color, stroke: stroke);

  @override
  bool shouldRepaint(_SegmentSymbolPainter old) =>
      old.kind != kind || old.color != color || old.stroke != stroke;
}
