/// Links that open a page of the app, and that lead somebody without it to where to get it (the park's /l pages).
library;

import '../l10n/tr.dart';

const appLinkBase = 'https://app-park.kynren.com/l';

String appLink(String path) => '$appLinkBase$path';

/// A shared message with the way into the app under it.
String withAppLink(String text, String path) => '$text\n\n${tr('Open in the Kynren app:')} ${appLink(path)}';

/// Sharing a place: its name and the link, no more. The link carries the picture and says the rest.
String placeShare(String name, String path) => '${tr('{name} at Kynren – The Storied Lands', args: {'name': name})}\n${appLink(path)}';

/// The pages a link may lead to.
const _linkable = {'attraction', 'restaurant', 'restaurants', 'shop', 'shops', 'facility', 'shows', 'plan', 'map', 'group', 'tickets', 'essentials'};

/// Where an incoming link goes: "/l/attraction/x" is "/attraction/x". Anything else under /l goes Home.
String appLinkTarget(Uri uri) {
  final parts = uri.pathSegments.skip(1).where((p) => p.isNotEmpty).toList(); // the first is "l"
  if (parts.isEmpty || !_linkable.contains(parts.first)) return '/';
  return Uri(path: '/${parts.join('/')}', query: uri.hasQuery ? uri.query : null).toString();
}
