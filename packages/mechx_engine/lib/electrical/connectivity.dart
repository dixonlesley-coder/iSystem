/// Pure-Dart electrical connectivity DETECTOR (zero Flutter imports, runnable
/// under `dart test`).
///
/// This is a READ-ONLY validation helper alongside `compute.dart` — it changes
/// NO sizing. It mirrors the parent/feeder map + root identification that
/// `compute.dart` builds (a panel referenced by some circuit's `feedsPanelId`
/// is "fed by a feeder"; the panels NOT referenced are root candidates), then
/// flags a distribution board that is neither the root nor fed by any feeder —
/// a panel wired to nothing upstream.
library;

import 'model.dart';

/// What kind of electrical connectivity problem a panel has.
enum ElectricalConnectivityDefectKind {
  /// The panel is NOT the root AND no circuit's `feedsPanelId` references it, so
  /// it has no upstream feeder — a floating, unconnected board.
  unfedPanel,
}

/// One detected electrical connectivity defect: the offending [panelId] and the
/// [kind].
class ElectricalConnectivityDefect {
  final String panelId;
  final ElectricalConnectivityDefectKind kind;

  const ElectricalConnectivityDefect({
    required this.panelId,
    required this.kind,
  });

  /// True for the "no upstream feeder" defect.
  bool get isUnfedPanel => kind == ElectricalConnectivityDefectKind.unfedPanel;
}

/// Detect every unconnected sub-panel in [project].
///
/// Root identification mirrors `compute.dart`: a panel referenced by some
/// circuit's [ElectricalCircuit.feedsPanelId] is "fed by a feeder"; the panels
/// NOT referenced are root candidates (`panels.where((p) => !parentOf
/// .containsKey(p.id))`). `compute.dart` allows MULTIPLE roots (a real
/// dual-source design — a normal MDP plus a genset/emergency MDP, each fed by
/// the source spine), so an extra un-fed board is not automatically a defect.
///
/// H2 — the legitimacy test is PER PANEL, not project-wide. An un-fed board is
/// legitimate only when it is:
///
///   1. THE primary root (the first un-fed panel — the MDP, listed first);
///   2. the SECOND LV main of a declared [ElectricalProject.dualTransformer]
///      service — two mains are expected, so exactly ONE further root is
///      allowed (a third is still a defect); or
///   3. an [ElectricalPanel.essential] board WHEN a generator source is
///      declared (`sources.generator`) — the genset spine feeds an emergency
///      main directly, not through a feeder.
///
/// Everything else warns exactly as the single-supply case does. In particular a
/// declared SOLAR or BATTERY source legitimises NOTHING: both attach to the LV
/// bus of an existing board (see `_emitPvArray` / `_emitBattery` on the source
/// spine), they never feed a floating distribution board. Before H2 the mere
/// presence of ANY `sources` object (a rooftop PV, a battery) switched the whole
/// check off project-wide, so a genuinely floating sub-panel went unreported.
///
/// With a single panel there is never a defect (it is the root). A degenerate
/// project where every panel is fed (a feeder cycle with no root — a distinct
/// defect `compute.dart` warns on) yields no unfed-panel defect here.
///
/// Backlog E-1 (2026-11-13) — the legitimacy test is now
/// [serviceEntrancePanelIds] (rules 1-3 above plus an explicit
/// [ElectricalPanel.serviceEntrance] flag), the SAME set the supply study
/// takes as its service roots.
///
/// Pure + read-only — never sizes. Deterministic: the result is sorted by panel
/// id.
List<ElectricalConnectivityDefect> electricalConnectivityDefects(
  ElectricalProject project,
) {
  final panels = project.panels;
  if (panels.length <= 1) return const [];
  final legit = serviceEntrancePanelIds(project);
  final defects = <ElectricalConnectivityDefect>[];
  for (final p in unfedPanelsOf(project)) {
    if (legit.contains(p.id)) continue;
    defects.add(ElectricalConnectivityDefect(
      panelId: p.id,
      kind: ElectricalConnectivityDefectKind.unfedPanel,
    ));
  }
  defects.sort((a, b) => a.panelId.compareTo(b.panelId));
  return defects;
}

/// The un-fed boards of [project] in list order: no circuit's
/// [ElectricalCircuit.feedsPanelId] references them (the connectivity
/// semantics `compute.dart`'s root candidates use). Pure.
List<ElectricalPanel> unfedPanelsOf(ElectricalProject project) {
  final fed = <String>{
    for (final p in project.panels)
      for (final c in p.circuits)
        if (c.feedsPanelId != null && c.feedsPanelId!.isNotEmpty)
          c.feedsPanelId!,
  };
  return [
    for (final p in project.panels)
      if (!fed.contains(p.id)) p,
  ];
}

