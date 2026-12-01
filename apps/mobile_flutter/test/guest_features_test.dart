import 'package:flutter/foundation.dart' show TargetPlatform;
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:storiedlands/core/location.dart';
import 'package:storiedlands/core/models.dart';
import 'package:storiedlands/core/my_day.dart';
import 'package:storiedlands/core/passport.dart';
import 'package:storiedlands/core/ratings.dart';
import 'package:storiedlands/core/sync.dart';
import 'package:storiedlands/core/tickets.dart';
import 'package:storiedlands/core/visit.dart';
import 'package:storiedlands/core/weather_tips.dart';
import 'package:storiedlands/screens/map/map_logic.dart';
import 'package:storiedlands/ui/wallet_button.dart';

// Park times are the park's wall-clock digits wearing a UTC label, as the API sends them.
DateTime at(String hhmm) => DateTime.parse('2026-11-30T$hhmm:00.000Z');

Session show(String id, String start, String end, {String status = 'SCHEDULED', String? revised, String category = 'VIKINGS', String? crowd, String attraction = 'a1'}) => Session.fromJson({
      'id': id,
      'attractionId': attraction,
      'startTime': '2026-11-30T$start:00.000Z',
      'endTime': '2026-11-30T$end:00.000Z',
      'status': status,
      'revisedStart': revised == null ? null : '2026-11-30T$revised:00.000Z',
      'crowd': crowd,
      'attraction': {'name': 'Show $id', 'slug': 's-$id', 'category': category},
    });

