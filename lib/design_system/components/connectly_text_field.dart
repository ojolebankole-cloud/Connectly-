import 'package:flutter/material.dart';

class ConnectlyTextField extends StatelessWidget {
  const ConnectlyTextField({super.key, required this.label, this.hint, this.controller, this.prefixIcon, this.suffixIcon, this.obscureText = false, this.keyboardType, this.validator, this.onChanged, this.maxLines = 1, this.textInputAction});
  final String label;
  final String? hint;
  final TextEditingController? controller;
  final IconData? prefixIcon;
  final Widget? suffixIcon;
  final bool obscureText;
  final TextInputType? keyboardType;
  final String? Function(String?)? validator;
  final ValueChanged<String>? onChanged;
  final int maxLines;
  final TextInputAction? textInputAction;

  @override
  Widget build(BuildContext context) => TextFormField(
    controller: controller,
    obscureText: obscureText,
    keyboardType: keyboardType,
    validator: validator,
    onChanged: onChanged,
    maxLines: maxLines,
    textInputAction: textInputAction,
    decoration: InputDecoration(labelText: label, hintText: hint, prefixIcon: prefixIcon == null ? null : Icon(prefixIcon), suffixIcon: suffixIcon),
  );
}
