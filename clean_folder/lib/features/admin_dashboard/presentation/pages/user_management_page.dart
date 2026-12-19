import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:community_safety_app/features/auth/data/models/user_model.dart';
import 'package:community_safety_app/features/auth/domain/entities/user_entity.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:community_safety_app/features/incident/presentation/bloc/incident_bloc.dart';
import 'package:community_safety_app/features/incident/presentation/bloc/incident_state.dart';
import 'package:community_safety_app/core/services/injection_container.dart';
import 'package:community_safety_app/features/admin_dashboard/data/datasources/audit_log_remote_data_source.dart';
import 'package:community_safety_app/features/admin_dashboard/data/datasources/admin_accounts_remote_data_source.dart';
import 'package:community_safety_app/features/auth/presentation/bloc/auth_bloc.dart';
import 'package:community_safety_app/features/auth/presentation/bloc/auth_state.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:community_safety_app/core/config/app_config.dart';
import 'package:community_safety_app/core/theme/admin_colors.dart';
import 'package:community_safety_app/features/admin_dashboard/presentation/widgets/admin_header_parts.dart';
import 'package:community_safety_app/features/admin_dashboard/presentation/widgets/admin_ui.dart';
import 'package:community_safety_app/core/utils/departments.dart';
import 'package:community_safety_app/features/verification/data/verification_repository.dart';
import 'package:community_safety_app/features/restrictions/data/restriction_appeal_repository.dart';
import 'package:community_safety_app/features/notifications/data/datasources/notification_service.dart';
import 'package:intl/intl.dart';
import 'dart:async';

class UserManagementPage extends StatefulWidget {
  const UserManagementPage({super.key});

  @override
  State<UserManagementPage> createState() => _UserManagementPageState();
}

class _UserManagementPageState extends State<UserManagementPage> {
  String _searchQuery = "";
  String _statusFilter = "All"; // "All", "Active", "Suspended"
  String _roleFilter = "All"; // "All", "resident", "admin"

  // Residents waiting for an admin to check their ID, by uid.
  final VerificationRepository _verification = VerificationRepository();
  StreamSubscription<Map<String, VerificationRequest>>? _pendingSubscription;
  Map<String, VerificationRequest> _pendingIds = const {};

  // Pending restriction appeals submitted by suspended residents, by uid.
  final RestrictionAppealRepository _restrictions =
      RestrictionAppealRepository();
  StreamSubscription<Map<String, RestrictionAppeal>>? _appealsSubscription;
  Map<String, RestrictionAppeal> _pendingAppeals = const {};

  @override
  void initState() {
    super.initState();
    _pendingSubscription = _verification.watchPending().listen(
      (pending) {
        if (mounted) setState(() => _pendingIds = pending);
      },
      onError: (Object e) => debugPrint('[UserManagement] ID requests unavailable: $e'),
    );
    _appealsSubscription = _restrictions.watchPendingByUid().listen(
      (appeals) {
        if (mounted) setState(() => _pendingAppeals = appeals);
      },
      onError: (Object e) => debugPrint('[UserManagement] Appeals unavailable: $e'),
    );
  }

  @override
  void dispose() {
    _pendingSubscription?.cancel();
    _appealsSubscription?.cancel();
    super.dispose();
  }

  /// Super admins create admin accounts and reset two-step verification.
  bool _isSuperAdmin(BuildContext context) {
    final state = context.watch<AuthBloc>().state;
    return state is Authenticated && state.user.isSuperAdmin;
  }

