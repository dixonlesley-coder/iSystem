/// Round L — the Straighten confirm BAR: a floating glass bar over the Layout
/// canvas while a Straighten preview is open ([straightenPreviewProvider]).
/// It states what Apply will do — "Straighten N runs · +X.X m · +N elbows
/// (M at 45 degrees) · K left as drawn" — with an "Allow 45" toggle, Apply
/// and Cancel.
///
/// App-shell-local like the shortcuts / export sheets: a non-layout [Stack]
/// layer that renders NOTHING while no preview is open (goldens unchanged).
/// The bar HOLDS primary focus while open and answers Enter (Apply) and Esc
/// (Cancel) itself, so the canvas underneath never sees those keys. There is
/// no scrim: the canvas stays visible (and pannable) behind it.
library;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../store/electrical_store.dart'
    show WorkspaceView, workspaceViewProvider;
import '../../store/straighten_store.dart';
import '../canvas/text_entry_guard.dart' show isTextEntryFocused;
import '../strings/app_strings.dart';
import '../theme/design_tokens.dart';
import '../theme/mechx_theme.dart';
import '../widgets/glass_surface.dart';
import '../widgets/mechx_button.dart';
import 'nav_rail.dart' show ShellSection, shellSectionProvider;

/// The one-line statement of [summary], localised.
String straightenBarText(MechXStringsData s, StraightenSummary summary) {
  final parts = <String>[
    summary.runs == 1
        ? s(StringKey.straightenBarRunOne)
        : s.format(StringKey.straightenBarRuns, {'n': summary.runs}),
    summary.addedMetres == null
        ? s(StringKey.straightenBarUncalibrated)
        : s.format(StringKey.straightenBarAddedM,
            {'m': summary.addedMetres!.toStringAsFixed(1)}),
    summary.runs == 1
        ? s.format(StringKey.straightenBarElbowOne, {'k': summary.knees})
        : s.format(StringKey.straightenBarElbows,
            {'n': summary.runs, 'k': summary.knees}),
    if (summary.leftAsDrawn > 0)
      s.format(StringKey.straightenBarLeft, {'k': summary.leftAsDrawn}),
    if (summary.hotBranches > 0)
      s.format(
          StringKey.straightenBarHotBranches, {'k': summary.hotBranches}),
  ];
  return parts.join(' · ');
}

