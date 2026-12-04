import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../core/i18n.dart';
import '../core/theme.dart';
import '../ui/screen.dart';
import '../ui/grouped_list.dart';

class LanguageScreen extends StatelessWidget {
  const LanguageScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final i18n = context.watch<I18nState>();
    return KScreen(
      title: i18n.t('common.language'),
      subtitle: 'Choose the language you read best',
      page: 'language',
      children: [
        Text('Every translation is built into the app and works offline.', style: TextStyle(fontSize: 14, height: 20 / 14, color: c.sub)),
        GroupedList(indent: symbolIndent, rows: [
          for (final l in locales)
            ListLine(
              onTap: () => i18n.setLocale(l.code),
              color: i18n.locale == l.code ? c.tint : null,
              chevron: false,
              leading: SizedBox(width: symbolSize, height: symbolSize, child: Center(child: Text(l.flag, style: const TextStyle(fontSize: 21)))),
              title: l.label,
              heading: Text(l.label, style: TextStyle(fontSize: 15.5, fontWeight: i18n.locale == l.code ? FontWeight.w800 : FontWeight.w600, color: i18n.locale == l.code ? c.link : c.text)),
              actions: [if (i18n.locale == l.code) Padding(padding: const EdgeInsets.only(right: 10), child: Icon(CupertinoIcons.checkmark_alt, color: c.link, size: 20))],
            ),
        ]),
      ],
    );
  }
}
