/// App-side MECHANICAL riser single-line export actions — gather the live
/// network / sizing / building / feed-strategy providers, build the pure-engine
/// [SldSheet] (`report/mechanical_sld_drawing.dart`), render it to a vector PDF
/// or DXF via the discipline-neutral `report/sld_export.dart`, and write the
/// result to a user-chosen file. The mechanical mirror of
/// `ui/electrical/electrical_export.dart`.
///
/// The KETERANGAN legend + title block ride the EXPORT sheet (the live working
/// canvas keeps them off by default), so a real issued drawing always carries
/// its key while the editing surface stays uncluttered.
library;

import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mechx_engine/geometry/building.dart' show BuildingLevels;
import 'package:mechx_engine/network/network.dart';
import 'package:mechx_engine/report/drawing_chrome.dart';
import 'package:mechx_engine/report/number_format.dart' show kAutoMark;
import 'package:mechx_engine/report/mechanical_sld_drawing.dart';
import 'package:mechx_engine/report/plan_symbols.dart' show equipmentNodeTags;
import 'package:mechx_engine/report/riser_pagination.dart'
    show paginatedRiserSheets;
import 'package:mechx_engine/report/riser_tags.dart'
    show
        RiserSystem,
        drawnWaterFeedEquipment,
        equipmentDetail,
        riserFeedNote,
        riserSystemNetwork,
        riserSystemOf;
import 'package:mechx_engine/report/issued_sld_drawing.dart'
    show IssuedSldDrawing;
import 'package:mechx_engine/report/sld_sheet.dart';
import 'package:mechx_engine/sizing/network_sizing.dart' show EdgeSizing;
import 'package:mechx_engine/units.dart' show Length;

import '../../store/app_state.dart';
import '../../store/document_control_store.dart';
import '../../store/fire_store.dart' show fireBreakTankIdsProvider;
import '../../store/electrical_feed.dart'
    show issuedRiserEquipmentDetailsProvider, scheduledTransferPumpNodeIdsProvider;
import '../../store/project_store.dart';
import '../../store/network_store.dart';
import '../../store/sizing_store.dart';
import '../../store/solve_store.dart';
import '../inspector/project_panel.dart' show pickExportSave, runExportGuarded;
import '../shell/issued_sld_drawings.dart'
    show
        IssuedRiserHeader,
        issuedMechanicalRiserHeaders,
        issuedMechanicalRiserOf,
        issuedMechanicalRiserOverview,
        issuedRiserOverviewChrome,
        issuedSldChrome,
        riserOverviewTitle;
import '../strings/app_strings.dart';
import '../strings/occupancy_label.dart';

/// A short title-block supply note from the live feed strategy + the tanks
/// actually present (honest — only mentions a tank/pump the network has).
String _supplyNote(Network net, FeedStrategy feed, DrawingLanguage lang) {
  // Consultant-draft round G — a note: Indonesian when bilingual.
  String n(String id, String en) => lang == DrawingLanguage.english ? en : id;
  // Round 30 — water-network equipment only (a fire pump is not a booster).
  final eq = drawnWaterFeedEquipment(net);
  final hasRoofTank = eq.hasRoofTank;
  final hasGroundTank = eq.hasGroundTank;
  final hasPump = eq.hasPump;
  // Round 17 — the feed note follows the drawn equipment (no roof tank ⇒ no
  // gravity downfeed), the shared engine `riserFeedNote`.
  final parts = <String>[
    riserFeedNote(
      downfeed: feed == FeedStrategy.downfeed,
      hasRoofTank: hasRoofTank,
      hasPump: hasPump,
      language: lang,
    ),
  ];
  if (hasRoofTank) parts.add(n('tangki atap', 'roof tank'));
  if (hasGroundTank) parts.add(n('tangki bawah', 'ground tank'));
  if (hasPump) parts.add(n('pompa', 'pump'));
  return parts.join(' - ');
}

