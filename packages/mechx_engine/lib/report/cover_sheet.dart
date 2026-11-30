/// Pure generator for the SUBMITTAL FRONT MATTER — the cover sheet, the
/// Daftar Gambar (drawing list / index) and the general-notes + MASTER-LEGEND
/// sheet that open an Indonesian PBG/permit submittal (WORKFLOW-GOLDENS-REVIEW
/// N21 + N24). Each is emitted as an [SldSheet] of the same neutral drawing
/// primitives the riser / electrical single-lines use, so the existing
/// `sldSheetsToPdf` (and DXF) path renders them with the shared title-block
/// chrome — the front matter becomes the first sheets of the issued DRAWING set,
/// not a separate document.
///
/// The MASTER LEGEND (N24) is the ONE shared symbol dictionary for the whole
/// set: service line conventions, the equipment/fitting glyphs the plans draw
/// (via [planComponentPrims]), the riser UP/DN markers, the flow chevron, the
/// fixture-terminal triangle (via [planFixturePrims]), and the cable-family
/// constructions — so a reviewer moving between sheets reads ONE symbol
/// language. A per-sheet plan legend is a SUBSET of this dictionary
/// ([planLegendSubset]).
///
/// PURE (Flutter-free): builds drawing-space primitives (y-DOWN, like the other
/// `SldSheet` builders); the renderers own colour/weight and the y-flip. The
/// engine never reads the clock — dates/numbers are caller-supplied strings.
library;

import 'dart:math' as math;

import '../network/network.dart';
import '../sizing/fire_zones.dart' show kFireBreakTankLabel;
import 'drawing_chrome.dart'
    show
        DrawingChrome,
        helveticaTextWidth,
        serviceDashPatternPdf;
import 'drawing_strings.dart';
import 'general_notes.dart';
import 'number_format.dart' show kAutoMark;
import 'plan_symbols.dart' show planComponentPrims, planFixturePrims;
import 'report_pdf.dart' show kReportTableMinCarryRows;
import 'riser_tags.dart' show riserServiceCode;
import 'sld_sheet.dart';
import 'symbol_library.dart';

// ── Public model: one drawing-list row ──────────────────────────────────────

/// A single row of the Daftar Gambar (drawing list): the sheet's drawing
/// [number], its [title], [revision] and issue [date]. Built directly or from a
/// sheet's [DrawingChrome] via [DrawingListEntry.fromChrome], so the index reads
/// from the SAME chrome objects the drawings stamp (N21).
class DrawingListEntry {
  final String number;
  final String title;
  final String revision;
  final String date;

  const DrawingListEntry({
    required this.number,
    required this.title,
    this.revision = '',
    this.date = '',
  });

  /// Read a list row off a sheet's [chrome]: DWG NO / TITLE / REV / DATE. When
  /// the chrome carries no [DrawingChrome.drawingTitle], [fallbackTitle] names
  /// the sheet (e.g. the discipline diagram title).
  factory DrawingListEntry.fromChrome(
    DrawingChrome chrome, {
    String fallbackTitle = '',
  }) {
    final title = (chrome.drawingTitle != null &&
            chrome.drawingTitle!.trim().isNotEmpty)
        ? chrome.drawingTitle!.trim()
        : fallbackTitle;
    return DrawingListEntry(
      number: chrome.drawingNumber?.trim() ?? '',
      title: title,
      revision: chrome.revisionNumber?.trim() ?? '',
      date: chrome.dateString?.trim() ?? '',
    );
  }
}

// ── Master legend model (the ONE shared symbol dictionary, N24) ─────────────

/// How a master-legend row draws its SYMBOL cell. Mirrors what the plan/riser
/// exporters actually put on paper, so the legend is honest by construction.
enum LegendGlyphKind {
  /// A short solid line sample (a piped/ducted run).
  line,

  /// A short dashed line sample (vent / return-air / fire conventions).
  lineDashed,

  /// An equipment/fitting glyph drawn by [planComponentPrims].
  component,

  /// The fixture-terminal drop triangle drawn by [planFixturePrims].
  fixtureTriangle,

  /// A riser marker with an UP sense (circle + upward tick).
  riserUp,

  /// A riser marker with a DN sense (circle + downward tick).
  riserDown,

  /// A flow-direction chevron.
  flowChevron,

  /// No glyph — a text-only row (cable families, abbreviations).
  none,

  /// Consultant-draft round I — a fixture / electrical device symbol drawn
  /// from the ONE symbol table ([MasterLegendEntry.symbol]).
  symbol,

  /// Consultant-draft round K — a structural grid line: a chain-dashed
  /// sample ending in its bubble.
  gridLine,

  /// Round M fix (2026-11-28) — the riser schematics' id bubble: a circle
  /// round a riser number.
  riserBubble,
}

/// One row of the master legend: the [kind] of symbol to draw, the (optional)
/// [component] it draws when [kind] is [LegendGlyphKind.component], the short
/// [code] and its [meaning].
class MasterLegendEntry {
  final LegendGlyphKind kind;
  final NodeComponent? component;
  final String code;
  final String meaning;

  /// The service a SERVICES row keys (drafting-8). Its swatch line is drawn on
  /// that service's riser-code layer, so the PDF strokes it in the service's
  /// plan colour and the DXF puts it on the service's AIA layer: the key reads
  /// the same as the coloured runs it explains. Null for non-service rows.
  final ServiceType? service;

  /// Consultant-draft round I — the table symbol a [LegendGlyphKind.symbol]
  /// row draws.
  final DrawingSymbol? symbol;
  const MasterLegendEntry({
    required this.kind,
    required this.code,
    required this.meaning,
    this.component,
    this.service,
    this.symbol,
  });
}

/// A titled group of [MasterLegendEntry] rows (SERVICES / EQUIPMENT / MARKERS /
/// CABLES).
class MasterLegendSection {
  final String title;
  final List<MasterLegendEntry> entries;
  const MasterLegendSection(this.title, this.entries);
}

/// The default general-notes block (drafting-office standard notes, ASCII,
/// EN + short Bahasa gloss). Not engineering values, so no `// VERIFY`.
/// Round N-5 — read from the drawing string table
/// ([kDrawingLegacyGeneralNotes]).
final List<String> kDefaultGeneralNotes = [
  for (final (_, en) in kDrawingLegacyGeneralNotes) en,
];

/// The title-block TITLE row per front-matter page (kept short for the small
/// title-block cell; the full bilingual heading is drawn large in each sheet's
/// own body).
final List<String> kFrontMatterDiagramTitles =
    frontMatterDiagramTitles(kDefaultDrawingLanguage);

