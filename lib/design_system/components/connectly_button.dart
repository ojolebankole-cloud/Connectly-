import 'package:flutter/material.dart';


enum ConnectlyButtonStyle { primary, secondary, outline, text }

class ConnectlyButton extends StatelessWidget {
  const ConnectlyButton({super.key, required this.label, required this.onPressed, this.style = ConnectlyButtonStyle.primary, this.icon, this.isLoading = false, this.expand = false, this.enabled = true});
  final String label;
  final VoidCallback? onPressed;
  final ConnectlyButtonStyle style;
  final IconData? icon;
  final bool isLoading;
  final bool expand;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final VoidCallback? action = enabled && !isLoading ? onPressed : null;
    final List<Widget> buttonContent = <Widget>[
      if (isLoading)
        const SizedBox(
          width: 16,
          height: 16,
          child: CircularProgressIndicator(strokeWidth: 2),
        )
      else if (icon != null)
        Icon(icon, size: 18),
      Text(
        label,
        textAlign: TextAlign.center,
        softWrap: true,
      ),
    ];

    final Widget child = Wrap(
      alignment: WrapAlignment.center,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 8,
      runSpacing: 4,
      children: buttonContent,
    );

    switch (style) {
      case ConnectlyButtonStyle.primary:
        return SizedBox(width: expand ? double.infinity : null, child: ElevatedButton(onPressed: action, child: child));
      case ConnectlyButtonStyle.secondary:
        return SizedBox(width: expand ? double.infinity : null, child: FilledButton.tonal(onPressed: action, child: child));
      case ConnectlyButtonStyle.outline:
        return SizedBox(width: expand ? double.infinity : null, child: OutlinedButton(onPressed: action, child: child));
      case ConnectlyButtonStyle.text:
        return TextButton(onPressed: action, child: child);
    }
  }
}

class ConnectlyIconButton extends StatelessWidget {
  const ConnectlyIconButton({super.key, required this.icon, required this.semanticLabel, required this.onPressed, this.selected = false, this.size = 44});
  final IconData icon;
  final String semanticLabel;
  final VoidCallback? onPressed;
  final bool selected;
  final double size;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: semanticLabel,
    selected: selected,
    child: IconButton.filledTonal(onPressed: onPressed, icon: Icon(icon), iconSize: 20, constraints: BoxConstraints.tightFor(width: size, height: size), style: IconButton.styleFrom(backgroundColor: selected ? Theme.of(context).colorScheme.primary.withValues(alpha: .16) : null, foregroundColor: selected ? Theme.of(context).colorScheme.primary : null)),
  );
}
