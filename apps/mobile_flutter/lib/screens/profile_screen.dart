import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:provider/provider.dart';
import '../core/auth.dart';
import '../core/eat_logic.dart';
import '../core/profile.dart';
import '../core/sync.dart';
import '../core/tickets.dart';
import '../core/theme.dart';
import '../ui/controls.dart';
import '../ui/kimage.dart';
import '../ui/managed_image.dart';
import '../ui/screen.dart';
import '../ui/grouped_list.dart';
import '../ui/ph.dart';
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
  @override
  void initState() {
    super.initState();
    PackageInfo.fromPlatform().then((i) {
      if (mounted) setState(() => _info = (version: i.version, build: i.buildNumber));
    }).catchError((_) {});
  }

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final user = context.watch<AuthState>().user;
    final bundle = context.watch<SyncState>().bundle;
    final profile = context.watch<ProfileState>();
    final first = profile.firstName(user, context.watch<TicketsState>().tickets);
    final photo = profilePhoto(profile.saved['photoUri'] as String?);

    Widget row(IconData icon, String title, String sub, String to) => ListLine(onTap: () => context.push(to), leading: ListSymbol(icon: icon), title: title, sub: sub);

    Widget check(String text) => Row(children: [
          Container(width: 20, height: 20, decoration: const BoxDecoration(color: Tokens.ok, shape: BoxShape.circle), child: const Icon(Ph.check, color: Colors.white, size: 13)),
          const SizedBox(width: 10),
          Expanded(child: Text(text, style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600, color: c.text))),
        ]);

    Widget tile(IconData icon, String title, VoidCallback? onTap, {String? sub}) => Expanded(
          child: Opacity(
            opacity: onTap == null ? 0.55 : 1,
            child: KCard(
              onTap: onTap,
              padding: const EdgeInsets.all(16),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 64),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Icon(icon, color: onTap == null ? c.sub : c.link, size: 24),
                  const SizedBox(height: 10),
                  Text(title, style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800, color: onTap == null ? c.sub : c.text)),
                  if (sub != null) Text(sub, style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, height: 15 / 11.5, color: c.sub)),
                ]),
              ),
            ),
          ),
        );

    return KScreen(
      title: tr('Profile'),
      subtitle: tr('Your account and saved places'),
      page: 'profile',
      children: [
        if (user != null)
          Column(children: [
            Container(
              width: 92,
              height: 92,
              clipBehavior: Clip.antiAlias,
              decoration: BoxDecoration(color: c.tint, shape: BoxShape.circle, border: Border.all(color: c.card, width: 4), image: photo != null ? DecorationImage(image: photo, fit: BoxFit.cover) : null),
              child: photo == null ? Stack(alignment: Alignment.center, children: [const ManagedImage(slot: 'profile.avatar'), Icon(Ph.user, color: c.link, size: 38)]) : null,
            ),
            const SizedBox(height: 10),
            Text(first.isNotEmpty ? tr('Hello, {name}', args: {'name': first}) : tr('Hello'), textAlign: TextAlign.center, style: TextStyle(fontFamily: Tokens.display, fontSize: 19.5, fontWeight: FontWeight.w800, color: c.text)),
            const SizedBox(height: 2),
            Text(bundle?.branding?.appName ?? 'Kynren – The Storied Lands', textAlign: TextAlign.center, style: TextStyle(fontSize: 14, color: c.sub)),
          ])
        else
          KCard(
            padding: const EdgeInsets.all(22),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              if (bundle?.branding?.logoUrl != null)
                Padding(padding: const EdgeInsets.only(bottom: 14), child: KImage(bundle!.branding!.logoUrl!, height: 34, width: 150, fit: BoxFit.contain, alignment: Alignment.centerLeft))
              else
                Padding(padding: const EdgeInsets.only(bottom: 14), child: Text((bundle?.branding?.appName ?? 'Kynren').toUpperCase(), style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, letterSpacing: 3, color: c.link))),
              Text(tr('Your adventure starts here'), style: TextStyle(fontFamily: Tokens.display, fontSize: 23, fontWeight: FontWeight.w800, height: 27 / 23, color: c.text)),
              Padding(padding: const EdgeInsets.only(top: 8, bottom: 10), child: Text(tr('Create a free account to:'), style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600, color: c.sub))),
              check(tr('Hold your tickets in the app')),
              const SizedBox(height: 10),
              check(tr('Bring your bookings in by email')),
              const SizedBox(height: 10),
              if (onlineOrderingOpen) ...[check(tr('Order ahead and track your order')), const SizedBox(height: 10)],
              check(tr('Get reminders before each show')),
              const SizedBox(height: 20),
              KButton(tr('Create an account'), full: true, onPressed: () => context.push('/auth')),
              const SizedBox(height: 10),
              KButton(tr('Log in'), full: true, variant: ButtonVariant.soft, onPressed: () => context.push('/auth')),
            ]),
          ),
        Row(children: [
          tile(Ph.ticket, tr('My tickets'), () => context.push('/tickets')),
          const SizedBox(width: 12),
          tile(Ph.calendarBlank, tr('My planned day'), user != null ? () => context.push('/plan') : null, sub: user == null ? tr('Sign in to plan your day') : null),
        ]),
        GroupedList(indent: symbolIndent, rows: [
          row(Ph.heartFill, tr('My favourites'), tr('Your saved shows and activities'), '/favorites'),
          row(Ph.check, tr('I did it'), tr('Everything you\'ve marked as seen'), '/seen'),
          if (onlineOrderingOpen) row(Ph.forkKnife, tr('My orders'), tr('Track food you\'ve ordered ahead'), '/orders'),
          if (user != null) row(Ph.slidersHorizontal, tr('Account settings'), tr('Personal info, accessibility, theme'), '/settings'),
        ]),
        if (user != null)
          KButton(tr('Log out'), full: true, variant: ButtonVariant.soft, onPressed: () async {
            final router = GoRouter.of(context);
            await context.read<AuthState>().logout();
            if (router.canPop()) router.pop();
          }),
        if (_info != null) Center(child: Padding(padding: const EdgeInsets.only(top: 4), child: Text(tr('v{version} · build {build}', args: {'version': _info!.version, 'build': _info!.build}), style: TextStyle(color: c.sub, fontSize: 11)))),
      ],
    );
  }
}
