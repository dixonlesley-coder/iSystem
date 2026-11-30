/// Issuable-drawing CHROME — the shared, pure helpers that turn a bare vector
/// drawing into an *issuable document*: a service-colour LEGEND, a graphic
/// SCALE BAR, a NORTH arrow, a sheet "X of Y" counter, and a revision /
/// drawing-number title block. Used by the four export engines
/// (`pdf_export`, `plan_pdf_export`, `dxf_export`, `electrical_pdf_export`).
/// Also home of the A1 floor-plan UNDERLAY model + renderers (the substrate
/// the engineer drew on, printed beneath the exported network).
///
/// PURE: emits PDF content-stream fragments (y-up page space, points) and DXF
/// entity fragments (y-up, world units) as strings; never reads the clock, no
/// Flutter imports. All chrome is OPT-IN — an export that passes no
/// [DrawingChrome] is byte-identical to before this module existed.
library;

import 'dart:convert';
import 'dart:io' show zlib;
import 'dart:math' as math;
import 'dart:typed_data';

import '../geometry/dxf_drawing.dart';
import '../network/network.dart';
import 'drawing_strings.dart';
import 'lettering.dart';
import 'line_weights.dart';
import 'riser_tags.dart' show RiserSystem, riserServiceCode;
import 'sld_sheet.dart';
import 'symbol_library.dart';

export 'drawing_strings.dart';
export 'lettering.dart';

/// Consultant-draft round A (2026-11-28) — one row of a drawing's REVISION
/// table: the revision tag ([rev], `''` for a legacy row recorded without one
/// — a blank REV cell), its date and description, all pre-formatted by the
/// caller (the engine never reads the clock).
class ChromeRevision {
  final String rev;
  final String date;
  final String description;
  const ChromeRevision(
      {this.rev = '', required this.date, required this.description});
}

/// Round N fix (2026-11-28) — the ONE fallback rule for an export with no
/// [DrawingChrome] (a legacy, non-issued export). Its FRAME text — the
/// title / project placeholders and the loose `Sheet n of m` line — prints
/// in English, the bytes those exports always printed; its drawing STAMPS
/// (overlap / legibility) print in [kDefaultDrawingLanguage], the stamp
/// text they always printed. With a chrome both follow its language.
DrawingStrings chromeFrameStrings(DrawingChrome? chrome) =>
    DrawingStrings(chrome?.language ?? DrawingLanguage.english);

/// See [chromeFrameStrings]: the language a sheet's overlap / legibility
/// stamp prints in.
DrawingLanguage chromeStampLanguage(DrawingChrome? chrome) =>
    chrome?.language ?? kDefaultDrawingLanguage;

/// The issuable-document parameters a caller stamps onto an exported drawing.
/// All fields are optional; the renderers draw only the parts that are present,
/// so a partially-filled block (e.g. drawing number but no revision) is fine.
class DrawingChrome {
  /// The drawing number stamped in the title area (e.g. `M-101`).
  final String? drawingNumber;

  /// The revision tag stamped in the title area (e.g. `Rev. B`).
  final String? revisionNumber;

  /// 1-based sheet index within the issued set (for the "X of Y" counter).
  final int? sheetIndex;

  /// Total sheets in the issued set (for the "X of Y" counter).
  final int? sheetTotal;

  /// North bearing, radians clockwise from page-up. 0 ⇒ north points up the
  /// page (the default site convention when no magnetic bearing is tracked).
  final double northAngleRad;

  /// The services to list in the legend colour/line key. Empty ⇒ no legend.
  final List<ServiceType> legendServices;

  /// Round 33 — short text NOTES printed once under the legend rows (the
  /// plan's fixture codes, its CL datum, the drain-fall rule). Empty ⇒
  /// byte-identical.
  final List<String> legendNotes;

  /// Round 34 (fire-hvac-drawings-legend-lacks-symbols) — the plan-symbol
  /// glyphs drawn on the sheet, each keyed in the legend with its glyph
  /// ([planComponentPrims]) beside its label. Empty ⇒ byte-identical.
  final List<NodeComponent> legendSymbols;

  /// Fix round 6 part 2 (T4) — the row NAME of each [legendSymbols] entry
  /// when it is not the component's own label (same length; null ⇒ every row
  /// prints [NodeComponent.label]). A fire zone break tank keys as 'Fire
  /// break tank' with its tank glyph (the derived naming G-003 and the riser
  /// use), so a plan whose only roof-typed tank is a break tank never says
  /// 'Roof tank'.
  final List<String>? legendSymbolNames;

  /// The printed name of legend symbol row [i].
  String legendSymbolName(int i) =>
      legendSymbolNames != null && i < legendSymbolNames!.length
          ? legendSymbolNames![i]
          : legendSymbols[i].label;

  /// Consultant-draft round G — the PRINTED legend text of symbol row [i]
  /// in this chrome's [language] ([DrawingStrings.componentName]).
  String legendSymbolText(int i) =>
      strings.componentName(legendSymbols[i], en: legendSymbolName(i));

  /// Consultant-draft round I — the FIXTURE symbols drawn on the sheet
  /// (WC, LAV, ... from the ONE symbol table), keyed after [legendSymbols].
  /// Empty ⇒ byte-identical.
  final List<FixtureSymbol> legendFixtureSymbols;

  /// Consultant-draft round I — the number of symbol rows the legend prints
  /// ([legendSymbols] then [legendFixtureSymbols]).
  int get legendSymbolRowCount =>
      legendSymbols.length + legendFixtureSymbols.length;

  /// Consultant-draft round I — the table symbol legend row [i] draws: the
  /// SAME [DrawingSymbol] the sheet body draws for that kind.
  DrawingSymbol legendSymbolGlyph(int i) => i < legendSymbols.length
      ? componentSymbol(legendSymbols[i])
      : fixtureSymbol(legendFixtureSymbols[i - legendSymbols.length]);

  /// Consultant-draft round I — the printed text of legend symbol row [i].
  String legendSymbolRowText(int i) => i < legendSymbols.length
      ? legendSymbolText(i)
      : strings
          .fixtureSymbolName(legendFixtureSymbols[i - legendSymbols.length].code);

  /// The printed legend name of service [s] ([DrawingStrings.serviceName]).
  String legendServiceText(ServiceType s) => strings.serviceName(s);

  /// Consultant-draft round H — the legend NOTE lines as printed: on an
  /// [issuedLayout] sheet each note word-wraps to the right-hand strip
  /// ([kSheetStripW] less the legend insets) at the 7 pt note size; else the
  /// notes verbatim. The PDF and DXF legends print these same lines.
  List<String> get printedLegendNotes {
    if (!issuedLayout) return legendNotes;
    const w = kSheetStripW - 2 * kLegendFrameInset;
    return [
      for (final n in legendNotes)
        ..._wrapCapped(n, w, kLetterNotePt, 1 << 20),
    ];
  }

  /// The printed legend heading (`LEGENDA / LEGEND`).
  String get legendHeading => strings.header(DwgText.legend);

  /// Optional human label under the scale bar (e.g. `1 : 100` or `5 m`). The
  /// engine never computes a real-world scale (it has no calibration here); the
  /// caller passes a label when it can, else the bar is a graphic-only marker.
  final String? scaleBarLabel;

  // ── ISO-7200 title-block fields (all optional; a row is drawn only when its
  // value is present, so a partially-filled block is fine). ──────────────────

  /// The client / owner the drawing is issued to (title-block CLIENT row).
  final String? clientName;

  /// The drawing's descriptive title (title-block TITLE row, e.g.
  /// `GROUND FLOOR PLUMBING`). Distinct from [drawingNumber].
  final String? drawingTitle;

  /// Initials / name of the drafter (title-block DRAWN row).
  final String? drawnBy;

  /// Initials / name of the checker (title-block CHECKED row).
  final String? checkedBy;

  /// Initials / name of the approver (title-block APPROVED row).
  final String? approvedBy;

  /// Issue date string, pre-formatted by the caller — the engine never reads
  /// the clock (title-block DATE row).
  final String? dateString;

  /// Human scale text for the title-block SCALE row (e.g. `1 : 100`). A
  /// per-render `scaleTextOverride` param takes precedence when supplied.
  final String? scaleText;

  // ── Consultant-draft round A (2026-11-28) — the project identity a
  // consultant's title block carries. Each prints its own row only when set
  // (an unset field prints nothing, so a sheet without them is unchanged). ──

  /// The building OWNER (title-block OWNER row).
  final String? ownerName;

  /// The design CONSULTANT issuing the drawing (title-block CONSULTANT row).
  final String? consultantName;

  /// The project site ADDRESS (title-block ADDRESS row, wrapped to at most
  /// two lines — [titleBlockValueLines]).
  final String? projectAddress;

  /// The ISSUE STATUS stamped on the sheet (`UNTUK TENDER`, `AS BUILT`…;
  /// title-block STATUS row).
  final String? issueStatus;

  /// The recorded revisions, oldest first. Empty ⇒ no revision table; else
  /// [titleBlockRevisionRows] prints the latest [kTitleBlockMaxRevisionRows]
  /// above the title block.
  final List<ChromeRevision> revisions;

  /// Consultant-draft round G — the language every language-bearing string
  /// of the sheet prints in ([DrawingStrings]); bilingual by default.
  final DrawingLanguage language;

  /// Consultant-draft round H (2026-11-28) — the ISSUED sheet layout of a
  /// plan / detail / electrical-layout sheet: legend, notes, scale bar and
  /// (when it fits) the pipe-key table stack in a right-hand strip above the
  /// title block ([kSheetStripW]); the drawing viewport takes the rest of the
  /// frame; the plotted scale is the largest of [kIssuedPlanScaleLadder] that
  /// fits the viewport; a vector background joins the fit by its DRAWN
  /// extent. False ⇒ the historical layout, byte-identical.
  final bool issuedLayout;

  /// The drawing string table of this chrome's [language].
  DrawingStrings get strings => DrawingStrings(language);

  const DrawingChrome({
    this.drawingNumber,
    this.revisionNumber,
    this.sheetIndex,
    this.sheetTotal,
    this.northAngleRad = 0,
    this.legendServices = const [],
    this.legendNotes = const [],
    this.legendSymbols = const [],
    this.legendSymbolNames,
    this.legendFixtureSymbols = const [],
    this.scaleBarLabel,
    this.clientName,
    this.drawingTitle,
    this.drawnBy,
    this.checkedBy,
    this.approvedBy,
    this.dateString,
    this.scaleText,
    this.ownerName,
    this.consultantName,
    this.projectAddress,
    this.issueStatus,
    this.revisions = const [],
    this.language = kDefaultDrawingLanguage,
    this.issuedLayout = false,
  });

  /// True when nothing would be drawn — lets a caller skip chrome entirely and
  /// stay byte-identical.
  bool get isEmpty =>
      drawingNumber == null &&
      revisionNumber == null &&
      sheetIndex == null &&
      sheetTotal == null &&
      legendServices.isEmpty &&
      legendNotes.isEmpty &&
      legendSymbols.isEmpty &&
      legendFixtureSymbols.isEmpty &&
      clientName == null &&
      drawingTitle == null &&
      drawnBy == null &&
      checkedBy == null &&
      approvedBy == null &&
      dateString == null &&
      scaleText == null &&
      ownerName == null &&
      consultantName == null &&
      projectAddress == null &&
      issueStatus == null &&
      revisions.isEmpty;

  /// The "X of Y" sheet counter text, or null when neither part is set.
  /// Round N-4 — in this chrome's [language] (`3 dari 12`; a bilingual
  /// block prints the Indonesian, like every other row value): the ONE
  /// spelling the PDF and the three DXF title blocks print.
  String? get sheetCounter {
    if (sheetIndex == null && sheetTotal == null) return null;
    final i = sheetIndex ?? 1;
    final t = sheetTotal ?? i;
    return DrawingStrings(language)
        .note(DwgText.tbSheetOf, {'i': '$i', 'n': '$t'});
  }

  static const Object _keep = Object();

  /// The ONE copy every `with*` below goes through: each named argument left
  /// at [_keep] (or null for the lists) keeps this chrome's value, so a field
  /// added to the class is carried by every copy without editing each one.
  DrawingChrome _copy({
    Object? drawingNumber = _keep,
    Object? sheetIndex = _keep,
    Object? sheetTotal = _keep,
    List<ServiceType>? legendServices,
    List<String>? legendNotes,
    List<NodeComponent>? legendSymbols,
    Object? legendSymbolNames = _keep,
    List<FixtureSymbol>? legendFixtureSymbols,
    Object? drawingTitle = _keep,
    Object? ownerName = _keep,
    Object? consultantName = _keep,
    Object? projectAddress = _keep,
    Object? issueStatus = _keep,
    List<ChromeRevision>? revisions,
    DrawingLanguage? language,
    bool? issuedLayout,
  }) =>
      DrawingChrome(
        drawingNumber: identical(drawingNumber, _keep)
            ? this.drawingNumber
            : drawingNumber as String?,
        revisionNumber: revisionNumber,
        sheetIndex:
            identical(sheetIndex, _keep) ? this.sheetIndex : sheetIndex as int?,
        sheetTotal:
            identical(sheetTotal, _keep) ? this.sheetTotal : sheetTotal as int?,
        northAngleRad: northAngleRad,
        legendServices: legendServices ?? this.legendServices,
        legendNotes: legendNotes ?? this.legendNotes,
        legendSymbols: legendSymbols ?? this.legendSymbols,
        legendSymbolNames: identical(legendSymbolNames, _keep)
            ? this.legendSymbolNames
            : legendSymbolNames as List<String>?,
        legendFixtureSymbols: legendFixtureSymbols ?? this.legendFixtureSymbols,
        scaleBarLabel: scaleBarLabel,
        clientName: clientName,
        drawingTitle: identical(drawingTitle, _keep)
            ? this.drawingTitle
            : drawingTitle as String?,
        drawnBy: drawnBy,
        checkedBy: checkedBy,
        approvedBy: approvedBy,
        dateString: dateString,
        scaleText: scaleText,
        ownerName:
            identical(ownerName, _keep) ? this.ownerName : ownerName as String?,
        consultantName: identical(consultantName, _keep)
            ? this.consultantName
            : consultantName as String?,
        projectAddress: identical(projectAddress, _keep)
            ? this.projectAddress
            : projectAddress as String?,
        issueStatus: identical(issueStatus, _keep)
            ? this.issueStatus
            : issueStatus as String?,
        revisions: revisions ?? this.revisions,
        language: language ?? this.language,
        issuedLayout: issuedLayout ?? this.issuedLayout,
      );

  /// Consultant-draft round H — a copy laid out as an issued sheet
  /// ([issuedLayout]); every other field kept.
  DrawingChrome withIssuedLayout([bool on = true]) =>
      on == issuedLayout ? this : _copy(issuedLayout: on);

  /// Consultant-draft round G — a copy printing in [language] (every other
  /// field kept).
  DrawingChrome withLanguage(DrawingLanguage language) =>
      language == this.language ? this : _copy(language: language);

  /// A copy with the TITLE row overridden (every other field kept) — Round 14:
  /// a submittal plan stamps its register title ([drawingSeriesTitle]).
  DrawingChrome withTitle(String? title) => _copy(drawingTitle: title);

  /// Drawing-review D1 — a copy stamping [number] as the drawing number
  /// (every other field kept): one PAGE of a front-matter set carries its own
  /// `G-00x` number.
  DrawingChrome withDrawingNumber(String? number) =>
      _copy(drawingNumber: number);

  /// Drawing review R1 — a copy stamping SHEET [index] of [total] (every
  /// other field kept).
  DrawingChrome withSheetCounter(int index, int total) =>
      _copy(sheetIndex: index, sheetTotal: total);

  /// Round 33 — a copy with [notes] appended to [legendNotes] (every other
  /// field kept); no notes ⇒ this same object (byte-identical).
  DrawingChrome withLegendNotes(List<String> notes) =>
      notes.isEmpty ? this : _copy(legendNotes: [...legendNotes, ...notes]);

  /// Fix round 3 (O1, 2026-11-13) — a copy whose [legendNotes] are
  /// REPLACED by [notes] (every other field kept).
  DrawingChrome withLegendNotesReplaced(List<String> notes) =>
      _copy(legendNotes: notes);

  /// Fix round F6 (2026-11-13) — a copy whose legend keeps only the
  /// [services] and [symbols] for which [keepService] / [keepSymbol] hold
  /// (order kept; notes and every other field kept). A detail sheet keys
  /// only what its windows draw.
  DrawingChrome withLegendNarrowedTo({
    required bool Function(ServiceType) keepService,
    required bool Function(NodeComponent) keepSymbol,
    List<String> Function(List<String> notes)? narrowNotes,
    bool Function(FixtureSymbol)? keepFixture,
  }) =>
      _copy(
        legendServices: [
          for (final s in legendServices)
            if (keepService(s)) s,
        ],
        legendNotes: narrowNotes == null ? legendNotes : narrowNotes(legendNotes),
        legendSymbols: [
          for (final c in legendSymbols)
            if (keepSymbol(c)) c,
        ],
        legendSymbolNames: legendSymbolNames == null
            ? null
            : [
                for (var i = 0; i < legendSymbols.length; i++)
                  if (keepSymbol(legendSymbols[i])) legendSymbolName(i),
              ],
        legendFixtureSymbols: keepFixture == null
            ? legendFixtureSymbols
            : [
                for (final f in legendFixtureSymbols)
                  if (keepFixture(f)) f,
              ],
      );

  /// Round 34 — a copy with [symbols] as [legendSymbols] (every other field
  /// kept); empty ⇒ this same object (byte-identical).
  DrawingChrome withLegendSymbols(List<NodeComponent> symbols,
          {List<String>? names}) =>
      symbols.isEmpty
          ? this
          : _copy(legendSymbols: symbols, legendSymbolNames: names);

  /// A copy with the sheet counter overridden (every other field kept). A
  /// paginated exporter builds one chrome and re-stamps the per-page `i of N`
  /// through this so each page's SHEET row reads its own number without the
  /// caller reconstructing the whole value. A null argument leaves that part
  /// unchanged.
  DrawingChrome withSheet(int? index, int? total) =>
      _copy(sheetIndex: index ?? sheetIndex, sheetTotal: total ?? sheetTotal);

  /// Consultant-draft round M — a copy whose STATUS row reads [status]
  /// (the riser overview is stamped not-issued whatever the project's issue
  /// status); every other field kept.
  DrawingChrome withIssueStatus(String status) => _copy(issueStatus: status);

  /// Consultant-draft round A — a copy stamping the project identity rows
  /// (OWNER / CONSULTANT / ADDRESS / STATUS) and the revision table (every
  /// other field kept). A blank string is stored as null (no row).
  DrawingChrome withDocumentIdentity({
    String? ownerName,
    String? consultantName,
    String? projectAddress,
    String? issueStatus,
    List<ChromeRevision> revisions = const [],
    DrawingLanguage? language,
  }) {
    String? clean(String? v) =>
        (v == null || v.trim().isEmpty) ? null : v.trim();
    return _copy(
      ownerName: clean(ownerName),
      consultantName: clean(consultantName),
      projectAddress: clean(projectAddress),
      issueStatus: clean(issueStatus),
      revisions: revisions,
      language: language,
    );
  }
}

/// The discipline + number BAND a sheet belongs to in an issued MEP set — the
/// source of its running drawing number. A drafting-office numbering convention
/// (discipline prefix + a hundreds band per drawing TYPE), NOT an engineering
/// value, so no `// VERIFY`. Mechanical plans run `M-1xx`, the mechanical riser
/// `M-2xx`; electrical layout (installation) plans `E-1xx`, the per-panel/board
/// detail `E-2xx`, the building overview single-line `E-3xx`, the floor-by-floor
/// riser `E-4xx`, the power one-line `E-5xx`.
enum DrawingSeries {
  /// Drawing-review D1 (2026-11-13) — the GENERAL front matter (cover, Daftar
  /// Gambar, general notes + legend): `G-001`..`G-003`.
  general('G', 0),
  mechanicalPlan('M', 1),
  mechanicalRiser('M', 2),
  electricalLayout('E', 1),
  electricalDetail('E', 2),
  electricalOverview('E', 3),
  electricalRiser('E', 4),
  electricalPowerOneLine('E', 5),

