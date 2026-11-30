// Consultant-draft round A (2026-11-28) — the title block's project identity
// rows (ADDRESS / OWNER / CONSULTANT / STATUS) and the revision table come
// from ONE row model ([titleBlockRows] / [titleBlockRevisionRows]) that the
// PDF block and every DXF title block print; an unset field prints no row and
// the revision table prints only recorded revisions.
import 'dart:convert';

import 'package:mechx_engine/network/network.dart';
import 'package:mechx_engine/report/cover_sheet.dart';
import 'package:mechx_engine/report/drawing_chrome.dart';
import 'package:mechx_engine/report/electrical_dxf_export.dart';
import 'package:mechx_engine/report/electrical_pdf_export.dart';
import 'package:mechx_engine/report/electrical_plan_export.dart';
import 'package:mechx_engine/report/sld_sheet.dart';
import 'package:test/test.dart';

const _address = 'Jl. Jenderal Sudirman Kav. 52-53, Senayan, Kebayoran Baru, '
    'Jakarta Selatan 12190';

// Round N-4b — the structural checks below read the English labels (a
// bilingual block prints the Indonesian ones; consultant_draft_n_test).
const _identity = DrawingChrome(
  language: DrawingLanguage.english,
  drawingNumber: 'M-101',
  revisionNumber: 'B',
  sheetIndex: 1,
  sheetTotal: 3,
  clientName: 'PT Klien',
  drawnBy: 'AB',
  checkedBy: 'CD',
  approvedBy: 'EF',
  dateString: '2026-11-28',
  ownerName: 'PT Pemilik Gedung',
  consultantName: 'PT Konsultan MEP',
  projectAddress: _address,
  issueStatus: 'UNTUK TENDER',
  revisions: [
    ChromeRevision(rev: 'A', date: '2026-10-01', description: 'Draft'),
    ChromeRevision(
        rev: 'B', date: '2026-11-01', description: 'Issued for tender'),
  ],
);

/// Every `(…) Tj` string of a PDF content stream / document, in order.
List<String> _pdfStrings(String s) => [
      for (final m in RegExp(r'\(((?:[^()\\]|\\.)*)\) Tj').allMatches(s))
        m.group(1)!.replaceAll(r'\(', '(').replaceAll(r'\)', ')'),
    ];

/// Every TEXT value (group 1) of a DXF document.
List<String> _dxfStrings(String dxf) {
  final lines = dxf.split('\n');
  final out = <String>[];
  var inText = false;
  for (var i = 0; i + 1 < lines.length; i += 2) {
    final code = lines[i].trim();
    final v = lines[i + 1];
    if (code == '0') inText = v == 'TEXT';
    if (inText && code == '1') out.add(v);
  }
  return out;
}

/// The identity + revision strings [chrome] prints, as the model gives them.
Set<String> _identityStrings(DrawingChrome chrome) {
  final rows = titleBlockRows(chrome, 'P', 'NTS @ A3');
  return {
    for (final (label, value) in rows)
      if (const {'ADDRESS', 'OWNER', 'CONSULTANT', 'STATUS'}.contains(label))
        ...[label, ...titleBlockValueLines(label, value)],
    for (final r in titleBlockRevisionRows(chrome)) ...[
      if (r.rev.isNotEmpty) r.rev,
      r.date,
      ...r.description,
    ],
  };
}

