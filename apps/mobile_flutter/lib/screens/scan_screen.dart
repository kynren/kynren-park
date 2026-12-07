import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:provider/provider.dart';
import '../core/my_day.dart' show groupCodeFrom;
import '../core/passport.dart';
import '../core/sync.dart';
import '../core/theme.dart';
import '../ui/scanner_view.dart';
import '../ui/ph.dart';
import '../l10n/tr.dart';

// Accepts kynren://spot/<type>/<id> (and an https .../s/<type>/<id> fallback).
({String type, String id})? _parseSpot(String data) {
  final m = RegExp(r'(?:spot|s)/(attraction|restaurant|shop|poi)/([\w-]+)', caseSensitive: false).firstMatch(data);
  return m == null ? null : (type: m.group(1)!.toLowerCase(), id: m.group(2)!);
}

// A menu item / shop product isn't its own map spot: it is something sold at one, so its code carries the
// parent's slug and goes straight to that restaurant or shop screen instead of through the map.
({bool menu, String slug})? _parseItem(String data) {
  final m = RegExp(r'item/(menu|shop)/([\w-]+)/([\w-]+)', caseSensitive: false).firstMatch(data);
  return m == null ? null : (menu: m.group(1)!.toLowerCase() == 'menu', slug: m.group(2)!);
}

class ScanScreen extends StatefulWidget {
  const ScanScreen({super.key});
  @override
  State<ScanScreen> createState() => _ScanScreenState();
}

class _ScanScreenState extends State<ScanScreen> {
  final _controller = MobileScannerController(formats: const [BarcodeFormat.qrCode]);
  bool _handled = false;
  String _error = '';

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _stamp(String code) async {
    final passport = context.read<SyncState>().bundle?.passport;
    final r = await context.read<PassportState>().collect(code, passport);
    if (!mounted) return;
    if (r.result == StampResult.unknown) {
      setState(() {
        _handled = false;
        _error = passport == null ? 'The passport is not running at the moment.' : 'That poster is not part of this season’s passport.';
      });
      return;
    }
    final msg = ScaffoldMessenger.of(context);
    context.pushReplacement('/passport');
    msg.showSnackBar(SnackBar(
        content: Text(r.result == StampResult.added
            ? tr('{emoji} Stamp collected: {name}!', args: {'emoji': r.stamp!.emoji, 'name': r.stamp!.name})
            : tr('You already have the {name} stamp.', args: {'name': r.stamp!.name}))));
  }

  void _onScanned(BarcodeCapture capture) {
    if (_handled) return;
    final data = capture.barcodes.map((b) => b.rawValue).whereType<String>().firstOrNull;
    if (data == null) return;
    if (RegExp('stamp/', caseSensitive: false).hasMatch(data)) {
      final code = stampCodeFrom(data);
      if (code != null) {
        _handled = true;
        _stamp(code);
        return;
      }
    }
    if (RegExp('group/', caseSensitive: false).hasMatch(data)) {
      final code = groupCodeFrom(data);
      if (code != null) {
        _handled = true;
        context.pushReplacement('/group?join=$code');
        return;
      }
    }
    final item = _parseItem(data);
    if (item != null) {
      _handled = true;
      context.pushReplacement('/${item.menu ? 'restaurant' : 'shop'}/${item.slug}');
      return;
    }
    final spot = _parseSpot(data);
    if (spot == null) {
      setState(() => _error = 'That’s not a Kynren code. Try another.');
      return;
    }
    _handled = true;
    context.go('/map?spot=${spot.type}:${spot.id}');
  }

  @override
  Widget build(BuildContext context) {
    return ScannerView(
      controller: _controller,
      onDetect: _onScanned,
      onClose: () => context.canPop() ? context.pop() : context.go('/'),
      title: tr('Scan Kynren codes'),
      hint: tr('Point at a Kynren QR code'),
      needCamera: tr('Allow camera access to scan a code: a spot on the map, a menu item or product, a passport stamp or a group’s plan.'),
      error: _error.isEmpty ? null : tr(_error),
      footer: const _CanScan(),
    );
  }
}

/// What the park's codes can be, so a guest knows what to point the camera at.
class _CanScan extends StatelessWidget {
  const _CanScan();

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    Widget item(IconData icon, String label) => Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(color: c.tint, borderRadius: BorderRadius.circular(999)),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(icon, size: 16, color: c.link),
            const SizedBox(width: 6),
            Flexible(child: Text(label, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: c.link))),
          ]),
        );
    return Wrap(alignment: WrapAlignment.center, spacing: 8, runSpacing: 8, children: [
      item(Ph.mapPin, tr('Map spots')),
      item(Ph.forkKnife, tr('Menus and gifts')),
      item(Ph.gift, tr('Passport stamps')),
      item(Ph.users, tr('Group plans')),
    ]);
  }
}
