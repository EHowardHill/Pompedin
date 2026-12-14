/// Compact macOS-inspector building blocks: section headers, label/control
/// rows, numeric fields with scroll-wheel nudging, slider+field pairs, popup
/// menus and a colour well bridged to the native `NSColorPanel`.
library;

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/cupertino.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:macos_ui/macos_ui.dart';

import '../../core/util/color.dart';

/// Default width of the label column in [LabeledRow].
const double kInspectorLabelWidth = 82;

/// Font size used for inspector labels and controls.
const double kInspectorFontSize = 12;

TextStyle inspectorTextStyle(BuildContext context, {Color? color}) =>
    MacosTheme.of(context).typography.body.copyWith(fontSize: kInspectorFontSize, color: color);

Color secondaryLabelColor(BuildContext context) =>
    MacosTheme.brightnessOf(context) == Brightness.dark
    ? const Color(0x99EBEBF5)
    : const Color(0x993C3C43);

/// Small-caps grey section title, e.g. `STROKE & FILL`.
class SectionHeader extends StatelessWidget {
  const SectionHeader(this.title, {super.key, this.trailing, this.first = false});

  final String title;
  final Widget? trailing;

  /// Omits the top gap for the first header of a page.
  final bool first;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(top: first ? 2 : 14, bottom: 6),
      child: Row(
        children: [
          Expanded(
            child: Text(
              title.toUpperCase(),
              style: TextStyle(
                fontSize: 10,
                fontWeight: FontWeight.w600,
                letterSpacing: 0.6,
                color: secondaryLabelColor(context),
              ),
            ),
          ),
          ?trailing,
        ],
      ),
    );
  }
}

/// A right-aligned label followed by its control, like an AppKit form row.
class LabeledRow extends StatelessWidget {
  const LabeledRow({
    super.key,
    required this.label,
    required this.child,
    this.labelWidth = kInspectorLabelWidth,
    this.enabled = true,
  });

  final String label;
  final Widget child;
  final double labelWidth;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final style = inspectorTextStyle(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          SizedBox(
            width: labelWidth,
            child: Text(
              label,
              textAlign: TextAlign.right,
              overflow: TextOverflow.ellipsis,
              style: enabled ? style : style.copyWith(color: secondaryLabelColor(context)),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Align(alignment: Alignment.centerLeft, child: child),
          ),
        ],
      ),
    );
  }
}

/// Converts wheel deltas into whole notches (spec §3.6, with a threshold
/// suited to Flutter's pixel deltas). Returns `(accumulator, notches)`.
(double, int) wheelNotches(double acc, double delta, {double threshold = 40}) {
  if (delta.abs() >= threshold) return (0, delta.sign.toInt() * (delta.abs() / threshold).round());
  var a = acc + delta;
  var n = 0;
  while (a >= threshold) {
    a -= threshold;
    n++;
  }
  while (a <= -threshold) {
    a += threshold;
    n--;
  }
  return (a, n);
}

/// Formats [v] with at most [decimals] fraction digits (trailing zeros
/// trimmed).
String formatNumber(double v, int decimals) {
  if (decimals <= 0) return v.round().toString();
  var s = v.toStringAsFixed(decimals);
  if (s.contains('.')) {
    s = s.replaceFirst(RegExp(r'0+$'), '');
    if (s.endsWith('.')) s = s.substring(0, s.length - 1);
  }
  if (s == '-0') s = '0';
  return s;
}

double _roundTo(double v, int decimals) {
  final p = math.pow(10, decimals);
  return (v * p).round() / p;
}

/// A compact numeric text field.
///
/// Commits on Enter or focus loss, clamps to [min]..[max] and rounds to
/// [decimals]. The scroll wheel nudges by [step] (Shift ×2, Ctrl ÷2). A null
/// [value] shows an empty field (e.g. mixed selection values).
class NumberField extends StatefulWidget {
  const NumberField({
    super.key,
    required this.value,
    required this.onChanged,
    this.min = -1e9,
    this.max = 1e9,
    this.step = 1,
    this.decimals = 0,
    this.width = 50,
    this.suffix,
    this.enabled = true,
    this.placeholder,
  });

  final double? value;
  final ValueChanged<double> onChanged;
  final double min;
  final double max;
  final double step;
  final int decimals;
  final double width;

  /// Unit shown after the field (`%`, `°`, `px`).
  final String? suffix;
  final bool enabled;
  final String? placeholder;

  @override
  State<NumberField> createState() => _NumberFieldState();
}

class _NumberFieldState extends State<NumberField> {
  late final TextEditingController _controller = TextEditingController(text: _format());
  final FocusNode _focus = FocusNode();
  double _wheelAcc = 0;