void main() {
  group('the row model', () {
    test('order: PROJECT ADDRESS OWNER CLIENT CONSULTANT TITLE DWG NO REV '
        'STATUS SCALE DATE DRAWN CHECKED APPROVED SHEET', () {
      final rows = titleBlockRows(_identity, 'P', '1 : 100 @ A3',
          titleTextOverride: 'PLAN');
      expect(rows.map((r) => r.$1).toList(), [
        'PROJECT', 'ADDRESS', 'OWNER', 'CLIENT', 'CONSULTANT', 'TITLE', //
        'DWG NO', 'REV', 'STATUS', 'SCALE', 'DATE', 'DRAWN', 'CHECKED',
        'APPROVED', 'SHEET',
      ]);
    });

    test('an unset identity field prints no row (legacy rows unchanged)', () {
      const legacy = DrawingChrome(
          drawingNumber: 'M-101', clientName: 'PT Klien', sheetIndex: 1);
      final rows = titleBlockRows(legacy, 'P', 'NTS @ A3');
      expect(rows.map((r) => r.$1).toList(), [
        'PROJECT', 'CLIENT', 'DWG NO', 'SCALE', 'DRAWN', 'CHECKED', //
        'APPROVED', 'SHEET',
      ]);
      expect(titleBlockRevisionRows(legacy), isEmpty);
    });

    test('a blank identity string is no row', () {
      final c = const DrawingChrome(drawingNumber: 'X').withDocumentIdentity(
          ownerName: '  ', consultantName: '', issueStatus: null);
      expect(c.ownerName, isNull);
      expect(c.consultantName, isNull);
      expect(titleBlockRows(c, 'P', null).map((r) => r.$1),
          isNot(contains('OWNER')));
    });

    test('ADDRESS wraps to at most 3 lines inside the value cell', () {
      final lines = titleBlockValueLines('ADDRESS', _address);
      // Consultant-draft round F — the whole address prints (3 lines).
      expect(lines.join(' '), _address);
      for (final l in lines) {
        expect(helveticaTextWidth(l, kTitleBlockValuePt),
            lessThanOrEqualTo(kTitleBlockValueCellW + 1e-9));
      }
      // Too long for three lines ⇒ the overflow ends in '...', cut at a
      // word boundary (the text before it is whole words of the address).
      final long = titleBlockValueLines('ADDRESS', '$_address $_address');
      expect(long.length, kTitleBlockAddressMaxLines);
      expect(long.last, endsWith('...'));
      final kept = long.join(' ');
      expect('$_address $_address'.startsWith(
              kept.substring(0, kept.length - 3)),
          isTrue);
      expect('$_address $_address '
              .contains('${kept.substring(0, kept.length - 3)} '),
          isTrue,
          reason: 'cut at a word boundary: $kept');
      // A short address stays one line; other rows never wrap here.
      expect(titleBlockValueLines('ADDRESS', 'Jl. Merdeka 1'),
          ['Jl. Merdeka 1']);
      expect(titleBlockValueLines('OWNER', _address), [_address]);
    });

    test('the revision table: header + the latest 4, oldest first', () {
      final c = const DrawingChrome(language: DrawingLanguage.english)
          .withDocumentIdentity(revisions: [
        for (var i = 0; i < 6; i++)
          ChromeRevision(
              rev: String.fromCharCode(0x41 + i),
              date: '2026-0${i + 1}-01',
              description: 'Rev $i'),
      ]);
      final rows = titleBlockRevisionRows(c);
      expect(rows.length, 1 + kTitleBlockMaxRevisionRows);
      expect(rows.first.rev, 'REV');
      expect(rows.first.date, 'DATE');
      expect(rows.first.description, ['DESCRIPTION']);
      expect(rows.skip(1).map((r) => r.rev), ['C', 'D', 'E', 'F']);
    });

    test('a long description wraps to 2 lines; a legacy row has a blank REV',
        () {
      final c = const DrawingChrome().withDocumentIdentity(revisions: [
        const ChromeRevision(
            date: '2026-01-01',
            description: 'Revised the fire pump room layout, the hydrant '
                'riser, the transfer pump schedule and every plant floor '
                'plan after the owner review'),
      ]);
      final r = titleBlockRevisionRows(c)[1];
      expect(r.rev, '');
      expect(r.description.length, 2);
      expect(r.description.last, endsWith('...'));
      const descW = kPdfTitleBlockWidth -
          kTitleBlockRevColW -
          kTitleBlockRevDateColW -
          6;
      for (final l in r.description) {
        expect(helveticaTextWidth(l, kTitleBlockRevisionPt),
            lessThanOrEqualTo(descW + 1e-9));
      }
    });

    test('titleBlockScaleText names the paper on NTS sheets too', () {
      expect(titleBlockScaleText(100, 'A3'), '1 : 100 @ A3');
      expect(titleBlockScaleText(null, 'A3'), 'NTS @ A3');
      expect(titleBlockScaleText(0, 'A1'), 'NTS @ A1');
    });
  });

  group('every with* copy keeps the identity', () {
    final copies = <String, DrawingChrome>{
      'withTitle': _identity.withTitle('T'),
      'withDrawingNumber': _identity.withDrawingNumber('G-001'),
      'withSheetCounter': _identity.withSheetCounter(2, 3),
      'withLegendNotes': _identity.withLegendNotes(['n']),
      'withLegendNotesReplaced': _identity.withLegendNotesReplaced(['n']),
      'withLegendNarrowedTo': _identity.withLegendNarrowedTo(
          keepService: (_) => true, keepSymbol: (_) => true),
      'withLegendSymbols':
          _identity.withLegendSymbols([NodeComponent.values.first]),
      'withSheet': _identity.withSheet(2, null),
    };
    for (final MapEntry(:key, :value) in copies.entries) {
      test(key, () {
        expect(value.ownerName, _identity.ownerName);
        expect(value.consultantName, _identity.consultantName);
        expect(value.projectAddress, _identity.projectAddress);
        expect(value.issueStatus, _identity.issueStatus);
        expect(value.revisions, same(_identity.revisions));
        expect(value.clientName, _identity.clientName);
        expect(value.approvedBy, _identity.approvedBy);
      });
    }

    test('the identity alone makes a chrome non-empty', () {
      expect(const DrawingChrome().isEmpty, isTrue);
      expect(const DrawingChrome(ownerName: 'O').isEmpty, isFalse);
      expect(
          const DrawingChrome(revisions: [
            ChromeRevision(date: 'd', description: 'x'),
          ]).isEmpty,
          isFalse);
    });
  });

  group('PDF', () {
    ({String ops, double height}) block(DrawingChrome c) => pdfTitleBlock(c,
        pageW: 1190.55, pageH: 841.89, margin: 40, projectName: 'P');

    test('an empty chrome draws nothing; no revisions ⇒ no table', () {
      expect(
          pdfTitleBlock(const DrawingChrome(),
                  pageW: 1190.55, pageH: 841.89, margin: 40, projectName: '')
              .ops,
          '');
      const legacy = DrawingChrome(drawingNumber: 'M-101', sheetIndex: 1);
      final b = block(legacy);
      expect(_pdfStrings(b.ops), isNot(contains('DESCRIPTION')));
      // Every row at the 13 pt pitch, no table on top.
      expect(b.height, titleBlockRows(legacy, 'P', null).length * 13.0);
    });

    test('the revision table prints BEFORE the PROJECT row and the height '
        'covers it', () {
      final b = block(_identity);
      final strs = _pdfStrings(b.ops);
      final iDesc = strs.indexOf('DESCRIPTION');
      final iProject = strs.indexOf('PROJECT');
      expect(iDesc, greaterThanOrEqualTo(0));
      expect(iDesc, lessThan(iProject));
      expect(strs.sublist(0, iProject),
          ['REV', 'DATE', 'DESCRIPTION', 'A', '2026-10-01', 'Draft', //
           'B', '2026-11-01', 'Issued for tender']);
      final noRev = block(const DrawingChrome(
              language: DrawingLanguage.english,
              drawingNumber: 'M-101',
              revisionNumber: 'B',
              sheetIndex: 1,
              sheetTotal: 3,
              clientName: 'PT Klien',
              drawnBy: 'AB',
              checkedBy: 'CD',
              approvedBy: 'EF',
              dateString: '2026-11-28',
              ownerName: 'PT Pemilik Gedung',
              consultantName: 'PT Konsultan MEP',
              projectAddress: _address,
              issueStatus: 'UNTUK TENDER'))
          .height;
      expect(b.height - noRev, 3 * kTitleBlockRevisionPitch);
      expect(
          pdfTitleBlockHeight(_identity, projectName: 'P'), closeTo(b.height, 1e-9));
    });

    test('the identity rows print with the address wrapped', () {
      final strs = _pdfStrings(block(_identity).ops);
      for (final s in _identityStrings(_identity)) {
        expect(strs, contains(s), reason: s);
      }
    });
  });

  group('the three DXF writers print the PDF strings', () {
    final expected = _identityStrings(_identity);

    test('plan DXF title block (dxfTitleBlock / dxfPlanChrome)', () {
      final dxf = dxfPlanChrome(_identity,
          minX: 0,
          minY: 0,
          maxX: 10000,
          maxY: 8000,
          unitsPerPaperMm: 100,
          plotDenominator: 100,
          projectName: 'P');
      final strs = _dxfStrings(dxf);
      for (final s in expected) {
        expect(strs, contains(s), reason: s);
      }
      // The PDF row strings: every one of the block's strings is in the DXF.
      final pdf = _pdfStrings(pdfTitleBlock(_identity,
              pageW: 1190.55,
              pageH: 841.89,
              margin: 40,
              projectName: 'P',
              scaleTextOverride: '1 : 100 @ A3')
          .ops);
      expect(strs.toSet().containsAll(pdf), isTrue,
          reason: pdf.toSet().difference(strs.toSet()).toString());
      // The table sits between the block and the extent, above the block.
      expect(strs.indexOf('DESCRIPTION'), greaterThan(strs.indexOf('SHEET')));
    });

    test('single-line frame (electrical / riser SLD DXF)', () {
      const sheet = SldSheet(
          prims: [SldLine(0, 0, 100, 0)],
          minX: 0,
          minY: 0,
          maxX: 100,
          maxY: 20,
          legend: [],
          supplyNote: '');
      for (final dxf in [
        electricalSldToDxf(sheet: sheet, chrome: _identity),
        sldSheetsToDxfSet([sheet, sheet], chrome: _identity),
      ]) {
        final strs = _dxfStrings(dxf);
        for (final s in expected) {
          expect(strs, contains(s), reason: s);
        }
        expect(strs, contains('NTS @ A3'));
      }
      // The PDF twin prints the same identity strings.
      final pdf = latin1.decode(electricalSldSheetsToPdf(
          sheets: const [sheet], chrome: _identity, projectName: 'P'));
      final ps = _pdfStrings(pdf);
      for (final s in expected) {
        expect(ps, contains(s), reason: s);
      }
      expect(ps, contains('NTS @ A3'));
    });

    test('electrical layout frame (electricalPlanToDxf)', () {
      const data = ElectricalPlanData(nodes: [
        ElectricalPlanNode(
            x: 100, y: 100, tag: 'LVMDP', kind: ElectricalPlanNodeKind.panel),
      ], routes: []);
      final strs = _dxfStrings(electricalPlanToDxf(
          data: data, projectName: 'P', sheetName: 'L', chrome: _identity));
      for (final s in expected) {
        expect(strs, contains(s), reason: s);
      }
      final pdf = _pdfStrings(latin1.decode(electricalPlanToPdf(
          data: data,
          projectName: 'P',
          sheetName: 'L',
          dateString: '2026-11-28',
          chrome: _identity)));
      for (final s in expected) {
        expect(pdf, contains(s), reason: s);
      }
    });

    test('no identity ⇒ no identity strings in any writer', () {
      const legacy = DrawingChrome(drawingNumber: 'E-101', sheetIndex: 1);
      const sheet = SldSheet(
          prims: [SldLine(0, 0, 100, 0)],
          minX: 0,
          minY: 0,
          maxX: 100,
          maxY: 20,
          legend: [],
          supplyNote: '');
      for (final dxf in [
        electricalSldToDxf(sheet: sheet, chrome: legacy),
        dxfPlanChrome(legacy,
            minX: 0,
            minY: 0,
            maxX: 100,
            maxY: 100,
            unitsPerPaperMm: 1,
            plotDenominator: null,
            projectName: 'P'),
      ]) {
        final strs = _dxfStrings(dxf);
        for (final l in ['OWNER', 'CONSULTANT', 'ADDRESS', 'STATUS']) {
          expect(strs, isNot(contains(l)));
        }
        expect(strs, isNot(contains('DESCRIPTION')));
      }
    });
  });

  test('the cover register lists the identity rows only when set', () {
    List<String> texts(SldSheet s) =>
        s.prims.whereType<SldLabel>().map((l) => l.text).toList();
    final plain = texts(buildCoverSheet(projectName: 'P', clientName: 'C'));
    expect(plain, isNot(contains('PEMILIK / OWNER')));
    final full = buildCoverSheet(
        projectName: 'P',
        clientName: 'C',
        ownerName: 'O',
        consultantName: 'K',
        projectAddress: _address,
        issueStatus: 'UNTUK TENDER',
        drawingNumber: 'G-001',
        revision: 'B',
        date: '2026-11-28',
        drawingCount: 12,
        preparedBy: 'AB');
    final t = texts(full);
    for (final s in [
      'ALAMAT / ADDRESS',
      'PEMILIK / OWNER',
      'KONSULTAN / CONSULTANT',
      'STATUS / ISSUE STATUS',
      'UNTUK TENDER',
    ]) {
      expect(t, contains(s));
    }
    // Consultant-draft round F — the long address wraps onto register lines
    // (all of it, in order) instead of running out of the cell.
    final i = t.indexOf('ALAMAT / ADDRESS');
    final j = t.indexOf('PEMILIK / OWNER');
    expect(t.sublist(i + 1, j).join(' '), _address);
    // Ten register rows still end above the footer tagline.
    final rules = full.prims.whereType<SldLine>().where((l) => l.y1 == l.y2);
    final lastRule = rules.map((l) => l.y1).reduce((a, b) => a > b ? a : b);
    expect(lastRule, lessThan(800 - 30 - 10));
  });
}