/// Backlog E-1 (2026-11-13) — the ONE set of legitimate SERVICE ROOTS among
/// the un-fed boards, read by BOTH the connectivity judge
/// ([electricalConnectivityDefects]: every other un-fed board is
/// `unfed-panel`) and the supply study (`originPanelIdsOf`, `computeSystem`'s
/// service roots: the multi-root capacity judge, the per-line allocation, the
/// supply demand and connected load) — so one project is never judged two
/// ways. An un-fed board is a service root when:
///
///   0. it carries an explicit [ElectricalPanel.serviceEntrance] `true` (its
///      own utility meter — several separately metered entrances);
///   1. its flag is unset and it is the FIRST un-fed board (the MDP, listed
///      first) — the pre-E-1 default, so an old file judges unchanged;
///   2. it is a further LV main of a SECTIONED service (`serviceSections`:
///      [ElectricalProject.transformerUnits], else 2 on a
///      [ElectricalProject.dualTransformer]): while rules 0-1 gave fewer roots
///      than sections, the next board neither explicitly `false` nor a
///      genset-fed essential main is one (H2's "second main of a dual
///      service", generalised to N sections);
///   3. it is an [ElectricalPanel.essential] board while a generator source
///      is declared (the genset spine feeds an emergency main directly).
///
/// A declared solar / battery legitimises nothing (H2). A board flagged
/// `false` is never a root by rules 0-2; when NO board qualifies at all the
/// first un-fed board stays the root (a service needs one). Pure;
/// deterministic.
Set<String> serviceEntrancePanelIds(ElectricalProject project) {
  final unfed = unfedPanelsOf(project);
  if (unfed.isEmpty) return const {};
  final gensetDeclared = project.sources?.generator != null;
  final legit = <String>{};
  for (final p in unfed) {
    if (p.serviceEntrance == true) legit.add(p.id);
  }
  if (unfed.first.serviceEntrance == null) legit.add(unfed.first.id);
  // Rule 2 before rule 3: a section main is a TRANSFORMER main — counted
  // against the metered roots, never against a genset-fed essential main.
  final units = project.transformerUnits;
  final sections =
      units != null && units >= 1 ? units : (project.dualTransformer ? 2 : 1);
  for (final p in unfed) {
    if (legit.length >= sections) break;
    if (legit.contains(p.id) || p.serviceEntrance == false) continue;
    if (p.essential && gensetDeclared) continue;
    legit.add(p.id);
  }
  if (gensetDeclared) {
    for (final p in unfed) {
      if (p.essential) legit.add(p.id);
    }
  }
  if (legit.isEmpty) legit.add(unfed.first.id);
  return legit;
}

/// Backlog E-1 (reviewer, 2026-11-13) — the SERVICE ROOTS the supply study
/// counts: every un-fed board NOT explicitly flagged
/// [ElectricalPanel.serviceEntrance] `false`. An unset flag (every pre-E-1
/// project) keeps EXACTLY the pre-E-1 study — every un-fed board is a root
/// (demand, per-line allocation, daya, transformer unchanged), never a silent
/// reduction — while [electricalConnectivityDefects] still flags the unset
/// boards outside [serviceEntrancePanelIds] (`unfed-panel`, "feed it or mark
/// it a service entrance"). `true` is a root for both; `false` for neither
/// (its load is on no service). When every un-fed board is `false` the first
/// stays the root. Pure; list order.
Set<String> studyServiceRootIds(ElectricalProject project) {
  final unfed = unfedPanelsOf(project);
  if (unfed.isEmpty) return const {};
  final out = <String>{
    for (final p in unfed)
      if (p.serviceEntrance != false) p.id,
  };
  if (out.isEmpty) out.add(unfed.first.id);
  return out;
}

/// Consultant-draft round E (2026-11-28) — one board's PLACEMENT gaps on the
/// electrical layouts: the board itself has no [ElectricalPanel.layoutPos]
/// ([panelUnplaced]) and / or [unplacedLoadCount] of its load circuits (not
/// feeders) have no [ElectricalCircuit.loadPos].
class ElectricalPlacementDefect {
  final String panelId;
  final bool panelUnplaced;
  final int unplacedLoadCount;

  const ElectricalPlacementDefect({
    required this.panelId,
    required this.panelUnplaced,
    required this.unplacedLoadCount,
  });

  @override
  bool operator ==(Object other) =>
      other is ElectricalPlacementDefect &&
      other.panelId == panelId &&
      other.panelUnplaced == panelUnplaced &&
      other.unplacedLoadCount == unplacedLoadCount;

  @override
  int get hashCode => Object.hash(panelId, panelUnplaced, unplacedLoadCount);

  @override
  String toString() => 'ElectricalPlacementDefect($panelId, '
      'panelUnplaced: $panelUnplaced, loads: $unplacedLoadCount)';
}

/// Consultant-draft round E (2026-11-28) — every board with something not yet
/// placed on an electrical layout, now that the issued layout prints no
/// 'BELUM DITEMPATKAN' list (the design-issue surface reports it instead).
///
/// Counted exactly as `buildElectricalPlanData` lists them: a panel is
/// unplaced when its [ElectricalPanel.layoutPos] is null; a load is a circuit
/// with no [ElectricalCircuit.feedsPanelId] whose
/// [ElectricalCircuit.loadPos] is null (a feeder is never a load). Returns
/// NOTHING while no panel and no load in the project is placed — layout work
/// has not started, so there is nothing to finish.
///
/// Pure + read-only — never sizes. Deterministic: sorted by panel id, so the
/// result is independent of panel / circuit order.
List<ElectricalPlacementDefect> electricalPlacementDefects(
  ElectricalProject project,
) {
  final anyPlaced = project.panels.any((p) =>
      p.layoutPos != null ||
      p.circuits.any((c) => c.feedsPanelId == null && c.loadPos != null));
  if (!anyPlaced) return const [];
  final out = <ElectricalPlacementDefect>[];
  for (final p in project.panels) {
    var loads = 0;
    for (final c in p.circuits) {
      if (c.feedsPanelId == null && c.loadPos == null) loads++;
    }
    final unplaced = p.layoutPos == null;
    if (unplaced || loads > 0) {
      out.add(ElectricalPlacementDefect(
          panelId: p.id, panelUnplaced: unplaced, unplacedLoadCount: loads));
    }
  }
  out.sort((a, b) => a.panelId.compareTo(b.panelId));
  return out;
}
