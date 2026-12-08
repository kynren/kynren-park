import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';
import '../ui/popups.dart';
import '../core/api.dart';
import '../core/app_update.dart';
import '../core/auth.dart';
import '../core/profile.dart';
import '../core/tickets.dart';
import '../core/theme.dart';
import '../core/theme_mode.dart';
import '../ui/controls.dart';
import '../ui/details_card.dart';
import '../ui/screen.dart';
import '../ui/tap.dart';
import 'profile_screen.dart';
import '../ui/ph.dart';
import '../l10n/tr.dart';

const privacyPolicyUrl = 'https://kynren.com/privacy-policy/';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});
  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  final _notes = TextEditingController();
  String? _photo;
  bool _wheelchair = false, _audioDesc = false, _captioning = false, _bsl = false;
  bool _saved = false, _marketing = false, _exporting = false, _deleting = false;
  Timer? _savedTimer;
  String? _loadedFor;
  final _updater = AppUpdater();
  ({String version, String build})? _info;

  @override
  void initState() {
    super.initState();
    _updater.addListener(() => mounted ? setState(() {}) : null);
    PackageInfo.fromPlatform().then((i) {
      if (mounted) setState(() => _info = (version: i.version, build: i.buildNumber));
    }).catchError((_) {});
    SharedPreferences.getInstance().then((p) {
      final raw = p.getString(profileKey);
      if (raw == null || !mounted) return;
      final m = jsonDecode(raw) as Map<String, dynamic>;
      setState(() {
        _notes.text = m['notes'] as String? ?? '';
        _photo = m['photoUri'] as String?;
        _wheelchair = m['wheelchair'] == true;
        _audioDesc = m['audioDesc'] == true;
        _captioning = m['captioning'] == true;
        _bsl = m['bsl'] == true;
      });
    });
  }

  @override
  void dispose() {
    _savedTimer?.cancel();
    _notes.dispose();
    _updater.dispose();
    super.dispose();
  }

  Future<void> _openPlay() async {
    final messenger = ScaffoldMessenger.of(context);
    final ok = await launchUrl(Uri.parse(playListingUrl), mode: LaunchMode.externalApplication).catchError((_) => false);
    if (!ok) messenger.showSnackBar(SnackBar(content: Text(tr('Couldn’t open Google Play. Open it and search for Kynren.'))));
  }

  /// The "Check for updates" block: what we know, and the one button that fits it.
  Widget _updates() {
    final c = context.ui;
    final s = _updater.stage;
    final message = switch (s) {
      UpdateStage.idle => tr('See if a newer version of the app is available.'),
      UpdateStage.checking => tr('Checking for updates…'),
      UpdateStage.upToDate => tr('You’re up to date. This is the latest version.'),
      UpdateStage.available => tr('A new version is available.'),
      UpdateStage.availableInStore => tr('A new version is available on Google Play.'),
      UpdateStage.installing => tr('Updating… the app will restart when it’s done.'),
      UpdateStage.declined => tr('Update cancelled. You can try again any time.'),
      UpdateStage.unsupported => tr('Updates for this device come through the App Store, which updates your apps automatically.'),
      UpdateStage.failed => tr('Couldn’t check for updates. You can look on Google Play instead.'),
    };
    final action = switch (s) {
      UpdateStage.available => KButton(tr('Update now'), full: true, onPressed: _updater.install),
      UpdateStage.availableInStore || UpdateStage.failed => KButton(tr('Open Google Play'), full: true, variant: ButtonVariant.soft, onPressed: _openPlay),
      UpdateStage.unsupported || UpdateStage.upToDate || UpdateStage.installing => null,
      _ => KButton(tr('Check for updates'), full: true, loading: s == UpdateStage.checking, variant: ButtonVariant.soft, onPressed: _updater.busy ? null : _updater.check),
    };
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (_info != null) Text(tr('Version {version} (build {build})', args: {'version': _info!.version, 'build': _info!.build}), style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: c.text)),
      const SizedBox(height: 6),
      Semantics(liveRegion: true, child: Text(message, style: TextStyle(fontSize: 14, color: c.sub))),
      if (action != null) ...[const SizedBox(height: 12), action],
      if (s == UpdateStage.upToDate) ...[const SizedBox(height: 4), Tap(onTap: _updater.check, child: Padding(padding: const EdgeInsets.symmetric(vertical: 4), child: Text(tr('Check again'), style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: c.link))))],
    ]);
  }

  void _loadConsent(AuthUser? user) {
    if (user == null || _loadedFor == user.id) return;
    _loadedFor = user.id;
    api('/me').then((me) {
      if (mounted) setState(() => _marketing = (me as Map)['marketingConsent'] == true);
    }).catchError((_) {});
  }

  Future<void> _save() async {
    // merged over what is stored, so the details saved from the card above are kept
    await context.read<ProfileState>().update({
      'photoUri': _photo, 'wheelchair': _wheelchair, 'audioDesc': _audioDesc, 'captioning': _captioning, 'bsl': _bsl, 'notes': _notes.text,
    });
    setState(() => _saved = true);
    _savedTimer?.cancel();
    _savedTimer = Timer(const Duration(milliseconds: 1800), () => mounted ? setState(() => _saved = false) : null);
  }

  Future<void> _pickPhoto() async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      final f = await ImagePicker().pickImage(source: ImageSource.gallery, maxWidth: 800, imageQuality: 70);
      if (f != null) setState(() => _photo = f.path);
    } catch (_) {
      messenger.showSnackBar(SnackBar(content: Text(tr('Allow photo access to set a profile picture.'))));
    }
  }

  Future<void> _openPrivacy() async {
    final messenger = ScaffoldMessenger.of(context);
    final ok = await launchUrl(Uri.parse(privacyPolicyUrl), mode: LaunchMode.externalApplication).catchError((_) => false);
    if (!ok) messenger.showSnackBar(const SnackBar(content: Text(privacyPolicyUrl)));
  }

  Future<void> _toggleConsent(bool next) async {
    setState(() => _marketing = next);
    try {
      await api('/me/consent', method: 'PATCH', body: {'marketingConsent': next});
    } catch (_) {
      if (mounted) setState(() => _marketing = !next);
    }
  }

  Future<void> _export() async {
    setState(() => _exporting = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      final data = await api('/me/export');
      await SharePlus.instance.share(ShareParams(text: const JsonEncoder.withIndent('  ').convert(data), title: tr('My Kynren data')));
    } catch (_) {
      messenger.showSnackBar(SnackBar(content: Text(tr('Couldn’t export your data. Please try again.'))));
    }
    if (mounted) setState(() => _exporting = false);
  }

  Future<void> _delete() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => KDialog(
        icon: Ph.trash,
        danger: true,
        title: tr('Delete your account?'),
        message: tr('This removes your personal details from Kynren. Your booking history is kept for accounting records but is no longer linked to you. This can’t be undone.'),
        primary: (label: tr('Delete account'), onPressed: () => Navigator.pop(ctx, true)),
        others: [(label: tr('Cancel'), onPressed: () => Navigator.pop(ctx, false))],
      ),
    );
    if (ok != true || !mounted) return;
    final router = GoRouter.of(context);
    final auth = context.read<AuthState>();
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _deleting = true);
    try {
      await api('/me', method: 'DELETE');
      await auth.logout();
      router.go('/');
    } catch (_) {
      messenger.showSnackBar(SnackBar(content: Text(tr('Couldn’t delete your account. Please try again.'))));
    }
    if (mounted) setState(() => _deleting = false);
  }

  Widget _section(String title, List<Widget> children) {
    final c = context.ui;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Semantics(header: true, child: Text(title.toUpperCase(), style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, letterSpacing: 1.2, color: c.text))),
      const SizedBox(height: 10),
      KCard(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          for (var i = 0; i < children.length; i++) ...[if (i > 0) const SizedBox(height: 14), children[i]],
        ]),
      ),
    ]);
  }

  Widget _toggle(String label, bool value, ValueChanged<bool> onChanged) {
    final c = context.ui;
    return Row(children: [
      Expanded(child: Text(label, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w500, color: c.text))),
      Switch(value: value, onChanged: onChanged, activeTrackColor: c.primary, activeThumbColor: Colors.white),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final user = context.watch<AuthState>().user;
    final themePref = context.watch<ThemePref>();
    _loadConsent(user);
    final names = context.watch<ProfileState>().details(user, context.watch<TicketsState>().tickets);
    final initials = '${names['firstName']!.isNotEmpty ? names['firstName']![0] : ''}${names['lastName']!.isNotEmpty ? names['lastName']![0] : ''}'.toUpperCase();
    final photo = profilePhoto(_photo);

    return KScreen(
      title: tr('Account'),
      subtitle: tr('Your details, access needs and appearance'),
      page: 'settings',
      children: [
        Column(children: [
          Tap(
            onTap: _pickPhoto,
            label: tr('Change profile photo'),
            child: SizedBox(
              width: 104,
              height: 104,
              child: Stack(children: [
                Container(
                  width: 104,
                  height: 104,
                  decoration: BoxDecoration(color: c.primary, shape: BoxShape.circle, image: photo != null ? DecorationImage(image: photo, fit: BoxFit.cover) : null),
                  child: photo == null ? Center(child: initials.isNotEmpty ? Text(initials, style: const TextStyle(fontFamily: Tokens.display, color: Colors.white, fontSize: 30, fontWeight: FontWeight.w800)) : const Icon(Ph.user, color: Colors.white, size: 40)) : null,
                ),
                Positioned(
                  right: 2,
                  bottom: 2,
                  child: Container(width: 32, height: 32, decoration: BoxDecoration(color: c.accent, shape: BoxShape.circle, border: Border.all(color: c.screen, width: 2)), child: const Icon(Ph.pencilSimple, color: Colors.white, size: 15)),
                ),
              ]),
            ),
          ),
          const SizedBox(height: 10),
          Tap(onTap: _pickPhoto, child: Text(tr('Change photo'), style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14, color: c.link))),
        ]),
        const SizedBox(height: 10),
        const YourDetailsCard(labelOutside: true),
        const SizedBox(height: 10),
        _section(tr('Accessibility'), [
          _toggle(tr('Step-free access needs'), _wheelchair, (v) => setState(() => _wheelchair = v)),
          _toggle(tr('Audio description'), _audioDesc, (v) => setState(() => _audioDesc = v)),
          _toggle(tr('Captioning'), _captioning, (v) => setState(() => _captioning = v)),
          _toggle(tr('BSL interpretation'), _bsl, (v) => setState(() => _bsl = v)),
          KTextField(label: tr('Other needs (optional)'), hint: tr('Other needs'), controller: _notes, keyboardType: TextInputType.multiline),
        ]),
        const SizedBox(height: 10),
        _section(tr('Appearance'), [
          Row(children: [
            for (final m in [ThemeMode.light, ThemeMode.dark, ThemeMode.system]) ...[
              if (m != ThemeMode.light) const SizedBox(width: 8),
              Expanded(
                child: Tap(
                  onTap: () => themePref.set(m),
                  label: tr(m.name, ctx: 'theme'),
                  child: Container(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    decoration: BoxDecoration(color: themePref.mode == m ? c.primary : c.tint, borderRadius: BorderRadius.circular(999)),
                    child: Center(child: Text(tr(m.name[0].toUpperCase() + m.name.substring(1), ctx: 'theme'), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14, color: themePref.mode == m ? Colors.white : c.link))),
                  ),
                ),
              ),
            ],
          ]),
        ]),
        const SizedBox(height: 10),
        KButton(_saved ? tr('✓ Saved') : tr('Save changes'), full: true, onPressed: _save),
        if (user != null) ...[
          const SizedBox(height: 10),
          _section(tr('Privacy & data'), [
            Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              _toggle(tr('Marketing announcements'), _marketing, _toggleConsent),
              // beside the choice it belongs to, so it can be read before deciding
              Tap(onTap: _openPrivacy, label: tr('Privacy policy'), child: Padding(padding: const EdgeInsets.only(bottom: 4), child: Text(tr('Privacy policy'), style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: c.link, decoration: TextDecoration.underline, decorationColor: c.link)))),
            ]),
            Tap(onTap: _exporting ? null : _export, child: Padding(padding: const EdgeInsets.symmetric(vertical: 4), child: Text(_exporting ? tr('Preparing export…') : tr('Export my data'), style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: c.link)))),
            Tap(onTap: _deleting ? null : _delete, child: Padding(padding: const EdgeInsets.symmetric(vertical: 4), child: Text(_deleting ? tr('Deleting…') : tr('Delete my account'), style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: Tokens.danger)))),
          ]),
        ],
        const SizedBox(height: 10),
        _section(tr('About this app'), [_updates()]),
      ],
    );
  }
}
