import 'package:flutter/material.dart';

import '../tokens/app_tokens.dart';

Future<bool?> showConnectlyDialog({required BuildContext context, required String title, required Widget content, String confirmLabel = 'Continue', String cancelLabel = 'Cancel', VoidCallback? onConfirm, bool destructive = false}) => showDialog<bool>(
  context: context,
  builder: (BuildContext context) => AlertDialog(
    title: Text(title),
    content: content,
    actions: <Widget>[
      TextButton(onPressed: () => Navigator.of(context).pop(), child: Text(cancelLabel)),
      FilledButton(style: destructive ? FilledButton.styleFrom(backgroundColor: AppTokens.error) : null, onPressed: () { onConfirm?.call(); Navigator.of(context).pop(true); }, child: Text(confirmLabel)),
    ],
  ),
);
