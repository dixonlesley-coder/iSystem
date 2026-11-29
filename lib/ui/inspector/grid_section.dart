/// The inspector's **Grid** section (round K): the structural grid of the
/// current sheet — the tool toggle, the Columns / Rows lists (label, spacing
/// from the previous line, delete), the typed Offset entry, and the sheet-wide
/// actions (Renumber, Move grid, Copy grid to sheets, Use reference lines as
/// grid).
///
/// Built ONLY while the sheet has a gridline or the grid tool is armed, so a
/// grid-free project's inspector is unchanged (the tool is armed from the
/// Draw panel's 'Grid' toggle, key A or the command palette).
library;

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mechx_engine/geometry/structural_grid.dart';

import '../../report/reference_grid_builder.dart';
import '../../store/grid_store.dart';
import '../../store/grid_tool_store.dart';
import '../../store/layer_store.dart';
import '../../store/project_store.dart';
import '../../store/reference_line_store.dart';
import '../../store/sheets_store.dart';
import '../theme/design_tokens.dart';
import '../theme/mechx_theme.dart';
import '../widgets/mechx_button.dart';
import '../widgets/mechx_focus_ring.dart';
import '../widgets/mechx_text_field.dart';
import '../widgets/tinted_toggle.dart';
import 'disclosure_header.dart';

/// The spacing read-out between a line and the previous one of its family:
/// whole millimetres through the sheet's scale, else sheet pixels.
String gridSpacingText(double deltaPx, double? metersPerPixel) {
  if (metersPerPixel == null || metersPerPixel <= 0) {
    return '${deltaPx.toStringAsFixed(0)} px';
  }
  return '${(deltaPx * metersPerPixel * 1000).round()} mm';
}

/// The sentence the status line shows after 'Copy grid to sheets'.
String gridCopySummary(GridCopyResult r) {
  String sheets(int n) => n == 1 ? '1 sheet' : '$n sheets';
  final parts = <String>['Copied to ${sheets(r.copied)}'];
  if (r.skipped.isNotEmpty) {
    parts.add('${r.skipped.length} skipped (no shared scale)');
  }
  if (r.droppedLines > 0) {
    parts.add(r.droppedLines == 1
        ? '1 line outside the sheet was left out'
        : '${r.droppedLines} lines outside the sheet were left out');
  }
  if (r.copiedByScale > 0) {
    parts.add('check alignment on sheets copied by scale');
  }
  return parts.join('; ');
}

class GridSection extends ConsumerStatefulWidget {
  const GridSection({super.key});

  @override
  ConsumerState<GridSection> createState() => _GridSectionState();
}

class _GridSectionState extends ConsumerState<GridSection> {
  /// Rename errors by line id.
  final Map<String, String> _errors = {};

  /// The 'Copy grid to sheets' checklist, or null while it is closed.
  Set<String>? _copyTargets;
  String? _status;

  void _copyTo(String fromSheetId, Iterable<String> targets) {
    final sheets = ref.read(sheetsControllerProvider).sheets;
    final r = ref.read(gridLinesProvider.notifier).copyToSheets(
          fromSheetId: fromSheetId,
          toSheetIds: targets,
          calibrations: ref.read(projectControllerProvider).calibrations,
          sheets: {for (final s in sheets) s.id: s},
        );
    setState(() {
      _copyTargets = null;
      _status = gridCopySummary(r);
    });
  }

