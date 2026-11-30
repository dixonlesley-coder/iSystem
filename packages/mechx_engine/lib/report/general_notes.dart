/// Consultant-draft round J (2026-11-28) — the G-004 GENERAL NOTES sheet
/// ("CATATAN UMUM / GENERAL NOTES").
///
/// Numbered notes grouped by discipline — a GENERAL group, then one group per
/// discipline the set draws (plumbing, drainage, fire, HVAC, electrical), then
/// the engineer's own PROJECT notes. The default notes come from ONE pure
/// table ([kDefaultGeneralNoteTable], Indonesian + English, printed through the
/// drawing language like every note: bilingual prints Indonesian). They state
/// drafting and coordination conventions only, never an unverified
/// engineering number (no hanger spacing, test pressure, slope, ...).
///
/// Long lists paginate ([buildGeneralNotesPages]): two columns per sheet,
/// every note word-wrapped to its column in measured Helvetica, a note never
/// split, a group heading never left at a column foot (it carries at least
/// [kReportTableMinCarryRows] notes, or the whole group when shorter), a
/// continued group re-headed `(LANJUTAN)` / `(CONT.)`, and every page of a
/// multi-page set headed `LEMBAR i DARI n` / `SHEET i OF n`.
///
/// Pure Dart, no Flutter. Presentation only.
library;

import '../network/network.dart' show Network, ServiceType;
import 'drawing_chrome.dart' show helveticaTextWidth;
import 'drawing_strings.dart';
import 'report_pdf.dart' show kReportTableMinCarryRows;
import 'sld_sheet.dart';

/// The note groups, in print order.
enum GeneralNoteGroup {
  general(DwgText.gnGroupGeneral),
  plumbing(DwgText.gnGroupPlumbing),
  drainage(DwgText.gnGroupDrainage),
  fire(DwgText.gnGroupFire),
  hvac(DwgText.gnGroupHvac),
  electrical(DwgText.gnGroupElectrical),
  project(DwgText.gnGroupProject);

  const GeneralNoteGroup(this.key);

  /// Round N-5 — the group heading's drawing-string key.
  final DwgText key;

  /// The group heading (Indonesian, English).
  String get id => kDrawingText[key]!.$1;
  String get en => kDrawingText[key]!.$2;
}

/// The default notes, (Indonesian, English) per group. `{legend}` is the
/// legend sheet's drawing number (G-003). Conventions only — see the library
/// note for the numbered notes deliberately left out. Round N-5 — the ONE
/// source is the drawing string table ([kDrawingGeneralNoteTable]).
final Map<GeneralNoteGroup, List<(String, String)>> kDefaultGeneralNoteTable = {
  for (final g in GeneralNoteGroup.values)
    if (kDrawingGeneralNoteTable[g.key] case final notes?) g: notes,
};

/// The notes a set prints: per group (print order) its note lines, already in
/// [language]. Groups with no note are absent. [disciplines] are the
/// discipline groups with drawn content; [extraNotes] the engineer's own
/// (printed as typed, in the PROJECT group); [hideDefaults] drops the default
/// set (then only the project notes print). Round P — [typicalDetailNumbers]
/// (the issued M-701 / E-701 numbers) adds one GENERAL note pointing to them;
/// empty (the default) ⇒ the notes are unchanged.
List<(GeneralNoteGroup, List<String>)> generalNoteGroups({
  required Set<GeneralNoteGroup> disciplines,
  List<String> extraNotes = const [],
  bool hideDefaults = false,
  String legendNumber = 'G-003',
  DrawingLanguage language = kDefaultDrawingLanguage,
  List<String> typicalDetailNumbers = const [],
}) {
  final out = <(GeneralNoteGroup, List<String>)>[];
  for (final g in GeneralNoteGroup.values) {
    final lines = <String>[];
    if (g == GeneralNoteGroup.project) {
      lines.addAll(extraNotes.map((n) => n.trim()).where((n) => n.isNotEmpty));
    } else if (!hideDefaults &&
        (g == GeneralNoteGroup.general || disciplines.contains(g))) {
      for (final (id, en)
          in kDefaultGeneralNoteTable[g] ?? const <(String, String)>[]) {
        final t = language == DrawingLanguage.english ? en : id;
        lines.add(t.replaceAll('{legend}', legendNumber));
      }
      // Round P — the cross-reference to the typical installation details,
      // the GENERAL group's last note, only when a typical-detail drawing
      // is issued ([typicalDetailNumbers] — its register numbers).
      if (g == GeneralNoteGroup.general && typicalDetailNumbers.isNotEmpty) {
        lines.add(DrawingStrings(language).note(DwgText.gnTypicalDetails,
            {'sheets': typicalDetailNumbers.join(', ')}));
      }
    }
    if (lines.isNotEmpty) out.add((g, lines));
  }
  return out;
}

