/// Round L — the Straighten PREVIEW: transient UI state for the "Straighten
/// runs" command (palette / context menu / Draw panel). Opening it shows the
/// planned bends on the canvas ([straightenPreviewPlanProvider], re-planned
/// against the LIVE network on every change) and a confirm bar; Apply runs
/// `NetworkController.straightenRuns` (one undo step), Cancel changes nothing.
/// Never persisted; null at rest, so an idle canvas is byte-identical.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mechx_engine/geometry/run_straighten.dart';
import 'package:mechx_engine/geometry/scale_calibration.dart';
import 'package:mechx_engine/network/network.dart';

import '../ui/strings/app_strings.dart';
import 'app_state.dart' show localeProvider, statusMessageProvider;
import 'layer_store.dart' show inertServicesProvider;
import 'network_store.dart';
import 'project_store.dart' show projectControllerProvider;
import 'selection_store.dart';
import 'sheets_store.dart';

/// What a Straighten command acts on.
enum StraightenScope {
  /// The selected runs; with no run selected, every run on the current sheet.
  selectionOrSheet,

  /// Every run in the project.
  all,
}

/// An open preview: the runs in scope and the 45-degree toggle.
class StraightenRequest {
  final Set<String> edgeIds;
  final bool allow45;

  const StraightenRequest(this.edgeIds, {this.allow45 = true});
}

/// The figures the confirm bar prints for a plan.
class StraightenSummary {
  /// Runs that will be straightened (= elbows added: one bend each).
  final int runs;

  /// Added plan length in metres through each sheet's calibration; null when
  /// any affected sheet is uncalibrated (never a guessed metre figure).
  final double? addedMetres;

  /// How many of the added elbows are 45-degree knees.
  final int knees;

  /// Off-square runs in the scope that stay as drawn.
  final int leftAsDrawn;

  /// Round L fix — planned runs that are a HOT-WATER branch into a fixture.
  /// The recirculation's dead leg is the last drawn edge into a fixture
  /// (kept, see `docs/PROJECT-HISTORY.md` Round L residual 3), so a bend on
  /// such a branch adds the leg before the bend to the circulated length
  /// (more heat loss and recirculation flow): the bar says so before Apply.
  final int hotBranches;

  const StraightenSummary({
    required this.runs,
    required this.addedMetres,
    required this.knees,
    required this.leftAsDrawn,
    this.hotBranches = 0,
  });
}

/// The [StraightenSummary] of [plan]; [calibrationFor] is the project's
/// per-sheet calibration lookup. Pure.
StraightenSummary summarizeStraighten(
  StraightenPlan plan,
  ScaleCalibration? Function(String sheetId) calibrationFor, {
  Network? network,
}) {
  double? metres = 0;
  for (final e in plan.addedPixelsBySheet.entries) {
    final cal = calibrationFor(e.key);
    if (cal == null) {
      metres = null;
      break;
    }
    metres = metres! + cal.lengthForPixels(e.value).meters;
  }
  return StraightenSummary(
    runs: plan.runs.length,
    addedMetres: metres,
    knees: plan.knee45Count,
    leftAsDrawn: plan.skipped.length,
    hotBranches: network == null
        ? 0
        : [
            for (final r in plan.runs)
              if (network.edgeById(r.edgeId) case final NetEdge e
                  when e.service == ServiceType.hotWater &&
                      (network.nodeById(e.fromId)?.role == NodeRole.fixture ||
                          network.nodeById(e.toId)?.role == NodeRole.fixture))
                e
          ].length,
  );
}

/// The run edge ids a [scope] covers in the live state.
Set<String> straightenScopeEdgeIds(Ref ref, StraightenScope scope) {
  final net = ref.read(networkControllerProvider).network;
  bool run(NetEdge e) => e.kind == EdgeKind.run;
  if (scope == StraightenScope.all) {
    return {
      for (final e in net.edges)
        if (run(e)) e.id,
    };
  }
  final selected = ref.read(selectionProvider).edgeIds;
  final picked = {
    for (final e in net.edges)
      if (run(e) && selected.contains(e.id)) e.id,
  };
  if (picked.isNotEmpty) return picked;
  final sheetId = ref.read(sheetsControllerProvider).current?.id;
  if (sheetId == null) return const {};
  return {
    for (final e in net.edges)
      if (run(e) && net.nodeById(e.fromId)?.sheetId == sheetId) e.id,
  };
}