  /// Drawing review R1 — the enlarged DETAIL sheet of a dense plan
  /// (`M-5nn`, numbered by its plan's rail position: M-104 → M-504).
  mechanicalDetail('M', 5),

  /// Drawing-review D2 — the equipment schedule (`M-601`).
  equipmentSchedule('M', 6),

  /// Drawing-review D3 — the per-board panel-schedule set (`E-601`), its own
  /// drawing, never the electrical SLD's `E-201`.
  panelSchedule('E', 6),

  /// Round P (2026-11-28) — the typical installation details: mechanical
  /// and fire `M-701` (one multi-page drawing) and electrical `E-701`.
  mechanicalTypicalDetail('M', 7),
  electricalTypicalDetail('E', 7);

  const DrawingSeries(this.disciplinePrefix, this.hundreds);

  /// `M` (mechanical) or `E` (electrical) — the sheet-number discipline prefix.
  final String disciplinePrefix;

  /// The hundreds band for this drawing TYPE (1 plans, 2 riser/detail, …).
  final int hundreds;
}

/// Round L fix 2 (2026-11-28) — the sheet name a plan's [index]-th (0-based)
/// DETAIL sheet of [count] is titled with: [name] itself for a lone sheet,
/// `name (i/n)` when the plan needs several, so two sheets of one floor never
/// share a title (register and title block read this one function).
String detailSheetTitleName(String name, int index, int count) =>
    count < 2 ? name : '$name (${index + 1}/$count)';

/// Consultant-draft round M — the ONE title of a SYSTEM riser schematic
/// (M-201 .. M-205): the Daftar Gambar row, the sheet's title block and the
/// pagination measure read it. The clean-water sheet names hot water only
/// when the system draws it ([hasHotWater]).
String riserSystemTitle(RiserSystem s,
        {required bool hasHotWater,
        DrawingLanguage language = kDefaultDrawingLanguage}) =>
    DrawingStrings(language).header(switch (s) {
      RiserSystem.cleanWater => hasHotWater
          ? DwgText.titleRiserCleanHotWater
          : DwgText.titleRiserCleanWater,
      RiserSystem.wasteVent => DwgText.titleRiserWasteVent,
      RiserSystem.rainwater => DwgText.titleRiserRainwater,
      RiserSystem.fire => DwgText.titleRiserFire,
      RiserSystem.hvac => DwgText.titleRiserHvac,
    });

/// Round 14 (drafting-visual-1 / -6) — the ONE title of each drawing in an
/// issued set, used by BOTH the Daftar Gambar register row and that sheet's
/// own title block / heading, so a reviewer can match register to sheet. It
/// used to be a hard-coded register string beside an exporter default
/// ('ELECTRICAL SINGLE-LINE DIAGRAM' on three different sheets, 'MECHANICAL
/// SINGLE-LINE DIAGRAM' against 'DIAGRAM RISER MEKANIKAL'). Bilingual (ID / EN),
/// ASCII-only. A plan / layout title carries its [sheetName].
String drawingSeriesTitle(DrawingSeries series,
    {String? sheetName, DrawingLanguage language = kDefaultDrawingLanguage}) {
  final name = sheetName?.trim() ?? '';
  final t = DrawingStrings(language);
  // Consultant-draft round G — every title comes from the ONE drawing string
  // table, upper-case (the sheet name included; unit tokens kept).
  String withName(DwgText k) {
    final head = t.header(k);
    return name.isEmpty ? head : drawingUpper('$head - $name');
  }

  return switch (series) {
    // The front-matter sheet's own title IS its [sheetName] (kFrontMatter-
    // DiagramTitles), so register == title block.
    DrawingSeries.general =>
      name.isEmpty ? t.header(DwgText.titleGeneral) : drawingUpper(name),
    DrawingSeries.mechanicalPlan => withName(DwgText.titlePlan),
    DrawingSeries.mechanicalDetail => withName(DwgText.titleDetail),
    DrawingSeries.mechanicalRiser => t.header(DwgText.titleMechanicalRiser),
    DrawingSeries.electricalLayout => withName(DwgText.titleElectricalLayout),
    DrawingSeries.electricalDetail => t.header(DwgText.titleElectricalSld),
    DrawingSeries.electricalOverview =>
      t.header(DwgText.titleBuildingSingleLine),
    DrawingSeries.electricalRiser => t.header(DwgText.titleElectricalRiser),
    DrawingSeries.electricalPowerOneLine =>
      t.header(DwgText.titlePowerOneLine),
    DrawingSeries.equipmentSchedule =>
      t.header(DwgText.titleEquipmentSchedule),
    DrawingSeries.panelSchedule => t.header(DwgText.titlePanelSchedules),
    DrawingSeries.mechanicalTypicalDetail =>
      t.header(DwgText.titleTypicalDetailsMech),
    DrawingSeries.electricalTypicalDetail =>
      t.header(DwgText.titleTypicalDetailsElec),
  };
}

/// Derive a UNIQUE per-sheet drawing number so an issued set never stamps one
/// number on every sheet (N19). The number is DERIVED from the sheet's
/// [series] + a 1-based [index] within that band — `<prefix>-<hundreds><index2>`
/// (`M-101`, `M-102`, `M-201`, `E-201`, `E-301`, `E-401`). When [base] (the
/// PROJECT-wide `documentNumber`) is non-empty it is a PREFIX —
/// `<base>-<prefix>-<hundreds><index2>` (`BRI-MEP-01-M-101`) — never the
/// verbatim number: Round 13 (export-files-4) — the field is ONE per project,
/// so honouring it verbatim stamped the same number on every plan, riser and
/// electrical sheet and on every Daftar Gambar row, the N19 defect returning
/// as soon as the field was filled. The cover sheet keeps the bare base as
/// its own number. Pure — the caller supplies the running index (a plan's rail
/// position, a set sheet's ordinal). Indices past 99 keep the discipline band
/// (`M-1100`), never bleeding into the next hundreds.
String sheetDrawingNumber({
  String? base,
  required DrawingSeries series,
  int index = 1,
}) {
  final b = base?.trim() ?? '';
  final i = index < 1 ? 1 : index;
  final own = '${series.disciplinePrefix}-${series.hundreds}'
      '${i.toString().padLeft(2, '0')}';
  return b.isEmpty ? own : '$b-$own';
}

/// A named LANDSCAPE sheet size for the plan PDF exporters — ISO A-series,
/// carrying the page dimensions in PDF POINTS and the short label the snapped
/// scale text names (`1 : N @ A2`). A3 is the historical default; A2/A1 give a
/// larger sheet for a denser plan. The point figures are the mm sizes converted
/// at 72/25.4 and rounded to 2 dp (so A3 stays the exact `1190.55 × 841.89` the
/// exporters used before this enum existed — byte-identical). A drafting-office
/// paper choice, not an engineering value, so no `// VERIFY`.
enum PaperSize {
  /// ISO A3 landscape — 420 x 297 mm.
  a3Landscape(1190.55, 841.89, 'A3'),

  /// ISO A2 landscape — 594 x 420 mm.
  a2Landscape(1683.78, 1190.55, 'A2'),

  /// ISO A1 landscape — 841 x 594 mm.
  a1Landscape(2383.94, 1683.78, 'A1');

  const PaperSize(this.widthPt, this.heightPt, this.label);

  /// Page width in PDF points (landscape ⇒ width > height).
  final double widthPt;

  /// Page height in PDF points.
  final double heightPt;

  /// Short sheet label the snapped-scale text names (`A3` / `A2` / `A1`).
  final String label;
}

/// Per-service stroke colour as RGB in 0..1 — the single source shared by the
/// PDF exporters (via `_serviceColor` in `pdf_export` / `plan_pdf_export`) so a
/// legend swatch, a plotted line and the LIVE on-canvas line all read the SAME
/// colour (E2). Every triple is the on-canvas `serviceColor` hex divided by 255
/// (the engine can't import the Flutter `service_style.dart`, so the CANVAS is
/// the single truth and this mirrors it channel-for-channel); the app-side
/// `service_colour_parity_test` walks every ServiceType asserting the two agree.
/// Supply/return/exhaust air previously disagreed across canvas / PDF / DXF —
/// they now derive from the canvas lavender / steel-blue / slate-grey.
(double, double, double) serviceChromeColor(ServiceType s) => switch (s) {
      ServiceType.coldWater => (
          0x1E / 255,
          0x4F / 255,
          0xC4 / 255
        ), // #1E4FC4 (deep cobalt, E3)
      ServiceType.hotWater => (0xE5 / 255, 0x67 / 255, 0x3A / 255), // #E5673A
      ServiceType.drainage => (0x8A / 255, 0x6D / 255, 0x3B / 255), // #8A6D3B
      ServiceType.vent => (0x2B / 255, 0xB6 / 255, 0xA3 / 255), // #2BB6A3
      ServiceType.rainwater => (0x3A / 255, 0xA0 / 255, 0xE5 / 255), // #3AA0E5
      ServiceType.duct => (0x8A / 255, 0x7B / 255, 0xD8 / 255), // #8A7BD8
      ServiceType.returnAir => (0x6F / 255, 0x8F / 255, 0xC0 / 255), // #6F8FC0
      ServiceType.exhaust => (0x5B / 255, 0x64 / 255, 0x70 / 255), // #5B6470
      ServiceType.fireSprinkler => (
          0xD9 / 255,
          0x38 / 255,
          0x38 / 255
        ), // #D93838
      ServiceType.fireHydrant => (
          0xB0 / 255,
          0x25 / 255,
          0x25 / 255
        ), // #B02525
    };

String _n(double v) => v.toStringAsFixed(2);

/// The WinAnsiEncoding byte for a Unicode code point, or null when the glyph
/// is outside WinAnsi. Round 13 (export-files-7): the whole Latin-1 block
/// U+00A0-U+00FF passes through as its own byte (é, ü, ×, ², °, ·, Ø …), and
/// the Windows-1252 0x80-0x9F typographic slots map from their Unicode code
/// points — en/em dash, curly quotes, bullet, ellipsis, euro … — so a client
/// / project / sheet name pasted from Word no longer prints `?` on every
/// issued title block. Printable ASCII is itself.
int? winAnsiByte(int code) {
  if (code >= 0x20 && code <= 0x7e) return code;
  if (code >= 0xa0 && code <= 0xff) return code;
  return _cp1252High[code];
}

/// Windows-1252 0x80-0x9F: Unicode code point -> WinAnsi byte.
const Map<int, int> _cp1252High = {
  0x20AC: 0x80, // euro
  0x201A: 0x82, // single low-9 quote
  0x0192: 0x83, // f hook
  0x201E: 0x84, // double low-9 quote
  0x2026: 0x85, // ellipsis
  0x2020: 0x86, // dagger
  0x2021: 0x87, // double dagger
  0x02C6: 0x88, // circumflex
  0x2030: 0x89, // per mille
  0x0160: 0x8A, // S caron
  0x2039: 0x8B, // single left angle quote
  0x0152: 0x8C, // OE
  0x017D: 0x8E, // Z caron
  0x2018: 0x91, // left single quote
  0x2019: 0x92, // right single quote
  0x201C: 0x93, // left double quote
  0x201D: 0x94, // right double quote
  0x2022: 0x95, // bullet
  0x2013: 0x96, // en dash
  0x2014: 0x97, // em dash
  0x02DC: 0x98, // small tilde
  0x2122: 0x99, // trade mark
  0x0161: 0x9A, // s caron
  0x203A: 0x9B, // single right angle quote
  0x0153: 0x9C, // oe
  0x017E: 0x9E, // z caron
  0x0178: 0x9F, // Y diaeresis
};

/// Keep PDF text to WinAnsi-encodable characters ([winAnsiByte]) and escape
/// the three PDF string metacharacters — ONE rule shared by every vector PDF
/// exporter (chrome, plan, network, electrical single-line, electrical plan);
/// only a character outside WinAnsi falls back to `?`. The returned string
/// holds one char per output byte (code unit == WinAnsi byte), so the
/// exporters' `latin1.encode` writes it verbatim. Printable ASCII input is
/// unchanged (byte-identical).
String pdfWinAnsiText(String raw) {
  final b = StringBuffer();
  for (final code in raw.runes) {
    final c = winAnsiByte(code) ?? 0x3f /* ? */;
    if (c == 0x28 || c == 0x29 || c == 0x5c) b.writeCharCode(0x5c); // ( ) \
    b.writeCharCode(c);
  }
  return b.toString();
}

String _pdfText(String raw) => pdfWinAnsiText(raw);

// ── PDF chrome (content-stream fragments, page space y-up, points) ──────────

/// A service-colour legend in the bottom-LEFT, one row per service: a short
/// coloured swatch line + the service name. Grows UP from [originY].
/// Round 33 — the height of one [DrawingChrome.legendNotes] row (points).
const double _kLegendNoteRowH = 10.0;

/// Round 34 — the height of one [DrawingChrome.legendSymbols] row and its
/// glyph size (points).
const double _kLegendSymbolRowH = 13.0;
const double _kLegendSymbolGlyph = 10.0;

/// Round 34 — a stroked circle path (4 Bezier arcs, kappa 0.5523).
String _pdfCirclePath(double cx, double cy, double r) {
  const k = 0.5523;
  final o = r * k;
  return '${_n(cx + r)} ${_n(cy)} m '
      '${_n(cx + r)} ${_n(cy + o)} ${_n(cx + o)} ${_n(cy + r)} ${_n(cx)} ${_n(cy + r)} c '
      '${_n(cx - o)} ${_n(cy + r)} ${_n(cx - r)} ${_n(cy + o)} ${_n(cx - r)} ${_n(cy)} c '
      '${_n(cx - r)} ${_n(cy - o)} ${_n(cx - o)} ${_n(cy - r)} ${_n(cx)} ${_n(cy - r)} c '
      '${_n(cx + o)} ${_n(cy - r)} ${_n(cx + r)} ${_n(cy - o)} ${_n(cx + r)} ${_n(cy)} c S\n';
}

/// Consultant-draft round C (2026-11-28) — the width (points) of a legend
/// row's swatch / glyph column when the plan prints inline service codes
/// (the legend shows the code in a gap of each service swatch); 18 pt
/// otherwise.
const double kLegendSwatchInlinePt = 34.0;
const double _kLegendSwatchPt = 18.0;

/// Consultant-draft round C — the legend code's text height (points) and the
/// gap its swatch leaves (the code's width + the plan's 0.3 text-size pad
/// each side).
const double kLegendInlineCodePt = 7.0;
double legendInlineCodeGapPt(ServiceType s) =>
    helveticaTextWidth(riserServiceCode(s), kLegendInlineCodePt) +
    2 * 0.3 * kLegendInlineCodePt;

/// Consultant-draft round H — the size (points) a legend ROW name prints
/// at: 8 pt, or on an [DrawingChrome.issuedLayout] sheet as much smaller
/// (never below the 7 pt printed minimum) as fits the right-hand strip
/// beside its [swatchW] swatch.
double legendRowPt(DrawingChrome chrome, String text, double swatchW) {
  if (!chrome.issuedLayout) return kLetterLegendRowPt;
  const avail = kSheetStripW - 2 * kLegendFrameInset;
  final room = avail - swatchW - 6;
  final w8 = helveticaTextWidth(text, kLetterLegendRowPt);
  if (w8 <= room) return kLetterLegendRowPt;
  return math.max(kLetterMinPrintedPt, kLetterLegendRowPt * room / w8);
}

/// Consultant-draft round N-7 — the extra height (points) of each line a
/// legend row wraps onto ([legendRowLines]).
const double kLegendWrapLinePt = 8.0;

/// Consultant-draft round N-7 (2026-11-28) — the LINES a legend row name
/// prints on and their one size. A row that fits the right-hand strip at
/// [legendRowPt] (never below the 7 pt printed minimum) is one line, exactly
/// as before; a row that still overruns at 7 pt breaks after its ` / `
/// (`Indonesian /` then `English`, the slash kept so the pair still reads
/// as one name), and a line that still overruns breaks at spaces (measured
/// Helvetica, at the 8 pt row size). The size is the largest that fits every line, never below
/// 7 pt. Each extra line adds [kLegendWrapLinePt] to the row. [pdfLegend]
/// and [pdfLegendBox] both read it, so the reserve is what is drawn. Off an
/// [DrawingChrome.issuedLayout] sheet: one line at 8 pt. Pure.
({List<String> lines, double pt}) legendRowLines(
    DrawingChrome chrome, String text, double swatchW) {
  final pt = legendRowPt(chrome, text, swatchW);
  if (!chrome.issuedLayout) return (lines: [text], pt: pt);
  const avail = kSheetStripW - 2 * kLegendFrameInset;
  final room = avail - swatchW - 6;
  bool fits(String t, double size) =>
      helveticaTextWidth(t, size) <= room + 1e-6;
  if (fits(text, pt)) return (lines: [text], pt: pt);
  final parts = text.split(' / ');
  final halves = [
    for (var i = 0; i < parts.length; i++)
      i < parts.length - 1 ? '${parts[i]} /' : parts[i],
  ];
  final lines = <String>[];
  for (final h in halves) {
    if (fits(h, kLetterMinPrintedPt)) {
      lines.add(h);
      continue;
    }
    var cur = '';
    for (final w in h.split(' ')) {
      final next = cur.isEmpty ? w : '$cur $w';
      // Broken at the full 8 pt row size, so a wrapped name prints as
      // large as an unwrapped one.
      if (cur.isNotEmpty && !fits(next, kLetterLegendRowPt)) {
        lines.add(cur);
        cur = w;
      } else {
        cur = next;
      }
    }
    if (cur.isNotEmpty) lines.add(cur);
  }
  var size = kLetterLegendRowPt;
  for (final l in lines) {
    size = math.min(size, legendRowPt(chrome, l, swatchW));
  }
  return (lines: lines, pt: size);
}

/// The height (points) a legend row of [rowH] takes once wrapped onto
/// [lineCount] lines ([legendRowLines]).
double _legendRowHeight(double rowH, int lineCount) =>
    rowH + (lineCount - 1) * kLegendWrapLinePt;

/// A font size: whole numbers bare (`8`), else two decimals.
String _fsz(double v) =>
    (v - v.roundToDouble()).abs() < 1e-6 ? '${v.round()}' : _n(v);

