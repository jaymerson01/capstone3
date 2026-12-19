import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:geolocator/geolocator.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:community_safety_app/core/services/station_audio_service.dart';
import 'package:community_safety_app/core/theme/admin_colors.dart';
import 'package:community_safety_app/core/utils/departments.dart';
import 'package:community_safety_app/core/utils/moonwalk_area.dart';
import 'package:community_safety_app/core/utils/siren_coverage_helper.dart';
import 'package:community_safety_app/features/admin_dashboard/presentation/pages/admin_dispatch_map_page.dart';
import 'package:community_safety_app/features/admin_dashboard/presentation/widgets/admin_ui.dart';
import 'package:community_safety_app/features/auth/domain/entities/user_entity.dart';
import 'package:community_safety_app/features/auth/presentation/bloc/auth_bloc.dart';
import 'package:community_safety_app/features/auth/presentation/bloc/auth_event.dart';
import 'package:community_safety_app/features/incident/data/models/incident_model.dart';
import 'package:community_safety_app/features/incident/domain/entities/incident_entity.dart';
import 'package:community_safety_app/features/responder/data/responder_repository.dart';
import 'package:community_safety_app/features/responder/presentation/pages/responder_report_page.dart';

enum _Tab { mine, queue, map, done }

/// The responder's reports: assigned to them, their department's queue, a live
/// map of open incidents, and the ones they resolved. Includes duty status
/// toggle, active siren banner, and priority queue sorting.
class ResponderHomePage extends StatefulWidget {
  const ResponderHomePage({super.key, required this.user, this.repository});

  final UserEntity user;
  final ResponderRepository? repository;

  @override
  State<ResponderHomePage> createState() => _ResponderHomePageState();
}

class _ResponderHomePageState extends State<ResponderHomePage> {
  late final ResponderRepository _repository = widget.repository ?? ResponderRepository();
  late final Department? _department = Department.fromId(widget.user.department);
  StreamSubscription<List<IncidentModel>>? _subscription;
  StreamSubscription<List<Map<String, dynamic>>>? _sirenSub;
  StreamSubscription<String>? _dutySub;
  List<IncidentModel>? _reports;
  List<Map<String, dynamic>> _activeSirens = const [];
  String _dutyStatus = 'available';
  Position? _myPos;
  Object? _error;
  Set<String>? _seen;
  _Tab _tab = _Tab.mine;

  @override
  void initState() {
    super.initState();
    final department = _department;
    if (department != null) {
      // One subscription feeds both the lists and the new-report chime.
      _subscription = _repository.streamReports(department, widget.user.id).listen(
        (reports) {
          if (!mounted) return;
          setState(() {
            _reports = reports;
            _error = null;
          });
          _announceArrivals(reports);
        },
        onError: (Object e) {
          if (mounted) setState(() => _error = e);
        },
      );
    }

    // Optional live streams (guarded so minimal mocked repositories stay safe).
    try {
      _sirenSub = _repository.streamActiveSirens().listen(
        (sirens) {
          if (mounted) setState(() => _activeSirens = sirens);
        },
        onError: (_) {},
      );
    } catch (_) {}

    try {
      _dutySub = _repository.watchDutyStatus(widget.user.id).listen(
        (status) {
          if (mounted) setState(() => _dutyStatus = status);
        },
        onError: (_) {},
      );
    } catch (_) {}

    _resolveBestEffortPosition();
  }

