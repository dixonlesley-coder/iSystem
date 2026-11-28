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
import 'package:mechx_engine/network/network.dart';
import 'package:mechx_engine/report/drawing_chrome.dart';
import 'package:mechx_engine/report/electrical_pdf_export.dart'
    show electricalSldSheetsToPdf;
import 'package:mechx_engine/report/mechanical_sld_drawing.dart';
import 'package:mechx_engine/report/plan_symbols.dart' show equipmentNodeTags;
import 'package:mechx_engine/report/riser_pagination.dart'
    show paginatedRiserSheets;
import 'package:mechx_engine/report/riser_tags.dart'
    show
        drawnWaterFeedEquipment,
        equipmentDetail,
        riserFeedNote,
        riserServiceCode;
import 'package:mechx_engine/report/sld_sheet.dart';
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
import '../inspector/project_panel.dart'
    show kDrawServices, pickExportSave, runExportGuarded;
import '../shell/issued_sld_drawings.dart' show issuedMechanicalRiser;
import '../strings/app_strings.dart';
import '../strings/occupancy_label.dart';

/// The title-block heading for the active system [focus] — a per-service riser
/// title (Indonesian air-bersih convention) when one system is filtered, else
/// the generic mechanical single-line heading. ASCII-only (renders in PDF/DXF).
///
/// I2 — PUBLIC so the one-folder submittal package renders its bundled riser
/// PDF **and** DXF under the exact heading the standalone riser exports use
/// (one title source: the two formats can never disagree).
String riserDiagramTitle(ServiceType? focus) {
  if (focus == null) return 'MECHANICAL SINGLE-LINE DIAGRAM';
  return switch (focus) {
    ServiceType.coldWater => 'DIAGRAM SISTEM AIR BERSIH',
    ServiceType.hotWater => 'HOT WATER RISER DIAGRAM',
    // B2: drainage / vent / storm carry the same Indonesian sheet language as
    // the air-bersih deliverable.
    ServiceType.drainage => 'DIAGRAM SISTEM AIR KOTOR & BEKAS',
    ServiceType.vent => 'DIAGRAM SISTEM VEN',
    ServiceType.rainwater => 'DIAGRAM SISTEM AIR HUJAN',
    // Round 34 (fire-hvac-drawings-no-discipline-split) — one DISTINCT
    // register title per system (two riser sheets never share a title),
    // in the same Indonesian sheet language as plumbing.
    ServiceType.duct => 'DIAGRAM DUCTING SUPPLY',
    ServiceType.returnAir => 'DIAGRAM DUCTING RETURN',
    ServiceType.exhaust => 'DIAGRAM DUCTING EXHAUST',
    ServiceType.fireSprinkler => 'DIAGRAM SISTEM SPRINKLER',
    ServiceType.fireHydrant => 'DIAGRAM SISTEM HIDRAN',
  };
}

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
      n(
        '(auto) = dihitung aplikasi dari kebutuhan harian; bukan input',
        '(auto) = sized by the app from daily demand; not entered',
      ),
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