String pdfLegend(
  DrawingChrome chrome, {
  required double originX,
  required double originY,
  bool inlineCodes = false,
}) {
  if (chrome.legendServices.isEmpty &&
      chrome.legendNotes.isEmpty &&
      chrome.legendSymbolRowCount == 0) {
    return '';
  }
  final cs = StringBuffer();
  const rowH = 12.0;
  final swatchW = inlineCodes ? kLegendSwatchInlinePt : _kLegendSwatchPt;
  // Round 33 — the note rows sit BELOW the service rows (origin = the last
  // note row), each a 7 pt text line.
  final notes = chrome.printedLegendNotes;
  final baseY = originY + notes.length * _kLegendNoteRowH;
  for (var i = 0; i < notes.length; i++) {
    cs.writeln('BT /F1 7 Tf 0 0 0 rg '
        '${_n(originX)} ${_n(baseY - (i + 1) * _kLegendNoteRowH)} Td '
        '(${_pdfText(notes[i])}) Tj ET');
  }
  originY = baseY;
  // Round 34 — the symbol key rows (glyph + label) between the notes and
  // the service swatches.
  final symbolRows = chrome.legendSymbolRowCount;
  if (symbolRows > 0) {
    // Round B — a legend glyph is a node glyph: the branch pen.
    cs.writeln('0 0 0 RG ${pdfLineWidthOp(kLwBranchMm)}');
    // Round N-7 — a row may wrap ([legendRowLines]); rows stack bottom up.
    final symLines = [
      for (var i = 0; i < symbolRows; i++)
        legendRowLines(chrome, chrome.legendSymbolRowText(i), swatchW),
    ];
    var symTop = originY;
    for (final l in symLines) {
      symTop += _legendRowHeight(_kLegendSymbolRowH, l.lines.length);
    }
    var rowTop = symTop;
    for (var i = 0; i < symbolRows; i++) {
      final wrap = symLines[i];
      rowTop -= _legendRowHeight(_kLegendSymbolRowH, wrap.lines.length);
      // The first line's baseline: the row's bottom plus its extra lines.
      final y = rowTop + (wrap.lines.length - 1) * kLegendWrapLinePt;
      final cy = y + 3;
      // Consultant-draft round I — the ONE symbol table's entry, the same
      // primitives the sheet body draws.
      for (final pr in symbolSldPrims(chrome.legendSymbolGlyph(i),
          cx: originX + _kLegendSymbolGlyph / 2,
          cy: cy,
          size: _kLegendSymbolGlyph)) {
        switch (pr) {
          case final SldLine l:
            cs.writeln('${_n(l.x1)} ${_n(2 * cy - l.y1)} m '
                '${_n(l.x2)} ${_n(2 * cy - l.y2)} l S');
          case final SldCircle c:
            cs.write(_pdfCirclePath(c.cx, 2 * cy - c.cy, c.r));
          case SldRect():
          case SldLabel():
            break; // never produced by the plan-symbol library
        }
      }
      for (var k = 0; k < wrap.lines.length; k++) {
        cs.writeln('BT /F1 ${_fsz(wrap.pt)} Tf 0 0 0 rg '
            '${_n(originX + swatchW + 6)} '
            '${_n(y - k * kLegendWrapLinePt)} Td '
            '(${_pdfText(wrap.lines[k])}) Tj ET');
      }
    }
    originY = symTop;
  }
  final svcLines = [
    for (final s in chrome.legendServices)
      legendRowLines(chrome, chrome.legendServiceText(s), swatchW),
  ];
  var svcTop = originY;
  for (final l in svcLines) {
    svcTop += _legendRowHeight(rowH, l.lines.length);
  }
  // Title above the rows.
  final titleY = svcTop + 4;
  // Consultant-draft round G — the legend heading on the lettering ladder's
  // sub-title rung (3.5 mm; was 9 pt).
  cs.writeln('BT /F1 ${_n(kLetterSubtitlePt)} Tf 0 0 0 rg '
      '${_n(originX)} ${_n(titleY)} Td (${_pdfText(chrome.legendHeading)}) Tj ET');
  cs.writeln(pdfLineWidthOp(kLwBranchMm)); // round B: legend swatches
  var svcRowTop = svcTop;
  for (var si = 0; si < chrome.legendServices.length; si++) {
    final s = chrome.legendServices[si];
    final wrap = svcLines[si];
    svcRowTop -= _legendRowHeight(rowH, wrap.lines.length);
    final y = svcRowTop + (wrap.lines.length - 1) * kLegendWrapLinePt;
    final (r, g, b) = serviceChromeColor(s);
    cs.writeln('${_n(r)} ${_n(g)} ${_n(b)} RG');
    // Round 17 (drafting-visual-3-5) — the swatch carries the service's OWN
    // linetype (vent / return dashed, fire dash-dot), exactly as the plan body
    // draws it; a solid vent swatch beside a dashed vent run disagreed with
    // the cover's master legend. Solid services stay byte-identical.
    final dash = serviceDashPatternPdf(s);
    if (dash != null) cs.writeln('[${dash.map(_n).join(' ')}] 0 d');
    if (!inlineCodes) {
      cs.writeln('${_n(originX)} ${_n(y + 3)} m '
          '${_n(originX + swatchW)} ${_n(y + 3)} l S');
    } else {
      // Round C — the swatch shows the service code in a gap, as the runs
      // on the plan carry it.
      final gap = legendInlineCodeGapPt(s);
      final g0 = originX + (swatchW - gap) / 2, g1 = g0 + gap;
      cs.writeln('${_n(originX)} ${_n(y + 3)} m ${_n(g0)} ${_n(y + 3)} l S');
      cs.writeln('${_n(g1)} ${_n(y + 3)} m '
          '${_n(originX + swatchW)} ${_n(y + 3)} l S');
    }
    if (dash != null) cs.writeln('[] 0 d');
    if (inlineCodes) {
      final code = riserServiceCode(s);
      final w = helveticaTextWidth(code, kLegendInlineCodePt);
      cs.writeln('BT /F1 ${_n(kLegendInlineCodePt)} Tf '
          '${_n(originX + swatchW / 2 - w / 2)} '
          '${_n(y + 3 - 0.36 * kLegendInlineCodePt)} Td '
          '(${_pdfText(code)}) Tj ET');
    }
    for (var k = 0; k < wrap.lines.length; k++) {
      cs.writeln('BT /F1 ${_fsz(wrap.pt)} Tf 0 0 0 rg '
          '${_n(originX + swatchW + 6)} '
          '${_n(y - k * kLegendWrapLinePt)} Td '
          '(${_pdfText(wrap.lines[k])}) Tj ET');
    }
  }
  return cs.toString();
}

// ── Shared title-block row model (used by both the PDF + DXF title blocks) ──

/// The ordered ISO-7200-style title-block rows, filtered to those whose value
/// is present (non-null/non-empty). [projectName] is always the PROJECT row;
/// [scaleTextOverride] wins over [DrawingChrome.scaleText] for the SCALE row,
/// and [titleTextOverride] / [dateTextOverride] likewise win over
/// [DrawingChrome.drawingTitle] / [DrawingChrome.dateString] (so an exporter
/// with its own sheet-name/date params keeps them on the issued sheet).
///
/// Consultant-draft round A (2026-11-28) — public: the ONE row model the PDF
/// block ([pdfTitleBlock]) and every DXF title block (the plan
/// [dxfTitleBlock], the single-line frame, the electrical layout frame) print
/// from, in the order PROJECT, ADDRESS, OWNER, CLIENT, CONSULTANT, TITLE,
/// DWG NO, REV, STATUS, SCALE, DATE, DRAWN, CHECKED, APPROVED, SHEET. The
/// identity rows (ADDRESS / OWNER / CONSULTANT / STATUS) are value-gated like
/// CLIENT, so a chrome without them is unchanged.
List<(String, String)> titleBlockRows(
  DrawingChrome chrome,
  String projectName,
  String? scaleTextOverride, {
  String? titleTextOverride,
  String? dateTextOverride,
}) {
  final rows = <(String, String)>[
    ('PROJECT', projectName),
    ('ADDRESS', chrome.projectAddress ?? ''),
    ('OWNER', chrome.ownerName ?? ''),
    ('CLIENT', chrome.clientName ?? ''),
    ('CONSULTANT', chrome.consultantName ?? ''),
    ('TITLE', titleTextOverride ?? chrome.drawingTitle ?? ''),
    ('DWG NO', chrome.drawingNumber ?? ''),
    ('REV', chrome.revisionNumber ?? ''),
    ('STATUS', chrome.issueStatus ?? ''),
    ('SCALE', scaleTextOverride ?? chrome.scaleText ?? ''),
    ('DATE', dateTextOverride ?? chrome.dateString ?? ''),
    ('DRAWN', chrome.drawnBy ?? ''),
    ('CHECKED', chrome.checkedBy ?? ''),
    ('APPROVED', chrome.approvedBy ?? ''),
    if (chrome.sheetCounter != null) ('SHEET', chrome.sheetCounter!),
  ];
  // N20: the DRAWN / CHECKED / APPROVED sign-off block belongs on EVERY issued
  // sheet's title block — a blank one is a RULED cell for hand sign-off (the
  // drafting convention; an approval is stamped by hand, never invented as
  // initials), so those three rows are kept even with an empty value while the
  // renderers omit only the empty VALUE text. The informational rows above stay
  // value-gated. When the block carries NO real value at all (a fully-empty
  // chrome + blank project name) nothing is drawn, so an empty chrome stays
  // byte-identical to before this row set became uniform.
  final hasValue = rows.any((r) => r.$2.trim().isNotEmpty);
  if (!hasValue) return const [];
  return rows
      .where((r) =>
          r.$2.trim().isNotEmpty || kTitleBlockSignOffRows.contains(r.$1))
      .toList();
}

/// Consultant-draft round G — the PRINTED text of title-block row key
/// [label] (a [titleBlockRows] key) in [language]: the key itself when
/// bilingual / English, the Indonesian label otherwise
/// ([DrawingStrings.titleBlockLabel]). The row keys stay English so every
/// writer and parser identifies rows the same way.
String titleBlockLabelText(String label, DrawingLanguage language) {
  final k = _kTitleBlockLabelKeys[label];
  return k == null ? label : DrawingStrings(language).titleBlockLabel(k);
}

const Map<String, DwgText> _kTitleBlockLabelKeys = {
  'PROJECT': DwgText.tbProject,
  'ADDRESS': DwgText.tbAddress,
  'OWNER': DwgText.tbOwner,
  'CLIENT': DwgText.tbClient,
  'CONSULTANT': DwgText.tbConsultant,
  'TITLE': DwgText.tbTitle,
  'DWG NO': DwgText.tbDwgNo,
  'REV': DwgText.tbRev,
  'STATUS': DwgText.tbStatus,
  'SCALE': DwgText.tbScale,
  'DATE': DwgText.tbDate,
  'DRAWN': DwgText.tbDrawn,
  'CHECKED': DwgText.tbChecked,
  'APPROVED': DwgText.tbApproved,
  'SHEET': DwgText.tbSheet,
};

/// The N20 sign-off rows a title block keeps as ruled blank cells.
const kTitleBlockSignOffRows = {'DRAWN', 'CHECKED', 'APPROVED'};

/// Width (points) of a [pdfTitleBlock] LABEL cell. Consultant-draft round F
/// — 56 pt (was 52) so the longest label, CONSULTANT at 7 pt (47.4 pt),
/// keeps the same 3 pt padding from the column rule as from the block edge.
const double kTitleBlockLabelCellW = 56.0;

/// Width (points) of a [pdfTitleBlock] VALUE cell: the block less its
/// [kTitleBlockLabelCellW] label cell and 8 pt of padding — the width an
/// ADDRESS row wraps to.
const double kTitleBlockValueCellW =
    kPdfTitleBlockWidth - kTitleBlockLabelCellW - 8.0;

/// Size (points) of a [pdfTitleBlock] value (every row but TITLE).
const double kTitleBlockValuePt = 8.0;

/// The most lines a wrapped ADDRESS row prints (consultant-draft round F:
/// three, so a full street / district / city / postcode address prints).
const int kTitleBlockAddressMaxLines = 3;

/// The printed LINES of title-block row ([label], [value]): ADDRESS wraps to
/// at most [kTitleBlockAddressMaxLines] lines at [kTitleBlockValuePt] in the
/// [kTitleBlockValueCellW] cell (Helvetica metrics; an overflow ends in
/// `...`); every other row is its value on one line (TITLE wraps on its own
/// in the PDF). The DXF writers print the SAME lines, so both formats of a
/// sheet carry the same strings. Pure.
List<String> titleBlockValueLines(String label, String value) {
  if (label != 'ADDRESS') return [value];
  return _wrapCapped(value, kTitleBlockValueCellW, kTitleBlockValuePt,
      kTitleBlockAddressMaxLines);
}

/// Word-wrap [text] into at most [maxLines] lines of [width] at [size] in
/// Helvetica; the words that do not fit end the last line with `...`, cut at
/// a WORD boundary (consultant-draft round F; a lone over-long word is cut
/// inside itself as the last resort).
List<String> _wrapCapped(String text, double width, double size, int maxLines) {
  final words =
      text.trim().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
  if (words.isEmpty) return const [''];
  double w(String s) => helveticaTextWidth(s, size);
  String cut(String s) {
    // Drop whole words until `<words>...` fits; a single word that cannot
    // fit even alone is cut by character.
    final ws = s.split(' ');
    while (ws.length > 1 && w('${ws.join(' ')}...') > width) {
      ws.removeLast();
    }
    var t = ws.join(' ');
    while (t.isNotEmpty && w('$t...') > width) {
      t = t.substring(0, t.length - 1).trimRight();
    }
    return '$t...';
  }

  String fit(String s) => w(s) <= width ? s : cut(s);

  final lines = <String>[];
  var cur = '';
  var i = 0;
  for (; i < words.length; i++) {
    final cand = cur.isEmpty ? words[i] : '$cur ${words[i]}';
    if (cur.isNotEmpty && w(cand) > width + 1e-9) {
      if (lines.length == maxLines - 1) break;
      lines.add(fit(cur));
      cur = words[i];
    } else {
      cur = cand;
    }
  }
  if (i < words.length) {
    // The last allowed line takes every remaining word, cut to the cell.
    lines.add(cut([cur, ...words.sublist(i)].join(' ')));
  } else {
    lines.add(fit(cur));
  }
  return lines;
}

/// The title-block SCALE row text for a sheet plotted at `1 : [denominator]`
/// on [paperLabel] paper — `1 : N @ A3`, or `NTS @ A3` when the sheet has no
/// plotted ratio (a schematic, or an uncalibrated plan), so every issued
/// sheet names the paper it is drawn for. Consultant-draft round A. Pure.
String titleBlockScaleText(int? denominator, String paperLabel) =>
    denominator != null && denominator > 0
        ? '1 : $denominator @ $paperLabel'
        : 'NTS @ $paperLabel';

/// The paper every single-line / schematic sheet is issued on.
const kSchematicPaperLabel = 'A3';

/// The most recorded revisions a drawing's revision table prints (the
/// latest ones; older revisions stay in the project's history).
const int kTitleBlockMaxRevisionRows = 4;

/// Revision-table column widths (points) in the PDF: REV, DATE, then the
/// DESCRIPTION takes the rest of the [kPdfTitleBlockWidth].
const double kTitleBlockRevColW = 24.0;
const double kTitleBlockRevDateColW = 52.0;

/// Text size and line pitch (points) of the PDF revision table.
const double kTitleBlockRevisionPt = 7.0;
const double kTitleBlockRevisionPitch = 11.0;

/// The most lines a revision DESCRIPTION wraps to.
const int kTitleBlockRevisionDescMaxLines = 2;

/// One printed row of a drawing's revision table: the [rev] and [date] cells
/// and the [description] lines (wrapped).
typedef TitleBlockRevisionRow = ({
  String rev,
  String date,
  List<String> description,
});

/// The revision table a drawing prints above its title block — the header
/// `REV / DATE / DESCRIPTION` then the latest [kTitleBlockMaxRevisionRows]
/// of [DrawingChrome.revisions], oldest first. Each description wraps to at
/// most [kTitleBlockRevisionDescMaxLines] lines in the PDF's description
/// column; a legacy revision with no tag prints a blank REV cell. Empty when
/// nothing is recorded (no table). The ONE source the PDF and every DXF
/// title block print. Pure.
List<TitleBlockRevisionRow> titleBlockRevisionRows(DrawingChrome chrome) {
  final recorded = chrome.revisions;
  if (recorded.isEmpty) return const [];
  final latest = recorded.length > kTitleBlockMaxRevisionRows
      ? recorded.sublist(recorded.length - kTitleBlockMaxRevisionRows)
      : recorded;
  const descW =
      kPdfTitleBlockWidth - kTitleBlockRevColW - kTitleBlockRevDateColW - 6;
  return [
    (
      rev: chrome.strings.titleBlockLabel(DwgText.tbRev),
      date: chrome.strings.titleBlockLabel(DwgText.tbRevDate),
      description: [chrome.strings.titleBlockLabel(DwgText.tbRevDescription)],
    ),
    for (final r in latest)
      (
        rev: r.rev.trim(),
        date: r.date.trim(),
        description: _wrapCapped(r.description, descW, kTitleBlockRevisionPt,
            kTitleBlockRevisionDescMaxLines),
      ),
  ];
}

// ── Issuable-SHEET PDF renderers (content-stream fragments, page space) ─────

/// An ISO-5457 sheet FRAME — one border rectangle inset by [margin] from
/// the page edges, drawn on the main pen ([kLwMainMm], round B). Always renders (the frame carries no
/// data), so a caller gates it on whether it wants a bordered sheet.
String pdfSheetFrame({
  required double pageW,
  required double pageH,
  required double margin,
}) {
  final cs = StringBuffer();
  cs.writeln('0 0 0 RG ${pdfLineWidthOp(kLwMainMm)}');
  cs.writeln('${_n(margin)} ${_n(margin)} '
      '${_n(pageW - 2 * margin)} ${_n(pageH - 2 * margin)} re S');
  return cs.toString();
}

// ── Helvetica AFM widths (units per 1000 em, chars 0x20–0x7E) ────────────────
// Standard Adobe metrics for base-14 Helvetica — embedded so the title-block
// TITLE cell can measure text and auto-fit a long drawing title (Wave-7).
const List<int> _helveticaWidths = [
  278, 278, 355, 556, 556, 889, 667, 191, 333, 333, 389, 584, 278, 333, //
  278, 278, 556, 556, 556, 556, 556, 556, 556, 556, 556, 556, 278, 278, //
  584, 584, 584, 556, 1015, 667, 667, 722, 722, 667, 611, 778, 722, 278, //
  500, 667, 556, 833, 722, 778, 667, 778, 722, 667, 611, 722, 667, 944, //
  667, 667, 611, 278, 278, 278, 469, 556, 333, 556, 556, 500, 556, 556, //
  278, 556, 556, 222, 222, 500, 222, 833, 556, 556, 556, 556, 333, 500, //
  278, 556, 500, 722, 500, 500, 500, 334, 260, 334, 584,
];

/// Width of [s] at [size] pt in Helvetica (the title block's `/F1` font).
double _helveticaTextWidth(String s, double size) =>
    helveticaTextWidth(s, size);

/// Width of [s] at [size] (points, or any drawing unit — it is linear) in
/// base-14 Helvetica, the `/F1` font every vector PDF sheet prints with. Public
/// so the single-line plot fit (`sld_plot_fit.dart`) can measure a label's real
/// extent instead of guessing a per-character advance. Pure.
double helveticaTextWidth(String s, double size) {
  var units = 0;
  for (final c in s.codeUnits) {
    units += (c >= 0x20 && c <= 0x7e) ? _helveticaWidths[c - 0x20] : 556;
  }
  return units * size / 1000.0;
}

/// The largest font size (<= [maxSize], floored at [minSize]) at which [text]
/// fits within [cellW] points in Helvetica. The title block's TITLE cell now
/// WRAPS a long title at 14 pt ([wrapTitleLines], drafting-6); this fit is its
/// last resort for a single word too wide for the cell even at the 12 pt title
/// minimum (Wave-7 residual: never bleed past the cell). Returns [maxSize]
/// VERBATIM when the text already fits. Pure.
double fitTitleFontSize(String text, double cellW,
    {double maxSize = 8, double minSize = 5}) {
  if (text.isEmpty || cellW <= 0) return maxSize;
  final wMax = _helveticaTextWidth(text, maxSize);
  if (wMax <= cellW) return maxSize;
  final scaled = maxSize * cellW / wMax;
  return scaled < minSize ? minSize : scaled;
}

// ── Plotted text minimums (drafting-6) ──────────────────────────────────────
//
// ISO 3098 sets 2.5 mm as the minimum nominal lettering height on a drawing.
// The vector sheets print Helvetica, and these minimums apply that 2.5 mm to the
// text BODY (the em height): 2.5 mm = 7.09 pt, rounded to 7.0 pt, which puts the
// capitals at about 0.716 × 7 pt = 1.77 mm. That is ISO 3098's smallest standard
// h step (1.8 mm) and matches the AutoCAD "2.5" annotation text style the
// Indonesian issue sets are drafted with. It is a drafting STYLE convention, not
// an engineering value, so there is no `// VERIFY` flag.

/// Minimum plotted size (points) of any label on an issued A3 vector sheet. The
/// single-line auto-fit (`sld_plot_fit.dart`) never lets a label plot below
/// this when there is clear space for it, and the fixed page chrome (title-block
/// field names, plan sub-labels) is set at this size or larger.
const double kMinPlotLabelPt = kLetterMinPrintedPt;

/// Plotted size (points) of the drawing TITLE in the [pdfTitleBlock]. ISO 7200
/// asks for a sheet title noticeably larger than the body text. 14 pt is about
/// 4.9 mm, and a long title WRAPS onto extra lines instead of shrinking.
/// Consultant-draft round G — KEPT off the 5 mm ladder rung and named
/// ([kLetterTitleBlockTitlePt]): at 14.17 pt 'MECHANICAL RISER' wraps to a
/// third line and the office riser's lowest page printed at 6.94 pt.
const double kTitleBlockTitlePt = kLetterTitleBlockTitlePt;

