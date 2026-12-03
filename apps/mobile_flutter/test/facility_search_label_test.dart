import 'package:flutter_test/flutter_test.dart';
import 'package:storiedlands/core/essentials.dart';
import 'package:storiedlands/core/models.dart';
import 'package:storiedlands/screens/search_screen.dart';

void main() {
  tearDown(() => useFacilityCategories(const []));

  test('search shows toilets by the name set in the admin, and still finds them by "toilets"', () {
    useFacilityCategories([FacilityCategory.fromJson({'key': 'RESTROOM', 'label': 'Toilet Facilities'})]);
    final toilets = facilitySearch('RESTROOM')!;
    expect(toilets.label, 'Toilet Facilities');
    expect(toilets.words, contains('Toilets'));
  });

  test('without admin categories the built-in names are used, and unlisted types stay out', () {
    expect(facilitySearch('RESTROOM')!.label, 'Toilets');
    expect(facilitySearch('PICNIC')!.label, 'Picnic area');
    expect(facilitySearch('ATTRACTION'), isNull);
  });
}
