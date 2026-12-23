import '../../domain/alerts.dart';
import '../interviews/interviews_controller.dart';
import '../review/review_controller.dart';
import 'alert_service.dart';

/// What other features add to the alert plan: interview reminders and the
/// weekly review. The app plans with these, and so does the pass a widget or
/// alert button runs while the app is closed.
List<AlertSource> featureAlertSources(InterviewsController interviews, ReviewController reviews) => [
      AlertSource(interviews, (now, settings) => interviewAlerts(interviews.reminders(now), settings, now)),
      AlertSource(
        reviews,
        (now, settings) => reviewAlerts(reviews.doneWeekStarts, settings, now),
        // A snoozed reminder goes once that week is reviewed.
        stale: (a) => a.kind == AlertKind.review && a.day != null && reviews.doneWeekStarts.contains(a.day),
      ),
    ];
