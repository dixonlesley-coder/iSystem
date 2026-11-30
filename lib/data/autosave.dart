import 'dart:async';
import 'dart:isolate';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mechx_engine/electrical/model.dart'
    show ElectricalPanel, ElectricalProject;

import '../store/annotation_store.dart';
import '../store/app_state.dart';
import '../store/commercial_store.dart';
import '../store/design_issues_store.dart';
import '../store/document_control_store.dart';
import '../store/electrical_feed.dart';
import '../store/electrical_store.dart';
import '../store/equipment_spec_store.dart';
import '../store/fire_store.dart';
import '../store/assemblies_store.dart';
import '../store/calibration_store.dart';
import '../store/command_store.dart'
    show buildingVisitedProvider, reportExportedProvider;
import '../store/canvas_modes.dart';
import '../store/palette_placement_store.dart' show armedPlacementProvider;
import '../store/fixture_library_store.dart';
import '../store/grid_store.dart';
import '../store/history_store.dart';
import '../store/network_store.dart';
import '../store/project_store.dart';
import '../store/reference_line_store.dart';
import '../store/schematic_layout_store.dart';
import '../store/sheets_store.dart';
import '../store/straighten_store.dart';
import '../ui/canvas/underlay_snap_service.dart';
import 'project_document.dart';
import 'recovery.dart';

/// A generic provider reader satisfied by BOTH `WidgetRef.read` and
/// `ProviderContainer.read`. It lets the persistence glue (build/apply a
/// document) run unchanged from a widget (Save/Open) and from the headless
/// autosave loop.
typedef ProviderReader = T Function<T>(ProviderListenable<T> provider);

/// A recovery snapshot found on launch: the decoded document plus the
/// snapshot file's mtime (null when the mtime couldn't be read). Carrying the
/// timestamp alongside the doc lets the recovery banner say *when* the work
/// was last autosaved, not just that some work exists. A null [doc] means a
/// snapshot file EXISTS but could not be decoded (torn by an interrupted
/// write) — the banner surfaces that distinctly instead of restoring nothing
/// silently, so a torn snapshot is never indistinguishable from a clean exit.
///
/// [sourcePath] is the `.mechx` file the snapshot belongs to (from its `.src`
/// sidecar) — a Restore re-links the file identity to it so the next Ctrl+S
/// saves back to the right file, not a Save-As fork. [recoveryPath] is the
/// snapshot file itself, so a discard clears the correct per-project slot.
typedef RecoverySnapshot = ({
  ProjectDocument? doc,
  DateTime? savedAt,
  String? sourcePath,
  String? recoveryPath,
});

/// A recovery snapshot found on launch (previous session ended without a
/// clean exit). Non-null ⇒ the shell offers to restore it.
final recoveryDocProvider =
    NotifierProvider<RecoveryController, RecoverySnapshot?>(
  RecoveryController.new,
);

class RecoveryController extends Notifier<RecoverySnapshot?> {
  @override
  RecoverySnapshot? build() => null;

  void set(RecoverySnapshot? snapshot) => state = snapshot;
  void clear() => state = null;
}

/// Round 50 (regression-4) — the recovery slots THIS session's autosave (or
/// the updater backstop) has written. Only these may be cleared beside a
/// pending snapshot when it is resolved, or by a Save / Open / New while one
/// is pending: any other member of the pending snapshot's family is an older,
/// still-unresolved crash snapshot.
final sessionRecoverySlotsProvider =
    NotifierProvider<RecoverySlotSetController, Set<String>>(
  RecoverySlotSetController.new,
);

/// Round 50 (regression-4) — the UNRESOLVED crash snapshots found on disk at
/// launch in the offered snapshot's family (the offered one included): never
/// overwritten by this session's autosave and never deleted by a Save / Open
/// / New — only the banner's Restore / Discard of the offered one resolves
/// it ([RecoverySlotSetController.remove]); the rest are offered next launch.
final protectedRecoverySlotsProvider =
    NotifierProvider<RecoverySlotSetController, Set<String>>(
  RecoverySlotSetController.new,
);

class RecoverySlotSetController extends Notifier<Set<String>> {
  @override
  Set<String> build() => const {};

  void set(Set<String> slots) => state = Set.unmodifiable(slots);
  void add(String slot) {
    if (state.contains(slot)) return;
    state = Set.unmodifiable({...state, slot});
  }

