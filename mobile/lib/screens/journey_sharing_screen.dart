import 'dart:async';
import 'dart:math' as math;

import 'package:geolocator/geolocator.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../config/app_theme.dart';
import '../l10n/app_localizations.dart';
import '../models/account.dart';
import '../models/journey_model.dart';
import '../providers/auth_provider.dart';
import '../providers/journey_provider.dart';
import '../providers/voice_provider.dart';
import '../utils/coordinate_utils.dart';
import '../widgets/design.dart';
import '../widgets/voice_button.dart';
import '../widgets/awaaz_basemap.dart';
import '../widgets/voice_command_panel.dart';
import '../models/voice_intent.dart';
import '../providers/app_provider.dart';
import '../services/location_service.dart';
import '../services/journey_share_image.dart';

class CheckInShareOutcome {
  const CheckInShareOutcome({
    required this.recorded,
    this.whatsappOpened = false,
    this.shareSheetOpened = false,
    this.contactName,
  });

  final bool recorded, whatsappOpened, shareSheetOpened;
  final String? contactName;
}

Future<void> configureJourneySharing(
  BuildContext context,
  GeoPoint destination,
  String name, {
  String originName = '',
  List<GeoPoint> routeGeometry = const [],
  double? remainingM,
  int? etaMinutes,
}) async {
  final auth = context.read<AuthProvider>();
  final owner = auth.token;
  final sharing = context.read<JourneyProvider>();
  try {
    if (auth.card == null) await auth.loadCard();
    if (!context.mounted || owner != auth.token) return;
    final contacts = auth.card?.contacts ?? const <AccountContact>[];
    final selected = <int>{};
    var medical = false;
    final allowed = await showDialog<bool>(
      context: context,
      builder: (dialog) => StatefulBuilder(
        builder: (dialog, change) => AlertDialog(
          title: const Text('Share my journey'),
          scrollable: true,
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                'Selected contacts are saved for this AwaazMap journey. The system share sheet will open next; choose WhatsApp and a recipient to send the route image and details. The image is a snapshot, not a live-updating map.',
              ),
              if (contacts.isEmpty)
                const Text(
                  'Add an emergency contact in your Medical ID first.',
                ),
              for (final contact in contacts)
                CheckboxListTile(
                  title: Text(contact.name),
                  subtitle: Text(contact.relationship),
                  value: selected.contains(contact.id),
                  onChanged: (on) => change(() {
                    if (on == true) {
                      selected.add(contact.id);
                    } else {
                      selected.remove(contact.id);
                    }
                  }),
                ),
              if (contacts.isNotEmpty)
                VoiceButton(
                  compact: true,
                  onTranscript: (text) {
                    final match = RegExp(
                      r'^share my journey with (.+?)[.!?]*$',
                      caseSensitive: false,
                    ).firstMatch(text.trim());
                    final name = match?.group(1)?.toLowerCase();
                    if (name == null) return;
                    final matching = contacts
                        .where(
                          (contact) =>
                              contact.name.toLowerCase() == name ||
                              contact.relationship.toLowerCase() == name,
                        )
                        .toList();
                    if (matching.length == 1) {
                      change(() => selected.add(matching.single.id));
                    }
                  },
                ),
              if (contacts.isNotEmpty)
                SwitchListTile(
                  title: const Text(
                    'Show authorised Medical ID fields if I activate SOS',
                  ),
                  value: medical,
                  onChanged: (value) => change(() => medical = value),
                ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialog, false),
              child: Text(MaterialLocalizations.of(dialog).cancelButtonLabel),
            ),
            FilledButton(
              onPressed: selected.isEmpty
                  ? null
                  : () => Navigator.pop(dialog, true),
              child: const Text('Confirm sharing'),
            ),
          ],
        ),
      ),
    );
    if (allowed != true || !context.mounted || owner != auth.token) return;
    await sharing.start(
      destination,
      name,
      selected.toList(),
      medical,
      originName: originName,
      routeGeometry: routeGeometry,
      remainingM: remainingM,
      etaMinutes: etaMinutes,
    );
    if (context.mounted && owner == auth.token) await shareJourneyLink(context);
  } catch (_) {
    if (context.mounted) _journeyError(context);
  }
}

Future<bool> shareJourneyLink(BuildContext context, {String? status}) async {
  final sharing = context.read<JourneyProvider>();
  final journey = sharing.isActive ? sharing.value : null;
  final render = context.findRenderObject();
  if (!context.mounted) return false;
  if (journey == null && status == null) return false;
  try {
    final message = <String>[
      if (status != null) status,
      if (journey != null && journey.originName.isNotEmpty)
        'From: ${journey.originName}',
      if (journey != null)
        'Destination: ${journey.destinationName.isEmpty ? 'Destination' : journey.destinationName}',
      if (journey?.remainingM != null)
        'Remaining: ${journey!.remainingM! >= 1000 ? '${(journey.remainingM! / 1000).toStringAsFixed(1)} km' : '${journey.remainingM!.round()} m'}',
      if (journey?.etaMinutes != null) 'ETA: ${journey!.etaMinutes} min',
      if (journey != null)
        'AwaazMap route snapshot and journey details are attached.',
    ].join('\n');
    final image = journey == null
        ? null
        : await renderJourneyShareImage(journey);
    if (!context.mounted) return false;
    await SharePlus.instance.share(
      ShareParams(
        text: message,
        files: image == null
            ? null
            : [
                XFile.fromData(
                  image,
                  name: 'awaazmap-journey.png',
                  mimeType: 'image/png',
                ),
              ],
        fileNameOverrides: image == null ? null : ['awaazmap-journey.png'],
        sharePositionOrigin: render is RenderBox && render.hasSize
            ? render.localToGlobal(Offset.zero) & render.size
            : null,
      ),
    );
    return true;
  } catch (_) {
    if (context.mounted) _journeyError(context);
    return false;
  }
}

