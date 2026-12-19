import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:community_safety_app/core/utils/departments.dart';
import 'package:community_safety_app/core/utils/incident_triage_helper.dart';
import 'package:community_safety_app/core/utils/siren_coverage_helper.dart';
import 'package:community_safety_app/features/incident/data/models/incident_model.dart';
import 'package:community_safety_app/features/incident/domain/entities/incident_entity.dart';
import 'package:community_safety_app/features/notifications/data/datasources/notification_service.dart';

/// Responder progress on a report, after Accept.
abstract final class ResponderStatus {
  static const onTheWay = 'on_the_way';
  static const onScene = 'on_scene';
}

/// What the responder portal reads and writes. firestore.rules lets a
/// responder change only the reports assigned to them (or accept an
/// unassigned one of their department), and only these fields.
class ResponderRepository {
  ResponderRepository({FirebaseFirestore? firestore, NotificationService? notifications})
      : _firestore = firestore ?? FirebaseFirestore.instance,
        _notifications = notifications ?? NotificationService();

  final FirebaseFirestore _firestore;
  final NotificationService _notifications;

  static const List<String> resolutionOutcomes = [
    'Resolved on Scene',
    'Referred to Barangay Hall / Lupon',
    'Transferred to Hospital',
    'False Alarm / Unfounded',
  ];

  static const List<String> quickUpdatePresets = [
    '5 mins away',
    'Heavy traffic — delayed',
    'Need exact landmark',
  ];

  static const List<String> dutyStatuses = [
    'available',
    'busy',
    'off_duty',
  ];

  CollectionReference<Map<String, dynamic>> get _incidents => _firestore.collection('incidents');

  /// Active emergency sirens for situational awareness banner.
  Stream<List<Map<String, dynamic>>> streamActiveSirens() {
    return _firestore
        .collection('broadcasts')
        .where('isActive', isEqualTo: true)
        .snapshots()
        .map((snap) => [for (final doc in snap.docs) {'id': doc.id, ...doc.data()}]);
  }

  /// Watches a responder's live duty status (`available`, `busy`, `off_duty`).
  Stream<String> watchDutyStatus(String uid) {
    return _firestore
        .collection('users')
        .doc(uid)
        .snapshots()
        .map((doc) => (doc.data()?['dutyStatus'] as String?) ?? 'available');
  }

  /// Updates a responder's duty status on their own `users/{uid}` profile.
  Future<void> setDutyStatus(String uid, String dutyStatus) {
    return _firestore.collection('users').doc(uid).update({
      'dutyStatus': dutyStatus,
      'dutyUpdatedAt': FieldValue.serverTimestamp(),
    });
  }

  /// Sorts a department queue: unassigned first, urgency descending, optional
  /// distance ascending, then newest report first.
  static List<IncidentModel> sortQueue(
    List<IncidentModel> queue, {
    double? responderLat,
    double? responderLng,
  }) {
    final hasGps = responderLat != null && responderLng != null;
    final sorted = List<IncidentModel>.from(queue);
    sorted.sort((a, b) {
      final aUnassigned = a.assignedResponderId == null ? 0 : 1;
      final bUnassigned = b.assignedResponderId == null ? 0 : 1;
      if (aUnassigned != bUnassigned) return aUnassigned.compareTo(bUnassigned);

      final ua = IncidentTriageHelper.getUrgencyWeight(a.urgencyStatus);
      final ub = IncidentTriageHelper.getUrgencyWeight(b.urgencyStatus);
      if (ua != ub) return ub.compareTo(ua);

      if (hasGps) {
        final da = SirenCoverageHelper.haversineMeters(
            responderLat, responderLng, a.latitude, a.longitude);
        final db = SirenCoverageHelper.haversineMeters(
            responderLat, responderLng, b.latitude, b.longitude);
        final cmp = da.compareTo(db);
        if (cmp != 0) return cmp;
      }

      return b.timestamp.compareTo(a.timestamp);
    });
    return sorted;
  }