  /// Last value sent for the current [NumberField.value] (avoids re-sending
  /// on Enter followed by focus loss).
  double? _sent;

  String _format([double? v]) {
    final value = v ?? widget.value;
    return value == null ? '' : formatNumber(value, widget.decimals);
  }

  @override
  void initState() {
    super.initState();
    _focus.addListener(_onFocus);
  }

  @override
  void didUpdateWidget(NumberField old) {
    super.didUpdateWidget(old);
    if (old.value != widget.value) _sent = null;
    if (!_focus.hasFocus && (old.value != widget.value || old.decimals != widget.decimals)) {
      _controller.text = _format();
    }
  }

  @override
  void dispose() {
    _focus.removeListener(_onFocus);
    _focus.dispose();
    _controller.dispose();
    super.dispose();
  }

  void _onFocus() {
    if (!_focus.hasFocus) _commit();
  }

  double _clamp(double v) => _roundTo(v.clamp(widget.min, widget.max).toDouble(), widget.decimals);

  void _emit(double v) {
    final c = _clamp(v);
    _controller.text = _format(c);
    if (c == widget.value || c == _sent) return;
    _sent = c;
    widget.onChanged(c);
  }

  void _commit() {
    final raw = _controller.text.trim().replaceAll(RegExp(r'[%°x×px\s]+$'), '');
    final parsed = double.tryParse(raw.replaceAll(',', '.'));
    if (parsed == null || parsed.isNaN || parsed.isInfinite) {
      _controller.text = _format();
      return;
    }
    _emit(parsed);
  }

  void _onSignal(PointerSignalEvent e) {
    if (!widget.enabled || e is! PointerScrollEvent) return;
    // The inner text field's scrollable may already have claimed the signal,
    // so nudge directly and only claim it to stop the page from scrolling.
    GestureBinding.instance.pointerSignalResolver.register(e, (_) {});
    final delta = e.scrollDelta.dy != 0 ? e.scrollDelta.dy : e.scrollDelta.dx;
    final (acc, notches) = wheelNotches(_wheelAcc, delta);
    _wheelAcc = acc;
    if (notches == 0) return;
    final keys = HardwareKeyboard.instance;
    var step = widget.step;
    if (keys.isShiftPressed) step *= 2;
    if (keys.isControlPressed) step /= 2;
    final base = double.tryParse(_controller.text) ?? widget.value ?? widget.min;
    // Wheel up (negative delta) increases.
    _emit(base - notches * step);
  }

  @override
  Widget build(BuildContext context) {
    final style = inspectorTextStyle(context);
    final field = SizedBox(
      width: widget.width,
      child: MacosTextField(
        controller: _controller,
        focusNode: _focus,
        // macos_ui paints disabled fields light even in dark mode; dim an
        // enabled, read-only field instead (see below).
        readOnly: !widget.enabled,
        placeholder: widget.placeholder ?? (widget.value == null ? '—' : null),
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
        style: style,
        textAlign: TextAlign.right,
        maxLines: 1,
        autocorrect: false,
        enableSuggestions: false,
        keyboardType: const TextInputType.numberWithOptions(decimal: true, signed: true),
        onSubmitted: (_) => _commit(),
        inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,\-+%°]'))],
      ),
    );
    return Listener(
      onPointerSignal: _onSignal,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (widget.enabled) field else IgnorePointer(child: Opacity(opacity: 0.4, child: field)),
          if (widget.suffix != null) ...[
            const SizedBox(width: 3),
            Text(widget.suffix!, style: style.copyWith(color: secondaryLabelColor(context))),
          ],
        ],
      ),
    );
  }
}

/// Width reserved after a slider's field for its unit (%, °, px).
const double kSliderUnitWidth = 16;

/// A native slider paired with a [NumberField].
class SliderField extends StatelessWidget {
  const SliderField({
    super.key,
    required this.value,
    required this.min,
    required this.max,
    required this.onChanged,
    this.step = 1,
    this.decimals = 0,
    this.suffix,
    this.enabled = true,
    this.fieldWidth = 42,
    this.fieldKey,
  });

  final double value;
  final double min;
  final double max;
  final double step;
  final int decimals;
  final String? suffix;
  final bool enabled;
  final double fieldWidth;
  final ValueChanged<double> onChanged;

  /// Key for the numeric field (tests / focus).
  final Key? fieldKey;

  double _snap(double v) {
    final s = step <= 0 ? 1 : step;
    return _roundTo(((v / s).round() * s).clamp(min, max).toDouble(), decimals);
  }

