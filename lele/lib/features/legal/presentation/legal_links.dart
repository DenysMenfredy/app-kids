import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../core/widgets/lele_pressable.dart';
import '../domain/legal_document.dart';

/// Opens the texts the parent is asked to accept, next to where they accept.
class LegalLinks extends StatelessWidget {
  const LegalLinks({super.key, this.onOpen});

  /// How to show a document. By default it is pushed on the router, which
  /// keeps whatever the parent already typed on the screen below.
  final ValueChanged<LegalDocument>? onOpen;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final document in [LegalDocument.terms, LegalDocument.privacy])
          LelePressable(
            onTap: () => onOpen == null
                ? context.push('/${document.slug}')
                : onOpen!(document),
            builder: (context, state) => ConstrainedBox(
              constraints: const BoxConstraints(
                minHeight: AppSpacing.minTapTarget,
              ),
              child: Align(
                alignment: Alignment.centerLeft,
                widthFactor: 1,
                heightFactor: 1,
                child: Text(
                  document == LegalDocument.terms
                      ? 'Ler os Termos de Uso'
                      : 'Ler a Política de Privacidade',
                  style: AppTextStyles.bodySmall.copyWith(
                    fontWeight: FontWeight.w700,
                    color: AppColors.textAccent,
                    decoration: TextDecoration.underline,
                    decorationColor: AppColors.textAccent,
                    decorationThickness: state.highlighted ? 2 : 1,
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}