  /// The department's open reports plus everything assigned to [uid] (so
  /// their resolved ones stay listed), newest first.
  Stream<List<IncidentModel>> streamReports(Department department, String uid) {
    return _incidents
        .where('status', whereIn: const ['pending', 'in_progress', 'resolved'])
        .snapshots()
        .map((snapshot) => reportsFor(
              snapshot.docs.map(IncidentModel.fromFirestore).toList(),
              department,
              uid,
            ));
  }

  /// Which reports a responder of [department] sees.
  @visibleForTesting
  static List<IncidentModel> reportsFor(List<IncidentModel> all, Department department, String uid) {
    final mine = all.where((i) {
      if (i.assignedResponderId == uid) return true;
      if (i.isSolved) return false;
      return i.departments.contains(department);
    }).toList()
      ..sort((a, b) => b.timestamp.compareTo(a.timestamp));
    return mine;
  }

  /// One report, live; null once it's deleted.
  Stream<IncidentModel?> watchReport(String incidentId) {
    return _incidents.doc(incidentId).snapshots().map((doc) => doc.exists ? IncidentModel.fromFirestore(doc) : null);
  }

  /// The reporter's name, email and phone. Readable only once the report is
  /// assigned to this responder.
  Future<Map<String, dynamic>?> contactFor(String incidentId) async {
    final doc = await _incidents
        .doc(incidentId)
        .collection(IncidentModel.confidentialCollection)
        .doc(IncidentModel.confidentialDocId)
        .get();
    return doc.data();
  }

  /// Takes an unassigned report. Fails if someone else took it first.
  Future<void> accept(IncidentEntity report, {required String uid, required String name}) async {
    final ref = _incidents.doc(report.id);
    await _firestore.runTransaction((tx) async {
      final current = await tx.get(ref);
      final taken = current.data()?['assignedResponderId'];
      if (taken != null && taken != uid) throw StateError('already-assigned');
      tx.update(ref, {
        'assignedResponderId': uid,
        'assignedResponderName': name,
        'assignedAt': FieldValue.serverTimestamp(),
      });
    });
    await _notifyReporter(
      report,
      'May tumanggap ng ulat mo · Responder accepted your report',
      name,
    );
    await _notifyAdmins(report, '$name accepted ${report.ticketNumber}');
  }

  /// On the way or on the scene: the report goes In progress if it wasn't.
  Future<void> setProgress(IncidentEntity report, String responderStatus, {required String name}) async {
    await _incidents.doc(report.id).update({
      'responderStatus': responderStatus,
      'responderStatusAt': FieldValue.serverTimestamp(),
      if (!report.isInProgress) ...{
        'status': 'in_progress',
        'inProgressAt': FieldValue.serverTimestamp(),
        'respondedAt': FieldValue.serverTimestamp(),
      },
      'updatedAt': FieldValue.serverTimestamp(),
    });
    final onTheWay = responderStatus == ResponderStatus.onTheWay;
    // The live position is only for the trip there.
    if (!onTheWay) await stopSharing(report.id);
    await _notifyReporter(
      report,
      onTheWay
          ? 'Papunta na ang responder · A responder is on the way'
          : 'Nasa lugar na ang responder · The responder is on the scene',
      name,
    );
    await _notifyAdmins(report, '$name is ${onTheWay ? 'on the way to' : 'on the scene of'} ${report.ticketNumber}');
  }

  /// Marks the report resolved, with what was done and optional outcome tag.
  Future<void> resolve(
    IncidentEntity report, {
    required String name,
    String? notes,
    String? resolutionOutcome,
  }) async {
    final cleanOutcome = resolutionOutcome?.trim();
    await _incidents.doc(report.id).update({
      'status': 'resolved',
      'resolvedAt': FieldValue.serverTimestamp(),
      'respondedAt': FieldValue.serverTimestamp(),
      if (notes != null && notes.trim().isNotEmpty) 'responderNotes': notes.trim(),
      if (cleanOutcome != null && cleanOutcome.isNotEmpty)
        'resolutionOutcome': cleanOutcome,
      'updatedAt': FieldValue.serverTimestamp(),
    });
    await stopSharing(report.id);
    await _notifyReporter(report, 'Nalutas na ang ulat mo · Your report is resolved', name);
    await _notifyAdmins(
      report,
      '$name resolved ${report.ticketNumber}'
      '${cleanOutcome != null && cleanOutcome.isNotEmpty ? ' ($cleanOutcome)' : ''}',
    );
  }