  @override
  Widget build(BuildContext context) {
    final v = value.clamp(min, max).toDouble();
    return Row(
      children: [
        Expanded(
          child: IgnorePointer(
            ignoring: !enabled,
            child: Opacity(
              opacity: enabled ? 1 : 0.4,
              child: MacosSlider(
                value: v,
                min: min,
                max: max,
                onChanged: (x) {
                  final s = _snap(x);
                  if (s != value) onChanged(s);
                },
              ),
            ),
          ),
        ),
        const SizedBox(width: 6),
        NumberField(
          key: fieldKey,
          value: value,
          min: min,
          max: max,
          step: step,
          decimals: decimals,
          width: fieldWidth,
          enabled: enabled,
          onChanged: onChanged,
        ),
        // A unit column on every row, so slider tracks and fields line
        // up whether or not a row has a unit.
        SizedBox(
          width: kSliderUnitWidth,
          child: suffix == null
              ? null
              : Padding(
                  padding: const EdgeInsets.only(left: 3),
                  child: Text(
                    suffix!,
                    style: inspectorTextStyle(context)
                        .copyWith(color: secondaryLabelColor(context)),
                  ),
                ),
        ),
      ],
    );
  }
}

/// A compact native popup button over `(value, label)` options.
class InspectorPopup<T> extends StatelessWidget {
  const InspectorPopup({
    super.key,
    required this.value,
    required this.options,
    required this.onChanged,
    this.enabled = true,
  });

  final T value;
  final List<(T, String)> options;
  final ValueChanged<T>? onChanged;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final style = inspectorTextStyle(context);
    final hasValue = options.any((o) => o.$1 == value);
    // Scale down rather than overflow when the inspector is very narrow.
    return FittedBox(
      fit: BoxFit.scaleDown,
      alignment: Alignment.centerLeft,
      child: _popup(style, hasValue),
    );
  }

  Widget _popup(TextStyle style, bool hasValue) {
    return MacosPopupButton<T>(
      value: hasValue ? value : null,
      style: style,
      onChanged: !enabled || onChanged == null
          ? null
          : (v) {
              if (v is T) onChanged!(v);
            },
      items: [
        for (final (v, label) in options)
          MacosPopupMenuItem<T>(
            value: v,
            child: Text(label, style: style),
          ),
      ],
    );
  }
}

/// A switch that uses the compact inspector size.
class InspectorSwitch extends StatelessWidget {
  const InspectorSwitch({super.key, required this.value, required this.onChanged});

  final bool value;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) =>
      MacosSwitch(value: value, size: ControlSize.small, onChanged: onChanged);
}

/// A checkbox with a trailing label; the label is clickable too.
class LabeledCheckbox extends StatelessWidget {
  const LabeledCheckbox({
    super.key,
    required this.label,
    required this.value,
    required this.onChanged,
  });

  final String label;
  final bool value;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onChanged == null ? null : () => onChanged!(!value),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          MacosCheckbox(
            value: value,
            size: 14,
            onChanged: onChanged == null ? null : (v) => onChanged!(v),
          ),
          const SizedBox(width: 6),
          Flexible(child: Text(label, style: inspectorTextStyle(context))),
        ],
      ),
    );
  }
}

/// A small push button for inspector actions.
class InspectorPushButton extends StatelessWidget {
  const InspectorPushButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.primary = false,
    this.color,
    this.icon,
    this.compact = false,
  });

  final String label;
  final VoidCallback? onPressed;
  final bool primary;
  final Color? color;
  final IconData? icon;

  /// The small size, for buttons inside section headers.
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final text = Text(label, maxLines: 1, overflow: TextOverflow.ellipsis);
    return PushButton(
      controlSize: compact ? ControlSize.small : ControlSize.regular,
      secondary: !primary && color == null,
      color: color,
      onPressed: onPressed,
      child: icon == null
          ? text
          : Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: compact ? 10 : 12),
                const SizedBox(width: 4),
                Flexible(child: text),
              ],
            ),
    );
  }
}

/// Buttons in equal-width columns, so rows of actions line up instead of
/// wrapping raggedly.
class ButtonGrid extends StatelessWidget {
  const ButtonGrid({super.key, required this.children, this.columns = 2});

  final List<Widget> children;
  final int columns;

  @override
  Widget build(BuildContext context) {
    final rows = <Widget>[];
    for (var i = 0; i < children.length; i += columns) {
      final cells = <Widget>[];
      for (var k = 0; k < columns; k++) {
        if (k > 0) cells.add(const SizedBox(width: 6));
        final j = i + k;
        cells.add(Expanded(child: j < children.length ? children[j] : const SizedBox()));
      }
      if (rows.isNotEmpty) rows.add(const SizedBox(height: 6));
      rows.add(Row(children: cells));
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: rows);
  }
}

