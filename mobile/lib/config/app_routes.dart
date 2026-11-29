import 'package:flutter/material.dart';

import '../screens/home_screen.dart';
import '../screens/landing_screen.dart';
import '../screens/auth_screen.dart';
import '../screens/assistant_screen.dart';
import '../screens/sos_screen.dart';
import '../screens/onboarding_screen.dart';
import '../screens/medical_profile_screen.dart';
import '../screens/emergency_contacts_screen.dart';
import '../screens/destination_screen.dart';
import '../screens/route_preview_screen.dart';
import '../screens/navigation_screen.dart';
import '../screens/transit_journeys_screen.dart';
import '../screens/transport_screen.dart';
import '../screens/facilities_screen.dart';
import '../screens/rescue_packet_screen.dart';
import '../screens/journey_sharing_screen.dart';
import '../screens/settings_screen.dart';

Map<String, WidgetBuilder> appRoutes({required bool checkBackend}) => {
  '/': (_) => const LandingScreen(),
  '/landing': (_) => const LandingScreen(),
  '/auth': (_) => const AuthScreen(),
  '/assistant': (_) => const AssistantScreen(),
  '/home': (_) => HomeScreen(checkBackend: checkBackend),
  '/sos': (_) => const SosScreen(),
  '/onboarding': (_) => const OnboardingScreen(),
  '/profile': (_) => const MedicalProfileScreen(),
  '/contacts': (_) => const EmergencyContactsScreen(),
  '/destination': (_) => const DestinationScreen(),
  '/route-preview': (_) => const RoutePreviewScreen(),
  '/navigation': (_) => const NavigationScreen(),
  '/transport': (_) => const TransportScreen(),
  '/transit-journeys': (_) => const TransitJourneysScreen(),
  '/facilities': (_) => const FacilitiesScreen(),
  '/rescue-packet': (_) => const RescuePacketScreen(),
  '/journey-sharing': (_) => const JourneySharingScreen(),
  '/settings': (_) => const SettingsScreen(),
};
