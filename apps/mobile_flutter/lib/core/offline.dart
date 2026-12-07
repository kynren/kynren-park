import 'package:intl/intl.dart';
import '../l10n/tr.dart';
import 'format.dart';

/// The few words for a guest whose phone is offline: what they see is what was last saved, and when that was. Nothing
/// is claimed about its age when that is not known.
String offlineNote(DateTime? lastSynced, DateTime now) {
  if (lastSynced == null) return tr('You’re offline · showing what’s saved');
  final sameDay = DateFormat('yyyy-MM-dd').format(lastSynced.toUtc()) == DateFormat('yyyy-MM-dd').format(now.toUtc());
  return sameDay
      ? tr('You’re offline · saved at {time}', args: {'time': fmtTimeUK(lastSynced)})
      : tr('You’re offline · saved on {date}', args: {'date': DateFormat('d MMMM', dateLocale).format(lastSynced.toLocal())});
}
