import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../config/app_theme.dart';
import '../l10n/app_localizations.dart';
import '../models/account.dart';
import '../providers/emergency_provider.dart';
import '../providers/journey_provider.dart';
import '../providers/auth_provider.dart';
import '../models/journey_model.dart';
import '../models/voice_intent.dart';
import '../services/sos_siren.dart';
import '../services/location_service.dart';
import '../utils/coordinate_utils.dart';
import '../widgets/design.dart';
import '../widgets/awaaz_basemap.dart';
import '../widgets/awaaz_voice_fab.dart';
import '../widgets/voice_button.dart' show voiceRouteObserver;
import 'rescue_packet_screen.dart';

Future<bool> _dialEmergency() async {
  if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
    return await const MethodChannel('awaazmap/emergency')
            .invokeMethod<bool>('dial112') ??
        false;
  }
  return launchUrl(
    Uri(scheme: 'tel', path: '112'),
    mode: LaunchMode.externalApplication,
  );
}

class SosScreen extends StatelessWidget {
  const SosScreen({
    super.key,
    this.createSiren,
    this.openDialer = _dialEmergency,
  });
  final SosSiren Function()? createSiren;
  final Future<bool> Function() openDialer;

  @override
  Widget build(BuildContext context) => ChangeNotifierProvider(
    create: (_) => EmergencyProvider(createSiren?.call() ?? LocalSosSiren()),
    child: _SosContent(openDialer),
  );
}

class _SosContent extends StatefulWidget {
  const _SosContent(this.openDialer);
  final Future<bool> Function() openDialer;

  @override
  State<_SosContent> createState() => _SosContentState();
}

class _SosContentState extends State<_SosContent> with RouteAware {
  late final AppLifecycleListener _lifecycle;
  final _mapController = MapController();
  final _locationService = const LocationService();
  Position? _fix;
  StreamSubscription<Position>? _locationUpdates;
  Timer? _holdTimer;
  bool _mapReady = false, _holding = false;
  bool _packetOpen = false;