  Future<void> _resolveBestEffortPosition() async {
    try {
      final perm = await Geolocator.checkPermission();
      if (perm != LocationPermission.whileInUse && perm != LocationPermission.always) {
        return;
      }
      Position? pos;
      try {
        pos = await Geolocator.getLastKnownPosition();
      } catch (_) {}
      pos ??= await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.medium,
          timeLimit: Duration(seconds: 3),
        ),
      );
      if (mounted) setState(() => _myPos = pos);
    } catch (_) {}
  }

  Future<void> _changeDutyStatus(String next) async {
    final prev = _dutyStatus;
    setState(() => _dutyStatus = next);
    try {
      await _repository.setDutyStatus(widget.user.id, next);
    } catch (e) {
      if (mounted) {
        setState(() => _dutyStatus = prev);
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text("Couldn't update duty status: $e"),
          backgroundColor: AdminColors.critical,
          behavior: SnackBarBehavior.floating,
        ));
      }
    }
  }

  @override
  void dispose() {
    _subscription?.cancel();
    _sirenSub?.cancel();
    _dutySub?.cancel();
    super.dispose();
  }

  void _announceArrivals(List<IncidentModel> reports) {
    final open = reports.where((r) => !r.isSolved).map((r) => r.id).toSet();
    final seen = _seen;
    _seen = {...?seen, ...open};
    if (seen == null) return; // the first list is what was already there
    final fresh = reports.where((r) => open.contains(r.id) && !seen.contains(r.id)).toList();
    if (fresh.isEmpty || !mounted) return;
    StationAudioService.playAlertSound();
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      backgroundColor: AdminColors.cardBackground,
      behavior: SnackBarBehavior.floating,
      duration: const Duration(seconds: 8),
      content: Text(
        'New report: ${fresh.first.category} · ${fresh.first.areaSector ?? fresh.first.resolvedAddress ?? ''}',
        style: const TextStyle(color: AdminColors.textStrong, fontWeight: FontWeight.w700),
      ),
      action: SnackBarAction(label: 'OPEN', onPressed: () => _open(fresh.first)),
    ));
  }

  void _open(IncidentEntity report) {
    Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => ResponderReportPage(reportId: report.id, user: widget.user, repository: _repository),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final department = _department;
    return Scaffold(
      backgroundColor: AdminColors.background,
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 820),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _Header(
                  user: widget.user,
                  department: department,
                  dutyStatus: _dutyStatus,
                  onDutyChanged: _changeDutyStatus,
                ),
                if (_activeSirens.isNotEmpty) _ActiveSirenBanner(sirens: _activeSirens),
                if (department == null)
                  const Expanded(
                    child: AdminEmptyState(
                      icon: Icons.domain_disabled_outlined,
                      title: 'No department on this account',
                      message: 'Ask the super admin to set your department in User Management.',
                    ),
                  )
                else
                  Expanded(
                    child: _error != null
                        ? AdminEmptyState(icon: Icons.error_outline, title: "Couldn't load reports", message: '$_error')
                        : _reports == null
                            ? const Center(child: CircularProgressIndicator(color: AdminColors.cyan))
                            : _buildLists(_reports!),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildLists(List<IncidentModel> reports) {
    final uid = widget.user.id;
    final mine = reports.where((r) => r.assignedResponderId == uid && !r.isSolved).toList();
    final queue = ResponderRepository.sortQueue(
      reports.where((r) => r.assignedResponderId != uid && !r.isSolved).toList(),
      responderLat: _myPos?.latitude,
      responderLng: _myPos?.longitude,
    );
    final openAll = reports.where((r) => !r.isSolved).toList();
    final done = reports.where((r) => r.assignedResponderId == uid && r.isSolved).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: AdminSegmented<_Tab>(
              segments: [
                (_Tab.mine, 'Assigned to me (${mine.length})'),
                (_Tab.queue, 'Department queue (${queue.length})'),
                (_Tab.map, 'Map (${openAll.length})'),
                (_Tab.done, 'Done (${done.length})'),
              ],
              value: _tab,
              onChanged: (tab) => setState(() => _tab = tab),
            ),
          ),
        ),
        Expanded(
          child: _tab == _Tab.map
              ? _MapTab(
                  reports: openAll,
                  uid: uid,
                  onOpen: _open,
                )
              : () {
                  final shown = switch (_tab) {
                    _Tab.mine => mine,
                    _Tab.queue => queue,
                    _Tab.done => done,
                    _Tab.map => openAll,
                  };
                  if (shown.isEmpty) {
                    return AdminEmptyState(
                      icon: Icons.inbox_outlined,
                      title: switch (_tab) {
                        _Tab.mine => 'Nothing assigned to you',
                        _Tab.queue => 'No open reports for your department',
                        _Tab.done => 'No resolved reports yet',
                        _Tab.map => 'No active reports',
                      },
                      message: _tab == _Tab.mine ? 'Accept a report from the department queue.' : null,
                    );
                  }
                  return ListView.separated(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
                    itemCount: shown.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 10),
                    itemBuilder: (_, i) => _ReportCard(
                      report: shown[i],
                      uid: uid,
                      responderPos: _myPos,
                      onTap: () => _open(shown[i]),
                    ),
                  );
                }(),
        ),
      ],
    );
  }
}

class _ActiveSirenBanner extends StatelessWidget {
  const _ActiveSirenBanner({required this.sirens});

  final List<Map<String, dynamic>> sirens;

