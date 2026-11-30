import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:mechx_engine/report/drawing_strings.dart'
    show DrawingLanguage, kDrawingText;
import 'package:mechx_engine/report/typical_details.dart';

import '../../store/document_control_store.dart';
import '../../store/app_state.dart' show AppLocale, localeProvider;
import '../../store/equipment_spec_store.dart';
import '../../store/typical_details_store.dart';

export '../../store/inspector_store.dart'
    show kEquipmentSpecSectionKey, kSignOffSectionKey;
import '../inspector/project_panel.dart'
    show
        InspectorGlyphButton,
        equipmentSpecTargets,
        visibleEquipmentSpecTargetCount;
import '../strings/app_strings.dart';
import '../theme/design_tokens.dart';
import '../theme/mechx_theme.dart';
import '../widgets/mechx_button.dart';
import '../widgets/mechx_text_field.dart';

/// Document control sign-off — the DRAWN/CHECKED/APPROVED names plus a minimal
/// revision-history editor (D3). Moved off the Layout inspector to the Projects
/// page, beneath the Drawing no. / Revision / Client row of the document-control
/// card ([ExportIdentityBar]), so the whole issuable-sheet identity lives beside
/// the exports it stamps. All fields commit straight into
/// [documentControlProvider] (persisted with the project), from where they feed
/// every report head and PDF/DXF title block.
class DocumentControlCard extends ConsumerStatefulWidget {
  const DocumentControlCard({super.key});

  @override
  ConsumerState<DocumentControlCard> createState() =>
      _DocumentControlCardState();
}

class _DocumentControlCardState extends ConsumerState<DocumentControlCard> {
  // The pending add-revision row. The epoch keys the row's text fields so a
  // successful Add remounts them EMPTY — an EditableText keeps its own text
  // while focused, so clearing the state alone would not clear the field.
  String _revTag = '';
  String _revDate = '';
  String _revDesc = '';
  int _addEpoch = 0;

  // Consultant-draft round J — the pending new general note (its epoch
  // remounts the field empty after an Add, as the revision row does).
  String _note = '';
  int _noteEpoch = 0;

  void _addNote() {
    if (_note.trim().isEmpty) return;
    ref.read(documentControlProvider.notifier).addGeneralNote(_note);
    setState(() {
      _note = '';
      _noteEpoch++;
    });
  }

  // The issue-status field's epoch: a quick-fill chip remounts the field so
  // it shows the picked status (an EditableText keeps its own text).
  int _statusEpoch = 0;