  @override
  Widget build(BuildContext context) {
    final bool iAmSuperAdmin = _isSuperAdmin(context);
    return Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // On very short screens the title and filters scroll on their
          // own, so the citizen table always keeps some room.
          ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(context).height * 0.45,
            ),
            child: SingleChildScrollView(
              primary: false,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // ── Title & Header ─────────────────────────────────────
                  AdminPageTitle(
                    title: "Citizen Directory & User Management",
                    subtitle:
                        "Registered Barangay Moonwalk residents, emergency contact dossiers, and moderation",
                    trailing: [
                      if (iAmSuperAdmin)
                        AdminButton(
                          label: _pendingAppeals.isNotEmpty
                              ? "Appeals (${_pendingAppeals.length})"
                              : "Appeals Queue",
                          icon: Icons.gavel_rounded,
                          style: _pendingAppeals.isNotEmpty
                              ? AdminButtonStyle.cyan
                              : AdminButtonStyle.slate,
                          onPressed: () => _showAppealsQueueDialog(context),
                        )
                      else
                        const AdminPill(
                          label: "Dispatch Admin · View & Verify Only",
                          tone: AdminTone.blue,
                          icon: Icons.shield_outlined,
                        ),
                    ],
                  ),
                  const SizedBox(height: 20),

                  // ── Search & Filter Controls ───────────────────────────
                  // One row on wide screens, stacked on narrow ones. The
                  // children keep their places, so typed search text
                  // survives a resize.
                  LayoutBuilder(
                    builder: (_, constraints) {
                      final bool wide = constraints.maxWidth >= 900;
                      return Flex(
                        direction: wide ? Axis.horizontal : Axis.vertical,
                        crossAxisAlignment: wide
                            ? CrossAxisAlignment.center
                            : CrossAxisAlignment.start,
                        children: [
                          // Status Filter
                          SingleChildScrollView(
                            scrollDirection: Axis.horizontal,
                            child: AdminSegmented<String>(
                              segments: const [
                                ("All", "All Statuses"),
                                ("Active", "Active Accounts"),
                                ("Suspended", "Suspended Accounts"),
                              ],
                              value: _statusFilter,
                              onChanged: (val) =>
                                  setState(() => _statusFilter = val),
                            ),
                          ),
                          const SizedBox(width: 12, height: 12),
                          Flexible(
                            flex: wide ? 1 : 0,
                            child: AdminSearchField(
                              hint:
                                  "Search by citizen name, email, phone, sector...",
                              onChanged: (val) =>
                                  setState(() => _searchQuery = val),
                            ),
                          ),
                          const SizedBox(width: 12, height: 12),

                          // Role Filter
                          AdminSelect<String>(
                            value: _roleFilter,
                            accent: _roleFilter != "All",
                            items: const [
                              ("All", "All Roles"),
                              ("resident", "Residents Only"),
                              ("admin", "Admins Only"),
                              if (AppConfig.enableResponderPortal)
                                ("responder", "Responders Only"),
                            ],
                            onChanged: (val) =>
                                setState(() => _roleFilter = val),
                          ),
                          if (iAmSuperAdmin) ...[
                            const SizedBox(width: 12, height: 12),
                            AdminButton(
                              label: "Add account",
                              icon: Icons.person_add_alt_1_rounded,
                              onPressed: () => _showAddAdminDialog(context),
                            ),
                          ],
                        ],
                      );
                    },
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 20),

          // ── Realtime Citizen Stream Table ──────────────────────────
          Expanded(
            child: StreamBuilder<QuerySnapshot>(
              stream: FirebaseFirestore.instance
                  .collection('users')
                  .snapshots(),
              builder: (context, snapshot) {
                if (snapshot.hasError) {
                  return Center(
                    child: Text(
                      "Error loading users: ${snapshot.error}",
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: AdminColors.dangerText,
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  );
                }

                if (!snapshot.hasData) {
                  return const Center(
                    child: CircularProgressIndicator(
                      color: AdminColors.cyan,
                    ),
                  );
                }

                final List<UserEntity> users = snapshot.data!.docs.map((doc) {
                  return UserModel.fromFirestore(doc);
                }).toList();

                // Client filter
                final filteredUsers = users.where((u) {
                  final q = _searchQuery.toLowerCase();
                  final matchesSearch = (u.displayName ?? '')
                          .toLowerCase()
                          .contains(q) ||
                      u.email.toLowerCase().contains(q) ||
                      (u.phoneNumber ?? '').toLowerCase().contains(q) ||
                      (u.barangayArea ?? '').toLowerCase().contains(q) ||
                      (u.address ?? '').toLowerCase().contains(q) ||
                      u.id.toLowerCase().contains(q);

                  final matchesStatus = _statusFilter == "All" ||
                      (_statusFilter == "Active" && u.isActive) ||
                      (_statusFilter == "Suspended" && !u.isActive);

                  final matchesRole = _roleFilter == "All" ||
                      u.role.toLowerCase() == _roleFilter.toLowerCase();

                  return matchesSearch && matchesStatus && matchesRole;
                }).toList();

                return Align(
                  alignment: Alignment.topCenter,
                  child: AdminPanel(
                    padding: EdgeInsets.zero,
                    child: filteredUsers.isEmpty
                        ? const SingleChildScrollView(
                            primary: false,
                            child: SizedBox(
                              width: double.infinity,
                              child: AdminEmptyState(
                                icon: Icons.person_search_outlined,
                                title: "No citizen accounts match the criteria",
                              ),
                            ),
                          )
                        : _ScrollingTable(
                            child: DataTable(
                              headingRowHeight: 46,
                              headingRowColor: WidgetStateProperty.all(
                                Colors.transparent,
                              ),
                              dataRowColor: WidgetStateProperty.resolveWith(
                                (states) => states.contains(WidgetState.hovered)
                                    ? AdminTable.hoverRow
                                    : Colors.transparent,
                              ),
                              dataRowMinHeight: 64,
                              dataRowMaxHeight: 76,
                              dividerThickness: 1,
                              horizontalMargin: 18,
                              columnSpacing: 22,
                              headingTextStyle: AdminTable.header,
                              dataTextStyle: AdminTable.cell,
                              columns: [
                                DataColumn(
                                  label: Text(
                                    "Citizen Name".toUpperCase(),
                                    style: AdminTable.header,
                                  ),
                                ),
                                DataColumn(
                                  label: Text(
                                    "Contact Info".toUpperCase(),
                                    style: AdminTable.header,
                                  ),
                                ),
                                DataColumn(
                                  label: Text(
                                    "Barangay Sector / Address".toUpperCase(),
                                    style: AdminTable.header,
                                  ),
                                ),
                                DataColumn(
                                  label: Text(
                                    "Role".toUpperCase(),
                                    style: AdminTable.header,
                                  ),
                                ),
                                DataColumn(
                                  label: Text(
                                    "Status".toUpperCase(),
                                    style: AdminTable.header,
                                  ),
                                ),
                                DataColumn(
                                  label: Text(
                                    "Verification".toUpperCase(),
                                    style: AdminTable.header,
                                  ),
                                ),
                                DataColumn(
                                  label: Text(
                                    "Actions".toUpperCase(),
                                    style: AdminTable.header,
                                  ),
                                ),
                              ],
                              rows: filteredUsers.map((user) {
                                final bool isActive = user.isActive;
                                final AdminTone statusTone = isActive
                                    ? AdminTone.green
                                    : AdminTone.red;

                                // Suspended accounts read a little dimmer.
                                Widget dim(Widget cell) => isActive
                                    ? cell
                                    : Opacity(opacity: 0.8, child: cell);

                                return DataRow(
                                  cells: [
                                    // Name + Avatar
                                    DataCell(
                                      dim(
                                        Row(
                                          children: [
                                            Tooltip(
                                              message: (user.photoUrl != null &&
                                                      user.photoUrl!.isNotEmpty)
                                                  ? "Click to view full photo"
                                                  : (user.displayName ?? "Citizen"),
                                              child: InkWell(
                                                onTap: (user.photoUrl != null &&
                                                        user.photoUrl!.isNotEmpty)
                                                    ? () => _showEnlargedPhotoDialog(
                                                        context, user)
                                                    : null,
                                                customBorder:
                                                    const CircleBorder(),
                                                child: AdminAvatar(
                                                  initial: (user.displayName !=
                                                              null &&
                                                          user.displayName!
                                                              .isNotEmpty)
                                                      ? user.displayName![0]
                                                          .toUpperCase()
                                                      : 'U',
                                                  photoUrl: user.photoUrl,
                                                  size: 38,
                                                ),
                                              ),
                                            ),
                                            const SizedBox(width: 10),
                                            Column(
                                              mainAxisAlignment:
                                                  MainAxisAlignment.center,
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.start,
                                              children: [
                                                ConstrainedBox(
                                                  constraints:
                                                      const BoxConstraints(
                                                    maxWidth: 190,
                                                  ),
                                                  child: Text(
                                                    user.displayName ??
                                                        "Unnamed Citizen",
                                                    maxLines: 1,
                                                    overflow:
                                                        TextOverflow.ellipsis,
                                                    style:
                                                        AdminTable.cellStrong,
                                                  ),
                                                ),
                                                const SizedBox(height: 2),
                                                Text(
                                                  "ID: ${user.id.length > 8 ? user.id.substring(0, 8) : user.id}",
                                                  style: const TextStyle(
                                                    color: AdminColors.textHint,
                                                    fontSize: 11,
                                                    fontWeight: FontWeight.w500,
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                    // Contact (Email + Phone)
                                    DataCell(
                                      dim(
                                        Column(
                                          mainAxisAlignment:
                                              MainAxisAlignment.center,
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            ConstrainedBox(
                                              constraints:
                                                  const BoxConstraints(
                                                maxWidth: 220,
                                              ),
                                              child: Text(
                                                user.email,
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: AdminTable.cellMuted,
                                              ),
                                            ),
                                            if (user.phoneNumber != null &&
                                                user.phoneNumber!.isNotEmpty)
                                              Padding(
                                                padding: const EdgeInsets.only(
                                                  top: 2,
                                                ),
                                                child: Text(
                                                  user.phoneNumber!,
                                                  style: const TextStyle(
                                                    color:
                                                        AdminColors.textLight,
                                                    fontSize: 12,
                                                    fontWeight: FontWeight.w500,
                                                  ),
                                                ),
                                              ),
                                          ],
                                        ),
                                      ),
                                    ),
                                    // Sector / Address
                                    DataCell(
                                      dim(
                                        SizedBox(
                                          width: 160,
                                          child: Text(
                                            user.barangayArea ??
                                                user.address ??
                                                "Barangay Moonwalk",
                                            style: AdminTable.cell,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                        ),
                                      ),
                                    ),
                                    // Role Badge (Read-Only)
                                    DataCell(
                                      dim(
                                        Column(
                                          mainAxisAlignment:
                                              MainAxisAlignment.center,
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            AdminPill(
                                              label: user.isSuperAdmin
                                                  ? "Super Admin"
                                                  : user.isAdmin
                                                      ? "Dispatch Admin"
                                                      : user.isResponder
                                                          ? "Responder · ${Department.fromId(user.department)?.label ?? 'No department'}"
                                                          : "Citizen Resident",
                                              tone: user.isSuperAdmin
                                                  ? AdminTone.violet
                                                  : user.isAdmin
                                                      ? AdminTone.blue
                                                      : user.isResponder
                                                          ? AdminTone.orange
                                                          : AdminTone.slate,
                                            ),
                                            // Two-step sign-in (MFA) status.
                                            if (user.isAdmin)
                                              Padding(
                                                padding: const EdgeInsets.only(top: 4),
                                                child: Text(
                                                  user.mfaEnabled
                                                      ? "2-step: On"
                                                      : "2-step: Not set up",
                                                  style: TextStyle(
                                                    fontSize: 11.5,
                                                    fontWeight: FontWeight.w700,
                                                    color: user.mfaEnabled
                                                        ? AdminColors.cyanSoft
                                                        : AdminColors.pendingText,
                                                  ),
                                                ),
                                              ),
                                          ],
                                        ),
                                      ),
                                    ),
                                    // Status Badge
                                    DataCell(
                                      dim(
                                        AdminPill(
                                          label: (isActive ? "Active" : "Suspended")
                                              .toUpperCase(),
                                          tone: statusTone,
                                        ),
                                      ),
                                    ),
                                    // Verification Badge
                                    DataCell(
                                      dim(
                                        Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Icon(
                                              user.isVerified
                                                  ? Icons.verified_rounded
                                                  : Icons.pending_outlined,
                                              size: 15,
                                              color: user.isVerified
                                                  ? AdminColors.cyanSoft
                                                  : AdminColors.pendingText,
                                            ),
                                            const SizedBox(width: 5),
                                            Text(
                                              user.isVerified
                                                  ? "Verified"
                                                  : _pendingIds.containsKey(user.id)
                                                      ? "ID submitted"
                                                      : "Unverified",
                                              style: TextStyle(
                                                fontSize: 12.5,
                                                color: user.isVerified
                                                    ? AdminColors.cyanSoft
                                                    : AdminColors.pendingText,
                                                fontWeight: FontWeight.w700,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                    // Actions
                                    DataCell(
                                      dim(
                                        Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            // View Citizen Dossier Modal
                                            AdminIconAction(
                                              icon: Icons.badge_outlined,
                                              tooltip:
                                                  "View Citizen Emergency Dossier",
                                              onPressed: () =>
                                                  _showCitizenDossier(
                                                context,
                                                user,
                                              ),
                                            ),
                                            if (iAmSuperAdmin &&
                                                user.id !=
                                                    FirebaseAuth.instance
                                                        .currentUser?.uid) ...[
                                              const SizedBox(width: 6),
                                              // Suspend / Reactivate Account Toggle (Super Admin only)
                                              AdminIconAction(
                                                icon: isActive
                                                    ? Icons.block_flipped
                                                    : Icons.check_circle_outline,
                                                tone: isActive
                                                    ? AdminTone.red
                                                    : AdminTone.green,
                                                tooltip: isActive
                                                    ? "Suspend Account (Spam / Fake Reports)"
                                                    : "Reactivate Account",
                                                onPressed: () =>
                                                    _toggleUserActiveStatus(
                                                  context,
                                                  user,
                                                ),
                                              ),
                                            ],
                                            if (iAmSuperAdmin &&
                                                _pendingAppeals
                                                    .containsKey(user.id)) ...[
                                              const SizedBox(width: 6),
                                              AdminIconAction(
                                                icon: Icons.gavel_rounded,
                                                tone: AdminTone.yellow,
                                                tooltip:
                                                    "Review Restriction Appeal",
                                                onPressed: () => _reviewAppeal(
                                                  context,
                                                  user,
                                                  _pendingAppeals[user.id]!,
                                                ),
                                              ),
                                            ],
                                            if (_pendingIds.containsKey(user.id)) ...[
                                              const SizedBox(width: 6),
                                              AdminIconAction(
                                                icon: Icons.badge_rounded,
                                                tone: AdminTone.yellow,
                                                tooltip: "Review the ID they sent",
                                                onPressed: () => _reviewId(context, user, _pendingIds[user.id]!),
                                              ),
                                            ],
                                            if (!user.isAdmin &&
                                                !user.isResponder) ...[
                                              const SizedBox(width: 6),
                                              // Verify Resident Toggle
                                              AdminIconAction(
                                                icon: user.isVerified
                                                    ? Icons.verified
                                                    : Icons.verified_outlined,
                                                tone: AdminTone.cyan,
                                                tooltip: user.isVerified
                                                    ? "Revoke Barangay Residency Verification"
                                                    : "Verify Barangay Residency",
                                                onPressed: () =>
                                                    _toggleUserVerification(
                                                  context,
                                                  user,
                                                ),
                                              ),
                                            ],
                                            if (iAmSuperAdmin &&
                                                AppConfig.enableResponderPortal &&
                                                user.isResponder) ...[
                                              const SizedBox(width: 6),
                                              AdminIconAction(
                                                icon: Icons.swap_horiz_rounded,
                                                tone: AdminTone.orange,
                                                tooltip:
                                                    "Change Responder Department",
                                                onPressed: () =>
                                                    _showChangeDepartmentDialog(
                                                  context,
                                                  user,
                                                ),
                                              ),
                                            ],
                                            if (iAmSuperAdmin &&
                                                user.isAdmin &&
                                                user.mfaEnabled) ...[
                                              const SizedBox(width: 6),
                                              AdminIconAction(
                                                icon: Icons.phonelink_erase_rounded,
                                                tone: AdminTone.orange,
                                                tooltip:
                                                    "Reset two-step verification (lost phone)",
                                                onPressed: () =>
                                                    _resetAdminMfa(context, user),
                                              ),
                                            ],
                                          ],
                                        ),
                                      ),
                                    ),
                                  ],
                                );
                              }).toList(),
                            ),
                          ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  // ── Citizen Dossier Modal (Emergency Contact Details) ──────────────────
  void _showCitizenDossier(BuildContext context, UserEntity user) {
    showDialog(
      context: context,
      builder: (ctx) {
        // Count submitted reports from IncidentBloc
        int citizenReportsCount = 0;
        final incidentState = context.read<IncidentBloc>().state;
        if (incidentState is IncidentLoaded) {
          citizenReportsCount = incidentState.incidents
              .where((i) => i.reporterId == user.id)
              .length;
        }

        return AdminDialog(
          title: user.displayName ?? "Citizen Resident",
          subtitle: "UID: ${user.id}",
          maxWidth: 520,
          onClose: () => Navigator.pop(ctx),
          actions: [
            AdminButton(
              label: "Close Dossier",
              style: AdminButtonStyle.ghost,
              onPressed: () => Navigator.pop(ctx),
            ),
          ],
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Interactive Citizen Avatar (Click to enlarge)
              Center(
                child: Builder(
                  builder: (avatarCtx) {
                    final bool hasPhoto = user.photoUrl != null &&
                        user.photoUrl!.isNotEmpty;
                    return Tooltip(
                      message: hasPhoto
                          ? "Click to view enlarged photo"
                          : "No photo uploaded",
                      waitDuration: const Duration(milliseconds: 300),
                      child: Material(
                        type: MaterialType.transparency,
                        child: InkWell(
                          onTap: () {
                            if (hasPhoto) {
                              _showEnlargedPhotoDialog(context, user);
                            } else {
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(
                                  content: Text(
                                    "Citizen has not uploaded a profile picture yet.",
                                  ),
                                  backgroundColor: AdminColors.border,
                                  behavior: SnackBarBehavior.floating,
                                  duration: Duration(seconds: 2),
                                ),
                              );
                            }
                          },
                          customBorder: const CircleBorder(),
                          child: Stack(
                            clipBehavior: Clip.none,
                            children: [
                              Container(
                                padding: const EdgeInsets.all(3),
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  border: Border.all(
                                    color: hasPhoto
                                        ? AdminColors.cyan
                                            .withValues(alpha: 0.6)
                                        : Colors.white
                                            .withValues(alpha: 0.12),
                                    width: 2,
                                  ),
                                  boxShadow: hasPhoto
                                      ? [
                                          BoxShadow(
                                            color: AdminColors.cyan
                                                .withValues(alpha: 0.25),
                                            blurRadius: 14,
                                            spreadRadius: 1,
                                          ),
                                        ]
                                      : null,
                                ),
                                child: AdminAvatar(
                                  initial: (user.displayName != null &&
                                          user.displayName!.isNotEmpty)
                                      ? user.displayName![0].toUpperCase()
                                      : 'U',
                                  photoUrl: user.photoUrl,
                                  size: 64,
                                ),
                              ),
                              if (hasPhoto)
                                Positioned(
                                  bottom: 0,
                                  right: 0,
                                  child: Container(
                                    padding: const EdgeInsets.all(4),
                                    decoration: BoxDecoration(
                                      color: AdminColors.surfaceDeep,
                                      shape: BoxShape.circle,
                                      border: Border.all(
                                        color: AdminColors.cyan,
                                        width: 1.5,
                                      ),
                                    ),
                                    child: const Icon(
                                      Icons.zoom_in_rounded,
                                      size: 13,
                                      color: AdminColors.cyanText,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
              if (user.photoUrl != null &&
                  user.photoUrl!.isNotEmpty)
                const Padding(
                  padding: EdgeInsets.only(top: 10),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(
                        Icons.touch_app_outlined,
                        size: 12,
                        color: AdminColors.cyanSoft,
                      ),
                      SizedBox(width: 4),
                      Flexible(
                        child: Text(
                          "Click avatar to enlarge",
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: AdminColors.cyanText,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              const SizedBox(height: 18),
              Divider(
                height: 1,
                color: Colors.white.withValues(alpha: 0.08),
              ),
              const SizedBox(height: 16),

              // Resident Identity & Account Attributes
              _dossierSectionHeader("Citizen Profile & Identification"),
              const SizedBox(height: 6),
              _dossierRow(Icons.email_outlined, "Email Address", user.email),
              _dossierRow(
                Icons.phone_outlined,
                "Mobile Phone",
                user.phoneNumber ?? "Not provided",
              ),
              _dossierRow(
                Icons.location_on_outlined,
                "Barangay Sector",
                user.barangayArea ?? "Barangay Moonwalk",
              ),
              _dossierRow(
                Icons.home_outlined,
                "Home Address",
                user.address ?? "Not provided",
              ),
              _dossierRow(
                Icons.calendar_today_outlined,
                "Registration Date",
                user.createdAt != null
                    ? "${user.createdAt!.day}/${user.createdAt!.month}/${user.createdAt!.year}"
                    : "Verified Member",
              ),

              if (!user.isActive) ...[
                const SizedBox(height: 18),
                _dossierSectionHeader("Account Restriction Details"),
                const SizedBox(height: 8),
                AdminInset(
                  tone: AdminTone.red,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      AdminDetailRow(
                        icon: Icons.category_outlined,
                        label: "Category: ",
                        value: user.restrictionCategory ?? "Policy Violation",
                        labelWidth: 110,
                      ),
                      AdminDetailRow(
                        icon: Icons.description_outlined,
                        label: "Reason: ",
                        value: user.restrictionReason ?? "Not recorded",
                        labelWidth: 110,
                      ),
                      if (user.restrictedBy != null &&
                          user.restrictedBy!.isNotEmpty)
                        AdminDetailRow(
                          icon: Icons.shield_outlined,
                          label: "Restricted By: ",
                          value: user.restrictedBy!,
                          labelWidth: 110,
                        ),
                      if (user.restrictedAt != null)
                        AdminDetailRow(
                          icon: Icons.event_outlined,
                          label: "Date: ",
                          value: DateFormat('MMM d, yyyy · HH:mm')
                              .format(user.restrictedAt!),
                          labelWidth: 110,
                        ),
                      AdminDetailRow(
                        icon: Icons.schedule_rounded,
                        label: "Duration: ",
                        value: user.restrictedUntil != null
                            ? "Until ${DateFormat('MMM d, yyyy').format(user.restrictedUntil!)}"
                            : "Indefinite",
                        labelWidth: 110,
                      ),
                    ],
                  ),
                ),
              ],

              const SizedBox(height: 18),
              // EMERGENCY CONTACT DOSSIER (Critical for dispatchers!)
              _dossierSectionHeader("Life-Safety Emergency Contacts"),
              const SizedBox(height: 8),
              AdminInset(
                tone: AdminTone.red,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Row(
                      children: [
                        Icon(
                          Icons.contact_emergency_rounded,
                          color: AdminColors.dangerText,
                          size: 18,
                        ),
                        SizedBox(width: 8),
                        Flexible(
                          child: Text(
                            "Designated Emergency Contact",
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w800,
                              color: AdminColors.dangerText,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      spacing: 16,
                      runSpacing: 6,
                      children: [
                        Text(
                          "Person: ${user.emergencyContactName ?? 'None on file'}",
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: AdminColors.textStrong,
                          ),
                        ),
                        Text(
                          "Phone: ${user.emergencyContactNumber ?? 'None on file'}",
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: AdminColors.cyanText,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 18),
              // Report Ledger Activity
              _dossierSectionHeader("Incident Blotter Activity"),
              const SizedBox(height: 8),
              AdminInset(
                padding: const EdgeInsets.symmetric(
                  horizontal: 8,
                  vertical: 14,
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        children: [
                          FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              "$citizenReportsCount",
                              style: const TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.w800,
                                color: AdminColors.textStrong,
                              ),
                            ),
                          ),
                          const SizedBox(height: 4),
                          const Text(
                            "Submitted Reports",
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: AdminColors.textHint,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Expanded(
                      child: Column(
                        children: [
                          FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              user.isVerified ? "YES" : "NO",
                              style: TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.w800,
                                color: user.isVerified
                                    ? AdminColors.successText
                                    : AdminColors.textHint,
                              ),
                            ),
                          ),
                          const SizedBox(height: 4),
                          const Text(
                            "Residency Verified",
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: AdminColors.textHint,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Expanded(
                      child: Column(
                        children: [
                          FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              user.isActive ? "ACTIVE" : "SUSPENDED",
                              style: TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.w800,
                                color: user.isActive
                                    ? AdminColors.successText
                                    : AdminColors.dangerText,
                              ),
                            ),
                          ),
                          const SizedBox(height: 4),
                          const Text(
                            "Account Standing",
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: AdminColors.textHint,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  // ── Enlarged Citizen Photo Lightbox Modal ───────────────────────────────
  void _showEnlargedPhotoDialog(BuildContext context, UserEntity user) {
    if (user.photoUrl == null || user.photoUrl!.isEmpty) return;

    showDialog(
      context: context,
      barrierDismissible: true,
      builder: (ctx) {
        return AdminDialog(
          title: user.displayName ?? "Citizen Resident",
          subtitle:
              "UID: ${user.id} • ${user.barangayArea ?? 'Barangay Moonwalk'}",
          icon: Icons.portrait_rounded,
          tone: AdminTone.cyan,
          maxWidth: 520,
          onClose: () => Navigator.pop(ctx),
          actions: [
            AdminButton(
              label: "Open Original",
              icon: Icons.open_in_new,
              style: AdminButtonStyle.cyan,
              height: 42,
              onPressed: () async {
                final uri = Uri.tryParse(user.photoUrl!);
                if (uri != null) {
                  await launchUrl(uri,
                      mode: LaunchMode.externalApplication);
                }
              },
            ),
            AdminButton(
              label: "Close",
              style: AdminButtonStyle.ghost,
              height: 42,
              onPressed: () => Navigator.pop(ctx),
            ),
          ],
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // High-resolution photo container with InteractiveViewer
              Container(
                width: double.infinity,
                constraints:
                    const BoxConstraints(maxHeight: 440, minHeight: 280),
                decoration: BoxDecoration(
                  color: AdminColors.well,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.08),
                  ),
                ),
                clipBehavior: Clip.antiAlias,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    InteractiveViewer(
                      minScale: 0.8,
                      maxScale: 4.0,
                      clipBehavior: Clip.antiAlias,
                      child: Center(
                        child: Image.network(
                          user.photoUrl!,
                          fit: BoxFit.contain,
                          loadingBuilder:
                              (context, child, loadingProgress) {
                            if (loadingProgress == null) return child;
                            return const Center(
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  SizedBox(
                                    width: 32,
                                    height: 32,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2.5,
                                      color: AdminColors.cyan,
                                    ),
                                  ),
                                  SizedBox(height: 12),
                                  Text(
                                    "Loading photo...",
                                    style: TextStyle(
                                      color: AdminColors.textLight,
                                      fontSize: 12,
                                    ),
                                  ),
                                ],
                              ),
                            );
                          },
                          errorBuilder: (context, error, stackTrace) {
                            return const Center(
                              child: Padding(
                                padding: EdgeInsets.all(24),
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      Icons.broken_image_rounded,
                                      size: 48,
                                      color: AdminColors.dangerSoft,
                                    ),
                                    SizedBox(height: 12),
                                    Text(
                                      "Failed to load image",
                                      style: TextStyle(
                                        color: AdminColors.textStrong,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                    SizedBox(height: 4),
                                    Text(
                                      "The remote image could not be loaded or network is offline.",
                                      style: TextStyle(
                                        color: AdminColors.textLight,
                                        fontSize: 11,
                                      ),
                                      textAlign: TextAlign.center,
                                    ),
                                  ],
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 12),

              // Zoom hint (the footer actions sit in the dialog's button row)
              const Row(
                children: [
                  Icon(Icons.zoom_in, size: 14, color: AdminColors.textHint),
                  SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      "Pinch or scroll to zoom • Drag to pan",
                      style: TextStyle(
                        fontSize: 11.5,
                        color: AdminColors.textHint,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _dossierSectionHeader(String title) {
    return Text(
      title,
      style: const TextStyle(
        fontSize: 11.5,
        fontWeight: FontWeight.w800,
        color: AdminColors.textHint,
        letterSpacing: 0.8,
      ),
    );
  }

  Widget _dossierRow(IconData icon, String label, String value) {
    return AdminDetailRow(
      icon: icon,
      label: "$label: ",
      value: value,
      labelWidth: 140,
    );
  }

  // ── Moderation: Restrict / Reactivate Account ──────────────────────────
  Future<void> _toggleUserActiveStatus(
    BuildContext context,
    UserEntity user,
  ) async {
    final bool reactivating = !user.isActive;

    if (reactivating) {
      final confirm = await showDialog<bool>(
        context: context,
        builder: (ctx) => AdminDialog(
          title: "Reactivate Citizen Account?",
          icon: Icons.check_circle_outline,
          tone: AdminTone.green,
          maxWidth: 460,
          actions: [
            AdminButton(
              label: "Cancel",
              style: AdminButtonStyle.ghost,
              onPressed: () => Navigator.pop(ctx, false),
            ),
            AdminButton(
              label: "Reactivate",
              style: AdminButtonStyle.primary,
              onPressed: () => Navigator.pop(ctx, true),
            ),
          ],
          child: Text(
            "Reactivating ${user.displayName ?? user.email}'s account will restore their access to incident reporting and community features.",
            style: const TextStyle(
              color: AdminColors.textSoft,
              fontSize: 13.5,
              height: 1.5,
            ),
          ),
        ),
      );
      if (confirm != true) return;

      try {
        await _restrictions.reactivateUser(uid: user.id);

        await sl<AuditLogRemoteDataSource>().recordLog(
          actionType: 'Citizen Moderation',
          details:
              'Reactivated citizen account for ${user.displayName ?? user.email} (UID: ${user.id})',
          targetId: user.id,
        );

        await NotificationService().sendNotification(
          recipientId: user.id,
          title: 'Account Reactivated',
          message:
              'Your Barangay Moonwalk ResQ account has been reactivated. You can now submit reports and access community features.',
          type: 'restriction',
        );

        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text("✓ Account successfully reactivated."),
              backgroundColor: AdminColors.success,
              behavior: SnackBarBehavior.floating,
            ),
          );
        }
      } catch (e) {
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text("Failed to reactivate account: $e"),
              backgroundColor: AdminColors.critical,
              behavior: SnackBarBehavior.floating,
            ),
          );
        }
      }
      return;
    }

    // Restricting: require violation category, reason (min 10 chars), and optional duration.
    final reasonController = TextEditingController();
    var category = RestrictionAppealRepository.violationCategories.first;
    int? durationDays; // null = Indefinite
    String? errorText;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AdminDialog(
          title: "Restrict Citizen Account",
          subtitle: user.displayName ?? user.email,
          icon: Icons.block_flipped,
          tone: AdminTone.red,
          maxWidth: 520,
          actions: [
            AdminButton(
              label: "Cancel",
              style: AdminButtonStyle.ghost,
              onPressed: () => Navigator.pop(ctx, false),
            ),
            AdminButton(
              label: "Restrict Account",
              icon: Icons.gpp_bad_rounded,
              style: AdminButtonStyle.danger,
              onPressed: () {
                if (reasonController.text.trim().length < 10) {
                  setDialogState(() {
                    errorText =
                        "Please enter a reason (at least 10 characters). The resident will see this message.";
                  });
                  return;
                }
                Navigator.pop(ctx, true);
              },
            ),
          ],
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                "The resident will immediately see a restricted account screen explaining why they were restricted, along with emergency hotlines and an appeal form.",
                style: TextStyle(
                  color: AdminColors.textSoft,
                  fontSize: 12.5,
                  height: 1.45,
                ),
              ),
              const SizedBox(height: 14),
              const AdminFieldLabel("VIOLATION CATEGORY"),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final cat
                      in RestrictionAppealRepository.violationCategories)
                    AdminChoiceChip(
                      label: cat,
                      selected: category == cat,
                      onTap: () => setDialogState(() => category = cat),
                    ),
                ],
              ),
              const SizedBox(height: 14),
              const AdminFieldLabel("REASON (SHOWN TO THE RESIDENT)"),
              TextField(
                controller: reasonController,
                maxLines: 3,
                maxLength: 500,
                style: adminInputText,
                decoration: adminInputDecoration(
                  hint:
                      "e.g. Multiple prank fire reports submitted between Dec 10 and Dec 12.",
                ).copyWith(errorText: errorText),
                onChanged: (_) {
                  if (errorText != null) {
                    setDialogState(() => errorText = null);
                  }
                },
              ),
              const SizedBox(height: 10),
              const AdminFieldLabel("RESTRICTION DURATION"),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final (days, label) in const [
                    (null, "Indefinite"),
                    (7, "7 Days"),
                    (30, "30 Days"),
                  ])
                    AdminChoiceChip(
                      label: label,
                      selected: durationDays == days,
                      onTap: () => setDialogState(() => durationDays = days),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );

    final reason = reasonController.text.trim();
    reasonController.dispose();
    if (confirmed != true) return;

    try {
      final admin = await resolveActingAdmin();
      final adminLabel = '${admin.name} (${admin.email})';
      final restrictedUntil = durationDays != null
          ? DateTime.now().add(Duration(days: durationDays!))
          : null;

      await _restrictions.restrictUser(
        uid: user.id,
        category: category,
        reason: reason,
        adminLabel: adminLabel,
        restrictedUntil: restrictedUntil,
      );

      final durationText = durationDays != null
          ? 'until ${DateFormat('yyyy-MM-dd').format(restrictedUntil!)}'
          : 'indefinitely';
      await sl<AuditLogRemoteDataSource>().recordLog(
        actionType: 'Citizen Moderation',
        details:
            'Restricted citizen account for ${user.displayName ?? user.email} [$category] $durationText — Reason: $reason (UID: ${user.id})',
        targetId: user.id,
      );

      await NotificationService().sendNotification(
        recipientId: user.id,
        title: 'Account Restricted',
        message: '[$category] $reason',
        type: 'restriction',
      );

      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text("✓ Account restricted with reason recorded."),
            backgroundColor: AdminColors.amber,
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text("Failed to restrict account: $e"),
            backgroundColor: AdminColors.critical,
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    }
  }

  // ── Super admin: Restriction Appeals Queue ─────────────────────────────
  void _showAppealsQueueDialog(BuildContext context) {
    var filter = 'pending';
    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AdminDialog(
          title: "Restriction Appeals Queue",
          subtitle: "Review appeals submitted by restricted residents",
          icon: Icons.gavel_rounded,
          tone: AdminTone.cyan,
          maxWidth: 720,
          onClose: () => Navigator.pop(ctx),
          actions: [
            AdminButton(
              label: "Close",
              style: AdminButtonStyle.ghost,
              onPressed: () => Navigator.pop(ctx),
            ),
          ],
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              AdminSegmented<String>(
                segments: const [
                  ('pending', 'Pending Review'),
                  ('all', 'All Appeals'),
                ],
                value: filter,
                onChanged: (val) => setDialogState(() => filter = val),
              ),
              const SizedBox(height: 14),
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 420),
                child: StreamBuilder<List<RestrictionAppeal>>(
                  stream: _restrictions.watchAll(),
                  builder: (context, snapshot) {
                    if (snapshot.hasError) {
                      return Padding(
                        padding: const EdgeInsets.all(16),
                        child: Text(
                          "Failed to load appeals: ${snapshot.error}",
                          style: const TextStyle(color: AdminColors.dangerText),
                        ),
                      );
                    }
                    if (!snapshot.hasData) {
                      return const Center(
                        child: Padding(
                          padding: EdgeInsets.all(24),
                          child: CircularProgressIndicator(
                            color: AdminColors.cyan,
                          ),
                        ),
                      );
                    }
                    final items = snapshot.data!
                        .where((a) => filter == 'all' || a.isPending)
                        .toList();
                    if (items.isEmpty) {
                      return const Padding(
                        padding: EdgeInsets.symmetric(vertical: 28),
                        child: AdminEmptyState(
                          icon: Icons.gavel_outlined,
                          title: "No restriction appeals in this view.",
                        ),
                      );
                    }
                    return ListView.separated(
                      shrinkWrap: true,
                      itemCount: items.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 10),
                      itemBuilder: (_, index) {
                        final appeal = items[index];
                        final tone = appeal.isPending
                            ? AdminTone.yellow
                            : appeal.isApproved
                                ? AdminTone.green
                                : AdminTone.red;
                        return AdminInset(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      appeal.userName ??
                                          appeal.userEmail ??
                                          appeal.uid,
                                      style: const TextStyle(
                                        color: AdminColors.textStrong,
                                        fontSize: 13.5,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                  ),
                                  AdminPill(
                                    label: appeal.status.toUpperCase(),
                                    tone: tone,
                                  ),
                                ],
                              ),
                              const SizedBox(height: 4),
                              Text(
                                "${appeal.userEmail ?? ''} · ${appeal.restrictionCategory ?? 'Policy Violation'}",
                                style: const TextStyle(
                                  color: AdminColors.textHint,
                                  fontSize: 11.5,
                                ),
                              ),
                              const SizedBox(height: 8),
                              Text(
                                appeal.message,
                                maxLines: 3,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: AdminColors.textBody,
                                  fontSize: 12.5,
                                  height: 1.4,
                                ),
                              ),
                              if (appeal.isPending) ...[
                                const SizedBox(height: 10),
                                Align(
                                  alignment: Alignment.centerRight,
                                  child: AdminButton(
                                    label: "Review Appeal",
                                    icon: Icons.rate_review_outlined,
                                    height: 36,
                                    onPressed: () {
                                      Navigator.pop(ctx);
                                      _reviewAppeal(context, null, appeal);
                                    },
                                  ),
                                ),
                              ] else if ((appeal.adminDecisionNotes ?? '')
                                  .trim()
                                  .isNotEmpty) ...[
                                const SizedBox(height: 8),
                                Text(
                                  "Decision: ${appeal.adminDecisionNotes}",
                                  style: const TextStyle(
                                    color: AdminColors.textSoft,
                                    fontSize: 11.5,
                                    fontStyle: FontStyle.italic,
                                  ),
                                ),
                              ],
                            ],
                          ),
                        );
                      },
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _reviewAppeal(
    BuildContext context,
    UserEntity? user,
    RestrictionAppeal appeal,
  ) async {
    final notesController = TextEditingController();
    String? errorText;
    bool busy = false;

    final decision = await showDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          Future<void> submit(String outcome) async {
            final notes = notesController.text.trim();
            if (outcome == 'denied' && notes.isEmpty) {
              setDialogState(() {
                errorText =
                    "Please enter decision notes explaining why the appeal was denied.";
              });
              return;
            }
            setDialogState(() {
              busy = true;
              errorText = null;
            });
            try {
              final admin = await resolveActingAdmin();
              final adminLabel = '${admin.name} (${admin.email})';
              if (outcome == 'approved') {
                await _restrictions.approveAppeal(
                  uid: appeal.uid,
                  adminLabel: adminLabel,
                  notes: notes,
                );
                await sl<AuditLogRemoteDataSource>().recordLog(
                  actionType: 'Citizen Moderation',
                  details:
                      'Approved restriction appeal and reactivated ${appeal.userName ?? appeal.userEmail ?? appeal.uid}${notes.isNotEmpty ? " — Notes: $notes" : ""} (UID: ${appeal.uid})',
                  targetId: appeal.uid,
                );
                await NotificationService().sendNotification(
                  recipientId: appeal.uid,
                  title: 'Appeal Approved — Account Reactivated',
                  message: notes.isNotEmpty
                      ? notes
                      : 'Your restriction appeal was approved. Your account is now active.',
                  type: 'restriction',
                );
              } else {
                await _restrictions.denyAppeal(
                  uid: appeal.uid,
                  adminLabel: adminLabel,
                  notes: notes,
                );
                await sl<AuditLogRemoteDataSource>().recordLog(
                  actionType: 'Citizen Moderation',
                  details:
                      'Denied restriction appeal for ${appeal.userName ?? appeal.userEmail ?? appeal.uid} — Notes: $notes (UID: ${appeal.uid})',
                  targetId: appeal.uid,
                );
                await NotificationService().sendNotification(
                  recipientId: appeal.uid,
                  title: 'Appeal Denied',
                  message: notes,
                  type: 'restriction',
                );
              }
              if (ctx.mounted) Navigator.pop(ctx, outcome);
            } catch (e) {
              setDialogState(() {
                busy = false;
                errorText = "Could not save decision: $e";
              });
            }
          }

          return AdminDialog(
            title: "Review Restriction Appeal",
            subtitle:
                user?.displayName ?? appeal.userName ?? appeal.userEmail ?? appeal.uid,
            icon: Icons.gavel_rounded,
            tone: AdminTone.yellow,
            maxWidth: 560,
            actions: [
              AdminButton(
                label: "Close",
                style: AdminButtonStyle.ghost,
                onPressed: busy ? null : () => Navigator.pop(ctx),
              ),
              AdminButton(
                label: "Deny Appeal",
                style: AdminButtonStyle.danger,
                busy: busy,
                onPressed: busy ? null : () => submit('denied'),
              ),
              AdminButton(
                label: "Approve & Reactivate",
                icon: Icons.check_rounded,
                busy: busy,
                onPressed: busy ? null : () => submit('approved'),
              ),
            ],
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                AdminInset(
                  tone: AdminTone.red,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        "ORIGINAL RESTRICTION",
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.7,
                          color: AdminColors.dangerText,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        appeal.restrictionCategory ??
                            user?.restrictionCategory ??
                            "Policy Violation",
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w800,
                          color: AdminColors.textStrong,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        (appeal.restrictionReason ?? user?.restrictionReason ?? "—"),
                        style: const TextStyle(
                          fontSize: 12.5,
                          color: AdminColors.textSoft,
                          height: 1.4,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                AdminInset(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        "RESIDENT'S APPEAL",
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.7,
                          color: AdminColors.cyanSoft,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        appeal.message,
                        style: const TextStyle(
                          fontSize: 13,
                          color: AdminColors.textStrong,
                          height: 1.45,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                const AdminFieldLabel(
                  "ADMIN DECISION NOTES (REQUIRED TO DENY, SHOWN TO RESIDENT)",
                ),
                TextField(
                  controller: notesController,
                  maxLines: 3,
                  maxLength: 500,
                  style: adminInputText,
                  decoration: adminInputDecoration(
                    hint: "Explain your decision to the resident...",
                  ).copyWith(errorText: errorText),
                  onChanged: (_) {
                    if (errorText != null) {
                      setDialogState(() => errorText = null);
                    }
                  },
                ),
              ],
            ),
          );
        },
      ),
    );
    notesController.dispose();

    if (decision != null && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            decision == 'approved'
                ? "✓ Appeal approved and account reactivated."
                : "Appeal denied with notes sent to resident.",
          ),
          backgroundColor: decision == 'approved'
              ? AdminColors.success
              : AdminColors.amber,
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  // ── Moderation: Verify Citizen Residency ───────────────────────────────
  Future<void> _toggleUserVerification(
    BuildContext context,
    UserEntity user,
  ) async {
    final bool newStatus = !user.isVerified;
    try {
      await FirebaseFirestore.instance
          .collection('users')
          .doc(user.id)
          .update({'isVerified': newStatus});

      await sl<AuditLogRemoteDataSource>().recordLog(
        actionType: 'Citizen Moderation',
        details: '${newStatus ? "Verified" : "Revoked verification for"} citizen ${user.displayName ?? user.email} (UID: ${user.id})',
        targetId: user.id,
      );

      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              newStatus
                  ? "✓ Resident successfully verified against barangay records."
                  : "✓ Resident verification revoked.",
            ),
            backgroundColor: AdminColors.primary,
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text("Failed to update verification: $e"),
            backgroundColor: AdminColors.critical,
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    }
  }

  // ── Residency: review the ID a resident sent ───────────────────────────
  Future<void> _reviewId(BuildContext context, UserEntity user, VerificationRequest request) async {
    final reason = TextEditingController();
    var rejecting = false;
    var busy = false;
    final result = await showDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setState) {
          Future<void> decide(Future<void> Function() action, String outcome) async {
            setState(() => busy = true);
            try {
              await action();
              if (ctx.mounted) Navigator.pop(ctx, outcome);
            } catch (e) {
              setState(() => busy = false);
              if (ctx.mounted) {
                ScaffoldMessenger.of(ctx).showSnackBar(SnackBar(
                  content: Text("Couldn't save the decision: $e"),
                  backgroundColor: AdminColors.critical,
                  behavior: SnackBarBehavior.floating,
                ));
              }
            }
          }

          return AdminDialog(
            title: "Review ID",
            subtitle: user.displayName ?? user.email,
            icon: Icons.badge_rounded,
            tone: AdminTone.yellow,
            maxWidth: 620,
            actions: [
              AdminButton(label: "Close", style: AdminButtonStyle.ghost, onPressed: busy ? null : () => Navigator.pop(ctx)),
              if (!rejecting)
                AdminButton(
                  label: "Reject",
                  style: AdminButtonStyle.danger,
                  onPressed: busy ? null : () => setState(() => rejecting = true),
                )
              else
                AdminButton(
                  label: "Send rejection",
                  style: AdminButtonStyle.danger,
                  busy: busy,
                  onPressed: () {
                    if (reason.text.trim().isEmpty) return;
                    decide(() => _verification.reject(user.id, reason.text), 'rejected');
                  },
                ),
              if (!rejecting)
                AdminButton(
                  label: "Approve",
                  icon: Icons.verified_rounded,
                  busy: busy,
                  onPressed: () => decide(() => _verification.approve(user.id), 'approved'),
                ),
            ],
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (request.image != null)
                  ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: InteractiveViewer(
                      maxScale: 4,
                      child: Image.memory(request.image!, height: 300, fit: BoxFit.contain),
                    ),
                  ),
                const SizedBox(height: 12),
                AdminDetailRow(
                  label: "ID type",
                  value: request.idType == 'government_id' ? "Government ID" : "Other valid ID",
                ),
                AdminDetailRow(label: "Name on account", value: user.displayName ?? "—"),
                AdminDetailRow(label: "Email", value: user.email),
                AdminDetailRow(label: "Phone", value: user.phoneNumber ?? "—"),
                AdminDetailRow(label: "Area / address", value: user.barangayArea ?? user.address ?? "—"),
                const SizedBox(height: 6),
                const Text(
                  "Check that the name and photo match the account and that the ID is valid. The photo is deleted after you decide.",
                  style: TextStyle(color: AdminColors.textHint, fontSize: 12, height: 1.4),
                ),
                if (rejecting) ...[
                  const SizedBox(height: 12),
                  const AdminFieldLabel("REASON (THE RESIDENT SEES THIS)"),
                  TextField(
                    controller: reason,
                    autofocus: true,
                    style: adminInputText,
                    decoration: adminInputDecoration(hint: "e.g. The ID photo is blurry; the name doesn't match"),
                  ),
                ],
              ],
            ),
          );
        },
      ),
    );
    if (result == null) return;
    try {
      await sl<AuditLogRemoteDataSource>().recordLog(
        actionType: 'Citizen Moderation',
        details: result == 'approved'
            ? 'Verified ${user.displayName ?? user.email} after reviewing their ID (UID: ${user.id})'
            : 'Rejected the ID of ${user.displayName ?? user.email}: ${reason.text.trim()} (UID: ${user.id})',
        targetId: user.id,
      );
    } catch (_) {}
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(result == 'approved'
            ? "✓ ${user.displayName ?? user.email} is now a Verified Resident."
            : "Rejection sent to ${user.displayName ?? user.email}."),
        backgroundColor: result == 'approved' ? AdminColors.success : AdminColors.amber,
        behavior: SnackBarBehavior.floating,
      ));
    }
  }

  // ── Super admin: create admin accounts ─────────────────────────────────
  Future<void> _showAddAdminDialog(BuildContext context) async {
    final created = await showDialog<String>(
      context: context,
      builder: (_) => const _AddAdminDialog(),
    );
    if (created != null && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            "✓ Account created. $created will get an email to set a password.",
          ),
          backgroundColor: AdminColors.success,
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  // ── Super admin: change responder department ────────────────────────────
  Future<void> _showChangeDepartmentDialog(
    BuildContext context,
    UserEntity user,
  ) async {
    var selectedDept = Department.fromId(user.department) ?? Department.tanod;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AdminDialog(
          title: "Change Responder Department",
          subtitle: user.displayName ?? user.email,
          icon: Icons.swap_horiz_rounded,
          tone: AdminTone.orange,
          maxWidth: 460,
          actions: [
            AdminButton(
              label: "Cancel",
              style: AdminButtonStyle.ghost,
              onPressed: () => Navigator.pop(ctx, false),
            ),
            AdminButton(
              label: "Save Department",
              icon: Icons.check_rounded,
              onPressed: () => Navigator.pop(ctx, true),
            ),
          ],
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const AdminFieldLabel("ASSIGN DEPARTMENT"),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final dept in Department.values)
                    AdminChoiceChip(
                      label: dept.label,
                      selected: selectedDept == dept,
                      onTap: () => setDialogState(() => selectedDept = dept),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
    if (confirmed != true) return;
    if (selectedDept.id == user.department) return;

    try {
      await FirebaseFirestore.instance
          .collection('users')
          .doc(user.id)
          .update({'department': selectedDept.id});

      await sl<AuditLogRemoteDataSource>().recordLog(
        actionType: 'Admin Accounts',
        details:
            'Changed responder department for ${user.displayName ?? user.email} to ${selectedDept.label} (UID: ${user.id})',
        targetId: user.id,
      );

      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              "✓ Updated department for ${user.displayName ?? user.email} to ${selectedDept.label}.",
            ),
            backgroundColor: AdminColors.success,
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text("Failed to update department: $e"),
            backgroundColor: AdminColors.critical,
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    }
  }

  // ── Super admin: unlink a lost authenticator ───────────────────────────
  Future<void> _resetAdminMfa(BuildContext context, UserEntity user) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AdminDialog(
        title: "Reset two-step verification?",
        icon: Icons.phonelink_erase_rounded,
        tone: AdminTone.orange,
        maxWidth: 460,
        actions: [
          AdminButton(
            label: "Cancel",
            style: AdminButtonStyle.ghost,
            onPressed: () => Navigator.pop(ctx, false),
          ),
          AdminButton(
            label: "Reset",
            style: AdminButtonStyle.danger,
            onPressed: () => Navigator.pop(ctx, true),
          ),
        ],
        child: Text(
          "${user.displayName ?? user.email}'s authenticator app will stop working for ResQ. They'll scan a new QR code the next time they sign in. Only do this if they lost their phone.",
          style: const TextStyle(
            color: AdminColors.textSoft,
            fontSize: 13.5,
            height: 1.5,
          ),
        ),
      ),
    );
    if (confirm != true) return;
    try {
      await sl<AdminAccountsRemoteDataSource>().resetMfa(user.id);
      await sl<AuditLogRemoteDataSource>().recordLog(
        actionType: 'Security',
        details: 'Reset two-step verification for admin ${user.displayName ?? user.email} (UID: ${user.id})',
        targetId: user.id,
      );
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text("✓ Two-step verification reset."),
            backgroundColor: AdminColors.primary,
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text("Failed to reset two-step verification: $e"),
            backgroundColor: AdminColors.critical,
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    }
  }
}

/// Name and email for a new admin account. Pops with the email once the
/// account exists.
class _AddAdminDialog extends StatefulWidget {
  const _AddAdminDialog();

  @override
  State<_AddAdminDialog> createState() => _AddAdminDialogState();
}

class _AddAdminDialogState extends State<_AddAdminDialog> {
  final _formKey = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _email = TextEditingController();
  bool _busy = false;
  String? _error;
  String _role = 'admin';
  Department _department = Department.tanod;

  @override
  void dispose() {
    _name.dispose();
    _email.dispose();
    super.dispose();
  }

  Future<void> _create() async {
    if (_busy || !_formKey.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final name = _name.text.trim();
    final email = _email.text.trim();
    try {
      final responder = _role == 'responder';
      final uid = await sl<AdminAccountsRemoteDataSource>().createStaffAccount(
        email: email,
        displayName: name,
        role: _role,
        department: responder ? _department.id : null,
      );
      await sl<AuditLogRemoteDataSource>().recordLog(
        actionType: 'Admin Accounts',
        details: responder
            ? 'Created responder account for $name <$email>, ${_department.label} (UID: $uid)'
            : 'Created admin account for $name <$email> (UID: $uid)',
        targetId: uid,
      );
      if (mounted) Navigator.pop(context, email);
    } on FirebaseAuthException catch (e) {
      setState(() {
        _busy = false;
        _error = switch (e.code) {
          'email-already-in-use' => "That email already has a ResQ account.",
          'invalid-email' => "That email address isn't valid.",
          _ => "Couldn't create the account (${e.code}).",
        };
      });
    } catch (e) {
      setState(() {
        _busy = false;
        _error = "Couldn't create the account: $e";
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return AdminDialog(
      title: "Add an account",
      subtitle: "Super admin only",
      icon: Icons.person_add_alt_1_rounded,
      tone: AdminTone.violet,
      maxWidth: 480,
      actions: [
        AdminButton(
          label: "Cancel",
          style: AdminButtonStyle.ghost,
          onPressed: _busy ? null : () => Navigator.pop(context),
        ),
        AdminButton(
          label: "Create account",
          icon: Icons.check_rounded,
          busy: _busy,
          onPressed: _create,
        ),
      ],
      child: Form(
        key: _formKey,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const AdminFieldLabel("Account type"),
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                AdminChoiceChip(label: "Admin", selected: _role == 'admin', onTap: () => setState(() => _role = 'admin')),
                if (AppConfig.enableResponderPortal)
                  AdminChoiceChip(
                    label: "Responder",
                    selected: _role == 'responder',
                    onTap: () => setState(() => _role = 'responder'),
                  ),
              ],
            ),
            if (_role == 'responder') ...[
              const SizedBox(height: 12),
              const AdminFieldLabel("Department"),
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final department in Department.values)
                    AdminChoiceChip(
                      label: department.label,
                      selected: _department == department,
                      onTap: () => setState(() => _department = department),
                    ),
                ],
              ),
            ],
            const SizedBox(height: 12),
            Text(
              _role == 'responder'
                  ? "They'll get an email to set their password, then sign in at the responder portal (/responder/) to see their department's reports."
                  : "They'll get an email to set their own password. At their first sign-in they'll link an authenticator app for two-step verification.",
              style: const TextStyle(color: AdminColors.textSoft, fontSize: 13, height: 1.5),
            ),
            const SizedBox(height: 16),
            const AdminFieldLabel("Full name"),
            const SizedBox(height: 6),
            TextFormField(
              controller: _name,
              style: const TextStyle(color: AdminColors.textStrong),
              decoration: adminInputDecoration(hint: "e.g. Juan Dela Cruz", icon: Icons.person_outline),
              validator: (v) => (v ?? '').trim().length < 2 ? "Enter their name" : null,
            ),
            const SizedBox(height: 12),
            const AdminFieldLabel("Email"),
            const SizedBox(height: 6),
            TextFormField(
              controller: _email,
              keyboardType: TextInputType.emailAddress,
              style: const TextStyle(color: AdminColors.textStrong),
              decoration: adminInputDecoration(hint: "name@example.com", icon: Icons.mail_outline),
              validator: (v) => RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch((v ?? '').trim())
                  ? null
                  : "Enter a valid email",
              onFieldSubmitted: (_) => _create(),
            ),
            if (_error != null) ...[
              const SizedBox(height: 12),
              Text(_error!, style: const TextStyle(color: AdminColors.dangerText, fontSize: 13)),
            ],
          ],
        ),
      ),
    );
  }
}

/// Scrolls a wide table both ways inside its panel. The table is never
/// narrower than the panel and uses the kit's row lines.
class _ScrollingTable extends StatelessWidget {
  const _ScrollingTable({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(21),
      child: LayoutBuilder(
        builder: (context, constraints) => SingleChildScrollView(
          scrollDirection: Axis.vertical,
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: ConstrainedBox(
              constraints: BoxConstraints(minWidth: constraints.maxWidth),
              child: DividerTheme(
                data: const DividerThemeData(color: AdminTable.divider),
                child: child,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
