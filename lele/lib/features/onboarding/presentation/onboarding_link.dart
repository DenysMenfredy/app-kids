import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../app/router/app_router.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../core/widgets/lele_pressable.dart';

/// A quiet text link under an onboarding screen's main button.
class OnboardingLink extends StatelessWidget {
  const OnboardingLink({
    super.key,
    required this.label,
    required this.onTap,
    this.color = AppColors.textFaint,
  });

  /// The way out for a family that already has an account.
  OnboardingLink.signIn(
    BuildContext context, {
    super.key,
    this.color = AppColors.textFaint,
  }) : label = 'Já tenho conta',
       onTap = (() => context.goNamed(AppRoutes.login));

  final String label;
  final VoidCallback onTap;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return LelePressable(
      onTap: onTap,
      builder: (context, state) => ConstrainedBox(
        constraints: const BoxConstraints(minHeight: AppSpacing.minTapTarget),
        child: Center(
          widthFactor: 1,
          heightFactor: 1,
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.md),
            child: Text(
              label,
              textAlign: TextAlign.center,
              style: AppTextStyles.bodySmall.copyWith(
                fontWeight: FontWeight.w700,
                color: color,
                decoration: state.highlighted ? TextDecoration.underline : null,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
