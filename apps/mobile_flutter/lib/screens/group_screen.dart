import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';
import '../ui/popups.dart';
import '../core/api.dart';
import '../core/format.dart';
import '../core/location.dart';
import '../core/models.dart';
import '../core/my_day.dart';
import '../core/sync.dart';
import '../core/theme.dart';
import '../l10n/tr.dart';
import '../core/visit.dart';
import '../ui/controls.dart';
import '../ui/screen.dart';
import '../ui/ph.dart';
import '../core/app_link.dart';

/// The message sent to the rest of the group.
String groupInvite(GroupPlan g) =>
    tr('Join our plan for Kynren – The Storied Lands: open the Kynren app, go to My group and enter {code}. Or scan the code on my screen.', args: {'code': g.spaced});

/// A plan for the day shared with the rest of the group: everyone with the code sees and changes the same shows and the
/// same meeting spot. No names or accounts: just the code.
class GroupScreen extends StatefulWidget {
  /// A code to join straight away (from a scanned code).
  final String? join;
  const GroupScreen({super.key, this.join});
  @override
  State<GroupScreen> createState() => _GroupScreenState();
}

class _GroupScreenState extends State<GroupScreen> {
  final _code = TextEditingController();
  bool _busy = false;
  String Function()? _error; // worded when drawn, so it follows the language
  late final MyDayState _day = context.read<MyDayState>();

  @override
  void initState() {
    super.initState();
    _day.watchGroup(true);
    if (widget.join case final code?) WidgetsBinding.instance.addPostFrameCallback((_) => _join(code));
  }

  @override
  void dispose() {
    _day.watchGroup(false);
    _code.dispose();
    super.dispose();
  }

