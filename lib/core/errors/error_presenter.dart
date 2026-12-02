import 'package:flutter/material.dart';

import 'app_error.dart';

abstract final class ErrorPresenter {
  static String messageFor(Object error) {
    if (error is AppError) return error.message;
    return 'Something went wrong. Please try again.';
  }

  static void showSnackBar(BuildContext context, Object error) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(messageFor(error))));
  }
}
