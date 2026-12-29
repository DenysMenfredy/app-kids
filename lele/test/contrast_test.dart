import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lele/core/theme/app_colors.dart';
import 'package:lele/features/books/presentation/book_illustration.dart';

import 'responsive_test.dart' show audit, screens;
import 'support/app_fonts.dart';

double contrast(Color a, Color b) {
  final x = a.computeLuminance(), y = b.computeLuminance();
  return (math.max(x, y) + 0.05) / (math.min(x, y) + 0.05);
}

/// WCAG exempts logotypes; this is the wordmark on the splash screen.
const _logotypes = {'Letrando'};

/// The nearest solid or gradient fills painted behind [text]. A gradient
/// returns every stop, so the text has to read on the worst of them.
List<Color> _fillsBehind(Element text) {
  var fills = <Color>[];
  text.visitAncestorElements((ancestor) {
    final object = ancestor.renderObject;
    if (object is RenderDecoratedBox && object.decoration is BoxDecoration) {
      final box = object.decoration as BoxDecoration;
      final colors = [...?box.gradient?.colors, ?box.color];
      if (colors.isNotEmpty && colors.every((color) => color.a == 1)) {
        fills = colors;
      }
    } else if (ancestor.widget case Material(:final color?) when color.a == 1) {
      fills = [color];
    }
    return fills.isEmpty;
  });
  return fills;
}

void _collectSpans(
  InlineSpan span,
  TextStyle inherited,
  void Function(String, TextStyle) add,
) {
  if (span is! TextSpan) return;
  final style = inherited.merge(span.style);
  if ((span.text ?? '').trim().isNotEmpty) add(span.text!, style);
  for (final child in span.children ?? const <InlineSpan>[]) {
    _collectSpans(child, style, add);
  }
}

void main() {
  setUpAll(loadAppFonts);

  test('text tokens reach AA on every light background', () {
    const text = {
      'textDark': AppColors.textDark,
      'textMuted': AppColors.textMuted,
      'textFaint': AppColors.textFaint,
      'textAccent': AppColors.textAccent,
      'textReward': AppColors.textReward,
    };
    for (final MapEntry(key: name, value: color) in text.entries) {
      for (final background in [
        AppColors.cream,
        AppColors.panel,
        AppColors.surface,
        AppColors.selectedFill,
      ]) {
        expect(
          contrast(color, background),
          greaterThanOrEqualTo(4.5),
          reason: '$name on $background',
        );
      }
    }
    for (final color in [AppColors.textSuccess, AppColors.redDark]) {
      expect(contrast(color, AppColors.cream), greaterThanOrEqualTo(4.5));
    }
  });

  test('fills carry readable text', () {
    expect(
      contrast(AppColors.onPrimary, AppColors.orange),
      greaterThanOrEqualTo(4.5),
    );
    expect(
      contrast(Colors.white, AppColors.purpleStrong),
      greaterThanOrEqualTo(4.5),
    );
    for (final fill in [
      AppColors.orange,
      AppColors.orangeSoft,
      AppColors.teal,
      AppColors.purple,
      AppColors.green,
      AppColors.yellow,
      AppColors.red,
      AppColors.borderMuted,
    ]) {
      expect(
        contrast(AppColors.onFill(fill), fill),
        greaterThanOrEqualTo(3),
        reason: '$fill',
      );
    }
  });

  for (final MapEntry(key: name, value: build) in screens.entries) {
    testWidgets('$name text meets WCAG AA contrast', (tester) async {
      addTearDown(tester.view.reset);
      addTearDown(
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );
      await audit(tester, name, build, const Size(393, 851));

      final problems = <String>{};
      var checked = 0;
      // Book covers are artwork, labelled for screen readers by their title.
      final artwork = find
          .descendant(
            of: find.byType(BookIllustration),
            matching: find.byType(RichText),
          )
          .evaluate()
          .toSet();
      for (final element in find.byType(RichText).evaluate()) {
        if (artwork.contains(element)) continue;
        final fills = _fillsBehind(element);
        _collectSpans((element.widget as RichText).text, const TextStyle(), (
          text,
          style,
        ) {
          final color = style.color;
          final isIcon = style.fontFamily?.contains('MaterialIcons') ?? false;
          if (color == null || color.a < 1 || fills.isEmpty) return;
          if (isIcon || _logotypes.contains(text)) return;
          final size = style.fontSize ?? 14;
          final bold = (style.fontWeight ?? FontWeight.w400).value >= 700;
          // WCAG large text: 24px, or 18.66px when bold.
          final floor = size >= 24 || (bold && size >= 18.66) ? 3.0 : 4.5;
          for (final fill in fills) {
            checked++;
            final ratio = contrast(color, fill);
            if (ratio < floor) {
              problems.add(
                '"$text" ${size}px: ${ratio.toStringAsFixed(2)} < $floor '
                '($color on $fill)',
              );
            }
          }
        });
      }
      expect(checked, greaterThan(0), reason: 'no text was measured');
      expect(problems, isEmpty, reason: problems.join('\n'));
    });
  }
}
