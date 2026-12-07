import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import '../core/auth.dart';
import '../core/theme.dart';
import '../ui/controls.dart';
import '../ui/managed_image.dart';
import '../ui/screen.dart';
import '../ui/tap.dart';
import '../ui/ph.dart';
import '../l10n/tr.dart';

class AuthScreen extends StatefulWidget {
  const AuthScreen({super.key});
  @override
  State<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends State<AuthScreen> {
  bool _login = false;
  final _name = TextEditingController(), _email = TextEditingController(), _password = TextEditingController();
  bool _showPw = false, _loading = false;
  String _error = '';

  @override
  void dispose() {
    _name.dispose();
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    setState(() => _error = '');
    final email = _email.text.trim();
    if (email.isEmpty || _password.text.length < 8) {
      setState(() => _error = 'Enter an email and a password of at least 8 characters.'); // translated where shown
      return;
    }
    final auth = context.read<AuthState>();
    setState(() => _loading = true);
    try {
      if (_login) {
        await auth.login(email, _password.text);
      } else {
        await auth.register(email, _password.text, name: _name.text.trim().isEmpty ? null : _name.text.trim());
      }
      if (!mounted) return;
      if (!_login) {
        // New accounts are offered their bookings straight away.
        context.go('/find-bookings?email=${Uri.encodeQueryComponent(email)}&setup=1');
        return;
      }
      context.canPop() ? context.pop() : context.go('/');
    } catch (_) {
      setState(() => _error = _login ? 'Invalid email or password.' : 'Could not create your account (email may already exist).');
    }
    if (mounted) setState(() => _loading = false);
  }

  Widget _benefit(UIColors c, IconData icon, String title, String body) => Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Container(
          width: 36,
          height: 36,
          decoration: BoxDecoration(color: c.tint, borderRadius: BorderRadius.circular(11)),
          child: Icon(icon, size: 19, color: c.link),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: c.text)),
            const SizedBox(height: 1),
            Text(body, style: TextStyle(fontSize: 12.5, height: 17 / 12.5, color: c.sub)),
          ]),
        ),
      ]);

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    return KScreen(
      title: _login ? tr('Sign in') : tr('Create account'),
      subtitle: _login ? tr('Welcome back to the park') : tr('Keep your tickets and plans in one place'),
      page: 'auth',
      children: [
        // The picture only takes room when the park has set one: an empty slot used to leave a blank band here.
        if (hasSlotImage(context, 'auth.header')) const SizedBox(height: 150, child: ClipRRect(borderRadius: BorderRadius.all(Radius.circular(20)), child: ManagedImage(slot: 'auth.header'))),
        if (!_login)
          KCard(
            padding: const EdgeInsets.all(16),
            child: Column(children: [
              _benefit(c, Ph.ticket, tr('Your tickets, ready offline'), tr('A QR code that works at the gate without signal.')),
              const SizedBox(height: 12),
              _benefit(c, Ph.bellRingingFill, tr('Show reminders'), tr('A nudge before each show on your plan.')),
              const SizedBox(height: 12),
              _benefit(c, Ph.heartFill, tr('Your plan on every visit'), tr('Favourites and your day, saved to your account.')),
            ]),
          )
        else
          Text(tr('Sign in to see your tickets and save your day.'), style: TextStyle(fontSize: 14.5, height: 21 / 14.5, color: c.sub)),
        if (!_login) KTextField(label: tr('Name (optional)'), hint: tr('Your name'), controller: _name, capitalization: TextCapitalization.words),
        KTextField(label: tr('Email'), hint: tr('you@example.com'), controller: _email, keyboardType: TextInputType.emailAddress),
        KTextField(
          label: tr('Password'),
          hint: tr('At least 8 characters'),
          controller: _password,
          obscure: !_showPw,
          trailing: Tap(onTap: () => setState(() => _showPw = !_showPw), child: Text(_showPw ? tr('Hide', ctx: 'verb') : tr('Show', ctx: 'verb'), style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13, color: c.link))),
        ),
        if (_error.isNotEmpty) Text(tr(_error), style: const TextStyle(color: Tokens.danger, fontSize: 13.5, fontWeight: FontWeight.w600)),
        KButton(_login ? tr('Sign in') : tr('Create account'), full: true, loading: _loading, onPressed: _submit),
        Tap(
          onTap: () => setState(() => _login = !_login),
          child: Padding(padding: const EdgeInsets.symmetric(vertical: 8), child: Center(child: Text(_login ? tr('New here? Create an account') : tr('Already have an account? Sign in'), textAlign: TextAlign.center, style: TextStyle(fontWeight: FontWeight.w700, color: c.link)))),
        ),
      ],
    );
  }
}