  void remove(String slot) {
    if (!state.contains(slot)) return;
    state = Set.unmodifiable({...state}..remove(slot));
  }
}

/// Round 50 (regression-4) — the slot this session writes its recovery
/// snapshot to, given its own per-project [slot]: never the pending snapshot
/// the banner offers, never an unresolved older snapshot in its family
/// ([chooseRecoverySessionSlot]).
String sessionRecoverySlot(ProviderReader read, String slot) {
  final pending = read(recoveryDocProvider);
  return chooseRecoverySessionSlot(
    slot,
    pendingPath: pending == null
        ? null
        : (pending.recoveryPath ?? recoverySlotFor(pending.sourcePath)),
    written: read(sessionRecoverySlotsProvider),
    protected: read(protectedRecoverySlotsProvider),
  );
}

/// Encoded JSON of the last state written to a real `.mechx` file (Save) or
/// loaded from one (Open) — the "clean" baseline. The autosave loop compares
/// against it so it never re-writes a recovery snapshot for work that is
/// already saved (which would resurrect a phantom recovery banner next launch).
final lastSavedSignatureProvider =
    NotifierProvider<LastSavedController, String?>(LastSavedController.new);

class LastSavedController extends Notifier<String?> {
  @override
  String? build() => null;

  void set(String? signature) => state = signature;
}

/// The last encoded content the autosave tick mirrored to the recovery file —
/// hoisted OUT of the timer closure so Save/Open can reset it. Without the
/// reset, undoing back to a previously-mirrored state after a Save would skip
/// the recovery rewrite (the stale mirror still matches), leaving dirty work
/// with zero snapshot: dirty-after-Save must get a fresh snapshot on the next
/// tick. Null means "nothing mirrored since the last clean Save/Open".
final autosaveMirrorProvider =
    NotifierProvider<AutosaveMirrorController, String?>(
  AutosaveMirrorController.new,
);

class AutosaveMirrorController extends Notifier<String?> {
  @override
  String? build() => null;

  void set(String? encoded) => state = encoded;
  void clear() => state = null;
}