  Future<void> _run(Future<void> Function() job, String failed) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await job();
    } on ApiError catch (e) {
      _error = () => e.status == 404 ? tr('No group plan with that code. Check it with whoever shared it.') : tr(e.serverMessage ?? failed);
    } catch (_) {
      _error = () => '${tr(failed)} ${tr('Check your connection and try again.')}';
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _join(String raw) async {
    final code = groupCodeFrom(raw);
    if (code == null) {
      setState(() => _error = () => tr('A group code has 6 letters and numbers, like AB3 K7M.'));
      return;
    }
    await _run(() async {
      await _day.joinGroup(code);
      _day.watchGroup(true);
    }, 'Could not join the group.');
  }

  Future<void> _start() => _run(() async {
        await _day.startGroup();
        _day.watchGroup(true);
      }, 'Could not start a group plan.');

  Future<void> _setMeet() async {
    final here = context.read<LocationState>().gps;
    if (here == null) {
      await context.read<LocationState>().enable();
      return;
    }
    await _run(() => _day.setMeet(here.lat, here.lng), 'Could not save the meeting spot.');
  }

  Future<void> _leave() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => KDialog(
        icon: Ph.users,
        title: tr('Leave the group?'),
        message: tr('You keep the shows you planned on your phone. The others keep the group plan.'),
        primary: (label: tr('Leave', ctx: 'group'), onPressed: () => Navigator.pop(ctx, true)),
        others: [(label: tr('Stay'), onPressed: () => Navigator.pop(ctx, false))],
      ),
    );
    if (ok == true) await _day.leaveGroup();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final day = context.watch<MyDayState>();
    final g = day.group;
    final sessions = context.watch<SyncState>().bundle?.sessions ?? const <Session>[];

    return KScreen(
      title: tr('My group'),
      subtitle: g == null ? tr('One plan for everyone you came with') : tr('Plan {code}', args: {'code': g.spaced}),
      page: 'group',
      padded: false,
      colors: featureGradient['programme'],
      children: [
        if (_error != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
            child: Text(_error!(), style: const TextStyle(color: Tokens.danger, fontWeight: FontWeight.w700)),
          ),
        if (g == null) ..._outside(c) else ..._inside(c, g, day, sessions),
        const SizedBox(height: 16),
      ],
    );
  }

  List<Widget> _outside(UIColors c) => [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 0),
          child: KCard(
            padding: const EdgeInsets.all(16),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(tr('Start a group plan'), style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: c.text)),
              const SizedBox(height: 4),
              Text(tr('Your picks for today become the group’s plan. Share the code, and everyone sees the same shows and meeting spot, and can change them.'), style: TextStyle(fontSize: 13.5, height: 19 / 13.5, color: c.sub)),
              const SizedBox(height: 12),
              KButton(tr('Start a group plan'), small: true, icon: Ph.usersThree, loading: _busy, onPressed: _start),
            ]),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
          child: KCard(
            padding: const EdgeInsets.all(16),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(tr('Join a group'), style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: c.text)),
              const SizedBox(height: 10),
              KTextField(hint: tr('Code, e.g. AB3 K7M'), controller: _code, capitalization: TextCapitalization.characters),
              const SizedBox(height: 12),
              Wrap(spacing: 10, runSpacing: 10, children: [
                KButton(tr('Join'), small: true, loading: _busy, onPressed: () => _join(_code.text)),
                KButton(tr('Scan their code'), small: true, variant: ButtonVariant.soft, icon: Ph.scan, onPressed: () => context.push('/scan')),
              ]),
            ]),
          ),
        ),
      ];

  List<Widget> _inside(UIColors c, GroupPlan g, MyDayState day, List<Session> sessions) {
    final picked = sessions.where((s) => g.sessionIds.contains(s.id)).toList()..sort((a, b) => sessionStart(a).compareTo(sessionStart(b)));
    final meet = g.meet;
    return [
      Padding(
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 0),
        child: KCard(
          padding: const EdgeInsets.all(18),
          child: Column(children: [
            Text(tr('Group code'), style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: c.sub)),
            const SizedBox(height: 4),
            SelectableText(g.spaced, style: TextStyle(fontFamily: Tokens.display, fontSize: 34, letterSpacing: 4, fontWeight: FontWeight.w800, color: c.text)),
            const SizedBox(height: 12),
            Container(
              color: Colors.white,
              padding: const EdgeInsets.all(10),
              child: QrImageView(data: g.link, size: 168, backgroundColor: Colors.white),
            ),
            const SizedBox(height: 8),
            Text(tr('The others scan this with the app’s scanner, or type the code.'), textAlign: TextAlign.center, style: TextStyle(fontSize: 13, color: c.sub)),
            const SizedBox(height: 12),
            KButton(tr('Share the code'), small: true, icon: Ph.export, onPressed: () => SharePlus.instance.share(ShareParams(text: withAppLink(groupInvite(g), '/group?join=${g.code}')))),
            if (day.groupStale) ...[
              const SizedBox(height: 10),
              Text(tr('Offline: showing the plan as it last was.'), style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: c.sub)),
            ],
          ]),
        ),
      ),
      Padding(padding: const EdgeInsets.only(top: 22), child: SectionHeader(tr('Our shows today'), action: tr('Change'), onAction: () => context.push('/shows'))),
      Padding(
        padding: const EdgeInsets.fromLTRB(20, 10, 20, 0),
        child: KCard(
          padding: const EdgeInsets.all(14),
          child: picked.isEmpty
              ? Text(tr('No shows picked yet. Anyone in the group can add them from Shows.'), style: TextStyle(fontSize: 13.5, color: c.sub))
              : Column(children: [
                  for (final s in picked)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: Row(children: [
                        SizedBox(width: 54, child: Text(fmtTime(s.revisedStart ?? s.startTime), style: TextStyle(fontWeight: FontWeight.w800, color: c.text))),
                        Expanded(child: Text(s.attractionName, style: TextStyle(fontWeight: FontWeight.w700, color: c.text))),
                        if (s.status != 'SCHEDULED') Text(tr(s.status, ctx: 'status'), style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: statusColor[s.status])),
                      ]),
                    ),
                ]),
        ),
      ),
      Padding(padding: const EdgeInsets.only(top: 22), child: SectionHeader(tr('Where we meet'))),
      Padding(
        padding: const EdgeInsets.fromLTRB(20, 10, 20, 0),
        child: KCard(
          padding: const EdgeInsets.all(16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(
              meet == null
                  ? tr('No meeting spot yet. Stand where you want to meet and save it, and everyone sees it.')
                  : meet.note != null
                      ? tr('Saved: {note}. Everyone in the group sees it.', args: {'note': meet.note})
                      : tr('Saved. Everyone in the group sees it.'),
              style: TextStyle(fontSize: 13.5, height: 19 / 13.5, color: c.sub),
            ),
            const SizedBox(height: 12),
            Wrap(spacing: 10, runSpacing: 10, children: [
              KButton(meet == null ? tr('Meet here') : tr('Move it to here'), small: true, icon: Ph.mapPinPlus, loading: _busy, onPressed: _setMeet),
              if (meet != null)
                KButton(tr('Directions'), small: true, variant: ButtonVariant.soft, icon: Ph.personSimpleWalk, onPressed: () => launchUrl(Uri.parse('https://www.google.com/maps/search/?api=1&query=${meet.lat},${meet.lng}'), mode: LaunchMode.externalApplication)),
            ]),
          ]),
        ),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(20, 18, 20, 0),
        child: Center(child: TextButton(onPressed: _leave, child: Text(tr('Leave the group'), style: TextStyle(color: c.sub, fontWeight: FontWeight.w700)))),
      ),
    ];
  }
}
