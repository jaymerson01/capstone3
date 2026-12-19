import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:community_safety_app/features/incident/data/repositories/incident_repository_impl.dart';
import 'package:community_safety_app/features/incident/domain/entities/incident_entity.dart';
import 'package:community_safety_app/features/incident/presentation/widgets/incident_status_timeline.dart';
import 'package:community_safety_app/l10n/app_localizations.dart';

final en = lookupAppLocalizations(const Locale('en'));
final fil = lookupAppLocalizations(const Locale('fil'));
final filed = DateTime(2026, 11, 5, 8, 30);

IncidentEntity report({
  String status = 'pending',
  bool synced = true,
  DateTime? inProgressAt,
  DateTime? resolvedAt,
  DateTime? closedAt,
  String? eta,
  String? assignedResponderId,
  String? assignedResponderName,
  DateTime? assignedAt,
  String? responderStatus,
  DateTime? responderStatusAt,
  String? resolutionOutcome,
}) =>
    IncidentEntity(
      id: 'ab3xk9ZqP0',
      reporterId: 'r1',
      description: 'Sunog',
      category: 'Fire Incident',
      status: status,
      timestamp: filed,
      latitude: 14.48,
      longitude: 121.01,
      isSynced: synced,
      inProgressAt: inProgressAt,
      resolvedAt: resolvedAt,
      closedAt: closedAt,
      estimatedResponseTime: eta,
      assignedResponderId: assignedResponderId,
      assignedResponderName: assignedResponderName,
      assignedAt: assignedAt,
      responderStatus: responderStatus,
      responderStatusAt: responderStatusAt,
      resolutionOutcome: resolutionOutcome,
    );

List<String> describe(IncidentEntity incident, AppLocalizations l10n) => [
      for (final s in IncidentStatusTimeline.stagesFor(incident, l10n))
        '${s.state.name}: ${s.label}${s.detail == null ? '' : ' (${s.detail})'}',
    ];

void main() {
  test('pending: received, waiting for the barangay', () {
    expect(describe(report(), fil), [
      'done: Natanggap ang ulat (05/11/2026 08:30)',
      'current: Hinihintay ang barangay',
      'upcoming: Nalutas',
    ]);
  });

  test('in progress: when it started and the ETA', () {
    final incident = report(status: 'in_progress', inProgressAt: DateTime(2026, 11, 5, 8, 42), eta: '10 mins');
    expect(describe(incident, en)[1], startsWith('current: Barangay is responding (Since 05/11/2026 08:42 · '));
    expect(describe(incident, en)[1], contains('10 mins'));
  });

  test('resolved: every stage done with its time', () {
    final incident = report(
      status: 'resolved',
      inProgressAt: DateTime(2026, 11, 5, 8, 42),
      resolvedAt: DateTime(2026, 11, 5, 9, 15),
    );
    expect(describe(incident, fil), [
      'done: Natanggap ang ulat (05/11/2026 08:30)',
      'done: Inaaksyunan ng barangay (05/11/2026 08:42)',
      'done: Nalutas (05/11/2026 09:15)',
    ]);
  });

  test('spam or archived: closed by the barangay', () {
    expect(describe(report(status: 'spam', closedAt: DateTime(2026, 11, 5, 9)), en), [
      'done: Report received (05/11/2026 08:30)',
      'done: Closed by the barangay (05/11/2026 09:00)',
    ]);
  });

  test('saved offline: waiting for internet', () {
    expect(describe(report(synced: false), en).first, 'current: Waiting for internet to send (05/11/2026 08:30)');
  });

  test('status notices are bilingual and carry the ticket number', () {
    final notice = IncidentRepositoryImpl.statusNotice(
      status: 'in_progress',
      ticket: 'RQ-261105-AB3XK',
      category: 'Fire Incident',
      eta: '10 mins',
      notes: 'Papunta na ang tanod',
    );
    expect(notice.title, 'Inaaksyunan na ang ulat mo · Your report is being handled');
    expect(notice.message,
        'Ticket RQ-261105-AB3XK · Fire Incident · ETA: 10 mins · Komento / Comment: Papunta na ang tanod');
    expect(
      IncidentRepositoryImpl.statusNotice(status: 'resolved', ticket: '', category: 'Theft / Robbery').message,
      'Theft / Robbery',
    );
  });

  group('5-stage responder timeline', () {
    test('shows assigned -> on the way -> on the scene -> resolved', () {
      final assigned = report(
        assignedResponderId: 'resp_1',
        assignedResponderName: 'FO1 Cruz',
        assignedAt: DateTime(2026, 11, 5, 8, 35),
      );
      final assignedStages = IncidentStatusTimeline.stagesFor(assigned, en);
      expect(assignedStages.length, 5);
      expect(assignedStages[0].state, TimelineStageState.done);
      expect(assignedStages[1].label, 'Responder assigned');
      expect(assignedStages[1].state, TimelineStageState.done);
      expect(assignedStages[1].detail, contains('FO1 Cruz'));
      expect(assignedStages[2].state, TimelineStageState.upcoming);
      expect(assignedStages[3].state, TimelineStageState.upcoming);
      expect(assignedStages[4].state, TimelineStageState.upcoming);

      final enRoute = report(
        status: 'in_progress',
        assignedResponderId: 'resp_1',
        assignedResponderName: 'FO1 Cruz',
        responderStatus: 'on_the_way',
        eta: '5 mins',
      );
      final enRouteStages = IncidentStatusTimeline.stagesFor(enRoute, en);
      expect(enRouteStages[2].state, TimelineStageState.current);
      expect(enRouteStages[2].detail, contains('5 mins'));

      final onScene = report(
        status: 'in_progress',
        assignedResponderId: 'resp_1',
        assignedResponderName: 'FO1 Cruz',
        responderStatus: 'on_scene',
        responderStatusAt: DateTime(2026, 11, 5, 8, 45),
      );
      final onSceneStages = IncidentStatusTimeline.stagesFor(onScene, en);
      expect(onSceneStages[2].state, TimelineStageState.done);
      expect(onSceneStages[3].state, TimelineStageState.current);

      final done = report(
        status: 'resolved',
        assignedResponderId: 'resp_1',
        assignedResponderName: 'FO1 Cruz',
        resolvedAt: DateTime(2026, 11, 5, 9, 10),
        resolutionOutcome: 'Resolved on Scene',
      );
      final doneStages = IncidentStatusTimeline.stagesFor(done, en);
      expect(doneStages.every((s) => s.state == TimelineStageState.done), isTrue);
      expect(doneStages[4].detail, contains('Resolved on Scene'));
    });
  });
}