/// Build the live mechanical riser [SldSheet] for [focus] from the current
/// project providers (the SAME §10 geometry the working canvas reads), with
/// the B1 export-parity extras the on-screen Auto view already draws: per-node
/// equipment detail suffixes (tank m3 / pump-fan kW), the KETERANGAN system
/// notes, and the H101 detail callouts — so the issued sheet is always >= the
/// preview. Public for the export wiring test.
///
/// Round 21 (riser-drafting-2-2) — [floorRange] builds one PAGE of a
/// paginated riser ([buildLiveRiserPages]).
SldSheet buildLiveRiserSheet(
  WidgetRef ref,
  ServiceType? focus, {
  ({int lo, int hi})? floorRange,
  MechRiserExtras extras = MechRiserExtras.auto,
  int? columnPart,
  MechRiserPlant plant = MechRiserPlant.auto,
}) {
  final project = ref.read(projectControllerProvider);
  // Backlog T-2 — the effective network (an auto tank capacity injected,
  // W-5), the SAME nodes the sizing read; at rest it is the live network.
  final network = ref.read(sizingNetworkProvider);
  final sizing = ref.read(sizingProvider);
  final building = project.building;
  final feed = ref.read(feedStrategyProvider);
  // Per-node capacity/duty suffixes — the same provider-fed resolution the
  // canvas uses (`equipmentDetail` returns null when no datum exists).
  // Round 12 — each node's OWN duty (fire pump / booster / per-root fan).
  // Fix round 3 (O2) — the issued sheet's plant items carry their duty.
  final detailByNode = ref.read(issuedRiserEquipmentDetailsProvider);
  // N6: the same §10 length-per-edge map the plan export builds — a run via the
  // sheet calibration, a riser via the true elevation delta — so every pipe
  // run/riser tag carries its take-off / prefab length on the issued sheet.
  final edgeLengths = <String, Length>{
    for (final e in network.edges)
      e.id: edgeLength(
        e,
        network,
        calibrationBySheet: project.calibrations,
        building: building,
        mounting: project.mounting,
      ),
  };
  return buildMechanicalRiserSld(
    network: network,
    sizing: sizing,
    building: building,
    focus: focus,
    downfeed: feed == FeedStrategy.downfeed,
    supplyNote: _supplyNote(
      network,
      feed,
      ref.read(documentControlProvider).drawingLanguage,
    ),
    equipmentDetailByNodeId: detailByNode,
    edgeLengths: edgeLengths,
    notes: _systemNotes(ref, network),
    detailCallouts: true,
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
    floorRange: floorRange,
    extras: extras,
    columnPart: columnPart,
    plant: plant,
    language: ref.read(documentControlProvider).drawingLanguage,
  );
}

/// Round 21 (riser-drafting-2-2) — the riser for [focus] as issuable PDF
/// PAGES: one sheet when it prints at the 7 pt legibility floor, else the
/// fewest floor-range pages that print as large as the sheet allows
/// ([paginatedRiserSheets]; `LANJUT KE <floor>` match stubs at each break,
/// the extras on the lowest-floor page). The DXF stays one sheet (CAD zooms).
///
/// Drawing-review D4 — [diagramTitle] must be the title the issuing PDF
/// stamps (the submittal uses the register title, which wraps to a taller
/// title block): measured with a shorter one, a page passed the 7 pt check
/// here and printed at 6.86 pt on the issued sheet.
List<SldSheet> buildLiveRiserPages(
  WidgetRef ref,
  ServiceType? focus, {
  String? diagramTitle,
  DrawingChrome? chrome,
  String? projectName,
}) {
  final project = ref.read(projectControllerProvider);
  return paginatedRiserSheets(
    build: (r) => buildLiveRiserSheet(ref, focus, floorRange: r),
    // Drawing review R2 — the exact 7 pt floor: the lowest-floor page may
    // shed its extras to a continuation sheet.
    buildWithoutExtras: (r) => buildLiveRiserSheet(
      ref,
      focus,
      floorRange: r,
      extras: MechRiserExtras.none,
    ),
    buildExtrasOnly: () => buildLiveRiserSheet(
      ref,
      focus,
      floorRange: (lo: 0, hi: 0),
      extras: MechRiserExtras.only,
    ),
    // Drawing review S4 — a width-bound lone floor splits its fixture
    // columns over two pages.
    buildColumnPart: (r, part, bare) => buildLiveRiserSheet(
      ref,
      focus,
      floorRange: r,
      columnPart: part,
      extras: bare ? MechRiserExtras.none : MechRiserExtras.auto,
    ),
    // Drawing backlog I-2 — a plant-level floor's plant group in its own
    // row, else on its own '<floor> - PLANT' page.
    buildPlantRow: (r, bare) => buildLiveRiserSheet(
      ref,
      focus,
      floorRange: r,
      plant: MechRiserPlant.row,
      extras: bare ? MechRiserExtras.none : MechRiserExtras.auto,
    ),
    buildPlantPart: (r, part, bare) => buildLiveRiserSheet(
      ref,
      focus,
      floorRange: r,
      columnPart: part,
      plant: MechRiserPlant.split,
      extras: bare ? MechRiserExtras.none : MechRiserExtras.auto,
    ),
    levelCount: project.building.levelCount,
    // Drawing review R2 — measured with the chrome + project name the sheet
    // is ISSUED with (a taller issued title block printed a page the
    // paginator passed at 7 pt at 6.78 pt): the 7 pt floor is exact.
    chrome: chrome ?? _riserChrome(ref, index: 1, total: 1),
    projectName:
        projectName ??
        (project.name.isEmpty ? 'Untitled project' : project.name),
    diagramTitle: diagramTitle ?? riserDiagramTitle(focus),
  );
}