Future<CheckInShareOutcome> recordAndShareSafetyCheckIn(
  BuildContext context,
) async {
  final sharing = context.read<JourneyProvider>();
  final auth = context.read<AuthProvider>();
  try {
    await sharing.checkIn();
  } catch (_) {
    if (context.mounted) _journeyError(context);
    return const CheckInShareOutcome(recorded: false);
  }
  if (!context.mounted) return const CheckInShareOutcome(recorded: true);

  if (auth.card == null) {
    try {
      await auth.loadCard();
    } catch (_) {}
  }
  if (!context.mounted) return const CheckInShareOutcome(recorded: true);
  final contacts = auth.card?.contacts ?? const <AccountContact>[];
  if (contacts.isEmpty) {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text(
          'Safety check-in recorded. Add an emergency contact to share it on WhatsApp.',
        ),
      ),
    );
    return const CheckInShareOutcome(recorded: true);
  }

  AccountContact? contact;
  final primary = contacts.where((item) => item.primary).toList();
  if (contacts.length == 1) {
    contact = contacts.single;
  } else if (primary.length == 1) {
    contact = primary.single;
  } else {
    contact = await showModalBottomSheet<AccountContact>(
      context: context,
      showDragHandle: true,
      builder: (sheet) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            const ListTile(
              title: Text('Send check-in to an emergency contact'),
            ),
            for (final item in contacts)
              ListTile(
                leading: const Icon(Icons.person_outline),
                title: Text(item.name),
                subtitle: Text(item.phone),
                onTap: () => Navigator.pop(sheet, item),
              ),
          ],
        ),
      ),
    );
  }
  if (!context.mounted) return const CheckInShareOutcome(recorded: true);
  if (contact == null) return const CheckInShareOutcome(recorded: true);

  const message = 'Hey, I am okay';
  var digits = contact.phone.replaceAll(RegExp(r'\D'), '');
  if (!contact.phone.trim().startsWith('+') && digits.length == 10) {
    digits = '91$digits';
  }
  if (digits.length >= 8) {
    final whatsapp = Uri.https('wa.me', '/$digits', {'text': message});
    try {
      final opened = await launchUrl(
        whatsapp,
        mode: LaunchMode.externalApplication,
      );
      if (opened) {
        return CheckInShareOutcome(
          recorded: true,
          whatsappOpened: true,
          contactName: contact.name,
        );
      }
    } catch (_) {
      // Use the system share sheet if WhatsApp cannot handle the deep link.
    }
  }

  try {
    await SharePlus.instance.share(
      ShareParams(text: message, subject: 'Safety check-in'),
    );
    return CheckInShareOutcome(
      recorded: true,
      shareSheetOpened: true,
      contactName: contact.name,
    );
  } catch (_) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Safety check-in recorded, but WhatsApp could not be opened.',
          ),
        ),
      );
    }
    return CheckInShareOutcome(recorded: true, contactName: contact.name);
  }
}

void _journeyError(BuildContext context) => ScaffoldMessenger.of(context)
    .showSnackBar(
      SnackBar(content: Text(AppLocalizations.of(context)!.accountUnavailable)),
    );

Future<void> endJourneySharing(BuildContext context) async {
  try {
    await context.read<JourneyProvider>().end();
  } catch (_) {
    if (context.mounted) _journeyError(context);
  }
}

Future<void> journeyCheckIn(BuildContext context) async {
  final voice = context.read<VoiceProvider>();
  await voice.stop();
  if (!context.mounted) return;
  final result = await showDialog<String>(
    context: context,
    builder: (dialog) => AlertDialog(
      title: const Text('How is your journey going?'),
      scrollable: true,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Text(
            'Say “I’m safe”, “Main theek hoon”, “I need help”, “I’ll be late”, “Stop sharing”, or “I’ve reached”.',
          ),
          VoiceButton(
            compact: true,
            onTranscript: (text) {
              final words = text
                  .toLowerCase()
                  .replaceAll(RegExp(r'[.!,’]'), '')
                  .trim();
              final action = switch (words) {
                "im safe" ||
                "i'm safe" ||
                'i am safe' ||
                'main theek hoon' ||
                'मैं ठीक हूँ' ||
                'मैं ठीक हूं' ||
                'मी ठीक आहे' => 'safe',
                'i need help' ||
                'मुझे मदद चाहिए' ||
                'मला मदत हवी आहे' => 'assistance',
                "ill be late" || "i'll be late" || 'i will be late' => 'late',
                'stop sharing' || 'stop sharing my location' => 'stop',
                "ive reached" ||
                "i've reached" ||
                'i have reached' => 'arrived',
                _ => null,
              };
              if (action != null) Navigator.pop(dialog, action);
            },
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dialog),
          child: Text(MaterialLocalizations.of(dialog).cancelButtonLabel),
        ),
        TextButton(
          onPressed: () => Navigator.pop(dialog, 'assistance'),
          child: const Text('I need help'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(dialog, 'safe'),
          child: const Text('I’m safe'),
        ),
      ],
    ),
  );
  if (!context.mounted || result == null) return;
  final sharing = context.read<JourneyProvider>();
  try {
    switch (result) {
      case 'safe':
        final outcome = await recordAndShareSafetyCheckIn(context);
        if (context.mounted) {
          await voice.speak(
            !outcome.recorded
                ? 'I could not record your safety check-in.'
                : outcome.whatsappOpened
                ? 'Your check-in was recorded. WhatsApp opened a message to ${outcome.contactName}; tap Send to notify them.'
                : outcome.shareSheetOpened
                ? 'Your check-in was recorded. Choose WhatsApp and a contact in the share sheet, then tap Send.'
                : 'Your check-in was recorded, but no WhatsApp message was opened.',
            context.read<AppProvider>().locale.toLanguageTag(),
          );
        }
      case 'assistance' || 'late':
        await sharing.alert(result);
        if (context.mounted) {
          await shareJourneyLink(
            context,
            status: result == 'late'
                ? 'I’ll be late.'
                : 'I need help with my journey.',
          );
        }
      case 'arrived':
        await sharing.end();
        if (context.mounted) await shareArrival(context);
      case 'stop':
        await sharing.end();
    }
  } catch (_) {
    if (context.mounted) _journeyError(context);
  }
}

