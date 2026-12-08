import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:provider/provider.dart';
import '../core/api.dart';
import '../core/auth.dart';
import '../core/eat_logic.dart';
import '../core/favorites.dart';
import '../core/format.dart';
import '../core/i18n.dart';
import '../core/profile.dart';
import '../core/sync.dart';
import '../core/tickets.dart';
import '../core/theme.dart';
import '../ui/account_banner.dart';
import '../ui/controls.dart';
import '../ui/kimage.dart';
import '../ui/managed_image.dart';
import '../ui/screen.dart';
import '../ui/grouped_list.dart';
import '../ui/ph.dart';
import '../ui/tap.dart';
import '../l10n/tr.dart';

/// The photo a guest picked, as an image provider that works on phone and web.
ImageProvider? profilePhoto(String? uri) {
  if (uri == null || uri.isEmpty) return null;
  if (kIsWeb || uri.startsWith('http') || uri.startsWith('blob:') || uri.startsWith('data:')) return kImageProvider(uri);
  return FileImage(File(uri));
}

class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key});
  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  ({String version, String build})? _info;

  /// Who the tickets and the "I did it" count were last fetched for.
  String? _loadedFor;

  /// How many things the guest has marked as done; null until the park has said.
  int? _done;

  @override
  void initState() {
    super.initState();
    PackageInfo.fromPlatform().then((i) {
      if (mounted) setState(() => _info = (version: i.version, build: i.buildNumber));
    }).catchError((_) {});
  }

  void _load(AuthUser? user) {
    if (_loadedFor == user?.id) return;
    _loadedFor = user?.id;
    _done = null;
    if (user == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) => mounted ? context.read<TicketsState>().load(user) : null);
    api('/me/seen').then((s) {
      if (mounted && _loadedFor == user.id) setState(() => _done = (s as List).length);
    }).catchError((_) {});
  }

  Future<void> _pickPhoto() async {
    final messenger = ScaffoldMessenger.of(context);
    final profile = context.read<ProfileState>();
    try {
      final f = await ImagePicker().pickImage(source: ImageSource.gallery, maxWidth: 800, imageQuality: 70);
      if (f != null) await profile.update({'photoUri': f.path});
    } catch (_) {
      messenger.showSnackBar(SnackBar(content: Text(tr('Allow photo access to set a profile picture.'))));
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final user = context.watch<AuthState>().user;
    final profile = context.watch<ProfileState>();
    final tickets = context.watch<TicketsState>();
    final language = context.watch<I18nState>().locale;
    _load(user);

    Widget row(IconData icon, String title, String to, {String? sub}) => ListLine(onTap: () => context.push(to), leading: ListSymbol(icon: icon), title: title, sub: sub);
    final languageRow = row(Ph.globe, tr('Language'), '/language', sub: locales.where((l) => l.code == language).firstOrNull?.label);

    Widget heading(String title) => Padding(
          padding: const EdgeInsets.fromLTRB(2, 6, 2, 10),
          child: Semantics(header: true, child: Text(title, style: TextStyle(fontFamily: Tokens.display, fontSize: 16.5, fontWeight: FontWeight.w800, letterSpacing: -0.2, color: c.text))),
        );

    Widget group(String title, List<Widget> rows) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [heading(title), GroupedList(indent: symbolIndent, rows: rows)]);

    final version = _info == null
        ? null
        : Center(child: Padding(padding: const EdgeInsets.only(top: 4), child: Text(tr('v{version} · build {build}', args: {'version': _info!.version, 'build': _info!.build}), style: TextStyle(color: c.sub, fontSize: 11))));

    if (user == null) {
      return KScreen(
        title: tr('Profile'),
        page: 'profile',
        children: [
          const _Welcome(),
          GroupedList(indent: symbolIndent, rows: [
            row(Ph.ticket, tr('My tickets'), '/tickets'),
            row(Ph.heartFill, tr('My favourites'), '/favorites'),
            row(Ph.check, tr('I did it'), '/seen'),
            languageRow,
          ]),
          ?version,
        ],
      );
    }

    final names = profile.details(user, tickets.tickets);
    final name = '${names['firstName']} ${names['lastName']}'.trim();
    // tickets with a night still to come, soonest first
    final upcoming = tickets.tickets.where((t) => ticketHasDate(t) && !ticketIsOver(t)).toList()..sort((a, b) => a.date!.compareTo(b.date!));
    final held = tickets.tickets.where((t) => !ticketIsOver(t)).length;

    return KScreen(
      title: tr('Profile'),
      page: 'profile',
      children: [
        Container(
          decoration: accountBanner(context),
          child: Column(children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 22, 18, 18),
              child: Column(children: [
                Tap(
                  onTap: _pickPhoto,
                  label: tr('Change profile photo'),
                  child: Stack(children: [
                    GuestAvatar(
                      photo: profilePhoto(profile.saved['photoUri'] as String?),
                      name: name,
                      size: 88,
                      // the picture the park has set for guests with none of their own
                      fallback: hasSlotImage(context, 'profile.avatar') ? const SizedBox.expand(child: ManagedImage(slot: 'profile.avatar')) : null,
                    ),
                    Positioned(
                      right: 0,
                      bottom: 0,
                      child: Container(width: 30, height: 30, decoration: BoxDecoration(color: c.accent, shape: BoxShape.circle, border: Border.all(color: Colors.white, width: 2)), child: const Icon(Ph.pencilSimple, color: Colors.white, size: 14)),
                    ),
                  ]),
                ),
                const SizedBox(height: 12),
                Text(name.isNotEmpty ? name : tr('Hello'), textAlign: TextAlign.center, style: const TextStyle(fontFamily: Tokens.display, fontSize: 22, fontWeight: FontWeight.w800, letterSpacing: -0.3, color: Colors.white)),
                if ((user.email ?? '').isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 3),
                    child: Text(user.email!, maxLines: 1,overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, color: Colors.white.withValues(alpha: 0.78))),
                  ),
              ]),
            ),
            Divider(height: 1, thickness: 1, color: Colors.white.withValues(alpha: 0.14)),
            IntrinsicHeight(
              child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                _Count(value: held, label: tr('Tickets'), to: '/tickets'),
                VerticalDivider(width: 1, thickness: 1, color: Colors.white.withValues(alpha: 0.14)),
                _Count(value: context.watch<FavoritesState>().ids.length, label: tr('Favourites'), to: '/favorites'),
                VerticalDivider(width: 1, thickness: 1, color: Colors.white.withValues(alpha: 0.14)),
                _Count(value: _done, label: tr('I did it'), to: '/seen'),
              ]),
            ),
          ]),
        ),
        if (upcoming.isNotEmpty)
          _NextVisit(tickets: [for (final t in upcoming) if (t.date!.substring(0, 10) == upcoming.first.date!.substring(0, 10)) t])
        // said only when there is truly nothing to show: not while loading, nor for tickets the park gives no night for
        else if (!tickets.loading && held == 0)
          GroupedList(indent: symbolIndent, rows: [
            row(Ph.calendarPlus, tr('No visit booked in the app yet'), '/tickets', sub: tr('Add your booking to keep your tickets here.')),
          ]),
        group(tr('Your visit'), [
          row(Ph.calendarBlank, tr('My planned day'), '/plan', sub: tr('Shows, meals and walks in the best order')),
          if (onlineOrderingOpen) row(Ph.forkKnife, tr('My orders'), '/orders', sub: tr('Track food you\'ve ordered ahead')),
        ]),
        group(tr('You'), [
          row(Ph.slidersHorizontal, tr('Account settings'), '/settings', sub: tr('Personal info, accessibility, theme')),
          row(Ph.bell, tr('Notifications'), '/notifications'),
          languageRow,
        ]),
        KButton(tr('Log out'), full: true, variant: ButtonVariant.soft, onPressed: () async {
          final router = GoRouter.of(context);
          await context.read<AuthState>().logout();
          if (router.canPop()) router.pop();
        }),
        ?version,
      ],
    );
  }
}