/// Consultant-draft round G — the front-matter titles in [language] (the
/// ONE drawing string table; bilingual `SAMPUL / COVER SHEET`, ...).
///
/// Consultant-draft round J — four drawings: G-001 cover, G-002 Daftar
/// Gambar, G-003 the master LEGEND and G-004 the GENERAL NOTES (the notes
/// left G-003 for their own sheet).
List<String> frontMatterDiagramTitles(DrawingLanguage language) {
  final t = DrawingStrings(language);
  return [
    t.header(DwgText.titleCoverSheet),
    t.header(DwgText.titleDrawingList),
    t.header(DwgText.titleLegendSheet),
    t.header(DwgText.titleGeneralNotesSheet),
  ];
}

/// Consultant-draft round G — the Indonesian side of
/// [kDefaultGeneralNotes], line for line.
final List<String> kDefaultGeneralNotesId = [
  for (final (id, _) in kDrawingLegacyGeneralNotes) id,
];

/// The default general notes in [language] (notes: Indonesian when
/// bilingual).
List<String> defaultGeneralNotes(DrawingLanguage language) =>
    language == DrawingLanguage.english
        ? kDefaultGeneralNotes
        : kDefaultGeneralNotesId;

// ── Master legend builder ────────────────────────────────────────────────────

/// Build the master symbol dictionary for the set: a SERVICES section (one row
/// per [services] present, dashed sample where the service draws dashed), an
/// EQUIPMENT & FITTINGS section (one row per [components] present, drawn with
/// its real plan glyph), a MARKERS section (riser UP/DN, flow chevron, fixture
/// terminal — the symbols the plan draws but never keys), and — when
/// [cableFamilies] is non-empty — a CABLES section (each family's distinct
/// construction). Sections with no rows are omitted.
///
/// Backlog K-4 (2026-11-20) — [fireBreakTankComponents] are the drawn
/// symbol types of the fire zone BREAK tanks (`fireBreakTankIds`, the zone
/// chain's derived naming): they add ONE row 'BT Fire break tank' drawn with
/// that tank's glyph, right after the tank rows. [components] carries only
/// the genuine components ([masterLegendComponentsOf]), so 'RT Roof tank' is
/// keyed only when a genuine roof tank is drawn. Empty ⇒ byte-identical.
List<MasterLegendSection> buildMasterLegendSections({
  Iterable<ServiceType> services = const [],
  Iterable<NodeComponent> components = const [],
  Iterable<String> cableFamilies = const [],
  Iterable<NodeComponent> fireBreakTankComponents = const [],
  bool autoMark = false,
  DrawingLanguage language = kDefaultDrawingLanguage,
  Iterable<FixtureSymbol> fixtureSymbols = const [],
  Iterable<ElectricalSymbol> electricalSymbols = const [],
  bool gridLine = false,
  bool riserSchematic = false,
}) {
  final out = <MasterLegendSection>[];
  final t = DrawingStrings(language);

  // SERVICES — one row per service present, ordered by the enum.
  final svc = services.toSet();
  final svcRows = <MasterLegendEntry>[
    for (final s in ServiceType.values)
      if (svc.contains(s))
        MasterLegendEntry(
          kind: serviceDashPatternPdf(s) != null
              ? LegendGlyphKind.lineDashed
              : LegendGlyphKind.line,
          code: riserServiceCode(s),
          meaning: t.serviceName(s),
          service: s,
        ),
  ];
  if (svcRows.isNotEmpty) {
    out.add(MasterLegendSection(t.header(DwgText.legendServices), svcRows));
  }

  // EQUIPMENT & FITTINGS — one row per component present, ordered by the enum.
  final comp = components.toSet();
  final breakTanks = fireBreakTankComponents.toSet();
  // Backlog K-4 — the break-tank row follows the LAST tank type drawn for a
  // break tank (roof before ground in the enum), keyed once.
  final breakAfter = [
    for (final c in NodeComponent.values)
      if (breakTanks.contains(c)) c,
  ];
  final compRows = <MasterLegendEntry>[
    for (final c in NodeComponent.values) ...[
      if (comp.contains(c))
        MasterLegendEntry(
          kind: LegendGlyphKind.component,
          component: c,
          code: componentLegendCode(c),
          meaning: t.nameOf(kDrawingComponentNamesId[c]!, componentLegendName(c)),
        ),
      if (breakAfter.isNotEmpty && c == breakAfter.last)
        MasterLegendEntry(
          kind: LegendGlyphKind.component,
          component: breakAfter.first,
          code: kFireBreakTankLegendCode,
          meaning: t.componentName(breakAfter.first, en: kFireBreakTankLabel),
        ),
    ],
  ];
  if (compRows.isNotEmpty) {
    out.add(
        MasterLegendSection(t.header(DwgText.legendEquipment), compRows));
  }

  // Consultant-draft round I — FIXTURES: one row per fixture symbol the set
  // draws (the generic drop is the MARKERS 'FIX' row), table order.
  final fx = fixtureSymbols.toSet();
  final fixRows = <MasterLegendEntry>[
    for (final f in FixtureSymbol.values)
      if (fx.contains(f) && f != FixtureSymbol.generic)
        MasterLegendEntry(
          kind: LegendGlyphKind.symbol,
          symbol: fixtureSymbol(f),
          code: f.code,
          meaning: t.fixtureSymbolName(f.code),
        ),
  ];
  if (fixRows.isNotEmpty) {
    out.add(MasterLegendSection(t.header(DwgText.legendFixtures), fixRows));
  }

  // MARKERS — the plan symbols keyed nowhere on the plan today (N24).
  String marker(DwgText k) {
    final (id, en) = t.pair(k);
    return t.nameOf(id, en);
  }

  out.add(MasterLegendSection(t.header(DwgText.legendMarkers), [
    MasterLegendEntry(
        kind: LegendGlyphKind.riserUp,
        code: 'UP',
        meaning: marker(DwgText.markerRiserUp)),
    MasterLegendEntry(
        kind: LegendGlyphKind.riserDown,
        code: 'DN',
        meaning: marker(DwgText.markerRiserDown)),
    MasterLegendEntry(
        kind: LegendGlyphKind.flowChevron,
        code: '>',
        meaning: marker(DwgText.markerFlow)),
    MasterLegendEntry(
        kind: LegendGlyphKind.fixtureTriangle,
        code: 'FIX',
        meaning: marker(DwgText.markerFixture)),
  ]));
  // Fix round 6 (C5) — the set prints the app-sized capacity mark: define it.
  if (autoMark) {
    out.last = MasterLegendSection(out.last.title, [
      ...out.last.entries,
      // Round N-5 — the meaning from the table (`ID / EN` on bilingual,
      // like every G-003 row).
      MasterLegendEntry(
          kind: LegendGlyphKind.none,
          code: kAutoMark,
          meaning: t.nameOfKey(DwgText.autoMarkMeaning)),
    ]);
  }

  // Consultant-draft round K — the set prints a structural grid: key the
  // grid line (chain line + bubble) and state the setting-out rule once.
  if (gridLine) {
    out.last = MasterLegendSection(out.last.title, [
      ...out.last.entries,
      MasterLegendEntry(
          kind: LegendGlyphKind.gridLine,
          code: kGridLineLegendCode,
          meaning: marker(DwgText.gridLineLegend)),
      MasterLegendEntry(
          kind: LegendGlyphKind.none,
          code: kSettingOutLegendCode,
          meaning: marker(DwgText.settingOutLegend)),
    ]);
  }

  // Round M fix (2026-11-28) — the set issues riser schematics (M-201..):
  // key their own marks — the take-off dot, the level datum and the riser
  // id bubble — beside the plan markers (each sheet keys them too).
  if (riserSchematic) {
    out.last = MasterLegendSection(out.last.title, [
      ...out.last.entries,
      MasterLegendEntry(
          kind: LegendGlyphKind.symbol,
          symbol: schematicSymbol(SchematicSymbol.takeOff),
          code: kTakeOffLegendCode,
          meaning: marker(DwgText.legendTakeOff)),
      MasterLegendEntry(
          kind: LegendGlyphKind.symbol,
          symbol: schematicSymbol(SchematicSymbol.levelDatum),
          code: kLevelDatumLegendCode,
          meaning: marker(DwgText.legendLevelDatum)),
      MasterLegendEntry(
          kind: LegendGlyphKind.riserBubble,
          code: kRiserIdLegendCode,
          meaning: marker(DwgText.markerRiserId)),
    ]);
  }

  // Consultant-draft round I — ELECTRICAL DEVICES: one row per layout
  // symbol the set draws, table order.
  final ex = electricalSymbols.toSet();
  final elecRows = <MasterLegendEntry>[
    for (final e in ElectricalSymbol.values)
      if (ex.contains(e))
        MasterLegendEntry(
          kind: LegendGlyphKind.symbol,
          symbol: electricalSymbol(e),
          code: e.code,
          meaning: t.electricalSymbolName(e.code),
        ),
  ];
  if (elecRows.isNotEmpty) {
    out.add(
        MasterLegendSection(t.header(DwgText.legendElectrical), elecRows));
  }

  // CABLES — one row per family, each its own construction (N24).
  final fams = cableFamilies.toSet().toList()..sort();
  if (fams.isNotEmpty) {
    out.add(MasterLegendSection(t.header(DwgText.legendCables), [
      for (final f in fams)
        MasterLegendEntry(
            kind: LegendGlyphKind.none,
            code: f,
            // Round N-5 — the ONE cable-family table, `ID / EN` on
            // bilingual like every G-003 row.
            meaning: () {
              final (id, en) = drawingCableFamilyDescription(f);
              return t.nameOf(id, en);
            }()),
    ]));
  }
  return out;
}

