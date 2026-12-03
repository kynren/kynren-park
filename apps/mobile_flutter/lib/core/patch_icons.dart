import 'package:flutter/material.dart';

/// Icons the store release (1.0.0+59) was built with that nothing in the app draws any more.
///
/// A build keeps only the icons the code mentions, and a Shorebird patch cannot carry a changed icon font: it is refused
/// as an asset change. Mentioning them here keeps the font the same as the release's. Delete this file, and the line in
/// main.dart that reads it, with the next store release.
const iconsKeptForPatches = <IconData>[
  Icons.view_list_rounded, // the old "show as a list" switch on Home
];
