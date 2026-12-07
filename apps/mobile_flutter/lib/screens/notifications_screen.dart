import 'package:flutter/material.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import '../core/api.dart';
import '../core/auth.dart';
import '../core/format.dart';
import '../core/models.dart';
import '../core/notifications.dart';
import '../core/sync.dart';
import '../core/theme.dart';
import '../ui/screen.dart';
import '../ui/tap.dart';
import '../ui/grouped_list.dart';
import '../ui/ph.dart';
import '../l10n/tr.dart';

class _Item {
  final String id;
  final DateTime at;
  final Json? announcement;
  final PersonalNotification? personal;
  _Item.announcement(this.id, this.at, this.announcement) : personal = null;
  _Item.personal(this.id, this.at, this.personal) : announcement = null;
}

/// Is the announcement live right now (sent and inside its active window)?
bool _isLive(Json a, DateTime now) {
  if (a['sentAt'] == null) return false;
  final start = a['startAt'] as String?, end = a['endAt'] as String?;
  if (start != null && DateTime.parse(start).isAfter(now)) return false;
  if (end != null && DateTime.parse(end).isBefore(now)) return false;
  return true;
}

IconData _typeIcon(String type) => switch (type) {
      'session' => Ph.calendarBlank,
      'order' => Ph.forkKnife,
      _ => Ph.bell,
    };

/// The server writes its own notices in English; the ones with fixed wording are put into the guest's language here.
/// Anything else (staff wording) is shown as it came.
String _serverWords(String text) {
  for (final p in const [
    (end: ' is delayed', phrase: '{name} is delayed'),
    (end: ' has been cancelled', phrase: '{name} has been cancelled'),
    (end: ' has gifted you a ticket.', phrase: '{name} has gifted you a ticket.'),
  ]) {
    if (text.endsWith(p.end)) return tr(p.phrase, args: {'name': text.substring(0, text.length - p.end.length)});
  }
  return tr(text);
}

/// A single feed merging park-wide announcements (public, from the offline bundle) with this guest's own
/// delay / order / reminder history (personal, sign-in required), sorted together by when each happened.
class NotificationsScreen extends StatefulWidget {
  const NotificationsScreen({super.key});
  @override
  State<NotificationsScreen> createState() => _NotificationsScreenState();
}

class _NotificationsScreenState extends State<NotificationsScreen> {
  List<Json>? _announcements;
  List<PersonalNotification> _personal = [];
  final _tts = FlutterTts();
  String? _speakingId;
  String? _loadedFor;

