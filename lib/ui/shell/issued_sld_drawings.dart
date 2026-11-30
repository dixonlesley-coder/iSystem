/// Drawing backlog I-1 (2026-11-13) — the ONE place the app builds each
/// issued single-line-family drawing (mechanical riser, electrical SLD,
/// building single-line, electrical riser, power one-line) from the live
/// providers: page list, drawing number + sign-off chrome, project name and
/// heading. The submittal package and every standalone PDF / DXF export call
/// these builders, so a standalone pair is byte-for-byte the package's pair
/// (same pages, `SHEET i of n`, LANJUT marks, drawing number).
library;

import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mechx_engine/network/network.dart' show ServiceType;
import 'package:mechx_engine/report/drawing_chrome.dart';
import 'package:mechx_engine/report/electrical_dxf_export.dart'
    show SldDxfLayers;
import 'package:mechx_engine/report/electrical_pagination.dart'
    show paginatedElectricalOverviewSheets, paginatedElectricalRiserSheets;
import 'package:mechx_engine/report/electrical_pdf_export.dart'
    show electricalSldDetailSheets, electricalSldToPdfPaginated;
import 'package:mechx_engine/report/electrical_sld_drawing.dart'
    show buildPowerOneLineSheet;
import 'package:mechx_engine/report/issued_sld_drawing.dart';
import 'package:mechx_engine/report/riser_tags.dart'
    show RiserSystem, riserSystemsPresent;
import 'package:mechx_engine/report/typical_details.dart'
    show
        TypicalDetailSheet,
        buildTypicalDetailPages,
        typicalDetailTitleBlockHeightPt;

import '../../store/document_control_store.dart';
import '../../store/electrical_store.dart';
import '../../store/project_store.dart';
import '../../store/network_store.dart' show sizingNetworkProvider;
import '../../store/typical_details_store.dart'
    show issuedTypicalDetailsProvider;
import '../electrical/electrical_export.dart'
    show
        adsFailedCircuitIds,
        breakerIcuKaByPanel,
        breakerKaByCircuit,
        containmentByCircuit,
        electricalSheetProjectName;
import '../schematic/schematic_export.dart' show buildLiveRiserPages;

export 'package:mechx_engine/report/issued_sld_drawing.dart'
    show IssuedSldDrawing;

/// The issued chrome of a one-drawing series (sheet 1 of 1, re-stamped per
/// page by the set writers): drawing number by [series] (+ [index]), the
/// Document control revision / client / sign-off, and today's date. The same
/// chrome whether the drawing is issued in the package or on its own.
DrawingChrome issuedSldChrome(
  WidgetRef ref,
  DrawingSeries series, {
  int index = 1,
}) {
  final doc = ref.read(documentControlProvider);
  return applyDocumentIdentity(
      DrawingChrome(
    sheetIndex: 1,
    sheetTotal: 1,
    drawingNumber: sheetDrawingNumber(
        base: doc.documentNumber, series: series, index: index),
    revisionNumber: doc.revisionTag,
    clientName: doc.clientName,
    drawnBy: doc.preparedBy,
    checkedBy: doc.checkedBy,
    approvedBy: doc.approvedBy,
    dateString: DateTime.now().toIso8601String().split('T').first,
  ),
      doc);
}

/// Consultant-draft round M — one row of the issued riser set: the system,
/// its fixed drawing number (`M-20<slot>`), its register / title-block title
/// and its file suffix (`m201-CW-riser-sld`).
typedef IssuedRiserHeader = ({
  RiserSystem system,
  String number,
  String title,
  String fileSuffix,
});

/// Consultant-draft round M — the riser schematics the project ISSUES: one
/// per drawn system ([riserSystemsPresent]) in slot order, each on its fixed
/// number, so an undrawn system leaves a number gap and a number never
/// changes between revisions. Builds no page: the Daftar Gambar, the file
/// names and the title blocks all read these rows.
List<IssuedRiserHeader> issuedMechanicalRiserHeaders(WidgetRef ref) {
  final doc = ref.read(documentControlProvider);
  final net = ref.read(sizingNetworkProvider);
  final hasHotWater = net.edges.any((e) => e.service == ServiceType.hotWater);
  return [
    for (final s in riserSystemsPresent(net))
      (
        system: s,
        number: sheetDrawingNumber(
            base: doc.documentNumber,
            series: DrawingSeries.mechanicalRiser,
            index: s.slot),
        title: riserSystemTitle(s,
            hasHotWater: hasHotWater, language: doc.drawingLanguage),
        fileSuffix: 'm20${s.slot}-${s.fileCode}-riser-sld',
      ),
  ];
}

