import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';
import '../core/api.dart';
import '../core/format.dart';
import '../core/location.dart';
import '../core/models.dart';
import '../core/my_day.dart';
import '../core/sync.dart';
import '../core/theme.dart';
import '../core/visit.dart';
import '../ui/controls.dart';
import '../ui/screen.dart';

/// The message sent to the rest of the group.
String groupInvite(GroupPlan g) =>
    'Join our plan for Kynren – The Storied Lands: open the Kynren app, go to My group and enter ${g.spaced}. Or scan the code on my screen.';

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
  String _error = '';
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
      _error = '';
    });
    try {
      await job();
    } on ApiError catch (e) {
      _error = e.status == 404 ? 'No group plan with that code. Check it with whoever shared it.' : (e.serverMessage ?? failed);
    } catch (_) {
      _error = '$failed Check your connection and try again.';
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _join(String raw) async {
    final code = groupCodeFrom(raw);
    if (code == null) {
      setState(() => _error = 'A group code has 6 letters and numbers, like AB3 K7M.');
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
      builder: (ctx) => AlertDialog(
        title: const Text('Leave the group?'),
        content: const Text('You keep the shows you planned on your phone. The others keep the group plan.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Stay')),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Leave')),
        ],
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
      title: 'My group',
      subtitle: g == null ? 'One plan for everyone you came with' : 'Plan ${g.spaced}',
      page: 'group',
      padded: false,
      colors: featureGradient['programme'],
      children: [
        if (_error.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
            child: Text(_error, style: const TextStyle(color: Tokens.danger, fontWeight: FontWeight.w700)),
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
              Text('Start a group plan', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: c.text)),
              const SizedBox(height: 4),
              Text('Your picks for today become the group’s plan. Share the code, and everyone sees the same shows and meeting spot, and can change them.', style: TextStyle(fontSize: 13.5, height: 19 / 13.5, color: c.sub)),
              const SizedBox(height: 12),
              KButton('Start a group plan', small: true, icon: CupertinoIcons.person_3_fill, loading: _busy, onPressed: _start),
            ]),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
          child: KCard(
            padding: const EdgeInsets.all(16),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Join a group', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: c.text)),
              const SizedBox(height: 10),
              KTextField(hint: 'Code, e.g. AB3 K7M', controller: _code, capitalization: TextCapitalization.characters),
              const SizedBox(height: 12),
              Wrap(spacing: 10, runSpacing: 10, children: [
                KButton('Join', small: true, loading: _busy, onPressed: () => _join(_code.text)),
                KButton('Scan their code', small: true, variant: ButtonVariant.soft, icon: CupertinoIcons.qrcode_viewfinder, onPressed: () => context.push('/scan')),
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
            Text('Group code', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: c.sub)),
            const SizedBox(height: 4),
            SelectableText(g.spaced, style: TextStyle(fontFamily: Tokens.display, fontSize: 34, letterSpacing: 4, fontWeight: FontWeight.w800, color: c.text)),
            const SizedBox(height: 12),
            Container(
              color: Colors.white,
              padding: const EdgeInsets.all(10),
              child: QrImageView(data: g.link, size: 168, backgroundColor: Colors.white),
            ),
            const SizedBox(height: 8),
            Text('The others scan this with the app’s scanner, or type the code.', textAlign: TextAlign.center, style: TextStyle(fontSize: 13, color: c.sub)),
            const SizedBox(height: 12),
            KButton('Share the code', small: true, icon: CupertinoIcons.share, onPressed: () => SharePlus.instance.share(ShareParams(text: groupInvite(g)))),
            if (day.groupStale) ...[
              const SizedBox(height: 10),
              Text('Offline: showing the plan as it last was.', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: c.sub)),
            ],
          ]),
        ),
      ),
      Padding(padding: const EdgeInsets.only(top: 22), child: SectionHeader('Our shows today', action: 'Change', onAction: () => context.push('/shows'))),
      Padding(
        padding: const EdgeInsets.fromLTRB(20, 10, 20, 0),
        child: KCard(
          padding: const EdgeInsets.all(14),
          child: picked.isEmpty
              ? Text('No shows picked yet. Anyone in the group can add them from Shows.', style: TextStyle(fontSize: 13.5, color: c.sub))
              : Column(children: [
                  for (final s in picked)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: Row(children: [
                        SizedBox(width: 54, child: Text(fmtTime(s.revisedStart ?? s.startTime), style: TextStyle(fontWeight: FontWeight.w800, color: c.text))),
                        Expanded(child: Text(s.attractionName, style: TextStyle(fontWeight: FontWeight.w700, color: c.text))),
                        if (s.status != 'SCHEDULED') Text(s.status, style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: statusColor[s.status])),
                      ]),
                    ),
                ]),
        ),
      ),
      const Padding(padding: EdgeInsets.only(top: 22), child: SectionHeader('Where we meet')),
      Padding(
        padding: const EdgeInsets.fromLTRB(20, 10, 20, 0),
        child: KCard(
          padding: const EdgeInsets.all(16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(
              meet == null ? 'No meeting spot yet. Stand where you want to meet and save it, and everyone sees it.' : 'Saved${meet.note != null ? ': ${meet.note}' : ''}. Everyone in the group sees it.',
              style: TextStyle(fontSize: 13.5, height: 19 / 13.5, color: c.sub),
            ),
            const SizedBox(height: 12),
            Wrap(spacing: 10, runSpacing: 10, children: [
              KButton(meet == null ? 'Meet here' : 'Move it to here', small: true, icon: CupertinoIcons.map_pin_ellipse, loading: _busy, onPressed: _setMeet),
              if (meet != null)
                KButton('Directions', small: true, variant: ButtonVariant.soft, icon: Icons.directions_walk_rounded, onPressed: () => launchUrl(Uri.parse('https://www.google.com/maps/search/?api=1&query=${meet.lat},${meet.lng}'), mode: LaunchMode.externalApplication)),
            ]),
          ]),
        ),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(20, 18, 20, 0),
        child: Center(child: TextButton(onPressed: _leave, child: Text('Leave the group', style: TextStyle(color: c.sub, fontWeight: FontWeight.w700)))),
      ),
    ];
  }
}