/// The smallest size the title-block TITLE may shrink to. A title only shrinks
/// when ONE word is too wide for the cell at [kTitleBlockTitlePt], which is
/// rare. Below this size the title is fitted to the cell (the
/// [fitTitleFontSize] floor) so it never runs past the cell edge.
const double kTitleBlockTitleMinPt = 12.0;

/// Word-wrap [text] into lines that each fit within [cellW] points in Helvetica
/// at [maxSize]. When a single word is wider than [cellW], the font is reduced
/// just enough for that word, down to [minSize]; if the word still does not fit
/// there, it is fitted to the cell ([fitTitleFontSize] floor, 5 pt). Returns the
/// font size and the lines. Empty text ⇒ (`maxSize`, []). Pure.
({double size, List<String> lines}) wrapTitleLines(String text, double cellW,
    {double maxSize = kTitleBlockTitlePt,
    double minSize = kTitleBlockTitleMinPt}) {
  final words =
      text.trim().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
  if (words.isEmpty || cellW <= 0) return (size: maxSize, lines: const []);
  var size = maxSize;
  for (final w in words) {
    final ww = _helveticaTextWidth(w, size);
    if (ww > cellW) size = size * cellW / ww;
  }
  if (size < minSize) {
    // One word does not fit even at the minimum: fit the widest word.
    final widest = words.reduce((a, b) =>
        _helveticaTextWidth(a, 1) >= _helveticaTextWidth(b, 1) ? a : b);
    size = fitTitleFontSize(widest, cellW, maxSize: minSize);
  }
  final lines = <String>[];
  var cur = '';
  for (final w in words) {
    final cand = cur.isEmpty ? w : '$cur $w';
    if (cur.isNotEmpty && _helveticaTextWidth(cand, size) > cellW + 1e-9) {
      lines.add(cur);
      cur = w;
    } else {
      cur = cand;
    }
  }
  if (cur.isNotEmpty) lines.add(cur);
  return (size: size, lines: lines);
}

/// Width (points) of the [pdfTitleBlock] box, anchored at the bottom-right
/// frame corner — public so an exporter can keep its labels off the block.
const double kPdfTitleBlockWidth = 190.0;

/// A boxed ISO-7200 title block in the bottom-RIGHT of the page. Rows are the
/// filtered [titleBlockRows]; each row is a small muted label cell + a value
/// cell, hairline-ruled. Returns the content-stream `ops` PLUS the block
/// `height` so an exporter can reserve the vertical space above it. [ops] is ''
/// and [height] 0 when no row has a value.
///
/// Consultant-draft round A — a chrome with recorded [DrawingChrome.revisions]
/// also draws its REVISION TABLE ([titleBlockRevisionRows]) directly above the
/// block at the same width (columns [kTitleBlockRevColW] /
/// [kTitleBlockRevDateColW] / rest, [kTitleBlockRevisionPt] text at a
/// [kTitleBlockRevisionPitch] pitch), written BEFORE the block in the content
/// stream; [height] then covers block + table, so every exporter reserving
/// the block reserves the table too ([pdfTitleBlockHeight]).
({String ops, double height}) pdfTitleBlock(
  DrawingChrome chrome, {
  required double pageW,
  required double pageH,
  required double margin,
  required String projectName,
  String? scaleTextOverride,
  String? titleTextOverride,
  String? dateTextOverride,
}) {
  final rows = titleBlockRows(chrome, projectName, scaleTextOverride,
      titleTextOverride: titleTextOverride, dateTextOverride: dateTextOverride);
  if (rows.isEmpty) return (ops: '', height: 0.0);

  const rowH = 13.0;
  const blockW = kPdfTitleBlockWidth; // ~ ISO-7200 width in points
  const labelW = kTitleBlockLabelCellW; // the muted label cell width
  // drafting-6: the TITLE row carries the drawing title at kTitleBlockTitlePt
  // (14 pt, ~3.5 mm), WRAPPED across as many lines as it needs, so that row
  // grows taller. Every other row keeps the 13 pt pitch.
  const titleCellW = blockW - labelW - 8;
  const titleLineGap = 1.15; // line pitch as a multiple of the font size
  const valueLinePitch = kTitleBlockValuePt * titleLineGap;
  final rowHeights = <double>[];
  final valueLines = <List<String>>[];
  ({double size, List<String> lines})? titleWrap;
  for (final (label, value) in rows) {
    final vl = titleBlockValueLines(label, value);
    valueLines.add(vl);
    if (label == 'TITLE' && value.trim().isNotEmpty) {
      final w = wrapTitleLines(value, titleCellW);
      titleWrap = w;
      rowHeights
          .add(math.max(rowH, w.lines.length * w.size * titleLineGap + 4));
    } else {
      rowHeights.add(rowH + (vl.length - 1) * valueLinePitch);
    }
  }
  final height = rowHeights.fold(0.0, (a, b) => a + b);
  final x0 = pageW - margin - blockW;
  final yBottom = margin;

  final cs = StringBuffer();
  // Consultant-draft round B — the revision table and the block's rules on
  // the annotation pen, the block's outer box on the branch pen.
  cs.writeln('0 0 0 RG ${pdfLineWidthOp(kLwAnnotationMm)}'); // rules
  final tableH =
      _pdfRevisionTable(cs, chrome, x0: x0, yBottom: yBottom + height);
  // Outer box.
  cs.writeln(pdfLineWidthOp(kLwBranchMm));
  cs.writeln('${_n(x0)} ${_n(yBottom)} ${_n(blockW)} ${_n(height)} re S');
  cs.writeln(pdfLineWidthOp(kLwAnnotationMm));
  // Rows top-to-bottom (first present row at the top of the block).
  var rowTop = yBottom + height;
  for (var i = 0; i < rows.length; i++) {
    final (label, value) = rows[i];
    final rowBot = rowTop - rowHeights[i];
    // Horizontal rule between rows (the outer box already draws top + bottom).
    if (i > 0) {
      cs.writeln(
          '${_n(x0)} ${_n(rowTop)} m ${_n(x0 + blockW)} ${_n(rowTop)} l S');
    }
    // Vertical divider between the label + value cells.
    cs.writeln('${_n(x0 + labelW)} ${_n(rowBot)} m '
        '${_n(x0 + labelW)} ${_n(rowTop)} l S');
    // The label sits at the TOP of its row (for a 13 pt row this is the same
    // baseline as before, rowBot + 3.5).
    final ty = rowTop - rowH + 3.5;
    // Muted label cell (grey), at the minimum plotted size.
    cs.writeln('BT /F1 ${_n(kMinPlotLabelPt)} Tf 0.4 0.4 0.4 rg '
        '${_n(x0 + 3)} ${_n(ty)} Td '
        '(${_pdfText(titleBlockLabelText(label, chrome.language))}) Tj ET');
    // Value cell (black). A blank sign-off cell (DRAWN/CHECKED/APPROVED with no
    // name) is a ruled cell for hand completion (N20) — its rules + label stay,
    // only the (empty) value TEXT is omitted.
    if (value.trim().isNotEmpty) {
      if (label == 'TITLE' && titleWrap != null) {
        final fs = titleWrap.size;
        for (var k = 0; k < titleWrap.lines.length; k++) {
          final by = rowTop - 2 - 0.9 * fs - k * fs * titleLineGap;
          cs.writeln('BT /F1 ${_n(fs)} Tf 0 0 0 rg '
              '${_n(x0 + labelW + 4)} ${_n(by)} Td '
              '(${_pdfText(titleWrap.lines[k])}) Tj ET');
        }
      } else {
        final vl = valueLines[i];
        for (var k = 0; k < vl.length; k++) {
          cs.writeln('BT /F1 8 Tf 0 0 0 rg '
              '${_n(x0 + labelW + 4)} ${_n(ty - k * valueLinePitch)} Td '
              '(${_pdfText(vl[k])}) Tj ET');
        }
      }
    }
    rowTop = rowBot;
  }
  return (ops: cs.toString(), height: height + tableH);
}

/// The full height (points) [pdfTitleBlock] occupies for these arguments —
/// the block plus its revision table — so a paginating exporter can reserve
/// it before laying the sheet out. 0 when nothing is drawn. Pure.
double pdfTitleBlockHeight(
  DrawingChrome chrome, {
  required String projectName,
  String? scaleTextOverride,
  String? titleTextOverride,
  String? dateTextOverride,
}) =>
    pdfTitleBlock(chrome,
            pageW: kPdfTitleBlockWidth + 2,
            pageH: 100,
            margin: 1,
            projectName: projectName,
            scaleTextOverride: scaleTextOverride,
            titleTextOverride: titleTextOverride,
            dateTextOverride: dateTextOverride)
        .height;

/// Height (points) of the PDF revision table for [rows] (0 when empty).
double _pdfRevisionTableHeight(List<TitleBlockRevisionRow> rows) => rows.fold(
    0.0, (a, r) => a + r.description.length * kTitleBlockRevisionPitch);

/// Write the revision table ([titleBlockRevisionRows]) into [cs] with its
/// bottom edge on [yBottom] (the title block's top), left edge [x0], at the
/// title block's width. Returns its height (0 ⇒ nothing written).
double _pdfRevisionTable(StringBuffer cs, DrawingChrome chrome,
    {required double x0, required double yBottom}) {
  final rows = titleBlockRevisionRows(chrome);
  if (rows.isEmpty) return 0.0;
  const w = kPdfTitleBlockWidth;
  const xDate = kTitleBlockRevColW;
  const xDesc = kTitleBlockRevColW + kTitleBlockRevDateColW;
  final h = _pdfRevisionTableHeight(rows);
  final top = yBottom + h;
  cs.writeln('${_n(x0)} ${_n(yBottom)} ${_n(w)} ${_n(h)} re S');
  cs.writeln('${_n(x0 + xDate)} ${_n(yBottom)} m '
      '${_n(x0 + xDate)} ${_n(top)} l S');
  cs.writeln('${_n(x0 + xDesc)} ${_n(yBottom)} m '
      '${_n(x0 + xDesc)} ${_n(top)} l S');
  var rowTop = top;
  for (var i = 0; i < rows.length; i++) {
    final r = rows[i];
    if (i > 0) {
      cs.writeln('${_n(x0)} ${_n(rowTop)} m ${_n(x0 + w)} ${_n(rowTop)} l S');
    }
    // The header reads muted grey like the block's labels; entries black.
    final ink = i == 0 ? '0.4 0.4 0.4 rg' : '0 0 0 rg';
    final by = rowTop - kTitleBlockRevisionPitch + 3;
    void cell(double x, double y, String t) {
      if (t.trim().isEmpty) return;
      cs.writeln('BT /F1 ${_n(kTitleBlockRevisionPt)} Tf $ink '
          '${_n(x)} ${_n(y)} Td (${_pdfText(t)}) Tj ET');
    }

    cell(x0 + 3, by, r.rev);
    cell(x0 + xDate + 3, by, r.date);
    for (var k = 0; k < r.description.length; k++) {
      cell(x0 + xDesc + 3, by - k * kTitleBlockRevisionPitch, r.description[k]);
    }
    rowTop -= r.description.length * kTitleBlockRevisionPitch;
  }
  return h;
}

/// Height (points) above the sheet frame line at which a framed plan sheet
/// draws its [pdfScaleBarReal]. The bar's figures print 10 pt BELOW its base,
/// so this keeps them inside the frame (drafting-9).
const double kScaleBarFrameInset = 16.0;

/// Gap (points) between the left frame line and a framed sheet's [pdfLegend],
/// so the legend title and swatches don't sit on the frame (drafting-9).
const double kLegendFrameInset = 8.0;

/// Consultant-draft round H (2026-11-28) — the width (points) of an issued
/// sheet's right-hand strip (legend, notes, scale bar, key table, title
/// block): the title block's own width.
const double kSheetStripW = kPdfTitleBlockWidth;

/// Round H — the clear gap (points) between the drawing viewport and the
/// right-hand strip.
const double kSheetStripGap = 8.0;

/// Consultant-draft round N-7 — the radius (points) of an issued sheet's
/// north arrow.
const double kIssuedNorthArrowR = 16.0;

/// Round N-7 — the clear inset (points) between the north arrow's
/// any-bearing box ([pdfNorthArrowBox]) and the strip's left edge / the
/// frame's top line.
const double kIssuedNorthArrowInset = 2.0;

/// Consultant-draft round N-7 (2026-11-28) — the anchors of an issued
/// sheet's right-hand strip (PDF only; the plan and electrical-layout DXFs
/// keep their chrome round the drawing extent). The ONE layout both
/// `_planSheetFit` (plan_pdf_export.dart) and the electrical layout PDF read,
/// so a plan and an electrical layout of the same page put the north arrow,
/// the scale bar and the legend at the same points.
///
/// - [strip]: the strip, the frame's right-hand [kSheetStripW] points, full
///   frame height.
/// - [viewport]: the frame left of the strip and its [kSheetStripGap].
/// - [northAt] / [northR] / [northBox]: the north arrow at the strip's TOP
///   LEFT, its any-bearing box ([pdfNorthArrowBox]) inside the strip and the
///   frame by [kIssuedNorthArrowInset] (before round N-7 it stood 18 pt off
///   the frame's right line, its box 14 pt past the frame).
/// - [scaleBarAt]: the scale bar's centre / base, above the title block.
/// - [legendOrigin]: the legend's bottom-left (rows grow upwards).
///
/// Pure.
({
  LabelBox strip,
  LabelBox viewport,
  ({double x, double y}) northAt,
  double northR,
  LabelBox northBox,
  ({double x, double y}) scaleBarAt,
  ({double x, double y}) legendOrigin,
}) issuedStripLayout({
  required double pageW,
  required double pageH,
  required double margin,
  required double blockH,
}) {
  final stripX0 = pageW - margin - kSheetStripW;
  const r = kIssuedNorthArrowR;
  // The box reaches r + 16 from the centre at any bearing.
  const reach = r + 7 + 9;
  final northAt = (
    x: stripX0 + reach + kIssuedNorthArrowInset,
    y: pageH - margin - reach - kIssuedNorthArrowInset,
  );
  return (
    strip: (
      minX: stripX0,
      minY: margin,
      maxX: pageW - margin,
      maxY: pageH - margin,
    ),
    viewport: (
      minX: margin,
      minY: margin,
      maxX: stripX0 - kSheetStripGap,
      maxY: pageH - margin,
    ),
    northAt: northAt,
    northR: r,
    northBox: pdfNorthArrowBox(cx: northAt.x, cy: northAt.y, r: r),
    scaleBarAt: (x: stripX0 + kSheetStripW / 2 - 10, y: margin + blockH + 18),
    legendOrigin: (
      x: stripX0 + kLegendFrameInset,
      y: margin + blockH + 30 + 10,
    ),
  );
}

/// Round N-7 — the strip room (points) a pipe-key table may take on an
/// issued sheet laid out by [layout]: between [legendTop] (the legend box's
/// top; the title block's top, [margin] + [blockH], with no legend) + 8 and
/// the north arrow's box − 6, the strip's left edge to 2 pt inside the
/// frame. Null when that is 40 pt or less. Pure.
LabelBox? issuedStripKeyRoom(
  ({
    LabelBox strip,
    LabelBox viewport,
    ({double x, double y}) northAt,
    double northR,
    LabelBox northBox,
    ({double x, double y}) scaleBarAt,
    ({double x, double y}) legendOrigin,
  }) layout, {
  required double margin,
  required double blockH,
  double? legendTop,
}) {
  final top = layout.northBox.minY - 6;
  final bottom = (legendTop ?? margin + blockH) + 8;
  if (top - bottom <= 40) return null;
  return (
    minX: layout.strip.minX,
    minY: bottom,
    maxX: layout.strip.maxX - 2,
    maxY: top,
  );
}

/// Round L fix 2 (2026-11-28) — the clear margin (points; 7.5 paper mm,
/// three annotation text heights) an issued plan / electrical layout keeps
/// between its fitted extent (node positions, background) and the viewport
/// edge when the plotted scale is CHOSEN: an extent that would fit the
/// viewport only hard against the frame drops to the next coarser standard
/// scale, so no run or symbol (half-size 2.5 mm) prints on the sheet border.
const double kIssuedPlanFitMarginPt = 7.5 * 72 / 25.4;

/// Round H — the plotted scales an issued plan / electrical layout may print
/// at: the LARGEST of 1 : 50 / 1 : 100 / 1 : 150 / 1 : 200 that fits the
/// viewport, then the coarser rungs of [kPlanScaleLadder] (never 1 : 20 — a
/// detail sheet owns the enlargements).
///
/// Consultant-draft round N-6 — 1 : 150 is a LOCAL-PRACTICE rung (common on
/// Indonesian MEP sets), not an ISO 5455 preferred scale: it keeps a plan a
/// little too large for 1 : 100 off 1 : 200 (an A3 strip viewport of
/// 316.3 x 263.1 mm holds 47.4 x 39.5 m at 1 : 150). 1 : 75 and 1 : 125 are
/// not used. The legacy [kPlanScaleLadder] (non-issued output, detail
/// windows) is unchanged.
const kIssuedPlanScaleLadder = <int>[50, 100, 150, 200, 250, 500, 1000];

/// The ladder of "nice" real scale-bar lengths, in metres, for
/// [pdfScaleBarReal] — a drafting-office convention (not an SNI clause).
const _pdfScaleLadderM = <double>[1, 2, 5, 10, 20, 50, 100];

/// An HONEST graphic scale bar: given the page's [pointsPerMeter] (real-world
/// metres → page points), it picks the ladder length whose drawn width lands
/// nearest 120 pt, draws 4 alternating filled/open divisions, and figures the
/// metre marks at 0 / mid / end. Centred on [centerX] at [baseY]. Returns ''
/// when [pointsPerMeter] is not finite/positive (nothing honest to draw).
/// The ladder length (metres) [pdfScaleBarReal] draws at [pointsPerMeter] —
/// the one whose drawn width lands nearest 120 pt.
/// Drawing-review D6 — the scale-bar rung (metres) the plan PDF draws at
/// [pointsPerMeter], public so every DXF twin draws the SAME bar.
double planScaleBarMetres(double pointsPerMeter) =>
    _pdfScaleBarMetres(pointsPerMeter);

/// Drawing-review D6 — the scale-bar figure text (`0` / `1.5 m` / `3 m`)
/// exactly as the PDF bar prints it, shared by the DXF bars.
String planScaleBarFigure(double m) =>
    m == m.roundToDouble() ? '${m.round()} m' : '${_n(m)} m';

double _pdfScaleBarMetres(double pointsPerMeter) {
  const targetPt = 120.0;
  var bestM = _pdfScaleLadderM.first;
  var bestErr = double.infinity;
  for (final m in _pdfScaleLadderM) {
    final err = (m * pointsPerMeter - targetPt).abs();
    if (err < bestErr) {
      bestErr = err;
      bestM = m;
    }
  }
  return bestM;
}

/// Round 10 (mech-drawing-props-4) — the page box (points, y-up) the scale
/// bar [pdfScaleBarReal] would draw centred on [centerX] at [baseY]: the bar
/// plus its metre figures. Null when nothing would be drawn.
LabelBox? pdfScaleBarBox({
  required double pointsPerMeter,
  required double centerX,
  required double baseY,
}) {
  if (!pointsPerMeter.isFinite || pointsPerMeter <= 0) return null;
  final barLen = _pdfScaleBarMetres(pointsPerMeter) * pointsPerMeter;
  return (
    minX: centerX - barLen / 2 - 4,
    minY: baseY - 12,
    maxX: centerX + barLen / 2 + 24, // the end figure (`100 m`) runs right
    maxY: baseY + 6,
  );
}