/// Consultant-draft round M — the issued riser schematic of [system]: the
/// ONE builder the submittal package, the riser set export and the
/// current-view export call, so the three are the same bytes (I-1).
IssuedSldDrawing issuedMechanicalRiserOf(WidgetRef ref, RiserSystem system) {
  final name = ref.read(projectControllerProvider).name.trim();
  final projectName = name.isEmpty ? null : name;
  final doc = ref.read(documentControlProvider);
  final heading = riserSystemTitle(system,
      hasHotWater: ref
          .read(sizingNetworkProvider)
          .edges
          .any((e) => e.service == ServiceType.hotWater),
      language: doc.drawingLanguage);
  final chrome =
      issuedSldChrome(ref, DrawingSeries.mechanicalRiser, index: system.slot);
  return IssuedSldDrawing(
    pages: buildLiveRiserPages(ref, system,
        diagramTitle: heading, chrome: chrome, projectName: projectName),
    title: 'iSystem mechanical riser schematic',
    diagramTitle: heading,
    chrome: chrome,
    projectName: projectName,
    layers: SldDxfLayers.forRiserSystem(system),
  );
}

/// The title of the combined riser OVERVIEW.
String riserOverviewTitle(WidgetRef ref) =>
    DrawingStrings(ref.read(documentControlProvider).drawingLanguage)
        .header(DwgText.titleRiserOverview);

/// The chrome of the riser OVERVIEW: the issued identity with NO drawing
/// number (the row is omitted) and the issue status forced to
/// `IKHTISAR - TIDAK DITERBITKAN` / `OVERVIEW - NOT ISSUED`.
DrawingChrome issuedRiserOverviewChrome(WidgetRef ref) {
  final doc = ref.read(documentControlProvider);
  return applyDocumentIdentity(
          DrawingChrome(
            sheetIndex: 1,
            sheetTotal: 1,
            revisionNumber: doc.revisionTag,
            clientName: doc.clientName,
            drawnBy: doc.preparedBy,
            checkedBy: doc.checkedBy,
            approvedBy: doc.approvedBy,
            dateString: DateTime.now().toIso8601String().split('T').first,
          ),
          doc)
      .withIssueStatus(DrawingStrings(doc.drawingLanguage)
          .callout(DwgText.statusOverviewNotIssued));
}

/// Consultant-draft round M — the combined riser of every system as an
/// on-demand OVERVIEW (the Riser view's 'All' export): not an issued
/// drawing, so it carries no drawing number, is stamped not-issued and is
/// never on the Daftar Gambar or in the submittal package.
IssuedSldDrawing issuedMechanicalRiserOverview(WidgetRef ref) {
  final name = ref.read(projectControllerProvider).name.trim();
  final projectName = name.isEmpty ? null : name;
  final heading = riserOverviewTitle(ref);
  final chrome = issuedRiserOverviewChrome(ref);
  return IssuedSldDrawing(
    pages: buildLiveRiserPages(ref, null,
        diagramTitle: heading, chrome: chrome, projectName: projectName),
    title: 'iSystem mechanical riser overview',
    diagramTitle: heading,
    chrome: chrome,
    projectName: projectName,
    layers: SldDxfLayers.mechanical,
  );
}

/// The electrical detail single-line (E-201): one A3 sheet while it prints
/// at the label floor, else one board (way range) per page.
IssuedSldDrawing issuedElectricalSld(WidgetRef ref) {
  final chrome = issuedSldChrome(ref, DrawingSeries.electricalDetail);
  final projectName = electricalSheetProjectName(ref);
  final heading = drawingSeriesTitle(DrawingSeries.electricalDetail,
            language: ref.read(documentControlProvider).drawingLanguage);
  return IssuedSldDrawing(
    pages: electricalSldDetailSheets(
      project: ref.read(electricalProjectProvider),
      result: ref.read(electricalResultProvider),
      breakerIcuKaByPanelId: breakerIcuKaByPanel(ref),
      breakerKaByCircuitId: breakerKaByCircuit(ref),
      adsFailedCircuitIds: adsFailedCircuitIds(ref),
      containmentByCircuitId: containmentByCircuit(ref),
      chrome: chrome,
      projectName: projectName,
      diagramTitle: heading,
    ),
    title: 'iSystem electrical single-line',
    diagramTitle: heading,
    chrome: chrome,
    projectName: projectName,
  );
}

/// The building single-line overview (E-301), with the source spine,
/// paginated by sub-tree when one sheet would print below the label floor.
IssuedSldDrawing issuedElectricalOverview(WidgetRef ref) {
  final chrome = issuedSldChrome(ref, DrawingSeries.electricalOverview);
  final projectName = electricalSheetProjectName(ref);
  final heading = drawingSeriesTitle(DrawingSeries.electricalOverview,
            language: ref.read(documentControlProvider).drawingLanguage);
  return IssuedSldDrawing(
    pages: paginatedElectricalOverviewSheets(
      project: ref.read(electricalProjectProvider),
      result: ref.read(electricalResultProvider),
      sourceChain: true,
      chrome: chrome,
      projectName: projectName ?? 'Untitled project',
      diagramTitle: heading,
    ),
    title: 'iSystem electrical single-line (overview)',
    diagramTitle: heading,
    chrome: chrome,
    projectName: projectName,
  );
}

