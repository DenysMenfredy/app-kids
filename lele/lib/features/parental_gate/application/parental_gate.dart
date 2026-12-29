import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../domain/parental_challenge.dart';

/// Whether the parent area is open on this device right now (ADR 0030).
///
/// It keeps a child out of settings and purchases. It is not authorization:
/// the backend decides every privileged operation without knowing this
/// exists. State is memory-only on purpose, so a restart always locks.
class ParentalGate {
  ParentalGate({Random? random, DateTime Function()? now})
    : _random = random ?? Random(),
      _now = now ?? DateTime.now;

  static const maxAttempts = 3;
  static const cooldown = Duration(seconds: 30);

  final Random _random;
  final DateTime Function() _now;

  bool _unlocked = false;
  int _failures = 0;
  DateTime? _blockedUntil;

  bool get unlocked => _unlocked;

  /// How long guessing stays blocked; zero when an answer is accepted.
  /// Lives here rather than on the screen so reopening it does not reset it.
  Duration get remainingCooldown {
    final until = _blockedUntil;
    if (until == null) return Duration.zero;
    final left = until.difference(_now());
    return left.isNegative ? Duration.zero : left;
  }

  ParentalChallenge newChallenge() => ParentalChallenge.random(_random);

  bool submit(ParentalChallenge challenge, String answer) {
    if (remainingCooldown > Duration.zero) return false;
    if (challenge.accepts(answer)) {
      unlock();
      return true;
    }
    _failures++;
    if (_failures >= maxAttempts) {
      _failures = 0;
      _blockedUntil = _now().add(cooldown);
    }
    return false;
  }

  void unlock() {
    _unlocked = true;
    _failures = 0;
    _blockedUntil = null;
  }

  void lock() => _unlocked = false;
}

final parentalGateProvider = Provider<ParentalGate>((ref) => ParentalGate());