/// Build a [ProjectDocument] from the live state reachable via [read].
ProjectDocument buildDocument(ProviderReader read) {
  final project = read(projectControllerProvider);
  final sheets = read(sheetsControllerProvider);
  final ducts = read(ductSettingsProvider);
  final commercial = read(commercialSettingsProvider);
  return ProjectDocument(
    projectName: project.name,
    floors: project.floors,
    groundIndex: project.groundIndex,
    mounting: project.mounting,
    calibrations: project.calibrations,
    staleCalibrations: project.staleCalibrations,
    sheets: sheets.sheets,
    network: read(networkControllerProvider).network,
    viewports: sheets.viewports,
    sheetFloors: sheets.sheetFloors,
    settings: DesignSettings(
      occupancy: read(occupancyProvider),
      upfeed: read(feedStrategyProvider) == FeedStrategy.upfeed,
      // G1 solved-duty MEP feed opt-in round-trips (default off ⇒ omitted).
      mepDutyFeedEnabled: read(mepDutyFeedEnabledProvider),
      ductShape: ducts.shape,
      ductMethod: ducts.method,
      rainfallMmPerHr: read(rainfallIntensityProvider),
      runoffCoefficientStorm: read(runoffCoefficientProvider),
      // M13/M14/M15 — the four design inputs that used to be dark engine
      // constants (the drainage fall, the hot-water flow temp + loop ΔT behind
      // the Legionella check, and which cooling-load basis the Rooms AC
      // estimate uses). They are real per-project choices now, so they must
      // survive Save/Open like any other. Defaults mirror the engine's own
      // (1:100 / 60 °C / 5 K / simple) ⇒ an untouched project encodes
      // byte-identically.
      drainageSlope: read(drainageSlopeProvider),
      // Backlog W-2 — the available mains head (default ⇒ omitted).
      mainsHeadM: read(mainsHeadProvider),
      // Backlog W-4 — population + per-person override (unset ⇒ omitted).
      population: read(populationProvider),
      demandPerPersonL: read(demandPerPersonOverrideProvider),
      groundStorageDays: read(groundStorageDaysProvider),
      demandUse: read(demandUseProvider),
      roofStorageFraction: read(roofStorageFractionProvider),
      hotWaterFlowTempC: read(hotWaterFlowTempProvider),
      hotWaterDeltaTK: read(hotWaterDeltaTProvider),
      coolingLoadMethod: read(coolingLoadMethodProvider).code,
      fireHazard: read(fireHazardProvider),
      brightness: read(brightnessProvider),
      localeCode: read(localeProvider).name,
      // Commercial settings (pricelist + quote markups) round-trip too.
      priceList: commercial.priceList,
      labourRatePerHour: commercial.labourRatePerHour,
      overheadPct: commercial.overheadPct,
      contingencyPct: commercial.contingencyPct,
      marginPct: commercial.marginPct,
      // The user-defined fixture library round-trips with the project.
      fixtureLibrary: read(fixtureLibraryProvider),
      // Saved drawing assemblies (E5) round-trip with the project.
      savedAssemblies: read(assembliesProvider),
      // The BYO AI copilot provider/key/model are MACHINE-LOCAL (kept out of the
      // shareable `.mechx` — B8): they live in `app_settings.dart`, so the
      // document carries the harmless defaults and never leaks the secret key.
      // Document control (drawing number/revision/client/DRAWN-CHECKED-APPROVED
      // + revision history) round-trips with the project.
      documentNumber: read(documentControlProvider).documentNumber,
      revisionTag: read(documentControlProvider).revisionTag,
      clientName: read(documentControlProvider).clientName,
      preparedBy: read(documentControlProvider).preparedBy,
      checkedBy: read(documentControlProvider).checkedBy,
      approvedBy: read(documentControlProvider).approvedBy,
      ownerName: read(documentControlProvider).ownerName,
      consultantName: read(documentControlProvider).consultantName,
      projectAddress: read(documentControlProvider).projectAddress,
      issueStatus: read(documentControlProvider).issueStatus,
      drawingLanguage: read(documentControlProvider).drawingLanguage,
      generalNotes: read(documentControlProvider).generalNotes,
      hideDefaultGeneralNotes:
          read(documentControlProvider).hideDefaultGeneralNotes,
      typicalDetailModes: read(documentControlProvider).typicalDetailModes,
      typicalDetailValues: read(documentControlProvider).typicalDetailValues,
      revisions: read(documentControlProvider).revisions,
      // Acknowledged advisories + their I4 audit metadata (H1 + I4) round-trip
      // with the project.
      acknowledgedIssues: read(acknowledgedIssuesProvider).values.toList(),
      // The N23 equipment model/spec overrides round-trip with the project.
      equipmentModelSpecs: read(equipmentModelSpecProvider),
    ),
    // The electrical sub-model (v2) round-trips alongside the plumbing project.
    electrical: read(electricalProjectProvider),
    // Measurement annotations round-trip with the project.
    measurements: read(measurementsProvider),
    // Designated tank areas round-trip with the project.
    tanks: read(tankAreasProvider),
    // Designated room/zone areas round-trip with the project.
    rooms: read(roomAreasProvider),
    // Traced reference lines (B12) round-trip with the project.
    referenceLines: read(referenceLinesProvider),
    // The structural grid (round K) round-trips with the project.
    gridLines: read(gridLinesProvider),
    // Round 28 (persist-undo-2-1 / -4) — the id counters, written only when
    // they run ahead of the live ids (a deleted top id), so a reload never
    // re-mints a deleted node / room id.
    networkNextSeq: read(networkControllerProvider.notifier).persistedNextSeq,
    // Round 33 — the equipment tag sequence when it runs ahead of the tags.
    networkTagSeq: read(networkControllerProvider.notifier).persistedTagSeq,
    roomNextSeq: read(roomAreasProvider.notifier).persistedNextSeq,
  );
}

/// The canonical encoding of a brand-new, untouched project — the default
/// project state (default floors, nothing drawn, empty electrical) at the CURRENT
/// app-level language + theme. Those two presentation prefs are seeded from the
/// machine-local settings at launch (A4), so an engineer who chose Bahasa/light
/// gets a virgin baseline that ALSO reads Bahasa/light — otherwise a blank launch
/// would spuriously look "dirty" (and write a phantom recovery snapshot). Keyed
/// + memoized by `<locale>/<brightness>` (≤4 tiny throwaway containers over the
/// process). The containers are deliberately not disposed — a tiny leak mirroring
/// the root container the app never disposes — so the electrical controller's
/// post-build sync microtask never reads a disposed ref.
final Map<String, String> _virginSignatures = {};
String virginDocumentSignature(ProviderReader read) {
  final locale = read(localeProvider);
  final brightness = read(brightnessProvider);
  final key = '${locale.name}/${brightness.name}';
  return _virginSignatures.putIfAbsent(key, () {
    final c = ProviderContainer();
    c.read(localeProvider.notifier).set(locale);
    c.read(brightnessProvider.notifier).set(brightness);
    return buildDocument(c.read).encode();
  });
}