/// The KETERANGAN system-notes lines for the exported sheet — the SAME live
/// echoes the canvas `_SystemNotes` card shows: the feed strategy, each tank
/// actually present with its REAL capacity, the occupancy class, and the peak
/// design flow when a supply pump was sized (upfeed). HONEST: a datum that
/// doesn't exist (no tank, no pump on downfeed) is simply not written.
List<String> _systemNotes(WidgetRef ref, Network net) {
  final feed = ref.read(feedStrategyProvider);
  final occupancy = ref.read(occupancyProvider);
  final peakFlow = ref.read(supplyPeakFlowProvider);
  // Consultant-draft round G — the KETERANGAN notes print in the drawing
  // language (Indonesian when bilingual, as every note).
  final lang = ref.read(documentControlProvider).drawingLanguage;
  String n(String id, String en) => lang == DrawingLanguage.english ? en : id;

  // Capacity of the first node with [component] carrying a stored capacity —
  // the shared engine `equipmentDetail` ('237 m3'), so the note matches the
  // on-node suffix exactly.
  String? tankM3(NodeComponent component) {
    for (final n in net.nodes) {
      if (n.component != component) continue;
      final d = equipmentDetail(n);
      if (d != null) return d;
    }
    return null;
  }

  // F9: assert '(roof tank)' ONLY when a roofTank actually exists in the
  // network (mirrors `_supplyNote`) — the KETERANGAN must never claim
  // equipment the design doesn't contain.
  // Round 30 — water-network equipment only (a fire pump is not a booster).
  final eq = drawnWaterFeedEquipment(net);
  final lines = <String>[
    riserFeedNote(
      downfeed: feed == FeedStrategy.downfeed,
      hasRoofTank: eq.hasRoofTank,
      hasPump: eq.hasPump,
      hasWaterMeter: eq.hasWaterMeter,
      detailed: true,
      language: lang,
    ),
  ];
  final roofM3 = tankM3(NodeComponent.roofTank);
  if (roofM3 != null) lines.add('${n('Tangki atap', 'Roof tank')}: $roofM3');
  final groundM3 = tankM3(NodeComponent.groundTank);
  if (groundM3 != null) {
    lines.add('${n('Tangki bawah', 'Ground tank')}: $groundM3');
  }
  // Backlog T-2 — explain the '(auto)' capacity mark once.
  if (net.nodes.any((node) => node.tankCapacityAuto)) {
    lines.add(
      // Round N fix — the ONE '(auto)' meaning G-003 and the riser legend
      // print (the drawing string table), not a sheet-local wording.
      '$kAutoMark = ${DrawingStrings(lang).note(DwgText.autoMarkMeaning)}',
    );
  }
  // Round 29 (ui-journeys-3-occupancy-two-vocabularies) — the Building
  // input's own label in the active locale (was the hard-coded English enum
  // name 'Private', unlike the 'Residential' the engineer picked).
  final str = MechXStringsData(
    lang == DrawingLanguage.english ? AppLocale.en : AppLocale.id,
  );
  lines.add(
    str.format(StringKey.schematicNotesOccupancy, {
      'label': str(occupancyLabelKey(occupancy)),
    }),
  );
  // Peak design flow is upfeed-only (supplyPeakFlowProvider null on
  // downfeed) and is the BUILDING trunk flow, never an inline booster's
  // partial flow (Round 15 r2). Never
  // fabricate a m3/day figure when no pump flow exists.
  if (peakFlow != null) {
    lines.add(
      '${n('Debit puncak rencana', 'Peak design flow')}: '
      '${peakFlow.inLitersPerSecond.toStringAsFixed(1)} L/s',
    );
  }
  return lines;
}

