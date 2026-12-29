import 'dart:math';

/// A multiplication an adult answers from memory and a child of 3–7 has not
/// been taught yet. Factors stay between 6 and 9: smaller ones can be counted
/// on fingers.
class ParentalChallenge {
  const ParentalChallenge(this.left, this.right);

  factory ParentalChallenge.random(Random random) =>
      ParentalChallenge(6 + random.nextInt(4), 6 + random.nextInt(4));

  final int left;
  final int right;

  bool accepts(String answer) => int.tryParse(answer.trim()) == left * right;
}