/// The document-control (D3) chrome for riser sheet [index] of [total]: the
/// drawing number / revision tag / client / DRAWN-CHECKED-APPROVED identity
/// from [documentControlProvider] (unset fields stay null so their title-block
/// rows are omitted) plus today's date — the app formats the clock, the engine
/// never reads it. N19: the drawing NUMBER is derived per sheet (mechanical
/// riser band `M-2xx`, running by [index]) so a set never stamps one number on
/// every sheet; a manual `documentNumber` becomes the PREFIX
/// (`<documentNumber>-<series><index>`, e.g. `BRI-MEP-01-M-201`) — only the
/// cover keeps the bare base.
DrawingChrome _riserChrome(
  WidgetRef ref, {
  required int index,
  required int total,
}) {
  final doc = ref.read(documentControlProvider);
  return applyDocumentIdentity(
      DrawingChrome(
    sheetIndex: index,
    sheetTotal: total,
    drawingNumber: sheetDrawingNumber(
      base: doc.documentNumber,
      series: DrawingSeries.mechanicalRiser,
      index: index,
    ),
    revisionNumber: doc.revisionTag,
    clientName: doc.clientName,
    drawnBy: doc.preparedBy,
    checkedBy: doc.checkedBy,
    approvedBy: doc.approvedBy,
    dateString: DateTime.now().toIso8601String().split('T').first,
  ),
      doc);
}

/// Export the mechanical riser single-line as a native (vector) PDF. Routed
/// through the shared export guard (H3) like its sibling set exports below:
/// zero-length gate + try/catch + the "Exported ..." pill + Report-stage
/// credit — never a silent bare write.
Future<void> exportMechanicalRiserPdf(WidgetRef ref, ServiceType? focus) =>
    runExportGuarded(
      ref,
      name: 'riser single-line (PDF)',
      write: () async {
        // Drawing backlog I-1 — the package's own page list (the combined
        // riser IS the package's M-201): legible floor-range pages, LANJUT
        // KE marks, `SHEET i of n`.
        final bytes = issuedMechanicalRiser(ref, focus).toPdf();
        final project = ref.read(projectControllerProvider);
        final base = project.name.isEmpty ? 'mechanical' : project.name;
        final full = await pickExportSave(
          ref,
          dialogTitle: MechXStringsData(ref.read(localeProvider))(
            StringKey.exportTitleSldPdf,
          ),
          fileName: '$base-riser-sld.pdf',
          ext: 'pdf',
        );
        if (full == null) return false;
        await File(full).writeAsBytes(bytes);
        return true;
      },
    );

/// Export the mechanical riser single-line as a DXF (R12) drawing file. Routed
/// through the shared export guard (H3) — see [exportMechanicalRiserPdf].
Future<void> exportMechanicalRiserDxf(WidgetRef ref, ServiceType? focus) =>
    runExportGuarded(
      ref,
      name: 'riser single-line (DXF)',
      write: () async {
        // Drawing backlog I-1 — the PDF's pages, one model-space frame each
        // (was one unpaginated sheet).
        final dxf = issuedMechanicalRiser(ref, focus).toDxf();
        final project = ref.read(projectControllerProvider);
        final base = project.name.isEmpty ? 'mechanical' : project.name;
        final full = await pickExportSave(
          ref,
          dialogTitle: MechXStringsData(ref.read(localeProvider))(
            StringKey.exportTitleSldDxf,
          ),
          fileName: '$base-riser-sld.dxf',
          ext: 'dxf',
        );
        if (full == null) return false;
        await File(full).writeAsString(dxf);
        return true;
      },
    );

