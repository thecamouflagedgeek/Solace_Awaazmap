import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../config/api_config.dart';
import '../config/app_theme.dart';
import '../widgets/design.dart';
import '../l10n/app_localizations.dart';
import '../providers/app_provider.dart';
import '../providers/auth_provider.dart';
import '../providers/voice_provider.dart';
import '../services/api_service.dart';
import '../widgets/voice_button.dart';

typedef _Message = ({
  String role,
  String content,
  List<Map<String, dynamic>> sources,
});

class AssistantScreen extends StatefulWidget {
  const AssistantScreen({super.key, this.api});
  final ApiService? api;

  @override
  State<AssistantScreen> createState() => _AssistantScreenState();
}

class _AssistantScreenState extends State<AssistantScreen> {
  final _composer = TextEditingController();
  final _scroll = ScrollController();
  final _messages = <_Message>[];
  List<Map<String, dynamic>> _resources = [];
  ApiService? _ownedApi;
  bool _pending = false;
  String? _speechError;
  String? _error;

  @override
  void dispose() {
    _ownedApi?.close();
    _composer.dispose();
    _scroll.dispose();
    super.dispose();
  }

  List<Map<String, dynamic>> _links(Object? value) =>
      value is List ? value.whereType<Map<String, dynamic>>().toList() : [];