/// Whether the live work reachable via [read] genuinely differs from the last
/// clean Save — the GUARD-time dirty check (computed FRESH, unlike the timer-fed
/// [projectDirtyProvider] UI hint). A project that was saved/opened is dirty when
/// it no longer matches that baseline; a never-saved project is dirty only once
/// it diverges from the untouched virgin default (so a blank launch — at the
/// user's chosen language/theme — is NOT dirty and is never destroyed silently).
bool isProjectDirty(ProviderReader read) {
  final encoded = buildDocument(read).encode();
  final saved = read(lastSavedSignatureProvider);
  return saved != null
      ? encoded != saved
      : encoded != virginDocumentSignature(read);
}

/// Load [doc] into every live store/provider reachable via [read] — the drawn
/// project AND the non-network design settings (occupancy, feed, ducts,
/// rainfall, fire hazard, theme). Used by both Open and crash-recovery restore.
void applyDocument(ProviderReader read, ProjectDocument doc) {
  read(projectControllerProvider.notifier).load(
        name: doc.projectName,
        floors: doc.floors,
        calibrations: doc.calibrations,
        staleCalibrations: doc.staleCalibrations,
        groundIndex: doc.groundIndex,
        mounting: doc.mounting,
      );
  read(sheetsControllerProvider.notifier).loadSheets(
        doc.sheets,
        viewports: doc.viewports,
        sheetFloors: doc.sheetFloors,
      );
  // Round 28 (persist-undo-2-1) — the id counter also clears every id still
  // REFERENCED by persisted records: parked MEP ways (`mep-node-n<k>`) and
  // acknowledgement keys, so an older file without `nextSeq` never re-mints a
  // deleted node's id either.
  read(networkControllerProvider.notifier).loadNetwork(
    doc.network,
    nextSeq: doc.networkNextSeq,
    tagSeq: doc.networkTagSeq,
    referencedIds: [
      for (final a in doc.settings.acknowledgedIssues) a.key,
      for (final p in doc.electrical?.panels ?? const <ElectricalPanel>[])
        for (final c in p.circuits) ...[
          c.id,
          if (c.sourceEquipmentId != null) c.sourceEquipmentId!,
        ],
    ],
  );
  // An opened/restored document is a fresh baseline — clear the global timeline
  // to match the per-domain controllers clearing their own stacks on load.
  read(historyProvider.notifier).reset();
  // Round 12 (ui-journey-new-project-keeps-session-state) — the previous
  // project's SESSION state must not leak into the applied document: the
  // Report stage starts un-exported, and no calibration / measure / tank /
  // room / ref-line gesture, armed palette card or electrical inspector
  // target survives (the next imported plan used to open straight into a
  // calibration the user never started).
  read(reportExportedProvider.notifier).reset();
  // Round L fix — an open Straighten preview holds edge ids of the PREVIOUS
  // project: it closes with it (the bar used to stay up over the new one).
  read(straightenPreviewProvider.notifier).cancel();
  // Round 17 follow-up — nor does the previous project's Building visit tick
  // the Floors stage of this one.
  read(buildingVisitedProvider.notifier).reset();
  read(calibrationControllerProvider.notifier).cancel();
  clearCanvasModes(read);
  read(armedPlacementProvider.notifier).disarm();
  read(electricalInspectorTargetProvider.notifier).clear();
  final s = doc.settings;
  read(occupancyProvider.notifier).set(s.occupancy);
  read(feedStrategyProvider.notifier)
      .set(s.upfeed ? FeedStrategy.upfeed : FeedStrategy.downfeed);
  // Restore the G1 solved-duty MEP feed opt-in (absent on an older file ⇒ off).
  read(mepDutyFeedEnabledProvider.notifier).set(s.mepDutyFeedEnabled);
  read(ductSettingsProvider.notifier)
    ..setShape(s.ductShape)
    ..setMethod(s.ductMethod);
  read(rainfallIntensityProvider.notifier).set(s.rainfallMmPerHr);
  read(runoffCoefficientProvider.notifier).set(s.runoffCoefficientStorm);
  // The four M13/M14/M15 design inputs (absent on an older file ⇒ the document
  // decoder's engine-matching defaults, so an old project restores unchanged).
  read(drainageSlopeProvider.notifier).set(s.drainageSlope);
  read(mainsHeadProvider.notifier).set(s.mainsHeadM);
  read(populationProvider.notifier).set(s.population);
  read(demandPerPersonOverrideProvider.notifier).set(s.demandPerPersonL);
  read(groundStorageDaysProvider.notifier).set(s.groundStorageDays);
  read(demandUseProvider.notifier).set(s.demandUse);
  read(roofStorageFractionProvider.notifier).set(s.roofStorageFraction);
  read(hotWaterFlowTempProvider.notifier).set(s.hotWaterFlowTempC);
  read(hotWaterDeltaTProvider.notifier).set(s.hotWaterDeltaTK);
  read(coolingLoadMethodProvider.notifier)
      .set(CoolingLoadMethod.fromCode(s.coolingLoadMethod));
  read(fireHazardProvider.notifier).set(s.fireHazard);
  read(brightnessProvider.notifier).set(s.brightness);
  read(localeProvider.notifier)
      .set(s.localeCode == 'id' ? AppLocale.id : AppLocale.en);
  // Restore the commercial settings (pricelist + quote markups). Absent on an
  // older file ⇒ defaults (empty pricelist, engine-default markups).
  read(commercialSettingsProvider.notifier).set(CommercialSettings(
    priceList: s.priceList,
    labourRatePerHour: s.labourRatePerHour,
    overheadPct: s.overheadPct,
    contingencyPct: s.contingencyPct,
    marginPct: s.marginPct,
  ));
  // Restore the user-defined fixture library (absent on an older file ⇒ empty).
  read(fixtureLibraryProvider.notifier).set(s.fixtureLibrary);
  // Restore saved drawing assemblies (E5; absent on an older file ⇒ empty).
  read(assembliesProvider.notifier).set(s.savedAssemblies);
  // The AI copilot provider/key/model are MACHINE-LOCAL now (B8) — never reset
  // them to a document's values. A LEGACY `.mechx` that carried the key in-file
  // is migrated ONLY into an EMPTY machine-local slot: opening a colleague's
  // file must never overwrite (or import) the user's own key — that would both
  // lose the user's key and pull a foreign secret onto their machine.
  if (s.anthropicApiKey.isNotEmpty && read(aiApiKeyProvider).isEmpty) {
    read(aiApiKeyProvider.notifier).set(s.anthropicApiKey);
  }
  // Restore document control (absent on an older file ⇒ all unset / no
  // revisions, the controller's own defaults).
  read(documentControlProvider.notifier).set(DocumentControl(
    documentNumber: s.documentNumber,
    revisionTag: s.revisionTag,
    clientName: s.clientName,
    preparedBy: s.preparedBy,
    checkedBy: s.checkedBy,
    approvedBy: s.approvedBy,
    ownerName: s.ownerName,
    consultantName: s.consultantName,
    projectAddress: s.projectAddress,
    issueStatus: s.issueStatus,
    drawingLanguage: s.drawingLanguage,
    generalNotes: s.generalNotes,
    hideDefaultGeneralNotes: s.hideDefaultGeneralNotes,
    typicalDetailModes: s.typicalDetailModes,
    typicalDetailValues: s.typicalDetailValues,
    revisions: s.revisions,
  ));
  // Restore acknowledged advisories + their I4 audit metadata (H1 + I4; absent
  // on an older file ⇒ empty ⇒ compliance behaves exactly as before). A pre-I4
  // file's bare keys rehydrate with blank author/note/date.
  read(acknowledgedIssuesProvider.notifier)
      .set({for (final a in s.acknowledgedIssues) a.key: a});
  // Restore the N23 equipment model/spec overrides (absent on an older file ⇒
  // empty ⇒ every row prints the engine's own '—' placeholder).
  read(equipmentModelSpecProvider.notifier).set(s.equipmentModelSpecs);
  // Restore the electrical project. A v2 file carries one; a plumbing-only / v1
  // document has NO electrical sub-model — fall back to an EMPTY project (no
  // fictitious sample switchboard), so its BOM / equipment schedule / unified
  // report and the Review "panels sized" count read 0 panels rather than the
  // sample MDP/LP-1. The built-in sample now seeds ONLY a brand-new project (the
  // controller's `build()`), never an opened/recovered document.
  read(electricalProjectProvider.notifier)
      .setProject(doc.electrical ?? const ElectricalProject());
  // Restore measurement annotations (absent on an older file ⇒ empty).
  read(measurementsProvider.notifier).set(doc.measurements);
  // Restore designated tank areas (absent on an older file ⇒ empty).
  read(tankAreasProvider.notifier).set(doc.tanks);
  // Restore designated room/zone areas (absent on an older file ⇒ empty).
  // Round 28 (persist-undo-2-4) — the room counter restarts from the
  // document, past the saved counter and every terminal's generating-room tag.
  read(roomAreasProvider.notifier).load(
    doc.rooms,
    nextSeq: doc.roomNextSeq,
    referencedIds: [for (final n in doc.network.nodes) n.autoPlacedRoomId],
  );
  // Restore traced reference lines (B12; absent on an older file ⇒ empty).
  read(referenceLinesProvider.notifier).set(doc.referenceLines);
  // Restore the structural grid (round K; absent on an older file ⇒ empty),
  // normalised against the loaded sheets — a duplicate-label, coincident or
  // out-of-range entry is dropped (tolerant load).
  read(gridLinesProvider.notifier).set(doc.gridLines, sheets: doc.sheets);
  // Drop the underlay snap caches (vector/ink/reference indices) — they are keyed
  // by sheet id / source path / reference-line ids, all of which restart
  // deterministically per project, so a new project must not inherit the previous
  // one's snap geometry for a colliding id/path.
  read(underlaySnapServiceProvider).invalidateAll();
  // Clear any stale room/tank selection so a deterministic reused id (r0/t0)
  // from the previous project doesn't surface as a phantom selection in the new
  // one (mirrors clearing the network selection on load).
  read(selectedAnnotationProvider.notifier).clear();
  // Drop the diagram-only riser x overrides: they are keyed by node id, and node
  // ids (n0, n1, …) restart per project, so a previous project's dragged riser
  // positions must not re-apply to the new project's colliding ids — reopening
  // re-lays the elevation out from the plan geometry.
  read(schematicLayoutProvider.notifier).clear();
}

