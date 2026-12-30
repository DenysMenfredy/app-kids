import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/router/app_router.dart';
import '../../../core/platform/platform_providers.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_radius.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../core/widgets/lele_button.dart';
import '../../../core/widgets/lele_pressable.dart';
import '../application/store_catalog_provider.dart';
import '../domain/plan.dart';

class PaywallScreen extends ConsumerStatefulWidget {
  const PaywallScreen({super.key});

  @override
  ConsumerState<PaywallScreen> createState() => _PaywallScreenState();
}

class _PaywallScreenState extends ConsumerState<PaywallScreen> {
  String _selectedPlanId = 'annual';

  @override
  Widget build(BuildContext context) {
    final plans = ref.watch(storeCatalogProvider);
    final isWeb = ref.watch(isWebProvider);
    return Scaffold(
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.xxl,
            AppSpacing.md,
            AppSpacing.xxl,
            AppSpacing.xl,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Align(
                alignment: Alignment.centerLeft,
                child: LelePressable(
                  onTap: () => context.goNamed(AppRoutes.dashboard),
                  builder: (context, state) => Padding(
                    padding: const EdgeInsets.symmetric(
                      vertical: AppSpacing.xs,
                    ),
                    child: Text(
                      '← Voltar',
                      style: AppTextStyles.bodySmall.copyWith(
                        fontWeight: FontWeight.w800,
                        color: AppColors.textFaint,
                        decoration: state.highlighted
                            ? TextDecoration.underline
                            : null,
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: AppSpacing.sm),
              Center(
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.lg,
                    vertical: 7,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.purpleStrong,
                    borderRadius: BorderRadius.circular(AppRadius.chip),
                  ),
                  child: Text(
                    'LELÊ PREMIUM',
                    style: AppTextStyles.baloo(
                      12,
                      color: Colors.white,
                      letterSpacing: 0.6,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: AppSpacing.lg),
              Text(
                'Desbloqueie toda a\njornada de leitura',
                textAlign: TextAlign.center,
                style: AppTextStyles.title.copyWith(height: 1.25),
              ),
              const SizedBox(height: AppSpacing.lg),
              const _Benefit('Todos os 7 módulos até as histórias'),
              const SizedBox(height: AppSpacing.sm),
              const _Benefit('Biblioteca de livros desbloqueáveis'),
              const SizedBox(height: AppSpacing.sm),
              const _Benefit('Relatórios de progresso para os pais'),
              const SizedBox(height: AppSpacing.lg),
              if (isWeb) ...[
                Text(
                  'A assinatura do Letrando é gerenciada no app para Android, pela Google Play. Este site não realiza compras nem checkout.',
                  textAlign: TextAlign.center,
                  style: AppTextStyles.bodySmall,
                ),
                const SizedBox(height: AppSpacing.md),
              ] else if (plans.isEmpty) ...[
                Text(
                  'Os planos e preços serão exibidos quando o catálogo da Google Play ou App Store estiver configurado e disponível.',
                  textAlign: TextAlign.center,
                  style: AppTextStyles.bodySmall,
                ),
                const SizedBox(height: AppSpacing.md),
              ],
              if (!isWeb)
                for (final plan in plans) ...[
                  _PlanCard(
                    plan: plan,
                    selected: plan.id == _selectedPlanId,
                    onTap: () => setState(() => _selectedPlanId = plan.id),
                  ),
                  const SizedBox(height: AppSpacing.md),
                ],
              const SizedBox(height: AppSpacing.xs),
              LeleButton(
                label: isWeb
                    ? 'Assinatura pelo app Android'
                    : 'Assinaturas em breve',
                fontSize: 19,
                color: AppColors.purple,
                shadowColor: AppColors.purpleDark,
                enabled: false,
                onPressed: () {},
              ),
              const SizedBox(height: AppSpacing.md),
              Text(
                isWeb
                    ? 'O 1º módulo é gratuito. Para assinar ou gerenciar uma assinatura, use o app Letrando para Android na Google Play.'
                    : 'O 1º módulo é gratuito. As assinaturas serão feitas exclusivamente pela Google Play ou App Store.',
                textAlign: TextAlign.center,
                style: AppTextStyles.nunito(
                  12,
                  color: AppColors.textFaint,
                  height: 1.4,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Benefit extends StatelessWidget {
  const _Benefit(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Row(
      spacing: AppSpacing.md,
      children: [
        Container(
          width: 22,
          height: 22,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: AppColors.teal,
            borderRadius: BorderRadius.circular(AppRadius.bar),
          ),
          child: Icon(
            Icons.check_rounded,
            size: 15,
            color: AppColors.onFill(AppColors.teal),
          ),
        ),
        Expanded(
          child: Text(
            text,
            style: AppTextStyles.bodySmall.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ],
    );
  }
}

class _PlanCard extends StatelessWidget {
  const _PlanCard({
    required this.plan,
    required this.selected,
    required this.onTap,
  });

  final Plan plan;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return LelePressable(
      onTap: onTap,
      selected: selected,
      builder: (context, state) => Stack(
        clipBehavior: Clip.none,
        children: [
          AnimatedContainer(
            duration: const Duration(milliseconds: 150),
            padding: const EdgeInsets.all(AppSpacing.lg),
            decoration: BoxDecoration(
              color: selected ? AppColors.selectedFill : AppColors.surface,
              borderRadius: BorderRadius.circular(AppRadius.card),
              border: Border.all(
                color: state.focused
                    ? AppColors.textDark
                    : selected || state.hovered
                    ? AppColors.orange
                    : AppColors.border,
                width: 3,
              ),
              boxShadow: state.focused
                  ? const [BoxShadow(color: AppColors.orange, spreadRadius: 3)]
                  : null,
            ),
            child: Row(
              spacing: AppSpacing.md,
              children: [
                Container(
                  width: 24,
                  height: 24,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: selected
                          ? AppColors.orange
                          : AppColors.borderMuted,
                      width: 3,
                    ),
                  ),
                  child: selected
                      ? Container(
                          width: 10,
                          height: 10,
                          decoration: const BoxDecoration(
                            color: AppColors.orange,
                            shape: BoxShape.circle,
                          ),
                        )
                      : null,
                ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        plan.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTextStyles.subheading,
                      ),
                      Text(
                        plan.subtitle,
                        style: AppTextStyles.bodySmall.copyWith(
                          color: AppColors.textMuted,
                        ),
                      ),
                    ],
                  ),
                ),
                // Capped rather than Flexible: alongside the Expanded above
                // it would take half the free space, use only as much as the
                // price needs, and leave the remainder as dead space after
                // it — which pushed the price 204px in from the card edge on
                // a tablet.
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 140),
                  child: Text(
                    plan.price,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTextStyles.subheading.copyWith(
                      color: AppColors.textAccent,
                    ),
                  ),
                ),
              ],
            ),
          ),
          if (plan.badge != null)
            Positioned(
              top: -11,
              right: 14,
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.md,
                  vertical: AppSpacing.xs,
                ),
                decoration: BoxDecoration(
                  color: AppColors.yellow,
                  borderRadius: BorderRadius.circular(AppRadius.chip),
                ),
                child: Text(
                  plan.badge!,
                  style: AppTextStyles.micro.copyWith(
                    color: AppColors.textDark,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