class StraightenPreviewController extends Notifier<StraightenRequest?> {
  @override
  StraightenRequest? build() => null;

  MechXStringsData get _strings => MechXStringsData(ref.read(localeProvider));

  /// Open the preview for [scope]. A pending run is cancelled first (the
  /// existing cancel intent). When nothing can be straightened the preview
  /// stays closed and the status bar says so. Returns whether it opened.
  bool start(StraightenScope scope) {
    final net = ref.read(networkControllerProvider.notifier);
    if (ref.read(networkControllerProvider).pendingPoint != null) {
      net.cancelPending();
    }
    final ids = straightenScopeEdgeIds(ref, scope);
    final plan = net.planStraightenPreview(ids,
        lockedServices: ref.read(inertServicesProvider));
    if (plan.runs.isEmpty) {
      state = null;
      ref.read(statusMessageProvider.notifier).showStatus(plan.skipped.isEmpty
          ? _strings(StringKey.straightenNothing)
          : _strings.format(StringKey.straightenNothingSkipped,
              {'k': plan.skipped.length}));
      return false;
    }
    state = StraightenRequest(ids);
    return true;
  }

  void setAllow45(bool value) {
    final s = state;
    if (s == null || s.allow45 == value) return;
    state = StraightenRequest(s.edgeIds, allow45: value);
  }

  void cancel() {
    if (state != null) state = null;
  }

  /// Apply the open preview: re-plan against the live network and straighten
  /// in ONE undo step, select the straightened pipes and confirm with the
  /// undo hint. Returns the applied plan (null when nothing was applied).
  StraightenPlan? apply() {
    final s = state;
    if (s == null) return null;
    state = null;
    final ctl = ref.read(networkControllerProvider.notifier);
    final before = ref.read(networkControllerProvider).network;
    final plan = ctl.straightenRuns(s.edgeIds,
        allow45: s.allow45, lockedServices: ref.read(inertServicesProvider));
    if (plan == null) {
      ref
          .read(statusMessageProvider.notifier)
          .showStatus(_strings(StringKey.straightenNothing));
      return null;
    }
    final after = ref.read(networkControllerProvider).network;
    final planned = {for (final r in plan.runs) r.edgeId};
    ref.read(selectionProvider.notifier).setMulti(const {}, {
      for (final e in after.edges)
        if (planned.contains(e.id) || before.edgeById(e.id) == null) e.id,
    });
    final n = plan.runs.length;
    ref.read(statusMessageProvider.notifier).showStatus(n == 1
        ? _strings(StringKey.straightenDoneOne)
        : _strings.format(StringKey.straightenDone, {'n': n}));
    return plan;
  }
}

final straightenPreviewProvider =
    NotifierProvider<StraightenPreviewController, StraightenRequest?>(
        StraightenPreviewController.new);

/// The plan of the open preview against the LIVE network (null when closed):
/// re-planned whenever the network, the calibrations or the locked / hidden
/// services change, so the overlay and the bar never show a stale plan.
final straightenPreviewPlanProvider = Provider<StraightenPlan?>((ref) {
  final req = ref.watch(straightenPreviewProvider);
  if (req == null) return null;
  ref.watch(networkControllerProvider.select((s) => s.network));
  ref.watch(projectControllerProvider.select((p) => p.calibrations));
  final inert = ref.watch(inertServicesProvider);
  return ref.read(networkControllerProvider.notifier).planStraightenPreview(
      req.edgeIds,
      allow45: req.allow45,
      lockedServices: inert);
});

/// The confirm bar's figures for the open preview (null when closed).
final straightenPreviewSummaryProvider = Provider<StraightenSummary?>((ref) {
  final plan = ref.watch(straightenPreviewPlanProvider);
  if (plan == null) return null;
  final project = ref.watch(projectControllerProvider);
  return summarizeStraighten(plan, project.calibrationFor,
      network: ref.watch(networkControllerProvider.select((s) => s.network)));
});
