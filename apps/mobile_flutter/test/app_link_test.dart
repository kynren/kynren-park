import 'package:flutter_test/flutter_test.dart';
import 'package:storiedlands/core/app_link.dart';
import 'package:storiedlands/core/models.dart';
import 'package:storiedlands/core/shop_logic.dart';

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

  test('what is shared carries the link', () {
    final shop = Shop.fromJson({'id': 's1', 'slug': 'viking', 'name': 'Viking Shop', 'items': []});
    expect(withAppLink(shopText(shop), '/shop/${shop.slug}'), endsWith('Open in the Kynren app: https://app-park.kynren.com/l/shop/viking'));
  });
}
