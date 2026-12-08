import 'package:flutter/material.dart';

import 'package:progression_tracker/core/theme/app_theme_tokens.dart';
import 'package:progression_tracker/core/theme/app_typography.dart';

/// The RPE/RIR numeric field with its mode-toggle pill overlaid on the right.
///
/// Extracted out of `ActiveExerciseCard` for two reasons: that file sits against
/// the 800-line architecture guard, and the layout trick below deserves its own
/// doc comment.
///
/// ## The "RPS" bug (P1-4)
///
/// The pill used to be a [Positioned] child of a plain [Stack]. A [Stack] sizes
/// itself to its *unpositioned* children — here just the 48px-tall numeric
/// field — so the stack was 48px wide. The pill is ~26px of text plus padding
/// inside an [InkWell] that inherits a 48px minimum tap target, so everything
/// past 48px was clipped and "RPE" painted as "RPS". The clipping scaled with
/// how much the parent row squeezed this column: at a 360px card the flex gave
/// it roughly 45px.
///
/// [Clip.none] lets the pill paint outside the 48px stack, and
/// [Transform.translate] moves it to the right edge as a paint-time transform,
/// so the parent [Row] is never asked for extra layout width. The pill sizes to
/// its text instead of inheriting a tap target it cannot use.
class RpeModeStack extends StatelessWidget {
  const RpeModeStack({
    super.key,
    required this.controller,
    required this.isRirMode,
    required this.tokens,
    required this.onToggle,
  });

  final TextEditingController controller;
  final bool isRirMode;
  final AppThemeTokens tokens;
  final VoidCallback onToggle;

  String get _label => isRirMode ? 'RIR' : 'RPE';

  @override
  Widget build(BuildContext context) {
    return Stack(
      alignment: Alignment.centerRight,
      clipBehavior: Clip.none,
      children: [
        _RpeNumberField(controller: controller, label: _label, tokens: tokens),
        Positioned.fill(
          child: Align(
            alignment: Alignment.centerRight,
            child: Transform.translate(
              offset: const Offset(4, 0),
              child: InkWell(
                onTap: onToggle,
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                  decoration: BoxDecoration(
                    color: tokens.cyanAccent.withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(tokens.radiusPill),
                    border: Border.all(
                      color: tokens.cyanAccent.withValues(alpha: 0.4),
                      width: 0.8,
                    ),
                  ),
                  // Size to the text, ignoring the inherited tap target.
                  child: ConstrainedBox(
                    constraints:
                        const BoxConstraints(minWidth: 0, minHeight: 0),
                    child: Text(
                      _label,
                      maxLines: 1,
                      softWrap: false,
                      style: TextStyle(
                        fontSize: 8,
                        fontWeight: FontWeight.w900,
                        color: tokens.cyanAccent,
                        fontFamily: AppTypography.displayFontFamily,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Minimal centred numeric field matching the card's other input fields.
class _RpeNumberField extends StatelessWidget {
  const _RpeNumberField({
    required this.controller,
    required this.label,
    required this.tokens,
  });

  final TextEditingController controller;
  final String label;
  final AppThemeTokens tokens;

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: controller,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      textAlign: TextAlign.center,
      style: TextStyle(
        color: tokens.textPrimary,
        fontSize: 15,
        fontWeight: FontWeight.w700,
        fontFamily: AppTypography.fontFamilyHeadings,
      ),
      decoration: InputDecoration(
        labelText: label,
        labelStyle: TextStyle(
          fontSize: 10,
          fontWeight: FontWeight.w700,
          color: tokens.textMuted,
          letterSpacing: 0.5,
        ),
        filled: true,
        fillColor: tokens.elevated,
        contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 12),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(tokens.radiusSm),
          borderSide: BorderSide.none,
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(tokens.radiusSm),
          borderSide: BorderSide(color: tokens.kineticAccent, width: 1.5),
        ),
      ),
    );
  }
}
