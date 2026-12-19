import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:community_safety_app/features/auth/data/models/user_model.dart';
import 'package:community_safety_app/features/restrictions/data/restriction_appeal_repository.dart';

void main() {
  group('UserModel restriction metadata', () {
    test('parses restriction fields from Timestamp and ISO String', () {
      final restrictedAt = DateTime(2026, 12, 10, 9, 30);
      final restrictedUntil = DateTime(2026, 12, 17, 9, 30);

      final fromTimestamp = UserModel.fromMap({
        'email': 'resident@example.com',
        'role': 'resident',
        'isActive': false,
        'restrictionCategory': 'Spam / Prank Reports',
        'restrictionReason': 'Repeated prank fire reports.',
        'restrictedAt': Timestamp.fromDate(restrictedAt),
        'restrictedBy': 'Chief Admin (chief@moonwalk.gov.ph)',
        'restrictedUntil': Timestamp.fromDate(restrictedUntil),
      }, 'u1');

      expect(fromTimestamp.isActive, isFalse);
      expect(fromTimestamp.isRestricted, isTrue);
      expect(fromTimestamp.restrictionCategory, 'Spam / Prank Reports');
      expect(fromTimestamp.restrictionReason, 'Repeated prank fire reports.');
      expect(fromTimestamp.restrictedAt, restrictedAt);
      expect(
        fromTimestamp.restrictedBy,
        'Chief Admin (chief@moonwalk.gov.ph)',
      );
      expect(fromTimestamp.restrictedUntil, restrictedUntil);

      final fromIso = UserModel.fromMap({
        'email': 'resident@example.com',
        'isActive': false,
        'restrictedAt': restrictedAt.toIso8601String(),
        'restrictedUntil': restrictedUntil.toIso8601String(),
      }, 'u2');
      expect(fromIso.restrictedAt, restrictedAt);
      expect(fromIso.restrictedUntil, restrictedUntil);
    });

    test('toMap omits admin-only restriction fields', () {
      final user = UserModel(
        id: 'u1',
        email: 'resident@example.com',
        isActive: false,
        restrictionCategory: 'False Emergency',
        restrictionReason: 'Test reason',
        restrictedAt: DateTime(2026, 12, 1),
        restrictedBy: 'Admin',
        restrictedUntil: DateTime(2026, 12, 8),
      );

      final map = user.toMap();
      expect(map.containsKey('restrictionCategory'), isFalse);
      expect(map.containsKey('restrictionReason'), isFalse);
      expect(map.containsKey('restrictedAt'), isFalse);
      expect(map.containsKey('restrictedBy'), isFalse);
      expect(map.containsKey('restrictedUntil'), isFalse);
    });
  });

  group('RestrictionAppeal.fromMap', () {
    test('parses pending appeal', () {
      final submittedAt = DateTime(2026, 12, 12, 14, 0);
      final appeal = RestrictionAppeal.fromMap('u1', {
        'userName': 'Juan Dela Cruz',
        'userEmail': 'juan@example.com',
        'restrictionCategory': 'Spam / Prank Reports',
        'restrictionReason': 'Two duplicate prank reports.',
        'message': 'My phone was accidentally pocket-dialed while jogging.',
        'status': 'pending',
        'submittedAt': Timestamp.fromDate(submittedAt),
      });

      expect(appeal.uid, 'u1');
      expect(appeal.isPending, isTrue);
      expect(appeal.isApproved, isFalse);
      expect(appeal.isDenied, isFalse);
      expect(appeal.submittedAt, submittedAt);
      expect(appeal.userName, 'Juan Dela Cruz');
    });

    test('parses approved appeal', () {
      final appeal = RestrictionAppeal.fromMap('u2', {
        'message': 'Explained the misunderstanding to barangay hall.',
        'status': 'approved',
        'reviewedBy': 'Super Admin',
        'adminDecisionNotes': 'Verified in person at barangay hall.',
      });

      expect(appeal.isApproved, isTrue);
      expect(appeal.isPending, isFalse);
      expect(appeal.adminDecisionNotes, 'Verified in person at barangay hall.');
    });

    test('parses denied appeal', () {
      final appeal = RestrictionAppeal.fromMap('u3', {
        'message': 'Please unlock my account.',
        'status': 'denied',
        'reviewedBy': 'Super Admin',
        'adminDecisionNotes': 'Three confirmed false reports remain on file.',
      });

      expect(appeal.isDenied, isTrue);
      expect(appeal.isPending, isFalse);
      expect(
        appeal.adminDecisionNotes,
        'Three confirmed false reports remain on file.',
      );
    });
  });
}
