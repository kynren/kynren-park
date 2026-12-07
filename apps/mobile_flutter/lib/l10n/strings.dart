/// Every translation, gathered from the files in strings/. Each entry is 'English': [French, Spanish, German, Dutch].
library;

import 'strings/account.dart';
import 'strings/common.dart';
import 'strings/content.dart';
import 'strings/explore.dart';
import 'strings/home.dart';
import 'strings/places.dart';
import 'strings/planner.dart';
import 'strings/programme.dart';

/// The same files by name, so a test can check that no two of them translate one phrase differently.
const stringFiles = <String, Map<String, List<String>>>{
  'common': commonStrings,
  'content': contentStrings,
  'account': accountStrings,
  'explore': exploreStrings,
  'home': homeStrings,
  'places': placesStrings,
  'planner': plannerStrings,
  'programme': programmeStrings,
};

final Map<String, List<String>> allStrings = {for (final file in stringFiles.values) ...file};
