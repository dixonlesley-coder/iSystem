import 'package:flutter/widgets.dart';

import '../theme/design_tokens.dart';
import '../theme/mechx_theme.dart';
import 'mechx_focus_ring.dart';

/// A tool/toggle button whose SELECTED state uses the tinted selected-segment
/// idiom — an `accentMuted` fill + an accent border + an accent label, the same
/// "selected" look the service chips / segmented controls already use — rather
/// than a solid-accent [MechXButton] fill (F1). Unselected, it matches the
/// default gray [MechXButton] at rest (a soft `surfaceHover` fill, no visible
/// border), and a transparent 1-px border keeps the button the exact same size
/// in both states so it never jumps when toggled. Shared by the Draw
/// panel's tool toggles and the Grid section (round K).
class TintedToggle extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const TintedToggle({
    super.key,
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
      child: MechXFocusRing(
        onActivated: onTap,
        borderRadius: MechXRadii.control,
        child: GestureDetector(
          onTap: onTap,
          behavior: HitTestBehavior.opaque,
          child: Container(
            padding: EdgeInsets.symmetric(
              // Match the default MechXButton padding, compensating the heavier
              // selected border so the toggle never resizes between states.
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
      ),
    );
  }
}
