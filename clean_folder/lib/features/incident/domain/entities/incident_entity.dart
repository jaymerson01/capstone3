import 'dart:math';

import 'package:community_safety_app/core/utils/departments.dart';

class IncidentEntity {
  final String id;
  final String reporterId;
  final String description;
  final String category;
  final String? photoUrl;
  final String? videoUrl;
  final String status;
  final String? urgencyStatus;
  final DateTime timestamp;
  final double latitude;
  final double longitude;
  final String? resolvedAddress;
  final int upvoteCount;
  final List<String> validatedUserIds;
  final String? areaSector;
  final bool isAnonymous;
  final String? dispatcherNotes;
  final String? reporterName;
  final String? reporterEmail;
  final bool isSynced;
  final DateTime? respondedAt;
  final bool isReportingOnBehalf;
  final String? victimName;
  final String? victimPhone;
  final String? estimatedResponseTime;
  final bool isBlotter;

  /// When an admin last wrote [dispatcherNotes], the comment residents see.
  final DateTime? dispatcherNotesAt;

  /// When the report was marked resolved.
  final DateTime? resolvedAt;

  /// When an admin last moved the report to In progress.
  final DateTime? inProgressAt;

  /// When the barangay closed the report without resolving it (spam or
  /// archived).
  final DateTime? closedAt;

  /// The reporter's 1-5 star rating of the barangay's response, once resolved.
  final int? rating;
  final String? ratingComment;

  /// The tanod or responder an admin assigned, and when.
  final String? assignedResponderId;
  final String? assignedResponderName;
  final DateTime? assignedAt;

  /// Departments this report goes to, when an admin changed them; otherwise
  /// [departments] routes it by category.
  final List<String>? departmentIds;

  /// The assigned responder's progress ('on_the_way', 'on_scene'), notes
  /// and photo. Their live position is kept apart (the report's tracking
  /// record), readable only by the reporter, admins and that responder.
  final String? responderStatus;
  final DateTime? responderStatusAt;
  final String? responderNotes;
  final String? responderPhotoUrl;
  final String? resolutionOutcome;
  final String? responderQuickUpdate;
  final String? responderReleaseReason;

  /// The reporter's phone, from the private contact record (admins and the
  /// assigned responder only).
  final String? reporterPhone;

  /// Whether the barangay has verified the reporter's ID: saved on the
  /// report when filed, and refreshed from the reporter's profile on the
  /// admin desk (null on older reports when the profile isn't loaded).
  final bool? reporterVerified;

  const IncidentEntity({
    required this.id,
    required this.reporterId,
    required this.description,
    required this.category,
    this.photoUrl,
    this.videoUrl,
    required this.status,
    this.urgencyStatus,
    required this.timestamp,
    required this.latitude,
    required this.longitude,
    this.resolvedAddress,
    this.upvoteCount = 0,
    this.validatedUserIds = const [],
    this.areaSector,
    this.isAnonymous = false,
    this.dispatcherNotes,
    this.reporterName,
    this.reporterEmail,
    this.isSynced = true,
    this.respondedAt,
    this.isReportingOnBehalf = false,
    this.victimName,
    this.victimPhone,
    this.estimatedResponseTime,
    this.isBlotter = false,
    this.dispatcherNotesAt,
    this.resolvedAt,
    this.reporterVerified,
    this.inProgressAt,
    this.closedAt,
    this.rating,
    this.ratingComment,
    this.assignedResponderId,
    this.assignedResponderName,
    this.assignedAt,
    this.departmentIds,
    this.responderStatus,
    this.responderStatusAt,
    this.responderNotes,
    this.responderPhotoUrl,
    this.resolutionOutcome,
    this.responderQuickUpdate,
    this.responderReleaseReason,
    this.reporterPhone,
  });

  /// The departments this report goes to.
  List<Department> get departments {
    final chosen = departmentIds?.map(Department.fromId).whereType<Department>().toList();
    return (chosen == null || chosen.isEmpty) ? Department.forCategory(category) : chosen;
  }

  /// From filing until the barangay started responding (In progress).
  Duration? get timeToRespond => inProgressAt?.difference(timestamp);

  /// From filing until the report was resolved.
  Duration? get timeToResolve => resolvedAt?.difference(timestamp);

  /// "45 min" or "2 h 05 min", for response times.
  static String formatDuration(Duration d) {
    final minutes = d.inMinutes;
    if (minutes < 60) return '$minutes min';
    return '${minutes ~/ 60} h ${(minutes % 60).toString().padLeft(2, '0')} min';
  }

  /// The reference residents and the desk quote for this report, e.g.
  /// RQ-261104-AB3XK: the filing date (Philippine time) and the start of the
  /// report's ID, so every app shows the same number without storing one.
  String get ticketNumber {
    if (id.isEmpty) return '';
    final ph = timestamp.toUtc().add(const Duration(hours: 8));
    String two(int n) => n.toString().padLeft(2, '0');
    final code = id.substring(0, id.length < 5 ? id.length : 5).toUpperCase();
    return 'RQ-${two(ph.year % 100)}${two(ph.month)}${two(ph.day)}-$code';
  }

  /// A new report ID, made on the phone so the ticket number is known before
  /// the report reaches the server (or while it waits offline). Same shape as
  /// Firestore's own IDs.
  static String newId([Random? random]) {
    const chars = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789';
    final rng = random ?? Random.secure();
    return List.generate(20, (_) => chars[rng.nextInt(chars.length)]).join();
  }

  /// Physical incidents, which must come with a photo or video.
  static const List<String> evidenceRequiredCategories = [
    'Theft / Robbery',
    'Violence / Physical Fight',
    'Road Accident',
    'Fire Incident',
  ];

  static bool requiresEvidence(String? category) =>
      category != null && evidenceRequiredCategories.contains(category);

  /// Categories a resident may record as a barangay blotter entry.
  static const List<String> blotterCategories = [
    'Violence / Physical Fight',
    'Theft / Robbery',
    'Noise Complaint',
    'Suspicious Activity',
    'Lost Item / Missing Person',
  ];

  static bool isBlotterCategory(String? category) =>
      category != null && blotterCategories.contains(category);

  bool get isSolved {
    final s = status.toLowerCase().replaceAll('_', '').replaceAll(' ', '').trim();
    return s == 'solved' || s == 'resolved';
  }

  bool get isInProgress {
    final s = status.toLowerCase().replaceAll('_', '').replaceAll(' ', '').trim();
    return s == 'inprogress';
  }

  /// Spam or archived: closed by the barangay without a resolution.
  bool get isClosed {
    final s = status.toLowerCase().replaceAll('_', '').replaceAll(' ', '').trim();
    return s == 'spam' || s == 'archived';
  }

  bool get isPending {
    final s = status.toLowerCase().replaceAll('_', '').replaceAll(' ', '').trim();
    return s == 'pending';
  }
}
