import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../core/ratings.dart';
import '../core/theme.dart';
import 'controls.dart';
import 'tap.dart';

/// Asks for a rating: stars, an optional comment and, for the whole visit, whether they would recommend the park.
/// Returns true when it was sent.
Future<bool> showRatingSheet(BuildContext context, {required String kind, String targetId = '', required String title}) async {
  final sent = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    useRootNavigator: true, // above the tab bar, which would otherwise cover the Send button
    showDragHandle: true,
    backgroundColor: context.ui.card,
    builder: (_) => _RatingSheet(kind: kind, targetId: targetId, title: title),
  );
  return sent == true;
}

const _starWords = ['', 'Poor', 'Not great', 'Good', 'Very good', 'Brilliant'];

class _RatingSheet extends StatefulWidget {
  final String kind, targetId, title;
  const _RatingSheet({required this.kind, required this.targetId, required this.title});
  @override
  State<_RatingSheet> createState() => _RatingSheetState();
}

class _RatingSheetState extends State<_RatingSheet> {
  int _stars = 0;
  bool? _recommend;
  final _comment = TextEditingController();
  bool _sending = false;
  String _error = '';

  @override
  void dispose() {
    _comment.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    setState(() {
      _sending = true;
      _error = '';
    });
    try {
      await context.read<RatingsState>().rate(widget.kind, widget.targetId, _stars, comment: _comment.text, recommend: widget.kind == 'visit' ? _recommend : null);
      if (mounted) Navigator.pop(context, true);
    } catch (_) {
      if (mounted) setState(() => _error = 'Couldn’t send it. Check your connection and try again.');
    }
    if (mounted) setState(() => _sending = false);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final visit = widget.kind == 'visit';
    return Padding(
      padding: EdgeInsets.fromLTRB(22, 0, 22, 22 + MediaQuery.viewInsetsOf(context).bottom + MediaQuery.paddingOf(context).bottom),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(widget.title, style: TextStyle(fontFamily: Tokens.display, fontSize: 21, fontWeight: FontWeight.w800, color: c.text)),
        const SizedBox(height: 4),
        Text('Only the park’s staff see this. It is not linked to your name.', style: TextStyle(fontSize: 13, color: c.sub)),
        const SizedBox(height: 14),
        Row(children: [
          for (var i = 1; i <= 5; i++)
            Tap(
              onTap: () => setState(() => _stars = i),
              label: '$i star${i == 1 ? '' : 's'}',
              child: Padding(
                padding: const EdgeInsets.only(right: 6),
                child: Icon(i <= _stars ? CupertinoIcons.star_fill : CupertinoIcons.star, size: 40, color: i <= _stars ? Tokens.warn : c.placeholder),
              ),
            ),
          const SizedBox(width: 8),
          Text(_starWords[_stars], style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: c.sub)),
        ]),
        if (visit) ...[
          const SizedBox(height: 16),
          Text('Would you recommend Kynren to a friend?', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: c.text)),
          const SizedBox(height: 8),
          Row(children: [
            KChip('Yes', active: _recommend == true, onTap: () => setState(() => _recommend = true)),
            const SizedBox(width: 8),
            KChip('No', active: _recommend == false, onTap: () => setState(() => _recommend = false)),
          ]),
        ],
        const SizedBox(height: 16),
        KTextField(hint: visit ? 'What could we do better? (optional)' : 'Anything to tell us? (optional)', controller: _comment, capitalization: TextCapitalization.sentences),
        if (_error.isNotEmpty) ...[
          const SizedBox(height: 10),
          Text(_error, style: const TextStyle(color: Tokens.danger, fontWeight: FontWeight.w700)),
        ],
        const SizedBox(height: 16),
        KButton('Send', full: true, loading: _sending, onPressed: _stars == 0 ? null : _send),
      ]),
    );
  }
}
