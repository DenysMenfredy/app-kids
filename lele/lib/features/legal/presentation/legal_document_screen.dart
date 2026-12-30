import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_radius.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../core/widgets/lele_icon_button.dart';
import '../domain/legal_document.dart';

/// Shows one legal text from the app bundle, so it opens without internet and
/// without sending anyone out of the app.
class LegalDocumentScreen extends StatefulWidget {
  const LegalDocumentScreen({super.key, required this.document, this.onClose});

  final LegalDocument document;

  /// Set where there is no navigator to go back with.
  final VoidCallback? onClose;

  @override
  State<LegalDocumentScreen> createState() => _LegalDocumentScreenState();
}

class _LegalDocumentScreenState extends State<LegalDocumentScreen> {
  Future<List<LegalBlock>>? _blocks;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _blocks ??= DefaultAssetBundle.of(
      context,
    ).loadString(widget.document.asset).then(parseLegalMarkdown);
  }

  void _close() {
    final onClose = widget.onClose;
    if (onClose != null) return onClose();
    context.canPop() ? context.pop() : context.go('/');
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.cream,
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    AppSpacing.xxl,
                    AppSpacing.md,
                    AppSpacing.xxl,
                    AppSpacing.sm,
                  ),
                  // Its own node: over the consent gate there is no route to
                  // keep a screen reader from taking the whole page as "Voltar".
                  child: Semantics(
                    container: true,
                    child: LeleIconButton(
                      icon: Icons.arrow_back_rounded,
                      semanticLabel: 'Voltar',
                      alignment: Alignment.centerLeft,
                      onPressed: _close,
                    ),
                  ),
                ),
                Expanded(
                  child: FutureBuilder(
                    future: _blocks,
                    builder: (context, snapshot) {
                      if (snapshot.hasError) {
                        return const Padding(
                          padding: EdgeInsets.all(AppSpacing.xxl),
                          child: Text(
                            'Não foi possível abrir o texto. Feche e abra o '
                            'app para tentar novamente.',
                          ),
                        );
                      }
                      final blocks = snapshot.data;
                      if (blocks == null) {
                        return const Center(child: CircularProgressIndicator());
                      }
                      return ListView(
                        padding: const EdgeInsets.fromLTRB(
                          AppSpacing.xxl,
                          0,
                          AppSpacing.xxl,
                          AppSpacing.xxxl,
                        ),
                        children: [
                          if (!legalTextsApproved) const _DraftNotice(),
                          for (final block in blocks) _Block(block),
                        ],
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _DraftNotice extends StatelessWidget {
  const _DraftNotice();

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: AppSpacing.lg),
      padding: const EdgeInsets.all(AppSpacing.lg),
      decoration: BoxDecoration(
        color: AppColors.yellowBright,
        borderRadius: BorderRadius.circular(AppRadius.field),
      ),
      child: Text(
        legalDraftNotice,
        style: AppTextStyles.bodySmall.copyWith(
          fontWeight: FontWeight.w700,
          color: AppColors.textDark,
        ),
      ),
    );
  }
}

class _Block extends StatelessWidget {
  const _Block(this.block);

  final LegalBlock block;

  @override
  Widget build(BuildContext context) {
    final body = AppTextStyles.body.copyWith(
      color: AppColors.textDark,
      height: 1.5,
    );
    return switch (block) {
      LegalHeading(:final level, :final text) => Padding(
        padding: EdgeInsets.only(
          top: level == 1 ? 0 : AppSpacing.lg,
          bottom: AppSpacing.sm,
        ),
        child: Semantics(
          header: true,
          child: _text(text, switch (level) {
            1 => AppTextStyles.screenTitle,
            2 => AppTextStyles.heading,
            _ => AppTextStyles.subheading,
          }),
        ),
      ),
      LegalParagraph(:final text) => Padding(
        padding: const EdgeInsets.only(bottom: AppSpacing.md),
        child: _text(text, body),
      ),
      LegalQuote(:final text) => _panel(_text(text, body)),
      LegalList(:final items) => Padding(
        padding: const EdgeInsets.only(bottom: AppSpacing.md),
        child: Column(
          children: [
            for (final item in items)
              Padding(
                padding: const EdgeInsets.only(bottom: AppSpacing.xs),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    ExcludeSemantics(child: Text('•  ', style: body)),
                    Expanded(child: _text(item, body)),
                  ],
                ),
              ),
          ],
        ),
      ),
      // Three columns do not fit a phone: each row becomes its own card, with
      // the first cell as the title and the rest labelled by their column.
      LegalTable(:final header, :final rows) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final row in rows)
            _panel(
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _text(row.first, body.copyWith(fontWeight: FontWeight.w800)),
                  for (var i = 1; i < row.length; i++) ...[
                    const SizedBox(height: AppSpacing.sm),
                    _text([
                      ...header[i],
                      const LegalSpan(': '),
                    ], AppTextStyles.bodySmall),
                    _text(row[i], body),
                  ],
                ],
              ),
            ),
        ],
      ),
    };
  }

  Widget _panel(Widget child) => Container(
    margin: const EdgeInsets.only(bottom: AppSpacing.md),
    padding: const EdgeInsets.all(AppSpacing.lg),
    decoration: BoxDecoration(
      color: AppColors.panel,
      borderRadius: BorderRadius.circular(AppRadius.field),
    ),
    child: child,
  );

  Widget _text(LegalText spans, TextStyle style) => Text.rich(
    TextSpan(
      style: style,
      children: [
        for (final span in spans)
          TextSpan(
            text: span.text,
            style: span.pending
                ? const TextStyle(backgroundColor: AppColors.yellowBright)
                : span.bold
                ? const TextStyle(fontWeight: FontWeight.w800)
                : null,
          ),
      ],
    ),
  );
}
