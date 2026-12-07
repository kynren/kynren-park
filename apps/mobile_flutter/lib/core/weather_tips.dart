import '../l10n/tr.dart';
import 'models.dart';
import 'visit.dart';

/// A tip for the day from the forecast (the API's /weather: Open-Meteo, hourly, in park time).
class WeatherTip {
  final String emoji, title, text;
  /// Attractions to suggest (under cover, when rain is coming).
  final List<Attraction> suggest;
  const WeatherTip(this.emoji, this.title, this.text, {this.suggest = const []});
}

/// Rain at or above this chance counts as "rain likely".
const rainLikely = 60;
/// At or below this, the evening show is cold to sit through.
const coldEvening = 10.0;
/// At or above this, it is a hot day.
const hotDay = 24.0;

/// The hourly forecast as (hour, temperature, rain chance), from Open-Meteo's parallel lists.
List<({DateTime at, double? temp, int? rain})> hourly(Map<String, dynamic>? weather) {
  final h = weather?['hourly'];
  if (h is! Map) return const [];
  final times = (h['time'] as List?) ?? const [];
  final temps = (h['temperature_2m'] as List?) ?? const [];
  final rains = (h['precipitation_probability'] as List?) ?? const [];
  return [
    for (var i = 0; i < times.length; i++)
      if (DateTime.tryParse('${times[i]}') case final at?)
        (at: at, temp: i < temps.length ? (temps[i] as num?)?.toDouble() : null, rain: i < rains.length ? (rains[i] as num?)?.toInt() : null),
  ];
}

String _hh(DateTime d) => '${d.hour.toString().padLeft(2, '0')}:00';

/// The most useful thing to say about today's weather, or null when there is nothing worth saying. In order: rain in the
/// next three hours; a cold evening show; a hot day.
WeatherTip? weatherTip(Map<String, dynamic>? weather, {required List<Attraction> attractions, required List<Session> sessions, required DateTime now}) {
  final hours = hourly(weather);
  if (hours.isEmpty) return null;
  // Park time without a zone, compared by its digits (the forecast is in park time too).
  final clock = DateTime(now.year, now.month, now.day, now.hour);

  final soon = hours.where((h) => !h.at.isBefore(clock) && h.at.isBefore(clock.add(const Duration(hours: 3))));
  final wet = soon.where((h) => (h.rain ?? 0) >= rainLikely).firstOrNull;
  if (wet != null) {
    final covered = attractions.where((a) => a.covered).toList();
    return WeatherTip(
      '🌧️',
      wet.at == clock ? tr('Rain likely now') : tr('Rain likely around {time}', args: {'time': _hh(wet.at)}),
      covered.isNotEmpty ? tr('These are under cover, so they are good to head for:') : tr('The restaurants and shops are good places to shelter.'),
      suggest: covered,
    );
  }

  final evening = eveningShow(sessions);
  if (evening != null) {
    final start = sessionStart(evening);
    final at = DateTime(start.year, start.month, start.day, start.hour);
    final h = hours.where((x) => x.at == at).firstOrNull;
    if (h?.temp != null && h!.temp! <= coldEvening && sessionEnd(evening).isAfter(now)) {
      return WeatherTip('🧣', tr('About {temp}°C at {show}', args: {'temp': h.temp!.round(), 'show': evening.attractionName}), tr('The stand gets cold after dark. Bring a warm layer, and a blanket if you have one.'));
    }
  }

  final hot = hours.where((x) => !x.at.isBefore(clock)).map((x) => x.temp ?? -99).fold<double>(-99, (a, b) => b > a ? b : a);
  if (hot >= hotDay) {
    return WeatherTip('☀️', tr('Warm today: up to {temp}°C', args: {'temp': hot.round()}), tr('Bring water, sun cream and a hat. There is shade in the restaurants and shops.'));
  }
  return null;
}
