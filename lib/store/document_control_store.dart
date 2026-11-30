/// Riverpod store for document control — the issuable-sheet identity that
/// feeds every report head, the PDF/DXF title blocks, and a drawings register:
/// document/drawing number, current revision tag, client name, and the
/// preparer/checker/approver names (a DRAWN/CHECKED/APPROVED block), plus the
/// revision history table.
///
/// The state is owned here (mutable) and persisted with the project via the
/// matching `DesignSettings` fields (`applyDocument` calls [set] on load,
/// `buildDocument` reads the state), mirroring `commercial_store.dart`'s shape.
///
/// Default build() ⇒ all fields unset / no revisions, so a project that has
/// never touched document control is byte-identical to before this feature.
library;

import 'package:flutter/widgets.dart' show immutable;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mechx_engine/report/drawing_chrome.dart'
    show
        ChromeRevision,
        DrawingChrome,
        DrawingLanguage,
        kDefaultDrawingLanguage;
import 'package:mechx_engine/report/typical_details.dart'
    show
        TypicalDetail,
        TypicalDetailMode,
        TypicalDetailOptions,
        isTypicalDetailLetter,
        normalizeTypicalDetailValue,
        typicalDetailValueKey;
import 'package:mechx_engine/standards/sni.dart' show Revision;

import '../ui/strings/app_strings.dart';
import 'app_state.dart' show localeProvider;
import 'history_store.dart' show SettingsUndoEntry, settingsHistoryProvider;

/// The user-editable document-control identity. Immutable; the controller
/// replaces it on every edit.
@immutable
class DocumentControl {
  final String? documentNumber;
  final String? revisionTag;
  final String? clientName;
  final String? preparedBy;
  final String? checkedBy;
  final String? approvedBy;

  /// Consultant-draft round A (2026-11-28) — the project identity every
  /// issued drawing's title block prints (OWNER / CONSULTANT / ADDRESS /
  /// STATUS rows) and the cover lists; each null ⇒ no row.
  final String? ownerName;
  final String? consultantName;
  final String? projectAddress;
  final String? issueStatus;

  /// The revision history (date + description), oldest-first — the same
  /// `Revision` value object the calc reports already render.
  final List<Revision> revisions;

  /// Consultant-draft round G (2026-11-28) — the language every issued
  /// drawing prints in (Indonesian / English / bilingual, the default).
  final DrawingLanguage drawingLanguage;

  /// Consultant-draft round J (2026-11-28) — the engineer's own G-004
  /// general notes (in print order) and whether the default set is hidden.
  final List<String> generalNotes;
  final bool hideDefaultGeneralNotes;

  /// Round P (2026-11-28) — the typical-detail choices: a mode per detail
  /// (non-auto only; absent ⇒ auto) and the engineer's value per
  /// `<detail>.<letter>` (absent ⇒ `SESUAI SPESIFIKASI`).
  final Map<TypicalDetail, TypicalDetailMode> typicalDetailModes;
  final Map<String, String> typicalDetailValues;

  /// The engine's view of the typical-detail choices.
  TypicalDetailOptions get typicalDetailOptions => TypicalDetailOptions(
      modes: typicalDetailModes, values: typicalDetailValues);

  const DocumentControl({
    this.documentNumber,
    this.revisionTag,
    this.clientName,
    this.preparedBy,
    this.checkedBy,
    this.approvedBy,
    this.ownerName,
    this.consultantName,
    this.projectAddress,
    this.issueStatus,
    this.revisions = const [],
    this.drawingLanguage = kDefaultDrawingLanguage,
    this.generalNotes = const [],
    this.hideDefaultGeneralNotes = false,
    this.typicalDetailModes = const {},
    this.typicalDetailValues = const {},
  });

  /// A copy with [revisions] replaced. The identity fields are NOT covered
  /// here (unlike `CommercialSettings.copyWith`): each is independently
  /// nullable, so a plain `field ?? this.field` copyWith couldn't distinguish
  /// "leave unchanged" from "clear to null" — the string setters below go
  /// through [_withField] instead.
  DocumentControl copyWithRevisions(List<Revision> revisions) =>
      _withField(revisions: revisions);

  static const Object _keep = Object();

