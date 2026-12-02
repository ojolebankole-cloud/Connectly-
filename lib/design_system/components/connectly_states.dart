import 'package:flutter/material.dart';

import 'connectly_button.dart';

class ConnectlyEmptyState extends StatelessWidget {
  const ConnectlyEmptyState({super.key, required this.title, required this.message, this.icon = Icons.inbox_outlined, this.actionLabel, this.onAction});
  final String title;
  final String message;
  final IconData icon;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) => Center(child: Padding(padding: const EdgeInsets.all(28), child: Column(mainAxisSize: MainAxisSize.min, children: <Widget>[Icon(icon, size: 42, color: Theme.of(context).colorScheme.onSurfaceVariant), const SizedBox(height: 16), Text(title, style: Theme.of(context).textTheme.titleLarge, textAlign: TextAlign.center), const SizedBox(height: 8), Text(message, style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant), textAlign: TextAlign.center), if (actionLabel != null && onAction != null) ...<Widget>[const SizedBox(height: 20), ConnectlyButton(label: actionLabel!, onPressed: onAction, style: ConnectlyButtonStyle.secondary)]])));
}

class ConnectlyErrorState extends StatelessWidget {
  const ConnectlyErrorState({super.key, required this.message, this.onRetry});
  final String message;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) => ConnectlyEmptyState(title: 'Something went wrong', message: message, icon: Icons.error_outline_rounded, actionLabel: onRetry == null ? null : 'Try again', onAction: onRetry);
}

class ConnectlyLoading extends StatelessWidget {
  const ConnectlyLoading({super.key, this.label = 'Loading'});
  final String label;

  @override
  Widget build(BuildContext context) => Semantics(label: label, liveRegion: true, child: const Center(child: SizedBox(width: 28, height: 28, child: CircularProgressIndicator(strokeWidth: 2.5))));
}
