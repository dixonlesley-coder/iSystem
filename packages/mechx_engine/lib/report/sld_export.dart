/// Discipline-neutral entry points for rendering ANY prebuilt [SldSheet] to a
/// vector PDF or DXF — used by the MECHANICAL riser single-line
/// (`mechanical_sld_drawing.dart`). The actual renderers live in
/// `electrical_pdf_export.dart` / `electrical_dxf_export.dart` (they already
/// accept a prebuilt `sheet`); these thin wrappers just give the mechanical side
/// a name that isn't "electrical" and a mechanical default diagram title. Pure.
library;

import 'dart:typed_data';

import 'drawing_chrome.dart' show DrawingChrome;
import 'drawing_strings.dart';
import 'electrical_dxf_export.dart'
    show SldDxfLayers, electricalSldToDxf, sldSheetsToDxfSet;
import 'electrical_pdf_export.dart'
    show electricalSldSheetsToPdf, electricalSldToPdf;
import 'sld_sheet.dart';

// The DXF layer namespace a mechanical caller selects rides this neutral
// wrapper, so re-export it here (the app imports `sld_export` for the SLD
// exports).
export 'electrical_dxf_export.dart' show SldDxfLayers, sldSheetsToDxfSet;

/// Render a prebuilt [sheet] to a single-page vector PDF. [diagramTitle] is the
/// title-block heading (e.g. `SINGLE-LINE DIAGRAM` / `DIAGRAM SISTEM AIR BERSIH`).
/// [projectName] stamps the title-block PROJECT row — pass the live project name
/// so a mechanical riser sheet isn't titled `Untitled project` (N2); null ⇒ the
/// placeholder (byte-identical).
///
/// Round N-3 — a null [diagramTitle] / [projectName] prints the drawing
/// language's placeholder (the [chrome]'s; English without one: the old
/// `SINGLE-LINE DIAGRAM` / `Untitled project`, byte-identical).
Uint8List sldSheetToPdf({
  required SldSheet sheet,
  String title = 'iSystem single-line',
  String? diagramTitle,
  DrawingChrome? chrome,
  String? projectName,
}) =>
    electricalSldToPdf(
      sheet: sheet,
      title: title,
      diagramTitle: diagramTitle ?? _fallbackTitle(chrome),
      chrome: chrome,
      projectName: projectName,
    );

/// Render N prebuilt [sheets] as ONE multi-page vector PDF — a numbered
/// drawing SET (e.g. per-service riser sheets + a combined sheet). Page i
/// stamps a real `Sheet i of N` counter; [diagramTitles] (when given) supplies
/// the per-page title-block heading, else every page carries [diagramTitle].
/// The optional [chrome]'s other fields (drawing number, client, date, scale…)
/// stamp every page; its own sheet counter is superseded page-by-page.
/// [drawingNumbers] (drawing-review D1) gives page i its own number — a set
/// of distinct drawings such as the front matter (`G-001`..`G-003`).
Uint8List sldSheetsToPdf(
  List<SldSheet> sheets, {
  String title = 'iSystem single-line',
  String? diagramTitle,
  List<String>? diagramTitles,
  DrawingChrome? chrome,
  String? projectName,
  List<String>? drawingNumbers,
}) =>
    electricalSldSheetsToPdf(
      drawingNumbers: drawingNumbers,
      sheets: sheets,
      title: title,
      diagramTitle: diagramTitle ?? _fallbackTitle(chrome),
      diagramTitles: diagramTitles,
      chrome: chrome,
      projectName: projectName ??
          _fallbackStrings(chrome).note(DwgText.untitledProject),
    );

/// Render a prebuilt [sheet] to a model-space DXF (R12). The optional [chrome]
/// extends the frame title block (client / date / scale / drawn / checked /
/// approved rows); null ⇒ byte-identical. [projectName] stamps the title-block
/// PROJECT row — pass the live name so a mechanical riser DXF isn't titled
/// `Untitled project` (N2); null ⇒ the placeholder (byte-identical).
///
/// [layers] is the DXF layer NAMESPACE. This is the MECHANICAL-facing wrapper,
/// so it defaults to [SldDxfLayers.mechanical] — a plumbing riser's text /
/// frame / device graphics land on `M-TEXT` / `M-FRAME` / `M-DETAIL`, never on
/// the electrical `E-BREAKER` / `E-TEXT` / `E-FRAME` (N15). Pass
/// [SldDxfLayers.electrical] for an electrical sheet routed through this neutral
/// wrapper (e.g. a power one-line).
String sldSheetToDxf({
  required SldSheet sheet,
  String? diagramTitle,
  DrawingChrome? chrome,
  String? projectName,
  SldDxfLayers layers = SldDxfLayers.mechanical,
}) =>
    electricalSldToDxf(
      sheet: sheet,
      diagramTitle: diagramTitle ?? _fallbackTitle(chrome),
      chrome: chrome,
      projectName: projectName,
      layers: layers,
    );

/// Drawing-review D6 — the DXF of a PAGINATED sheet set ([sldSheetsToPdf]'s
/// pages), one model-space frame per page with its own `SHEET i of n`, so the
/// PDF and DXF of one drawing carry the same content. Mechanical layers by
/// default (the riser set).
String sldSheetsToDxf(
  List<SldSheet> sheets, {
  String? diagramTitle,
  DrawingChrome? chrome,
  String? projectName,
  SldDxfLayers layers = SldDxfLayers.mechanical,
}) =>
    sldSheetsToDxfSet(sheets,
        diagramTitle: diagramTitle ?? _fallbackTitle(chrome),
        chrome: chrome,
        projectName: projectName,
        layers: layers);

/// Round N-3 — the placeholders of a sheet with no title / project name:
/// the [chrome]'s drawing language, English without one.
DrawingStrings _fallbackStrings(DrawingChrome? chrome) =>
    DrawingStrings(chrome?.language ?? DrawingLanguage.english);

String _fallbackTitle(DrawingChrome? chrome) =>
    _fallbackStrings(chrome).header(DwgText.titleSingleLine);
