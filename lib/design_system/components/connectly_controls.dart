import 'package:flutter/material.dart';

import '../tokens/app_tokens.dart';

class ConnectlySegmentedControl<T> extends StatelessWidget {
  const ConnectlySegmentedControl({super.key, required this.values, required this.selected, required this.labelBuilder, required this.onChanged});
  final List<T> values;
  final T selected;
  final String Function(T value) labelBuilder;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) => SegmentedButton<T>(
    segments: values.map((T value) => ButtonSegment<T>(value: value, label: Text(labelBuilder(value)))).toList(),
    selected: <T>{selected},
    onSelectionChanged: (Set<T> selection) { if (selection.isNotEmpty) onChanged(selection.first); },
    showSelectedIcon: false,
  );
}

class ConnectlyProgress extends StatelessWidget {
  const ConnectlyProgress({super.key, this.value, this.label, this.semanticLabel});
  final double? value;
  final String? label;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) => Semantics(label: semanticLabel ?? label ?? 'Progress', value: value == null ? 'Indeterminate' : '${(value! * 100).round()} percent', child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: <Widget>[
    if (label != null) ...<Widget>[Text(label!, style: Theme.of(context).textTheme.labelMedium), const SizedBox(height: 8)],
    ClipRRect(borderRadius: BorderRadius.circular(AppTokens.radiusPill), child: LinearProgressIndicator(value: value, minHeight: 7)),
  ]));
}

class ConnectlyDivider extends StatelessWidget {
  const ConnectlyDivider({super.key, this.label, this.padding = const EdgeInsets.symmetric(vertical: 12)});
  final String? label;
  final EdgeInsetsGeometry padding;
  @override
  Widget build(BuildContext context) => Padding(padding: padding, child: label == null ? const Divider(height: 1) : Row(children: <Widget>[const Expanded(child: Divider(height: 1)), Padding(padding: const EdgeInsets.symmetric(horizontal: 12), child: Text(label!, style: Theme.of(context).textTheme.labelSmall?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant))), const Expanded(child: Divider(height: 1))]));
}

class ConnectlyTooltip extends StatelessWidget {
  const ConnectlyTooltip({super.key, required this.message, required this.child});
  final String message;
  final Widget child;
  @override
  Widget build(BuildContext context) => Tooltip(message: message, child: child);
}
