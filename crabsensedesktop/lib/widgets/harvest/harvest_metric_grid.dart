import 'package:flutter/material.dart';

class HarvestMetricGrid extends StatelessWidget {
  const HarvestMetricGrid({super.key, required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (_, constraints) {
          const gap = 12.0;
          final columns = constraints.maxWidth >= 960
              ? children.length
              : constraints.maxWidth >= 480
                  ? 2
                  : 1;
          final width = (constraints.maxWidth - gap * (columns - 1)) / columns;
          return Wrap(
            spacing: gap,
            runSpacing: gap,
            children: [
              for (final child in children) SizedBox(width: width, child: child)
            ],
          );
        },
      );
}

class HarvestMetricAction extends StatelessWidget {
  const HarvestMetricAction({super.key, required this.child, this.onTap});
  final Widget child;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: onTap,
          child: child,
        ),
      );
}