/// The floor-by-floor electrical riser (E-401) over the live building
/// levels, with the source spine, paginated by floor range.
IssuedSldDrawing issuedElectricalRiser(WidgetRef ref) {
  final chrome = issuedSldChrome(ref, DrawingSeries.electricalRiser);
  final projectName = electricalSheetProjectName(ref);
  final heading = drawingSeriesTitle(DrawingSeries.electricalRiser,
            language: ref.read(documentControlProvider).drawingLanguage);
  return IssuedSldDrawing(
    pages: paginatedElectricalRiserSheets(
      project: ref.read(electricalProjectProvider),
      result: ref.read(electricalResultProvider),
      building: ref.read(projectControllerProvider).building,
      sourceChain: true,
      chrome: chrome,
      projectName: projectName ?? 'Untitled project',
      diagramTitle: heading,
    ),
    title: 'iSystem electrical building riser',
    diagramTitle: heading,
    chrome: chrome,
    projectName: projectName,
  );
}

/// The power one-line (E-501), or null when the project carries no energy
/// sources to draw one.
IssuedSldDrawing? issuedPowerOneLine(WidgetRef ref) {
  final oneLine = ref.read(electricalAdvancedProvider).powerOneLine;
  if (oneLine == null || oneLine.nodes.isEmpty) return null;
  final heading = drawingSeriesTitle(DrawingSeries.electricalPowerOneLine,
            language: ref.read(documentControlProvider).drawingLanguage);
  return IssuedSldDrawing(
    pages: [
      buildPowerOneLineSheet(oneLine,
          language: ref.read(documentControlProvider).drawingLanguage),
    ],
    title: 'iSystem power one-line',
    diagramTitle: heading,
    chrome: issuedSldChrome(ref, DrawingSeries.electricalPowerOneLine),
    projectName: electricalSheetProjectName(ref),
  );
}

/// The panel schedules (E-601) as one multi-page vector PDF: one board (way
/// range) per page, `SHEET i of n` running over the set.
Uint8List issuedPanelSchedulesPdf(WidgetRef ref) =>
    electricalSldToPdfPaginated(
      project: ref.read(electricalProjectProvider),
      result: ref.read(electricalResultProvider),
      title: 'iSystem electrical panel schedules',
      // Drawing-review D3 — its own drawing: JADWAL PANEL / PANEL SCHEDULES,
      // number E-601 (never the SLD's E-201).
      diagramTitle: drawingSeriesTitle(DrawingSeries.panelSchedule,
            language: ref.read(documentControlProvider).drawingLanguage),
      projectName: electricalSheetProjectName(ref),
      chrome: issuedSldChrome(ref, DrawingSeries.panelSchedule),
      breakerIcuKaByPanelId: breakerIcuKaByPanel(ref),
      breakerKaByCircuitId: breakerKaByCircuit(ref),
      adsFailedCircuitIds: adsFailedCircuitIds(ref),
      containmentByCircuitId: containmentByCircuit(ref),
    );

/// Round P (2026-11-28) — the typical installation details of [sheet]
/// (`M-701` mechanical + fire, `E-701` electrical), or null when the project
/// issues none ([issuedTypicalDetailsProvider]). The ONE builder the
/// submittal package and the standalone exports call: every bubble prints
/// the BARE sheet number and every pump refers to the bare `M-601`, while
/// the title block carries the project-prefixed number.
IssuedSldDrawing? issuedTypicalDetailsDrawing(
    WidgetRef ref, TypicalDetailSheet sheet) {
  final details = ref.read(issuedTypicalDetailsProvider(sheet));
  if (details.isEmpty) return null;
  final doc = ref.read(documentControlProvider);
  final heading =
      drawingSeriesTitle(sheet.series, language: doc.drawingLanguage);
  final electrical = sheet == TypicalDetailSheet.electrical;
  final chrome = issuedSldChrome(ref, sheet.series);
  final projectName = electricalSheetProjectName(ref);
  return IssuedSldDrawing(
    pages: buildTypicalDetailPages(
      details: details,
      options: doc.typicalDetailOptions,
      bareSheetNumber: sheetDrawingNumber(series: sheet.series),
      scheduleNumber:
          sheetDrawingNumber(series: DrawingSeries.equipmentSchedule),
      sheet: sheet,
      language: doc.drawingLanguage,
      // The cells beside the title block this drawing really carries.
      titleBlockHeightPt: typicalDetailTitleBlockHeightPt(chrome,
          // A blank name prints a one-line fallback: no taller block.
          projectName: projectName ?? '',
          title: heading,
          detailCount: details.length),
    ),
    title: electrical
        ? 'iSystem electrical typical details'
        : 'iSystem mechanical typical details',
    diagramTitle: heading,
    chrome: chrome,
    projectName: projectName,
    layers: electrical ? SldDxfLayers.electrical : SldDxfLayers.mechanical,
  );
}

/// Round P — the file suffix of [sheet]'s typical-detail drawing in the
/// submittal package (`<stem>-mechanical-typical.pdf` / `.dxf`).
String typicalDetailsFileSuffix(TypicalDetailSheet sheet) =>
    sheet == TypicalDetailSheet.electrical
        ? 'electrical-typical'
        : 'mechanical-typical';
