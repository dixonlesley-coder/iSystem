// Consultant-draft round K-1 — the structural grid model: label rules, the
// range rule, the ONE normaliser and the sheet-to-sheet transfer.
import 'dart:math';

import 'package:mechx_engine/geometry/structural_grid.dart';
import 'package:mechx_engine/report/plan_setting_out.dart';
import 'package:test/test.dart';

GridLine _l(String id, GridFamily f, double pos, String label,
        {String sheet = 's'}) =>
    GridLine(id: id, sheetId: sheet, family: f, position: pos, label: label);

/// A grid as (family, position, label) triples — everything but the ids.
List<String> _shape(NormalizedGrid g) => [
      for (final l in g.lines) '${l.family.name}:${l.position}:${l.label}',
      'dc${g.droppedCoincident} dl${g.droppedLabel} dr${g.droppedOutOfRange}',
    ];

void main() {
  group('labels', () {
    test('validity: 1..3 letters or digits after trim', () {
      for (final ok in ['A', 'a', '1', 'A1', 'ZZZ', '999', ' B ', 'a1b']) {
        expect(isValidGridLabel(ok), isTrue, reason: ok);
      }
      for (final bad in ['', '   ', 'AAAA', "A'", 'A-1', 'A 1', '1.5', 'É']) {
        expect(isValidGridLabel(bad), isFalse, reason: bad);
      }
      expect(canonicalGridLabel(' b2 '), 'B2');
      expect(canonicalGridLabel("A'"), isNull);
    });

    test('ordering: numbers by value, else length then code units', () {
      // Each list is strictly ascending under compareGridLabels.
      for (final asc in [
        ['1', '2', '9', '10', '99', '100'], // numeric, not lexicographic
        ['A', 'B', 'Z', 'AA', 'AB', 'ZZ', 'AAA'], // shorter first
        ['1', '01', '001'], // equal numbers: shorter first
        ['9', 'A', 'A1', 'B1'], // digits first, then length, then code units
        // Round K fix — a TOTAL order: every all-digit label before every
        // other. Under the old rule (digits by number, everything else by
        // length) these three formed a cycle: 010 < 11 (10 < 11), 11 < ZZ
        // (same length, code units), ZZ < 010 (shorter first).
        ['010', '11', 'ZZ'],
        ['10', '100', 'A', 'Z9', 'AAA'], // a long number still before a letter
      ]) {
        for (var i = 0; i < asc.length; i++) {
          for (var j = 0; j < asc.length; j++) {
            expect(compareGridLabels(asc[i], asc[j]).sign, (i - j).sign,
                reason: '${asc[i]} vs ${asc[j]}');
          }
        }
      }
    });

    test('successor table, incl. overflow', () {
      const table = <String, String?>{
        '7': '8',
        '9': '10',
        '99': '100',
        '999': null, // 1000 is four characters
        '07': '08', // zero padding keeps its width
        '09': '10',
        'A': 'B',
        'Z': 'AA',
        'AZ': 'BA',
        'ZZ': 'AAA',
        'ZZZ': null, // AAAA is four characters
        'A1': 'A2',
        'A9': 'A10',
        'A99': null, // A100 is four characters
        'AB9': null, // AB10 is four characters
        '1A': null, // digits then letters has no successor
        "A'": null, // invalid
        'b': 'C', // read in its stored (upper-case) form
      };
      table.forEach((k, v) => expect(gridLabelSuccessor(k), v, reason: k));
    });

    test('first and canonical sequences', () {
      expect(firstGridLabel(GridFamily.column), 'A');
      expect(firstGridLabel(GridFamily.row), '1');
      // Columns: 26 + 26^2 + 26^3 = 26 + 676 + 17576 = 18278 labels.
      final cols = canonicalGridLabels(GridFamily.column).toList();
      expect(cols.length, 18278);
      expect(cols.take(3), ['A', 'B', 'C']);
      expect(cols[26], 'AA');
      expect(cols.last, 'ZZZ');
      // Rows: 1..999.
      final rows = canonicalGridLabels(GridFamily.row).toList();
      expect(rows.length, 999);
      expect(rows.first, '1');
      expect(rows.last, '999');
    });

    test('nextGridLabel', () {
      expect(nextGridLabel(const [], GridFamily.column), 'A');
      expect(nextGridLabel(const [], GridFamily.row), '1');
      expect(nextGridLabel(['A', 'B'], GridFamily.column), 'C');
      expect(nextGridLabel(['1', '2', '10'], GridFamily.row), '11');
      // The maximum's successor, not the first gap.
      expect(nextGridLabel(['A', 'C'], GridFamily.column), 'D');
      // Overflow: the smallest unused label of the canonical sequence.
      expect(nextGridLabel(['A', 'ZZZ'], GridFamily.column), 'B');
      expect(nextGridLabel(['1', '2', '999'], GridFamily.row), '3');
      // A maximum with no successor shape ('1A' sorts above 'B').
      expect(nextGridLabel(['A', 'B', '1A'], GridFamily.column), 'C');
      // Exhausted sequence -> null.
      expect(
          nextGridLabel(canonicalGridLabels(GridFamily.row), GridFamily.row),
          isNull);
    });

    test('nextGridLabel never returns an invalid or used label (seeded)', () {
      final rnd = Random(20261128);
      const alphabet = 'ABYZ0189';
      for (var trial = 0; trial < 400; trial++) {
        final used = <String>{};
        final n = rnd.nextInt(12);
        for (var i = 0; i < n; i++) {
          final len = 1 + rnd.nextInt(3);
          used.add(String.fromCharCodes([
            for (var k = 0; k < len; k++)
              alphabet.codeUnitAt(rnd.nextInt(alphabet.length)),
          ]));
        }
        for (final f in GridFamily.values) {
          final next = nextGridLabel(used, f);
          expect(next, isNotNull);
          expect(isValidGridLabel(next!), isTrue, reason: '$used -> $next');
          expect(used.contains(next), isFalse, reason: '$used -> $next');
        }
      }
    });
  });

  group('range and offsets', () {
    test('gridPositionAllowed: 10 % of the sheet outside it', () {
      // extent 1000 px, f = 0.10 -> allowed [-100, 1100].
      expect(gridPositionAllowed(-100, 1000), isTrue);
      expect(gridPositionAllowed(1100, 1000), isTrue);
      expect(gridPositionAllowed(-100.5, 1000), isFalse);
      expect(gridPositionAllowed(1100.5, 1000), isFalse);
      expect(gridPositionAllowed(500, 1000), isTrue);
      expect(gridPositionAllowed(double.nan, 1000), isFalse);
      expect(gridPositionAllowed(double.infinity, null), isFalse);
      // Unknown extent: any finite position.
      expect(gridPositionAllowed(1e7, null), isTrue);
      expect(gridPositionAllowed(-1e7, 0), isTrue);
    });

    test('gridOffsetPx', () {
      // 6000 mm at 0.02 m/px = 6 m / 0.02 = 300 px.
      expect(gridOffsetPx(6000, 0.02), closeTo(300, 1e-9));
      // -7200 mm at 0.05 m/px = -7.2 / 0.05 = -144 px.
      expect(gridOffsetPx(-7200, 0.05), closeTo(-144, 1e-9));
      expect(gridOffsetPx(6000, null), isNull);
      expect(gridOffsetPx(6000, 0), isNull);
      expect(gridOffsetPx(double.nan, 0.02), isNull);
    });
  });

  group('normalizedGrid', () {
    test('a clean grid passes through sorted, nothing dropped', () {
      final g = normalizedGrid([
        _l('c', GridFamily.column, 300, 'C'),
        _l('a', GridFamily.column, 100, 'a'),
        _l('r1', GridFamily.row, 50, '1'),
        _l('b', GridFamily.column, 200, 'B'),
        _l('x', GridFamily.column, 999, 'X', sheet: 'other'),
      ], 's', sheetWidthPx: 1000, sheetHeightPx: 800);
      expect([for (final l in g.columns) l.label], ['A', 'B', 'C']);
      expect([for (final l in g.columns) l.position], [100, 200, 300]);
      expect([for (final l in g.rows) l.label], ['1']);
      expect(g.dropped, 0);
      expect(g.isEmpty, isFalse);
    });

    test('coincident lines: the first by (position, label) is kept', () {
      final g = normalizedGrid([
        _l('1', GridFamily.column, 100.4, 'B'),
        _l('2', GridFamily.column, 100.0, 'C'),
        _l('3', GridFamily.column, 101.0, 'A'), // exactly 1 px from 100.0
      ], 's');
      // Sorted: C@100.0, B@100.4, A@101.0. B is 0.4 px from C -> dropped.
      // A is 1.0 px from the kept C (not < 1) -> kept.
      expect([for (final l in g.columns) l.label], ['C', 'A']);
      expect(g.droppedCoincident, 1);
      expect(g.droppedLabel, 0);
    });

    test('same position: the smaller label wins', () {
      final g = normalizedGrid([
        _l('1', GridFamily.row, 10, '10'),
        _l('2', GridFamily.row, 10, '2'),
      ], 's');
      expect([for (final l in g.rows) l.label], ['2']);
      expect(g.droppedCoincident, 1);
    });

    test('three lines at one position: every input order keeps the same one',
        () {
      // Round K fix — with the labels 010, 11 and ZZ the old comparison was
      // cyclic, so which line survived depended on the list order.
      const labels = ['010', '11', 'ZZ'];
      for (final order in const [
        [0, 1, 2], [0, 2, 1], [1, 0, 2], [1, 2, 0], [2, 0, 1], [2, 1, 0],
      ]) {
        final g = normalizedGrid([
          for (final i in order) _l('id$i', GridFamily.row, 10, labels[i]),
        ], 's');
        expect([for (final l in g.rows) l.label], ['010'], reason: '$order');
        expect(g.droppedCoincident, 2);
      }
    });

    test('duplicate label: the lower position keeps it', () {
      final g = normalizedGrid([
        _l('1', GridFamily.column, 400, 'a'),
        _l('2', GridFamily.column, 100, 'A'),
        _l('3', GridFamily.column, 250, 'B'),
        // The same label in the OTHER family is fine.
        _l('4', GridFamily.row, 100, 'A'),
      ], 's');
      expect([for (final l in g.columns) '${l.label}@${l.position}'],
          ['A@100.0', 'B@250.0']);
      expect([for (final l in g.rows) l.label], ['A']);
      expect(g.droppedLabel, 1);
      expect(g.droppedCoincident, 0);
    });

    test('invalid label and out-of-range position are dropped', () {
      final g = normalizedGrid([
        _l('1', GridFamily.column, 100, "A'"),
        _l('2', GridFamily.column, 100, 'ABCD'),
        _l('3', GridFamily.column, 1200, 'B'), // > 1100
        _l('4', GridFamily.column, double.nan, 'C'),
        _l('5', GridFamily.row, -81, '1'), // < -80
        _l('6', GridFamily.row, -80, '2'), // on the bound
        _l('7', GridFamily.column, 1100, 'D'), // on the bound
      ], 's', sheetWidthPx: 1000, sheetHeightPx: 800);
      expect([for (final l in g.columns) l.label], ['D']);
      expect([for (final l in g.rows) l.label], ['2']);
      expect(g.droppedLabel, 2);
      expect(g.droppedOutOfRange, 3);
      expect(g.droppedCoincident, 0);
    });

    test('combined: separation is decided before labels (steps 3 then 4)', () {
      final g = normalizedGrid([
        _l('1', GridFamily.column, 100, 'A'),
        _l('2', GridFamily.column, 300, 'A'), // duplicate label, kept by 3
        _l('3', GridFamily.column, 300.5, 'B'), // within 1 px of '2'
        _l('4', GridFamily.column, 500, 'C'),
      ], 's');
      // Step 3 keeps A@100, A@300, C@500 (B@300.5 coincident with A@300);
      // step 4 then drops the second A.
      expect([for (final l in g.columns) '${l.label}@${l.position}'],
          ['A@100.0', 'C@500.0']);
      expect(g.droppedCoincident, 1);
      expect(g.droppedLabel, 1);
    });

    test('idempotent', () {
      final once = normalizedGrid([
        _l('1', GridFamily.column, 100, 'A'),
        _l('2', GridFamily.column, 100.2, 'B'),
        _l('3', GridFamily.column, 300, 'A'),
        _l('4', GridFamily.row, 5000, '1'),
        _l('5', GridFamily.row, 40, '2'),
      ], 's', sheetWidthPx: 1000, sheetHeightPx: 800);
      final twice = normalizedGrid(once.lines, 's',
          sheetWidthPx: 1000, sheetHeightPx: 800);
      expect(twice.dropped, 0);
      expect(_shape(twice).sublist(0, twice.lines.length),
          _shape(once).sublist(0, once.lines.length));
    });

    test('shuffled input and renamed ids give the identical grid (seeded)',
        () {
      final rnd = Random(77);
      const labels = ['A', 'B', 'C', 'D', '1', '2', '3', '10', "X'", 'AA'];
      for (var trial = 0; trial < 200; trial++) {
        final lines = <GridLine>[
          for (var i = 0; i < 4 + rnd.nextInt(14); i++)
            _l(
              'id$i',
              rnd.nextBool() ? GridFamily.column : GridFamily.row,
              // A coarse lattice so coincident / near lines are common,
              // plus some far outside the sheet.
              (rnd.nextInt(24) - 4) * 50.0 + rnd.nextInt(3) * 0.4,
              labels[rnd.nextInt(labels.length)],
            ),
        ];
        final base = normalizedGrid(lines, 's',
            sheetWidthPx: 800, sheetHeightPx: 600);
        final shuffled = [...lines]..shuffle(rnd);
        final renamed = [
          for (var i = 0; i < shuffled.length; i++)
            shuffled[i].copyWith(id: 'zz${shuffled.length - i}'),
        ];
        final other = normalizedGrid(renamed, 's',
            sheetWidthPx: 800, sheetHeightPx: 600);
        expect(_shape(other), _shape(base));
        // The canonical grid holds: strictly separated, distinct labels.
        for (final fam in [base.columns, base.rows]) {
          for (var i = 1; i < fam.length; i++) {
            expect(fam[i].position - fam[i - 1].position,
                greaterThanOrEqualTo(kGridMinSeparationPx));
          }
          expect({for (final l in fam) l.label}.length, fam.length);
        }
      }
    });
  });

  group('transfer', () {
    test('scale and offset per axis', () {
      final out = transferGrid([
        _l('a', GridFamily.column, 100, 'A'),
        _l('1', GridFamily.row, 50, '1'),
      ], const GridTransfer(scaleX: 2, offsetX: 10, scaleY: 0.5, offsetY: -5));
      // column: 100 * 2 + 10 = 210; row: 50 * 0.5 - 5 = 20.
      expect(out[0], (family: GridFamily.column, position: 210.0, label: 'A'));
      expect(out[1], (family: GridFamily.row, position: 20.0, label: '1'));
    });

    test('identity', () {
      expect(GridTransfer.identity.isIdentity, isTrue);
      final out = transferGrid(
          [_l('a', GridFamily.column, 123.5, 'A')], GridTransfer.identity);
      expect(out.single.position, 123.5);
    });
  });

  test('referenceGridOf carries labels and positions in order', () {
    final g = normalizedGrid([
      _l('b', GridFamily.column, 200, 'B'),
      _l('a', GridFamily.column, 100, 'A'),
      _l('1', GridFamily.row, 50, '1'),
    ], 's');
    final ref = referenceGridOf(g);
    expect([for (final a in ref.columns) '${a.label}@${a.position}'],
        ['A@100.0', 'B@200.0']);
    expect([for (final a in ref.rows) '${a.label}@${a.position}'], ['1@50.0']);
    expect(referenceGridOf(const NormalizedGrid()).isEmpty, isTrue);
  });
}
