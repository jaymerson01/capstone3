import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:community_safety_app/core/utils/departments.dart';

/// A responder account (tanod, BFP, PNP, health/rescue) admins can assign.
class Responder {
  const Responder({
    required this.id,
    required this.name,
    this.department,
    this.dutyStatus = 'available',
  });

  final String id;
  final String name;
  final Department? department;
  final String dutyStatus; // 'available', 'busy', 'off_duty'

  bool get isAvailable => dutyStatus == 'available';
  bool get isBusy => dutyStatus == 'busy';
  bool get isOffDuty => dutyStatus == 'off_duty';

  String get dutyLabel => switch (dutyStatus) {
        'busy' => 'Busy',
        'off_duty' => 'Off Duty',
        _ => 'On Duty',
      };

  String get label => department == null ? name : '$name · ${department!.label}';
}

/// The barangay's responder accounts: users with the 'responder' role,
/// created by a super admin in User Management.
class RespondersRemoteDataSource {
  RespondersRemoteDataSource({FirebaseFirestore? firestore})
      : _firestore = firestore ?? FirebaseFirestore.instance;

  final FirebaseFirestore _firestore;

  static int _dutySortRank(String status) => switch (status) {
        'available' => 0,
        'busy' => 1,
        'off_duty' => 2,
        _ => 3,
      };

  /// Active responders, by department, duty availability, then name.
  Stream<List<Responder>> streamResponders() {
    return _firestore.collection('users').where('role', isEqualTo: 'responder').snapshots().map((snapshot) {
      final list = [
        for (final doc in snapshot.docs)
          if (doc.data()['isActive'] != false)
            Responder(
              id: doc.id,
              name: (doc.data()['displayName'] ?? doc.data()['fullName'] ?? doc.data()['email'] ?? '') as String,
              department: Department.fromId(doc.data()['department'] as String?),
              dutyStatus: (doc.data()['dutyStatus'] as String?) ?? 'available',
            ),
      ]..sort((a, b) {
          final byDept = (a.department?.index ?? 99).compareTo(b.department?.index ?? 99);
          if (byDept != 0) return byDept;
          final byDuty = _dutySortRank(a.dutyStatus).compareTo(_dutySortRank(b.dutyStatus));
          if (byDuty != 0) return byDuty;
          return a.name.toLowerCase().compareTo(b.name.toLowerCase());
        });
      return list;
    });
  }
}