Future<void> shareArrival(BuildContext context) async {
  try {
    final render = context.findRenderObject();
    await SharePlus.instance.share(
      ShareParams(
        text: 'I have arrived. My AwaazMap journey has ended.',
        sharePositionOrigin: render is RenderBox && render.hasSize
            ? render.localToGlobal(Offset.zero) & render.size
            : null,
      ),
    );
  } catch (_) {
    if (context.mounted) _journeyError(context);
  }
}

class JourneySharingScreen extends StatefulWidget {
  const JourneySharingScreen({super.key});

  @override
  State<JourneySharingScreen> createState() => _JourneySharingScreenState();
}

class _JourneySharingScreenState extends State<JourneySharingScreen> {
  final _mapController = MapController();
  final _locationService = const LocationService();
  Position? _deviceFix;
  StreamSubscription<Position>? _locationUpdates;
  bool _locationLoading = true, _mapReady = false;
  String? _locationError;
  List<JourneyHistoryItem> _history = const [];
  bool _historyLoading = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      unawaited(_startLocationTracking());
      try {
        await Future.wait([
          context.read<JourneyProvider>().restore(),
          context.read<AuthProvider>().loadCard(),
          _loadHistory(),
        ]);
      } catch (_) {
        if (mounted) _journeyError(context);
      }
    });
  }

  @override
  void dispose() {
    _locationUpdates?.cancel();
    _mapController.dispose();
    super.dispose();
  }

  Future<void> _startLocationTracking() async {
    try {
      final fix = await _locationService.current();
      if (!mounted) return;
      if (fix == null) {
        setState(() {
          _locationLoading = false;
          _locationError = 'Location permission or GPS is unavailable.';
        });
      } else {
        _onDevicePosition(fix);
      }
      _locationUpdates ??= _locationService.watch().listen(
        _onDevicePosition,
        onError: (_) {
          if (mounted) {
            setState(() {
              _locationLoading = false;
              _locationError = 'Live GPS updates are unavailable.';
            });
          }
        },
      );
    } catch (_) {
      if (mounted) {
        setState(() {
          _locationLoading = false;
          _locationError = 'Live GPS updates are unavailable.';
        });
      }
    }
  }

  void _onDevicePosition(Position fix) {
    if (!fix.latitude.isFinite ||
        !fix.longitude.isFinite ||
        !fix.accuracy.isFinite ||
        fix.accuracy <= 0) {
      return;
    }
    if (!mounted) return;
    setState(() {
      _deviceFix = fix;
      _locationLoading = false;
      _locationError = null;
    });
    final point = LatLng(fix.latitude, fix.longitude);
    if (_mapReady) {
      try {
        _mapController.move(
          point,
          _mapController.camera.zoom < 15 ? 15 : _mapController.camera.zoom,
        );
      } catch (_) {
        // The map may be rebuilding; its ready callback centers on the next fix.
      }
    }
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
  }

  Future<void> _refreshDeviceLocation() async {
    setState(() {
      _locationLoading = true;
      _locationError = null;
    });
    try {
      final fix = await _locationService.current();
      if (!mounted) return;
      if (fix == null) {
        setState(() {
          _locationLoading = false;
          _locationError = 'Location permission or GPS is unavailable.';
        });
      } else {
        _onDevicePosition(fix);
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _locationLoading = false;
          _locationError = 'Live GPS updates are unavailable.';
        });
      }
    }
  }

  Future<void> _loadHistory() async {
    try {
      final items = await context.read<JourneyProvider>().service.history();
      if (mounted) setState(() => _history = items);
    } catch (error) {
      if (mounted) _journeyError(context);
    } finally {
      if (mounted) setState(() => _historyLoading = false);
    }
  }

  Future<void> _speakPageData() async {
    final voice = context.read<VoiceProvider>();
    final sharing = context.read<JourneyProvider>();
    final auth = context.read<AuthProvider>();
    final contacts = auth.card?.contacts ?? const <AccountContact>[];
    final journey = sharing.isActive ? sharing.value : null;
    final current = _deviceFix;
    final locationText = current == null
        ? 'GPS location is unavailable. ${_locationError ?? 'Waiting for a device fix.'}'
        : 'Your GPS location is ${current.latitude.toStringAsFixed(5)}, ${current.longitude.toStringAsFixed(5)}, accuracy about ${current.accuracy.round()} metres.';
    final routeText = journey == null
        ? 'There is no active route and location sharing is off.'
        : 'Live route to ${journey.destinationName.isEmpty ? 'your destination' : journey.destinationName}. '
              '${journey.etaMinutes == null ? 'Arrival time is unavailable.' : 'Estimated arrival in ${journey.etaMinutes} minutes.'} '
              '${journey.remainingM == null ? 'Remaining distance is unavailable.' : '${_distance(journey.remainingM!)} remain.'}';
    final sharedNames = journey == null
        ? ''
        : contacts
              .where((person) => journey.contactIds.contains(person.id))
              .map((person) => person.name)
              .join(', ');
    final recent = _history
        .take(3)
        .map(
          (item) =>
              '${item.destinationName}, ${item.status == 'active' ? 'active' : 'completed'}, ${_time(item.startedAt)}',
        )
        .join('. ');
    final text = [
      locationText,
      routeText,
      if (journey == null)
        contacts.isEmpty
            ? 'No saved trusted contacts.'
            : 'Saved trusted contacts: ${contacts.take(2).map((person) => person.name).join(', ')}.'
      else
        sharedNames.isEmpty
            ? 'No trusted contacts are currently sharing this route.'
            : 'Sharing with $sharedNames.',
      if (recent.isNotEmpty) 'Recent shares: $recent.',
    ].join(' ');
    await voice.speak(text, context.read<AppProvider>().locale.toLanguageTag());
  }

  Future<void> _handleVoiceCommand(
    VoiceIntent command,
    String transcript,
  ) async {
    final voice = context.read<VoiceProvider>();
    final sharing = context.read<JourneyProvider>();
    final language = context.read<AppProvider>().locale.toLanguageTag();
    try {
      switch (command.intent) {
        case IntentType.navigate:
        case IntentType.routeQuery:
        case IntentType.changeRoute:
          if (command.destination?.trim().isNotEmpty != true) {
            await voice.speak(
              'Please say a destination, for example: find my route from my location to the hospital.',
              language,
            );
            return;
          }
          if (!mounted) return;
          unawaited(() async {
            await Navigator.pushNamed<void>(
              context,
              '/destination',
              arguments: command,
            );
          }());
          return;
        case IntentType.getSharingStatus:
          final contacts =
              context.read<AuthProvider>().card?.contacts ??
              const <AccountContact>[];
          final names = contacts
              .where(
                (person) =>
                    sharing.value?.contactIds.contains(person.id) == true,
              )
              .map((person) => person.name)
              .join(', ');
          await voice.speak(
            sharing.isActive
                ? 'Journey sharing is active${names.isEmpty ? '' : ' with $names'}.'
                : 'There is no active journey share.',
            language,
          );
          return;
        case IntentType.readJourneyData:
          await _speakPageData();
          return;
        case IntentType.medicalId:
          await voice.speak('Opening your Medical ID.', language);
          if (mounted) await Navigator.pushNamed(context, '/profile');
          return;
        case IntentType.callContact:
          if (command.contact == null || command.contact!.trim().isEmpty) {
            await _callContact();
            await voice.speak(
              'Choose a saved contact in the phone list. Confirm the call in your phone app.',
              language,
            );
            return;
          }
          final contact = await _resolveContact(command.contact);
          if (contact == null) {
            await voice.speak(
              'I could not match that name to one saved trusted contact.',
              language,
            );
            return;
          }
          final dialerOpened = await _launchContact(contact);
          await voice.speak(
            dialerOpened
                ? 'The phone app opened for ${contact.name}. Confirm the call on your device.'
                : 'I could not open the phone app for ${contact.name}.',
            language,
          );
          return;
        case IntentType.shareJourney:
          final auth = context.read<AuthProvider>();
          if (auth.card == null) await auth.loadCard();
          if (!mounted) return;
          final requested = command.contact?.trim().toLowerCase() ?? '';
          final contacts = auth.card?.contacts ?? const <AccountContact>[];
          final matches = contacts
              .where(
                (person) =>
                    person.name.toLowerCase() == requested ||
                    person.relationship.toLowerCase() == requested,
              )
              .toList();
          if (matches.length != 1) {
            await voice.speak(
              matches.isEmpty
                  ? 'I could not match that name to a saved trusted contact.'
                  : 'More than one saved contact matches. Please choose the contact in the sharing controls.',
              language,
            );
            return;
          }
          final person = matches.single;
          if (!sharing.isActive || sharing.value == null) {
            final fix = _deviceFix ?? await _locationService.current();
            if (!mounted || fix == null) {
              await voice.speak(
                'I cannot share a current location until the device provides a GPS fix.',
                language,
              );
              return;
            }
            _onDevicePosition(fix);
            final accepted = await requestVoiceConfirmation(
              context,
              'Share a one-time GPS location with ${person.name}? No live route will be shared.',
            );
            if (!accepted || !mounted) return;
            final opened = await shareJourneyLink(
              context,
              status:
                  'My current GPS location is ${fix.latitude.toStringAsFixed(5)}, ${fix.longitude.toStringAsFixed(5)} (accuracy about ${fix.accuracy.round()} metres).',
            );
            await voice.speak(
              opened
                  ? 'The system share sheet opened. Choose ${person.name} and confirm to share this one-time location. Delivery is not confirmed.'
                  : 'I could not open the system share sheet.',
              language,
            );
            return;
          }
          final accepted = await requestVoiceConfirmation(
            context,
            'Share your live location and route with ${person.name} until arrival?',
          );
          if (!accepted || !mounted) return;
          await sharing.updateContacts(
            {...sharing.value!.contactIds, person.id}.toList(),
          );
          if (!mounted) return;
          final shareSheetOpened = await shareJourneyLink(context);
          await voice.speak(
            shareSheetOpened
                ? 'The journey service has added ${person.name}. The system share sheet opened with a route image and journey details; choose WhatsApp and confirm there. Delivery is not yet confirmed.'
                : 'The journey service has added ${person.name}, but the system share sheet could not be opened.',
            language,
          );
          return;
        case IntentType.sendCheckIn:
          final outcome = await recordAndShareSafetyCheckIn(context);
          await voice.speak(
            !outcome.recorded
                ? 'I could not record your safety check-in.'
                : outcome.whatsappOpened
                ? 'Your safety check-in was recorded. WhatsApp opened a message to ${outcome.contactName}; tap Send to notify them.'
                : outcome.shareSheetOpened
                ? 'Your safety check-in was recorded. Choose WhatsApp and a trusted contact in the share sheet, then tap Send.'
                : 'Your safety check-in was recorded, but no message was sent. Add or select an emergency contact and try again.',
            language,
          );
          return;
        case IntentType.reportDelay:
          if (!sharing.isActive) {
            await voice.speak(
              'There is no active journey share to report a delay on.',
              language,
            );
            return;
          }
          await sharing.alert('late');
          if (!mounted) return;
          final shared = await shareJourneyLink(
            context,
            status: command.contact == null
                ? 'I am running late.'
                : 'I am running late, ${command.contact}.',
          );
          await voice.speak(
            shared
                ? 'The journey service recorded the delay. The share sheet opened with the route image and delay details; choose WhatsApp and confirm to send. Delivery is not yet confirmed.'
                : 'The journey service recorded the delay, but the share sheet could not be opened.',
            language,
          );
          return;
        case IntentType.requestAssistance:
          final opened = await _requestHelp();
          await voice.speak(
            opened
                ? 'The help message is ready in the system share sheet. Choose a contact or app and confirm to send. Delivery is not confirmed.'
                : 'I could not prepare the help message. Check GPS permission and try again.',
            language,
          );
          return;
        case IntentType.stopJourneySharing:
          if (!sharing.isActive) {
            await voice.speak(
              'There is no active journey sharing session.',
              language,
            );
            return;
          }
          await sharing.end();
          await voice.speak(
            'Journey sharing has ended and the service revoked the active session.',
            language,
          );
          return;
        default:
          await voice.speak(
            AppLocalizations.of(context)!.voiceClarifyCommand,
            language,
          );
      }
    } catch (_) {
      if (mounted) {
        await voice.speak(
          AppLocalizations.of(context)!.accountUnavailable,
          language,
        );
      }
    }
  }

  Future<void> _manageContacts(JourneyProvider sharing) async {
    if (!sharing.isActive) {
      await Navigator.pushNamed(context, '/profile');
      return;
    }
    final auth = context.read<AuthProvider>();
    if (auth.card == null) await auth.loadCard();
    if (!mounted) return;
    final contacts = auth.card?.contacts ?? const <AccountContact>[];
    final selected = sharing.value?.contactIds.toSet() ?? <int>{};
    final result = await showDialog<List<int>>(
      context: context,
      builder: (dialog) => StatefulBuilder(
        builder: (dialog, setDialogState) => AlertDialog(
          title: const Text('People sharing this journey'),
          content: contacts.isEmpty
              ? const Text('Add trusted contacts in your Medical ID first.')
              : SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (final contact in contacts)
                        CheckboxListTile(
                          value: selected.contains(contact.id),
                          title: Text(contact.name),
                          subtitle: Text(contact.relationship),
                          onChanged: (value) => setDialogState(() {
                            if (value == true) {
                              selected.add(contact.id);
                            } else {
                              selected.remove(contact.id);
                            }
                          }),
                        ),
                    ],
                  ),
                ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialog),
              child: Text(MaterialLocalizations.of(dialog).cancelButtonLabel),
            ),
            FilledButton(
              onPressed: selected.isEmpty
                  ? null
                  : () => Navigator.pop(dialog, selected.toList()),
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );
    if (!mounted || result == null) return;
    try {
      await sharing.updateContacts(result);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Journey contacts updated.')),
        );
      }
    } catch (_) {
      if (mounted) _journeyError(context);
    }
  }

  Future<AccountContact?> _resolveContact(String? requested) async {
    final auth = context.read<AuthProvider>();
    if (auth.card == null) await auth.loadCard();
    if (!mounted) return null;
    final contacts = auth.card?.contacts ?? const <AccountContact>[];
    final value = requested?.trim().toLowerCase() ?? '';
    if (value.isEmpty) return null;
    final matches = contacts
        .where(
          (person) =>
              person.name.toLowerCase() == value ||
              person.relationship.toLowerCase() == value,
        )
        .toList();
    return matches.length == 1 ? matches.single : null;
  }

  Future<bool> _launchContact(AccountContact contact) async {
    final opened = await launchUrl(Uri(scheme: 'tel', path: contact.phone));
    if (opened && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Opening the phone app for ${contact.name}.')),
      );
    }
    return opened;
  }

  Future<void> _callContact({AccountContact? selected}) async {
    final auth = context.read<AuthProvider>();
    if (auth.card == null) await auth.loadCard();
    if (!mounted) return;
    final contacts = auth.card?.contacts ?? const <AccountContact>[];
    if (contacts.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Add a trusted contact in your Medical ID first.'),
        ),
      );
      return;
    }
    final contact =
        selected ??
        await showModalBottomSheet<AccountContact>(
          context: context,
          showDragHandle: true,
          builder: (sheet) => SafeArea(
            child: ListView(
              shrinkWrap: true,
              children: [
                const ListTile(title: Text('Call a trusted contact')),
                for (final person in contacts)
                  ListTile(
                    leading: const Icon(Icons.call_outlined),
                    title: Text(person.name),
                    subtitle: Text('${person.relationship} · ${person.phone}'),
                    onTap: () => Navigator.pop(sheet, person),
                  ),
              ],
            ),
          ),
        );
    if (contact == null) return;
    try {
      final opened = await _launchContact(contact);
      if (!opened && mounted) _journeyError(context);
    } catch (_) {
      if (mounted) _journeyError(context);
    }
  }

  Future<bool> _requestHelp() async {
    try {
      final sharing = context.read<JourneyProvider>();
      if (sharing.isActive) {
        await sharing.alert('assistance');
        if (!mounted) return false;
        return shareJourneyLink(
          context,
          status: 'I need help with my journey.',
        );
      }
      final fix = _deviceFix ?? await _locationService.current();
      if (!mounted || fix == null) return false;
      final status =
          'I need help. My current GPS location is ${fix.latitude.toStringAsFixed(5)}, ${fix.longitude.toStringAsFixed(5)} (accuracy about ${fix.accuracy.round()} metres).';
      return shareJourneyLink(context, status: status);
    } catch (_) {
      if (mounted) _journeyError(context);
      return false;
    }
  }

  Future<bool> _checkIn() async {
    final outcome = await recordAndShareSafetyCheckIn(context);
    if (!mounted) return false;
    final message = !outcome.recorded
        ? 'Could not record the safety check-in.'
        : outcome.whatsappOpened
        ? 'Safety check-in recorded. WhatsApp opened for ${outcome.contactName}; tap Send to notify them.'
        : outcome.shareSheetOpened
        ? 'Safety check-in recorded. Choose WhatsApp and tap Send.'
        : 'Safety check-in recorded. Add or select an emergency contact to share it.';
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
    return outcome.recorded;
  }

  Future<void> _end(JourneyProvider sharing) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('End journey sharing?'),
        content: const Text('Your live location link will stop working.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog, false),
            child: Text(MaterialLocalizations.of(dialog).cancelButtonLabel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialog, true),
            child: const Text('End sharing'),
          ),
        ],
      ),
    );
    if (confirm != true) return;
    try {
      await sharing.end();
      await _loadHistory();
    } catch (_) {
      if (mounted) _journeyError(context);
    }
  }

  List<LatLng> _geometry(Journey? journey) =>
      journey?.routeGeometry
          .map((point) => LatLng(point.latitude, point.longitude))
          .toList() ??
      const [];

  Widget _liveMap(Journey? journey) {
    final line = _geometry(journey);
    final sharedLocation = journey?.currentLocation;
    final destination = journey == null
        ? null
        : LatLng(journey.destination.latitude, journey.destination.longitude);
    final current = _deviceFix != null
        ? LatLng(_deviceFix!.latitude, _deviceFix!.longitude)
        : sharedLocation == null
        ? null
        : LatLng(sharedLocation.latitude, sharedLocation.longitude);
    final center =
        current ??
        (line.isNotEmpty
            ? line.first
            : destination ?? const LatLng(20.5937, 78.9629));
    final accuracy = _deviceFix?.accuracy ?? sharedLocation?.accuracyM;
    return ClipRRect(
      borderRadius: BorderRadius.circular(18),
      child: SizedBox(
        height: 174,
        child: Stack(
          children: [
            FlutterMap(
              mapController: _mapController,
              options: MapOptions(
                initialCenter: center,
                initialZoom: 13.2,
                onMapReady: () {
                  _mapReady = true;
                  if (current != null) {
                    try {
                      _mapController.move(current, 15);
                    } catch (_) {}
                  }
                },
                initialCameraFit: line.length > 1
                    ? CameraFit.bounds(
                        bounds: LatLngBounds.fromPoints(line),
                        padding: const EdgeInsets.all(36),
                        maxZoom: 15,
                      )
                    : null,
              ),
              children: [
                const AwaazBasemap(),
                if (current != null && accuracy != null && accuracy > 0)
                  CircleLayer(
                    circles: [
                      CircleMarker(
                        point: current,
                        radius: accuracy,
                        useRadiusInMeter: true,
                        color: const Color(0x223b82f6),
                        borderColor: const Color(0x803b82f6),
                        borderStrokeWidth: 1,
                      ),
                    ],
                  ),
                if (line.length > 1)
                  PolylineLayer(
                    polylines: [
                      Polyline(
                        points: line,
                        color: Colors.white,
                        strokeWidth: 7,
                      ),
                      Polyline(points: line, color: gold, strokeWidth: 4.5),
                    ],
                  ),
                MarkerLayer(
                  markers: [
                    if (destination != null)
                      Marker(
                        point: destination,
                        width: 38,
                        height: 38,
                        child: const Icon(
                          Icons.location_on,
                          color: Color(0xffed5e51),
                          size: 34,
                        ),
                      ),
                    if (current != null)
                      Marker(
                        point: current,
                        width: 30,
                        height: 30,
                        child: Transform.rotate(
                          angle: (_deviceFix?.heading ?? 0) * math.pi / 180,
                          child: Container(
                            decoration: BoxDecoration(
                              color: const Color(0xff1684ef),
                              shape: BoxShape.circle,
                              border: Border.all(color: Colors.white, width: 3),
                              boxShadow: const [
                                BoxShadow(
                                  color: Color(0x55222222),
                                  blurRadius: 6,
                                ),
                              ],
                            ),
                            child: const Icon(
                              Icons.navigation,
                              size: 18,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ],
            ),
            Positioned(
              left: 8,
              top: 8,
              right: 8,
              child: Row(
                children: [
                  Expanded(
                    child: _MapPill(
                      icon: journey == null
                          ? Icons.my_location
                          : Icons.directions_car_filled_outlined,
                      title: journey == null
                          ? 'Live location'
                          : 'On your way to ${journey.destinationName.isEmpty ? 'destination' : journey.destinationName}',
                      subtitle: journey == null
                          ? current == null
                                ? (_locationError ?? 'Waiting for GPS')
                                : 'GPS accuracy about ${accuracy?.round() ?? '—'} m'
                          : journey.etaMinutes == null
                          ? 'Waiting for route progress'
                          : 'Arriving in about ${journey.etaMinutes} min',
                    ),
                  ),
                  if (journey != null) ...[
                    const SizedBox(width: 6),
                    _MapPill(
                      icon: Icons.location_on,
                      title: journey.destinationName.isEmpty
                          ? 'Destination'
                          : journey.destinationName,
                    ),
                    const SizedBox(width: 6),
                  ],
                  _MapControl(
                    icon: Icons.mic,
                    label: 'Speak a journey command',
                    onPressed: () => showVoiceCommandPanel(
                      context,
                      onCommand: _handleVoiceCommand,
                    ),
                  ),
                ],
              ),
            ),
            Positioned(
              right: 8,
              bottom: 8,
              child: Column(
                children: [
                  _MapControl(
                    icon: Icons.near_me_outlined,
                    label: 'Center on my location',
                    onPressed: current == null
                        ? _refreshDeviceLocation
                        : () => _mapController.move(current, 15),
                  ),
                  if (destination != null) ...[
                    const SizedBox(height: 6),
                    _MapControl(
                      icon: Icons.my_location,
                      label: 'Center on destination',
                      onPressed: () => _mapController.move(destination, 15),
                    ),
                  ],
                ],
              ),
            ),
            const Positioned(left: 4, bottom: 4, child: AwaazMapAttribution()),
          ],
        ),
      ),
    );
  }

  Widget _quickAction(IconData icon, String label, VoidCallback onTap) =>
      Expanded(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 3),
          child: Material(
            color: paper,
            borderRadius: BorderRadius.circular(16),
            child: InkWell(
              borderRadius: BorderRadius.circular(16),
              onTap: onTap,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 9),
                child: Column(
                  children: [
                    Icon(icon, size: 21),
                    const SizedBox(height: 4),
                    Text(
                      label,
                      textAlign: TextAlign.center,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 10, height: 1.12),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );

  String _time(DateTime value) {
    final local = value.toLocal();
    final hour = local.hour % 12 == 0 ? 12 : local.hour % 12;
    final minute = local.minute.toString().padLeft(2, '0');
    final meridiem = local.hour >= 12 ? 'PM' : 'AM';
    return '$hour:$minute $meridiem';
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context)!;
    final sharing = context.watch<JourneyProvider>();
    final journey = sharing.isActive ? sharing.value : null;
    final auth = context.watch<AuthProvider>();
    final contacts = auth.card?.contacts ?? const <AccountContact>[];
    final shared = contacts
        .where((contact) => journey?.contactIds.contains(contact.id) == true)
        .toList();
    final displayContacts = journey == null ? contacts : shared;
    return DesignPage(
      title: l.journeysTab,
      bottom: const MainTabs(selected: 2),
      children: [
        ...[
          Surface(
            padding: const EdgeInsets.all(9),
            child: Column(
              children: [
                Row(
                  children: [
                    const Icon(
                      Icons.wifi_tethering,
                      color: Color(0xff16834b),
                      size: 17,
                    ),
                    const SizedBox(width: 5),
                    Expanded(
                      child: Text(
                        journey == null
                            ? 'Live Location'
                            : 'Live Journey in Progress',
                        style: TextStyle(
                          fontWeight: FontWeight.w900,
                          fontSize: 12,
                        ),
                      ),
                    ),
                    InkWell(
                      borderRadius: BorderRadius.circular(18),
                      onTap: journey == null
                          ? _refreshDeviceLocation
                          : () => shareJourneyLink(context),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 9,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: journey == null
                              ? const Color(0xffeee6d9)
                              : const Color(0xffffedbd),
                          borderRadius: BorderRadius.circular(18),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.circle,
                              size: 7,
                              color: journey == null
                                  ? const Color(0xff918879)
                                  : const Color(0xff16834b),
                            ),
                            const SizedBox(width: 5),
                            Text(
                              journey == null
                                  ? 'Sharing off'
                                  : 'Sharing with ${shared.length} ${shared.length == 1 ? 'contact' : 'contacts'}',
                              style: const TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const Icon(Icons.expand_more, size: 15),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                _liveMap(journey),
                const SizedBox(height: 6),
                Row(
                  children: [
                    Expanded(
                      child: _Metric(
                        icon: journey == null
                            ? Icons.my_location
                            : Icons.access_time,
                        value: journey == null
                            ? _locationLoading
                                  ? '…'
                                  : _deviceFix == null
                                  ? '—'
                                  : 'LIVE'
                            : journey.etaMinutes == null
                            ? '—'
                            : '${journey.etaMinutes} min',
                        label: journey == null
                            ? 'GPS Location'
                            : 'Estimated Arrival',
                      ),
                    ),
                    Expanded(
                      child: _Metric(
                        icon: Icons.alt_route,
                        value: journey == null
                            ? _deviceFix == null
                                  ? 'No route'
                                  : 'Sharing off'
                            : journey.remainingM == null
                            ? '—'
                            : _distance(journey.remainingM!),
                        label: journey == null ? 'Route' : 'Distance Left',
                      ),
                    ),
                    if (journey != null)
                      FilledButton.icon(
                        style: FilledButton.styleFrom(
                          backgroundColor: gold,
                          foregroundColor: ink,
                          minimumSize: const Size(0, 42),
                          padding: const EdgeInsets.symmetric(horizontal: 9),
                        ),
                        onPressed: () => _end(sharing),
                        icon: const Icon(Icons.stop_circle_outlined, size: 16),
                        label: const Text(
                          'End Sharing',
                          style: TextStyle(fontSize: 11),
                        ),
                      )
                    else
                      FilledButton.icon(
                        style: FilledButton.styleFrom(
                          backgroundColor: gold,
                          foregroundColor: ink,
                          minimumSize: const Size(0, 42),
                          padding: const EdgeInsets.symmetric(horizontal: 9),
                        ),
                        onPressed: () =>
                            Navigator.pushNamed(context, '/destination'),
                        icon: const Icon(Icons.map_outlined, size: 16),
                        label: const Text(
                          'Plan Route',
                          style: TextStyle(fontSize: 11),
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
          Surface(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
            child: Column(
              children: [
                Row(
                  children: [
                    const Expanded(
                      child: Text(
                        'Shared With',
                        style: TextStyle(
                          fontWeight: FontWeight.w900,
                          fontSize: 13,
                        ),
                      ),
                    ),
                    TextButton.icon(
                      onPressed: () => _manageContacts(sharing),
                      icon: const Icon(Icons.edit_outlined, size: 14),
                      label: const Text(
                        'Manage',
                        style: TextStyle(fontSize: 11),
                      ),
                      style: TextButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        padding: EdgeInsets.zero,
                      ),
                    ),
                  ],
                ),
                if (displayContacts.isEmpty)
                  const Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      'No trusted contacts saved.',
                      style: TextStyle(fontSize: 11),
                    ),
                  )
                else
                  Row(
                    children: [
                      for (final contact in displayContacts.take(2))
                        Expanded(
                          child: InkWell(
                            onTap: _callContact,
                            child: Row(
                              children: [
                                CircleAvatar(
                                  radius: 15,
                                  backgroundColor: const Color(0xffffe2ae),
                                  child: Text(
                                    contact.name.isEmpty
                                        ? '?'
                                        : contact.name.characters.first
                                              .toUpperCase(),
                                    style: const TextStyle(
                                      color: ink,
                                      fontSize: 12,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 7),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        contact.name,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          fontSize: 11,
                                          fontWeight: FontWeight.w800,
                                        ),
                                      ),
                                      Text(
                                        journey == null
                                            ? 'Not sharing'
                                            : 'Viewing live',
                                        style: TextStyle(
                                          color: journey == null
                                              ? Color(0xff918879)
                                              : Color(0xff16834b),
                                          fontSize: 10,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                    ],
                  ),
              ],
            ),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Padding(
                padding: EdgeInsets.only(left: 2, bottom: 6),
                child: Text(
                  'Quick Actions',
                  style: TextStyle(fontWeight: FontWeight.w900, fontSize: 15),
                ),
              ),
              Surface(
                padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 4),
                child: Row(
                  children: [
                    _quickAction(
                      Icons.chat_bubble_outline,
                      'Send Check-in',
                      _checkIn,
                    ),
                    _quickAction(
                      Icons.call_outlined,
                      'Call a Contact',
                      _callContact,
                    ),
                    _quickAction(
                      Icons.medical_information_outlined,
                      'View Medical ID',
                      () => Navigator.pushNamed(context, '/profile'),
                    ),
                    _quickAction(
                      Icons.warning_amber_rounded,
                      'Request Help',
                      _requestHelp,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ],
        Row(
          children: [
            const Expanded(
              child: Text(
                'Recent Shares',
                style: TextStyle(fontWeight: FontWeight.w900, fontSize: 14),
              ),
            ),
            TextButton(
              onPressed: _history.isEmpty ? null : _showAllHistory,
              child: const Text('See All'),
            ),
          ],
        ),
        Surface(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
          child: _historyLoading
              ? const LinearProgressIndicator()
              : _history.isEmpty
              ? const ListTile(
                  dense: true,
                  leading: Icon(Icons.history),
                  title: Text('No previous shares yet.'),
                )
              : Column(
                  children: [
                    for (final item in _history.take(2))
                      ListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        leading: const Icon(
                          Icons.map_outlined,
                          color: Color(0xffd89d13),
                        ),
                        title: Text(
                          item.destinationName,
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        subtitle: Text(
                          _time(item.startedAt),
                          style: const TextStyle(fontSize: 10),
                        ),
                        trailing: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xffdff3df),
                            borderRadius: BorderRadius.circular(18),
                          ),
                          child: Text(
                            item.status == 'active' ? 'Active' : 'Completed',
                            style: const TextStyle(
                              color: Color(0xff267340),
                              fontSize: 9,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
        ),
      ],
    );
  }

  String _distance(double meters) => meters >= 1000
      ? '${(meters / 1000).toStringAsFixed(1)} km'
      : '${meters.round()} m';

  Future<void> _showAllHistory() => showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (sheet) => SafeArea(
      child: ListView(
        shrinkWrap: true,
        children: [
          const ListTile(title: Text('Recent Shares')),
          for (final item in _history)
            ListTile(
              leading: const Icon(Icons.history),
              title: Text(item.destinationName),
              subtitle: Text(
                '${_time(item.startedAt)} · ${item.status == 'active' ? 'Active' : 'Completed'}',
              ),
            ),
        ],
      ),
    ),
  );
}

class _Metric extends StatelessWidget {
  const _Metric({required this.icon, required this.value, required this.label});
  final IconData icon;
  final String value, label;
  @override
  Widget build(BuildContext context) => Row(
    children: [
      Icon(icon, size: 16),
      const SizedBox(width: 5),
      Flexible(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              value,
              style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w900),
            ),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 8),
            ),
          ],
        ),
      ),
    ],
  );
}

class _MapPill extends StatelessWidget {
  const _MapPill({required this.icon, required this.title, this.subtitle});
  final IconData icon;
  final String title;
  final String? subtitle;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
    decoration: BoxDecoration(
      color: paper.withValues(alpha: .95),
      borderRadius: BorderRadius.circular(12),
      boxShadow: cardShadow,
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(
          icon,
          size: 15,
          color: icon == Icons.location_on
              ? const Color(0xffed5e51)
              : const Color(0xffd89d13),
        ),
        const SizedBox(width: 5),
        Flexible(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 9,
                  fontWeight: FontWeight.w900,
                ),
              ),
              if (subtitle != null)
                Text(
                  subtitle!,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 8),
                ),
            ],
          ),
        ),
      ],
    ),
  );
}

class _MapControl extends StatelessWidget {
  const _MapControl({
    required this.icon,
    required this.label,
    required this.onPressed,
  });
  final IconData icon;
  final String label;
  final VoidCallback? onPressed;
  @override
  Widget build(BuildContext context) => Material(
    color: paper,
    shape: const CircleBorder(),
    elevation: 3,
    child: IconButton(
      tooltip: label,
      onPressed: onPressed,
      icon: Icon(icon, size: 17),
      visualDensity: VisualDensity.compact,
    ),
  );
}
