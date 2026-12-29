import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../app/router/app_router.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../core/widgets/lele_button.dart';
import '../../../core/widgets/lele_mascot.dart';
import '../../../core/widgets/motion.dart';
import 'onboarding_link.dart';
import 'onboarding_page.dart';

/// The front door: the app is Letrando, the bear is Lelê.
class SplashScreen extends StatelessWidget {
  const SplashScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final height = MediaQuery.sizeOf(context).height;
    return Scaffold(
      body: DecoratedBox(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [AppColors.orangeBright, AppColors.orange],
          ),
        ),
        child: OnboardingPage(
          actions: [
            LeleButton(
              label: 'Brincar agora',
              color: Colors.white,
              shadowColor: Colors.black26,
              textColor: AppColors.textAccent,
              onPressed: () => context.goNamed(AppRoutes.tryIt),
            ),
            OnboardingLink.signIn(context, color: AppColors.onPrimary),
          ],
          children: [
            FloatingWidget(
              child: SizedBox(
                height: (height * 0.36).clamp(120.0, 340.0),
                child: Image.asset(
                  LeleMascot.asset,
                  fit: BoxFit.contain,
                  semanticLabel: 'O mascote Lelê, um urso, lendo um livro',
                ),
              ),
            ),
            const SizedBox(height: AppSpacing.lg),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                'Letrando',
                style: AppTextStyles.baloo(
                  52,
                  color: Colors.white,
                  height: 1.1,
                ),
              ),
            ),
            Text(
              'Aprender a ler brincando',
              textAlign: TextAlign.center,
              style: AppTextStyles.subheading.copyWith(
                color: AppColors.onPrimary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