Attraction attraction(String id, {bool covered = false, String? level}) => Attraction.fromJson({
      'id': id, 'slug': id, 'name': 'Attraction $id', 'category': 'VIKINGS', 'covered': covered, 'sensoryLevel': level, 'loudMoments': level == 'loud' ? 'cannons at the start' : null,
    });

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));
  group('1. leave now', () {
    test('leave in the time left after the walk and 5 minutes in hand', () {
      final s = show('s1', '20:00', '21:00');
      final l = leaveInfo(s, 12, at('19:30'))!;
      expect(l.leaveIn, 13);
      expect(l.text, 'Leave in 13 min');
      expect(leaveInfo(s, 12, at('19:44'))!.now, isTrue);
      expect(leaveInfo(s, 12, at('19:44'))!.text, 'Leave now');
      expect(leaveInfo(s, null, at('19:30')), isNull);
      expect(leaveInfo(s, 12, at('20:05')), isNull); // started
      expect(leaveInfo(show('s2', '20:00', '21:00', status: 'DELAYED', revised: '20:30'), 10, at('20:00'))!.leaveIn, 15);
    });
    test('the next show is the guest\'s own next pick, never a cancelled or finished one', () {
      final all = [show('a', '11:00', '11:30'), show('b', '13:00', '13:30', status: 'CANCELLED'), show('c', '15:00', '15:30'), show('d', '16:00', '16:30')];
      expect(nextPick(all, {'a', 'b', 'c'}, at('12:00'))?.id, 'c');
      expect(nextPick(all, {'a'}, at('12:00')), isNull);
      expect(nextPick(all, {'a', 'c'}, at('11:10'))?.id, 'a'); // on now
    });
    test('presence goes again only after 5 minutes and 30 metres', () {
      final here = Geo(54.67, -1.68), moved = Geo(54.6705, -1.68);
      final t0 = DateTime(2026, 11, 30, 12);
      expect(presenceDue(null, null, here, t0), isTrue);
      expect(presenceDue(here, t0, moved, t0.add(const Duration(minutes: 4))), isFalse);
      expect(presenceDue(here, t0, here, t0.add(const Duration(minutes: 10))), isFalse);
      expect(presenceDue(here, t0, moved, t0.add(const Duration(minutes: 6))), isTrue);
    });
  });

  group('2. live show status', () {
    test('how full, in words, and only for a show that is on as planned', () {
      expect(crowdLabel('gates-open'), 'Gates open');
      expect(crowdLabel('filling'), 'Filling up');
      expect(crowdLabel('few-left'), 'Few seats left');
      expect(crowdLabel('nonsense'), isNull);
      expect(show('x', '20:00', '21:00', crowd: 'filling').crowd, 'filling');
    });
    test('a live change finds a show still held under its weekly-slot id', () {
      final s = show('w1:2026-11-30', '20:00', '21:00');
      expect(sessionMatchesEvent(s, {'id': 'real1', 'attractionId': 'a1', 'startTime': '2026-11-30T20:00:00.000Z'}), isTrue);
      expect(sessionMatchesEvent(s, {'id': 'real1', 'attractionId': 'a1', 'startTime': '2026-11-30T21:00:00.000Z'}), isFalse);
      expect(sessionMatchesEvent(s, {'id': 'real1', 'attractionId': 'zz', 'startTime': '2026-11-30T20:00:00.000Z'}), isFalse);
      expect(sessionMatchesEvent(s, {'id': 'w1:2026-11-30'}), isTrue);
      final patched = s.patched(id: 'real1', status: 'SCHEDULED', crowd: 'few-left');
      expect(patched.id, 'real1');
      expect(patched.crowd, 'few-left');
      expect(patched.toJson()['crowd'], 'few-left');
    });
  });

  group('3. today at the park', () {
    TicketItem ticket(String? date, {String? status}) => TicketItem(id: 'B1', isPark: false, title: 'Kynren', reference: 'R', code: 'Q', date: date, status: status);
    test('a visit day: a ticket for today, or being in the park', () {
      expect(isVisitDay(tickets: [ticket('2026-11-30')], today: '2026-11-30'), isTrue);
      expect(isVisitDay(tickets: [ticket('2026-11-30', status: 'cancelled')], today: '2026-11-30'), isFalse);
      expect(isVisitDay(tickets: [ticket('2026-12-05')], today: '2026-11-30'), isFalse);
      expect(isVisitDay(tickets: const [], here: Geo(54.6715, -1.6785), today: '2026-11-30'), isTrue);
      expect(isVisitDay(tickets: const [], here: Geo(54.97, -1.61), today: '2026-11-30'), isFalse); // Newcastle
    });
  });

  group('4. heading home', () {
    test('from ten minutes before the evening show ends to an hour after', () {
      final evening = show('e', '20:00', '21:30', category: 'EVENING_SHOW');
      expect(eveningShow([show('d', '14:00', '14:30'), evening])?.id, 'e');
      expect(headingHomeTime(evening, at('21:15')), isFalse);
      expect(headingHomeTime(evening, at('21:25')), isTrue);
      expect(headingHomeTime(evening, at('22:30')), isTrue);
      expect(headingHomeTime(evening, at('22:31')), isFalse);
      expect(headingHomeTime(null, at('21:25')), isFalse);
      expect(sessionEnd(show('e2', '20:00', '21:30', revised: '20:20')), at('21:50'));
    });
    test('the car: right by it, minutes away, or far', () {
      expect(carDistance(Geo(54.67, -1.68), 54.67, -1.68), 'You are right by it');
      expect(carDistance(Geo(54.67, -1.68), 54.6745, -1.68), '8 min walk');
      expect(carDistance(Geo(54.67, -1.68), 54.75, -1.68), '8.9 km away');
    });
  });

  group('5. passport', () {
    test('a scanned poster is read, and its hash matches the API\'s', () {
      expect(stampCodeFrom('kynren://stamp/ABCDEF2345'), 'ABCDEF2345');
      expect(stampCodeFrom(' abcdef2345 '), 'ABCDEF2345');
      expect(stampCodeFrom('kynren://spot/attraction/x'), isNull);
      // the same as the API's stampHash (sha256 of "kynren-stamp:<CODE>")
      expect(stampHashOf('ABCDEF2345'), 'e5fb1954aba22e150a3657b20f76f304c2d6430dc3aef2f9b9866648f5862976'); // node: sha256('kynren-stamp:ABCDEF2345')
      expect(stampHashOf(' abcdef2345 '), stampHashOf('ABCDEF2345'));
    });
    test('collecting: a new stamp, one already found, and a poster from elsewhere', () async {
      final passport = Passport.fromJson({
        'title': 'Trail',
        'reward': 'A badge',
        'stamps': [
          {'id': 's1', 'name': 'Longship', 'emoji': '🛡️', 'hash': stampHashOf('ABCDEF2345')},
          {'id': 's2', 'name': 'Dragon', 'emoji': '🐉', 'hash': stampHashOf('ZZZZZZZZ22')},
        ],
      });
      final state = PassportState();
      expect((await state.collect('ABCDEF2345', passport)).result, StampResult.added);
      expect((await state.collect('abcdef2345', passport)).result, StampResult.already);
      expect((await state.collect('NOTACODE22', passport)).result, StampResult.unknown);
      expect((await state.collect('ABCDEF2345', null)).result, StampResult.unknown);
      expect(state.countIn(passport), 1);
      expect(state.completeIn(passport), isFalse);
      await state.collect('ZZZZZZZZ22', passport);
      expect(state.completeIn(passport), isTrue);
    });
  });

  group('6. group plans', () {
    test('codes typed or scanned are tidied, anything else refused', () {
      expect(groupCodeFrom('ab3-k7m'), 'AB3K7M');
      expect(groupCodeFrom('kynren://group/AB3K7M'), 'AB3K7M');
      expect(groupCodeFrom('AB3K7'), isNull);
      final g = GroupPlan.fromJson({'code': 'AB3K7M', 'date': '2026-11-30', 'sessionIds': ['w1:2026-11-30'], 'meet': {'lat': 54.67, 'lng': -1.68, 'note': 'by the oak'}});
      expect(g.spaced, 'AB3 K7M');
      expect(g.link, 'kynren://group/AB3K7M');
      expect(g.meet?.note, 'by the oak');
      expect(GroupPlan.fromJson(g.toJson()).sessionIds, ['w1:2026-11-30']);
    });
  });

  group('7. weather tips', () {
    Map<String, dynamic> forecast(List<int> rain, List<double> temp) => {
          'hourly': {
            'time': [for (var h = 0; h < 24; h++) '2026-11-30T${h.toString().padLeft(2, '0')}:00'],
            'precipitation_probability': rain,
            'temperature_2m': temp,
          },
        };
    final dry = List.filled(24, 10), mild = List.filled(24, 14.0);
    test('rain in the next three hours suggests what is under cover', () {
      final rain = [...dry]..[14] = 80;
      final tip = weatherTip(forecast(rain, mild), attractions: [attraction('maze', covered: true), attraction('lake')], sessions: const [], now: at('12:10'))!;
      expect(tip.title, 'Rain likely around 14:00');
      expect(tip.suggest.map((a) => a.id), ['maze']);
      expect(weatherTip(forecast(rain, mild), attractions: const [], sessions: const [], now: at('10:00')), isNull); // 14:00 is too far off
    });
    test('a cold evening show, then a hot day; nothing on a plain day', () {
      final cold = [...mild]..[20] = 7.0;
      final evening = show('e', '20:00', '21:30', category: 'EVENING_SHOW');
      expect(weatherTip(forecast(dry, cold), attractions: const [], sessions: [evening], now: at('12:00'))!.title, 'About 7°C at Show e');
      final hot = [...mild]..[15] = 27.0;
      expect(weatherTip(forecast(dry, hot), attractions: const [], sessions: const [], now: at('12:00'))!.title, 'Warm today: up to 27°C');
      expect(weatherTip(forecast(dry, mild), attractions: const [], sessions: const [], now: at('12:00')), isNull);
      expect(weatherTip(null, attractions: const [], sessions: const [], now: at('12:00')), isNull);
    });
  });

  group('8. sensory map', () {
    test('marks and words for calm, lively and loud', () {
      expect(sensoryMarks['loud']!.emoji, '🔊');
      expect(sensorySubtitle('loud', 'cannons at the start'), 'Loud moments: cannons at the start');
      expect(sensorySubtitle('calm', null), 'Calm');
      expect(attraction('x', level: 'loud').sensoryLevel, 'loud');
      expect(attraction('x', level: 'deafening').sensoryLevel, isNull);
    });
  });

  group('10. ratings', () {
    test('ask about a show they planned once it is over, unless done or waved away; the visit at the end of the day', () {
      final all = [show('a', '11:00', '11:30'), show('b', '15:00', '15:30')];
      expect(showToRate(all, {'a', 'b'}, at('12:00'), (_) => false)?.id, 'a');
      expect(showToRate(all, {'a', 'b'}, at('12:00'), (s) => s.id == 'a'), isNull);
      expect(showToRate(all, {'a', 'b'}, at('15:40'), (_) => false)?.id, 'b'); // the latest first
      expect(showToRate(all, {'a'}, at('15:00'), (_) => false), isNull); // over three hours ago
      expect(surveyDue(all, {'a', 'b'}, at('15:00')), isFalse);
      expect(surveyDue(all, {'a', 'b'}, at('15:31')), isTrue);
      expect(surveyDue(all, const {}, at('16:00')), isFalse);
      expect(surveyDue(all, const {}, at('17:00')), isTrue);
      expect(ratingKey('visit', '', '2026-11-30'), 'visit::2026-11-30');
    });
  });

  group('11. wallet', () {
    test('Apple Wallet on an iPhone, Google Wallet on Android, none elsewhere', () {
      expect(phoneWallet(TargetPlatform.iOS), 'apple');
      expect(phoneWallet(TargetPlatform.android), 'google');
      expect(phoneWallet(TargetPlatform.windows), isNull);
    });
  });
}