/// Consultant-draft round M — the live inputs of every riser sheet of ONE
/// export call, read once ([liveRiserInputs]) and shared by all its pages and
/// systems. Everything is computed on the FULL effective network, so an
/// equipment tag, a duty or a break-tank name is the same on every system
/// sheet.
class LiveRiserInputs {
  const LiveRiserInputs({
    required this.network,
    required this.sizing,
    required this.building,
    required this.downfeed,
    required this.supplyNote,
    required this.detailByNode,
    required this.edgeLengths,
    required this.notes,
    required this.nodeTags,
    required this.transferPumpNodeIds,
    required this.fireBreakTankIds,
    required this.hotWaterRecirc,
    required this.language,
  });

  final Network network;
  final Map<String, EdgeSizing> sizing;
  final BuildingLevels building;
  final bool downfeed;
  final String supplyNote;
  final Map<String, String> detailByNode;
  final Map<String, Length> edgeLengths;
  final List<String> notes;
  final Map<String, String> nodeTags;
  final Set<String> transferPumpNodeIds;
  final Set<String> fireBreakTankIds;
  final bool hotWaterRecirc;
  final DrawingLanguage language;
}

/// The live riser inputs from the current project providers (the SAME §10
/// geometry the working canvas reads), with the B1 export-parity extras the
/// on-screen Auto view already draws: per-node equipment detail suffixes
/// (tank m3 / pump-fan kW), the KETERANGAN system notes, the stable
/// equipment tags.
LiveRiserInputs liveRiserInputs(WidgetRef ref) {
  final project = ref.read(projectControllerProvider);
  // Backlog T-2 — the effective network (an auto tank capacity injected,
  // W-5), the SAME nodes the sizing read; at rest it is the live network.
  final network = ref.read(sizingNetworkProvider);
  final building = project.building;
  final feed = ref.read(feedStrategyProvider);
  final language = ref.read(documentControlProvider).drawingLanguage;
  return LiveRiserInputs(
    network: network,
    sizing: ref.read(sizingProvider),
    building: building,
    downfeed: feed == FeedStrategy.downfeed,
    supplyNote: _supplyNote(network, feed, language),
    // Per-node capacity/duty suffixes — the same provider-fed resolution the
    // canvas uses (`equipmentDetail` returns null when no datum exists).
    // Round 12 — each node's OWN duty (fire pump / booster / per-root fan).
    // Fix round 3 (O2) — the issued sheet's plant items carry their duty.
    detailByNode: ref.read(issuedRiserEquipmentDetailsProvider),
    // N6: the same §10 length-per-edge map the plan export builds — a run
    // via the sheet calibration, a riser via the true elevation delta — so
    // every pipe run/riser tag carries its take-off / prefab length.
    edgeLengths: <String, Length>{
      for (final e in network.edges)
        e.id: edgeLength(
          e,
          network,
          calibrationBySheet: project.calibrations,
          building: building,
          mounting: project.mounting,
        ),
    },
    notes: _systemNotes(ref, network),
    // drafting-7: the riser's equipment carries the SAME stable tag as the
    // plan + the equipment schedule (P-08 · 2.2 kW).
    nodeTags: equipmentNodeTags(network),
    // Round 17 — the transfer pump is captioned TRANSFER PUMP on the sheet.
    transferPumpNodeIds: ref.read(scheduledTransferPumpNodeIdsProvider),
    // Backlog Z-4 — fire zone break tanks are named so on the riser.
    fireBreakTankIds: ref.read(fireBreakTankIdsProvider),
    // Round 21 (riser-drafting-2-1) — the HWR recirculation return leg the
    // canvas draws rides the issued sheet too (issued >= preview).
    hotWaterRecirc: ref.read(hotWaterAssumedReturnProvider),
    language: language,
  );
}