/// One of the three numbers along the foot of the guest's panel, and the way into its list.
class _Count extends StatelessWidget {
  final int? value;
  final String label, to;
  const _Count({required this.value, required this.label, required this.to});

  @override
  Widget build(BuildContext context) => Expanded(
        child: Tap(
          onTap: () => context.push(to),
          label: label,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(6, 12, 6, 14),
            child: Column(children: [
              Text(value?.toString() ?? '–', style: const TextStyle(fontFamily: Tokens.display, fontSize: 22, fontWeight: FontWeight.w800, color: Colors.white)),
              const SizedBox(height: 2),
              Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: Colors.white.withValues(alpha: 0.75))),
            ]),
          ),
        ),
      );
}

/// The soonest day the guest holds tickets for: the date, how far off it is, and straight to those tickets.
class _NextVisit extends StatelessWidget {
  /// All for the same day.
  final List<TicketItem> tickets;
  const _NextVisit({required this.tickets});

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final date = tickets.first.date!.substring(0, 10);
    final day = DateTime.parse(date);
    final away = ticketDaysAway(date) ?? 0;
    final title = switch (away) {
      <= 0 => tr('Your visit is today'),
      1 => tr('Your visit is tomorrow'),
      _ => tr('Your visit is in {n} days', args: {'n': away}),
    };
    return KCard(
      onTap: () => context.push(tickets.length == 1 ? '/ticket/${Uri.encodeComponent(tickets.first.id)}' : '/tickets'),
      padding: const EdgeInsets.all(14),
      child: Row(children: [
        Container(
          width: 58,
          padding: const EdgeInsets.symmetric(vertical: 9),
          decoration: BoxDecoration(color: c.accent, borderRadius: BorderRadius.circular(16)),
          child: Column(children: [
            Text('${day.day}', style: const TextStyle(fontFamily: Tokens.display, fontSize: 22, height: 1.1, fontWeight: FontWeight.w800, color: Colors.white)),
            Text(DateFormat('MMM', dateLocale).format(day).toUpperCase(), maxLines: 1, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800, letterSpacing: 0.8, color: Colors.white)),
          ]),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title, style: TextStyle(fontFamily: Tokens.display, fontSize: 16, fontWeight: FontWeight.w800, color: c.text)),
            const SizedBox(height: 3),
            Text(
              '${longDay(date)} · ${trn(tickets.length, '{n} ticket', '{n} tickets')}',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 13, height: 1.35, color: c.sub),
            ),
          ]),
        ),
        Icon(Ph.caretRight, color: c.placeholder, size: 20),
      ]),
    );
  }
}