  @override
  Widget build(BuildContext context) {
    final first = sirens.first;
    final title = (first['title'] as String?) ?? 'Emergency Siren Active';
    final coverage = SirenCoverageHelper.formatCoverageFromData(first);
    final extra = sirens.length > 1 ? ' (+${sirens.length - 1} more)' : '';

    return Container(
      margin: const EdgeInsets.fromLTRB(16, 0, 16, 10),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: AdminColors.danger.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AdminColors.dangerSoft.withValues(alpha: 0.65)),
      ),
      child: Row(
        children: [
          const Icon(Icons.campaign_rounded, color: AdminColors.dangerPale, size: 20),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'ACTIVE SIREN: $title$extra',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: AdminColors.dangerPale,
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  coverage,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: AdminColors.textSoft, fontSize: 11.5),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _MapTab extends StatelessWidget {
  const _MapTab({
    required this.reports,
    required this.uid,
    required this.onOpen,
  });

  final List<IncidentModel> reports;
  final String uid;
  final ValueChanged<IncidentEntity> onOpen;

  @override
  Widget build(BuildContext context) {
    final markers = <Marker>{
      for (final r in reports)
        if (r.latitude != 0.0 || r.longitude != 0.0)
          Marker(
            markerId: MarkerId(r.id),
            position: LatLng(r.latitude, r.longitude),
            icon: BitmapDescriptor.defaultMarkerWithHue(
              (r.urgencyStatus ?? '').toUpperCase() == 'CRITICAL'
                  ? BitmapDescriptor.hueRed
                  : (r.assignedResponderId == uid
                      ? BitmapDescriptor.hueCyan
                      : (r.assignedResponderId == null
                          ? BitmapDescriptor.hueOrange
                          : BitmapDescriptor.hueAzure)),
            ),
            infoWindow: InfoWindow(
              title: '${r.category} (${(r.urgencyStatus ?? 'NORMAL').toUpperCase()})',
              snippet: '${progressLabel(r)} · Tap to open',
              onTap: () => onOpen(r),
            ),
          ),
    };

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(18),
        child: Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: Colors.white.withValues(alpha: 0.12)),
          ),
          child: GoogleMap(
            initialCameraPosition: const CameraPosition(
              target: LatLng(14.4918, 121.0147),
              zoom: 14.5,
            ),
            cameraTargetBounds: MoonwalkArea.cameraBounds,
            minMaxZoomPreference: MoonwalkArea.zoomRange,
            style: AdminDispatchMapPage.darkMapStyle,
            markers: markers,
            myLocationEnabled: true,
            myLocationButtonEnabled: true,
            zoomControlsEnabled: true,
            mapToolbarEnabled: false,
          ),
        ),
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({
    required this.user,
    required this.department,
    required this.dutyStatus,
    required this.onDutyChanged,
  });

  final UserEntity user;
  final Department? department;
  final String dutyStatus;
  final ValueChanged<String> onDutyChanged;

  @override
  Widget build(BuildContext context) {
    final (dutyLabel, dutyColor) = switch (dutyStatus) {
      'busy' => ('Busy', AdminColors.amber),
      'off_duty' => ('Off Duty', AdminColors.textHint),
      _ => ('On Duty', AdminColors.success),
    };

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
      child: Row(
        children: [
          ClipOval(child: Image.asset('assets/images/logo.png', width: 38, height: 38)),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  user.displayName ?? user.email,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: AdminColors.textStrong, fontSize: 16, fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 2),
                Text(
                  department == null ? 'ResQ Responder' : 'ResQ Responder · ${department!.label}',
                  style: const TextStyle(color: AdminColors.textHint, fontSize: 12.5),
                ),
              ],
            ),
          ),
          PopupMenuButton<String>(
            tooltip: 'Change duty status',
            color: AdminColors.dialogBackground,
            onSelected: onDutyChanged,
            itemBuilder: (_) => const [
              PopupMenuItem(
                value: 'available',
                child: Row(children: [
                  Icon(Icons.circle, size: 10, color: AdminColors.success),
                  SizedBox(width: 8),
                  Text('On Duty', style: TextStyle(color: AdminColors.textStrong)),
                ]),
              ),
              PopupMenuItem(
                value: 'busy',
                child: Row(children: [
                  Icon(Icons.circle, size: 10, color: AdminColors.amber),
                  SizedBox(width: 8),
                  Text('Busy', style: TextStyle(color: AdminColors.textStrong)),
                ]),
              ),
              PopupMenuItem(
                value: 'off_duty',
                child: Row(children: [
                  Icon(Icons.circle, size: 10, color: AdminColors.textHint),
                  SizedBox(width: 8),
                  Text('Off Duty', style: TextStyle(color: AdminColors.textStrong)),
                ]),
              ),
            ],
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: dutyColor.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(999),
                border: Border.all(color: dutyColor.withValues(alpha: 0.5)),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.circle, size: 8, color: dutyColor),
                  const SizedBox(width: 6),
                  Text(
                    dutyLabel,
                    style: TextStyle(
                      color: dutyColor,
                      fontSize: 11.5,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ],
              ),
            ),
          ),
          IconButton(
            tooltip: 'Sign out',
            icon: const Icon(Icons.logout_rounded, color: AdminColors.textHint),
            onPressed: () => context.read<AuthBloc>().add(const LogoutRequested()),
          ),
        ],
      ),
    );
  }
}