/// Build the live mechanical riser [SldSheet] of [system] — null = the
/// combined OVERVIEW of every system (the report figure; not an issued
/// drawing) — from the current project providers. Public for the export
/// wiring test.
///
/// Consultant-draft round M — a system sheet is the SAME builder on the
/// system's sub-network (`services`): the builder is handed the full network
/// and filters it once. The feed notes, the supply note and the hot-water
/// return ride the clean-water sheet (and the overview) only.
///
/// Round 21 (riser-drafting-2-2) — [floorRange] builds one PAGE of a
/// paginated riser ([buildLiveRiserPages]). [inputs] shares one
/// [liveRiserInputs] read between the pages of one export.
SldSheet buildLiveRiserSheet(
  WidgetRef ref,
  RiserSystem? system, {
  ({int lo, int hi})? floorRange,
  MechRiserExtras extras = MechRiserExtras.auto,
  int? columnPart,
  MechRiserPlant plant = MechRiserPlant.auto,
  LiveRiserInputs? inputs,
}) {
  final i = inputs ?? liveRiserInputs(ref);
  final water = system == null || system == RiserSystem.cleanWater;
  return buildMechanicalRiserSld(
    network: i.network,
    sizing: i.sizing,
    building: i.building,
    services: system?.services,
    downfeed: i.downfeed,
    supplyNote: water ? i.supplyNote : '',
    equipmentDetailByNodeId: i.detailByNode,
    edgeLengths: i.edgeLengths,
    notes: water ? i.notes : const [],
    detailCallouts: true,
    nodeTags: i.nodeTags,
    transferPumpNodeIds: i.transferPumpNodeIds,
    fireBreakTankIds: i.fireBreakTankIds,
    hotWaterRecirc: water && i.hotWaterRecirc,
    floorRange: floorRange,
    extras: extras,
    columnPart: columnPart,
    plant: plant,
    language: i.language,
    // Consultant-draft round M (S1) — an issued system sheet is drawn in the
    // schematic style; the overview keeps the classic riser.
    style: system == null ? MechRiserStyle.classic : MechRiserStyle.schematic,
  );
}

/// Round 21 (riser-drafting-2-2) — the riser of [system] (null = the
/// overview) as issuable PDF PAGES: one sheet when it prints at the 7 pt
/// legibility floor, else the fewest floor-range pages that print as large
/// as the sheet allows ([paginatedRiserSheets]; `LANJUT KE <floor>` match
/// stubs at each break, the extras on the lowest-floor page).
///
/// Drawing-review D4 — [diagramTitle] must be the title the issuing PDF
/// stamps (the register title, which may wrap to a taller title block):
/// measured with a shorter one, a page passed the 7 pt check here and
/// printed at 6.86 pt on the issued sheet. Omitted ⇒ the system's own
/// issued title, chrome and project name.
List<SldSheet> buildLiveRiserPages(
  WidgetRef ref,
  RiserSystem? system, {
  String? diagramTitle,
  DrawingChrome? chrome,
  String? projectName,
}) {
  final project = ref.read(projectControllerProvider);
  final inputs = liveRiserInputs(ref);
  // Round M fix (2026-11-28) — a system sheet paginates only the floors its
  // system occupies (the builder draws the same span, [riserSheetFloorSpan]);
  // the overview keeps every level.
  final span = system == null
      ? null
      : riserSheetFloorSpan(
          riserSystemNetwork(inputs.network, system.services),
          inputs.building,
        );
  final firstLevel = span?.lo ?? 0;
  SldSheet sheet({
    ({int lo, int hi})? floorRange,
    MechRiserExtras extras = MechRiserExtras.auto,
    int? columnPart,
    MechRiserPlant plant = MechRiserPlant.auto,
  }) =>
      buildLiveRiserSheet(
        ref,
        system,
        floorRange: floorRange,
        extras: extras,
        columnPart: columnPart,
        plant: plant,
        inputs: inputs,
      );
  return paginatedRiserSheets(
    build: (r) => sheet(floorRange: r),
    // Drawing review R2 — the exact 7 pt floor: the lowest-floor page may
    // shed its extras to a continuation sheet.
    buildWithoutExtras: (r) =>
        sheet(floorRange: r, extras: MechRiserExtras.none),
    buildExtrasOnly: () =>
        sheet(floorRange: (lo: firstLevel, hi: firstLevel),
            extras: MechRiserExtras.only),
    // Drawing review S4 — a width-bound lone floor splits its fixture
    // columns over two pages.
    buildColumnPart: (r, part, bare) => sheet(
      floorRange: r,
      columnPart: part,
      extras: bare ? MechRiserExtras.none : MechRiserExtras.auto,
    ),
    // Drawing backlog I-2 — a plant-level floor's plant group in its own
    // row, else on its own '<floor> - PLANT' page.
    buildPlantRow: (r, bare) => sheet(
      floorRange: r,
      plant: MechRiserPlant.row,
      extras: bare ? MechRiserExtras.none : MechRiserExtras.auto,
    ),
    buildPlantPart: (r, part, bare) => sheet(
      floorRange: r,
      columnPart: part,
      plant: MechRiserPlant.split,
      extras: bare ? MechRiserExtras.none : MechRiserExtras.auto,
    ),
    levelCount: span == null ? project.building.levelCount : span.hi + 1,
    firstLevel: firstLevel,
    // Drawing review R2 — measured with the chrome + project name the sheet
    // is ISSUED with (a taller issued title block printed a page the
    // paginator passed at 7 pt at 6.78 pt): the 7 pt floor is exact.
    chrome: chrome ??
        (system == null
            ? issuedRiserOverviewChrome(ref)
            : issuedSldChrome(
                ref,
                DrawingSeries.mechanicalRiser,
                index: system.slot,
              )),
    projectName:
        projectName ??
        (project.name.isEmpty ? 'Untitled project' : project.name),
    diagramTitle: diagramTitle ??
        (system == null
            ? riserOverviewTitle(ref)
            : riserSystemTitle(
                system,
                hasHotWater: inputs.network.edges
                    .any((e) => e.service == ServiceType.hotWater),
                language: inputs.language,
              )),
  );
}