  /// The ONE copy the setters use: a field left at [_keep] keeps its value, a
  /// passed value (null included) replaces it.
  DocumentControl _withField({
    Object? documentNumber = _keep,
    Object? revisionTag = _keep,
    Object? clientName = _keep,
    Object? preparedBy = _keep,
    Object? checkedBy = _keep,
    Object? approvedBy = _keep,
    Object? ownerName = _keep,
    Object? consultantName = _keep,
    Object? projectAddress = _keep,
    Object? issueStatus = _keep,
    List<Revision>? revisions,
    DrawingLanguage? drawingLanguage,
    List<String>? generalNotes,
    bool? hideDefaultGeneralNotes,
    Map<TypicalDetail, TypicalDetailMode>? typicalDetailModes,
    Map<String, String>? typicalDetailValues,
  }) {
    String? pick(Object? v, String? current) =>
        identical(v, _keep) ? current : v as String?;
    return DocumentControl(
      documentNumber: pick(documentNumber, this.documentNumber),
      revisionTag: pick(revisionTag, this.revisionTag),
      clientName: pick(clientName, this.clientName),
      preparedBy: pick(preparedBy, this.preparedBy),
      checkedBy: pick(checkedBy, this.checkedBy),
      approvedBy: pick(approvedBy, this.approvedBy),
      ownerName: pick(ownerName, this.ownerName),
      consultantName: pick(consultantName, this.consultantName),
      projectAddress: pick(projectAddress, this.projectAddress),
      issueStatus: pick(issueStatus, this.issueStatus),
      revisions: revisions ?? this.revisions,
      drawingLanguage: drawingLanguage ?? this.drawingLanguage,
      generalNotes: generalNotes ?? this.generalNotes,
      hideDefaultGeneralNotes:
          hideDefaultGeneralNotes ?? this.hideDefaultGeneralNotes,
      typicalDetailModes: typicalDetailModes ?? this.typicalDetailModes,
      typicalDetailValues: typicalDetailValues ?? this.typicalDetailValues,
    );
  }
}

/// Consultant-draft round A — [chrome] stamped with [doc]'s project identity
/// (owner / consultant / address / issue status) and its recorded revisions,
/// so every issued drawing's title block prints the SAME identity rows and
/// revision table. Every app chrome builder (plan, electrical layout, riser,
/// single-line, electrical export, front matter) goes through this. Nothing
/// set ⇒ the chrome's rows are unchanged.
DrawingChrome applyDocumentIdentity(DrawingChrome chrome, DocumentControl doc) =>
    chrome.withDocumentIdentity(
      ownerName: doc.ownerName,
      consultantName: doc.consultantName,
      projectAddress: doc.projectAddress,
      issueStatus: doc.issueStatus,
      revisions: [
        for (final r in doc.revisions)
          ChromeRevision(rev: r.rev, date: r.date, description: r.description),
      ],
      language: doc.drawingLanguage,
    );

/// Quick-fill issue statuses the Document control card offers (the field
/// stays free text).
const kIssueStatusPresets = <String>[
  'UNTUK TENDER',
  'UNTUK KONSTRUKSI',
  'UNTUK PERSETUJUAN',
  'AS BUILT',
];

/// The mutable document-control identity. Edited by a future "Document
/// control" inspector card; loaded / saved with the project via
/// [DesignSettings]'s matching fields.
final documentControlProvider =
    NotifierProvider<DocumentControlController, DocumentControl>(
  DocumentControlController.new,
);

class DocumentControlController extends Notifier<DocumentControl> {
  @override
  DocumentControl build() => const DocumentControl();

  /// Replace the whole value (used by `applyDocument` on load).
  void set(DocumentControl value) => state = value;

  /// Round 28 (persist-undo-2-3) — every user edit is persisted in `.mechx`
  /// and printed on every issued sheet, so it records ONE
  /// [UndoDomain.settings] step on the global timeline (a registered revert
  /// pair), like an acknowledgement; an equal-value edit records nothing.
  /// Ctrl+Z after a document-control edit used to revert an older, unrelated
  /// design setting instead. [set] (load / new document) stays non-recording.
  void _commit(DocumentControl next) {
    final previous = state;
    if (_signature(previous) == _signature(next)) return;
    state = next;
    ref.read(settingsHistoryProvider.notifier).record(SettingsUndoEntry(
          label: MechXStringsData(ref.read(localeProvider))(
              StringKey.undoLabelDocumentControl),
          undo: () => state = previous,
          redo: () => state = next,
        ));
  }

  // Round 29 — null encodes as a control character, never the string
  // 'null' (typing a name literally 'null' over an empty field is a change).
  static String _signature(DocumentControl d) => [
        d.documentNumber ?? '\u0002',
        d.revisionTag ?? '\u0002',
        d.clientName ?? '\u0002',
        d.preparedBy ?? '\u0002',
        d.checkedBy ?? '\u0002',
        d.approvedBy ?? '\u0002',
        d.ownerName ?? '\u0002',
        d.consultantName ?? '\u0002',
        d.projectAddress ?? '\u0002',
        d.issueStatus ?? '\u0002',
        for (final r in d.revisions)
          '${r.rev}\u0001${r.date}\u0001${r.description}',
        d.drawingLanguage.storageName,
        // Consultant-draft round J — the G-004 notes + the defaults toggle.
        '\u0003${d.hideDefaultGeneralNotes}',
        for (final n in d.generalNotes) '\u0004$n',
        // Round P — the typical-detail modes and values in SORTED key order,
        // so an equal edit records nothing whatever the insertion order.
        for (final e in (d.typicalDetailModes.entries.toList()
          ..sort((a, b) => a.key.index.compareTo(b.key.index))))
          '\u0005${e.key.storageName}\u0001${e.value.storageName}',
        for (final k in (d.typicalDetailValues.keys.toList()..sort()))
          '\u0006$k\u0001${d.typicalDetailValues[k]}',
      ].join('\u0000');