  void _addRevision() {
    final date = _revDate.trim();
    final desc = _revDesc.trim();
    if (date.isEmpty && desc.isEmpty) return;
    ref
        .read(documentControlProvider.notifier)
        .addRevision(date, desc, rev: _revTag.trim());
    setState(() {
      _revTag = '';
      _revDate = '';
      _revDesc = '';
      _addEpoch++;
    });
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final type = context.type;
    final doc = ref.watch(documentControlProvider);
    final ctrl = ref.read(documentControlProvider.notifier);

    // A labelled single-line field. The store setter normalizes (trims; an
    // emptied field clears back to null). Round 29 — it commits on blur /
    // Enter (the project-name idiom), so one edit = ONE settings undo step,
    // never one step per keystroke.
    Widget field(
      StringKey label,
      String? value,
      ValueChanged<String> onChanged,
    ) => Padding(
      padding: const EdgeInsets.only(bottom: MechXSpacing.sm),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            context.strings(label),
            style: type.caption.copyWith(color: colors.textMuted),
          ),
          const SizedBox(height: MechXSpacing.xs),
          MechXTextField(value: value ?? '', onCommitted: onChanged),
        ],
      ),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // (Document no. / Revision / Client sit in the always-visible row
        // above this disclosure — not repeated here.)
        // Consultant-draft round A — the project identity every issued
        // title block prints (each row only when set).
        field(StringKey.inspectorOwner, doc.ownerName, ctrl.setOwnerName),
        field(
          StringKey.inspectorConsultant,
          doc.consultantName,
          ctrl.setConsultantName,
        ),
        field(
          StringKey.inspectorProjectAddress,
          doc.projectAddress,
          ctrl.setProjectAddress,
        ),
        KeyedSubtree(
          key: ValueKey('doc-issue-status-$_statusEpoch'),
          child: field(
            StringKey.inspectorIssueStatus,
            doc.issueStatus,
            ctrl.setIssueStatus,
          ),
        ),
        Padding(
          padding: const EdgeInsets.only(bottom: MechXSpacing.sm),
          child: Wrap(
            spacing: MechXSpacing.xs,
            runSpacing: MechXSpacing.xs,
            children: [
              for (final status in kIssueStatusPresets)
                MechXButton(
                  key: ValueKey('doc-issue-status-chip-$status'),
                  label: status,
                  tertiary: true,
                  onPressed: () {
                    ctrl.setIssueStatus(status);
                    setState(() => _statusEpoch++);
                  },
                ),
            ],
          ),
        ),
        // Consultant-draft round G — the language every issued drawing
        // prints in (one undo step per change).
        Text(
          context.strings(StringKey.inspectorDrawingLanguage),
          style: type.caption.copyWith(color: colors.textMuted),
        ),
        const SizedBox(height: MechXSpacing.xs),
        Padding(
          padding: const EdgeInsets.only(bottom: MechXSpacing.sm),
          child: Wrap(
            spacing: MechXSpacing.xs,
            runSpacing: MechXSpacing.xs,
            children: [
              for (final (lang, key) in const [
                (DrawingLanguage.bilingual, StringKey.drawingLanguageBilingual),
                (
                  DrawingLanguage.indonesian,
                  StringKey.drawingLanguageIndonesian,
                ),
                (DrawingLanguage.english, StringKey.drawingLanguageEnglish),
              ])
                MechXButton(
                  key: ValueKey('doc-drawing-language-${lang.storageName}'),
                  label: context.strings(key),
                  primary: doc.drawingLanguage == lang,
                  tertiary: doc.drawingLanguage != lang,
                  onPressed: () => ctrl.setDrawingLanguage(lang),
                ),
            ],
          ),
        ),
        field(
          StringKey.inspectorPreparedBy,
          doc.preparedBy,
          ctrl.setPreparedBy,
        ),
        field(StringKey.inspectorCheckedBy, doc.checkedBy, ctrl.setCheckedBy),
        field(
          StringKey.inspectorApprovedBy,
          doc.approvedBy,
          ctrl.setApprovedBy,
        ),

        // ── Revision history (date + description rows) ─────────────────────
        Text(
          context.strings(StringKey.inspectorRevisionHistory),
          style: type.caption.copyWith(color: colors.textMuted),
        ),
        const SizedBox(height: MechXSpacing.xs),
        for (var i = 0; i < doc.revisions.length; i++)
          Padding(
            padding: const EdgeInsets.only(bottom: MechXSpacing.xs),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    [
                      if (doc.revisions[i].rev.isNotEmpty) doc.revisions[i].rev,
                      doc.revisions[i].date,
                      doc.revisions[i].description,
                    ].join(' · '),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: type.caption.copyWith(color: colors.textSecondary),
                  ),
                ),
                InspectorGlyphButton(
                  glyph: '−',
                  onTap: () => ctrl.removeRevisionAt(i),
                ),
              ],
            ),
          ),
        Row(
          key: ValueKey('doc-rev-add-$_addEpoch'),
          children: [
            SizedBox(
              width: 40,
              child: MechXTextField(
                value: '',
                hint: context.strings(StringKey.inspectorRevisionRevHint),
                onChanged: (v) => _revTag = v,
              ),
            ),
            const SizedBox(width: MechXSpacing.xs),
            SizedBox(
              width: 92,
              child: MechXTextField(
                value: '',
                hint: context.strings(StringKey.inspectorRevisionDateHint),
                onChanged: (v) => _revDate = v,
              ),
            ),
            const SizedBox(width: MechXSpacing.xs),
            Expanded(
              child: MechXTextField(
                value: '',
                hint: context.strings(StringKey.inspectorRevisionDescHint),
                onChanged: (v) => _revDesc = v,
              ),
            ),
          ],
        ),
        const SizedBox(height: MechXSpacing.sm),
        Align(
          alignment: Alignment.centerLeft,
          child: MechXButton(
            label: context.strings(StringKey.inspectorAddRevision),
            onPressed: _addRevision,
          ),
        ),

        // ── Consultant-draft round J — the G-004 general notes ─────────────
        const SizedBox(height: MechXSpacing.md),
        Text(
          context.strings(StringKey.inspectorGeneralNotes),
          style: type.caption.copyWith(color: colors.textMuted),
        ),
        const SizedBox(height: MechXSpacing.xxs),
        Text(
          context.strings(StringKey.inspectorGeneralNotesHint),
          style: type.caption.copyWith(color: colors.textMuted),
        ),
        const SizedBox(height: MechXSpacing.xs),
        Align(
          alignment: Alignment.centerLeft,
          child: MechXButton(
            key: const ValueKey('doc-hide-default-notes'),
            label: context.strings(StringKey.inspectorHideDefaultNotes),
            primary: doc.hideDefaultGeneralNotes,
            tertiary: !doc.hideDefaultGeneralNotes,
            onPressed: () =>
                ctrl.setHideDefaultGeneralNotes(!doc.hideDefaultGeneralNotes),
          ),
        ),
        const SizedBox(height: MechXSpacing.xs),
        for (var i = 0; i < doc.generalNotes.length; i++)
          Padding(
            key: ValueKey('doc-note-$i-${doc.generalNotes[i]}'),
            padding: const EdgeInsets.only(bottom: MechXSpacing.xs),
            child: Row(
              children: [
                Expanded(
                  child: MechXTextField(
                    value: doc.generalNotes[i],
                    onCommitted: (v) => ctrl.setGeneralNoteAt(i, v),
                  ),
                ),
                InspectorGlyphButton(
                  glyph: '^',
                  onTap: () => ctrl.moveGeneralNote(i, -1),
                ),
                InspectorGlyphButton(
                  glyph: 'v',
                  onTap: () => ctrl.moveGeneralNote(i, 1),
                ),
                InspectorGlyphButton(
                  glyph: '−',
                  onTap: () => ctrl.removeGeneralNoteAt(i),
                ),
              ],
            ),
          ),
        Row(
          key: ValueKey('doc-note-add-$_noteEpoch'),
          children: [
            Expanded(
              child: MechXTextField(
                value: '',
                hint: context.strings(StringKey.inspectorGeneralNoteAddHint),
                onChanged: (v) => _note = v,
                onCommitted: (v) {
                  _note = v;
                  _addNote();
                },
              ),
            ),
          ],
        ),
        const SizedBox(height: MechXSpacing.sm),
        Align(
          alignment: Alignment.centerLeft,
          child: MechXButton(
            key: const ValueKey('doc-add-note'),
            label: context.strings(StringKey.inspectorAddGeneralNote),
            onPressed: _addNote,
          ),
        ),

        // ── Round P — the typical installation details (M-701 / E-701) ─────
        const SizedBox(height: MechXSpacing.md),
        const TypicalDetailsEditor(),
      ],
    );
  }
}