  void _toBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _scroll.hasClients) {
        _scroll.jumpTo(_scroll.position.maxScrollExtent);
      }
    });
  }

  Future<void> _send() async {
    if (_pending) return;
    final question = _composer.text.trim();
    if (question.isEmpty || question.length > 1000) return;
    final l = AppLocalizations.of(context)!;
    final auth = context.read<AuthProvider>();
    final app = context.read<AppProvider>();
    final account = auth.token;
    if (account == null || !auth.voiceConsent) return;
    setState(() {
      _pending = true;
      _error = null;
      _speechError = null;
    });
    String? spokenReply;
    try {
      if (!mounted || auth.token != account) return;
      _composer.clear();
      setState(
        () => _messages.add((role: 'user', content: question, sources: [])),
      );
      _toBottom();
      final api =
          widget.api ??
          (_ownedApi ??= ApiService(
            accessToken: () async => auth.token,
            receiveTimeout: const Duration(seconds: 45),
          ));
      if (widget.api == null &&
          kReleaseMode &&
          Uri.parse(ApiConfig.baseUrl).scheme != 'https') {
        throw const ApiException(null);
      }
      final response = api.request<Map<String, dynamic>>(
        'POST',
        '/assistant/chat',
        data: {
          'messages': [
            for (final turn in _messages.skip(
              _messages.length > 9 ? _messages.length - 9 : 0,
            ))
              {
                'role': turn.role,
                'content': turn.content.length > 4000
                    ? turn.content.substring(0, 4000)
                    : turn.content,
              },
          ],
          'language': app.locale.toLanguageTag(),
          'consent': true,
        },
      );
      unawaited(context.read<VoiceProvider>().signalSent());
      final reply = await response;
      if (!mounted || auth.token != account || !auth.voiceConsent) return;
      final answer = (reply['answer'] as String)
          .replaceAllMapped(
            RegExp(r'^([ 	]*)\*+[ 	]+', multiLine: true),
            (match) => '${match[1]}• ',
          )
          .replaceAll('*', '')
          .trim();
      if (answer.isEmpty) throw const FormatException('Empty answer');
      final text = reply['web_researched'] == false
          ? '$answer\n\n${l.chatUnverified}'
          : answer;
      setState(() {
        _messages.add((
          role: 'assistant',
          content: text,
          sources: _links(reply['sources']),
        ));
        _resources = _links(reply['official_resources']);
      });
      _toBottom();
      spokenReply = text;
    } catch (error) {
      if (!mounted || auth.token != account) return;
      if (_messages.isNotEmpty && _messages.last.role == 'user') {
        _messages.removeLast();
      }
      _composer.text = question;
      setState(
        () => _error = error is ApiException && error.statusCode == 429
            ? l.accountRateLimit
            : l.chatUnavailable,
      );
    } finally {
      if (mounted) setState(() => _pending = false);
    }
    final response = spokenReply;
    if (response != null &&
        mounted &&
        auth.token == account &&
        auth.voiceConsent &&
        ModalRoute.of(context)?.isCurrent == true) {
      unawaited(_readReply(response));
    }
  }

  Future<void> _readReply(String text) async {
    final voice = context.read<VoiceProvider>();
    final language = context.read<AppProvider>().locale.toLanguageTag();
    final owner = context.read<AuthProvider>().token;
    final auth = context.read<AuthProvider>();
    final message = AppLocalizations.of(context)!.chatAudioUnavailable;
    final played = await voice.speak(text, language);
    if (mounted && owner == auth.token) {
      setState(() => _speechError = played ? null : message);
    }
  }

  void _transcript(String text) {
    if (_pending) return;
    final value = text.length > 1000 ? text.substring(0, 1000) : text;
    _composer.value = TextEditingValue(
      text: value,
      selection: TextSelection.collapsed(offset: value.length),
    );
    context.read<VoiceProvider>().enterText('');
    unawaited(_send());
  }

  Future<void> _enableAndRecord() async {
    final auth = context.read<AuthProvider>();
    final account = auth.token;
    await Navigator.pushNamed(context, '/settings');
    if (!mounted || account != auth.token || !auth.voiceConsent || _pending) {
      return;
    }
    final language = context.read<AppProvider>().locale.toLanguageTag();
    await context.read<VoiceProvider>().toggle(language);
  }

  Widget _source(Map<String, dynamic> source) {
    final uri = Uri.tryParse(source['url'] as String? ?? '');
    if (uri == null ||
        uri.scheme != 'https' ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty) {
      return const SizedBox.shrink();
    }
    return TextButton(
      onPressed: () => launchUrl(uri, mode: LaunchMode.externalApplication),
      child: Text(source['title'] as String? ?? uri.host),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context)!;
    final voice = context.watch<VoiceProvider>();
    final consent = context.select((AuthProvider auth) => auth.voiceConsent);
    final recording =
        voice.state == VoiceState.listening ||
        voice.state == VoiceState.processing;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Awaaz AI'),
        actions: [
          const HomeButton(),
          if (_resources.isNotEmpty)
            IconButton(
              tooltip: l.chatResources,
              icon: const Icon(Icons.link),
              onPressed: () => showModalBottomSheet<void>(
                context: context,
                builder: (_) => SafeArea(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(l.chatResources),
                      for (final source in _resources) _source(source),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 700),
            child: Column(
              children: [
                Expanded(
                  child: ListView(
                    controller: _scroll,
                    padding: const EdgeInsets.all(16),
                    children: [
                      if (_messages.isEmpty)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 18),
                          child: Text(
                            l.chatWelcome,
                            textAlign: TextAlign.center,
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                        ),
                      for (final turn in _messages)
                        Align(
                          alignment: turn.role == 'user'
                              ? AlignmentDirectional.centerEnd
                              : AlignmentDirectional.centerStart,
                          child: Container(
                            margin: const EdgeInsets.only(bottom: 12),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 13,
                              vertical: 9,
                            ),
                            decoration: BoxDecoration(
                              color: turn.role == 'user' ? honey : paper,
                              borderRadius: BorderRadius.circular(18),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                SelectableText(turn.content),
                                if (turn.role == 'assistant')
                                  Wrap(
                                    children: [
                                      IconButton(
                                        tooltip: l.chatListen,
                                        icon: const Icon(
                                          Icons.volume_up_outlined,
                                        ),
                                        onPressed:
                                            voice.state ==
                                                    VoiceState.listening ||
                                                voice.state ==
                                                    VoiceState.processing
                                            ? null
                                            : () => _readReply(turn.content),
                                      ),
                                      IconButton(
                                        tooltip: l.voiceStopPlayback,
                                        icon: const Icon(
                                          Icons.stop_circle_outlined,
                                        ),
                                        onPressed: voice.stopSpeaking,
                                      ),
                                    ],
                                  ),
                                if (turn.sources.isNotEmpty)
                                  Wrap(
                                    children: [
                                      for (final source in turn.sources)
                                        _source(source),
                                    ],
                                  ),
                              ],
                            ),
                          ),
                        ),
                      if (_speechError != null)
                        Semantics(liveRegion: true, child: Text(_speechError!)),
                      if (_pending)
                        Semantics(
                          liveRegion: true,
                          child: Text(l.voiceMessageSent),
                        ),
                      if (_error != null)
                        Semantics(liveRegion: true, child: Text(_error!)),
                    ],
                  ),
                ),
                VoiceButton(
                  compact: true,
                  enabled: !_pending,
                  onEnable: consent ? null : _enableAndRecord,
                  onTranscript: _transcript,
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
                  child: Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _composer,
                          enabled: consent && !_pending && !recording,
                          maxLength: 1000,
                          textInputAction: TextInputAction.send,
                          onSubmitted: (_) => _send(),
                          minLines: 1,
                          maxLines: 3,
                          decoration: InputDecoration(
                            hintText: l.chatMessage,
                            counterText: '',
                          ),
                        ),
                      ),
                      IconButton(
                        tooltip: l.chatSend,
                        onPressed: !consent || _pending || recording
                            ? null
                            : _send,
                        icon: const Icon(Icons.send),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
