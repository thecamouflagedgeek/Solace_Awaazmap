import 'package:flutter/material.dart';

class ErrorState extends StatelessWidget {
  const ErrorState({super.key, required this.message});
  final String message;
  @override
  Widget build(BuildContext context) =>
      Semantics(liveRegion: true, child: Text(message));
}
