import 'package:flutter/material.dart';

import '../theme/app_colors.dart';
import '../theme/app_radius.dart';
import '../theme/app_text_styles.dart';
import 'lele_pressable.dart';
import 'motion.dart';

/// A letter the child taps: it bursts when right and shakes when wrong.
class LetterCard extends StatelessWidget {
  const LetterCard({
    super.key,
    required this.letter,
    required this.picked,
    required this.correct,
    required this.wrongAttempts,
    required this.onTap,
  });

  final String letter;
  final bool picked;
  final bool correct;
  final int wrongAttempts;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final isRight = picked && correct;
    final isWrong = picked && !correct;

    return LelePressable(
      onTap: onTap,
      selected: picked,
      semanticLabel: 'Letra $letter',
      // The glyph is already the label; without this the card announces
      // itself twice.
      excludeSemantics: true,
      builder: (context, state) {
        final card = AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: isRight ? AppColors.green : AppColors.surface,
            borderRadius: BorderRadius.circular(AppRadius.panel),
            border: Border.all(
              color: isRight
                  ? AppColors.greenDark
                  : isWrong
                  ? AppColors.red
                  : state.focused || state.hovered
                  ? AppColors.orange
                  : AppColors.border,
              width: 3,
            ),
            boxShadow: [
              if (state.focused)
                const BoxShadow(color: AppColors.orange, spreadRadius: 4),
              BoxShadow(
                color: isRight
                    ? AppColors.greenDark
                    : isWrong
                    ? AppColors.redPale
                    : AppColors.border,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          child: Text(
            letter,
            style: AppTextStyles.letterGlyph.copyWith(
              color: isRight
                  ? AppColors.onFill(AppColors.green)
                  : isWrong
                  ? AppColors.red
                  : AppColors.textDark,
            ),
          ),
        );

        return BurstOverlay(
          trigger: isRight ? letter : null,
          colors: AppColors.celebration,
          child: isRight
              ? PopIn(child: card)
              : ShakeWidget(
                  trigger: isWrong ? wrongAttempts : null,
                  child: card,
                ),
        );
      },
    );
  }
}
