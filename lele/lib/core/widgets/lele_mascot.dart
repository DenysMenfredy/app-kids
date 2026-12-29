import 'package:flutter/material.dart';

import '../theme/app_colors.dart';

/// Lelê, the bear.
///
/// The default is the whole illustration, the bear reading among books. Where
/// there is only room for a badge, [LeleMascot.face] shows just the face, and
/// [LeleMascot.celebrating] dances when the child finishes something.
class LeleMascot extends StatelessWidget {
  const LeleMascot({super.key, required this.size, this.semanticLabel})
    : _asset = asset,
      _face = false;

  const LeleMascot.celebrating({
    super.key,
    required this.size,
    this.semanticLabel,
  }) : _asset = 'assets/images/onboarding/mascot_celebrating.webp',
       _face = false;

  const LeleMascot.face({super.key, required this.size, this.semanticLabel})
    : _asset = asset,
      _face = true;

  static const asset = 'assets/images/onboarding/mascot_reading.png';

  /// Where the head sits in the illustration, as fractions of its side.
  static const _headCenter = Offset(0.53, 0.345);
  static const _headDiameter = 0.72;

  final double size;

  /// Set where the bear carries meaning. Left null it is decoration and
  /// screen readers skip it.
  final String? semanticLabel;

  final String _asset;
  final bool _face;

  @override
  Widget build(BuildContext context) {
    if (!_face) {
      return Image.asset(
        _asset,
        width: size,
        height: size,
        fit: BoxFit.contain,
        semanticLabel: semanticLabel,
        excludeFromSemantics: semanticLabel == null,
      );
    }
    final side = size / _headDiameter;
    return Container(
      width: size,
      height: size,
      clipBehavior: Clip.antiAlias,
      decoration: const BoxDecoration(
        color: AppColors.orangePale,
        shape: BoxShape.circle,
      ),
      child: Stack(
        children: [
          Positioned(
            left: size / 2 - side * _headCenter.dx,
            top: size / 2 - side * _headCenter.dy,
            child: Image.asset(
              _asset,
              width: side,
              height: side,
              semanticLabel: semanticLabel,
              excludeFromSemantics: semanticLabel == null,
            ),
          ),
        ],
      ),
    );
  }
}
