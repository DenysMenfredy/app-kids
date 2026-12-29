import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/router/app_router.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../core/widgets/lele_button.dart';
import '../../../core/widgets/lele_mascot.dart';
import '../../../core/widgets/lele_text_field.dart';
import '../application/parental_gate.dart';
import '../domain/parental_challenge.dart';

/// Stands between the child and the parent area.
class ParentalGateScreen extends ConsumerStatefulWidget {
  const ParentalGateScreen({super.key, this.destination = '/dashboard'});

  /// Where a correct answer leads.
  final String destination;

  @override
  ConsumerState<ParentalGateScreen> createState() => _ParentalGateScreenState();
}

class _ParentalGateScreenState extends ConsumerState<ParentalGateScreen> {
  final _answer = TextEditingController();
  late ParentalChallenge _challenge;
  Timer? _ticker;
  bool _wrong = false;

  ParentalGate get _gate => ref.read(parentalGateProvider);

  @override
  void initState() {
    super.initState();
    _challenge = _gate.newChallenge();
    _watchCooldown();
  }

  @override
  void dispose() {
    _ticker?.cancel();
    _answer.dispose();
    super.dispose();
  }

  void _watchCooldown() {
    _ticker?.cancel();
    if (_gate.remainingCooldown == Duration.zero) return;
    _ticker = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (_gate.remainingCooldown == Duration.zero) {
        timer.cancel();
        _wrong = false;
      }
      setState(() {});
    });
  }

  void _submit() {
    if (_answer.text.trim().isEmpty) return;
    if (_gate.submit(_challenge, _answer.text)) {
      context.go(widget.destination);
      return;
    }
    setState(() {
      _wrong = true;
      // A new question each time, so an answer cannot be found by counting up.
      _challenge = _gate.newChallenge();
      _answer.clear();
    });
    _watchCooldown();
  }

  void _backToChild() {
    if (context.canPop()) {
      context.pop();
    } else {
      context.goNamed(AppRoutes.childHome);
    }
  }

  @override
  Widget build(BuildContext context) {
    final blocked = _gate.remainingCooldown;
    final isBlocked = blocked > Duration.zero;
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(AppSpacing.xxl),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Center(
                  child: LeleMascot(
                    semanticLabel: 'O mascote Lelê',
                    size: 90,
                    color: AppColors.orangeSoft,
                  ),
                ),
                const SizedBox(height: AppSpacing.xl),
                Text(
                  'Área dos pais',
                  textAlign: TextAlign.center,
                  style: AppTextStyles.title,
                ),
                const SizedBox(height: AppSpacing.sm),
                Text(
                  'Para continuar, um adulto precisa responder:',
                  textAlign: TextAlign.center,
                  style: AppTextStyles.body.copyWith(
                    color: AppColors.textMuted,
                  ),
                ),
                const SizedBox(height: AppSpacing.lg),
                Text(
                  'Quanto é ${_challenge.left} × ${_challenge.right}?',
                  // "×" is read aloud inconsistently between screen readers.
                  semanticsLabel:
                      'Quanto é ${_challenge.left} vezes ${_challenge.right}?',
                  textAlign: TextAlign.center,
                  style: AppTextStyles.heading,
                ),
                const SizedBox(height: AppSpacing.lg),
                LeleTextField(
                  hint: 'Resposta',
                  controller: _answer,
                  enabled: !isBlocked,
                  keyboardType: TextInputType.number,
                  textInputAction: TextInputAction.done,
                  onSubmitted: (_) => _submit(),
                  errorText: isBlocked
                      ? 'Muitas tentativas. Tente de novo em '
                            '${blocked.inSeconds + 1} s.'
                      : _wrong
                      ? 'Resposta incorreta. Tente esta outra conta.'
                      : null,
                ),
                const SizedBox(height: AppSpacing.lg),
                LeleButton(
                  label: 'Continuar',
                  enabled: !isBlocked,
                  onPressed: _submit,
                ),
                const SizedBox(height: AppSpacing.md),
                TextButton(
                  onPressed: _backToChild,
                  child: const Text('Ir para o modo criança'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
