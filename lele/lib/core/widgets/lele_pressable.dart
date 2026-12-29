import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Interaction state exposed to [LelePressable] builders.
class LeleInteractionState {
  const LeleInteractionState({
    required this.focused,
    required this.hovered,
    required this.pressed,
  });

  final bool focused;
  final bool hovered;
  final bool pressed;

  bool get highlighted => focused || hovered;
}

typedef LelePressableBuilder =
    Widget Function(BuildContext context, LeleInteractionState state);

/// A tappable surface that also works from the keyboard and shows the right
/// pointer cursor.
///
/// Replaces bare [GestureDetector]s on buttons, cards and links so Tab reaches
/// them, Enter/Space activates them and screen readers get a button with a
/// real onTap action. Disabled instances are skipped by focus traversal.
class LelePressable extends StatefulWidget {
  const LelePressable({
    super.key,
    required this.builder,
    required this.onTap,
    this.enabled = true,
    this.semanticLabel,
    this.excludeSemantics = false,
    this.selected,
    this.focusNode,
    this.autofocus = false,
  });

  final LelePressableBuilder builder;
  final VoidCallback? onTap;
  final bool enabled;

  /// Announced by screen readers. When null, descendants keep their labels.
  final String? semanticLabel;

  /// Drops descendant semantics (used when the label replaces a glyph).
  final bool excludeSemantics;

  final bool? selected;
  final FocusNode? focusNode;
  final bool autofocus;

  @override
  State<LelePressable> createState() => _LelePressableState();
}

class _LelePressableState extends State<LelePressable> {
  static const _activationShortcuts = <ShortcutActivator, Intent>{
    SingleActivator(LogicalKeyboardKey.enter, includeRepeats: false):
        ActivateIntent(),
    SingleActivator(LogicalKeyboardKey.numpadEnter, includeRepeats: false):
        ActivateIntent(),
    SingleActivator(LogicalKeyboardKey.space, includeRepeats: false):
        ActivateIntent(),
  };

  bool _focused = false;
  bool _hovered = false;
  bool _pressed = false;

  bool get _active => widget.enabled && widget.onTap != null;

  void _activate() {
    if (!_active) return;
    widget.onTap!.call();
  }

  void _setPressed(bool value) {
    if (_pressed == value) return;
    setState(() => _pressed = value);
  }

  @override
  void didUpdateWidget(LelePressable oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_active) {
      _focused = false;
      _hovered = false;
      _pressed = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final active = _active;
    final state = LeleInteractionState(
      focused: _focused,
      hovered: _hovered,
      pressed: _pressed,
    );

    final replacesDescendantSemantics =
        widget.excludeSemantics || widget.semanticLabel != null;

    return Semantics(
      button: true,
      enabled: active,
      selected: widget.selected,
      label: widget.semanticLabel,
      excludeSemantics: replacesDescendantSemantics,
      onTap: active && replacesDescendantSemantics ? _activate : null,
      child: FocusableActionDetector(
        enabled: active,
        focusNode: widget.focusNode,
        autofocus: widget.autofocus,
        mouseCursor: active
            ? SystemMouseCursors.click
            : SystemMouseCursors.basic,
        shortcuts: _activationShortcuts,
        actions: {
          ActivateIntent: CallbackAction<ActivateIntent>(
            onInvoke: (_) {
              _activate();
              return null;
            },
          ),
          ButtonActivateIntent: CallbackAction<ButtonActivateIntent>(
            onInvoke: (_) {
              _activate();
              return null;
            },
          ),
        },
        onFocusChange: (focused) {
          if (_focused == focused) return;
          setState(() => _focused = focused);
        },
        onShowHoverHighlight: (hovered) {
          if (_hovered == hovered) return;
          setState(() => _hovered = hovered);
        },
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: active ? (_) => _setPressed(true) : null,
          onTapUp: active ? (_) => _setPressed(false) : null,
          onTapCancel: active ? () => _setPressed(false) : null,
          onTap: active ? _activate : null,
          child: widget.builder(context, state),
        ),
      ),
    );
  }
}
