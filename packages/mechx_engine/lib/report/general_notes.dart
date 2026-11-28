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
  general('UMUM', 'GENERAL'),
  plumbing('AIR BERSIH & AIR PANAS', 'PLUMBING (WATER SUPPLY)'),
  drainage('AIR KOTOR, AIR BEKAS & AIR HUJAN', 'DRAINAGE & RAINWATER'),
  fire('PROTEKSI KEBAKARAN', 'FIRE PROTECTION'),
  hvac('TATA UDARA', 'HVAC'),
  electrical('LISTRIK', 'ELECTRICAL'),
  project('CATATAN PROYEK', 'PROJECT NOTES');

  const GeneralNoteGroup(this.id, this.en);

  /// The group heading (Indonesian, English).
  final String id, en;
}

/// The default notes, (Indonesian, English) per group. `{legend}` is the
/// legend sheet's drawing number (G-003). Conventions only — see the library
/// note for the numbered notes deliberately left out.
const Map<GeneralNoteGroup, List<(String, String)>> kDefaultGeneralNoteTable = {
  GeneralNoteGroup.general: [
    (
      'Gambar ini dibaca bersama gambar arsitektur dan gambar struktur.',
      'Read these drawings with the architectural and structural drawings.'
    ),
    (
      'Dimensi dan elevasi dalam meter kecuali dinyatakan lain; ukuran pipa '
          'adalah diameter nominal DN dalam mm.',
      'Dimensions and levels are in metres unless noted otherwise; pipe '
          'sizes are nominal DN in mm.'
    ),
    ('Jangan mengukur dari gambar.', 'Do not scale from the drawings.'),
    (
      'CL = sumbu pipa di atas FFL (lantai jadi) lantai yang bersangkutan.',
      'CL = pipe centreline above the finished floor level (FFL) of its '
          'floor.'
    ),
    (
      'Semua ukuran yang tercantum dihitung menurut standar yang disebut '
          'dalam laporan perhitungan.',
      'All sizes shown are calculated to the standards listed in the '
          'calculation report.'
    ),
    (
      'Kontraktor memverifikasi dimensi di lapangan dan mengkoordinasikan '
          'jalur dengan utilitas lain sebelum fabrikasi.',
      'The contractor shall verify site dimensions and coordinate routing '
          'with other services before fabrication.'
    ),
    (
      'Penembusan pada konstruksi tahan api ditutup dengan sistem fire stop.',
      'Penetrations through fire-rated construction shall be fire-stopped.'
    ),
    (
      'Material sesuai daftar material (BOM) dan spesifikasi.',
      'Materials per the bill of materials (BOM) and the specification.'
    ),
    (
      'Simbol dan singkatan sesuai lembar {legend}.',
      'Symbols and abbreviations per sheet {legend}.'
    ),
    (
      'Nilai yang ditandai belum terverifikasi dalam laporan perhitungan '
          'wajib dikonfirmasi sebelum konstruksi.',
      'Values marked unverified in the calculation report shall be confirmed '
          'before construction.'
    ),
  ],
  GeneralNoteGroup.plumbing: [
    (
      'Kelas tekanan dan material pipa sesuai BOM.',
      'Pipe material and pressure class per the BOM.'
    ),
    (
      'Katup, meter air dan peralatan ditempatkan agar dapat diakses untuk '
          'pemeliharaan.',
      'Locate valves, meters and equipment for access and maintenance.'
    ),
  ],
  GeneralNoteGroup.drainage: [
    (
      'Kemiringan pipa sesuai keterangan denah dan laporan perhitungan.',
      'Pipe falls as stated on the plans and in the calculation report.'
    ),
    (
      'Ukuran pipa buangan tidak boleh mengecil searah aliran.',
      'Do not reduce drain pipe sizes in the direction of flow.'
    ),
    (
      'Cleanout dan ven sesuai denah dan diagram riser.',
      'Cleanouts and vents as shown on the plans and riser diagram.'
    ),
  ],
  GeneralNoteGroup.fire: [
    (
      'Sistem proteksi kebakaran dikoordinasikan dengan instansi pemadam '
          'kebakaran setempat sebelum pelaksanaan.',
      'Coordinate the fire protection systems with the local fire authority '
          'before installation.'
    ),
    (
      'Model kepala sprinkler dan faktor K sesuai keterangan denah.',
      'Sprinkler head model and K-factor per the plan notes.'
    ),
  ],
  GeneralNoteGroup.hvac: [
    ('Ukuran duct dalam mm.', 'Duct sizes are in mm.'),
    (
      'Difuser dan grille dikoordinasikan dengan denah plafon dan '
          'pencahayaan.',
      'Coordinate diffusers and grilles with the ceiling and lighting '
          'layouts.'
    ),
    (
      'Damper api pada penembusan dinding / lantai tahan api sesuai denah.',
      'Fire dampers at fire-rated wall / floor penetrations as shown.'
    ),
  ],
  GeneralNoteGroup.electrical: [
    (
      'Ukuran kabel dan proteksi sesuai diagram satu garis dan jadwal panel.',
      'Cable sizes and protection per the single-line diagrams and panel '
          'schedules.'
    ),
    (
      'Jalur kabel pada denah instalasi bersifat skematis; koordinasikan di '
          'lapangan.',
      'Cable routes on the layouts are schematic; coordinate on site.'
    ),
    (
      'Sirkuit keselamatan jiwa memakai keluarga kabel tahan api sesuai '
          'legenda kabel.',
      'Life-safety circuits use the fire-resistant cable family per the '
          'cable legend.'
    ),
  ],
};

/// The notes a set prints: per group (print order) its note lines, already in
/// [language]. Groups with no note are absent. [disciplines] are the
/// discipline groups with drawn content; [extraNotes] the engineer's own
/// (printed as typed, in the PROJECT group); [hideDefaults] drops the default
/// set (then only the project notes print).
List<(GeneralNoteGroup, List<String>)> generalNoteGroups({
  required Set<GeneralNoteGroup> disciplines,
  List<String> extraNotes = const [],
  bool hideDefaults = false,
  String legendNumber = 'G-003',
  DrawingLanguage language = kDefaultDrawingLanguage,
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
    final heading = t.headerOf(g.id, g.en);
    final carry = items.length < kReportTableMinCarryRows
        ? items.length
        : kReportTableMinCarryRows;
    final headNeed = kGeneralNoteHeadingH +
        items.take(carry).fold<double>(0, (s, i) => s + noteH(i));
    if (y > kGeneralNoteBodyTop && y + headNeed > kGeneralNoteBodyFoot) {
      newColumn();
    }
    columns.last.add((heading, null));
    y += kGeneralNoteHeadingH;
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
        columns.last
            .add(('$heading (${t.header(DwgText.listContinued)})', null));
        y += kGeneralNoteHeadingH;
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
          label(x0, cy + 16, head, 14, bold: true);
          cy += kGeneralNoteHeadingH;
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
