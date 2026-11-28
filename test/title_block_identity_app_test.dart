// Consultant-draft round A (2026-11-28) — the document-control project
// identity (owner / consultant / address / issue status + a REV tag on each
// revision): one undo step per edit, round-trips in `.mechx` and through the
// autosave document, an older file loads with every field unset, and the ONE
// [applyDocumentIdentity] helper stamps it onto a drawing chrome.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mechx/data/autosave.dart';
import 'package:mechx/data/project_document.dart';
import 'package:mechx/store/document_control_store.dart';
import 'package:mechx/store/history_store.dart';
import 'package:mechx_engine/geometry/building.dart';
import 'package:mechx_engine/network/network.dart';
import 'package:mechx_engine/report/drawing_chrome.dart';
import 'package:mechx_engine/standards/sni.dart' show Revision;
import 'package:mechx_engine/units.dart';

ProviderContainer _c() {
  final c = ProviderContainer();
  addTearDown(c.dispose);
  return c;
}

void _fill(ProviderContainer c) {
  c.read(documentControlProvider.notifier)
    ..setOwnerName('PT Pemilik')
    ..setConsultantName('PT Konsultan')
    ..setProjectAddress('Jl. Merdeka 1, Jakarta')
    ..setIssueStatus('UNTUK TENDER')
    ..addRevision('2026-10-01', 'Konsep', rev: '0')
    ..addRevision('2026-11-01', 'Tender');
}

void main() {
  test('each identity edit is ONE undo step; an equal value records nothing',
      () {
    final c = _c();
    final dc = c.read(documentControlProvider.notifier);
    dc.setOwnerName('PT Pemilik');
    dc.setConsultantName('PT Konsultan');
    dc.setProjectAddress('Jl. Merdeka 1');
    dc.setIssueStatus('UNTUK TENDER');
    dc.addRevision('2026-11-01', 'Tender', rev: 'A');
    expect(c.read(documentControlProvider).revisions.single.rev, 'A');

    final h = c.read(historyProvider.notifier);
    h.undo();
    expect(c.read(documentControlProvider).revisions, isEmpty);
    expect(c.read(documentControlProvider).issueStatus, 'UNTUK TENDER');
    h.undo();
    expect(c.read(documentControlProvider).issueStatus, isNull);
    expect(c.read(documentControlProvider).projectAddress, 'Jl. Merdeka 1');
    h.undo();
    expect(c.read(documentControlProvider).projectAddress, isNull);
    h.undo();
    expect(c.read(documentControlProvider).consultantName, isNull);
    expect(c.read(documentControlProvider).ownerName, 'PT Pemilik');
    h.undo();
    expect(c.read(documentControlProvider).ownerName, isNull);

    // Equal value (blank over unset) ⇒ nothing recorded; the other fields
    // are kept by every setter.
    dc.setOwnerName('PT Pemilik');
    dc.setIssueStatus('   ');
    expect(c.read(documentControlProvider).issueStatus, isNull);
    dc.setDocumentNumber('M-1');
    expect(c.read(documentControlProvider).ownerName, 'PT Pemilik');
    h.undo();
    h.undo();
    expect(c.read(documentControlProvider).ownerName, isNull);
  });

  test('the identity round-trips through .mechx and the autosave document',
      () {
    final a = _c();
    _fill(a);
    final doc = ProjectDocument.decode(buildDocument(a.read).encode());
    final s = doc.settings;
    expect(s.ownerName, 'PT Pemilik');
    expect(s.consultantName, 'PT Konsultan');
    expect(s.projectAddress, 'Jl. Merdeka 1, Jakarta');
    expect(s.issueStatus, 'UNTUK TENDER');
    expect([for (final r in s.revisions) r.rev], ['0', '']);

    final b = _c();
    applyDocument(b.read, doc);
    final d = b.read(documentControlProvider);
    expect(d.ownerName, 'PT Pemilik');
    expect(d.consultantName, 'PT Konsultan');
    expect(d.projectAddress, 'Jl. Merdeka 1, Jakarta');
    expect(d.issueStatus, 'UNTUK TENDER');
    expect(d.revisions.first.rev, '0');
    expect(d.revisions.last.description, 'Tender');

    // A revision without a tag writes no 'rev' key; unset fields no key.
    final json = (doc.toJson()['settings'] as Map);
    final revs = json['revisions'] as List;
    expect((revs.first as Map)['rev'], '0');
    expect((revs.last as Map).containsKey('rev'), isFalse);
  });

  test('an older file (no identity keys, revisions without rev) loads', () {
    const doc = ProjectDocument(
      projectName: 'X',
      floors: [Floor('G', Length(3))],
      calibrations: {},
      sheets: [],
      network: Network(),
      settings: DesignSettings(revisions: [Revision('2026-01-10', 'Issued')]),
    );
    final json = doc.toJson();
    final settings = json['settings'] as Map;
    for (final k in [
      'ownerName',
      'consultantName',
      'projectAddress',
      'issueStatus',
    ]) {
      expect(settings.containsKey(k), isFalse, reason: k);
    }
    expect(((settings['revisions'] as List).single as Map).containsKey('rev'),
        isFalse);
    // A malformed value is ignored, never a crash.
    settings['ownerName'] = 42;
    settings['revisions'] = <Object?>[
      ...(settings['revisions'] as List),
      <String, Object?>{'date': 'd', 'description': 'x', 'rev': 7},
    ];
    final s = ProjectDocument.fromJson(json).settings;
    expect(s.ownerName, isNull);
    expect(s.consultantName, isNull);
    expect(s.revisions.first.rev, '');
    expect(s.revisions.last.rev, '');
    final c = _c();
    applyDocument(c.read, ProjectDocument.fromJson(json));
    expect(c.read(documentControlProvider).issueStatus, isNull);
  });

  test('applyDocumentIdentity stamps the identity + revisions; unset is a '
      'no-op on the rows', () {
    const base = DrawingChrome(drawingNumber: 'M-101', sheetIndex: 1);
    final none = applyDocumentIdentity(base, const DocumentControl());
    expect(titleBlockRows(none, 'P', null), titleBlockRows(base, 'P', null));
    expect(titleBlockRevisionRows(none), isEmpty);

    final c = _c();
    _fill(c);
    final chrome = applyDocumentIdentity(base, c.read(documentControlProvider));
    expect(chrome.ownerName, 'PT Pemilik');
    expect(chrome.consultantName, 'PT Konsultan');
    expect(chrome.projectAddress, 'Jl. Merdeka 1, Jakarta');
    expect(chrome.issueStatus, 'UNTUK TENDER');
    expect(chrome.drawingNumber, 'M-101');
    final rev = titleBlockRevisionRows(chrome);
    expect([for (final r in rev) r.rev], ['REV', '0', '']);
    expect(kIssueStatusPresets, contains('UNTUK TENDER'));
  });
}