  /// Returns an accepted report to the department queue with a reason so it
  /// never gets stranded if a responder cannot proceed.
  Future<void> releaseToQueue(
    IncidentEntity report, {
    required String name,
    required String reason,
  }) async {
    final cleanReason = reason.trim();
    await _incidents.doc(report.id).update({
      'assignedResponderId': null,
      'assignedResponderName': null,
      'assignedAt': null,
      'responderStatus': null,
      'responderStatusAt': null,
      'responderReleaseReason': cleanReason,
      'updatedAt': FieldValue.serverTimestamp(),
    });
    await stopSharing(report.id);
    await _notifyAdmins(
      report,
      '$name released ${report.ticketNumber} back to queue: $cleanReason',
    );
  }

  /// Requests assistance from another department (additive only, matching rules).
  Future<void> requestBackup(
    IncidentEntity report, {
    required Department backupDept,
    required String name,
  }) async {
    final existingIds = report.departments.map((d) => d.id).toSet();
    final merged = [
      for (final d in Department.values)
        if (existingIds.contains(d.id) || d == backupDept) d.id,
    ];
    await _incidents.doc(report.id).update({
      'departments': merged,
      'updatedAt': FieldValue.serverTimestamp(),
    });
    await _notifyAdmins(
      report,
      '$name requested ${backupDept.label} backup for ${report.ticketNumber}',
    );
  }

  /// Sends a one-tap en-route status update to both the reporter and admin desk.
  Future<void> sendQuickUpdate(
    IncidentEntity report, {
    required String updateText,
    required String name,
  }) async {
    final clean = updateText.trim();
    await _incidents.doc(report.id).update({
      'responderQuickUpdate': clean,
      'responderQuickUpdateAt': FieldValue.serverTimestamp(),
      'updatedAt': FieldValue.serverTimestamp(),
    });
    await _notifyReporter(report, 'Update mula sa responder: $clean', name);
    await _notifyAdmins(report, '$name (${report.ticketNumber}): $clean');
  }

  Future<void> saveNotes(String incidentId, String notes) =>
      _incidents.doc(incidentId).update({'responderNotes': notes.trim()});

  Future<void> savePhoto(String incidentId, String url) =>
      _incidents.doc(incidentId).update({'responderPhotoUrl': url});

  /// Where a report's live responder position is kept, apart from the report
  /// so only the reporter, admins and the assigned responder can read it.
  DocumentReference<Map<String, dynamic>> _tracking(String incidentId) =>
      _incidents.doc(incidentId).collection('tracking').doc('responder');

  /// The responder's position while on the way.
  Future<void> shareLocation(String incidentId, double latitude, double longitude, {required String name}) {
    return _tracking(incidentId).set({
      'lat': latitude,
      'lng': longitude,
      'name': name,
      'at': FieldValue.serverTimestamp(),
    });
  }

  Future<void> stopSharing(String incidentId) async {
    try {
      await _tracking(incidentId).delete();
    } catch (e) {
      debugPrint('[Responder] Clearing the shared location failed: $e');
    }
  }

  Future<void> _notifyReporter(IncidentEntity report, String title, String name) async {
    if (report.reporterId.isEmpty) return;
    await _notifications.sendNotification(
      recipientId: report.reporterId,
      title: title,
      message: 'Ticket ${report.ticketNumber} · $name',
      type: 'status_change',
      incidentId: report.id,
    );
  }

  Future<void> _notifyAdmins(IncidentEntity report, String message) {
    return _notifications.sendNotification(
      recipientId: 'admin',
      title: 'Responder update',
      message: message,
      type: 'responder_update',
      incidentId: report.id,
    );
  }
}