// ── Layout (drawing units of the front-matter sheet, y-down) ────────────────

const double _sheetW = 1120;
const double _sheetH = 800;

/// Note text height (drawing units). 13 units, not the front matter's 10:
/// the sheet fit scales the 800-unit page into the area above the title
/// block, and a full identity block with a four-row revision table leaves
/// about 0.57 pt per unit — 13 units still print above 7 pt there, and a
/// note's wrapped lines (17-unit pitch) leave the fit no room to grow them.
const double kGeneralNoteTextSize = 13;

/// Line pitch of a wrapped note line / gap after a note / a group heading's
/// height (drawing units).
const double kGeneralNoteLinePitch = 17;
const double kGeneralNoteGap = 7;
const double kGeneralNoteHeadingH = 26;

/// The two note columns (left x, wrap width) and the body's top / foot.
/// Both columns end left of x = 906, clear of the title block and revision
/// table stacked in the sheet's bottom-right corner (a column under them
/// made the front-matter fit shrink the page below 7 pt).
const List<double> kGeneralNoteColumnX = [46, 486];
const double kGeneralNoteColumnW = 420;
const double kGeneralNoteBodyTop = 120;
const double kGeneralNoteBodyFoot = 740;

/// Indent of a note's text after its number.
const double kGeneralNoteIndent = 30;

/// [text] word-wrapped to [width] at [size] (measured Helvetica). A word
/// longer than the width stays whole on its own line.
List<String> wrapGeneralNote(String text, double width,
    {double size = kGeneralNoteTextSize}) {
  final words = text.split(RegExp(r'\s+')).where((w) => w.isNotEmpty);
  final out = <String>[];
  var cur = '';
  for (final w in words) {
    final next = cur.isEmpty ? w : '$cur $w';
    if (cur.isNotEmpty && helveticaTextWidth(next, size) > width) {
      out.add(cur);
      cur = w;
    } else {
      cur = next;
    }
  }
  if (cur.isNotEmpty) out.add(cur);
  return out.isEmpty ? [''] : out;
}

/// Round P fix (2026-11-28) — a group heading's printed lines: word-wrapped
/// to the column at its 14-unit size (measured Helvetica), so a long
/// bilingual heading keeps the 20-unit gutter off the next column instead
/// of running up to it.
List<String> generalNoteHeadingLines(String heading) =>
    wrapGeneralNote(heading, kGeneralNoteColumnW, size: 14);

/// The height of a group heading: [kGeneralNoteHeadingH] for one line, 18
/// more per further line.
double _headingH(String heading) =>
    kGeneralNoteHeadingH + (generalNoteHeadingLines(heading).length - 1) * 18;

/// One placed item of the notes layout.
typedef _Item = ({bool heading, String text, List<String> lines, int number});

