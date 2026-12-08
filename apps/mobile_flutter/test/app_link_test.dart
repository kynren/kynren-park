import 'package:flutter_test/flutter_test.dart';
import 'package:storiedlands/core/app_link.dart';

String _to(String link) => appLinkTarget(Uri.parse(link));

void main() {
  test('a shared link opens its page of the app', () {
    expect(_to(appLink('/attraction/land-of-the-vikings')), '/attraction/land-of-the-vikings');
    expect(_to(appLink('/group?join=AB3K7M')), '/group?join=AB3K7M');
    expect(_to('kynren:///l/shows'), '/shows');
  });

  test('a link to anything not meant to be linked to goes Home', () {
    for (final link in [appLink(''), appLink('/settings'), appLink('/auth'), appLink('/nothing/here')]) {
      expect(_to(link), '/', reason: link);
    }
  });

  test('sharing a place sends its name and the link, nothing longer', () {
    expect(placeShare('Viking Shop', '/shop/viking'), 'Viking Shop at Kynren – The Storied Lands\nhttps://app-park.kynren.com/l/shop/viking');
  });
}
