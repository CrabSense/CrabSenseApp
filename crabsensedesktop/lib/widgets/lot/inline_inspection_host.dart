import 'package:flutter/material.dart';

/// Keeps the lot details mounted while an inspection is open in the same panel.
class InlineInspectionHost extends StatefulWidget {
  const InlineInspectionHost({super.key, required this.child});
  final Widget child;

  static InlineInspectionScope? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<InlineInspectionScope>();

  @override
  State<InlineInspectionHost> createState() => _InlineInspectionHostState();
}

class _InlineInspectionHostState extends State<InlineInspectionHost> {
  Widget? _form;

  void _show(Widget form) {
    if (mounted) setState(() => _form = form);
  }

  void _close() {
    if (mounted) setState(() => _form = null);
  }

  @override
  Widget build(BuildContext context) => InlineInspectionScope(
        show: _show,
        close: _close,
        child: Stack(
          fit: StackFit.expand,
          children: [
            Offstage(offstage: _form != null, child: widget.child),
            if (_form != null) _form!,
          ],
        ),
      );
}

class InlineInspectionScope extends InheritedWidget {
  const InlineInspectionScope({
    super.key,
    required this.show,
    required this.close,
    required super.child,
  });

  final ValueChanged<Widget> show;
  final VoidCallback close;

  @override
  bool updateShouldNotify(InlineInspectionScope oldWidget) => false;
}
