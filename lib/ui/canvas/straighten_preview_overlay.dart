/// Round L — the Straighten PREVIEW on the canvas: for the open preview
/// ([straightenPreviewPlanProvider]) it paints, on this sheet, each planned
/// route as two dashed accent legs with a dot at the bend, the run as drawn
/// faded beneath, and a small cross on every run that stays as drawn. Paint
/// only (never hit-tested); renders NOTHING while no preview is open, so an
/// idle canvas — and every golden — is byte-identical.
library;

import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mechx_engine/geometry/run_straighten.dart';
import 'package:mechx_engine/network/network.dart';

import '../../store/network_store.dart';
import '../../store/sheets_store.dart';
import '../../store/straighten_store.dart';
import '../theme/mechx_theme.dart';
import 'viewport.dart';

class StraightenPreviewOverlay extends ConsumerWidget {
  final String sheetId;

  const StraightenPreviewOverlay({super.key, required this.sheetId});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final plan = ref.watch(straightenPreviewPlanProvider);
    if (plan == null) return const SizedBox.shrink();
    final net = ref.watch(networkControllerProvider.select((s) => s.network));
    final transform =
        ref.watch(sheetViewportProvider(sheetId)) ?? const ViewportTransform();
    final colors = context.colors;
    return IgnorePointer(
      child: CustomPaint(
        key: const ValueKey('straighten-preview'),
        painter: _StraightenPainter(
          plan: plan,
          net: net,
          sheetId: sheetId,
          transform: transform,
          accent: colors.accent,
          faded: colors.textMuted,
          skipped: colors.warning,
        ),
        child: const SizedBox.expand(),
      ),
    );
  }
}

class _StraightenPainter extends CustomPainter {
  final StraightenPlan plan;
  final Network net;
  final String sheetId;
  final ViewportTransform transform;
  final Color accent;
  final Color faded;
  final Color skipped;

  _StraightenPainter({
    required this.plan,
    required this.net,
    required this.sheetId,
    required this.transform,
    required this.accent,
    required this.faded,
    required this.skipped,
  });

  void _dashed(Canvas canvas, Offset a, Offset b, Paint paint) {
    const dash = 6.0, gap = 4.0;
    final len = (b - a).distance;
    if (len <= 0) return;
    final dir = (b - a) / len;
    var t = 0.0;
    while (t < len) {
      final end = math.min(t + dash, len);
      canvas.drawLine(a + dir * t, a + dir * end, paint);
      t = end + gap;
    }
  }

  @override
  void paint(Canvas canvas, Size size) {
    final legPaint = Paint()
      ..color = accent
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round;
    final fadedPaint = Paint()
      ..color = faded.withValues(alpha: 0.45)
      ..strokeWidth = 1;
    final dotPaint = Paint()..color = accent;
    final skipPaint = Paint()
      ..color = skipped
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round;

    (Offset, Offset)? ends(String edgeId) {
      final e = net.edgeById(edgeId);
      if (e == null) return null;
      final a = net.nodeById(e.fromId);
      final b = net.nodeById(e.toId);
      if (a == null || b == null || a.sheetId != sheetId) return null;
      return (
        transform.worldToScreen(Offset(a.x, a.y)),
        transform.worldToScreen(Offset(b.x, b.y)),
      );
    }

    for (final r in plan.runs) {
      final p = ends(r.edgeId);
      if (p == null) continue;
      final k = transform.worldToScreen(Offset(r.bendX, r.bendY));
      canvas.drawLine(p.$1, p.$2, fadedPaint);
      _dashed(canvas, p.$1, k, legPaint);
      _dashed(canvas, k, p.$2, legPaint);
      canvas.drawCircle(k, 3.5, dotPaint);
    }
    for (final id in plan.skipped.keys) {
      final p = ends(id);
      if (p == null) continue;
      final m = Offset.lerp(p.$1, p.$2, 0.5)!;
      canvas.drawLine(
          m + const Offset(-4, -4), m + const Offset(4, 4), skipPaint);
      canvas.drawLine(
          m + const Offset(-4, 4), m + const Offset(4, -4), skipPaint);
    }
  }

  @override
  bool shouldRepaint(_StraightenPainter old) =>
      old.plan != plan ||
      old.net != net ||
      old.transform != transform ||
      old.sheetId != sheetId ||
      old.accent != accent ||
      old.faded != faded ||
      old.skipped != skipped;
}