/// Round 10 (mech-drawing-props-4) — the page box (points, y-up) the
/// [pdfLegend] block occupies with its origin at ([originX], [originY]): the
/// swatch rows plus the `LEGEND` title above them. Null for an empty legend.
LabelBox? pdfLegendBox(
  DrawingChrome chrome, {
  required double originX,
  required double originY,
  bool inlineCodes = false,
}) {
  final n = chrome.legendServices.length;
  final notes = chrome.printedLegendNotes;
  final symbolRows = chrome.legendSymbolRowCount;
  if (n == 0 && notes.isEmpty && symbolRows == 0) return null;
  // Round C — the wider swatch column with inline codes ([pdfLegend]).
  final sw = inlineCodes ? kLegendSwatchInlinePt : _kLegendSwatchPt;
  var w = helveticaTextWidth(chrome.legendHeading, kLetterSubtitlePt);
  // Round N-7 — the rows as [pdfLegend] draws them ([legendRowLines]).
  var rowsH = 0.0;
  for (final s in chrome.legendServices) {
    final wrap = legendRowLines(chrome, chrome.legendServiceText(s), sw);
    for (final l in wrap.lines) {
      w = math.max(w, sw + 6 + helveticaTextWidth(l, wrap.pt));
    }
    rowsH += _legendRowHeight(12.0, wrap.lines.length);
  }
  for (final t in notes) {
    w = math.max(w, helveticaTextWidth(t, 7));
  }
  for (var i = 0; i < symbolRows; i++) {
    final wrap = legendRowLines(chrome, chrome.legendSymbolRowText(i), sw);
    for (final l in wrap.lines) {
      w = math.max(w, sw + 6 + helveticaTextWidth(l, wrap.pt));
    }
    rowsH += _legendRowHeight(_kLegendSymbolRowH, wrap.lines.length);
  }
  return (
    minX: originX - 2,
    minY: originY - 3,
    maxX: originX + w + 2,
    // the 9 pt title's cap + clearance, plus the note rows (Round 33) and
    // the symbol rows (Round 34)
    maxY: originY + notes.length * _kLegendNoteRowH + rowsH + 4 + 11,
  );
}

/// Round 10 (mech-drawing-props-4) — the page box (points, y-up) the
/// [pdfNorthArrow] of radius [r] at ([cx], [cy]) occupies at ANY bearing:
/// the arrow's circle plus the `N` beyond its tip.
LabelBox pdfNorthArrowBox({
  required double cx,
  required double cy,
  double r = 16,
}) {
  final reach = r + 7 + 9; // the tip, the 'N' offset, its glyph
  return (
    minX: cx - reach,
    minY: cy - reach,
    maxX: cx + reach,
    maxY: cy + reach
  );
}

String pdfScaleBarReal({
  required double pointsPerMeter,
  required double centerX,
  required double baseY,
}) {
  if (!pointsPerMeter.isFinite || pointsPerMeter <= 0) return '';
  final bestM = _pdfScaleBarMetres(pointsPerMeter);
  final barLen = bestM * pointsPerMeter;
  final divW = barLen / 4;
  const barH = 4.0;
  final x0 = centerX - barLen / 2;

  final cs = StringBuffer();
  cs.writeln('0 0 0 RG 0 0 0 rg ${pdfLineWidthOp(kLwConnectionMm)}');
  // 4 alternating divisions: even filled, odd open.
  for (var i = 0; i < 4; i++) {
    final dx = x0 + divW * i;
    cs.writeln('${_n(dx)} ${_n(baseY)} ${_n(divW)} ${_n(barH)} re '
        '${i.isEven ? 'f' : 'S'}');
  }
  // Whole-bar outline (so open divisions read as a bar).
  cs.writeln('${_n(x0)} ${_n(baseY)} ${_n(barLen)} ${_n(barH)} re S');
  // Metre figures at 0 / mid / end.
  String fig(double m) => m == m.roundToDouble() ? m.round().toString() : _n(m);
  cs.writeln('BT /F1 8 Tf 0 0 0 rg '
      '${_n(x0 - 2)} ${_n(baseY - 10)} Td (${_pdfText('0')}) Tj ET');
  cs.writeln('BT /F1 8 Tf 0 0 0 rg '
      '${_n(centerX - 4)} ${_n(baseY - 10)} Td '
      '(${_pdfText('${fig(bestM / 2)} m')}) Tj ET');
  cs.writeln('BT /F1 8 Tf 0 0 0 rg '
      '${_n(x0 + barLen - 4)} ${_n(baseY - 10)} Td '
      '(${_pdfText('${fig(bestM)} m')}) Tj ET');
  return cs.toString();
}

/// A NORTH arrow at [cx]/[cy] of radius [r], rotated by
/// [DrawingChrome.northAngleRad] (clockwise from page-up). Drawn black with an
/// 'N' at the tip.
String pdfNorthArrow(
  DrawingChrome chrome, {
  required double cx,
  required double cy,
  double r = 16,
}) {
  // Page space is y-up, so "up" is +y. A clockwise bearing rotates the tip the
  // engineering way; on a y-up page that is a negative mathematical rotation.
  final a = -chrome.northAngleRad;
  ({double x, double y}) rot(double dx, double dy) {
    final ca = math.cos(a), sa = math.sin(a);
    return (x: cx + dx * ca - dy * sa, y: cy + dx * sa + dy * ca);
  }

  final tip = rot(0, r); // north tip
  final tail = rot(0, -r);
  final left = rot(-r * 0.45, -r * 0.2);
  final right = rot(r * 0.45, -r * 0.2);

  final cs = StringBuffer();
  cs.writeln('0 0 0 RG 0 0 0 rg ${pdfLineWidthOp(kLwBranchMm)}');
  // Shaft.
  cs.writeln('${_n(tail.x)} ${_n(tail.y)} m ${_n(tip.x)} ${_n(tip.y)} l S');
  // Arrowhead (filled triangle at the tip).
  cs.writeln('${_n(tip.x)} ${_n(tip.y)} m '
      '${_n(left.x)} ${_n(left.y)} l '
      '${_n(right.x)} ${_n(right.y)} l f');
  // 'N' just beyond the tip.
  final label = rot(0, r + 7);
  cs.writeln('BT /F1 9 Tf 0 0 0 rg '
      '${_n(label.x - 3)} ${_n(label.y - 3)} Td (${_pdfText('N')}) Tj ET');
  return cs.toString();
}

/// Consultant-draft round H (2026-11-28) — the DXF twin of [pdfNorthArrow]:
/// the same shaft, filled head (an R12 SOLID) and 'N' at ([cx], [cy]) of
/// radius [r] in a y-up world, rotated by [DrawingChrome.northAngleRad], on
/// [layer] with the 'N' at text height [textH]. A sheet whose PDF draws the
/// arrow writes this so its DXF carries it too.
String dxfNorthArrowEntities(
  DrawingChrome chrome, {
  required double cx,
  required double cy,
  required double r,
  required double textH,
  required String layer,
}) {
  final a = -chrome.northAngleRad;
  final ca = math.cos(a), sa = math.sin(a);
  (double, double) rot(double dx, double dy) =>
      (cx + dx * ca - dy * sa, cy + dx * sa + dy * ca);
  final tip = rot(0, r), tail = rot(0, -r);
  final left = rot(-r * 0.45, -r * 0.2), right = rot(r * 0.45, -r * 0.2);
  final label = rot(0, r + 7 * r / 16);
  final b = StringBuffer();
  _g(b, 0, 'LINE');
  _g(b, 8, layer);
  _g(b, 10, tail.$1);
  _g(b, 20, tail.$2);
  _g(b, 11, tip.$1);
  _g(b, 21, tip.$2);
  _g(b, 0, 'SOLID');
  _g(b, 8, layer);
  for (final (k, p) in [(0, tip), (1, left), (2, right), (3, right)]) {
    _g(b, 10 + k, p.$1);
    _g(b, 20 + k, p.$2);
  }
  _g(b, 0, 'TEXT');
  _g(b, 8, layer);
  _g(b, 10, label.$1 - 3 * r / 16);
  _g(b, 20, label.$2 - 3 * r / 16);
  _g(b, 40, textH);
  _g(b, 1, 'N');
  return b.toString();
}

// ── DXF chrome (entity fragments, world space y-up) ─────────────────────────

void _g(StringBuffer b, int code, Object value) {
  b.writeln(code);
  b.writeln(value is String ? dxfText(value) : value);
}

/// DXF chrome entities (legend / scale / north / title) placed near the
/// drawing's [minX]/[maxY] corner in world units, each on its own layer so a
/// CAD user can toggle them. [unit] scales the chrome to the drawing extent so
/// it reads at the model's size (pass ~ drawing span / 40). Returns '' when the
/// chrome is empty.
String dxfChrome(
  DrawingChrome chrome, {
  required double minX,
  required double minY,
  required double maxX,
  required double maxY,
}) {
  if (chrome.isEmpty) return '';
  final b = StringBuffer();
  final spanX = (maxX - minX).abs();
  final spanY = (maxY - minY).abs();
  final span = math.max(math.max(spanX, spanY), 1.0);
  final u = span / 40.0; // chrome unit
  final txt = u * 1.6; // text height

  // Title / revision / sheet block — TEXT on layer 'title', top-left in DXF
  // (DXF y-up, so the on-screen top is the larger world Y after negation; here
  // we place above the drawing at maxY-equivalent). World Y of these exports is
  // negated screen-Y, so "above the drawing" is the LEAST-negative end (minY
  // here is the most negative). We anchor near (minX, maxY).
  final titleLines = <String>[
    if (chrome.drawingNumber != null) chrome.drawingNumber!,
    if (chrome.revisionNumber != null) chrome.revisionNumber!,
    if (chrome.sheetCounter != null)
      DrawingStrings(chrome.language)
          .note(DwgText.sheetLine, {'c': chrome.sheetCounter!}),
  ];
  var ty = maxY + u * 3;
  for (final line in titleLines) {
    _g(b, 0, 'TEXT');
    _g(b, 8, 'title');
    _g(b, 10, minX);
    _g(b, 20, ty);
    _g(b, 40, txt);
    _g(b, 1, _dxfText(line));
    ty += txt * 1.6;
  }

  // Legend — a short LINE swatch + TEXT name per service, layer 'legend',
  // stacked below the drawing's bottom-left.
  var ly = minY - u * 3;
  for (final s in chrome.legendServices) {
    _g(b, 0, 'LINE');
    _g(b, 8, 'legend');
    _g(b, 10, minX);
    _g(b, 20, ly);
    _g(b, 11, minX + u * 3);
    _g(b, 21, ly);
    _g(b, 0, 'TEXT');
    _g(b, 8, 'legend');
    _g(b, 10, minX + u * 3.6);
    _g(b, 20, ly - txt / 2);
    _g(b, 40, txt);
    _g(b, 1, _dxfText(chrome.legendServiceText(s)));
    ly -= txt * 2.0;
  }
  // Round 33 — the sheet notes under the swatch rows.
  for (final t in chrome.legendNotes) {
    _g(b, 0, 'TEXT');
    _g(b, 8, 'legend');
    _g(b, 10, minX);
    _g(b, 20, ly - txt / 2);
    _g(b, 40, txt * 0.8);
    _g(b, 1, _dxfText(t));
    ly -= txt * 1.8;
  }

  // Scale bar — a divided LWPOLYLINE-free LINE bar on layer 'scale', under the
  // legend block.
  final sbY = ly - u * 2;
  final sbLen = u * 12;
  _g(b, 0, 'LINE');
  _g(b, 8, 'scale');
  _g(b, 10, minX);
  _g(b, 20, sbY);
  _g(b, 11, minX + sbLen);
  _g(b, 21, sbY);
  for (var i = 0; i <= 4; i++) {
    final x = minX + sbLen * i / 4;
    _g(b, 0, 'LINE');
    _g(b, 8, 'scale');
    _g(b, 10, x);
    _g(b, 20, sbY);
    _g(b, 11, x);
    _g(b, 21, sbY + (i.isEven ? u : u / 2));
  }
  _g(b, 0, 'TEXT');
  _g(b, 8, 'scale');
  _g(b, 10, minX);
  _g(b, 20, sbY - txt * 1.4);
  _g(b, 40, txt);
  _g(
      b,
      1,
      _dxfText(
          '${DrawingStrings(chrome.language).titleBlockLabel(DwgText.tbScale)}'
          '${chrome.scaleBarLabel != null ? '  ${chrome.scaleBarLabel}' : ''}'));

  // North arrow — a LINE shaft + an 'N' on layer 'north', at the drawing's
  // bottom-RIGHT, rotated by the bearing. World Y is y-up here.
  final nx = maxX + u * 3;
  final ny = minY - u * 3;
  final r = u * 2.5;
  final a = -chrome.northAngleRad; // clockwise bearing on a y-up plane
  final ca = math.cos(a), sa = math.sin(a);
  final tipX = nx + (0 * ca - r * sa);
  final tipY = ny + (0 * sa + r * ca);
  final tailX = nx - (0 * ca - r * sa);
  final tailY = ny - (0 * sa + r * ca);
  _g(b, 0, 'LINE');
  _g(b, 8, 'north');
  _g(b, 10, tailX);
  _g(b, 20, tailY);
  _g(b, 11, tipX);
  _g(b, 21, tipY);
  _g(b, 0, 'TEXT');
  _g(b, 8, 'north');
  _g(b, 10, tipX);
  _g(b, 20, tipY + txt / 2);
  _g(b, 40, txt);
  _g(b, 1, 'N');

  return b.toString();
}

/// Round 14 (drafting-visual-5) — the professional plan DXF's chrome layers,
/// in the G-ANNO-* namespace the rest of the issued set uses (the legacy
/// 'title' / 'legend' / 'scale' / 'north' names stay on the uncalibrated
/// legacy path only).
const kDxfLayerLegend = 'G-ANNO-LEGN';
const kDxfLayerScale = 'G-ANNO-SCAL';
const kDxfLayerNorth = 'G-ANNO-NRTH';

/// Round 14 (drafting-visual-5) — the CALIBRATED plan DXF's chrome, sized in
/// PAPER millimetres × [unitsPerPaperMm] (the plotted-scale denominator for a
/// millimetre model) so it reads at the same size as the PDF beside it:
///  * a LEGEND (bottom-left) and an HONEST graphic SCALE BAR whose length is a
///    real-metre ladder rung (the PDF's own choice at that 1 : N) with
///    `0` / `X/2 m` / `X m` figures and the `1 : N` text — the legacy bar was
///    always 30 % of the drawing span with only 'SCALE' printed, so a CAD user
///    measuring it got a meaningless length;
///  * a NORTH arrow (top-right);
///  * the SHARED ISO title block ([dxfTitleBlock]: PROJECT / TITLE / DWG NO /
///    REV / SCALE / DATE / DRAWN / CHECKED / APPROVED / SHEET) below the
///    extent, bottom-right — the plan DXF used to carry only its number and
///    sheet counter, the one CAD deliverable a checker could not identify.
/// All on the G-ANNO-* layers. With [plotDenominator] null (no ladder scale
/// fits) no bar is drawn and the SCALE row reads `NTS`. Returns '' for an
/// empty chrome.
String dxfPlanChrome(
  DrawingChrome chrome, {
  required double minX,
  required double minY,
  required double maxX,
  required double maxY,
  required double unitsPerPaperMm,
  required int? plotDenominator,
  required String projectName,
  String paperLabel = 'A3',
  String? scaleRowOverride,
  bool inlineCodes = false,
}) {
  if (chrome.isEmpty) return '';
  final b = StringBuffer();
  final u = unitsPerPaperMm;
  final txt = kMinPlotTextMm * u;
  void line(String layer, double ax, double ay, double bx, double by,
      {String? linetype}) {
    _g(b, 0, 'LINE');
    _g(b, 8, layer);
    if (linetype != null) _g(b, 6, linetype);
    _g(b, 10, ax);
    _g(b, 20, ay);
    _g(b, 11, bx);
    _g(b, 21, by);
  }

  void text(String layer, double x, double y, double h, String t) {
    _g(b, 0, 'TEXT');
    _g(b, 8, layer);
    _g(b, 10, x);
    _g(b, 20, y);
    _g(b, 40, h);
    _g(b, 1, _dxfText(t));
  }

  // Legend — bottom-left, below the extent, one swatch row per service.
  var ly = minY - 12 * u;
  if (chrome.legendServices.isNotEmpty ||
      chrome.legendNotes.isNotEmpty ||
      chrome.legendSymbolRowCount > 0) {
    text(kDxfLayerLegend, minX, ly, txt, chrome.legendHeading);
    ly -= 7 * u;
    for (final svc in chrome.legendServices) {
      final lt =
          dxfLinetypeFor(svc) == 'CONTINUOUS' ? null : dxfLinetypeFor(svc);
      if (!inlineCodes) {
        line(kDxfLayerLegend, minX, ly + txt / 2, minX + 12 * u, ly + txt / 2,
            // Round 17 — the swatch in the service's own linetype (declared
            // by [dxfTablesSection]); CONTINUOUS stays the layer default.
            linetype: lt);
      } else {
        // Consultant-draft round C — the 12 mm swatch (the PDF's 34 pt
        // inline column) shows the service code in a gap, the PDF's text.
        final sw = 12 * u;
        final gap = legendInlineCodeGapPt(svc) * (25.4 / 72) * u;
        final g0 = minX + (sw - gap) / 2, g1 = g0 + gap;
        line(kDxfLayerLegend, minX, ly + txt / 2, g0, ly + txt / 2,
            linetype: lt);
        line(kDxfLayerLegend, g1, ly + txt / 2, minX + sw, ly + txt / 2,
            linetype: lt);
        final ch = kLegendInlineCodePt * (25.4 / 72) * u;
        final code = riserServiceCode(svc);
        text(kDxfLayerLegend, minX + sw / 2 - helveticaTextWidth(code, ch) / 2,
            ly + txt / 2 - 0.36 * ch, ch, code);
      }
      text(kDxfLayerLegend, minX + 15 * u, ly, txt,
          chrome.legendServiceText(svc));
      ly -= 6 * u;
    }
    // Round 34 — the symbol key: each glyph (the plan-symbol library, one
    // geometry with the body) beside its label.
    for (var si = 0; si < chrome.legendSymbolRowCount; si++) {
      final sym = chrome.legendSymbolGlyph(si);
      final cy = ly + txt / 2;
      final g = 5 * u;
      // Consultant-draft round I — the row names its table symbol
      // (`999 LEGEND <key>`, pre-check SY1) and draws its primitives.
      _g(b, 999, dxfLegendComment(sym));
      for (final pr
          in symbolSldPrims(sym, cx: minX + 6 * u, cy: cy, size: g)) {
        switch (pr) {
          case final SldLine l:
            line(kDxfLayerLegend, l.x1, 2 * cy - l.y1, l.x2, 2 * cy - l.y2);
          case final SldCircle cc:
            _g(b, 0, 'CIRCLE');
            _g(b, 8, kDxfLayerLegend);
            _g(b, 10, cc.cx);
            _g(b, 20, 2 * cy - cc.cy);
            _g(b, 40, cc.r);
          case SldRect():
          case SldLabel():
            break; // never produced by the plan-symbol library
        }
      }
      text(kDxfLayerLegend, minX + 15 * u, ly, txt,
          chrome.legendSymbolRowText(si));
      ly -= 6 * u;
    }
    // Round 33 — the sheet notes under the swatch rows (PDF == DXF text).
    for (final t in chrome.printedLegendNotes) {
      text(kDxfLayerLegend, minX, ly, txt * 0.8, t);
      ly -= 5 * u;
    }
    ly -= 4 * u;
  }

  // Honest scale bar — a real-metre rung (the PDF's own pick at 1 : N).
  final n = plotDenominator;
  if (n != null && n > 0) {
    // Paper points per real metre at 1 : N (the PDF helper's basis).
    final ptPerM = 1000 / n * 72 / 25.4;
    final m = _pdfScaleBarMetres(ptPerM);
    final barLen = m * 1000; // model millimetres
    final barH = 1.5 * u;
    final y0 = ly - barH;
    line(kDxfLayerScale, minX, y0, minX + barLen, y0);
    line(kDxfLayerScale, minX, y0 + barH, minX + barLen, y0 + barH);
    for (var i = 0; i <= 4; i++) {
      final x = minX + barLen * i / 4;
      line(kDxfLayerScale, x, y0, x, y0 + barH);
    }
    final fy = y0 - txt * 1.5;
    text(kDxfLayerScale, minX, fy, txt, '0');
    text(kDxfLayerScale, minX + barLen / 2, fy, txt, planScaleBarFigure(m / 2));
    text(kDxfLayerScale, minX + barLen, fy, txt, planScaleBarFigure(m));
    text(kDxfLayerScale, minX + barLen + 6 * u, y0, txt, '1 : $n');
  }

  // North arrow — top-right, beyond the extent.
  final nx = maxX + 14 * u;
  final ny = maxY - 10 * u;
  final r = 8 * u;
  final a = -chrome.northAngleRad;
  final ca = math.cos(a), sa = math.sin(a);
  final tipX = nx - r * sa, tipY = ny + r * ca;
  final tailX = nx + r * sa, tailY = ny - r * ca;
  line(kDxfLayerNorth, tailX, tailY, tipX, tipY);
  text(kDxfLayerNorth, tipX, tipY + txt / 2, txt, 'N');

  // The shared ISO title block, hung below the extent at the right.
  // Drawing-review D6 — the SAME scale row the plan PDF stamps
  // (`1 : N @ A3`), so the two formats of one sheet agree.
  final scaleRow = scaleRowOverride ?? titleBlockScaleText(n, paperLabel);
  final rows = titleBlockRows(chrome, projectName, scaleRow);
  if (rows.isNotEmpty) {
    final unit = txt / 1.2; // dxfTitleBlock: value text = unit × 1.2
    // Consultant-draft round A — the block's printed LINES (a wrapped
    // ADDRESS adds one) plus its revision table, so the table above the
    // block still sits below the drawing extent.
    final blockH =
        (_dxfTitleBlockLines(rows).length + _dxfRevisionLineCount(chrome)) *
            unit *
            1.2 *
            2.4;
    final top = minY - 12 * u;
    b.write(dxfTitleBlock(chrome,
        minX: minX,
        minY: top - blockH,
        maxX: maxX,
        maxY: maxY,
        projectName: projectName,
        scaleTextOverride: scaleRow,
        unit: unit));
  }
  return b.toString();
}