  @override
  void initState() {
    super.initState();
    _tts.setCompletionHandler(() => mounted ? setState(() => _speakingId = null) : null);
    _tts.setCancelHandler(() => mounted ? setState(() => _speakingId = null) : null);
    _tts.setSpeechRate(0.5).catchError((_) => 0); // read-aloud is best effort: some phones have no speech engine
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void dispose() {
    _tts.stop().catchError((_) => 0);
    super.dispose();
  }

  Future<void> _load() async {
    final date = context.read<SyncState>().date;
    final user = context.read<AuthState>().user;
    _loadedFor = user?.id;
    await Future.wait([
      api('/announcements?date=$date').then((a) {
        if (mounted) setState(() => _announcements = (a as List).cast<Json>());
      }).catchError((_) {}),
      if (user != null)
        api('/me/notifications').then((n) {
          if (mounted) setState(() => _personal = [for (final x in n as List) PersonalNotification.fromJson(x as Json)]);
        }).catchError((_) {}),
    ]);
    // Clear the bell badge once the guest has actually seen this screen.
    if (user != null && mounted) {
      await api('/me/notifications/read', method: 'POST').catchError((_) => null);
      if (mounted) context.read<UnreadNotifications>().refresh();
    }
  }

  Future<void> _toggleSpeak(String id, String text, String voice) async {
    try {
      if (_speakingId == id) {
        await _tts.stop();
        setState(() => _speakingId = null);
        return;
      }
      await _tts.stop();
      setState(() => _speakingId = id);
      await _tts.setLanguage(voice).catchError((_) => 0); // in the language of the words being read
      await _tts.speak(text);
    } catch (_) {
      if (mounted) setState(() => _speakingId = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final bundle = context.watch<SyncState>().bundle;
    final user = context.watch<AuthState>().user;
    if (user?.id != _loadedFor && _loadedFor != null) WidgetsBinding.instance.addPostFrameCallback((_) => _load());

    // Seeded from the offline bundle so there is always something to show offline.
    final announcements = _announcements ??
        [
          for (final a in bundle?.announcements ?? <Announcement>[]) {'id': a.id, 'title': a.title, 'body': a.body, 'createdAt': a.createdAt, 'sentAt': a.createdAt},
        ];
    final now = DateTime.now();
    final items = [
      for (final a in announcements) _Item.announcement('a:${a['id']}', DateTime.parse((a['sentAt'] ?? a['createdAt']) as String), a),
      for (final n in _personal) _Item.personal('n:${n.id}', DateTime.parse(n.createdAt), n),
    ]..sort((x, y) => y.at.compareTo(x.at));

    // one message: its symbol, what it is about and when, then what it says
    Widget entry({required IconData icon, required String title, required DateTime at, required String body, bool live = false, Widget? footer}) => Padding(
          padding: const EdgeInsets.fromLTRB(12, 13, 14, 13),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            ListSymbol(icon: icon, color: live ? c.accent : null),
            const SizedBox(width: 14),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Expanded(child: Text(title, style: listTitleStyle(context))),
                  const SizedBox(width: 8),
                  if (live) ...[
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                      decoration: BoxDecoration(color: c.accent, borderRadius: BorderRadius.circular(999)),
                      child: Text(tr('LIVE'), style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 10, letterSpacing: 0.6)),
                    ),
                    const SizedBox(width: 8),
                  ],
                  Text(fmtTimeUK(at), style: TextStyle(fontSize: 12, height: 20 / 12, fontWeight: FontWeight.w600, color: c.sub)),
                ]),
                if (body.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 3), child: Text(body, style: TextStyle(fontSize: 13.5, height: 19 / 13.5, color: c.sub))),
                ?footer,
              ]),
            ),
          ]),
        );

    Widget listen(String id, String text, String voice) {
      final speaking = _speakingId == id;
      return Padding(
        padding: const EdgeInsets.only(top: 10),
        child: Tap(
          onTap: () => _toggleSpeak(id, text, voice),
          label: speaking ? tr('Stop reading aloud') : tr('Listen to this announcement'),
          child: Container(
            padding: const EdgeInsets.fromLTRB(11, 7, 14, 7),
            decoration: BoxDecoration(color: speaking ? c.primary : c.tint, borderRadius: BorderRadius.circular(999)),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(speaking ? Ph.stopFill : Ph.speakerHigh, size: 16, color: speaking ? Colors.white : c.link),
              const SizedBox(width: 6),
              Text(speaking ? tr('Stop') : tr('Listen'), style: TextStyle(fontWeight: FontWeight.w800, fontSize: 12.5, color: speaking ? Colors.white : c.link)),
            ]),
          ),
        ),
      );
    }

    Widget row(_Item item) {
      final mine = item.personal;
      if (mine != null) {
        final content = entry(icon: _typeIcon(mine.type), title: _serverWords(mine.title), at: item.at, body: _serverWords(mine.body));
        return mine.deepLink == null ? content : Tap(onTap: () => context.push(mine.deepLink!), scaleTo: 0.985, child: content);
      }
      final a = item.announcement!;
      // an announcement the app has translated is shown in the guest's language, anything newer as staff wrote it
      final title = tr(a['title'] as String), body = tr(a['body'] as String? ?? '');
      return entry(icon: Ph.bell, title: title, at: item.at, body: body, live: _isLive(a, now), footer: listen(a['id'] as String, '$title. $body', voiceFor(body)));
    }

    final today = ukTodayStr();

    return KScreen(
      title: tr('Notifications'),
      subtitle: tr('Park announcements and your reminders'),
      page: 'notifications',
      onRefresh: _load,
      children: [
        if (items.isEmpty) Text(tr('No notifications yet. Park announcements and your show reminders will appear here.'), style: TextStyle(fontSize: 14, height: 20 / 14, color: c.sub)),
        // newest day first, each under its date
        for (final section in byDay(items, (i) => i.at))
          Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 6, 4, 10),
              child: Semantics(header: true, child: Text(sentHeading(section.day, today), style: TextStyle(fontFamily: Tokens.display, fontSize: 17, fontWeight: FontWeight.w800, letterSpacing: -0.3, color: c.text))),
            ),
            GroupedList(indent: symbolIndent, rows: [for (final item in section.items) row(item)]),
          ]),
      ],
    );
  }
}