  @override
  Widget build(BuildContext context) {
    final sheet = ref.watch(sheetsContentProvider).current;
    if (sheet == null) return const SizedBox.shrink();
    final all = ref.watch(gridLinesProvider);
    final lines = [for (final l in all) if (l.sheetId == sheet.id) l];
    final gridMode = ref.watch(gridModeProvider);
    if (lines.isEmpty && !gridMode) return const SizedBox.shrink();

    final colors = context.colors;
    final type = context.type;
    final mechanical = ref.watch(activeDisciplineProvider).isMechanical;
    final tool = ref.watch(gridToolProvider);
    final selected = ref.watch(selectedGridLineProvider);
    final mpp = ref
        .watch(projectControllerProvider)
        .calibrationFor(sheet.id)
        ?.metersPerPixel;
    final ctrl = ref.read(gridLinesProvider.notifier);
    final others = [
      for (final s in ref.watch(sheetsContentProvider).sheets)
        if (s.id != sheet.id) s,
    ];
    final legacy = lines.isEmpty
        ? buildReferenceGrid(ref.watch(referenceLinesProvider), sheet.id)
        : null;

    Widget caption(String text) =>
        Text(text, style: type.caption.copyWith(color: colors.textMuted));

    Widget family(String title, GridFamily f) {
      final mine = [for (final l in lines) if (l.family == f) l];
      if (mine.isEmpty) return const SizedBox.shrink();
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          caption(title),
          const SizedBox(height: MechXSpacing.xs),
          for (var i = 0; i < mine.length; i++)
            _GridLineRow(
              key: ValueKey('grid-row-${mine[i].id}'),
              line: mine[i],
              spacing: i == 0
                  ? 'first'
                  : gridSpacingText(
                      mine[i].position - mine[i - 1].position, mpp),
              selected: selected?.id == mine[i].id,
              error: _errors[mine[i].id],
              onSelect: () =>
                  ref.read(gridToolProvider.notifier).select(mine[i].id),
              onRename: (text) {
                final r = ctrl.rename(mine[i].id, text);
                setState(() {
                  if (r.ok) {
                    _errors.remove(mine[i].id);
                  } else {
                    _errors[mine[i].id] = gridRefusalText(r);
                  }
                });
              },
              onDelete: () {
                ctrl.remove(mine[i].id);
                if (selected?.id == mine[i].id) {
                  ref.read(gridToolProvider.notifier).select(null);
                }
              },
            ),
          const SizedBox(height: MechXSpacing.sm),
        ],
      );
    }

    return DisclosureSection(
      name: 'Grid',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: MechXSpacing.xs,
            runSpacing: MechXSpacing.xs,
            children: [
              TintedToggle(
                key: const ValueKey('grid-section-toggle'),
                label: 'Place grid lines',
                selected: gridMode,
                onTap: () {
                  if (gridMode) {
                    ref.read(gridModeProvider.notifier).set(false);
                  } else {
                    armGridTool(ref.read);
                  }
                },
              ),
            ],
          ),
          if (!mechanical) ...[
            const SizedBox(height: MechXSpacing.xs),
            caption(kGridToolLayerHint),
          ],
          const SizedBox(height: MechXSpacing.sm),
          family('Columns', GridFamily.column),
          family('Rows', GridFamily.row),
          if (lines.isNotEmpty) ...[
            caption(selected == null
                ? 'Offset (mm) - select a line to measure from'
                : 'Offset from ${selected.label} (mm)'),
            const SizedBox(height: MechXSpacing.xs),
            Row(
              children: [
                Expanded(
                  child: MechXTextField(
                    key: const ValueKey('grid-offset-field'),
                    value: '${tool.negative && tool.typed.isNotEmpty ? '-' : ''}'
                        '${tool.typed}',
                    hint: '6000',
                    onChanged: (v) =>
                        ref.read(gridToolProvider.notifier).setTyped(v),
                    onSubmitted: () => gridCommitTypedOffset(ref.read),
                  ),
                ),
                const SizedBox(width: MechXSpacing.xs),
                MechXButton(
                  label: 'Add',
                  onPressed: selected == null || tool.offsetMm == null
                      ? null
                      : () => gridCommitTypedOffset(ref.read),
                ),
              ],
            ),
            const SizedBox(height: MechXSpacing.sm),
          ],
          if (tool.message != null) ...[
            Text(tool.message!,
                style: type.caption.copyWith(color: colors.danger)),
            const SizedBox(height: MechXSpacing.sm),
          ],
          Wrap(
            spacing: MechXSpacing.xs,
            runSpacing: MechXSpacing.xs,
            children: [
              if (lines.isNotEmpty) ...[
                MechXButton(
                  label: 'Renumber',
                  onPressed: () {
                    ctrl.renumber(sheet.id, GridFamily.column);
                    ctrl.renumber(sheet.id, GridFamily.row);
                  },
                ),
                MechXButton(
                  label: 'Move grid...',
                  onPressed: mechanical
                      ? () {
                          armGridTool(ref.read);
                          ref.read(gridToolProvider.notifier).armMove(true);
                        }
                      : null,
                ),
                if (others.isNotEmpty) ...[
                  MechXButton(
                    label: 'Copy grid to sheets...',
                    onPressed: () => setState(() => _copyTargets =
                        _copyTargets == null
                            ? {for (final s in others) s.id}
                            : null),
                  ),
                  MechXButton(
                    label: 'Copy grid to all sheets',
                    onPressed: () =>
                        _copyTo(sheet.id, [for (final s in others) s.id]),
                  ),
                ],
              ],
              if (legacy != null && !legacy.isEmpty)
                MechXButton(
                  label: 'Use reference lines as grid',
                  onPressed: () => ctrl.adoptReferenceLines(sheet.id, legacy),
                ),
            ],
          ),
          if (_copyTargets != null) ...[
            const SizedBox(height: MechXSpacing.sm),
            caption('Replace the grid on:'),
            const SizedBox(height: MechXSpacing.xs),
            for (final s in others)
              _CheckRow(
                key: ValueKey('grid-copy-${s.id}'),
                label: s.name,
                checked: _copyTargets!.contains(s.id),
                onTap: () => setState(() {
                  if (!_copyTargets!.remove(s.id)) _copyTargets!.add(s.id);
                }),
              ),
            const SizedBox(height: MechXSpacing.xs),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                MechXButton(
                  label: 'Cancel',
                  tertiary: true,
                  onPressed: () => setState(() => _copyTargets = null),
                ),
                const SizedBox(width: MechXSpacing.xs),
                MechXButton(
                  label: 'Copy',
                  primary: true,
                  onPressed: _copyTargets!.isEmpty
                      ? null
                      : () => _copyTo(sheet.id, _copyTargets!.toList()),
                ),
              ],
            ),
          ],
          if (_status != null) ...[
            const SizedBox(height: MechXSpacing.sm),
            caption(_status!),
          ],
          const SizedBox(height: MechXSpacing.lg),
        ],
      ),
    );
  }
}