  /// Set / clear the document number. An empty/whitespace string clears it
  /// (stored as null, matching the persisted "absent ⇒ null" contract).
  void setDocumentNumber(String? value) =>
      _commit(state._withField(documentNumber: _normalize(value)));

  void setRevisionTag(String? value) =>
      _commit(state._withField(revisionTag: _normalize(value)));

  void setClientName(String? value) =>
      _commit(state._withField(clientName: _normalize(value)));

  void setPreparedBy(String? value) =>
      _commit(state._withField(preparedBy: _normalize(value)));

  void setCheckedBy(String? value) =>
      _commit(state._withField(checkedBy: _normalize(value)));

  void setApprovedBy(String? value) =>
      _commit(state._withField(approvedBy: _normalize(value)));

  /// Consultant-draft round A — the building owner (title-block OWNER row).
  void setOwnerName(String? value) =>
      _commit(state._withField(ownerName: _normalize(value)));

  /// The design consultant (title-block CONSULTANT row).
  void setConsultantName(String? value) =>
      _commit(state._withField(consultantName: _normalize(value)));

  /// The project site address (title-block ADDRESS row).
  void setProjectAddress(String? value) =>
      _commit(state._withField(projectAddress: _normalize(value)));

  /// The issue status (title-block STATUS row; free text, e.g. one of
  /// [kIssueStatusPresets]).
  void setIssueStatus(String? value) =>
      _commit(state._withField(issueStatus: _normalize(value)));

  /// Consultant-draft round G — the drawing language of every issued sheet
  /// (one undo step).
  void setDrawingLanguage(DrawingLanguage language) =>
      _commit(state._withField(drawingLanguage: language));

  /// Consultant-draft round J — append a project general note (one undo
  /// step; a blank note is ignored).
  void addGeneralNote(String note) {
    final t = note.trim();
    if (t.isEmpty) return;
    _commit(state._withField(generalNotes: [...state.generalNotes, t]));
  }

  /// Replace general note [index]; a blank text removes it (one undo step).
  void setGeneralNoteAt(int index, String note) {
    if (index < 0 || index >= state.generalNotes.length) return;
    final t = note.trim();
    final next = [...state.generalNotes];
    if (t.isEmpty) {
      next.removeAt(index);
    } else {
      next[index] = t;
    }
    _commit(state._withField(generalNotes: next));
  }

  /// Remove general note [index] (one undo step).
  void removeGeneralNoteAt(int index) {
    if (index < 0 || index >= state.generalNotes.length) return;
    _commit(state._withField(
        generalNotes: [...state.generalNotes]..removeAt(index)));
  }

  /// Move general note [index] by [delta] places (one undo step; a move off
  /// either end is a no-op).
  void moveGeneralNote(int index, int delta) {
    final to = index + delta;
    final n = state.generalNotes.length;
    if (index < 0 || index >= n || to < 0 || to >= n) return;
    final next = [...state.generalNotes];
    final v = next.removeAt(index);
    next.insert(to, v);
    _commit(state._withField(generalNotes: next));
  }

  /// Hide (or print again) the default G-004 note set (one undo step).
  void setHideDefaultGeneralNotes(bool hide) =>
      _commit(state._withField(hideDefaultGeneralNotes: hide));

  /// Round P — set [detail]'s typical-detail mode (auto clears the
  /// override). One settings undo step; an equal edit records none.
  void setTypicalDetailMode(TypicalDetail detail, TypicalDetailMode mode) {
    final next = {...state.typicalDetailModes};
    if (mode == TypicalDetailMode.auto) {
      next.remove(detail);
    } else {
      next[detail] = mode;
    }
    _commit(state._withField(typicalDetailModes: next));
  }

  /// Round P — set (or, blank, clear) the engineer's value for [letter] on
  /// [detail] (trimmed, capped at `kTypicalDetailValueMaxChars`). A letter
  /// the detail does not have is ignored. One settings undo step.
  void setTypicalDetailValue(
      TypicalDetail detail, String letter, String? value) {
    if (!isTypicalDetailLetter(detail, letter)) return;
    final key = typicalDetailValueKey(detail, letter);
    final v = normalizeTypicalDetailValue(value);
    final next = {...state.typicalDetailValues};
    if (v == null) {
      next.remove(key);
    } else {
      next[key] = v;
    }
    _commit(state._withField(typicalDetailValues: next));
  }

  /// Append one revision row (date + description, optional [rev] tag) to the
  /// history.
  void addRevision(String date, String description, {String rev = ''}) {
    _commit(state.copyWithRevisions(
        [...state.revisions, Revision(date, description, rev: rev.trim())]));
  }

  /// Remove the revision at [index] (no-op if out of range).
  void removeRevisionAt(int index) {
    if (index < 0 || index >= state.revisions.length) return;
    final next = [...state.revisions]..removeAt(index);
    _commit(state.copyWithRevisions(next));
  }

  /// `copyWith` only overrides a field when the new value is non-null, so a
  /// null-clearing setter needs its own path: normalize an empty/whitespace
  /// string to null, otherwise pass the trimmed value through.
  static String? _normalize(String? value) {
    final trimmed = value?.trim();
    return (trimmed == null || trimmed.isEmpty) ? null : trimmed;
  }
}