/// DXF group-1 text must avoid the control chars that would break the ASCII
/// stream; keep it to printable ASCII.
String _dxfText(String raw) => dxfText(raw);

/// Round 27 — Helvetica's CAP height per em (0.718). DXF TEXT group 40 is the
/// cap height, while the PDF writers print an em; a DXF label meant to match a
/// PDF label of em E is written at E x this.
const double kHelveticaCapHeightEm = 0.718;

/// The ONE code-page-safe encoder for every DXF string value (drafting-5). An
/// R12 DXF is read in the ANSI code page, so a raw UTF-8 `·` (C2 B7) displays
/// as `Â·` in AutoCAD; every writer routes its string group values through
/// here so the output is pure printable ASCII (no byte > 0x7E) while carrying
/// the same information as the PDF:
///   `·` (U+00B7)  → `%%183` (drawing-review D6: the AutoCAD `%%nnn`
///                   character-code escape — the ANSI_1252 middle dot, so the
///                   DXF prints the SAME separator as the PDF instead of `-`)
///   `Ø` / `ø`     → `%%c` (the AutoCAD diameter control code)
///   `°`           → `%%d` (the AutoCAD degree control code)
///   `²` / `³`     → `2` / `3`
///   anything else outside printable ASCII → `?`.
/// Printable-ASCII input is returned unchanged (byte-identical).
String dxfText(String raw) {
  var ascii = true;
  for (final c in raw.codeUnits) {
    if (c < 0x20 || c > 0x7e) {
      ascii = false;
      break;
    }
  }
  if (ascii) return raw;
  final b = StringBuffer();
  for (final code in raw.runes) {
    switch (code) {
      case 0xB7:
        b.write('%%183');
      case 0xD8 || 0xF8:
        b.write('%%c');
      case 0xB0:
        b.write('%%d');
      case 0xB2:
        b.write('2');
      case 0xB3:
        b.write('3');
      default:
        b.writeCharCode((code >= 0x20 && code <= 0x7e) ? code : 0x3f);
    }
  }
  return b.toString();
}

// ── Shared service tables (drafting-office CAD conventions) ─────────────────
//
// These are draughting *style* choices — CAD layer names, ACI colours, and
// line-types a drafter expects on an issued sheet — NOT engineering values, so
// they carry no `// VERIFY` flag. They mirror `serviceChromeColor`'s placement
// so a caller can key layer/colour/line-type/dash off one switch each.

/// Standard AIA-flavoured CAD LAYER name per service (discipline-prefixed:
/// P- plumbing, M- mechanical, F- fire).
String dxfLayerNameFor(ServiceType s) => switch (s) {
      ServiceType.coldWater => 'P-DOM-CWS',
      ServiceType.hotWater => 'P-DOM-HWS',
      ServiceType.drainage => 'P-SAN-PIPE',
      ServiceType.vent => 'P-SAN-VENT',
      ServiceType.rainwater => 'P-STM-PIPE',
      ServiceType.duct => 'M-HVAC-SUPP',
      ServiceType.returnAir => 'M-HVAC-RETN',
      ServiceType.exhaust => 'M-HVAC-EXHS',
      ServiceType.fireSprinkler => 'F-SPR-PIPE',
      ServiceType.fireHydrant => 'F-HYD-PIPE',
    };

/// DXF annotation-text layer (labels/legend text).
const kDxfLayerAnno = 'G-ANNO-TEXT';

/// DXF sheet-frame / title-block layer.
const kDxfLayerFrame = 'G-ANNO-TTLB';

/// DXF dimension layer (setting-out tie dimensions — extension lines, the
/// offset dimension line, its oblique ticks and the figure), ACI 8 grey.
const kDxfLayerDims = 'G-ANNO-DIMS';

/// Nearest-ACI colour index per service, in the SAME hue family as the canvas
/// `serviceChromeColor` (the single truth, E2). ACI base palette: 1 red,
/// 2 yellow, 3 green, 4 cyan, 5 blue, 6 magenta, 7 white, 8 grey; the extended
/// index 150 is azure (~210°). Cold water reads blue, hot water orange,
/// rainwater cyan, sprinkler red, hydrant a darker red; the three air services
/// now match the canvas — supply air its lavender/violet (6), return air its
/// steel-blue (150 azure, distinct from cold-water 5), exhaust its slate-grey (8).
int serviceAciColorFor(ServiceType s) => switch (s) {
      ServiceType.coldWater => 5, // blue      (#1E4FC4 deep cobalt, E3)
      ServiceType.hotWater => 30, // orange    (#E5673A)
      ServiceType.drainage => 34, // brown     (#8A6D3B)
      ServiceType.vent => 3, // green/teal (#2BB6A3)
      ServiceType.rainwater => 4, // cyan      (#3AA0E5)
      ServiceType.duct => 6, // violet    (#8A7BD8 supply-air lavender)
      ServiceType.returnAir =>
        150, // azure  (#6F8FC0 steel-blue, distinct from 5)
      ServiceType.exhaust => 8, // grey      (#5B6470 slate)
      ServiceType.fireSprinkler => 1, // red       (#D93838)
      ServiceType.fireHydrant => 12, // dark red  (#B02525)
    };

/// PDF dash pattern (on/off run lengths in points) per service, or null for a
/// solid line. Vent + return air read DASHED; sprinkler + hydrant dash-dot.
List<double>? serviceDashPatternPdf(ServiceType s) => switch (s) {
      ServiceType.vent || ServiceType.returnAir => const [6, 4],
      ServiceType.fireSprinkler || ServiceType.fireHydrant => const [
          10,
          3,
          2,
          3
        ],
      _ => null,
    };

/// Round 24 — the PAPER length of one dash on the issued PDF (the 6 pt dash
/// of [serviceDashPatternPdf]'s DASHED pattern, 6 × 25.4 / 72 mm).
const double kPlotDashPaperMm = 6 * 25.4 / 72;

/// The model length of one dash in the shared LTYPE table ([dxfTablesSection]
/// DASHED / DASHDOT: 12 drawing units).
const double kDxfLtypeDashUnits = 12.0;

/// Round 24 — the `$LTSCALE` a millimetre-model DXF needs so its 12-unit
/// LTYPE dash plots at the PDF's paper dash ([kPlotDashPaperMm]):
/// `12 × LTSCALE / N = 2.117 mm` ⇒ `LTSCALE = N × 2.117 / 12`, where
/// [modelMmPerPaperMm] is the plotted-scale denominator N (model mm per paper
/// mm). Without it AutoCAD's LTSCALE 1 plots a 12 mm MODEL dash at 1:100 as
/// 0.12 mm — vent / return air / sprinkler / grid lines read solid.
double dxfLtScaleFor(double modelMmPerPaperMm) =>
    modelMmPerPaperMm * kPlotDashPaperMm / kDxfLtypeDashUnits;

/// DXF line-type name per service, consistent with [serviceDashPatternPdf].
String dxfLinetypeFor(ServiceType s) => switch (s) {
      ServiceType.vent || ServiceType.returnAir => 'DASHED',
      ServiceType.fireSprinkler || ServiceType.fireHydrant => 'DASHDOT',
      _ => 'CONTINUOUS',
    };

/// A complete DXF R12 `TABLES` section: the three line-types
/// (CONTINUOUS / DASHED / DASHDOT) plus one LAYER record per [layers] triple
/// `(name, aciColor, linetype)`. Emit this before the `ENTITIES` section so a
/// CAD app resolves each entity's layer colour + line-type.
String dxfTablesSection({required List<(String, int, String)> layers}) {
  final b = StringBuffer();
  _g(b, 0, 'SECTION');
  _g(b, 2, 'TABLES');

  // LTYPE table.
  _g(b, 0, 'TABLE');
  _g(b, 2, 'LTYPE');
  _g(b, 70, 3);
  // CONTINUOUS — a solid line (no dash elements).
  _g(b, 0, 'LTYPE');
  _g(b, 2, 'CONTINUOUS');
  _g(b, 70, 0);
  _g(b, 3, 'Solid line');
  _g(b, 72, 65);
  _g(b, 73, 0);
  _g(b, 40, '0.0');
  // DASHED — dash 12, gap 6 (total 18).
  _g(b, 0, 'LTYPE');
  _g(b, 2, 'DASHED');
  _g(b, 70, 0);
  _g(b, 3, 'Dashed __ __ __');
  _g(b, 72, 65);
  _g(b, 73, 2);
  _g(b, 40, '18.0');
  _g(b, 49, '12.0');
  _g(b, 49, '-6.0');
  // DASHDOT — dash 12, gap 4, dot, gap 4 (total 20).
  _g(b, 0, 'LTYPE');
  _g(b, 2, 'DASHDOT');
  _g(b, 70, 0);
  _g(b, 3, 'Dash dot _ . _ .');
  _g(b, 72, 65);
  _g(b, 73, 4);
  _g(b, 40, '20.0');
  _g(b, 49, '12.0');
  _g(b, 49, '-4.0');
  _g(b, 49, '0.0');
  _g(b, 49, '-4.0');
  _g(b, 0, 'ENDTAB');

  // LAYER table.
  _g(b, 0, 'TABLE');
  _g(b, 2, 'LAYER');
  _g(b, 70, layers.length);
  for (final (name, color, linetype) in layers) {
    _g(b, 0, 'LAYER');
    _g(b, 2, name);
    _g(b, 70, 0);
    _g(b, 62, color);
    _g(b, 6, linetype);
  }
  _g(b, 0, 'ENDTAB');

  _g(b, 0, 'ENDSEC');
  return b.toString();
}

/// Convenience [dxfTablesSection] wrapper: builds the LAYER list for a set of
/// [services] (deduped) via [dxfLayerNameFor] / [serviceAciColorFor] /
/// [dxfLinetypeFor], plus the ANNO + FRAME layers (colour 7, CONTINUOUS).
String dxfTablesForServices(Iterable<ServiceType> services) {
  final layers = <(String, int, String)>[
    for (final s in services.toSet())
      (dxfLayerNameFor(s), serviceAciColorFor(s), dxfLinetypeFor(s)),
    (kDxfLayerAnno, 7, 'CONTINUOUS'),
    (kDxfLayerFrame, 7, 'CONTINUOUS'),
  ];
  return dxfTablesSection(layers: layers);
}

/// The DXF sibling of [pdfTitleBlock]: the same filtered [titleBlockRows]
/// rendered as LINEs + TEXT on [kDxfLayerFrame], anchored to the bottom-RIGHT
/// of the [minX]/[minY]/[maxX]/[maxY] extent (DXF world, y-up). [unit]
/// overrides the extent-derived sizing unit (value text = 1.2 × unit). Returns
/// '' when no row has a value.
///
/// Consultant-draft round A — a wrapped value ([titleBlockValueLines]) prints
/// one TEXT per line (no rule between them), and the revision table
/// ([titleBlockRevisionRows]) sits directly above the block at its width,
/// one row per printed line: the PDF's strings, in CAD.
String dxfTitleBlock(
  DrawingChrome chrome, {
  required double minX,
  required double minY,
  required double maxX,
  required double maxY,
  required String projectName,
  String? scaleTextOverride,
  double? unit,
}) {
  final rows = titleBlockRows(chrome, projectName, scaleTextOverride);
  if (rows.isEmpty) return '';
  final b = StringBuffer();

  final spanX = (maxX - minX).abs();
  final spanY = (maxY - minY).abs();
  final span = math.max(math.max(spanX, spanY), 1.0);
  // Sizing unit: scales to the drawing extent, unless the caller sizes the
  // block in paper millimetres (Round 14 — the calibrated plan DXF).
  final u = unit ?? span / 40.0;
  final txt = u * 1.2; // value text height
  final rowH = txt * 2.4;
  // Consultant-draft round F — the block in the PDF's proportions: the
  // value text's EM (group 40 is the cap height) plays the PDF's 8 pt, so
  // the block, label cell and value cell are the PDF's widths at that
  // drawing-units-per-point ratio, and every line wrapped for the PDF cell
  // ([titleBlockValueLines], [titleBlockRevisionRows]) fits the DXF cell.
  final k = txt / kHelveticaCapHeightEm / kTitleBlockValuePt;
  final blockW = kPdfTitleBlockWidth * k;
  final labelW = kTitleBlockLabelCellW * k;
  final valueCellW = kTitleBlockValueCellW * k;
  // A line still wider than its cell (an unwrapped long TITLE) is written
  // smaller, never past the block's right rule; the string is unchanged.
  double fitH(String s, double h, double cellW) {
    final wEm = helveticaTextWidth(s, h / kHelveticaCapHeightEm);
    return wEm > cellW ? h * cellW / wEm : h;
  }

  final lines = _dxfTitleBlockLines(rows);
  final height = lines.length * rowH;
  final x0 = maxX - blockW; // right edge at maxX
  final yBottom = minY; // bottom at minY

  void line(double ax, double ay, double bx, double by) {
    _g(b, 0, 'LINE');
    _g(b, 8, kDxfLayerFrame);
    _g(b, 10, ax);
    _g(b, 20, ay);
    _g(b, 11, bx);
    _g(b, 21, by);
  }

  void text(double tx, double ty, double h, String s) {
    _g(b, 0, 'TEXT');
    _g(b, 8, kDxfLayerFrame);
    _g(b, 10, tx);
    _g(b, 20, ty);
    _g(b, 40, h);
    _g(b, 1, _dxfText(s));
  }

  // Outer box.
  line(x0, yBottom, x0 + blockW, yBottom);
  line(x0 + blockW, yBottom, x0 + blockW, yBottom + height);
  line(x0 + blockW, yBottom + height, x0, yBottom + height);
  line(x0, yBottom + height, x0, yBottom);
  // Full-height label/value divider.
  line(x0 + labelW, yBottom, x0 + labelW, yBottom + height);
  // Rows top-to-bottom.
  for (var i = 0; i < lines.length; i++) {
    final (label, value, first) = lines[i];
    final rowTop = yBottom + height - i * rowH;
    final rowBot = rowTop - rowH;
    if (i > 0 && first) line(x0, rowTop, x0 + blockW, rowTop);
    final ty = rowBot + txt * 0.5;
    if (first) {
      text(x0 + 3 * k, ty, txt * 0.7,
          titleBlockLabelText(label, chrome.language));
    }
    // A blank sign-off cell (N20) stays a ruled cell — the label + rules draw,
    // the empty value TEXT is omitted.
    if (value.trim().isNotEmpty) {
      text(x0 + labelW + 4 * k, ty, fitH(value, txt, valueCellW), value);
    }
  }

  // The revision table above the block, one row per printed line.
  final rev = titleBlockRevisionRows(chrome);
  if (rev.isNotEmpty) {
    final tLines = _dxfRevisionLineCount(chrome);
    final tBot = yBottom + height;
    final tTop = tBot + tLines * rowH;
    final xDate = x0 + blockW * kTitleBlockRevColW / kPdfTitleBlockWidth;
    final xDesc = x0 +
        blockW *
            (kTitleBlockRevColW + kTitleBlockRevDateColW) /
            kPdfTitleBlockWidth;
    line(x0, tTop, x0 + blockW, tTop);
    line(x0, tBot, x0, tTop);
    line(x0 + blockW, tBot, x0 + blockW, tTop);
    line(xDate, tBot, xDate, tTop);
    line(xDesc, tBot, xDesc, tTop);
    var rowTop = tTop;
    for (var i = 0; i < rev.length; i++) {
      final r = rev[i];
      if (i > 0) line(x0, rowTop, x0 + blockW, rowTop);
      final h = i == 0 ? txt * 0.7 : txt * 0.8;
      final ty = rowTop - rowH + txt * 0.5;
      final pad = 3 * k;
      if (r.rev.isNotEmpty) {
        text(x0 + pad, ty, fitH(r.rev, h, xDate - x0 - 2 * pad), r.rev);
      }
      if (r.date.isNotEmpty) {
        text(xDate + pad, ty, fitH(r.date, h, xDesc - xDate - 2 * pad),
            r.date);
      }
      for (var j = 0; j < r.description.length; j++) {
        final d = r.description[j];
        if (d.trim().isEmpty) continue;
        text(xDesc + pad, ty - j * rowH,
            fitH(d, h, x0 + blockW - xDesc - 2 * pad), d);
      }
      rowTop -= r.description.length * rowH;
    }
  }
  return b.toString();
}

/// The printed LINES of [rows]: one `(label, text, firstLineOfRow)` per line
/// of each row's [titleBlockValueLines] (a blank sign-off value is one line).
List<(String, String, bool)> _dxfTitleBlockLines(List<(String, String)> rows) =>
    [
      for (final (label, value) in rows)
        ...() {
          final vl = titleBlockValueLines(label, value);
          return [
            for (var k = 0; k < vl.length; k++) (label, vl[k], k == 0),
          ];
        }(),
    ];

/// Printed lines of [chrome]'s revision table (header included); 0 when no
/// revision is recorded.
int _dxfRevisionLineCount(DrawingChrome chrome) =>
    titleBlockRevisionRows(chrome).fold(0, (a, r) => a + r.description.length);

/// Consultant-draft round A — the title block of a DXF FRAME writer that
/// prints PROJECT and TITLE in its own header cells (the single-line frame,
/// the electrical layout frame): the shared [titleBlockRows] without those
/// two, value-gated (those frames never drew a blank sign-off cell), one
/// `(label, line)` per printed line (a continuation line has label `''`).
/// [scaleText] is the SCALE row (the caller's, never blank).
List<(String, String)> dxfFrameTitleRows(DrawingChrome? chrome,
    {required String scaleText}) {
  if (chrome == null || chrome.isEmpty) return const [];
  final rows = titleBlockRows(chrome, '', scaleText);
  return [
    for (final (label, value) in rows)
      if (label != 'PROJECT' && label != 'TITLE' && value.trim().isNotEmpty)
        ...() {
          final vl = titleBlockValueLines(label, value);
          return [
            for (var k = 0; k < vl.length; k++)
              (
                k == 0
                    ? titleBlockLabelText(label, chrome.language)
                    : '',
                vl[k]
              ),
          ];
        }(),
  ];
}

/// Consultant-draft round A — the revision table of a DXF frame writer as
/// printed lines `(rev, date, description line)` (the header first; a
/// description's continuation line has blank rev / date). Empty ⇒ no table.
List<(String, String, String)> dxfFrameRevisionLines(DrawingChrome? chrome) {
  if (chrome == null) return const [];
  return [
    for (final r in titleBlockRevisionRows(chrome))
      for (var k = 0; k < r.description.length; k++)
        (k == 0 ? r.rev : '', k == 0 ? r.date : '', r.description[k]),
  ];
}

