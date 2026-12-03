import 'package:flutter/material.dart';
import '../core/format.dart';
import '../core/models.dart';
import '../core/theme.dart';
import '../core/visit.dart' show crowdLabel;
import 'controls.dart';
import 'cover.dart';

const timeBadge = Color(0xFFE8861A);

Color _catColor(Session s) => categoryColor[s.attractionCategory] ?? Tokens.brand;

/// The colour for how full a show is: green when the gates open, amber filling up, purple with few seats left.
Color crowdColor(String? crowd) => switch (crowd) {
      'few-left' => Tokens.full,
      'filling' => Tokens.warn,
      _ => Tokens.ok,
    };

/// "Filling up" and the like, said by staff on the gate; nothing for a show that is full, cancelled or delayed (those say so).
String? crowdNote(Session s) => s.status == 'SCHEDULED' ? crowdLabel(s.crowd) : null;

class _TimePill extends StatelessWidget {
  final String text;
  const _TimePill(this.text);
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(color: timeBadge, borderRadius: BorderRadius.circular(8)),
        child: Text(text, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 12.5)),
      );
}

/// The list version of a coming-up show: a small picture, the name and the start time.
class ShowRow extends StatelessWidget {
  final Session session;
  final String? image;
  final VoidCallback onTap;
  const ShowRow({super.key, required this.session, this.image, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final live = session.status != 'SCHEDULED';
    return KCard(
      onTap: onTap,
      padding: const EdgeInsets.all(10),
      child: Row(
        children: [
          RowPicture(image: image, color: _catColor(session), icon: Icons.calendar_month_rounded),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(session.attractionName, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800, color: c.text)),
                const SizedBox(height: 5),
                _TimePill(fmtTime(session.revisedStart ?? session.startTime)),
              ],
            ),
          ),
          if (live) ...[
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 10),
              decoration: BoxDecoration(color: statusColor[session.status] ?? c.sub, borderRadius: BorderRadius.circular(999)),
              child: Text(session.status, style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w800)),
            ),
          ] else if (crowdNote(session) case final note?) ...[
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 10),
              decoration: BoxDecoration(color: crowdColor(session.crowd), borderRadius: BorderRadius.circular(999)),
              child: Text(note, style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w800)),
            ),
          ],
          const SizedBox(width: 8),
          Icon(Icons.chevron_right_rounded, color: c.placeholder, size: 20),
        ],
      ),
    );
  }
}