/// Round P (2026-11-28) — per typical detail: Auto / Always / Never (Auto
/// says whether it prints for this project) and one field per dimension
/// letter (blank prints 'SESUAI SPESIFIKASI'). Every edit is one settings
/// undo step ([DocumentControlController.setTypicalDetailMode] /
/// [DocumentControlController.setTypicalDetailValue]).
class TypicalDetailsEditor extends ConsumerWidget {
  const TypicalDetailsEditor({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.colors;
    final type = context.type;
    final doc = ref.watch(documentControlProvider);
    final ctrl = ref.read(documentControlProvider.notifier);
    final relevant = ref.watch(typicalDetailsRelevantProvider);
    final hasElectrical = ref.watch(typicalDetailsHasElectricalProvider);
    final english = ref.watch(localeProvider) == AppLocale.en;
    String pick(DwgTextPair p) => english ? p.$2 : p.$1;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          context.strings(StringKey.inspectorTypicalDetails),
          style: type.caption.copyWith(color: colors.textMuted),
        ),
        const SizedBox(height: MechXSpacing.xxs),
        Text(
          context.strings(StringKey.inspectorTypicalDetailsHint),
          style: type.caption.copyWith(color: colors.textMuted),
        ),
        const SizedBox(height: MechXSpacing.xs),
        for (final def in kTypicalDetailDefs.values)
          Padding(
            key: ValueKey('doc-typical-${def.id.storageName}'),
            padding: const EdgeInsets.only(bottom: MechXSpacing.sm),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  pick(kDrawingText[def.title]!),
                  style: type.caption.copyWith(color: colors.textSecondary),
                ),
                const SizedBox(height: MechXSpacing.xxs),
                Wrap(
                  spacing: MechXSpacing.xs,
                  runSpacing: MechXSpacing.xxs,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    for (final (mode, key) in const [
                      (TypicalDetailMode.auto, StringKey.typicalDetailModeAuto),
                      (
                        TypicalDetailMode.always,
                        StringKey.typicalDetailModeAlways,
                      ),
                      (
                        TypicalDetailMode.never,
                        StringKey.typicalDetailModeNever,
                      ),
                    ])
                      MechXButton(
                        key: ValueKey(
                          'doc-typical-${def.id.storageName}-${mode.storageName}',
                        ),
                        label: context.strings(key),
                        primary:
                            doc.typicalDetailOptions.modeOf(def.id) == mode,
                        tertiary:
                            doc.typicalDetailOptions.modeOf(def.id) != mode,
                        onPressed: () =>
                            ctrl.setTypicalDetailMode(def.id, mode),
                      ),
                    // Round P fix — E-701 issues only with the electrical
                    // set, whatever the mode: say so beside an Always.
                    if (def.id.sheet == TypicalDetailSheet.electrical &&
                        doc.typicalDetailOptions.modeOf(def.id) ==
                            TypicalDetailMode.always &&
                        !hasElectrical)
                      Text(
                        context.strings(StringKey.typicalDetailNoElectricalSet),
                        key: ValueKey(
                            'doc-typical-${def.id.storageName}-not-issued'),
                        style: type.caption.copyWith(color: colors.textMuted),
                      ),
                    if (doc.typicalDetailOptions.modeOf(def.id) ==
                        TypicalDetailMode.auto)
                      Text(
                        context.strings(
                          relevant.contains(def.id)
                              ? StringKey.typicalDetailPrints
                              : StringKey.typicalDetailNotDrawn,
                        ),
                        style: type.caption.copyWith(color: colors.textMuted),
                      ),
                  ],
                ),
                for (final dim in def.dimensions)
                  Padding(
                    padding: const EdgeInsets.only(top: MechXSpacing.xxs),
                    child: Row(
                      children: [
                        SizedBox(
                          width: 18,
                          child: Text(dim.letter, style: type.caption),
                        ),
                        Expanded(
                          child: MechXTextField(
                            key: ValueKey(
                              'doc-typical-${def.id.storageName}.${dim.letter}',
                            ),
                            value:
                                doc.typicalDetailOptions.valueOf(
                                  def.id,
                                  dim.letter,
                                ) ??
                                '',
                            hint:
                                '${pick(kDrawingText[dim.description]!)} - '
                                '${context.strings(StringKey.typicalDetailValueHint)}',
                            onCommitted: (v) => ctrl.setTypicalDetailValue(
                              def.id,
                              dim.letter,
                              v,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}

/// An (Indonesian, English) drawing-string pair.
typedef DwgTextPair = (String, String);

/// N23 — the compact "Model / spec" editor for the equipment schedule: one
/// row per tagged pump / fan / AHU-FCU-AC (+ the electrical panel / source
/// apparatus rows once shown) — the same tags `gatherEquipmentScheduleData`
/// assigns — each with a free-text field committing straight into
/// [equipmentModelSpecProvider] (persisted with the project). Threaded into
/// every equipment-schedule export by tag. Renders nothing when there is no
/// tagged mechanical equipment yet (the host gates its disclosure on the same
/// [visibleEquipmentSpecTargetCount]).
class EquipmentSpecCard extends ConsumerWidget {
  const EquipmentSpecCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final specs = ref.watch(equipmentModelSpecProvider);
    if (visibleEquipmentSpecTargetCount(ref) == 0) {
      return const SizedBox.shrink();
    }
    final targets = equipmentSpecTargets(ref);

    final colors = context.colors;
    final type = context.type;
    final ctrl = ref.read(equipmentModelSpecProvider.notifier);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          context.strings(StringKey.inspectorEquipmentScheduleHint),
          style: type.caption.copyWith(color: colors.textMuted),
        ),
        const SizedBox(height: MechXSpacing.sm),
        for (final t in targets)
          Padding(
            padding: const EdgeInsets.only(bottom: MechXSpacing.sm),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  '${t.tag} · ${t.service}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: type.caption.copyWith(color: colors.textSecondary),
                ),
                const SizedBox(height: MechXSpacing.xxs),
                MechXTextField(
                  value: specs[t.tag] ?? '',
                  hint: context.strings(StringKey.inspectorModelSpecHint),
                  onCommitted: (v) => ctrl.setSpec(t.tag, v),
                ),
              ],
            ),
          ),
      ],
    );
  }
}
