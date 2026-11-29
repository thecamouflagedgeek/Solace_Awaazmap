import 'package:flutter/material.dart';

import '../l10n/app_localizations.dart';
import '../models/route_model.dart';

extension NavigationManeuver on RouteInstruction {
  String get turn =>
      maneuver ??
      (instruction.contains('turn slight left')
          ? 'slight left'
          : instruction.contains('turn slight right')
          ? 'slight right'
          : instruction.contains('turn left')
          ? 'left'
          : instruction.contains('turn right')
          ? 'right'
          : instruction.contains('turn u-turn')
          ? 'u-turn'
          : '');

  IconData get icon => switch (turn) {
    'left' => Icons.turn_left,
    'right' => Icons.turn_right,
    'slight left' => Icons.turn_slight_left,
    'slight right' => Icons.turn_slight_right,
    'u-turn' => Icons.u_turn_left,
    _ => switch (action) {
      'stairs' => Icons.stairs_outlined,
      'lift' => Icons.elevator_outlined,
      'ramp' => Icons.accessible_forward,
      _ => Icons.straight,
    },
  };

  String display(AppLocalizations l, {num? remaining}) {
    if (action == null) return instruction;
    final distance = '${(remaining ?? distanceM).round()} m';
    final movement = switch (action) {
      'stairs' => l.navUseStairs,
      'lift' => l.navUseLift,
      'ramp' => l.navUseRamp,
      _ => l.navContinue,
    };
    final next = switch (turn) {
      'left' => l.navTurnLeft,
      'right' => l.navTurnRight,
      'slight left' => l.navBearLeft,
      'slight right' => l.navBearRight,
      'u-turn' => l.navTurnAround,
      _ => endsAtDestination ? l.navDestinationAhead : '',
    };
    return [
      movement,
      distance,
      if (next.isNotEmpty) next,
      ?landmark,
    ].join(' · ');
  }
}
