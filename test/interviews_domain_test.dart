import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:ojastrack/data/db/database.dart';
import 'package:ojastrack/domain/interview_types.dart';
import 'package:ojastrack/domain/interviews.dart';
import 'package:ojastrack/domain/prep_types.dart';
import 'package:ojastrack/features/interviews/interview_widgets.dart' show CompanyAvatar;
import 'package:ojastrack/features/interviews/links.dart';

/// Wednesday 23 December 2026, 10 AM.
final now = DateTime(2026, 12, 23, 10);

ApplicationRow app(
  String id, {
  AppStage stage = AppStage.applied,
  String company = 'Acme',
  String role = 'Backend engineer',
  DateTime? created,
  DateTime? updated,
  String? applied,
  String? location,
}) {
  final c = created ?? now.subtract(const Duration(days: 1));
  return ApplicationRow(
    id: id,
    createdAt: c,
    updatedAt: updated ?? c,
    company: company,
    role: role,
    stage: stage,
    appliedDay: applied,
    location: location,
    position: 0,
  );
}

RoundRow round(
  String id,
  String appId, {
  RoundKind kind = RoundKind.technical,
  DateTime? at,
  int duration = 60,
  RoundResult result = RoundResult.upcoming,
  String? topics,
  String? withWhom,
  String? link,
  DateTime? created,
}) {
  final c = created ?? now.subtract(const Duration(days: 2));
  return RoundRow(
    id: id,
    createdAt: c,
    updatedAt: c,
    applicationId: appId,
    kind: kind,
    at: at,
    durationMin: duration,
    result: result,
    topics: topics,
    withWhom: withWhom,
    link: link,
  );
}

PrepCardRow card(String id, String lessonId, {Recall? last, DateTime? reviewedAt}) => PrepCardRow(
      id: id,
      createdAt: now,
      updatedAt: now,
      lessonId: lessonId,
      position: 0,
      question: 'Question $id',
      answer: 'Answer $id',
      lastResult: last,
      missedCount: 0,
      reviewedAt: reviewedAt,
    );

DateTime at(int day, int hour, [int minute = 0]) => DateTime(2026, 12, day, hour, minute);

