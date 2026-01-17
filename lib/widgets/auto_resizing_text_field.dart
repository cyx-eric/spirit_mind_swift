import 'package:flutter/material.dart';

class AutoResizingTextField extends StatelessWidget {
  final TextEditingController controller;
  final String? hintText;
  final String? labelText;
  final Widget? prefixIcon;
  final FormFieldValidator<String>? validator;
  final int minLines;
  final int? maxLines;

  const AutoResizingTextField({
    Key? key,
    required this.controller,
    this.hintText,
    this.labelText,
    this.prefixIcon,
    this.validator,
    this.minLines = 1,
    this.maxLines, // Defaults to null for auto-expansion
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return TextFormField(
      controller: controller,
      minLines: minLines,
      maxLines: maxLines,
      keyboardType: TextInputType.multiline,
      decoration: InputDecoration(
        labelText: labelText,
        hintText: hintText,
        border: const OutlineInputBorder(),
        contentPadding: const EdgeInsets.all(12),
        prefixIcon: prefixIcon,
      ),
      validator: validator,
    );
  }
}