/// Start the periodic autosave loop: every [interval], snapshot the current
/// work to the recovery file — but only once the work differs from a clean
/// baseline (so a saved project never leaves a stale recovery snapshot behind).
/// The baseline is the last clean Save/Open when one exists, else the untouched
/// virgin default: a blank launch (or one that only carries the seeded sample
/// board) is clean and writes nothing, while an electrical-only or measurement-
/// only project — which has no drawn network nodes — DOES get recovered. Returns
/// the timer so the caller can cancel it.
Timer startAutosave(
  ProviderContainer c, {
  Duration interval = const Duration(seconds: 15),
  // The recovery snapshot path. When null (production), a PER-PROJECT slot is
  // computed each tick from the live project path ([recoverySlotFor]) so every
  // project has its own snapshot instead of clobbering one global file; tests
  // inject a unique fixed temp path so concurrently-running isolates don't race.
  String? recoveryPath,
}) {
  // A `Timer.periodic` callback can't `await`, and the encode below now does —
  // guard against a slow tick still being in flight when the next one fires (two
  // overlapping ticks would race each other over the shared mirror/recovery
  // state), by skipping a tick rather than starting a second one on top of it.
  var tickInFlight = false;
  return Timer.periodic(interval, (_) {
    if (tickInFlight) return;
    tickInFlight = true;
    _autosaveTick(c, recoveryPath).whenComplete(() => tickInFlight = false);
  });
}

