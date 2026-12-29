import 'package:flutter/material.dart';

import '../theme/app_colors.dart';
import 'lele_pressable.dart';

/// The round "hear it again" button beside a spoken instruction.
class SpeakButton extends StatelessWidget {
  const SpeakButton({super.key, required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return LelePressable(
      onTap: onTap,
      semanticLabel: 'Ouvir o som da letra',
      excludeSemantics: true,
      builder: (context, state) => Container(
        width: 52,
        height: 52,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: AppColors.teal,
          shape: BoxShape.circle,
          border: state.focused
              ? Border.all(color: AppColors.textDark, width: 3)
              : null,
          boxShadow: [
            if (state.focused)
              const BoxShadow(color: AppColors.orange, spreadRadius: 4),
            const BoxShadow(color: AppColors.tealDark, offset: Offset(0, 4)),
          ],
        ),
        child: Icon(
          Icons.volume_up_rounded,
          size: 26,
          color: AppColors.onFill(AppColors.teal),
        ),
      ),
    );
  }
}
