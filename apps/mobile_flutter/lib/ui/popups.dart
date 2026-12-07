/// The app's two popups: a dialog that asks or tells, and the card a notification arrives as while the app is open.
/// Short messages at the bottom of the screen take their look from the theme (see buildTheme).
library;

import 'package:flutter/material.dart';
import '../core/theme.dart';
import '../l10n/tr.dart';
import 'ph.dart';
import 'tap.dart';

/// One button of a [KDialog].
typedef PopupAction = ({String label, VoidCallback onPressed});

/// A rounded card in the middle of the screen: a symbol, the question, a word about it, then full-width buttons with the
/// main one first.
class KDialog extends StatelessWidget {
  final IconData icon;
  final String title;
  final String? message;

  /// A text box or the like, under the message.
  final Widget? child;
  final PopupAction primary;

  /// Further choices, quieter, under the main one.
  final List<PopupAction> others;

  /// The main button does something that cannot be undone.
  final bool danger;
  const KDialog({super.key, required this.icon, required this.title, required this.primary, this.message, this.child, this.others = const [], this.danger = false});

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final strong = danger ? Tokens.danger : c.primary;
    Widget button(PopupAction a, {required bool main}) => Tap(
          onTap: a.onPressed,
          label: a.label,
          child: Container(
            width: double.infinity,
            constraints: const BoxConstraints(minHeight: 50),
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
            alignment: Alignment.center,
            decoration: BoxDecoration(color: main ? strong : c.soft, borderRadius: BorderRadius.circular(999)),
            child: Text(a.label, textAlign: TextAlign.center, style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800, color: main ? Colors.white : c.text)),
          ),
        );
    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 28, vertical: 24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 400),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(22, 24, 22, 18),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Container(
              width: 58,
              height: 58,
              decoration: BoxDecoration(color: danger ? Tokens.danger.withValues(alpha: 0.12) : c.tint, shape: BoxShape.circle),
              child: Icon(icon, size: 27, color: danger ? Tokens.danger : c.link),
            ),
            const SizedBox(height: 14),
            Semantics(header: true, child: Text(title, textAlign: TextAlign.center, style: TextStyle(fontFamily: Tokens.display, fontSize: 19, height: 1.25, fontWeight: FontWeight.w800, color: c.text))),
            if (message != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(message!, textAlign: TextAlign.center, style: TextStyle(fontSize: 14.5, height: 1.45, color: c.sub))),
            if (child != null) Padding(padding: const EdgeInsets.only(top: 16), child: child),
            const SizedBox(height: 20),
            button(primary, main: true),
            for (final a in others) Padding(padding: const EdgeInsets.only(top: 10), child: button(a, main: false)),
          ]),
        ),
      ),
    );
  }
}

/// A notification that arrives while the app is open: a card with a bell, what it says and, when it leads somewhere, a
/// button there. Swipe it down to put it away.
SnackBar noticeSnackBar({required String title, required String body, VoidCallback? onOpen}) => SnackBar(
      backgroundColor: Colors.transparent,
      elevation: 0,
      padding: EdgeInsets.zero,
      clipBehavior: Clip.none, // or the card's shadow is cut off square
      duration: const Duration(seconds: 7),
      content: _Notice(title: title, body: body, onOpen: onOpen),
    );

class _Notice extends StatelessWidget {
  final String title, body;
  final VoidCallback? onOpen;
  const _Notice({required this.title, required this.body, this.onOpen});

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final open = onOpen == null
        ? null
        : () {
            ScaffoldMessenger.of(context).hideCurrentSnackBar();
            onOpen!();
          };
    return GestureDetector(
      onTap: open,
      child: Container(
        padding: const EdgeInsets.fromLTRB(14, 14, 12, 14),
        decoration: BoxDecoration(
          color: c.card,
          borderRadius: BorderRadius.circular(22),
          border: Border.all(color: c.line.withValues(alpha: 0.7)),
          boxShadow: const [BoxShadow(color: Color(0x38101828), blurRadius: 24, offset: Offset(0, 8))],
        ),
        child: Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
          Container(width: 44, height: 44, decoration: const BoxDecoration(color: Tokens.accent, shape: BoxShape.circle), child: const Icon(Ph.bell, size: 21, color: Colors.white)),
          const SizedBox(width: 12),
          Expanded(
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 15, height: 1.25, fontWeight: FontWeight.w800, color: c.text)),
              if (body.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 3), child: Text(body, maxLines: 3, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13.5, height: 1.35, color: c.sub))),
            ]),
          ),
          if (open != null) ...[
            const SizedBox(width: 10),
            Tap(
              onTap: open,
              label: tr('Open', ctx: 'verb'),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                decoration: BoxDecoration(color: c.primary, borderRadius: BorderRadius.circular(999)),
                child: Text(tr('Open', ctx: 'verb'), style: const TextStyle(color: Colors.white, fontSize: 13.5, fontWeight: FontWeight.w800)),
              ),
            ),
          ],
        ]),
      ),
    );
  }
}
