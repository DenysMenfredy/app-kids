import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../app/router/app_router.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_radius.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../core/widgets/lele_button.dart';
import 'onboarding_link.dart';
import 'onboarding_page.dart';

/// Speaks to the parent, right after the child has played: what the app does
/// and why it needs an account.
class WelcomeScreen extends StatelessWidget {
  const WelcomeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final height = MediaQuery.sizeOf(context).height;
    return Scaffold(
      body: OnboardingPage(
        actions: [
          LeleButton(
            label: 'Criar conta',
            onPressed: () => context.goNamed(AppRoutes.register),
          ),
          OnboardingLink.signIn(context),
        ],
        children: [
          if (height >= 480)
            SizedBox(
              height: (height * 0.27).clamp(96.0, 280.0),
              child: Image.asset(
                'assets/images/onboarding/reading_together.png',
                fit: BoxFit.contain,
                semanticLabel: 'Pai e filha lendo juntos no tablet',
              ),
            ),
          const SizedBox(height: AppSpacing.lg),
          Text(
            'Agora é com você',
            textAlign: TextAlign.center,
            style: AppTextStyles.title,
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            'Crie sua conta para montar a jornada de leitura.',
            textAlign: TextAlign.center,
            style: AppTextStyles.subtitle,
          ),
          const SizedBox(height: AppSpacing.xl),
          const _Benefit(
            icon: Icons.schedule_rounded,
            fill: AppColors.yellow,
            title: '15 minutos por dia',
            body: 'Das primeiras letras às primeiras histórias.',
          ),
          const SizedBox(height: AppSpacing.md),
          const _Benefit(
            icon: Icons.touch_app_rounded,
            fill: AppColors.teal,
            title: 'Aprender brincando',
            body: 'Tocar, ligar, traçar e escutar.',
          ),
          const SizedBox(height: AppSpacing.md),
          const _Benefit(
            icon: Icons.insights_rounded,
            fill: AppColors.purple,
            title: 'Você acompanha tudo',
            body: 'O progresso de cada criança, sem ranking.',
          ),
        ],
      ),
    );
  }
}

class _Benefit extends StatelessWidget {
  const _Benefit({
    required this.icon,
    required this.fill,
    required this.title,
    required this.body,
  });

  final IconData icon;
  final Color fill;
  final String title;
  final String body;

  @override
  Widget build(BuildContext context) {
    return MergeSemantics(
      child: Row(
        spacing: AppSpacing.lg,
        children: [
          Container(
            width: 48,
            height: 48,
            decoration: BoxDecoration(
              color: fill,
              borderRadius: BorderRadius.circular(AppRadius.control),
            ),
            child: Icon(icon, color: AppColors.onFill(fill)),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: AppTextStyles.subheading),
                Text(body, style: AppTextStyles.subtitle),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
