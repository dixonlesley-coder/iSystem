import 'dart:convert' show latin1;
import 'dart:io' show zlib;

import 'package:mechx_engine/network/network.dart';
import 'package:mechx_engine/report/cover_sheet.dart';
import 'package:mechx_engine/report/drawing_chrome.dart';
import 'package:mechx_engine/report/general_notes.dart';
import 'package:mechx_engine/report/report_pdf.dart'
    show kReportTableMinCarryRows;
import 'package:mechx_engine/report/sld_export.dart' show sldSheetsToPdf;
import 'package:mechx_engine/report/sld_sheet.dart';
import 'package:test/test.dart';

/// Consultant-draft round J — the G-004 GENERAL NOTES sheet.
void main() {
  List<SldLabel> labels(SldSheet s) => s.prims.whereType<SldLabel>().toList();

  group('the default table', () {
    test('every default note has both languages and states no number', () {
      for (final e in kDefaultGeneralNoteTable.entries) {
        for (final (id, en) in e.value) {
          expect(id.trim(), isNotEmpty);
          expect(en.trim(), isNotEmpty);
          // Drafting conventions only: no digit in a default note (the
          // `{legend}` drawing number is filled in at print).
          expect(RegExp(r'\d').hasMatch(id), isFalse, reason: id);
          expect(RegExp(r'\d').hasMatch(en), isFalse, reason: en);
        }
      }
    });

    test('groups print only for drawn disciplines, general always', () {
      final g = generalNoteGroups(disciplines: {GeneralNoteGroup.fire});
      expect(g.map((e) => e.$1),
          [GeneralNoteGroup.general, GeneralNoteGroup.fire]);
      // Bilingual notes print the Indonesian side (the note rule).
      expect(g.first.$2.first, startsWith('Gambar ini dibaca'));
      final en = generalNoteGroups(
          disciplines: const {}, language: DrawingLanguage.english);
      expect(en.single.$2.first, startsWith('Read these drawings'));
    });

    test('the symbols note names the legend sheet', () {
      final g =
          generalNoteGroups(disciplines: const {}, legendNumber: 'BRI-G-003');
      expect(g.single.$2.any((n) => n.contains('BRI-G-003')), isTrue);
    });

    test('project notes print as typed; hiding the defaults keeps them', () {
      final g = generalNoteGroups(
        disciplines: {GeneralNoteGroup.plumbing},
        extraNotes: const ['  Note A ', '', 'Note B'],
        hideDefaults: true,
      );
      expect(g.single.$1, GeneralNoteGroup.project);
      expect(g.single.$2, ['Note A', 'Note B']);
      expect(generalNoteGroups(disciplines: const {}, hideDefaults: true),
          isEmpty);
    });

    test('disciplines follow the drawn services', () {
      const net = Network(nodes: [], edges: [
        NetEdge(
            id: 'e',
            fromId: 'a',
            toId: 'b',
            service: ServiceType.fireSprinkler,
            kind: EdgeKind.run),
        NetEdge(
            id: 'f',
            fromId: 'a',
            toId: 'b',
            service: ServiceType.exhaust,
            kind: EdgeKind.run),
      ]);
      expect(generalNoteDisciplinesOf(net, hasElectrical: true), {
        GeneralNoteGroup.fire,
        GeneralNoteGroup.hvac,
        GeneralNoteGroup.electrical,
      });
    });
  });

  group('the sheet', () {
    test('one page: titled, numbered, wrapped inside its column', () {
      final pages = buildGeneralNotesPages(
          groups:
              generalNoteGroups(disciplines: GeneralNoteGroup.values.toSet()));
      expect(pages, hasLength(1));
      final l = labels(pages.single);
      expect(l.first.text, 'CATATAN UMUM / GENERAL NOTES');
      expect(l.any((x) => x.text == '1.'), isTrue);
      // No page counter on a one-page set.
      expect(l.any((x) => x.text.contains('LEMBAR')), isFalse);
      for (final x in l.where((x) => x.size == kGeneralNoteTextSize)) {
        final col = x.x < kGeneralNoteColumnX[1] ? 0 : 1;
        expect(
            x.x + helveticaTextWidth(x.text, x.size),
            lessThanOrEqualTo(
                kGeneralNoteColumnX[col] + kGeneralNoteColumnW + 1e-6),
            reason: x.text);
        // Both columns end clear of the title-block corner (x > 906).
        expect(x.x + helveticaTextWidth(x.text, x.size), lessThan(906));
        // Text never prints smaller than the front matter's body size.
        expect(x.size, greaterThanOrEqualTo(13));
      }
    });

    test('a long list paginates with the carry rule', () {
      final many = [for (var i = 0; i < 120; i++) 'Project note number $i'];
      final pages = buildGeneralNotesPages(
          groups: generalNoteGroups(disciplines: const {}, extraNotes: many));
      expect(pages.length, greaterThan(1));
      expect(
          labels(pages.first).any((x) =>
              x.text ==
              'LEMBAR 1 DARI '
                  '${pages.length} / SHEET 1 OF ${pages.length}'),
          isTrue);
      // Every page's body stays above the foot (no sheet grows / shrinks).
      for (final p in pages) {
        expect(p.maxY, 800);
      }
      // A continued group is re-headed.
      expect(
          labels(pages[1]).any((x) => x.bold && x.text.contains('(LANJUTAN')),
          isTrue);
      // Notes numbered across pages.
      final numbers = [
        for (final p in pages)
          for (final x in labels(p))
            if (RegExp(r'^\d+\.$').hasMatch(x.text))
              int.parse(x.text.substring(0, x.text.length - 1)),
      ];
      expect(numbers, List.generate(numbers.length, (i) => i + 1));
      // Each column with a heading carries at least the carry rows.
      for (final p in pages) {
        for (final colX in kGeneralNoteColumnX) {
          final inCol = labels(p).where((x) => (x.x - colX).abs() < 1);
          if (inCol.any((x) => x.bold && x.size == 14)) {
            expect(
                inCol.where((x) => RegExp(r'^\d+\.$').hasMatch(x.text)).length,
                greaterThanOrEqualTo(kReportTableMinCarryRows));
          }
        }
      }
    });

    test('a long note wraps measured, never split across columns', () {
      final long = List.filled(40, 'koordinasi').join(' ');
      final lines = wrapGeneralNote(long, 200);
      expect(lines.length, greaterThan(1));
      for (final l in lines) {
        expect(helveticaTextWidth(l, kGeneralNoteTextSize),
            lessThanOrEqualTo(200));
      }
    });
  });

  test('prints >= 7 pt under the tallest title block (4 revisions)', () {
    final pages = buildGeneralNotesPages(
        groups:
            generalNoteGroups(disciplines: GeneralNoteGroup.values.toSet()));
    const chrome = DrawingChrome(
      clientName: 'C',
      ownerName: 'PT Pemilik Gedung Contoh',
      consultantName: 'PT Konsultan MEP Contoh',
      projectAddress: 'Jl. Jenderal Sudirman Kav. 52-53, Senayan, '
          'Kebayoran Baru, Jakarta Selatan 12190',
      issueStatus: 'UNTUK TENDER',
      revisions: [
        ChromeRevision(rev: '0', date: '2026-10-01', description: 'Konsep'),
        ChromeRevision(rev: 'A', date: '2026-10-15', description: 'Tender'),
        ChromeRevision(rev: 'B', date: '2026-11-01', description: 'Revisi'),
        ChromeRevision(rev: 'C', date: '2026-11-20', description: 'Konstruksi'),
      ],
      drawnBy: 'AB',
    );
    final pdf = sldSheetsToPdf(pages,
        diagramTitles: const ['CATATAN UMUM / GENERAL NOTES'],
        drawingNumbers: const ['G-004'],
        chrome: chrome,
        projectName: 'P');
    // Every content stream (inflated when compressed): the smallest Tf.
    final raw = latin1.decode(pdf);
    final sizes = <double>[];
    void scan(String t) {
      for (final m in RegExp(r'/F1 ([\d.]+) Tf').allMatches(t)) {
        sizes.add(double.parse(m.group(1)!));
      }
    }

    scan(raw);
    for (final m in RegExp(r'stream\r?\n').allMatches(raw)) {
      final end = raw.indexOf('endstream', m.end);
      try {
        scan(latin1.decode(zlib.decode(pdf.sublist(m.end, end))));
      } catch (_) {}
    }
    expect(sizes, isNotEmpty);
    expect(sizes.reduce((a, b) => a < b ? a : b), greaterThanOrEqualTo(7));
  });

  group('the front matter', () {
    test('G-003 legend-only + G-004 pages when notes groups are passed', () {
      final sheets = buildSubmittalFrontMatter(
        projectName: 'P',
        drawings: const [],
        components: const [NodeComponent.pump],
        generalNoteGroups:
            generalNoteGroups(disciplines: {GeneralNoteGroup.plumbing}),
      );
      expect(sheets, hasLength(4));
      final g003 = labels(sheets[2]);
      expect(g003.first.text, 'LEGENDA / LEGEND');
      expect(g003.any((x) => x.text.startsWith('1.  ')), isFalse);
      expect(labels(sheets[3]).first.text, 'CATATAN UMUM / GENERAL NOTES');
      expect(frontMatterDiagramTitles(kDefaultDrawingLanguage), [
        'SAMPUL / COVER SHEET',
        'DAFTAR GAMBAR / DRAWING LIST',
        'LEGENDA / LEGEND',
        'CATATAN UMUM / GENERAL NOTES',
      ]);
    });

    test('without notes groups the historical three sheets stay', () {
      final sheets =
          buildSubmittalFrontMatter(projectName: 'P', drawings: const []);
      expect(sheets, hasLength(3));
    });
  });
}