/// The PLAN-legend SUBSET of the master dictionary (N24): the service line
/// conventions + the plan markers (riser UP/DN, flow chevron, fixture triangle)
/// + the equipment glyphs — i.e. every symbol a plan sheet actually draws,
/// which the per-sheet colour legend abbreviates. A proper subset of
/// [buildMasterLegendSections] (same rows, minus the electrical CABLES section).
List<MasterLegendEntry> planLegendSubset({
  Iterable<ServiceType> services = const [],
  Iterable<NodeComponent> components = const [],
  Iterable<NodeComponent> fireBreakTankComponents = const [],
}) =>
    [
      for (final s in buildMasterLegendSections(
          services: services,
          components: components,
          fireBreakTankComponents: fireBreakTankComponents))
        if (s.title != const DrawingStrings().header(DwgText.legendCables))
          ...s.entries,
    ];

/// Consultant-draft round K — the master legend's codes for the structural
/// grid line row and the setting-out dimension row (drafting codes).
const String kGridLineLegendCode = 'A / 1';
const String kSettingOutLegendCode = 'DIM';

/// Backlog K-4 — the master legend's drafting code for a fire zone break
/// tank (not an engineering value).
const String kFireBreakTankLegendCode = 'BT';

/// Backlog K-4 (2026-11-20) — the master legend's component inputs for
/// [net]: [components] every drawn component EXCEPT the fire zone break
/// tanks ([fireBreakTankIds], the zone chain's derived naming), and
/// [fireBreakTankComponents] the drawn symbol types of those break tanks.
/// The one split every caller of [buildSubmittalFrontMatter] reads.
({Set<NodeComponent> components, Set<NodeComponent> fireBreakTankComponents})
    masterLegendComponentsOf(Network net, Set<String> fireBreakTankIds) => (
          components: {
            for (final n in net.nodes)
              if (n.component != null && !fireBreakTankIds.contains(n.id))
                n.component!,
          },
          fireBreakTankComponents: {
            for (final n in net.nodes)
              if (n.component != null && fireBreakTankIds.contains(n.id))
                n.component!,
          },
        );

// ── Sheet builders ───────────────────────────────────────────────────────────

// Nominal drawing-space box the front-matter sheets are authored into (y-DOWN).
// Chosen close to the A3 drawing-area aspect so the renderer's fit keeps text at
// a legible size.
const double _sheetW = 1120;
const double _sheetH = 800;
const double _marginL = 40;

/// Approx. baseline-start X to CENTRE [text] at [cx] for a label of [size]
/// (the same 0.55 average-glyph-width heuristic the exporters use).
double _centeredX(String text, double size, double cx) =>
    cx - text.length * size * 0.55 / 2;