  @override
  void initState() {
    super.initState();
    final emergency = context.read<EmergencyProvider>();
    _lifecycle = AppLifecycleListener(
      onHide: () => unawaited(emergency.stopSiren()),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(_startLocationTracking());
      unawaited(_restoreJourney());
      final auth = context.read<AuthProvider>();
      if (auth.card == null) unawaited(_loadProfile(auth));
    });
  }

  Future<void> _restoreJourney() async {
    try {
      await context.read<JourneyProvider>().restore();
    } catch (_) {}
  }

  Future<void> _loadProfile(AuthProvider auth) async {
    try {
      await auth.loadCard();
    } catch (_) {}
  }

  @override
  void dispose() {
    _holdTimer?.cancel();
    _locationUpdates?.cancel();
    _mapController.dispose();
    voiceRouteObserver.unsubscribe(this);
    _lifecycle.dispose();
    super.dispose();
  }

  Future<void> _startLocationTracking() async {
    try {
      final fix = await _locationService.current();
      if (!mounted) return;
      if (fix != null) _onPosition(fix);
      _locationUpdates ??= _locationService.watch().listen(
        _onPosition,
        onError: (_) {},
      );
    } catch (_) {
      // The emergency actions remain available when location cannot be read.
    }
  }

  void _onPosition(Position fix) {
    if (!mounted ||
        !fix.latitude.isFinite ||
        !fix.longitude.isFinite ||
        !fix.accuracy.isFinite ||
        fix.accuracy <= 0) {
      return;
    }
    setState(() => _fix = fix);
    final sharing = context.read<JourneyProvider>();
    if (sharing.isActive) {
      unawaited(
        sharing.update(
          GeoPoint(
            latitude: fix.latitude,
            longitude: fix.longitude,
            accuracyM: fix.accuracy,
          ),
          const {},
        ),
      );
    }
    if (_mapReady) {
      try {
        _mapController.move(LatLng(fix.latitude, fix.longitude), 15);
      } catch (_) {}
    }
  }

  Future<void> _runSiren(EmergencyProvider emergency) async {
    if (_packetOpen) return;
    _packetOpen = true;
    try {
      unawaited(emergency.playSiren());
      unawaited(_updateSharedJourney());
      await showDialog<void>(
        context: context,
        builder: (context) {
          final l = AppLocalizations.of(context)!;
          return AlertDialog(
            title: Text(l.rescueInfo),
            scrollable: true,
            content: const RescuePacket(),
            actions: [
              ListenableBuilder(
                listenable: emergency,
                builder: (context, _) => emergency.sirenActive
                    ? TextButton(
                        onPressed: emergency.stopSiren,
                        child: Text(l.sosSirenStop),
                      )
                    : const SizedBox.shrink(),
              ),
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: Text(MaterialLocalizations.of(context).closeButtonLabel),
              ),
              FilledButton.icon(
                onPressed: () => _openPhone(context),
                icon: const Icon(Icons.call),
                label: Text(l.sosDial112),
              ),
            ],
          );
        },
      );
    } finally {
      _packetOpen = false;
    }
  }

  Future<void> _updateSharedJourney() async {
    final sharing = context.read<JourneyProvider>();
    final journey = sharing.value;
    if (journey == null || !sharing.isActive) return;
    try {
      await sharing.alert('sos');
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Could not update your shared journey.'),
          ),
        );
      }
      return;
    }
    try {
      final fix = await const LocationService().current().timeout(
        const Duration(seconds: 5),
      );
      if (fix != null &&
          fix.accuracy.isFinite &&
          sharing.value?.id == journey.id) {
        await sharing.update(
          GeoPoint(
            latitude: fix.latitude,
            longitude: fix.longitude,
            accuracyM: fix.accuracy,
          ),
          const {},
          force: true,
        );
      }
    } catch (_) {
      // The dashboard retains the last available fix.
    }
  }

  Future<bool> _openPhone(BuildContext dialogContext) async {
    final l = AppLocalizations.of(dialogContext)!;
    try {
      if (await widget.openDialer()) return true;
    } on Exception {
      // Keep the number and the medical packet available if handoff fails.
    }
    if (mounted && dialogContext.mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(l.sosDialUnavailable)));
    }
    return false;
  }

  Future<bool> _confirmVoiceAction(String title, String message) async {
    await speakPageResponse(context, message);
    if (!mounted) return false;
    return await showDialog<bool>(
        context: context,
        builder: (dialog) => AlertDialog(
          title: Text(title),
          content: Text(message),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialog, false),
              child: Text(MaterialLocalizations.of(dialog).cancelButtonLabel),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialog, true),
              child: const Text('Confirm'),
            ),
          ],
        ),
      ) ??
      false;
  }

  Future<void> _handleVoiceCommand(VoiceIntent command, String transcript) async {
    final query = transcript.toLowerCase();
    final emergency = context.read<EmergencyProvider>();
    final wantsCall = query.contains('112') ||
        query.contains('emergency services') ||
        query.contains('ambulance') ||
        query.contains('एम्बुलेंस') ||
        query.contains('dial') ||
        query.contains('कॉल 112') ||
        query.contains('फोन 112');
    final wantsSiren = query.contains('siren') || query.contains('alarm') ||
        query.contains('सायरन') || query.contains('अलार्म');
    final wantsContacts = query.contains('contact') || query.contains('alert') ||
        query.contains('notify') || query.contains('संपर्क') ||
        query.contains('सूचित');

    if (wantsCall) {
      if (!await _confirmVoiceAction('Call emergency services?', 'Open the phone app with 112 ready to call?')) return;
      final opened = await _openPhone(context);
      if (mounted) await speakPageResponse(context, opened
          ? 'The phone app was opened with 112. Complete the call in the phone app.'
          : 'I could not open the phone app. You can call 112 directly from your device.');
      return;
    }
    if (wantsSiren) {
      if (!await _confirmVoiceAction('Run the emergency siren?', 'This plays a loud alert and opens your emergency information.')) return;
      await _runSiren(emergency);
      if (mounted) {
        await speakPageResponse(
          context,
          emergency.sirenFailed
              ? 'The siren could not start. Your emergency information is available in the open panel.'
              : 'The siren action was started. Your emergency information is available in the open panel.',
        );
      }
      return;
    }
    if (wantsContacts) {
      if (!await _confirmVoiceAction('Prepare an emergency contact alert?', 'This prepares a message with your GPS location and opens the system share sheet. You must choose a contact and confirm sending there.')) return;
      await _notifyContacts();
      if (mounted) await speakPageResponse(context, 'The emergency contact workflow finished. Check the system share sheet; the message is only sent if you selected a contact and confirmed there.');
      return;
    }
    if (command.intent == IntentType.emergencySos ||
        command.intent == IntentType.requestAssistance) {
      await speakPageResponse(
        context,
        'Choose one action: open 112, run the siren, or prepare an emergency contact alert.',
      );
      if (!mounted) return;
      final action = await showModalBottomSheet<String>(
        context: context,
        showDragHandle: true,
        builder: (sheet) => SafeArea(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const ListTile(title: Text('Choose emergency assistance')),
            ListTile(leading: const Icon(Icons.phone), title: const Text('Open 112 dialler'), onTap: () => Navigator.pop(sheet, 'call')),
            ListTile(leading: const Icon(Icons.notifications_active), title: const Text('Run siren and show emergency info'), onTap: () => Navigator.pop(sheet, 'siren')),
            ListTile(leading: const Icon(Icons.people_alt), title: const Text('Prepare contact alert'), onTap: () => Navigator.pop(sheet, 'contacts')),
          ]),
        ),
      );
      if (!mounted || action == null) return;
      final confirmed = await _confirmVoiceAction('Confirm emergency action', 'Proceed with ${action == 'call' ? 'opening the 112 dialler' : action == 'siren' ? 'the siren and emergency information' : 'preparing an emergency contact message'}?');
      if (!confirmed || !mounted) return;
      if (action == 'call') {
        final opened = await _openPhone(context);
        if (mounted) await speakPageResponse(context, opened ? 'The phone app was opened with 112. Complete the call in the phone app.' : 'I could not open the phone app.');
      } else if (action == 'siren') {
        await _runSiren(emergency);
        if (mounted) {
          await speakPageResponse(
            context,
            emergency.sirenFailed
                ? 'The siren could not start. Your emergency information is available in the open panel.'
                : 'The siren action was started and your emergency information is available in the open panel.',
          );
        }
      } else {
        await _notifyContacts();
        if (mounted) await speakPageResponse(context, 'Check the system share sheet. The message is only sent if you choose a contact and confirm there.');
      }
      return;
    }
    await speakPageResponse(context, 'You can ask me to open 112, run the siren, or prepare an emergency contact alert.');
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final route = ModalRoute.of(context);
    if (route != null) voiceRouteObserver.subscribe(this, route);
  }

  @override
  void didPushNext() {
    if (!_packetOpen) unawaited(context.read<EmergencyProvider>().stopSiren());
  }

  @override
  void didPop() => unawaited(context.read<EmergencyProvider>().stopSiren());

  void _beginHold() {
    _holdTimer?.cancel();
    setState(() => _holding = true);
    _holdTimer = Timer(const Duration(seconds: 3), () {
      if (!mounted) return;
      setState(() => _holding = false);
      unawaited(HapticFeedback.heavyImpact());
      unawaited(_openPhone(context).then((_) {}));
    });
  }

  void _endHold() {
    _holdTimer?.cancel();
    if (_holding) setState(() => _holding = false);
  }

  Future<void> _toggleLiveLocation(bool enabled) async {
    final sharing = context.read<JourneyProvider>();
    if (enabled && !sharing.isActive) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Plan a route and confirm sharing to enable live tracking.',
          ),
        ),
      );
      await Navigator.pushNamed(context, '/destination');
      return;
    }
    if (!enabled && sharing.isActive) {
      final stop = await showDialog<bool>(
        context: context,
        builder: (dialog) => AlertDialog(
          title: const Text('Stop live location sharing?'),
          content: const Text(
            'Your active journey tracking link will be revoked.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialog, false),
              child: Text(MaterialLocalizations.of(dialog).cancelButtonLabel),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialog, true),
              child: const Text('Stop sharing'),
            ),
          ],
        ),
      );
      if (stop == true && mounted) {
        try {
          await sharing.end();
        } catch (_) {
          _showMessage('Could not stop live location sharing.');
        }
      }
    }
  }

  Future<void> _notifyContacts() async {
    final auth = context.read<AuthProvider>();
    if (auth.card == null) {
      try {
        await auth.loadCard();
      } catch (_) {}
    }
    if (!mounted) return;
    final contacts = auth.card?.contacts ?? const <AccountContact>[];
    if (contacts.isEmpty) {
      _showMessage('Add an emergency contact before preparing an SOS message.');
      await Navigator.pushNamed(context, '/contacts');
      return;
    }
    final sharing = context.read<JourneyProvider>();
    Position? fix = _fix;
    if (fix == null) {
      try {
        fix = await _locationService.current();
      } catch (_) {}
    }
    if (!mounted) return;
    if (fix == null) {
      _showMessage(
        'Could not get your GPS location. Check location permission and try again.',
      );
      return;
    }
    _onPosition(fix);
    final status =
        'SOS: I need emergency assistance. My GPS location is ${fix.latitude.toStringAsFixed(5)}, ${fix.longitude.toStringAsFixed(5)} (accuracy about ${fix.accuracy.round()} metres).';
    var link = '';
    if (sharing.isActive) {
      try {
        await sharing.alert('sos');
        await sharing.update(
          GeoPoint(
            latitude: fix.latitude,
            longitude: fix.longitude,
            accuracyM: fix.accuracy,
          ),
          const {},
          force: true,
        );
        link = (await sharing.ensureLink())?.toString() ?? '';
      } catch (_) {
        _showMessage('Could not update the active journey alert.');
      }
    }
    final text = [
      status,
      if (sharing.isActive && link.isNotEmpty) 'Live journey: $link',
      'Choose a trusted contact in the share sheet and confirm to send.',
    ].join('\n');
    try {
      final render = context.findRenderObject();
      await SharePlus.instance.share(
        ShareParams(
          title: 'Emergency SOS',
          text: text,
          sharePositionOrigin: render is RenderBox && render.hasSize
              ? render.localToGlobal(Offset.zero) & render.size
              : null,
        ),
      );
    } catch (_) {
      if (mounted) _showMessage('Could not open the system share sheet.');
    }
  }

  void _showMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  Widget _locationMap(JourneyProvider sharing) {
    final journey = sharing.isActive ? sharing.value : null;
    final shared = journey?.currentLocation;
    final point = _fix != null
        ? LatLng(_fix!.latitude, _fix!.longitude)
        : shared == null
        ? null
        : LatLng(shared.latitude, shared.longitude);
    if (point == null) {
      return Container(
        height: 104,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: const Color(0xfff5f0e8),
          borderRadius: BorderRadius.circular(16),
        ),
        child: const Text('Waiting for a GPS location fix…'),
      );
    }
    final route =
        journey?.routeGeometry
            .map((item) => LatLng(item.latitude, item.longitude))
            .toList() ??
        const <LatLng>[];
    final accuracy = _fix?.accuracy ?? shared?.accuracyM;
    return ClipRRect(
      borderRadius: BorderRadius.circular(16),
      child: SizedBox(
        height: 104,
        child: FlutterMap(
          mapController: _mapController,
          options: MapOptions(
            initialCenter: point,
            initialZoom: 15,
            onMapReady: () {
              _mapReady = true;
              try {
                _mapController.move(point, 15);
              } catch (_) {}
            },
          ),
          children: [
            const AwaazBasemap(),
            if (accuracy != null && accuracy > 0)
              CircleLayer(
                circles: [
                  CircleMarker(
                    point: point,
                    radius: accuracy,
                    useRadiusInMeter: true,
                    color: const Color(0x223b82f6),
                    borderColor: const Color(0x803b82f6),
                    borderStrokeWidth: 1,
                  ),
                ],
              ),
            if (route.length > 1)
              PolylineLayer(
                polylines: [
                  Polyline(points: route, color: Colors.white, strokeWidth: 6),
                  Polyline(
                    points: route,
                    color: const Color(0xffffc323),
                    strokeWidth: 3.5,
                  ),
                ],
              ),
            MarkerLayer(
              markers: [
                Marker(
                  point: point,
                  width: 26,
                  height: 26,
                  child: Container(
                    decoration: BoxDecoration(
                      color: const Color(0xff1684ef),
                      shape: BoxShape.circle,
                      border: Border.all(color: Colors.white, width: 3),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final emergency = context.watch<EmergencyProvider>();
    final sharing = context.watch<JourneyProvider>();
    final auth = context.watch<AuthProvider>();
    final journey = sharing.isActive ? sharing.value : null;
    final contacts = auth.card?.contacts ?? const <AccountContact>[];
    final sharedCount = journey?.contactIds.length ?? 0;
    final medical = auth.card?.medical;
    final hasMedicalInfo =
        medical != null &&
        ((medical.bloodGroup?.trim().isNotEmpty ?? false) ||
            medical.conditions.isNotEmpty ||
            medical.medications.isNotEmpty ||
            medical.allergies.isNotEmpty ||
            medical.history.trim().isNotEmpty ||
            medical.instructions.trim().isNotEmpty);
    final prepared = contacts.isNotEmpty && hasMedicalInfo;
    return DesignPage(
      title: 'Emergency SOS',
      showSos: false,
      floatingActionButton: AwaazVoiceFab(onCommand: _handleVoiceCommand),
      children: [
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              colors: [Color(0xffd84a49), Color(0xff951c26)],
            ),
            borderRadius: BorderRadius.circular(24),
          ),
          child: Row(
            children: [
              SizedBox(
                width: 132,
                child: Column(
                  children: [
                    GestureDetector(
                      onTapDown: (_) => _beginHold(),
                      onTapUp: (_) => _endHold(),
                      onTapCancel: _endHold,
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 180),
                        width: _holding ? 124 : 116,
                        height: _holding ? 124 : 116,
                        decoration: BoxDecoration(
                          color: const Color(0xffc91c25),
                          shape: BoxShape.circle,
                          border: Border.all(color: Colors.white, width: 3),
                          boxShadow: const [
                            BoxShadow(
                              color: Color(0x88ffffff),
                              blurRadius: 18,
                              spreadRadius: 8,
                            ),
                            BoxShadow(
                              color: Color(0x55800000),
                              blurRadius: 12,
                              spreadRadius: 3,
                            ),
                          ],
                        ),
                        child: const Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(Icons.call, color: Colors.white, size: 42),
                            SizedBox(height: 2),
                            Text(
                              'SOS',
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 25,
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                    const Text(
                      'Hold to call 112',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Container(width: 1, height: 142, color: Colors.white38),
              const SizedBox(width: 14),
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Get immediate assistance',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 22,
                        height: 1.1,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    SizedBox(height: 10),
                    Text(
                      'Alert trusted contacts, share your live location and reach emergency support.',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 13,
                        height: 1.35,
                      ),
                    ),
                    SizedBox(height: 14),
                    Text(
                      'Press and hold for 3 seconds',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: Color(0xff351719),
                        backgroundColor: Color(0xffffefea),
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        Row(
          children: [
            Expanded(
              child: _SosActionCard(
                icon: Icons.call_outlined,
                title: 'Call 112',
                subtitle: 'Emergency services',
                onTap: () => _openPhone(context),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _SosActionCard(
                icon: Icons.notifications_active_outlined,
                iconColor: emergencyRed,
                title: emergency.sirenActive ? 'Stop Siren' : 'Run Siren',
                subtitle: emergency.sirenActive
                    ? 'Siren is playing'
                    : 'Make a loud alert',
                onTap: emergency.sirenActive
                    ? emergency.stopSiren
                    : () => _runSiren(emergency),
              ),
            ),
          ],
        ),
        if (emergency.sirenFailed)
          Semantics(
            liveRegion: true,
            child: Text(
              'The siren could not play. Check device audio and try again.',
              style: TextStyle(color: emergencyRed),
            ),
          ),
        Surface(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const IconTile(Icons.location_on_outlined, size: 48),
                  const SizedBox(width: 10),
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Share Live Location',
                          style: TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                        Text(
                          'Let trusted contacts track you in real time.',
                          style: TextStyle(fontSize: 12),
                        ),
                      ],
                    ),
                  ),
                  Switch(
                    value: sharing.isActive,
                    activeTrackColor: gold,
                    onChanged: _toggleLiveLocation,
                  ),
                ],
              ),
              const SizedBox(height: 12),
              _locationMap(sharing),
              const SizedBox(height: 10),
              Row(
                children: [
                  Icon(
                    Icons.circle,
                    size: 12,
                    color: sharing.isActive
                        ? const Color(0xff48b84a)
                        : const Color(0xffa59d91),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          sharing.isActive
                              ? 'Sharing now'
                              : _fix == null
                              ? 'Waiting for GPS'
                              : 'GPS location ready',
                          style: const TextStyle(fontWeight: FontWeight.w900),
                        ),
                        Text(
                          sharing.isActive
                              ? '$sharedCount ${sharedCount == 1 ? 'contact can' : 'contacts can'} view your location'
                              : 'Plan a route and confirm sharing to enable live tracking.',
                          style: const TextStyle(fontSize: 11),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Plan a route',
                    onPressed: () =>
                        Navigator.pushNamed(context, '/destination'),
                    icon: const Icon(Icons.chevron_right),
                  ),
                ],
              ),
            ],
          ),
        ),
        _SosFeatureCard(
          icon: Icons.groups_2_outlined,
          title: 'Notify Trusted Contacts',
          subtitle:
              'Prepare an SOS message with your location and trip details.',
          onTap: _notifyContacts,
        ),
        _SosFeatureCard(
          icon: Icons.medical_services_outlined,
          title: 'Share Medical ID',
          subtitle: 'Review and share the health details you have authorised.',
          onTap: () => Navigator.pushNamed(context, '/profile'),
        ),
        _SosFeatureCard(
          icon: Icons.person_outline,
          title: 'Emergency Contacts',
          subtitle:
              '${contacts.length} ${contacts.length == 1 ? 'contact' : 'contacts'} added',
          onTap: () => Navigator.pushNamed(context, '/contacts'),
        ),
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: const Color(0xffeaf5df),
            borderRadius: BorderRadius.circular(24),
            boxShadow: cardShadow,
          ),
          child: Row(
            children: [
              Icon(
                prepared ? Icons.verified_user_outlined : Icons.shield_outlined,
                size: 38,
                color: prepared ? const Color(0xff278e38) : ink,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      prepared ? 'You’re prepared' : 'Finish emergency setup',
                      style: const TextStyle(
                        fontWeight: FontWeight.w900,
                        fontSize: 16,
                      ),
                    ),
                    Text(
                      prepared
                          ? 'Medical information and trusted contacts are set up.'
                          : 'Add a trusted contact and medical details to your profile.',
                      style: const TextStyle(fontSize: 12),
                    ),
                  ],
                ),
              ),
              Icon(
                prepared ? Icons.check_circle : Icons.chevron_right,
                color: const Color(0xff278e38),
                size: 28,
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _SosActionCard extends StatelessWidget {
  const _SosActionCard({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.iconColor = ink,
  });

  final IconData icon;
  final String title, subtitle;
  final VoidCallback onTap;
  final Color iconColor;

  @override
  Widget build(BuildContext context) => Surface(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
    child: InkWell(
      borderRadius: BorderRadius.circular(18),
      onTap: onTap,
      child: Row(
        children: [
          IconTile(icon, size: 42),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w900,
                    color: iconColor,
                  ),
                ),
                Text(
                  subtitle,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 10),
                ),
              ],
            ),
          ),
          const Icon(Icons.chevron_right, size: 22),
        ],
      ),
    ),
  );
}

class _SosFeatureCard extends StatelessWidget {
  const _SosFeatureCard({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final IconData icon;
  final String title, subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Surface(
    padding: EdgeInsets.zero,
    child: ListTile(
      onTap: onTap,
      leading: IconTile(icon, size: 48),
      title: Text(title, style: const TextStyle(fontWeight: FontWeight.w900)),
      subtitle: Text(subtitle),
      trailing: const Icon(Icons.chevron_right),
    ),
  );
}
