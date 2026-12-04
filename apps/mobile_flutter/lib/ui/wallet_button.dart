import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import '../core/api.dart';
import '../core/tickets.dart';
import 'controls.dart';

/// Which wallets the park has set up, asked once per app run. Until the park's signing accounts are on the server the
/// answer is "none", and no button shows.
Future<({bool apple, bool google})>? _status;
Future<({bool apple, bool google})> walletStatus() => _status ??= api('/wallet/status').then((r) {
      final m = r as Map;
      return (apple: m['apple'] == true, google: m['google'] == true);
    }).catchError((_) {
      _status = null; // offline: ask again next time
      return (apple: false, google: false);
    });

/// The wallet this phone has: Apple Wallet on an iPhone, Google Wallet on Android, none elsewhere.
String? phoneWallet([TargetPlatform? platform]) {
  if (kIsWeb) return null;
  return switch (platform ?? defaultTargetPlatform) {
    TargetPlatform.iOS => 'apple',
    TargetPlatform.android => 'google',
    _ => null,
  };
}

/// "Add to Apple Wallet" / "Add to Google Wallet" for a booked ticket, when the park offers that wallet.
class WalletButton extends StatefulWidget {
  final TicketItem ticket;
  const WalletButton({super.key, required this.ticket});
  @override
  State<WalletButton> createState() => _WalletButtonState();
}

class _WalletButtonState extends State<WalletButton> {
  bool _busy = false;

  Future<void> _add(String wallet) async {
    setState(() => _busy = true);
    final msg = ScaffoldMessenger.of(context);
    try {
      final body = {'reference': widget.ticket.reference, 'ticket': widget.ticket.id};
      final r = await api('/wallet/$wallet', method: 'POST', body: body) as Map;
      final url = wallet == 'google' ? r['url'] as String : '$apiUrl${r['path']}';
      final ok = await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
      if (!ok) msg.showSnackBar(const SnackBar(content: Text('Couldn’t open your wallet. Try again.')));
    } on ApiError catch (e) {
      msg.showSnackBar(SnackBar(content: Text(e.serverMessage ?? 'Couldn’t add the ticket. Try again.')));
    } catch (_) {
      msg.showSnackBar(const SnackBar(content: Text('Couldn’t add the ticket. Check your connection and try again.')));
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final wallet = phoneWallet();
    if (wallet == null || widget.ticket.isPark) return const SizedBox.shrink();
    return FutureBuilder(
      future: walletStatus(),
      builder: (context, snap) {
        final s = snap.data;
        final on = s != null && (wallet == 'apple' ? s.apple : s.google);
        if (!on) return const SizedBox.shrink();
        return Padding(
          padding: const EdgeInsets.only(top: 10),
          child: KButton(
            wallet == 'apple' ? 'Add to Apple Wallet' : 'Add to Google Wallet',
            small: true,
            full: true,
            variant: ButtonVariant.soft,
            icon: CupertinoIcons.ticket_fill,
            loading: _busy,
            onPressed: () => _add(wallet),
          ),
        );
      },
    );
  }
}