// ── B3: the numbered riser drawing SET (all systems) ─────────────────────────

/// The services that get their own sheet in the riser drawing SET — those with
/// at least one drawn edge, in the canonical draw order. Public for the export
/// wiring test.
List<ServiceType> riserSetServices(Network net) => [
  for (final s in kDrawServices)
    if (net.edges.any((e) => e.service == s)) s,
];

/// The set's sheet sequence: the combined all-systems sheet first, then one
/// focused sheet per service actually drawn.
List<ServiceType?> _riserSetFoci(WidgetRef ref) => [
  null,
  ...riserSetServices(ref.read(networkControllerProvider).network),
];

/// Export the riser drawing SET as ONE multi-page vector PDF: the combined
/// sheet, then one sheet per drawn system, each page stamped with its own
/// heading and a real `Sheet i of t` counter (the multi-page engine re-stamps
/// the counter per page) over the shared document-control chrome. [focus] is
/// accepted for menu-signature parity but ignored — the set always covers all
/// systems. Routed through the shared export guard + "Exported ..." feedback.
Future<void> exportMechanicalRiserSetPdf(WidgetRef ref, ServiceType? focus) =>
    runExportGuarded(
      ref,
      name: 'riser drawing set',
      write: () async {
        final foci = _riserSetFoci(ref);
        final project = ref.read(projectControllerProvider);
        // Round 21 — each system's riser paginated to legible pages;
        // drawing backlog I-1 — by the shared issued-drawing builder.
        final paged = [
          for (final f in foci)
            for (final d in [issuedMechanicalRiser(ref, f)])
              for (final page in d.pages) (d.diagramTitle, page),
        ];
        final bytes = electricalSldSheetsToPdf(
          sheets: [for (final p in paged) p.$2],
          title: 'iSystem mechanical riser drawing set',
          diagramTitles: [for (final p in paged) p.$1],
          chrome: _riserChrome(ref, index: 1, total: paged.length),
          projectName: project.name.isEmpty ? 'Untitled project' : project.name,
        );
        final base = project.name.isEmpty ? 'mechanical' : project.name;
        final full = await pickExportSave(
          ref,
          dialogTitle: MechXStringsData(ref.read(localeProvider))(
            StringKey.exportTitleRiserSetPdf,
          ),
          fileName: '$base-riser-set.pdf',
          ext: 'pdf',
        );
        if (full == null) return false;
        await File(full).writeAsBytes(bytes);
        return true;
      },
    );

/// Export the riser drawing SET as a numbered DXF file series: the user picks
/// ONE base name and each sheet writes beside it with its system suffix —
/// `base-ALL.dxf` (combined) then `base-CW.dxf`, `base-D.dxf`, ... — each file
/// carrying its own `Sheet i of t` document-control chrome. [focus] is accepted
/// for menu-signature parity but ignored.
Future<void> exportMechanicalRiserSetDxf(WidgetRef ref, ServiceType? focus) =>
    runExportGuarded(
      ref,
      name: 'riser drawing set',
      write: () async {
        final foci = _riserSetFoci(ref);
        final project = ref.read(projectControllerProvider);
        final base = project.name.isEmpty ? 'mechanical' : project.name;
        final path = await pickExportSave(
          ref,
          dialogTitle: MechXStringsData(ref.read(localeProvider))(
            StringKey.exportTitleRiserSetDxf,
          ),
          fileName: '$base-riser-set.dxf',
          ext: 'dxf',
        );
        if (path == null) return false;
        // The picked path is the SERIES base name; each sheet writes beside it
        // with its system suffix, so strip the normalized extension back off.
        final stem = path.endsWith('.dxf')
            ? path.substring(0, path.length - 4)
            : path;
        for (var i = 0; i < foci.length; i++) {
          final f = foci[i];
          final code = f == null ? 'ALL' : riserServiceCode(f);
          // Drawing backlog I-1 — each system's file carries its PDF pages
          // (one frame per page), numbered M-20i by its place in the set.
          final dxf = issuedMechanicalRiser(ref, f, index: i + 1).toDxf();
          await File('$stem-$code.dxf').writeAsString(dxf);
        }
        return true;
      },
    );