class StraightenBarOverlay extends ConsumerWidget {
  const StraightenBarOverlay({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Leaving the Layout canvas closes the preview (nothing is applied).
    ref.listen(workspaceViewProvider, (_, next) {
      if (next != WorkspaceView.plan) {
        ref.read(straightenPreviewProvider.notifier).cancel();
      }
    });
    ref.listen(shellSectionProvider, (_, next) {
      if (next != ShellSection.design) {
        ref.read(straightenPreviewProvider.notifier).cancel();
      }
    });
    final request = ref.watch(straightenPreviewProvider);
    final summary = ref.watch(straightenPreviewSummaryProvider);
    if (request == null || summary == null) return const SizedBox.shrink();
    final colors = context.colors;
    final type = context.type;
    final s = context.strings;
    final ctl = ref.read(straightenPreviewProvider.notifier);
    return Positioned(
      left: 0,
      right: 0,
      bottom: MechXSpacing.xxl + MechXSpacing.md,
      child: Center(
        child: _ClaimFocus(
          onKeyEvent: (_, event) {
            if (event is! KeyDownEvent) return KeyEventResult.handled;
            if (event.logicalKey == LogicalKeyboardKey.enter ||
                event.logicalKey == LogicalKeyboardKey.numpadEnter) {
              ctl.apply();
            } else if (event.logicalKey == LogicalKeyboardKey.escape) {
              ctl.cancel();
            }
            // Every other key stops here: no tool key acts on the canvas
            // behind an open preview.
            return KeyEventResult.handled;
          },
          child: GlassSurface(
            key: const ValueKey('straighten-bar'),
            borderRadius: MechXRadii.card,
            blurSigma: MechXGlass.blurSigmaLight,
            shadow: MechXShadow.popover,
            overPaper: true,
            child: Padding(
              padding: const EdgeInsets.symmetric(
                  horizontal: MechXSpacing.md, vertical: MechXSpacing.sm),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Flexible(
                    child: Text(
                      straightenBarText(s, summary),
                      key: const ValueKey('straighten-bar-text'),
                      style: type.body.copyWith(color: colors.textPrimary),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  const SizedBox(width: MechXSpacing.md),
                  _Allow45Toggle(
                    label: s(StringKey.straightenAllow45),
                    selected: request.allow45,
                    onTap: () => ctl.setAllow45(!request.allow45),
                  ),
                  const SizedBox(width: MechXSpacing.sm),
                  MechXButton(
                    key: const ValueKey('straighten-cancel'),
                    label: s(StringKey.straightenCancel),
                    onPressed: ctl.cancel,
                  ),
                  const SizedBox(width: MechXSpacing.sm),
                  MechXButton(
                    key: const ValueKey('straighten-apply'),
                    label: s(StringKey.straightenApply),
                    primary: true,
                    onPressed: summary.runs == 0 ? null : ctl.apply,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The tinted selected-segment toggle idiom (as the Draw panel's Ortho).
class _Allow45Toggle extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _Allow45Toggle({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final type = context.type;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        key: const ValueKey('straighten-allow45'),
        onTap: onTap,
        behavior: HitTestBehavior.opaque,
        child: Container(
          padding: EdgeInsets.symmetric(
            horizontal: MechXSpacing.sm + 4 - (selected ? 1 : 0),
            vertical: MechXSpacing.xs + 2 - (selected ? 1 : 0),
          ),
          decoration: BoxDecoration(
            color: selected ? colors.accentMuted : colors.surfaceHover,
            borderRadius: MechXRadii.control,
            border: Border.all(
              color: selected ? colors.accent : const Color(0x00000000),
              width: selected ? 2 : 1,
            ),
          ),
          child: Text(
            label,
            style: type.label.copyWith(
              color: selected ? colors.accent : colors.textPrimary,
              fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
            ),
          ),
        ),
      ),
    );
  }
}

/// A [Focus] that CLAIMS primary focus when mounted (a post-frame request,
/// not `autofocus`: the canvas already holds focus when the bar opens) and
/// hands it back to the previous holder when it goes.
class _ClaimFocus extends StatefulWidget {
  final FocusOnKeyEventCallback onKeyEvent;
  final Widget child;
  const _ClaimFocus({required this.onKeyEvent, required this.child});

  @override
  State<_ClaimFocus> createState() => _ClaimFocusState();
}

class _ClaimFocusState extends State<_ClaimFocus> {
  final _node = FocusNode(debugLabel: 'straighten-bar');
  FocusNode? _previous;

  @override
  void initState() {
    super.initState();
    _previous = FocusManager.instance.primaryFocus;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _node.requestFocus();
    });
    // Round L fix (2026-11-28) — the bar HOLDS primary focus while it is
    // open: a click on the canvas behind the preview used to take focus
    // away, after which Enter / Esc (and every tool key) went to the canvas
    // with the preview still showing. Focus that leaves is claimed back on
    // the next frame — except for a text field (the command palette's
    // filter, an inspector field), which keeps its own typing.
    _node.addListener(_reclaim);
  }

  void _reclaim() {
    if (_node.hasFocus || _reclaimQueued) return;
    _reclaimQueued = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _reclaimQueued = false;
      if (!mounted || _node.hasFocus || isTextEntryFocused()) return;
      _node.requestFocus();
    });
  }

  bool _reclaimQueued = false;

  @override
  void dispose() {
    final previous = _previous;
    if (previous != null && previous.context != null && previous.canRequestFocus) {
      previous.requestFocus();
    }
    _node.removeListener(_reclaim);
    _node.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Focus(
        focusNode: _node,
        onKeyEvent: widget.onKeyEvent,
        child: widget.child,
      );
}