/// The file stem a riser export defaults to.
String _exportBase(WidgetRef ref) {
  final name = ref.read(projectControllerProvider).name;
  return name.isEmpty ? 'mechanical' : name;
}

/// Consultant-draft round M — the drawing the Riser view's current [focus]
/// exports: no focus = the unnumbered OVERVIEW; a focused service = its
/// SYSTEM's issued schematic (the package's own file, byte for byte); null
/// when that system is not drawn (a sticky focus after its last pipe was
/// deleted) — nothing to export.
({IssuedSldDrawing drawing, String fileSuffix})? _riserOfFocus(
    WidgetRef ref, ServiceType? focus) {
  if (focus == null) {
    return (
      drawing: issuedMechanicalRiserOverview(ref),
      fileSuffix: 'riser-overview',
    );
  }
  final system = riserSystemOf(focus);
  for (final h in issuedMechanicalRiserHeaders(ref)) {
    if (h.system == system) {
      return (
        drawing: issuedMechanicalRiserOf(ref, system),
        fileSuffix: h.fileSuffix,
      );
    }
  }
  return null;
}

/// Export the Riser view's current drawing as a native (vector) PDF: the
/// overview with no focus, else the focused service's SYSTEM schematic
/// ([_riserOfFocus]). Routed through the shared export guard (H3): zero-length
/// gate + try/catch + the "Exported ..." pill + Report-stage credit; an
/// undrawn system reports "nothing to export" and writes no file.
Future<void> exportMechanicalRiserPdf(WidgetRef ref, ServiceType? focus) =>
    runExportGuarded(
      ref,
      name: 'riser single-line (PDF)',
      write: () async {
        // Drawing backlog I-1 — the package's own page list: legible
        // floor-range pages, LANJUT KE marks, `SHEET i of n`.
        final d = _riserOfFocus(ref, focus);
        if (d == null) return null;
        final bytes = d.drawing.toPdf();
        final full = await pickExportSave(
          ref,
          dialogTitle: MechXStringsData(ref.read(localeProvider))(
            StringKey.exportTitleSldPdf,
          ),
          fileName: '${_exportBase(ref)}-${d.fileSuffix}.pdf',
          ext: 'pdf',
        );
        if (full == null) return false;
        await File(full).writeAsBytes(bytes);
        return true;
      },
    );

