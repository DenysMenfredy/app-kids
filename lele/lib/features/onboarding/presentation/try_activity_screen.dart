import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/router/app_router.dart';
import '../../../core/audio/feedback_cues.dart';
import '../../../core/layout/adaptive_page.dart';
import '../../../core/services/feedback_service.dart';
import '../../../core/services/tts_service.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_radius.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../core/widgets/lele_button.dart';
import '../../../core/widgets/lele_mascot.dart';
import '../../../core/widgets/letter_card.dart';
import '../../../core/widgets/motion.dart';
import '../../../core/widgets/speak_button.dart';
import 'onboarding_link.dart';
import 'onboarding_page.dart';

/// One tap activity before anyone is asked for an account.
///
/// It is not a lesson: nothing the child does here is stored or sent, so it
/// can run before the parent has given consent.
class TryActivityScreen extends ConsumerStatefulWidget {
  const TryActivityScreen({super.key});

  @override
  ConsumerState<TryActivityScreen> createState() => _TryActivityScreenState();
}

class _TryActivityScreenState extends ConsumerState<TryActivityScreen> {
  static const _target = 'A';
  static const _options = ['B', 'A', 'O'];

  /// After this many misses the right letter starts to pulse. The first
  /// contact with the app should not end in frustration.
  static const _missesBeforeHint = 2;

  late final TtsService _tts = ref.read(ttsServiceProvider);
  String? _picked;
  bool _done = false;
  int _misses = 0;

  @override
  void initState() {
    super.initState();
    unawaited(_tts.speak('Oi! Eu sou o Lelê. Toque na letra A.'));
  }

  @override
  void dispose() {
    unawaited(_tts.stop());
    super.dispose();
  }

  void _onTap(String letter) {
    if (_done) return;
    final feedback = ref.read(feedbackServiceProvider);
    if (letter == _target) {
      unawaited(feedback.play(FeedbackCue.celebrate));
      unawaited(_tts.speak('Muito bem! Você achou a letra A.'));
      setState(() {
        _picked = letter;
        _done = true;
      });
      return;
    }
    unawaited(feedback.play(FeedbackCue.wrong));
    unawaited(_tts.speak('Tente de novo. Toque na letra A.'));
    setState(() {
      _picked = letter;
      _misses++;
    });
    final miss = _misses;
    Future.delayed(const Duration(milliseconds: 600), () {
      if (mounted && !_done && miss == _misses) setState(() => _picked = null);
    });
  }

  @override
  Widget build(BuildContext context) {
    final height = MediaQuery.sizeOf(context).height;
    // A phone on its side: the letters matter more than the picture.
    final cramped = height < 480;
    return Scaffold(
      body: OnboardingPage(
        actions: [
          if (_done)
            LeleButton(
              label: 'Continuar',
              onPressed: () => context.goNamed(AppRoutes.welcome),
            )
          else
            // As tall as the button that replaces it, so the letters do not
            // jump under the child's finger.
            ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 63),
              child: OnboardingLink(
                label: 'Sou o responsável, pular',
                onTap: () => context.goNamed(AppRoutes.welcome),
              ),
            ),
        ],
        children: [
          _Bubble(
            child: _done
                ? Text(
                    'Muito bem! Você achou o A!',
                    textAlign: TextAlign.center,
                    style: AppTextStyles.heading.copyWith(
                      color: AppColors.textSuccess,
                    ),
                  )
                : Row(
                    mainAxisSize: MainAxisSize.min,
                    spacing: AppSpacing.md,
                    children: [
                      SpeakButton(onTap: () => _tts.speak('Toque na letra A.')),
                      Flexible(
                        child: Text.rich(
                          TextSpan(
                            text: 'Oi! Eu sou o Lelê.\nToque na letra\u00a0',
                            children: [
                              TextSpan(
                                text: _target,
                                style: AppTextStyles.heading.copyWith(
                                  color: AppColors.textAccent,
                                ),
                              ),
                            ],
                          ),
                          style: AppTextStyles.heading,
                        ),
                      ),
                    ],
                  ),
          ),
          const SizedBox(height: AppSpacing.sm),
          if (!cramped)
            SizedBox(
              height: (height * (context.isShort ? 0.24 : 0.28)).clamp(
                96.0,
                280.0,
              ),
              child: _done
                  ? PopIn(
                      child: Image.asset(
                        'assets/images/onboarding/letter_blocks.png',
                        fit: BoxFit.contain,
                        semanticLabel:
                            'Criança sorrindo entre as letras A, B e C',
                      ),
                    )
                  : Image.asset(
                      LeleMascot.asset,
                      fit: BoxFit.contain,
                      semanticLabel: 'O mascote Lelê',
                    ),
            ),
          const SizedBox(height: AppSpacing.xxl),
          Row(
            spacing: AppSpacing.md,
            children: [
              for (final letter in _options)
                Expanded(child: SizedBox(height: 112, child: _card(letter))),
            ],
          ),
        ],
      ),
    );
  }

  Widget _card(String letter) {
    final card = LetterCard(
      letter: letter,
      picked: _picked == letter,
      correct: letter == _target,
      wrongAttempts: _misses,
      onTap: () => _onTap(letter),
    );
    final hint = letter == _target && !_done && _misses >= _missesBeforeHint;
    return hint ? PulsingWidget(scale: 1.1, child: card) : card;
  }
}

/// What Lelê is saying, with a tail pointing down at the bear.
class _Bubble extends StatelessWidget {
  const _Bubble({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      liveRegion: true,
      child: Column(
        children: [
          Container(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.xl,
              vertical: AppSpacing.lg,
            ),
            constraints: const BoxConstraints(minHeight: 104),
            decoration: BoxDecoration(
              color: AppColors.surface,
              borderRadius: BorderRadius.circular(AppRadius.panel),
              border: Border.all(color: AppColors.border, width: 2),
            ),
            child: Center(widthFactor: 1, heightFactor: 1, child: child),
          ),
          CustomPaint(size: const Size(28, 14), painter: _TailPainter()),
        ],
      ),
    );
  }
}

class _TailPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final tip = Offset(size.width / 2, size.height);
    // Starts 2px up so the white covers the bubble's own bottom border.
    canvas.drawPath(
      Path()
        ..moveTo(0, -2)
        ..lineTo(tip.dx, tip.dy)
        ..lineTo(size.width, -2)
        ..close(),
      Paint()..color = AppColors.surface,
    );
    canvas.drawPath(
      Path()
        ..moveTo(0, -1)
        ..lineTo(tip.dx, tip.dy)
        ..lineTo(size.width, -1),
      Paint()
        ..color = AppColors.border
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2,
    );
  }

  @override
  bool shouldRepaint(_TailPainter oldDelegate) => false;
}