// ── True plotted scale (A3) + line-weight bands (A6) + label discipline (A7) ─
//
// Like the service tables above, these are draughting *style* conventions —
// standard plot scales, ISO-128-flavoured pen-weight bands, and label layout —
// NOT engineering values, so they carry no `// VERIFY` flag.

/// The standard plotted-scale ladder (denominators of `1 : N`) the plan PDF
/// exporters snap their auto-fit to — a drawing is only ever issued at one of
/// these, never at an arbitrary ratio an engineer could mis-scale from.
const kPlanScaleLadder = <int>[20, 50, 100, 200, 250, 500, 1000];

/// The outcome of snapping a raw auto-fit to a standard plotted scale — the
/// shared A3 helper both plan PDF exporters use so they snap identically.
class PlottedScale {
  /// The (possibly re-fitted) sheet scale to draw at.
  final double scale;

  /// The title-block SCALE row text — `NTS` when uncalibrated or too large for
  /// the ladder, else `1 : N @ <paper>` naming the ACTUAL paper.
  final String scaleRow;

  /// Points-per-metre at the snapped scale, or null when NTS (so the honest
  /// divided scale bar is drawn only when a real ratio exists).
  final double? pointsPerMeter;

  const PlottedScale(this.scale, this.scaleRow, this.pointsPerMeter);
}

/// A3 true plotted scale: snap [rawScale] (the auto-fit) to the nearest
/// standard rung of [kPlanScaleLadder] whose denominator is >= the raw fit's
/// (so the drawing never draws larger than the honest snap), given the sheet
/// calibration [metersPerPixel]. Returns the raw fit at `NTS` when
/// uncalibrated, when there is no content, or when the plan is too large even
/// for 1:1000. [paperLabel] names the ACTUAL paper in the snapped-scale text
/// (`1 : N @ A2`). [minDenominator] (Round 14) floors the snapped `1 : N` for a
/// set plotted at one shared scale; null ⇒ byte-identical. Pure — shared
/// verbatim by `networkToPdf` / `planToPdf`.
/// Round N-6 — the issued [ladder] ([kIssuedPlanScaleLadder]) carries the
/// local-practice 1 : 150 rung (not ISO 5455); the default legacy ladder
/// does not.
PlottedScale snapPlottedScale({
  required double rawScale,
  required double? metersPerPixel,
  required bool hasContent,
  required String paperLabel,
  int? minDenominator,
  List<int> ladder = kPlanScaleLadder,
}) {
  var scale = rawScale;
  if (metersPerPixel != null && metersPerPixel > 0 && hasContent) {
    const mmPerPoint = 25.4 / 72; // PDF points → paper millimetres
    // The raw fit's plotted-scale denominator: real-world mm per paper mm.
    // Round 14 (drafting-visual-7) — a PROJECT-level [minDenominator] floors
    // it, so every plan of one submittal shares the same 1 : N (never draws
    // larger than the shared scale; a sheet that needs more room still snaps
    // up on its own).
    final rawN = math.max(metersPerPixel * 1000 / (scale * mmPerPoint),
        (minDenominator ?? 0).toDouble());
    int? snappedN;
    for (final n in ladder) {
      if (n >= rawN - 1e-9) {
        snappedN = n;
        break;
      }
    }
    if (snappedN != null) {
      // Re-fit at the snapped scale — a denominator >= the raw fit's, so the
      // drawing never draws larger than the honest snap.
      scale = metersPerPixel * 1000 / (snappedN * mmPerPoint);
      return PlottedScale(scale, titleBlockScaleText(snappedN, paperLabel),
          scale / metersPerPixel);
    }
    // else: too large even for 1:1000 — keep the honest auto-fit, stay NTS.
  }
  return PlottedScale(scale, titleBlockScaleText(null, paperLabel), null);
}

/// The plotted text height (paper millimetres) a calibrated DXF plan writes
/// its annotation at: ISO 3098's 2.5 mm minimum. A DXF TEXT height is the
/// capital height, so this is 2.5 mm capitals on paper (drafting-6).
const double kMinPlotTextMm = kLetterAnnotationMm;

/// The paper-millimetre drawing area of an A3 plan sheet: the page less the
/// 40 pt frame margins, and less a 160 pt strip for the title block (the
/// typical height of the [pdfTitleBlock] the plan PDFs reserve) on the height.
const double _kA3PlanAvailWmm = (1190.55 - 2 * 40) * 25.4 / 72;
const double _kA3PlanAvailHmm = (841.89 - 2 * 40 - 160) * 25.4 / 72;

/// The standard plotted-scale denominator ([kPlanScaleLadder]) a plan whose
/// world extent is [spanXmm] × [spanYmm] millimetres plots at on A3: the
/// smallest rung that fits the extent into the A3 drawing area, the same
/// snapping rule [snapPlottedScale] applies to the plan PDF. Null when the
/// extent is empty or too large even for 1:1000 (then no honest scale exists).
/// Pure.
int? a3PlottedScaleDenominatorFor(double spanXmm, double spanYmm) {
  if (!(spanXmm > 0 || spanYmm > 0)) return null;
  final rawN = math.max(spanXmm / _kA3PlanAvailWmm, spanYmm / _kA3PlanAvailHmm);
  for (final n in kPlanScaleLadder) {
    if (n >= rawN - 1e-9) return n;
  }
  return null;
}

/// The A6 stroke band (0 small / 1 medium / 2 large) for a sized element —
/// consultant-draft round B reads it only as "band >= 1 => main class"
/// (`planLineClassFor`); the pen widths live in `line_weights.dart`.
/// Pipes band on DN — small <= 50, medium <= 150; ducts on their largest
/// cross dimension — small <= 250 mm, medium <= 500 mm.
int strokeBandFor({required double sizeMm, required bool isDuct}) {
  final (double small, double medium) = isDuct ? (250, 500) : (50, 150);
  if (sizeMm <= small) return 0;
  if (sizeMm <= medium) return 1;
  return 2;
}

/// An axis-aligned box occupied by an already-placed label, in the output
/// space (y-up), for the A7 greedy collision pass.
typedef LabelBox = ({double minX, double minY, double maxX, double maxY});

/// A resolved A7 edge-label placement: the text anchor (the baseline START —
/// the left end of the rotated baseline) plus the rotation in degrees
/// counter-clockwise in the y-up output space — feed a PDF `Tm` matrix
/// (cos/sin) or a DXF TEXT group 50 directly.
class EdgeLabelPlacement {
  final double x;
  final double y;
  final double angleDeg;
  const EdgeLabelPlacement(
      {required this.x, required this.y, required this.angleDeg});
}

bool _boxesOverlap(LabelBox a, LabelBox b) =>
    a.minX < b.maxX && b.minX < a.maxX && a.minY < b.maxY && b.minY < a.maxY;

/// Round L fix 2 (2026-11-28) — the angular tolerance (radians) of the
/// upright-text rule: a bearing within this of +-90 deg is VERTICAL and reads
/// bottom-to-top, whichever side of vertical its rounding noise falls on.
const double kUprightAngleTolRad = 1e-6;

/// A7 label discipline: place [text] along the edge (ax,ay)→(bx,by) in the
/// y-up output space, rotated to the edge bearing (flipped 180 deg past +-90
/// so it never reads upside-down; an exactly-vertical run reads bottom-to-top,
/// the drafting convention), offset perpendicular by 0.7 × [textSize] on the
/// consistent upper side of the line. Greedy collision pass against [placed]:
/// on overlap try the lower side, then slide to the quarter point (upper then
/// lower), else return null — the label is DROPPED rather than overprinting.
/// A successful placement appends its box to [placed]. Text width is
/// estimated as chars × size × 0.55 (the Helvetica average). Pure and
/// deterministic.
EdgeLabelPlacement? placeEdgeLabel({
  required double ax,
  required double ay,
  required double bx,
  required double by,
  required String text,
  required double textSize,
  required List<LabelBox> placed,
}) {
  final dx = bx - ax, dy = by - ay;
  var angle = (dx == 0 && dy == 0) ? 0.0 : math.atan2(dy, dx);
  // Flip past +-90 deg so the text reads upright (exactly -90 flips to +90).
  // Round L fix 2 — within [kUprightAngleTolRad] of vertical counts as
  // vertical (reads bottom-to-top): a leg whose ends differ by rounding
  // noise in x must not flip to read downward.
  if (angle > math.pi / 2 + kUprightAngleTolRad ||
      angle <= -math.pi / 2 + kUprightAngleTolRad) {
    angle += angle > 0 ? -math.pi : math.pi;
  }
  final ca = math.cos(angle), sa = math.sin(angle);
  final w = text.length * textSize * 0.55;

  // Candidate (anchor point along the edge, side) pairs in greedy order:
  // midpoint upper, midpoint lower, quarter-point upper, quarter-point lower.
  final anchors = <(double, double)>[
    ((ax + bx) / 2, (ay + by) / 2),
    (ax + dx * 0.25, ay + dy * 0.25),
  ];
  for (final (cx, cy) in anchors) {
    for (final side in const [1, -1]) {
      // Perpendicular baseline displacement: the text box rises [textSize]
      // above its baseline, so the lower side backs off by the box height too
      // (both sides then clear the line by ~0.7 × size).
      final d = side == 1 ? 0.7 * textSize : -(0.7 * textSize + textSize);
      // Baseline centre = anchor + d × the upper-perpendicular (-sin, cos);
      // anchor (baseline start) = half the width back along the bearing.
      final x0 = cx - sa * d - ca * w / 2;
      final y0 = cy + ca * d - sa * w / 2;
      // Axis-aligned bounds of the rotated w × textSize text rect.
      final xs = [
        x0,
        x0 + ca * w,
        x0 - sa * textSize,
        x0 + ca * w - sa * textSize
      ];
      final ys = [
        y0,
        y0 + sa * w,
        y0 + ca * textSize,
        y0 + sa * w + ca * textSize
      ];
      final box = (
        minX: xs.reduce(math.min),
        minY: ys.reduce(math.min),
        maxX: xs.reduce(math.max),
        maxY: ys.reduce(math.max),
      );
      if (placed.any((p) => _boxesOverlap(p, box))) continue;
      placed.add(box);
      return EdgeLabelPlacement(x: x0, y: y0, angleDeg: angle * 180 / math.pi);
    }
  }
  return null;
}

// ── A1 floor-plan UNDERLAY (printed beneath the exported network) ───────────
//
// The plan exporters historically drew the network floating on white — the
// sheet's PDF raster and parsed `DxfDrawing` both exist in the product but
// never reached an export (CAD-OUTPUT-UX-REVIEW A1). The underlay is OPT-IN
// like the chrome: a null underlay keeps every exporter byte-identical.

/// DXF layer the re-emitted floor-plan underlay entities live on, so a CAD
/// user can toggle/lock the background plan independently of the MEP work.
const kDxfLayerUnderlay = 'G-ANNO-UNDR';

/// ACI colour for the underlay layer/entities — 8 (grey), the CAD convention
/// for background/reference linework.
const kDxfUnderlayAci = 8;

/// The floor-plan substrate to print BENEATH an exported network — either the
/// already-parsed vector [DxfDrawing] (a DXF-backed sheet) or a pre-rendered,
/// pre-faded raster (a PDF-backed sheet). Both carry the sheet's content-frame
/// size in SHEET PIXELS — the same frame the drawn nodes' x/y live in — so the
/// exporters map the underlay through their own fitted transform and it lands
/// exactly under the network.
sealed class PlanUnderlay {
  const PlanUnderlay();

  /// The sheet content-frame width in sheet pixels (`Sheet.sizePx`).
  double get sheetWidthPx;

  /// The sheet content-frame height in sheet pixels (`Sheet.sizePx`).
  double get sheetHeightPx;
}

/// The VECTOR underlay: a parsed [DxfDrawing] plus the sheet-pixel frame it is
/// uniformly fitted into. The fit REPRODUCES the canvas one
/// (`dxf_import.dxfContentSize` + `dxf_sheet_page._DxfPainter`): world
/// coordinates (y-up) are scaled by [worldToSheetScale] and Y-flipped into the
/// y-down sheet-pixel frame, so the underlay lands in the SAME frame as the
/// drawn nodes.
class VectorPlanUnderlay extends PlanUnderlay {
  final DxfDrawing drawing;
  @override
  final double sheetWidthPx;
  @override
  final double sheetHeightPx;

  /// Round 24 — the world frame the sheet was NORMALISED from at import
  /// (`Sheet.dxfFrame`). A plan revised in place keeps that mapping, so the
  /// underlay stays registered with the drawn nodes and the calibration;
  /// null ⇒ the live drawing bounds (legacy sheets, byte-identical).
  final DxfBounds? frame;

  const VectorPlanUnderlay({
    required this.drawing,
    required this.sheetWidthPx,
    required this.sheetHeightPx,
    this.frame,
  });

  /// The world bounds the fit maps from: [frame] when known, else the live
  /// drawing bounds.
  DxfBounds get mappingBounds => frame ?? drawing.bounds;

  /// The uniform DXF-world → sheet-pixel scale — the canvas rule verbatim:
  /// width ratio when the bounds width is non-degenerate, else the height
  /// ratio, else 1 (a degenerate drawing maps 1:1).
  double get worldToSheetScale {
    final b = mappingBounds;
    final kx = b.width > 1e-9 ? sheetWidthPx / b.width : 0.0;
    final ky = b.height > 1e-9 ? sheetHeightPx / b.height : 0.0;
    if (kx != 0.0) return kx;
    return ky != 0.0 ? ky : 1.0;
  }

  /// DXF world (x, y — y-up) → sheet pixels (y-down):
  /// `x' = (x − minX)·k`, `y' = (maxY − y)·k` — the exact map the canvas
  /// paints the DXF background with.
  (double, double) toSheetPx(double x, double y) {
    final b = mappingBounds;
    final k = worldToSheetScale;
    return ((x - b.minX) * k, (b.maxY - y) * k);
  }
}

/// The RASTER underlay: pre-rendered RGB8 pixel rows covering the FULL sheet
/// frame `[0, sheetWidthPx] × [0, sheetHeightPx]`, row 0 = the sheet TOP
/// (matching a PDF image XObject's row order). The app pre-fades the pixels
/// toward white before handing them over — the engine embeds them verbatim.
class RasterPlanUnderlay extends PlanUnderlay {
  /// Raw RGB rows, 3 bytes per pixel, row-major from the top —
  /// `pixelWidth × pixelHeight × 3` bytes.
  final Uint8List rgbPixels;
  final int pixelWidth;
  final int pixelHeight;
  @override
  final double sheetWidthPx;
  @override
  final double sheetHeightPx;

  const RasterPlanUnderlay({
    required this.rgbPixels,
    required this.pixelWidth,
    required this.pixelHeight,
    required this.sheetWidthPx,
    required this.sheetHeightPx,
  }) : assert(rgbPixels.length == pixelWidth * pixelHeight * 3,
            'rgbPixels must be width × height × 3 bytes of RGB8');
}

/// A stroked PDF bezier circle (the exporters' own 4-arc kappa construction).
void _pdfCircleOps(StringBuffer cs, double cx, double cy, double r) {
  const k = 0.5523;
  cs.writeln('${_n(cx + r)} ${_n(cy)} m');
  cs.writeln('${_n(cx + r)} ${_n(cy + k * r)} ${_n(cx + k * r)} ${_n(cy + r)} '
      '${_n(cx)} ${_n(cy + r)} c');
  cs.writeln('${_n(cx - k * r)} ${_n(cy + r)} ${_n(cx - r)} ${_n(cy + k * r)} '
      '${_n(cx - r)} ${_n(cy)} c');
  cs.writeln('${_n(cx - r)} ${_n(cy - k * r)} ${_n(cx - k * r)} ${_n(cy - r)} '
      '${_n(cx)} ${_n(cy - r)} c');
  cs.writeln('${_n(cx + k * r)} ${_n(cy - r)} ${_n(cx + r)} ${_n(cy - k * r)} '
      '${_n(cx + r)} ${_n(cy)} c');
  cs.writeln('S');
}

/// The underlay ink: 25 % grey at the BACKGROUND pen ([kLwBackgroundMm],
/// 0.13 mm = 0.37 pt; consultant-draft round D) — unmistakably background, so
/// the coloured network strokes always read on top (a draughting *style*
/// choice, not an engineering value). The DXF twin plots it on
/// [kDxfLayerUnderlay] at the same 0.13 mm (`dxfLayerLineweightMm`).
const double kUnderlayGrey = 0.75;
const double _kUnderlayGrey = kUnderlayGrey;
final double kUnderlayStrokePt = lwPt(kLwBackgroundMm);
final double _kUnderlayStrokeW = kUnderlayStrokePt;

/// Consultant-draft round F — a KNOCKOUT region: a convex quad (four
/// corners in order, the exporter's output frame) the screened background
/// is cut away under, so a pipe-key table, a tag or a callout never reads
/// struck through by a background line.
typedef PlanKnockout = List<(double, double)>;

({double minX, double minY, double maxX, double maxY}) _knockBounds(
    PlanKnockout q) {
  var x0 = double.infinity, y0 = double.infinity;
  var x1 = -double.infinity, y1 = -double.infinity;
  for (final (x, y) in q) {
    x0 = math.min(x0, x);
    y0 = math.min(y0, y);
    x1 = math.max(x1, x);
    y1 = math.max(y1, y);
  }
  return (minX: x0, minY: y0, maxX: x1, maxY: y1);
}

/// The parts of segment ([x1],[y1])–([x2],[y2]) OUTSIDE every convex quad of
/// [knockouts] (a Cyrus–Beck clip per quad, the inside intervals merged).
/// A segment touching none comes back whole. Pure.
List<(double, double, double, double)> clipSegmentOutsideKnockouts(
    double x1, double y1, double x2, double y2, List<PlanKnockout> knockouts) {
  final dx = x2 - x1, dy = y2 - y1;
  final inside = <(double, double)>[];
  for (final q in knockouts) {
    final b = _knockBounds(q);
    if (math.max(x1, x2) < b.minX ||
        math.min(x1, x2) > b.maxX ||
        math.max(y1, y2) < b.minY ||
        math.min(y1, y2) > b.maxY) {
      continue;
    }
    // Orientation of the quad (signed area) so each edge normal points in.
    var area = 0.0;
    for (var i = 0; i < q.length; i++) {
      final (ax, ay) = q[i];
      final (bx, by) = q[(i + 1) % q.length];
      area += ax * by - bx * ay;
    }
    final sgn = area >= 0 ? 1.0 : -1.0;
    var tE = 0.0, tL = 1.0;
    var empty = false;
    for (var i = 0; i < q.length && !empty; i++) {
      final (ax, ay) = q[i];
      final (bx, by) = q[(i + 1) % q.length];
      // Inward normal of edge a→b.
      final nx = -(by - ay) * sgn, ny = (bx - ax) * sgn;
      final num = nx * (x1 - ax) + ny * (y1 - ay);
      final den = nx * dx + ny * dy;
      if (den.abs() < 1e-12) {
        if (num < 0) empty = true;
      } else {
        final t = -num / den;
        if (den > 0) {
          tE = math.max(tE, t);
        } else {
          tL = math.min(tL, t);
        }
        if (tE > tL) empty = true;
      }
    }
    if (!empty && tL - tE > 1e-9) inside.add((tE, tL));
  }
  if (inside.isEmpty) return [(x1, y1, x2, y2)];
  inside.sort((a, b) => a.$1.compareTo(b.$1));
  final out = <(double, double, double, double)>[];
  var t = 0.0;
  for (final (a, b) in inside) {
    if (a > t + 1e-9) {
      out.add((x1 + dx * t, y1 + dy * t, x1 + dx * a, y1 + dy * a));
    }
    t = math.max(t, b);
  }
  if (t < 1 - 1e-9) out.add((x1 + dx * t, y1 + dy * t, x2, y2));
  return out;
}

/// Does the box [b] overlap any knockout's bounds?
bool _touchesKnockout(({double minX, double minY, double maxX, double maxY}) b,
    List<PlanKnockout> knockouts) {
  for (final q in knockouts) {
    final k = _knockBounds(q);
    if (b.minX <= k.maxX &&
        k.minX <= b.maxX &&
        b.minY <= k.maxY &&
        k.minY <= b.maxY) {
      return true;
    }
  }
  return false;
}