/// The G-004 pages: each an [SldSheet] in the front-matter drawing space.
/// Notes are numbered 1..n across the whole set (groups keep running), so a
/// reader can cite "note 7" whatever page it is on.
List<SldSheet> buildGeneralNotesPages({
  required List<(GeneralNoteGroup, List<String>)> groups,
  DrawingLanguage language = kDefaultDrawingLanguage,
}) {
  final t = DrawingStrings(language);
  const wrapW = kGeneralNoteColumnW - kGeneralNoteIndent;
  // Flatten: per group, its heading then its numbered notes.
  var no = 0;
  final groupItems = <(GeneralNoteGroup, List<_Item>)>[
    for (final (g, notes) in groups)
      (
        g,
        [
          for (final n in notes)
            (
              heading: false,
              text: n,
              lines: wrapGeneralNote(n, wrapW),
              number: ++no,
            ),
        ]
      ),
  ];
  double noteH(_Item i) =>
      i.lines.length * kGeneralNoteLinePitch + kGeneralNoteGap;

  // Columns: a list of (group heading?, items) per column.
  final columns = <List<(String?, _Item?)>>[[]];
  var y = kGeneralNoteBodyTop;
  void newColumn() {
    columns.add([]);
    y = kGeneralNoteBodyTop;
  }

  for (final (g, items) in groupItems) {
    final heading = t.header(g.key);
    final carry = items.length < kReportTableMinCarryRows
        ? items.length
        : kReportTableMinCarryRows;
    final headNeed = _headingH(heading) +
        items.take(carry).fold<double>(0, (s, i) => s + noteH(i));
    if (y > kGeneralNoteBodyTop && y + headNeed > kGeneralNoteBodyFoot) {
      newColumn();
    }
    columns.last.add((heading, null));
    y += _headingH(heading);
    for (var k = 0; k < items.length; k++) {
      final it = items[k];
      final rest = items.length - k;
      // Carry rule: a split leaves >= the carry rows on each side when it
      // can, and a note never splits.
      final tail = rest < kReportTableMinCarryRows ? rest : 1;
      final need =
          items.skip(k).take(tail).fold<double>(0, (s, i) => s + noteH(i));
      if (y + need > kGeneralNoteBodyFoot && y > kGeneralNoteBodyTop) {
        newColumn();
        final cont = '$heading (${t.header(DwgText.listContinued)})';
        columns.last.add((cont, null));
        y += _headingH(cont);
      }
      columns.last.add((null, it));
      y += noteH(it);
    }
    y += kGeneralNoteGap;
  }

  // Pages: two columns each.
  final pageCount = (columns.length + 1) ~/ 2;
  final sheets = <SldSheet>[];
  for (var p = 0; p < pageCount; p++) {
    final prims = <SldPrim>[];
    void label(double x, double y, String s, double size,
            {bool bold = false}) =>
        prims.add(SldLabel(x, y, s, size: size, bold: bold));
    final title = t.header(DwgText.titleGeneralNotesSheet);
    label(_centered(title, 18), 60, title, 18, bold: true);
    if (pageCount > 1) {
      final sub =
          t.header(DwgText.notesSheetOf, {'i': '${p + 1}', 'n': '$pageCount'});
      label(_centered(sub, 11), 84, sub, 11);
    }
    var maxY = 0.0;
    for (var c = 0; c < 2; c++) {
      final ci = p * 2 + c;
      if (ci >= columns.length) break;
      final x0 = kGeneralNoteColumnX[c];
      var cy = kGeneralNoteBodyTop;
      for (final (head, it) in columns[ci]) {
        if (head != null) {
          final hl = generalNoteHeadingLines(head);
          for (var l = 0; l < hl.length; l++) {
            label(x0, cy + 16 + l * 18, hl[l], 14, bold: true);
          }
          cy += _headingH(head);
        } else if (it != null) {
          label(x0, cy + 13, '${it.number}.', kGeneralNoteTextSize);
          for (var l = 0; l < it.lines.length; l++) {
            label(x0 + kGeneralNoteIndent, cy + 13 + l * kGeneralNoteLinePitch,
                it.lines[l], kGeneralNoteTextSize);
          }
          cy += noteH(it);
        }
      }
      if (cy > maxY) maxY = cy;
    }
    sheets.add(SldSheet(
      prims: prims,
      minX: 0,
      minY: 0,
      maxX: _sheetW,
      maxY: maxY + 40 > _sheetH ? maxY + 40 : _sheetH,
      legend: const [],
      supplyNote: '',
    ));
  }
  return sheets;
}

double _centered(String text, double size) =>
    _sheetW / 2 - helveticaTextWidth(text, size) / 2;

/// The discipline groups with drawn content in [net] (a service's runs /
/// risers present), plus [GeneralNoteGroup.electrical] when [hasElectrical].
Set<GeneralNoteGroup> generalNoteDisciplinesOf(Network net,
    {bool hasElectrical = false}) {
  final services = {for (final e in net.edges) e.service};
  bool any(Iterable<ServiceType> s) => s.any(services.contains);
  return {
    if (any(const [ServiceType.coldWater, ServiceType.hotWater]))
      GeneralNoteGroup.plumbing,
    if (any(const [
      ServiceType.drainage,
      ServiceType.vent,
      ServiceType.rainwater,
    ]))
      GeneralNoteGroup.drainage,
    if (any(const [ServiceType.fireSprinkler, ServiceType.fireHydrant]))
      GeneralNoteGroup.fire,
    if (any(const [
      ServiceType.duct,
      ServiceType.returnAir,
      ServiceType.exhaust,
    ]))
      GeneralNoteGroup.hvac,
    if (hasElectrical) GeneralNoteGroup.electrical,
  };
}
