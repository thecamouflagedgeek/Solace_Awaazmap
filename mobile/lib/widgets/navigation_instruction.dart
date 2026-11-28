import 'package:flutter/material.dart';

import '../models/route_model.dart';

class NavigationInstruction extends StatelessWidget {
  const NavigationInstruction({super.key, required this.instruction});
  final RouteInstruction instruction;
  @override
  Widget build(BuildContext context) => Semantics(
    liveRegion: true,
    child: ListTile(
      title: Text(instruction.instruction),
      subtitle: Text('${instruction.distanceM} m'),
    ),
  );
}