/// Export the Riser view's current drawing as a DXF (R12) drawing file — see
/// [exportMechanicalRiserPdf].
Future<void> exportMechanicalRiserDxf(WidgetRef ref, ServiceType? focus) =>
    runExportGuarded(
      ref,
      name: 'riser single-line (DXF)',
      write: () async {
        // Drawing backlog I-1 — the PDF's pages, one model-space frame each.
        final d = _riserOfFocus(ref, focus);
        if (d == null) return null;
        final dxf = d.drawing.toDxf();
        final full = await pickExportSave(
          ref,
          dialogTitle: MechXStringsData(ref.read(localeProvider))(
            StringKey.exportTitleSldDxf,
          ),
          fileName: '${_exportBase(ref)}-${d.fileSuffix}.dxf',
          ext: 'dxf',
        );
        if (full == null) return false;
        await File(full).writeAsString(dxf);
        return true;
      },
    );

// ── The riser drawing SET: one file per drawn system ─────────────────────────

/// Consultant-draft round M — write the riser SET as a file SERIES beside
/// the picked base path: each drawn system's issued schematic as
/// `<stem>-m20k-<code>-riser-sld.<ext>`, the same suffixes and the same
/// bytes the submittal package writes. No drawn system ⇒ null (nothing to
/// export), no dialog.
///
/// Round M fix (2026-11-28) — the OS save dialog confirms only the picked
/// name, which is never written; a sibling file already named
/// `<stem>-m20k-<code>-riser-sld.<ext>` is REPLACED without a prompt (the
/// same convention as the standalone plan export's `<name>-detail.pdf`).
Future<bool?> _writeRiserSet(
  WidgetRef ref, {
  required String ext,
  required StringKey dialogTitle,
  required Future<void> Function(File file, IssuedSldDrawing d) write,
}) async {
  final List<IssuedRiserHeader> headers = issuedMechanicalRiserHeaders(ref);
  if (headers.isEmpty) return null;
  final path = await pickExportSave(
    ref,
    dialogTitle: MechXStringsData(ref.read(localeProvider))(dialogTitle),
    fileName: '${_exportBase(ref)}.$ext',
    ext: ext,
  );
  if (path == null) return false;
  // The picked path is the SERIES base name; each system writes beside it
  // with its own suffix, so strip the normalized extension back off.
  final stem = path.endsWith('.$ext')
      ? path.substring(0, path.length - ext.length - 1)
      : path;
  for (final h in headers) {
    await write(
      File('$stem-${h.fileSuffix}.$ext'),
      issuedMechanicalRiserOf(ref, h.system),
    );
  }
  return true;
}

/// Export the riser drawing SET as one vector PDF per drawn system
/// ([_writeRiserSet]). [focus] is accepted for menu-signature parity but
/// ignored — the set always covers every drawn system.
Future<void> exportMechanicalRiserSetPdf(WidgetRef ref, ServiceType? focus) =>
    runExportGuarded(
      ref,
      name: 'riser drawing set',
      write: () => _writeRiserSet(
        ref,
        ext: 'pdf',
        dialogTitle: StringKey.exportTitleRiserSetPdf,
        write: (file, d) => file.writeAsBytes(d.toPdf()),
      ),
    );

/// Export the riser drawing SET as one DXF per drawn system
/// ([_writeRiserSet]). [focus] is accepted for menu-signature parity but
/// ignored.
Future<void> exportMechanicalRiserSetDxf(WidgetRef ref, ServiceType? focus) =>
    runExportGuarded(
      ref,
      name: 'riser drawing set',
      write: () => _writeRiserSet(
        ref,
        ext: 'dxf',
        dialogTitle: StringKey.exportTitleRiserSetDxf,
        write: (file, d) => file.writeAsString(d.toDxf()),
      ),
    );