/// The submittal COVER SHEET: the project name, the document title, the
/// discipline, and a framed identity block (client / drawing no / rev / date /
/// drawing count / prepared-by), all as centred drawing primitives.
SldSheet buildCoverSheet({
  required String projectName,
  String? clientName,
  String? ownerName,
  String? consultantName,
  String? projectAddress,
  String? issueStatus,
  String? drawingNumber,
  String? revision,
  String? date,
  String? discipline,
  String? documentTitle,
  int? drawingCount,
  String? preparedBy,
  DrawingLanguage language = kDefaultDrawingLanguage,
}) {
  const cx = _sheetW / 2;
  final t = DrawingStrings(language);
  String lab(DwgText k) => t.header(k);
  final prims = <SldPrim>[];
  void label(double x, double y, String t, double size, {bool bold = false}) =>
      prims.add(SldLabel(x, y, t, size: size, bold: bold));
  void centre(double y, String t, double size, {bool bold = false}) =>
      label(_centeredX(t, size, cx), y, t, size, bold: bold);

  // Top rule + a small discipline tag.
  prims.add(const SldLine(_marginL, 60, _sheetW - _marginL, 60,
      weight: SldWeight.medium));
  centre(110, documentTitle ?? t.header(DwgText.coverDocumentTitle), 20,
      bold: true);
  // Round N-5 — the discipline line from the table (a note: Indonesian
  // when bilingual, the line it always printed).
  centre(150, discipline ?? t.note(DwgText.coverDiscipline), 13);

  // Project name — the hero line, boxed.
  const boxTop = 220.0, boxBot = 330.0, boxL = 120.0, boxR = _sheetW - 120;
  prims.add(const SldRect(boxL, boxTop, boxR - boxL, boxBot - boxTop,
      weight: SldWeight.medium));
  centre(275, projectName, 26, bold: true);
  centre(310, t.header(DwgText.coverProject), 11);

  // Identity register — label/value rows, ruled.
  bool has(String? v) => v != null && v.trim().isNotEmpty;
  // Consultant-draft round G — every register label from the drawing
  // string table ([lab]); the flag marks a round-A identity row (its value
  // may wrap).
  final rows = <(String, String, bool)>[
    // Consultant-draft round A — the project identity rows, each only when
    // set (a cover without them is unchanged).
    if (has(projectAddress))
      (lab(DwgText.coverAddress), projectAddress!.trim(), true),
    if (has(ownerName)) (lab(DwgText.coverOwner), ownerName!.trim(), true),
    if (clientName != null && clientName.trim().isNotEmpty)
      (lab(DwgText.coverClient), clientName.trim(), false),
    if (has(consultantName))
      (lab(DwgText.coverConsultant), consultantName!.trim(), true),
    if (drawingNumber != null && drawingNumber.trim().isNotEmpty)
      (lab(DwgText.coverDrawingNo), drawingNumber.trim(), false),
    if (revision != null && revision.trim().isNotEmpty)
      (lab(DwgText.coverRevision), revision.trim(), false),
    if (has(issueStatus))
      (lab(DwgText.coverIssueStatus), issueStatus!.trim(), true),
    if (date != null && date.trim().isNotEmpty)
      (lab(DwgText.coverDate), date.trim(), false),
    // Round 17 (drafting-visual-3-8) — the figure is the number of DRAWINGS
    // in the Daftar Gambar (a paginated board-schedule set is one drawing of
    // several pages, and the three front-matter sheets are not drawings), so
    // the row says so; 'JUMLAH LEMBAR / SHEETS' told a document controller a
    // sheet count the issued PDFs did not match.
    if (drawingCount != null)
      (lab(DwgText.coverDrawingCount), drawingCount.toString(), false),
    if (preparedBy != null && preparedBy.trim().isNotEmpty)
      (lab(DwgText.coverPreparedBy), preparedBy.trim(), false),
  ];
  const regL = 260.0, regR = _sheetW - 260, regTop = 400.0;
  const labelColW = 300.0;
  // A round-A identity value (an address can be long) shrinks to its cell,
  // and below kCoverValueMinSize it WRAPS (consultant-draft round F: the
  // address ran through the register's right rule at the 8-unit floor), its
  // row growing one line pitch per extra line; the legacy rows print at 13
  // on one line as before.
  const valueW = regR - (regL + labelColW) - 10;
  double bw(String t, double size) => helveticaTextWidth(t, size) * 1.08;
  final valueLines = <({double size, List<String> lines})>[];
  for (final (_, v, identity) in rows) {
    if (!identity || bw(v, 13) <= valueW) {
      valueLines.add((size: 13.0, lines: [v]));
      continue;
    }
    final shrunk = 13 * valueW / bw(v, 13);
    if (shrunk >= kCoverValueMinSize) {
      valueLines.add((size: shrunk, lines: [v]));
      continue;
    }
    valueLines.add((
      size: kCoverValueMinSize,
      lines: _wrapWords(v, (t) => bw(t, kCoverValueMinSize) <= valueW),
    ));
  }
  // The register keeps its 40-unit pitch while it fits above the footer
  // (every pre-round-A cover); a longer register (the identity rows) tightens
  // the pitch so its last row still ends above the footer tagline.
  const regBottomLimit = _sheetH - 70;
  final extraUnits = valueLines.fold<double>(
      0, (a, l) => a + (l.lines.length - 1) * l.size * 1.2);
  final rowH = rows.length * 40.0 + extraUnits <= regBottomLimit - regTop
      ? 40.0
      : (regBottomLimit - regTop - extraUnits) / rows.length;
  var yTop = regTop;
  for (var i = 0; i < rows.length; i++) {
    final (k, _, _) = rows[i];
    final vl = valueLines[i];
    final h = rowH + (vl.lines.length - 1) * vl.size * 1.2;
    final yMid = yTop + rowH * 0.62;
    // Row separators.
    prims.add(SldLine(regL, yTop, regR, yTop));
    label(regL + 10, yMid, k, 11);
    for (var j = 0; j < vl.lines.length; j++) {
      label(regL + labelColW, yMid + j * vl.size * 1.2, vl.lines[j], vl.size,
          bold: true);
    }
    yTop += h;
  }
  if (rows.isNotEmpty) {
    final yBot = yTop;
    prims
      ..add(SldLine(regL, yBot, regR, yBot))
      ..add(SldLine(regL, regTop, regL, yBot))
      ..add(SldLine(regR, regTop, regR, yBot))
      ..add(
          SldLine(regL + labelColW - 12, regTop, regL + labelColW - 12, yBot));
  }

  // Footer tagline.
  centre(_sheetH - 30, t.nameOf(t.pair(DwgText.coverGeneratedBy).$1,
      t.pair(DwgText.coverGeneratedBy).$2), 10);

  return SldSheet(
    prims: prims,
    minX: 0,
    minY: 0,
    maxX: _sheetW,
    maxY: _sheetH,
    legend: const [],
    supplyNote: '',
  );
}

/// The smallest size (sheet units) a cover identity value shrinks to before
/// it wraps onto further lines (consultant-draft round F).
const double kCoverValueMinSize = 11;

