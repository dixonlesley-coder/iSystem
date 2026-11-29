/// The grid-line LABEL dialog (round K): rename one gridline — 1 to 3 letters
/// or digits, unique within its family on the sheet. No Material: a
/// [showGeneralDialog] card themed with [MechXTheme], the offset dialog's
/// idiom.
library;

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../store/grid_store.dart';
import '../../store/grid_tool_store.dart' show gridRefusalText;
import '../theme/design_tokens.dart';
import '../theme/mechx_theme.dart';
import '../widgets/mechx_button.dart';
import '../widgets/mechx_text_field.dart';

/// Open the label dialog for gridline [lineId]. No-op if the line is gone.
Future<void> showGridLabelDialog(
  BuildContext context,
  WidgetRef ref,
  String lineId,
) {
  if (!ref.read(gridLinesProvider).any((l) => l.id == lineId)) {
    return Future.value();
  }
  final theme = MechXTheme.of(context);
  return showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'Grid line label',
    barrierColor: theme.colors.scrim,
    transitionDuration: MechXMotion.appear,
    pageBuilder: (ctx, _, _) => MechXTheme(
      data: theme,
      child: Center(child: _GridLabelDialog(lineId: lineId)),
    ),
    transitionBuilder: (ctx, anim, _, child) {
      final curved = CurvedAnimation(parent: anim, curve: MechXMotion.standard);
      return FadeTransition(opacity: curved, child: child);
    },
  );
}

class _GridLabelDialog extends ConsumerStatefulWidget {
  final String lineId;
  const _GridLabelDialog({required this.lineId});

  @override
  ConsumerState<_GridLabelDialog> createState() => _GridLabelDialogState();
}

class _GridLabelDialogState extends ConsumerState<_GridLabelDialog> {
  late String _text = ref
      .read(gridLinesProvider)
      .firstWhere((l) => l.id == widget.lineId)
      .label;
  String? _error;

  void _apply() {
    final r = ref.read(gridLinesProvider.notifier).rename(widget.lineId, _text);
    if (!r.ok) {
      setState(() => _error = gridRefusalText(r));
      return;
    }
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final type = context.type;
    return Container(
      width: 300,
      padding: const EdgeInsets.all(MechXSpacing.lg),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: MechXRadii.card,
        boxShadow: MechXShadow.popover,
        border: Border.all(color: colors.border),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Grid line label',
              style: type.title.copyWith(color: colors.textPrimary)),
          const SizedBox(height: MechXSpacing.xs),
          Text('1 to 3 letters or digits.',
              style: type.caption.copyWith(color: colors.textMuted)),
          const SizedBox(height: MechXSpacing.md),
          MechXTextField(
            value: _text,
            autofocus: true,
            onChanged: (v) => setState(() {
              _text = v;
              _error = null;
            }),
            onSubmitted: _apply,
          ),
          if (_error != null) ...[
            const SizedBox(height: MechXSpacing.xs),
            Text(_error!, style: type.caption.copyWith(color: colors.danger)),
          ],
          const SizedBox(height: MechXSpacing.lg),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              MechXButton(
                label: 'Cancel',
                tertiary: true,
                onPressed: () => Navigator.of(context).pop(),
              ),
              const SizedBox(width: MechXSpacing.xs),
              MechXButton(label: 'Rename', primary: true, onPressed: _apply),
            ],
          ),
        ],
      ),
    );
  }
}