class _ReportCard extends StatelessWidget {
  const _ReportCard({
    required this.report,
    required this.uid,
    required this.onTap,
    this.responderPos,
  });

  final IncidentEntity report;
  final String uid;
  final Position? responderPos;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final critical = (report.urgencyStatus ?? '').toUpperCase() == 'CRITICAL';
    final takenBySomeoneElse = report.assignedResponderId != null && report.assignedResponderId != uid;
    String? distanceLabel;
    if (responderPos != null && (report.latitude != 0.0 || report.longitude != 0.0)) {
      final meters = SirenCoverageHelper.haversineMeters(
        responderPos!.latitude,
        responderPos!.longitude,
        report.latitude,
        report.longitude,
      );
      distanceLabel = meters >= 1000
          ? '${(meters / 1000).toStringAsFixed(1)} km'
          : '${meters.round()} m';
    }

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(18),
      child: AdminPanel(
        padding: const EdgeInsets.all(14),
        radius: 18,
        accent: critical ? AdminColors.danger : null,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    report.category,
                    style: const TextStyle(color: AdminColors.textStrong, fontSize: 15, fontWeight: FontWeight.w800),
                  ),
                ),
                AdminPill(
                  label: (report.urgencyStatus ?? 'NORMAL').toUpperCase(),
                  tone: critical ? AdminTone.red : AdminTone.slate,
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              '${report.ticketNumber} · ${timeAgo(report.timestamp)}'
              '${report.reporterVerified == false ? ' · Unverified reporter' : ''}',
              style: const TextStyle(color: AdminColors.textHint, fontSize: 12),
            ),
            const SizedBox(height: 6),
            Row(
              children: [
                const Icon(Icons.place_outlined, size: 15, color: AdminColors.textHint),
                const SizedBox(width: 4),
                Expanded(
                  child: Text(
                    report.resolvedAddress ?? report.areaSector ?? 'Barangay Moonwalk',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: AdminColors.textSoft, fontSize: 13),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                AdminPill(label: progressLabel(report), tone: progressTone(report)),
                if (distanceLabel != null)
                  AdminPill(label: distanceLabel, tone: AdminTone.cyan, icon: Icons.near_me_outlined),
                if (takenBySomeoneElse)
                  AdminPill(label: 'Assigned to ${report.assignedResponderName ?? 'another responder'}', tone: AdminTone.slate),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// "5 min ago", "2 h ago", "3 d ago".
String timeAgo(DateTime time, {DateTime? now}) {
  final d = (now ?? DateTime.now()).difference(time);
  if (d.inMinutes < 1) return 'just now';
  if (d.inMinutes < 60) return '${d.inMinutes} min ago';
  if (d.inHours < 24) return '${d.inHours} h ago';
  return '${d.inDays} d ago';
}

String progressLabel(IncidentEntity report) {
  if (report.isSolved) return 'Resolved';
  return switch (report.responderStatus) {
    ResponderStatus.onTheWay => 'On the way',
    ResponderStatus.onScene => 'On the scene',
    _ => report.assignedResponderId == null ? 'Waiting for a responder' : 'Accepted',
  };
}

AdminTone progressTone(IncidentEntity report) {
  if (report.isSolved) return AdminTone.green;
  return switch (report.responderStatus) {
    ResponderStatus.onTheWay => AdminTone.cyan,
    ResponderStatus.onScene => AdminTone.violet,
    _ => report.assignedResponderId == null ? AdminTone.orange : AdminTone.blue,
  };
}
