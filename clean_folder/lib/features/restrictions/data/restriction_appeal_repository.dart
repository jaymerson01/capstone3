import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:community_safety_app/features/auth/domain/entities/user_entity.dart';

/// A restricted resident's appeal submitted for Super Admin review.
class RestrictionAppeal {
  const RestrictionAppeal({
    required this.uid,
    required this.status,
    required this.message,
    this.userName,
    this.userEmail,
    this.restrictionCategory,
    this.restrictionReason,
    this.submittedAt,
    this.reviewedAt,
    this.reviewedBy,
    this.adminDecisionNotes,
  });

  final String uid;
  final String? userName;
  final String? userEmail;
  final String? restrictionCategory;
  final String? restrictionReason;
  final String message;

  /// `'pending'`, `'approved'`, or `'denied'`.
  final String status;
  final DateTime? submittedAt;
  final DateTime? reviewedAt;
  final String? reviewedBy;
  final String? adminDecisionNotes;

  bool get isPending => status == 'pending';
  bool get isApproved => status == 'approved';
  bool get isDenied => status == 'denied';

  static DateTime? _parseDate(dynamic value) {
    if (value is Timestamp) return value.toDate();
    if (value is String) return DateTime.tryParse(value);
    return null;
  }

  factory RestrictionAppeal.fromMap(String uid, Map<String, dynamic> data) {
    return RestrictionAppeal(
      uid: uid,
      userName: data['userName'] as String?,
      userEmail: data['userEmail'] as String?,
      restrictionCategory: data['restrictionCategory'] as String?,
      restrictionReason: data['restrictionReason'] as String?,
      message: data['message'] as String? ?? '',
      status: data['status'] as String? ?? 'pending',
      submittedAt: _parseDate(data['submittedAt']),
      reviewedAt: _parseDate(data['reviewedAt']),
      reviewedBy: data['reviewedBy'] as String?,
      adminDecisionNotes: data['adminDecisionNotes'] as String?,
    );
  }
}

/// Manages account restriction metadata on `users/{uid}` and resident appeals
/// in `restriction_appeals/{uid}`.
class RestrictionAppealRepository {
  RestrictionAppealRepository({FirebaseFirestore? firestore})
      : _firestore = firestore ?? FirebaseFirestore.instance;

  final FirebaseFirestore _firestore;

  static const List<String> violationCategories = [
    'Spam / Prank Reports',
    'False Emergency',
    'Abusive / Inappropriate Content',
    'Duplicate / Fake Account',
    'Community Guidelines Violation',
    'Other',
  ];

  CollectionReference<Map<String, dynamic>> get _appeals =>
      _firestore.collection('restriction_appeals');

  CollectionReference<Map<String, dynamic>> get _users =>
      _firestore.collection('users');

  Stream<RestrictionAppeal?> watchMine(String uid) => _appeals
      .doc(uid)
      .snapshots()
      .map((doc) => doc.exists ? RestrictionAppeal.fromMap(doc.id, doc.data()!) : null);

  Stream<List<RestrictionAppeal>> watchAll() => _appeals
      .orderBy('submittedAt', descending: true)
      .snapshots()
      .map((snapshot) => snapshot.docs
          .map((doc) => RestrictionAppeal.fromMap(doc.id, doc.data()))
          .toList());

  Stream<Map<String, RestrictionAppeal>> watchPendingByUid() => _appeals
      .where('status', isEqualTo: 'pending')
      .snapshots()
      .map((snapshot) => {
            for (final doc in snapshot.docs)
              doc.id: RestrictionAppeal.fromMap(doc.id, doc.data()),
          });

  /// Submits or resubmits a restricted resident's appeal. Matches the exact
  /// field schema allowed by `firestore.rules`.
  Future<void> submitAppeal({
    required UserEntity user,
    required String message,
  }) {
    final trimmed = message.trim();
    if (trimmed.length < 10 || trimmed.length > 1000) {
      throw ArgumentError('Appeal message must be between 10 and 1000 characters.');
    }
    return _appeals.doc(user.id).set({
      'uid': user.id,
      'userName': user.displayName ?? user.email,
      'userEmail': user.email,
      'restrictionCategory': user.restrictionCategory ?? 'Policy Violation',
      'restrictionReason': user.restrictionReason ?? '',
      'message': trimmed,
      'status': 'pending',
      'submittedAt': FieldValue.serverTimestamp(),
    });
  }

  /// Super Admin: restricts an account with a structured violation category,
  /// required reason, and optional end date.
  Future<void> restrictUser({
    required String uid,
    required String category,
    required String reason,
    required String adminLabel,
    DateTime? restrictedUntil,
  }) {
    return _users.doc(uid).update({
      'isActive': false,
      'restrictionCategory': category,
      'restrictionReason': reason.trim(),
      'restrictedAt': FieldValue.serverTimestamp(),
      'restrictedBy': adminLabel,
      'restrictedUntil': restrictedUntil != null
          ? Timestamp.fromDate(restrictedUntil)
          : FieldValue.delete(),
    });
  }

  /// Super Admin: reactivates an account and clears restriction metadata.
  Future<void> reactivateUser({required String uid}) {
    return _users.doc(uid).update(_reactivationFields());
  }

  Map<String, dynamic> _reactivationFields() => {
        'isActive': true,
        'restrictionCategory': FieldValue.delete(),
        'restrictionReason': FieldValue.delete(),
        'restrictedAt': FieldValue.delete(),
        'restrictedBy': FieldValue.delete(),
        'restrictedUntil': FieldValue.delete(),
      };

  /// Super Admin: approves an appeal and reactivates the resident in one batch.
  Future<void> approveAppeal({
    required String uid,
    required String adminLabel,
    String? notes,
  }) {
    final batch = _firestore.batch()
      ..update(_users.doc(uid), _reactivationFields())
      ..update(_appeals.doc(uid), {
        'status': 'approved',
        'reviewedAt': FieldValue.serverTimestamp(),
        'reviewedBy': adminLabel,
        'adminDecisionNotes': (notes ?? '').trim(),
      });
    return batch.commit();
  }

  /// Super Admin: denies an appeal with decision notes shown to the resident.
  Future<void> denyAppeal({
    required String uid,
    required String adminLabel,
    required String notes,
  }) {
    return _appeals.doc(uid).update({
      'status': 'denied',
      'reviewedAt': FieldValue.serverTimestamp(),
      'reviewedBy': adminLabel,
      'adminDecisionNotes': notes.trim(),
    });
  }
}