void main() {
  group('drafts', () {
    test('an application needs a company and a role, and is tidied', () {
      expect(const ApplicationDraft(company: ' ', role: 'Go developer').isValid, isFalse);
      expect(const ApplicationDraft(company: 'Acme', role: '').isValid, isFalse);
      final long = 'A' * 120;
      final d = ApplicationDraft(
        company: '  $long ',
        role: ' Go developer ',
        link: '  ',
        location: ' Pune ',
        notes: '',
        trackId: ' ',
      ).tidy;
      expect(d.company.length, companyMaxLength);
      expect(d.role, 'Go developer');
      expect(d.link, isNull);
      expect(d.location, 'Pune');
      expect(d.notes, isNull);
      expect(d.trackId, isNull);
      expect(d.stage, AppStage.applied);
    });

    test('a round keeps its time to the minute and a sensible length', () {
      final d = RoundDraft(
        kind: RoundKind.coding,
        at: DateTime(2026, 12, 24, 15, 30, 45),
        durationMin: 2000,
        topics: ' Goroutines ',
        withWhom: '',
      ).tidy;
      expect(d.at, DateTime(2026, 12, 24, 15, 30));
      expect(d.durationMin, 600);
      expect(d.topics, 'Goroutines');
      expect(d.withWhom, isNull);
      expect(const RoundDraft(kind: RoundKind.hr, durationMin: 1).tidy.durationMin, 5);
    });
  });

  group('names and dates', () {
    test('round names read well alone and in a sentence', () {
      expect(roundName(RoundKind.systemDesign), 'System design round');
      expect(roundName(RoundKind.other), 'Interview');
      expect(roundNameInText(RoundKind.technical), 'technical round');
      expect(roundNameInText(RoundKind.hr), 'HR round');
    });

    test('when a round is, and how long until it', () {
      expect(roundWhen(at(23, 15), now), 'Today 3:00 PM');
      expect(roundWhen(at(24, 11, 30), now), 'Tomorrow 11:30 AM');
      expect(roundWhen(at(22, 9), now), 'Yesterday 9:00 AM');
      expect(roundWhen(at(29, 15), now), 'Tue 29 Dec, 3:00 PM');
      expect(roundWhen(DateTime(2027, 1, 5, 9), now), 'Tue 5 Jan 2027, 9:00 AM');

      expect(countdownText(now.add(const Duration(hours: 2, minutes: 14, seconds: 5)), now), 'in 2:14:05');
      expect(countdownText(now.add(const Duration(minutes: 5)), now), 'in 05:00');
      expect(countdownText(now.add(const Duration(hours: 28)), now), 'in 1 day 4h');
      expect(countdownText(now.add(const Duration(hours: 24)), now), 'in 1 day');
      expect(countdownText(now.add(const Duration(days: 3, hours: 2)), now), 'in 3 days');
      expect(countdownText(now.subtract(const Duration(minutes: 1)), now), 'now');

      expect(daysAgo(0), 'today');
      expect(daysAgo(1), 'yesterday');
      expect(daysAgo(5), '5 days ago');
      expect(daysAgo(20), '2 weeks ago');
      expect(daysAgo(90), '3 months ago');
      expect(daysBetween(DateTime(2026, 12, 31, 23), DateTime(2027, 1, 1, 1)), 1);
    });
  });

  group('counts and response rate', () {
    test('every stage is counted, and the groups are right', () {
      final counts = stageCounts([
        app('a', stage: AppStage.applied),
        app('b', stage: AppStage.applied),
        app('c', stage: AppStage.offer),
      ]);
      expect(counts.length, AppStage.values.length);
      expect(counts[AppStage.applied], 2);
      expect(counts[AppStage.offer], 1);
      expect(counts[AppStage.rejected], 0);

      expect(AppStage.wishlist.isActive, isFalse);
      expect(AppStage.applied.isActive, isTrue);
      expect(AppStage.offer.isActive, isTrue);
      expect(AppStage.accepted.isActive, isFalse);
      expect(AppStage.rejected.isActive, isFalse);
      expect(AppStage.accepted.isOffer, isTrue);
      expect(AppStage.interviewing.isOffer, isFalse);
    });

    test('heard back means a later stage, or a round before closing', () {
      final apps = [
        app('wish', stage: AppStage.wishlist),
        app('quiet', stage: AppStage.applied),
        app('called', stage: AppStage.applied),
        app('screen', stage: AppStage.screening),
        app('noReply', stage: AppStage.rejected),
        app('afterRound', stage: AppStage.rejected),
      ];
      final rounds = [
        round('r1', 'called', kind: RoundKind.phone),
        round('r2', 'afterRound', result: RoundResult.failed),
      ];
      final stats = responseStats(apps, rounds);
      expect(stats.sent, 5);
      expect(stats.heard, 3);
      expect(stats.rate, closeTo(0.6, 1e-9));
      expect(responseStats([app('w', stage: AppStage.wishlist)], const []).rate, isNull);
    });
  });

  group('rounds', () {
    final apps = [
      app('acme'),
      app('globex', company: 'Globex'),
      app('closed', stage: AppStage.rejected),
    ];
    final rounds = [
      round('done', 'acme', at: at(23, 8)), // ended at 9 AM
      round('live', 'acme', at: at(23, 9, 30)), // until 10:30
      round('later', 'globex', at: at(23, 15)),
      round('tomorrow', 'globex', at: at(24, 11), kind: RoundKind.hr),
      round('unset', 'globex'),
      round('marked', 'acme', at: at(23, 17), result: RoundResult.passed),
      round('closedApp', 'closed', at: at(23, 16)),
    ];

    test('upcoming rounds are timed, unmarked, open and not over', () {
      expect(upcomingRounds(rounds, apps, now).map((s) => s.round.id), ['live', 'later', 'tomorrow']);
      final next = nextRound(rounds, apps, now)!;
      expect(next.round.id, 'live');
      expect(next.isLive(now), isTrue);
      expect(next.end, at(23, 10, 30));
      expect(nextRound(rounds, apps, at(24, 12)), isNull);
    });

    test('rounds this week run Monday to Sunday', () {
      final week = roundsInWeek([
        round('mon', 'acme', at: at(21, 0)),
        round('sun', 'acme', at: at(27, 23, 59)),
        round('lastSun', 'acme', at: at(20, 23)),
        round('nextMon', 'acme', at: at(28, 0)),
        round('none', 'acme'),
      ], now);
      expect(week.map((r) => r.id), ['mon', 'sun']);
    });

    test('the Today card takes a round today or tomorrow, else one to mark', () {
      expect(roundForToday(rounds, apps, now)!.round.id, 'live');
      expect(roundForToday(rounds, apps, at(23, 18))!.round.id, 'tomorrow');
      // Too far ahead.
      expect(roundForToday([round('far', 'acme', at: at(26, 10))], apps, now), isNull);
      // Over today and not marked yet.
      final ended = [round('morning', 'acme', at: at(23, 8)), round('noon', 'acme', at: at(23, 12))];
      expect(roundForToday(ended, apps, at(23, 18))!.round.id, 'noon');
      expect(
        roundForToday([round('passed', 'acme', at: at(23, 8), result: RoundResult.passed)], apps, at(23, 18)),
        isNull,
      );
    });
  });

  group('stale applications and next steps', () {
    test('open, quiet for two weeks and nothing coming up', () {
      final old = now.subtract(const Duration(days: 20));
      final apps = [
        app('quiet', created: old, applied: '2026-12-03'),
        app('booked', created: old),
        app('fresh', created: now.subtract(const Duration(days: 3))),
        app('closed', created: old, stage: AppStage.rejected),
        app('wish', created: old, stage: AppStage.wishlist),
        app('touched', created: old, updated: now.subtract(const Duration(days: 2))),
      ];
      final rounds = [round('soon', 'booked', at: at(28, 11), created: old)];
      expect(staleApplications(apps, rounds, now).map((a) => a.id), ['quiet', 'wish']);
      expect(lastActivity(apps[5], rounds, now), now.subtract(const Duration(days: 2)));
    });

    test('closed and decided applications say so', () {
      expect(nextStep(app('a', stage: AppStage.accepted), const [], now).text, 'Offer accepted');
      expect(nextStep(app('a', stage: AppStage.withdrawn), const [], now).tone, StepTone.closed);
      final rejected = nextStep(
        app('a', stage: AppStage.rejected),
        [round('1', 'a', at: at(10, 10)), round('2', 'a', at: at(15, 10))],
        now,
      );
      expect(rejected.text, 'Closed after 2 rounds');
    });

    test('a coming round leads', () {
      final a = app('a', stage: AppStage.interviewing);
      final tomorrow = nextStep(a, [round('1', 'a', at: at(24, 15))], now);
      expect(tomorrow.text, 'Technical round tomorrow at 3:00 PM');
      expect(tomorrow.tone, StepTone.soon);
      expect(nextStep(a, [round('1', 'a', at: at(23, 15))], now).text, 'Technical round today at 3:00 PM');
      expect(nextStep(a, [round('1', 'a', at: at(29, 9))], now).text, 'Technical round on Tue 29 Dec at 9:00 AM');
      expect(nextStep(a, [round('1', 'a', at: at(23, 9, 30))], now).text, 'Technical round under way');
    });

    test('rounds that need a time or a result ask for it', () {
      final a = app('a', stage: AppStage.interviewing);
      expect(
        nextStep(a, [round('1', 'a', kind: RoundKind.hr)], now).text,
        'Set a time for the HR round',
      );
      final over = nextStep(a, [round('1', 'a', at: at(22, 15))], now);
      expect(over.text, 'How did the technical round go?');
      expect(over.tone, StepTone.nudge);
      expect(
        nextStep(a, [round('1', 'a', at: at(15, 15), result: RoundResult.waiting)], now).text,
        'No word on the technical round for 8 days · follow up',
      );
      expect(
        nextStep(a, [round('1', 'a', at: at(21, 15), result: RoundResult.waiting)], now).text,
        'Waiting to hear about the technical round',
      );
      expect(
        nextStep(a, [round('1', 'a', at: at(21, 15), result: RoundResult.passed)], now).text,
        'Passed the technical round · ask about the next round',
      );
      expect(
        nextStep(a, [round('1', 'a', at: at(21, 15), result: RoundResult.failed)], now).text,
        'Not through the technical round · close it or ask for feedback',
      );
    });

    test('without rounds, the stage and the wait decide', () {
      expect(nextStep(app('a', stage: AppStage.offer), const [], now).text, 'Offer in hand · decide and reply');
      expect(nextStep(app('a', stage: AppStage.wishlist), const [], now).text, 'Not applied yet');
      expect(
        nextStep(app('a', stage: AppStage.wishlist, created: now.subtract(const Duration(days: 30))), const [], now)
            .text,
        'On your list for 30 days · apply or let it go',
      );
      expect(
        nextStep(app('a', stage: AppStage.interviewing), const [], now).text,
        'Add the next round once it’s set',
      );
      expect(
        nextStep(app('a', created: now, applied: '2026-12-23'), const [], now).text,
        'Applied today · give it a week',
      );
      final tenDays = now.subtract(const Duration(days: 10));
      expect(
        nextStep(app('a', created: tenDays, applied: '2026-12-13'), const [], now).text,
        'No reply in 10 days · a short follow-up helps',
      );
      final twentyDays = now.subtract(const Duration(days: 20));
      final stale = nextStep(app('a', created: twentyDays, applied: '2026-12-03'), const [], now);
      expect(stale.text, 'No reply in 20 days · follow up or close it');
      expect(stale.tone, StepTone.nudge);
      expect(
        nextStep(app('a', stage: AppStage.screening, created: now), const [], now).text,
        'In screening · waiting to hear',
      );
    });

    test('a result points to the next stage', () {
      expect(suggestedStage(AppStage.interviewing, RoundKind.technical, RoundResult.failed), AppStage.rejected);
      expect(suggestedStage(AppStage.interviewing, RoundKind.hr, RoundResult.passed), AppStage.offer);
      expect(suggestedStage(AppStage.applied, RoundKind.phone, RoundResult.passed), AppStage.interviewing);
      expect(suggestedStage(AppStage.screening, RoundKind.hr, RoundResult.passed), AppStage.interviewing);
      expect(suggestedStage(AppStage.interviewing, RoundKind.technical, RoundResult.passed), isNull);
      expect(suggestedStage(AppStage.interviewing, RoundKind.technical, RoundResult.waiting), isNull);
      expect(suggestedStage(AppStage.rejected, RoundKind.hr, RoundResult.passed), isNull);
    });
  });

  group('checklist and reminders', () {
    test('topics split into a checklist, or usual checks by kind', () {
      expect(topicsOf('Goroutines, channels\nREST APIs; goroutines • SQL '), [
        'Goroutines',
        'channels',
        'REST APIs',
        'SQL',
      ]);
      expect(topicsOf(null), isEmpty);
      final r = round('1', 'a', kind: RoundKind.coding, link: 'meet.google.com/abc');
      expect(roundChecklist(r).first, 'Link, camera and mic work');
      expect(roundChecklist(r), contains('Talk through your approach first'));
      expect(roundChecklist(round('2', 'a', kind: RoundKind.hr)), contains('Why this company'));
      final many = round('3', 'a', topics: List.generate(12, (i) => 'Topic $i').join(', '));
      expect(roundChecklist(many).length, 8);
    });

    test('the evening before at 8 PM and an hour before', () {
      final apps = [app('acme')];
      final rounds = [
        round(
          'r1',
          'acme',
          at: at(24, 15),
          topics: 'Goroutines, channels',
          withWhom: 'Priya, engineering manager',
          link: 'meet.google.com/abc',
        ),
        round('r2', 'acme', at: at(23, 15), kind: RoundKind.hr),
        round('r3', 'acme', at: at(23, 10, 30)),
        round('r4', 'acme', at: at(24, 9), result: RoundResult.passed),
      ];
      final reminders = roundReminders(rounds, apps, now);
      expect(reminders.map((r) => r.key), ['iv:r2:hour', 'iv:r1:eve', 'iv:r1:hour']);

      final hr = reminders[0];
      expect(hr.time, ReminderTime.hourBefore);
      expect(hr.at, at(23, 14));
      expect(hr.title, 'In 1 hour: HR round at Acme');
      expect(hr.day, '2026-12-23');

      final eve = reminders[1];
      expect(eve.time, ReminderTime.eveningBefore);
      expect(eve.at, at(23, 20));
      expect(eve.title, 'Tomorrow: Technical round at Acme');
      expect(eve.body, '3:00 PM · Backend engineer\nGo over: Goroutines, channels');
      expect(eve.roundId, 'r1');
      expect(eve.applicationId, 'acme');
      expect(eve.day, '2026-12-24');

      final hour = reminders[2];
      expect(hour.at, at(24, 14));
      expect(
        hour.body,
        '3:00 PM – 4:00 PM · Backend engineer\nWith Priya, engineering manager\nThe join link is in the app',
      );

      // Nothing for a closed application.
      expect(roundReminders(rounds, [app('acme', stage: AppStage.withdrawn)], now), isEmpty);
    });
  });

  group('mock interviews', () {
    test('weak and due cards come first, lessons taking turns', () {
      final cards = [
        card('gotOld', 'l3', last: Recall.gotIt, reviewedAt: DateTime(2026, 11, 1)),
        card('gotNew', 'l3', last: Recall.gotIt, reviewedAt: DateTime(2026, 12, 20)),
        card('never', 'l4'),
        card('due', 'l2'),
        card('shaky', 'l1', last: Recall.shaky),
        card('missed', 'l1', last: Recall.missed),
        card('missedDue', 'l2', last: Recall.missed),
      ];
      Set<String> pick(int n) =>
          pickMockCards(cards, count: n, dueLessonIds: {'l2'}, random: math.Random(1)).map((c) => c.id).toSet();
      expect(pick(1), {'missedDue'});
      expect(pick(3), {'missedDue', 'missed', 'shaky'});
      expect(pick(5), {'missedDue', 'missed', 'shaky', 'due', 'never'});
      expect(pick(6), {'missedDue', 'missed', 'shaky', 'due', 'never', 'gotOld'});
      expect(pick(20).length, cards.length);
      expect(pickMockCards(cards, count: 0), isEmpty);

      final turns = [for (var i = 0; i < 4; i++) card('a$i', 'A'), card('b', 'B')];
      final two = pickMockCards(turns, count: 2, random: math.Random(2)).map((c) => c.lessonId).toSet();
      expect(two, {'A', 'B'});
    });

    test('points, weak lessons and the note', () {
      expect(mockPoints([Recall.gotIt, Recall.shaky, Recall.missed, Recall.gotIt]), 2.5);
      expect(fmtPoints(2.5), '2½');
      expect(fmtPoints(3), '3');
      expect(fmtPoints(0), '0');

      final weak = weakLessons(
        {'c1': Recall.shaky, 'c2': Recall.missed, 'c3': Recall.gotIt, 'c4': Recall.missed, 'c5': Recall.shaky},
        {'c1': 'A', 'c2': 'B', 'c3': 'C', 'c4': 'B', 'c5': 'A'},
      );
      expect(weak.map((w) => w.lessonId), ['B', 'A']);
      expect(weak.first.missed, 2);
      expect(weak.last.shaky, 2);

      expect(
        mockNote('Go Backend', {Recall.gotIt: 6, Recall.shaky: 2, Recall.missed: 2}, ['Channels', 'Slices']),
        'Mock interview on Go Backend: 6 got it, 2 shaky, 2 missed. Go over: Channels, Slices.',
      );
      expect(mockNote('Go Backend', {Recall.gotIt: 5}, const []), 'Mock interview on Go Backend: 5 got it, 0 shaky, 0 missed.');
    });
  });

  group('look and links', () {
    test('a company keeps its colour and shows its first letter', () {
      expect(CompanyAvatar.colorFor('Acme'), CompanyAvatar.colorFor(' acme '));
      expect(CompanyAvatar.initialOf('zenith corp'), 'Z');
      expect(CompanyAvatar.initialOf('  (42) Labs'), '4');
      expect(CompanyAvatar.initialOf('—'), '?');
    });

    test('links are made openable, or refused', () {
      expect(normalizeLink('meet.google.com/abc-defg-hij'), 'https://meet.google.com/abc-defg-hij');
      expect(normalizeLink(' https://zoom.us/j/123 '), 'https://zoom.us/j/123');
      expect(normalizeLink('HTTP://example.com'), 'HTTP://example.com');
      expect(normalizeLink('not a link'), isNull);
      expect(normalizeLink('localhost'), isNull);
      expect(normalizeLink(''), isNull);
      expect(normalizeLink(null), isNull);
    });
  });
}