/// Above this many network elements the tick's JSON encode moves off-thread.
/// Below it the encode is sub-millisecond, and a synchronous encode keeps the
/// tick's timing deterministic (an [Isolate.run] spawn costs more than the
/// encode it offloads for small docs, and made recovery-write latency flaky
/// under test/suite load).
const int kAutosaveOffloadThreshold = 400;

/// One autosave tick's body, factored out so it can `await` (the
/// `Timer.periodic` callback itself cannot). [buildDocument] must stay on the UI
/// isolate — it reads live Riverpod state, which isn't isolate-transferable —
/// but the resulting [ProjectDocument] is a plain, already-built data graph, so
/// for a LARGE project the tick's actual CPU cost (the indented JSON stringify
/// over the whole project: floors, sheets, the full Network, the electrical
/// sub-model, settings) is offloaded to an [Isolate.run], the same pattern
/// [gatherSheetAssetsAsync] uses for the Save path's asset embedding — so the
/// periodic dirty-check no longer competes with drag/pan/solve for the UI
/// thread's frame budget. Small projects (under [kAutosaveOffloadThreshold]
/// elements) encode synchronously: the isolate spawn would cost more than the
/// encode, and the deterministic timing keeps the recovery-write invariants
/// (and their tests) exact.
Future<void> _autosaveTick(ProviderContainer c, String? recoveryPath) async {
  try {
    final doc = buildDocument(c.read);
    final complexity = doc.network.nodes.length +
        doc.network.edges.length +
        doc.sheets.length;
    // Capture the comparands BEFORE the off-thread encode: a Save / Open /
    // File-New can land while the encode is in flight, and comparing this
    // tick's pre-await snapshot against a post-await baseline would write a
    // phantom recovery slot for already-superseded work (the TOCTOU the
    // synchronous encode could never hit).
    final saved = c.read(lastSavedSignatureProvider);
    final pathBefore = c.read(currentProjectPathProvider);
    final encoded = complexity > kAutosaveOffloadThreshold
        ? await Isolate.run(doc.encode)
        : doc.encode();
    // If the clean baseline or the project identity moved while the encode
    // was off-thread, this tick's snapshot is stale — skip; the next tick
    // (15 s) reads the settled state.
    if (c.read(lastSavedSignatureProvider) != saved ||
        c.read(currentProjectPathProvider) != pathBefore) {
      return;
    }
    // Clean when it matches the last real Save, or (never saved yet) still equals
    // the untouched virgin default — either way there is nothing worth recovering.
    final clean = saved != null
        ? encoded == saved
        : encoded == virginDocumentSignature(c.read);
    // Piggy-back the "edited" indicator on the signature comparison we're
    // already doing (Save/Open clear it eagerly; this catches new edits).
    c.read(projectDirtyProvider.notifier).set(!clean);
    // Skip when the work already matches the clean baseline (no phantom
    // recovery), or when we've already mirrored this exact content. The mirror
    // lives in [autosaveMirrorProvider] (not a closure) so Save/Open reset it.
    if (clean || encoded == c.read(autosaveMirrorProvider)) {
      return;
    }
    final projectPath = c.read(currentProjectPathProvider);
    // Round 48 (persist-io-1) — never overwrite a PENDING crash snapshot (the
    // one the launch banner still offers) with this session's work: only its
    // Restore or an explicit Discard may replace it.
    // Round 49 (regression-autosave-no-protection-while-snapshot-pending) —
    // and never leave this session unprotected either: while the pending
    // snapshot owns the slot, this session's work goes to a sibling slot.
    // Round 50 (regression-4) — EVERY unresolved member of the pending
    // snapshot's family is protected (two crashes with the banner left open
    // leave the first crash's work in the primary and the second's in the
    // sibling — whichever is offered, the other is never overwritten): this
    // session writes to the first family member it owns or that is free.
    final slot = sessionRecoverySlot(
        c.read, recoveryPath ?? recoverySlotFor(projectPath));
    c.read(autosaveMirrorProvider.notifier).set(encoded);
    c.read(sessionRecoverySlotsProvider.notifier).add(slot);
    // R4: AWAIT the write. Un-awaited, the tick's future completed the instant
    // the write was scheduled, so `tickInFlight` cleared while the file IO was
    // still running — two slow ticks could then race the SAME `.tmp` / `.bak`
    // siblings the atomic write uses, and any exception escaped as an unhandled
    // async error instead of the guarded path below. Awaiting makes the
    // documented overlap guard actually cover the write.
    await writeRecovery(
      doc,
      path: slot,
      // Stash the source file so a Restore can re-link the file identity.
      sourcePath: projectPath,
    );
  } on StateError {
    // The container was torn down (app quit / test teardown) while this tick's
    // off-thread encode was still in flight — nothing left to update.
  }
}