/// Greedy word wrap: each line the longest run of words [fits] accepts (a
/// single word too long for the cell stands alone on its line).
List<String> _wrapWords(String text, bool Function(String) fits) {
  final words =
      text.trim().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
  final lines = <String>[];
  var cur = '';
  for (final w in words) {
    final cand = cur.isEmpty ? w : '$cur $w';
    if (cur.isNotEmpty && !fits(cand)) {
      lines.add(cur);
      cur = w;
    } else {
      cur = cand;
    }
  }
  if (cur.isNotEmpty) lines.add(cur);
  return lines.isEmpty ? [''] : lines;
}


/// The DAFTAR GAMBAR (drawing list / index): a ruled table — No. / DWG NO /
/// TITLE / REV / DATE — one row per [drawings] entry. Empty list ⇒ a titled
/// sheet with the header row only (honest: nothing to enumerate).
SldSheet buildDrawingListSheet(
  List<DrawingListEntry> drawings, {
  String projectName = '',
  int firstNo = 1,
  bool continued = false,
  DrawingLanguage language = kDefaultDrawingLanguage,
  double? minMaxY,
}) {
  final prims = <SldPrim>[];
  final t = DrawingStrings(language);
  void label(double x, double y, String t, double size, {bool bold = false}) =>
      prims.add(SldLabel(x, y, t, size: size, bold: bold));

  final heading = continued
      ? '${t.header(DwgText.titleDrawingList)} '
          '(${t.header(DwgText.listContinued)})'
      : t.header(DwgText.titleDrawingList);
  label(_centeredX(heading, 20, _sheetW / 2), 70, heading, 20, bold: true);
  if (projectName.trim().isNotEmpty) {
    label(_centeredX(projectName, 12, _sheetW / 2), 100, projectName, 12);
  }

  // Column X starts (drawing space): No. | DWG NO | TITLE | REV | DATE.
  const cNo = _marginL + 10.0;
  const cNum = _marginL + 70.0;
  // Consultant-draft round M — 16 units wider DWG NO column than before:
  // its bilingual header grows to 7 pt on a full page under a tall
  // identity title block (it stopped at 6.54 pt at the TITLE rule).
  const cTitle = _marginL + 246.0;
  const cRev = _sheetW - 260.0;
  const cDate = _sheetW - 190.0;
  const tableL = _marginL, tableR = _sheetW - _marginL;
  const headTop = 140.0, rowH = 34.0;

  void rowRule(double y) => prims.add(SldLine(tableL, y, tableR, y));

  // Header.
  rowRule(headTop);
  const headMid = headTop + rowH * 0.62;
  label(cNo, headMid, 'NO.', 11, bold: true);
  label(cNum, headMid, t.header(DwgText.listNumber), 11, bold: true);
  label(cTitle, headMid, t.header(DwgText.listTitle), 11, bold: true);
  label(cRev, headMid, 'REV', 11, bold: true);
  label(cDate, headMid, t.header(DwgText.listDate), 11, bold: true);
  rowRule(headTop + rowH);

  // Consultant-draft round M — a title wider than its column (the soil /
  // waste / vent schematic's bilingual title) wraps onto a second row
  // height instead of running into REV (it printed below 7 pt); a title
  // that fits prints as before, one row high.
  var yTop = headTop + rowH;
  for (var i = 0; i < drawings.length; i++) {
    final d = drawings[i];
    final tLines = drawingListTitleLines(d);
    final yMid = yTop + rowH * 0.62;
    label(cNo, yMid, (firstNo + i).toString(), 11);
    label(cNum, yMid, d.number.isEmpty ? '-' : d.number, 11, bold: true);
    for (var k = 0; k < tLines.length; k++) {
      label(cTitle, yMid + k * rowH / 2, tLines[k], 11);
    }
    label(cRev, yMid, d.revision.isEmpty ? '-' : d.revision, 11);
    label(cDate, yMid, d.date.isEmpty ? '-' : d.date, 11);
    // Round P fix — a row is as tall as its title's lines, in half-row
    // steps (a two-line title takes 1.5 rows, not 2).
    yTop += rowH / 2 * drawingListRowHalves(d);
    rowRule(yTop);
  }

  // Vertical column rules spanning the whole table.
  final bottom = yTop;
  for (final x in const [tableL, cNum - 12, cTitle - 12, cRev - 12,
    cDate - 12, tableR]) {
    prims.add(SldLine(x, headTop, x, bottom));
  }

  return SldSheet(
    prims: prims,
    minX: 0,
    minY: 0,
    maxX: _sheetW,
    maxY: (bottom + 60)
        .clamp(math.max(_sheetH, minMaxY ?? 0), double.infinity)
        .toDouble(),
    legend: const [],
    supplyNote: '',
  );
}

/// Consultant-draft round M — the size (sheet units) a Daftar Gambar title
/// is measured at before it wraps: the 11-unit text grown by the plot fit to
/// the 7 pt floor on a full ([kDrawingListRowsPerPage]-row) register page
/// (A3 scale ~0.44: 7 / 0.44 = 16).
const double kDrawingListGrowSize = 16;

/// The TITLE column's text width (its rule to REV's rule, less padding).
/// Round M fix (2026-11-28) — 12 units of padding before REV's rule, the
/// same as after TITLE's own rule (6 let the fire schematic's title run to
/// the REV border without wrapping).
const double _kDrawingListTitleColW =
    (_sheetW - 260.0 - 12) - 12 - (_marginL + 246.0);

/// Drawing-review D1 (2026-11-13) — the most Daftar Gambar rows one A3 page
/// carries while its 11-unit text still plots at >= 7 pt (a 60+ drawing tower
/// register printed at 6.8 pt on one page); longer registers continue on
/// further pages of the same drawing (G-002).
const int kDrawingListRowsPerPage = 24;

/// The number of Daftar Gambar pages [rows] entries need (>= 1).
int drawingListPageCount(int rows) =>
    rows <= 0 ? 1 : (rows + kDrawingListRowsPerPage - 1) ~/ kDrawingListRowsPerPage;

/// Consultant-draft round M — the printed lines of [d]'s TITLE cell: one,
/// or the title word-wrapped to the column at [kDrawingListGrowSize] (the
/// size the plot fit grows the row to), so a grown title never runs into
/// REV. Pure.
List<String> drawingListTitleLines(DrawingListEntry d) {
  const titleW = _kDrawingListTitleColW;
  final title = d.title.isEmpty ? '-' : d.title;
  bool fits(String c) => helveticaTextWidth(c, kDrawingListGrowSize) <= titleW;
  if (fits(title)) return [title];
  // Prefer the bilingual ' / ' break when both halves fit.
  final slash = title.indexOf(' / ');
  if (slash > 0) {
    final a = title.substring(0, slash + 2), b = title.substring(slash + 3);
    if (fits(a) && fits(b)) return [a, b];
  }
  return _wrapWords(title, fits);
}