/// Sample points of a full circle (for a knocked-out circle).
const int _kKnockoutCircleSteps = 48;

/// PDF content-stream ops stroking [u]'s DXF linework as the pale-grey
/// underlay — an exporter writes this FIRST so every network stroke, label and
/// chrome overprints it. [tx]/[ty] are the exporter's own sheet-pixel → page
/// transform (y-flip included); [pageScale] its sheet-px → page-points factor,
/// used for radii. Arcs are flattened to short chords (the underlay is a
/// display background, never survey data — same simplification the canvas
/// makes for polyline bulges).
String pdfVectorUnderlayOps(
  VectorPlanUnderlay u, {
  required double Function(double x) tx,
  required double Function(double y) ty,
  required double pageScale,
  List<PlanKnockout> knockouts = const [],
}) {
  final cs = StringBuffer();
  cs.writeln('${_n(_kUnderlayGrey)} ${_n(_kUnderlayGrey)} '
      '${_n(_kUnderlayGrey)} RG');
  cs.writeln('${_n(_kUnderlayStrokeW)} w');
  final k = u.worldToSheetScale;
  (double, double) map(double x, double y) {
    final (sx, sy) = u.toSheetPx(x, y);
    return (tx(sx), ty(sy));
  }

  // Consultant-draft round F — a path that touches a knockout is stroked as
  // its clipped segments; every other path is written exactly as before.
  bool knocked(List<(double, double)> pts) {
    if (knockouts.isEmpty || pts.isEmpty) return false;
    var x0 = double.infinity, y0 = double.infinity;
    var x1 = -double.infinity, y1 = -double.infinity;
    for (final (x, y) in pts) {
      x0 = math.min(x0, x);
      y0 = math.min(y0, y);
      x1 = math.max(x1, x);
      y1 = math.max(y1, y);
    }
    return _touchesKnockout((minX: x0, minY: y0, maxX: x1, maxY: y1), knockouts);
  }

  void strokeClipped(List<(double, double)> pts) {
    for (var i = 0; i + 1 < pts.length; i++) {
      final (ax, ay) = pts[i];
      final (bx, by) = pts[i + 1];
      for (final (px, py, qx, qy)
          in clipSegmentOutsideKnockouts(ax, ay, bx, by, knockouts)) {
        cs.writeln('${_n(px)} ${_n(py)} m ${_n(qx)} ${_n(qy)} l S');
      }
    }
  }

  for (final pl in u.drawing.polylines) {
    if (pl.points.length < 2) continue;
    final mapped = [for (final p in pl.points) map(p.x, p.y)];
    if (knocked(mapped)) {
      strokeClipped([...mapped, if (pl.closed) mapped.first]);
      continue;
    }
    final (x0, y0) = map(pl.points.first.x, pl.points.first.y);
    cs.write('${_n(x0)} ${_n(y0)} m');
    for (var i = 1; i < pl.points.length; i++) {
      final (x, y) = map(pl.points[i].x, pl.points[i].y);
      cs.write(' ${_n(x)} ${_n(y)} l');
    }
    cs.writeln(pl.closed ? ' h S' : ' S');
  }
  for (final c in u.drawing.circles) {
    final (cx, cy) = map(c.center.x, c.center.y);
    final r = c.radius * k * pageScale;
    if (knockouts.isNotEmpty &&
        _touchesKnockout(
            (minX: cx - r, minY: cy - r, maxX: cx + r, maxY: cy + r),
            knockouts)) {
      strokeClipped([
        for (var i = 0; i <= _kKnockoutCircleSteps; i++)
          (
            cx + r * math.cos(2 * math.pi * i / _kKnockoutCircleSteps),
            cy + r * math.sin(2 * math.pi * i / _kKnockoutCircleSteps)
          ),
      ]);
      continue;
    }
    _pdfCircleOps(cs, cx, cy, r);
  }
  for (final a in u.drawing.arcs) {
    // Sample the CCW sweep in world space and map each point — the sheet-px
    // Y-flip and the page fit both ride the shared map, so no angle algebra.
    var sweep = a.endDeg - a.startDeg;
    while (sweep <= 0) {
      sweep += 360;
    }
    final steps = math.max(4, (sweep / 12).ceil());
    final pts = <(double, double)>[
      for (var i = 0; i <= steps; i++)
        map(
            a.center.x +
                a.radius * math.cos((a.startDeg + sweep * i / steps) * math.pi / 180),
            a.center.y +
                a.radius * math.sin((a.startDeg + sweep * i / steps) * math.pi / 180)),
    ];
    if (knocked(pts)) {
      strokeClipped(pts);
      continue;
    }
    for (var i = 0; i < pts.length; i++) {
      final (x, y) = pts[i];
      cs.write(i == 0 ? '${_n(x)} ${_n(y)} m' : ' ${_n(x)} ${_n(y)} l');
    }
    cs.writeln(' S');
  }
  return cs.toString();
}

/// The content-stream ops painting the raster underlay image `/Im1` into its
/// fitted page rect ([x]/[y] = the rect's BOTTOM-LEFT in points). A PDF image
/// fills the unit square with pixel row 0 at the TOP, matching the raster's
/// top-down sheet rows — so a plain scale-to-rect `cm` places it upright.
String pdfRasterUnderlayOps({
  required double x,
  required double y,
  required double w,
  required double h,
}) =>
    'q ${_n(w)} 0 0 ${_n(h)} ${_n(x)} ${_n(y)} cm /Im1 Do Q\n';

/// The complete PDF object BODY (dict + stream) for a raster underlay's
/// FlateDecode `/Image` XObject — the raw RGB8 rows zlib-deflated (`dart:io`'s
/// [zlib] produces exactly the zlib-wrapped DEFLATE that `/FlateDecode`
/// decodes). Returned as raw BYTES because the deflated stream is binary,
/// unlike the exporters' latin1-text objects; the exporter writes it between
/// its own `N 0 obj` / `endobj` markers and names it `/Im1` in the page
/// resources.
List<int> pdfRasterUnderlayObject(RasterPlanUnderlay u) {
  final deflated = zlib.encode(u.rgbPixels);
  final head = '<< /Type /XObject /Subtype /Image '
      '/Width ${u.pixelWidth} /Height ${u.pixelHeight} '
      '/ColorSpace /DeviceRGB /BitsPerComponent 8 /Filter /FlateDecode '
      '/Length ${deflated.length} >>\nstream\n';
  return [...latin1.encode(head), ...deflated, ...latin1.encode('\nendstream')];
}

/// Re-emit [u]'s parsed DXF primitives as underlay ENTITIES on
/// [kDxfLayerUnderlay] — LINEs per polyline segment (mirroring what `parseDxf`
/// yields for LINE/LWPOLYLINE/POLYLINE), plus native CIRCLE/ARC — transformed
/// into the export's world frame. [unitsPerSheetPx] is 1 for the legacy
/// pixel-space document and `mmPerPx` for the professional millimetre one.
///
/// The net map is `X = (x − minX)·k`, `Y = (y − maxY)·k` (sheet pixels are
/// y-DOWN and the DXF export negates Y back to y-up) — a pure translate +
/// uniform scale of the source geometry, so ARC angles and sweeps carry over
/// UNCHANGED. Each entity carries group 62 = [kDxfUnderlayAci] so the underlay
/// reads grey even in the legacy document, which has no LAYER table.
String dxfUnderlayEntities(
  VectorPlanUnderlay u, {
  double unitsPerSheetPx = 1.0,
  List<PlanKnockout> knockouts = const [],
}) {
  final b = StringBuffer();
  final bnd = u.mappingBounds;
  final k = u.worldToSheetScale * unitsPerSheetPx;
  (double, double) map(double x, double y) =>
      ((x - bnd.minX) * k, (y - bnd.maxY) * k);

  void head(String type) {
    _g(b, 0, type);
    _g(b, 8, kDxfLayerUnderlay);
    _g(b, 62, kDxfUnderlayAci);
  }

  void rawLine(double x1, double y1, double x2, double y2) {
    head('LINE');
    _g(b, 10, x1);
    _g(b, 20, y1);
    _g(b, 11, x2);
    _g(b, 21, y2);
  }

  // Consultant-draft round F — the PDF's knockouts: a segment is written as
  // its parts outside them (a whole segment when it touches none).
  void clippedLine(double x1, double y1, double x2, double y2) {
    if (knockouts.isEmpty) return rawLine(x1, y1, x2, y2);
    for (final (px, py, qx, qy)
        in clipSegmentOutsideKnockouts(x1, y1, x2, y2, knockouts)) {
      rawLine(px, py, qx, qy);
    }
  }

  void line(DxfPoint p1, DxfPoint p2) {
    final (x1, y1) = map(p1.x, p1.y);
    final (x2, y2) = map(p2.x, p2.y);
    clippedLine(x1, y1, x2, y2);
  }

  // A circle / arc touching a knockout is written as clipped LINE chords
  // (the PDF's sampling); every other one stays a native CIRCLE / ARC.
  bool touches(double cx, double cy, double r) =>
      knockouts.isNotEmpty &&
      _touchesKnockout(
          (minX: cx - r, minY: cy - r, maxX: cx + r, maxY: cy + r), knockouts);
  void chords(double cx, double cy, double r, double startDeg, double sweep,
      int steps) {
    for (var i = 0; i < steps; i++) {
      final a0 = (startDeg + sweep * i / steps) * math.pi / 180;
      final a1 = (startDeg + sweep * (i + 1) / steps) * math.pi / 180;
      clippedLine(cx + r * math.cos(a0), cy + r * math.sin(a0),
          cx + r * math.cos(a1), cy + r * math.sin(a1));
    }
  }

  for (final pl in u.drawing.polylines) {
    final pts = pl.points;
    for (var i = 0; i + 1 < pts.length; i++) {
      line(pts[i], pts[i + 1]);
    }
    if (pl.closed && pts.length > 2) line(pts.last, pts.first);
  }
  for (final c in u.drawing.circles) {
    final (cx, cy) = map(c.center.x, c.center.y);
    if (touches(cx, cy, c.radius * k)) {
      chords(cx, cy, c.radius * k, 0, 360, _kKnockoutCircleSteps);
      continue;
    }
    head('CIRCLE');
    _g(b, 10, cx);
    _g(b, 20, cy);
    _g(b, 40, c.radius * k);
  }
  for (final a in u.drawing.arcs) {
    final (cx, cy) = map(a.center.x, a.center.y);
    if (touches(cx, cy, a.radius * k)) {
      var sweep = a.endDeg - a.startDeg;
      while (sweep <= 0) {
        sweep += 360;
      }
      chords(cx, cy, a.radius * k, a.startDeg, sweep,
          math.max(4, (sweep / 12).ceil()));
      continue;
    }
    head('ARC');
    _g(b, 10, cx);
    _g(b, 20, cy);
    _g(b, 40, a.radius * k);
    _g(b, 50, a.startDeg);
    _g(b, 51, a.endDeg);
  }
  return b.toString();
}

// ── Shared plan-PDF plumbing (fit bounds + document assembly) ───────────────
//
// The two plan PDF exporters (`pdf_export` / `plan_pdf_export`) share an
// identical fit-bounds accumulation and an identical single-page object /
// cross-reference assembly. They live here as pure helpers so the two stay in
// lockstep; extraction is byte-identical (no output change).

/// Consultant-draft round H — the sheet-pixel box a VECTOR [underlay]
/// actually draws: its drawing's bounds mapped through
/// [VectorPlanUnderlay.toSheetPx] and clamped to the sheet frame. Null for a
/// raster underlay (it covers the whole frame) or an empty / degenerate
/// drawing. Pure.
LabelBox? planUnderlayDrawnBoundsPx(PlanUnderlay underlay) {
  if (underlay is! VectorPlanUnderlay) return null;
  final b = underlay.drawing.bounds;
  if (!(b.width > 0 || b.height > 0)) return null;
  final (ax, ay) = underlay.toSheetPx(b.minX, b.minY);
  final (cx, cy) = underlay.toSheetPx(b.maxX, b.maxY);
  final w = underlay.sheetWidthPx, h = underlay.sheetHeightPx;
  final x0 = math.max(0.0, math.min(ax, cx)), x1 = math.min(w, math.max(ax, cx));
  final y0 = math.max(0.0, math.min(ay, cy)), y1 = math.min(h, math.max(ay, cy));
  if (!(x1 > x0 || y1 > y0)) return null;
  return (minX: x0, minY: y0, maxX: x1, maxY: y1);
}

/// The screen-pixel fit bounds for the [sheetId]/[floorIndex] slice of [net]
/// plus any [underlay] frame — the exact accumulation both plan exporters use.
/// Runs contribute both endpoints only when both are on the floor; risers
/// contribute whichever endpoint is on the floor. An underlay joins the fit at
/// `[0, sheetWidthPx] × [0, sheetHeightPx]`. [hasContent] is false when nothing
/// was drawable; the returned min/max then carry the `(0,0)–(1,1)` fallback the
/// exporters draw the (title-only) empty page into.
({double minX, double minY, double maxX, double maxY, bool hasContent})
    planFitBounds(
  Network net,
  String sheetId,
  int floorIndex,
  PlanUnderlay? underlay, {
  bool underlayDrawnExtent = false,
}) {
  bool onFloor(NetNode n) => n.sheetId == sheetId && n.floorIndex == floorIndex;
  var minX = double.infinity, minY = double.infinity;
  var maxX = -double.infinity, maxY = -double.infinity;
  void include(NetNode n) {
    minX = math.min(minX, n.x);
    minY = math.min(minY, n.y);
    maxX = math.max(maxX, n.x);
    maxY = math.max(maxY, n.y);
  }

  for (final e in net.edges) {
    final a = net.nodeById(e.fromId);
    final c = net.nodeById(e.toId);
    if (a == null || c == null) continue;
    if (e.kind == EdgeKind.run) {
      if (onFloor(a) && onFloor(c)) {
        include(a);
        include(c);
      }
    } else {
      if (onFloor(a)) include(a);
      if (onFloor(c)) include(c);
    }
  }
  // Round 10 (mech-drawing-props-2) — the exporters draw EVERY node on the
  // floor (a placed-but-unpiped pump / tank is a normal mid-design state), so
  // every on-floor node joins the fit: an unconnected one used to print off
  // the page on an underlay-less sheet.
  for (final n in net.nodes) {
    if (onFloor(n)) include(n);
  }

  if (underlay != null) {
    final drawn = underlayDrawnExtent ? planUnderlayDrawnBoundsPx(underlay) : null;
    if (drawn != null) {
      // Consultant-draft round H — a vector background joins the fit by
      // what it DRAWS (clamped to its sheet frame), not by the frame: an
      // architectural plan drawn in a corner of its sheet no longer leaves
      // the issued drawing small in the viewport.
      minX = math.min(minX, drawn.minX);
      minY = math.min(minY, drawn.minY);
      maxX = math.max(maxX, drawn.maxX);
      maxY = math.max(maxY, drawn.maxY);
    } else {
      minX = math.min(minX, 0);
      minY = math.min(minY, 0);
      maxX = math.max(maxX, underlay.sheetWidthPx);
      maxY = math.max(maxY, underlay.sheetHeightPx);
    }
  }

  final hasContent = minX.isFinite;
  if (!hasContent) {
    minX = 0;
    minY = 0;
    maxX = 1;
    maxY = 1;
  }
  return (
    minX: minX,
    minY: minY,
    maxX: maxX,
    maxY: maxY,
    hasContent: hasContent
  );
}

/// Assemble the finished single-page plan PDF from its already-built content
/// stream — the byte-accurate object list + cross-reference table both plan
/// exporters share. [content] is the page content stream; [pageW]/[pageH] set
/// the `/MediaBox`; a non-null [raster] adds the FlateDecode image XObject
/// (object 6) referenced from the page resources. Byte-identical to the inline
/// assembly it replaces.
Uint8List assemblePlanPdfDocument({
  required String content,
  required double pageW,
  required double pageH,
  RasterPlanUnderlay? raster,
}) {
  final contentLen = latin1.encode(content).length;
  final objects = <Object>[
    '<< /Type /Catalog /Pages 2 0 R >>',
    '<< /Type /Pages /Kids [3 0 R] /Count 1 >>',
    '<< /Type /Page /Parent 2 0 R '
        '/MediaBox [0 0 ${_n(pageW)} ${_n(pageH)}] '
        '/Resources << /Font << /F1 5 0 R >> '
        '${raster != null ? '/XObject << /Im1 6 0 R >> ' : ''}'
        '>> /Contents 4 0 R >>',
    '<< /Length $contentLen >>\nstream\n$content\nendstream',
    // WinAnsi so the Latin-1 bytes `_pdfText` emits (U+00B7 middle dot, degree,
    // super-2/3, O-stroke, plus-minus) render as their real glyph, not `?`.
    '<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica '
        '/Encoding /WinAnsiEncoding >>',
    if (raster != null) pdfRasterUnderlayObject(raster),
  ];

  final out = BytesBuilder();
  void w(String s) => out.add(latin1.encode(s));
  w('%PDF-1.4\n');
  w('%âãÏÓ\n'); // binary marker
  final offsets = <int>[];
  for (var i = 0; i < objects.length; i++) {
    offsets.add(out.length);
    w('${i + 1} 0 obj\n');
    final o = objects[i];
    if (o is String) {
      w(o);
    } else {
      out.add(o as List<int>); // the binary image object
    }
    w('\nendobj\n');
  }
  final xref = out.length;
  w('xref\n0 ${objects.length + 1}\n');
  w('0000000000 65535 f \n');
  for (final off in offsets) {
    w('${off.toString().padLeft(10, '0')} 00000 n \n');
  }
  w('trailer\n<< /Size ${objects.length + 1} /Root 1 0 R >>\n');
  w('startxref\n$xref\n%%EOF\n');
  return out.toBytes();
}

/// Drawing review F8 follow-up (2026-11-13) — the width (in em of the printed
/// size) a single-line LEGEND row may run before it wraps. The PDF legend box
/// is 240 pt wide (228 pt of text at 7.5 pt = 30.4 em); the DXF box is sized
/// from the same figure, so both formats wrap every entry at the same words.
const double kSldLegendWrapEm = 30.0;

/// One SLD legend entry as printed lines: `CODE  -  meaning` word-wrapped to
/// [maxEm] (Helvetica, em units), the continuation lines hanging at
/// [indentEm] (the width of the `CODE  -  ` lead, capped at a third of the
/// box so a long code still leaves room for the meaning). A single word
/// wider than the box stays whole on its own line (never split). Pure.
({List<String> lines, double indentEm}) sldLegendEntryLines(SldLegendEntry e,
    {double maxEm = kSldLegendWrapEm}) {
  final lead = '${e.code}  -  ';
  final indentEm = math.min(helveticaTextWidth(lead, 1), maxEm / 3);
  final words = e.meaning.split(' ').where((w) => w.isNotEmpty).toList();
  final lines = <String>[];
  var cur = lead.trimRight();
  var curMax = maxEm;
  var first = true;
  for (final w in words) {
    final cand = first ? '$lead$w' : (cur.isEmpty ? w : '$cur $w');
    if (!first && cur.isNotEmpty && helveticaTextWidth(cand, 1) > curMax) {
      lines.add(cur);
      cur = w;
      curMax = maxEm - indentEm;
    } else if (first &&
        helveticaTextWidth(cand, 1) > curMax &&
        helveticaTextWidth(lead, 1) < curMax) {
      // the first word itself does not fit beside the lead: wrap it under.
      lines.add(lead.trimRight());
      cur = w;
      curMax = maxEm - indentEm;
    } else {
      cur = cand;
    }
    first = false;
  }
  if (cur.isNotEmpty || lines.isEmpty) lines.add(cur);
  return (lines: lines, indentEm: indentEm);
}

/// The number of printed legend lines [legend] takes after wrapping.
int sldLegendLineCount(List<SldLegendEntry> legend,
        {double maxEm = kSldLegendWrapEm}) =>
    legend.fold(
        0, (n, e) => n + sldLegendEntryLines(e, maxEm: maxEm).lines.length);