/// A colour swatch that opens the shared native `NSColorPanel` (via the
/// macos_ui plugin channels) and reports picks for as long as it is the
/// most recently clicked well.
///
/// Unlike `MacosColorWell` it shows the bound [color] and does not receive
/// colours picked for other wells.
class ColorWell extends StatefulWidget {
  const ColorWell({
    super.key,
    required this.color,
    required this.onChanged,
    this.enabled = true,
    this.width = 40,
    this.height = 20,
  });

  final Rgba color;
  final ValueChanged<Rgba>? onChanged;
  final bool enabled;
  final double width;
  final double height;

  @override
  State<ColorWell> createState() => _ColorWellState();
}

class _ColorWellState extends State<ColorWell> {
  static const _method = MethodChannel('dev.groovinchip.macos_ui');
  static const _events = EventChannel('dev.groovinchip.macos_ui/color_panel');
  static _ColorWellState? _active;
  static StreamSubscription<dynamic>? _sub;

  bool get _isActive => identical(_active, this);

  @override
  void dispose() {
    if (_isActive) _active = null;
    super.dispose();
  }

  static Color? _parse(Object? event) {
    if (event is int) return Color(event);
    if (event is String) {
      final v = int.tryParse(event) ?? int.tryParse(event.replaceFirst('#', ''), radix: 16);
      if (v != null) return Color(event.startsWith('#') && event.length == 7 ? 0xFF000000 | v : v);
    }
    return null;
  }

  void _open() {
    if (!widget.enabled || widget.onChanged == null) return;
    setState(() => _active = this);
    _sub ??= _events.receiveBroadcastStream().listen((event) {
      final c = _parse(event);
      final target = _active;
      if (c == null || target == null || !target.mounted) return;
      target.widget.onChanged?.call(Rgba(c.r, c.g, c.b, c.a));
    }, onError: (Object e) => debugPrint('Colour panel stream error: $e'));
    unawaited(
      _method
          .invokeMethod<void>('color_panel', {'mode': '${ColorPickerMode.wheel}'})
          .catchError((Object e) => debugPrint('Colour panel unavailable: $e')),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = MacosTheme.of(context);
    final dark = theme.brightness.isDark;
    final border = _isActive
        ? theme.primaryColor
        : (dark ? const Color(0xFF5A5A5E) : const Color(0xFFAFAEAE));
    return Opacity(
      opacity: widget.enabled ? 1 : 0.4,
      child: MouseRegion(
        cursor: widget.enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
        child: GestureDetector(
          onTap: _open,
          child: Container(
            width: widget.width,
            height: widget.height,
            padding: const EdgeInsets.all(3),
            decoration: BoxDecoration(
              color: dark ? const Color(0xFF3A3A3C) : MacosColors.white,
              border: Border.all(color: border, width: _isActive ? 1.5 : 1),
              borderRadius: BorderRadius.circular(4),
            ),
            child: CustomPaint(
              painter: _CheckerPainter(),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: Color(widget.color.argb32),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _CheckerPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final light = Paint()..color = const Color(0xFFFFFFFF);
    final dark = Paint()..color = const Color(0xFFCCCCCC);
    const s = 4.0;
    canvas.save();
    canvas.clipRRect(RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(2)));
    for (var y = 0.0; y < size.height; y += s) {
      for (var x = 0.0; x < size.width; x += s) {
        final odd = ((x / s).floor() + (y / s).floor()).isOdd;
        canvas.drawRect(Rect.fromLTWH(x, y, s, s), odd ? dark : light);
      }
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_CheckerPainter oldDelegate) => false;
}

/// A small borderless icon button (eyedropper, remove, reset…).
class InspectorIconButton extends StatelessWidget {
  const InspectorIconButton({
    super.key,
    required this.icon,
    required this.onPressed,
    this.tooltip,
    this.size = 14,
  });

  final IconData icon;
  final VoidCallback? onPressed;
  final String? tooltip;
  final double size;

  @override
  Widget build(BuildContext context) {
    final button = MacosIconButton(
      icon: MacosIcon(icon, size: size),
      onPressed: onPressed,
      semanticLabel: tooltip,
      padding: const EdgeInsets.all(3),
      boxConstraints: const BoxConstraints(
        minWidth: 20,
        minHeight: 20,
        maxWidth: 26,
        maxHeight: 26,
      ),
    );
    return tooltip == null ? button : MacosTooltip(message: tooltip!, child: button);
  }
}