/// The row heights (in rows of 34) [d] takes on the register: its title
/// lines at a half-row pitch (17), the first on the row's own baseline (21),
/// with a descender's clearance under the last.
int drawingListRowUnits(DrawingListEntry d) =>
    ((21 + 17 * (drawingListTitleLines(d).length - 1) + 6) / 34).ceil();

/// Round P fix (2026-11-28) — [drawings] in register order: grouped by the
/// discipline letter of their number (`…G-nnn`, then `M`, then `E`, then
/// anything else), each group keeping its given (issue) order. Pure.
List<DrawingListEntry> registerByDiscipline(List<DrawingListEntry> drawings) {
  int group(DrawingListEntry d) =>
      switch (RegExp(r'([A-Z])-\d+$').firstMatch(d.number)?.group(1)) {
        'G' => 0,
        'M' => 1,
        'E' => 2,
        _ => 3,
      };
  return [
    for (var g = 0; g < 4; g++)
      for (final d in drawings)
        if (group(d) == g) d,
  ];
}

/// Round P fix (2026-11-28) — the HALF-row heights (17 units) [d] takes:
/// the same 21 + 17 (n - 1) + 6 rounded up to half rows, so a one-line
/// title is one row (2 halves) and a two-line title 1.5 rows (3 halves:
/// 44 / 17 = 2.6), never two rows with a blank third line.
int drawingListRowHalves(DrawingListEntry d) =>
    ((21 + 17 * (drawingListTitleLines(d).length - 1) + 6) / 17).ceil();

/// Round P fix — the fewest drawings a continuation page of the register
/// carries (taken from the end of the page before): a page of three rows
/// printed as a near-empty sheet.
const int kDrawingListMinCarryRows = 5;

/// The number of Daftar Gambar pages [drawings] take ([drawingListPages]).
int drawingListPageCountOf(List<DrawingListEntry> drawings) =>
    drawingListPages(drawings).length;

/// The register split into pages of at most [kDrawingListRowsPerPage] row
/// heights (a wrapped title counts its own).
List<List<DrawingListEntry>> drawingListPages(List<DrawingListEntry> drawings) {
  final pages = <List<DrawingListEntry>>[[]];
  var used = 0;
  for (final d in drawings) {
    final u = drawingListRowHalves(d);
    if (used + u > 2 * kDrawingListRowsPerPage && pages.last.isNotEmpty) {
      pages.add([]);
      used = 0;
    }
    pages.last.add(d);
    used += u;
  }
  // Round N fix (2026-11-28) — the carry rule of every report table
  // ([kReportTableMinCarryRows]): a continuation page carries at least that
  // many drawings, taken from the end of the page before (which keeps at
  // least as many), never a page holding one or two rows.
  if (pages.length > 1) {
    final last = pages.last, prev = pages[pages.length - 2];
    while (last.length < kDrawingListMinCarryRows &&
        prev.length > kDrawingListMinCarryRows) {
      last.insert(0, prev.removeLast());
    }
  }
  return pages;
}

/// The Daftar Gambar as pages of at most [kDrawingListRowsPerPage] rows, the
/// running No. continuing across pages, later pages headed `(LANJUTAN)`.
List<SldSheet> buildDrawingListSheets(
  List<DrawingListEntry> drawings, {
  String projectName = '',
  DrawingLanguage language = kDefaultDrawingLanguage,
}) =>
    () {
      final pages = drawingListPages(drawings);
      List<SldSheet> build(double? minMaxY) {
        var first = 1;
        return [
          for (var p = 0; p < pages.length; p++)
            buildDrawingListSheet(
              pages[p],
              projectName: projectName,
              firstNo: (first += p == 0 ? 0 : pages[p - 1].length),
              continued: p > 0,
              language: language,
              minMaxY: minMaxY,
            ),
        ];
      }

      // Round P fix — every page of a several-page register is drawn on
      // the same sheet height (its fullest page's), so the plot fit prints
      // one text size across the register (a short continuation page
      // printed larger).
      final sheets = build(null);
      if (sheets.length < 2) return sheets;
      return build(sheets.map((s) => s.maxY).reduce(math.max));
    }();