/// For a guest who is not signed in: what an account is for, and the two ways in.
class _Welcome extends StatelessWidget {
  const _Welcome();

  @override
  Widget build(BuildContext context) {
    final branding = context.watch<SyncState>().bundle?.branding;
    final logo = branding?.logoUrl;

    Widget benefit(IconData icon, String text) => Padding(
          padding: const EdgeInsets.only(top: 12),
          child: Row(children: [
            Container(width: 34, height: 34, decoration: BoxDecoration(color: Tokens.gold.withValues(alpha: 0.18), shape: BoxShape.circle), child: Icon(icon, color: Tokens.gold, size: 18)),
            const SizedBox(width: 12),
            Expanded(child: Text(text, style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600, color: Colors.white))),
          ]),
        );

    return Container(
      padding: const EdgeInsets.all(22),
      decoration: accountBanner(context),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (logo != null)
          // on white, as the park's logo is drawn for a light page
          Align(
            alignment: Alignment.centerLeft,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(10)),
              child: KImage(logo, height: 30, width: 130, fit: BoxFit.contain),
            ),
          )
        else
          Text((branding?.appName ?? 'Kynren').toUpperCase(), style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800, letterSpacing: 3, color: Tokens.gold)),
        const SizedBox(height: 12),
        Text(tr('Your adventure starts here'), style: const TextStyle(fontFamily: Tokens.display, fontSize: 24, fontWeight: FontWeight.w800, height: 1.18, letterSpacing: -0.3, color: Colors.white)),
        const SizedBox(height: 8),
        Text(tr('Create a free account to:'), style: TextStyle(fontSize: 14, color: Colors.white.withValues(alpha: 0.78))),
        benefit(Ph.ticket, tr('Hold your tickets in the app')),
        benefit(Ph.envelope, tr('Bring your bookings in by email')),
        if (onlineOrderingOpen) benefit(Ph.forkKnife, tr('Order ahead and track your order')),
        benefit(Ph.bell, tr('Get reminders before each show')),
        const SizedBox(height: 22),
        KButton(tr('Create an account'), full: true, onPressed: () => context.push('/auth')),
        const SizedBox(height: 10),
        KButton(tr('Log in'), full: true, variant: ButtonVariant.soft, onPressed: () => context.push('/auth')),
      ]),
    );
  }
}