class _GridLineRow extends StatelessWidget {
  final GridLine line;
  final String spacing;
  final bool selected;
  final String? error;
  final VoidCallback onSelect;
  final ValueChanged<String> onRename;
  final VoidCallback onDelete;

  const _GridLineRow({
    super.key,
    required this.line,
    required this.spacing,
    required this.selected,
    required this.error,
    required this.onSelect,
    required this.onRename,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final type = context.type;
    return Padding(
      padding: const EdgeInsets.only(bottom: MechXSpacing.xs),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              SizedBox(
                width: 56,
                child: MechXTextField(
                  value: line.label,
                  onCommitted: onRename,
                ),
              ),
              const SizedBox(width: MechXSpacing.sm),
              Expanded(
                child: MechXFocusRing(
                  onActivated: onSelect,
                  borderRadius: MechXRadii.control,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: onSelect,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: MechXSpacing.sm,
                        vertical: MechXSpacing.xs,
                      ),
                      decoration: BoxDecoration(
                        color: selected
                            ? colors.accentMuted
                            : const Color(0x00000000),
                        borderRadius: MechXRadii.control,
                      ),
                      child: Text(
                        spacing,
                        style: MechXTypography.tabular(
                          type.caption.copyWith(
                            color:
                                selected ? colors.accent : colors.textSecondary,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              MechXButton(label: 'Delete', tertiary: true, onPressed: onDelete),
            ],
          ),
          if (error != null)
            Padding(
              padding: const EdgeInsets.only(top: MechXSpacing.xs),
              child: Text(error!,
                  style: type.caption.copyWith(color: colors.danger)),
            ),
        ],
      ),
    );
  }
}

/// A checklist row with a custom-painted box (no Material checkbox).
class _CheckRow extends StatelessWidget {
  final String label;
  final bool checked;
  final VoidCallback onTap;

  const _CheckRow({
    super.key,
    required this.label,
    required this.checked,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final type = context.type;
    return MechXFocusRing(
      onActivated: onTap,
      borderRadius: MechXRadii.control,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: MechXSpacing.xs),
          child: Row(
            children: [
              Container(
                width: 14,
                height: 14,
                decoration: BoxDecoration(
                  color: checked ? colors.accent : const Color(0x00000000),
                  borderRadius: BorderRadius.circular(3),
                  border: Border.all(
                    color: checked ? colors.accent : colors.border,
                    width: 1.5,
                  ),
                ),
              ),
              const SizedBox(width: MechXSpacing.sm),
              Expanded(
                child: Text(
                  label,
                  overflow: TextOverflow.ellipsis,
                  style: type.caption.copyWith(color: colors.textPrimary),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