/// The GENERAL NOTES + MASTER LEGEND sheet (N21 + N24): numbered general notes
/// in the left column and the master symbol dictionary (drawn with the REAL
/// plan glyphs) in the right column. [services] / [components] / [cableFamilies]
/// scope the legend to what the set actually uses.
SldSheet buildGeneralNotesSheet({
  Iterable<ServiceType> services = const [],
  Iterable<NodeComponent> components = const [],
  Iterable<String> cableFamilies = const [],
  Iterable<NodeComponent> fireBreakTankComponents = const [],
  bool autoMark = false,
  List<String>? notes,
  DrawingLanguage language = kDefaultDrawingLanguage,
  Iterable<FixtureSymbol> fixtureSymbols = const [],
  Iterable<ElectricalSymbol> electricalSymbols = const [],
  bool legendOnly = false,
  bool gridLine = false,
  bool riserSchematic = false,
}) {
  final prims = <SldPrim>[];
  void label(double x, double y, String t, double size, {bool bold = false}) =>
      prims.add(SldLabel(x, y, t, size: size, bold: bold));
  final strings = DrawingStrings(language);
  final noteLines =
      legendOnly ? const <String>[] : (notes ?? defaultGeneralNotes(language));
  // Consultant-draft round J — [legendOnly]: the G-003 LEGEND sheet (the
  // notes print on G-004); the legend starts in the left column.
  final heading = strings.header(
      legendOnly ? DwgText.titleLegendSheet : DwgText.titleGeneralNotes);
  label(_centeredX(heading, 18, _sheetW / 2), 60, heading, 18, bold: true);

  // ── Left column: general notes ────────────────────────────────────────────
  const notesL = _marginL + 6.0;
  if (!legendOnly) {
    label(notesL, 108, strings.header(DwgText.generalNotesHeading), 13,
        bold: true);
  }
  var ny = legendOnly ? 78.0 : 138.0;
  for (var i = 0; i < noteLines.length; i++) {
    label(notesL, ny, '${i + 1}.  ${noteLines[i]}', 10);
    ny += 26;
  }
  final leftBottom = ny;

  // ── Right column: the master legend, drawn with real glyphs ───────────────
  const legendL = _sheetW / 2 + 20; // section/heading + glyph column left
  if (!legendOnly) {
    label(legendL, 108, strings.header(DwgText.legendHeading), 13,
        bold: true);
  }
  var ry = legendOnly ? 110.0 : 140.0;
  final sections = buildMasterLegendSections(
    services: services,
    components: components,
    cableFamilies: cableFamilies,
    fireBreakTankComponents: fireBreakTankComponents,
    autoMark: autoMark,
    language: language,
    fixtureSymbols: fixtureSymbols,
    electricalSymbols: electricalSymbols,
    gridLine: gridLine,
    riserSchematic: riserSchematic,
  );
  // Consultant-draft round I — the legend flows: the right column down to
  // [kMasterLegendColumnBottom], then on in the left column under the notes
  // (a section never leaves its heading alone at a column foot). A legend
  // that fits the right column lays out exactly as before.
  // A legend-only sheet runs the other way: the left column first, then
  // on in the right one.
  var colL = legendOnly ? notesL : legendL;
  var movedLeft = false;
  var leftBottomUsed = 0.0;
  void ensureRoom(double need) {
    if (movedLeft || ry + need <= kMasterLegendColumnBottom) return;
    movedLeft = true;
    colL = legendOnly ? legendL : notesL;
    ry = legendOnly ? 110.0 : ny + 30;
  }

  for (final section in sections) {
    // A section starts with its heading and at least
    // [kReportTableMinCarryRows] rows (all of a shorter one) in one column.
    final n = section.entries.length;
    ensureRoom(22.0 + 22 * (n < kReportTableMinCarryRows ? n : kReportTableMinCarryRows));
    label(colL, ry, section.title, 11, bold: true);
    ry += 22;
    for (var k = 0; k < n; k++) {
      final e = section.entries[k];
      // A split carries at least the carry rows over (the tail stays
      // together) and re-heads the section `(LANJUTAN)`.
      final rest = n - k;
      final wasLeft = movedLeft;
      ensureRoom(22.0 * (rest <= kReportTableMinCarryRows ? rest : 1));
      if (movedLeft && !wasLeft) {
        label(colL, ry,
            '${section.title} (${strings.header(DwgText.listContinued)})', 11,
            bold: true);
        ry += 22;
      }
      _addLegendGlyph(prims, e, cx: colL + 22, cy: ry - 3);
      label(colL + 52, ry, e.code, 10, bold: true);
      label(colL + 128, ry, e.meaning, 10);
      ry += 22;
    }
    ry += 8; // gap between sections
    if (movedLeft) leftBottomUsed = ry;
  }
  final rightBottom = movedLeft ? kMasterLegendColumnBottom : ry;

  final leftEnd = leftBottomUsed > leftBottom ? leftBottomUsed : leftBottom;
  final bottom = leftEnd > rightBottom ? leftEnd : rightBottom;
  return SldSheet(
    prims: prims,
    minX: 0,
    minY: 0,
    maxX: _sheetW,
    maxY: (bottom + 40).clamp(_sheetH, double.infinity).toDouble(),
    legend: const [],
    supplyNote: '',
  );
}

/// Consultant-draft round I — the lowest row of the G-003 right-hand legend
/// column (drawing units) before the legend continues in the left column.
const double kMasterLegendColumnBottom = 760;

/// The full submittal FRONT MATTER as an ordered sheet list —
/// [cover, drawing list, general notes + master legend] — ready for
/// `sldSheetsToPdf` (titles from [kFrontMatterDiagramTitles]).
List<SldSheet> buildSubmittalFrontMatter({
  required String projectName,
  required List<DrawingListEntry> drawings,
  String? clientName,
  String? ownerName,
  String? consultantName,
  String? projectAddress,
  String? issueStatus,
  String? coverDrawingNumber,
  String? revision,
  String? date,
  String? preparedBy,
  Iterable<ServiceType> services = const [],
  Iterable<NodeComponent> components = const [],
  Iterable<String> cableFamilies = const [],
  Iterable<NodeComponent> fireBreakTankComponents = const [],
  bool autoMark = false,
  List<String>? notes,
  DrawingLanguage language = kDefaultDrawingLanguage,
  Iterable<FixtureSymbol> fixtureSymbols = const [],
  Iterable<ElectricalSymbol> electricalSymbols = const [],
  List<(GeneralNoteGroup, List<String>)>? generalNoteGroups,
  bool gridLine = false,
  bool riserSchematic = false,
}) =>
    [
      buildCoverSheet(
        projectName: projectName,
        clientName: clientName,
        ownerName: ownerName,
        consultantName: consultantName,
        projectAddress: projectAddress,
        issueStatus: issueStatus,
        drawingNumber: coverDrawingNumber,
        revision: revision,
        date: date,
        preparedBy: preparedBy,
        drawingCount: drawings.isEmpty ? null : drawings.length,
        language: language,
      ),
      ...buildDrawingListSheets(drawings,
          projectName: projectName, language: language),
      buildGeneralNotesSheet(
        services: services,
        components: components,
        cableFamilies: cableFamilies,
        fireBreakTankComponents: fireBreakTankComponents,
        autoMark: autoMark,
        notes: notes,
        language: language,
        fixtureSymbols: fixtureSymbols,
        electricalSymbols: electricalSymbols,
        legendOnly: generalNoteGroups != null,
        gridLine: gridLine,
        riserSchematic: riserSchematic,
      ),
      // Consultant-draft round J — the G-004 GENERAL NOTES pages.
      if (generalNoteGroups != null)
        ...buildGeneralNotesPages(
            groups: generalNoteGroups, language: language),
    ];

// ── Glyph rendering for a legend row ─────────────────────────────────────────

