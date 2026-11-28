import 'package:flutter/material.dart';

class LoadingIndicator extends StatelessWidget {
  const LoadingIndicator({super.key, required this.label});
  final String label;
  @override
  Widget build(BuildContext context) =>
      LinearProgressIndicator(semanticsLabel: label);
}