/// Draw the SYMBOL cell for legend entry [e], centred on ([cx], [cy]) in the
/// sheet's y-DOWN drawing space, mirroring what the plan/riser exporters draw.
void _addLegendGlyph(
  List<SldPrim> prims,
  MasterLegendEntry e, {
  required double cx,
  required double cy,
}) {
  // drafting-8: a service swatch rides its riser-code layer, which both
  // renderers colour as that service (PDF stroke colour, DXF service layer).
  final swatchLayer = e.service == null ? null : riserServiceCode(e.service!);
  switch (e.kind) {
    case LegendGlyphKind.line:
      prims.add(SldLine(cx - 16, cy, cx + 16, cy,
          weight: SldWeight.thick, layer: swatchLayer));
    case LegendGlyphKind.lineDashed:
      // Fix round 6 (C9) — the plans' own pattern: dash-dot for the fire
      // services (`serviceDashPatternPdf` [10 3 2 3]), dashed otherwise.
      final dot = (serviceDashPatternPdf(e.service ?? ServiceType.vent)
                  ?.length ??
              0) >
          2;
      prims.add(SldLine(cx - 16, cy, cx + 16, cy,
          weight: SldWeight.thick,
          layer: swatchLayer,
          dashed: !dot,
          dashDot: dot));
    case LegendGlyphKind.component:
      if (e.component != null) {
        prims.addAll(planComponentPrims(e.component!, cx: cx, cy: cy, size: 15));
      }
    case LegendGlyphKind.fixtureTriangle:
      prims.addAll(planFixturePrims(cx: cx, cy: cy, size: 14));
    case LegendGlyphKind.symbol:
      if (e.symbol != null) {
        prims.addAll(symbolSldPrims(e.symbol!, cx: cx, cy: cy, size: 15));
      }
    case LegendGlyphKind.riserUp:
    case LegendGlyphKind.riserDown:
      // Round 29 (drawings-3-8) — EXACTLY the plan's riser-end mark: the
      // service circle, the junction dot at its centre, and the 'UP' / 'DN'
      // sense text beside it (plan PDF / DXF `ann.upDown`). The legend used
      // to key an arrow-shaft glyph that no plan draws.
      final sense = e.kind == LegendGlyphKind.riserUp ? 'UP' : 'DN';
      prims
        ..add(SldCircle(cx - 8, cy, 5))
        ..add(SldCircle(cx - 8, cy, 1))
        ..add(SldLabel(cx - 1, cy + 3, sense, size: 7));
    case LegendGlyphKind.flowChevron:
      // A short shaft + an open chevron pointing right (flow direction).
      prims
        ..add(SldLine(cx - 14, cy, cx + 10, cy, weight: SldWeight.medium))
        ..add(SldLine(cx + 10, cy, cx + 3, cy - 5))
        ..add(SldLine(cx + 10, cy, cx + 3, cy + 5));
    case LegendGlyphKind.gridLine:
      // Round K — the plans' own grid: a chain line into its bubble.
      prims
        ..add(SldLine(cx - 16, cy, cx + 6, cy,
            dashDot: true, annotation: true))
        ..add(SldCircle(cx + 11, cy, 5));
    case LegendGlyphKind.riserBubble:
      // Round M fix — the schematics' bubble: a circle round the number.
      // The letter grows about the circle's centre in the plot fit (to the
      // 7 pt floor, ~16 units: one letter, 'R', stays inside r 9; the full
      // id is the row's code).
      final w = helveticaTextWidth('R', 6);
      prims
        ..add(SldCircle(cx, cy, 9, annotation: true))
        ..add(SldLabel(cx - w / 2, cy + 0.36 * 6, 'R',
            size: 6, bold: true, growCentred: true));
    case LegendGlyphKind.none:
      break;
  }
}

/// Round M fix (2026-11-28) — the G-003 codes of the riser schematics'
/// marks ([buildMasterLegendSections] `riserSchematic`).
const String kTakeOffLegendCode = 'TO';
const String kLevelDatumLegendCode = 'FFL';
const String kRiserIdLegendCode = 'CW-R1';

// ── Drawing-office component abbreviations + names (not engineering values) ──

/// Short legend CODE for a component — the drafting abbreviation a KETERANGAN
/// keys. Exhaustive so a new [NodeComponent] forces a code.
String componentLegendCode(NodeComponent c) => switch (c) {
      NodeComponent.pump => 'P',
      NodeComponent.roofTank => 'RT',
      NodeComponent.groundTank => 'GT',
      NodeComponent.boosterSet => 'BP',
      NodeComponent.gateValve => 'GV',
      NodeComponent.checkValve => 'CV',
      NodeComponent.prv => 'PRV',
      NodeComponent.balancingValve => 'BV',
      NodeComponent.roofDrain => 'RD',
      NodeComponent.floorDrain => 'FD',
      NodeComponent.cleanout => 'CO',
      NodeComponent.riser => 'R',
      NodeComponent.waterMeter => 'WM',
      NodeComponent.strainer => 'STR',
      NodeComponent.expansionTank => 'ET',
      NodeComponent.airVent => 'AAV',
      NodeComponent.waterOutlet => 'WO',
      NodeComponent.sprinklerHead => 'SPR',
      NodeComponent.fireExtinguisher => 'APAR',
      NodeComponent.hydrantBox => 'HB',
      NodeComponent.hoseReel => 'HR',
      NodeComponent.fireDeptConnection => 'FDC',
      NodeComponent.pillarHydrant => 'PH',
      NodeComponent.supplyDiffuser => 'SD',
      NodeComponent.returnGrille => 'RG',
      NodeComponent.exhaustGrille => 'EG',
      NodeComponent.linearDiffuser => 'LD',
      NodeComponent.volumeDamper => 'VCD',
      NodeComponent.fireDamper => 'FDMP',
      NodeComponent.motorizedDamper => 'MD',
      NodeComponent.vavBox => 'VAV',
      NodeComponent.ahu => 'AHU',
      NodeComponent.fcu => 'FCU',
      NodeComponent.supplyFan => 'SF',
      NodeComponent.exhaustFan => 'EF',
      NodeComponent.acCassette => 'AC-C',
      NodeComponent.acSplitWall => 'AC-W',
      NodeComponent.acDucted => 'AC-D',
      NodeComponent.waterHeater => 'WH',
    };

/// The human name for a component's legend row (EN, ASCII). Exhaustive.
/// Round N-5 — read from the drawing string table
/// ([kDrawingComponentLegendNamesEn]).
String componentLegendName(NodeComponent c) =>
    kDrawingComponentLegendNamesEn[c]!;

/// Consultant-draft round I — the G-003 legend CODE of the symbol a plan
/// draws at node [n] (its component's [componentLegendCode], else its
/// fixture symbol's plan code). A zone break tank draws its tank's symbol;
/// G-003 keys it 'BT' ([kFireBreakTankLegendCode]).
String planSymbolLegendCode(NetNode n) => n.component != null
    ? componentLegendCode(n.component!)
    : fixtureSymbolOf(n.fixture).code;

/// Consultant-draft round I — every fixture symbol the plans of [net] draw
/// (a fixture-role node with no component, by its fixture type): the G-003
/// master legend's FIXTURES rows.
Set<FixtureSymbol> masterLegendFixtureSymbolsOf(Network net) => {
      for (final n in net.nodes)
        if (n.component == null && n.role == NodeRole.fixture)
          fixtureSymbolOf(n.fixture),
    };
