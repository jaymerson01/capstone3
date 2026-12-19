import 'dart:math' as math;

import 'package:community_safety_app/core/utils/barangay_sector_helper.dart';

/// How an emergency siren broadcast chooses which residents and map areas it
/// covers.
enum SirenTargetMode {
  all,
  sectors,
  radius;

  String get value => name;

  static SirenTargetMode fromString(String? raw) {
    switch (raw?.trim().toLowerCase()) {
      case 'sectors':
      case 'sector':
      case 'villages':
        return SirenTargetMode.sectors;
      case 'radius':
      case 'pin':
        return SirenTargetMode.radius;
      case 'all':
      default:
        return SirenTargetMode.all;
    }
  }
}

/// Pure helpers for location-based emergency siren targeting, hybrid resident
/// delivery filtering (live GPS with registered `barangayArea` fallback), and
/// map alert circle rendering.
class SirenCoverageHelper {
  const SirenCoverageHelper._();

  /// Radius used to draw a village-targeted siren circle on the dispatch map
  /// and to match live resident GPS against a village centroid.
  static const double defaultVillageRadiusMeters = 450.0;

  /// Extended proximity radius when a resident's closest recognized village
  /// already matches a targeted village.
  static const double closestSectorMatchMaxMeters = 800.0;

  /// Center and coverage radius for an "All Barangay Moonwalk" broadcast.
  static const double allBarangayLat = 14.4918;
  static const double allBarangayLng = 121.0147;
  static const double allBarangayRadiusMeters = 1200.0;

  /// Preset radius options (in meters) shown in the Admin broadcast modal.
  static const List<int> radiusPresetsMeters = [250, 500, 1000, 1500];

  /// Extra tolerance added when falling back to a resident's registered village
  /// centroid instead of live GPS in `radius` mode.
  static const double registeredVillageRadiusToleranceMeters = 250.0;

  static const double _earthRadiusMeters = 6371000.0;

  /// Great-circle distance in meters between two WGS84 coordinates.
  static double haversineMeters(
    double lat1,
    double lng1,
    double lat2,
    double lng2,
  ) {
    final dLat = _toRadians(lat2 - lat1);
    final dLng = _toRadians(lng2 - lng1);
    final rLat1 = _toRadians(lat1);
    final rLat2 = _toRadians(lat2);

    final a = math.sin(dLat / 2) * math.sin(dLat / 2) +
        math.cos(rLat1) *
            math.cos(rLat2) *
            math.sin(dLng / 2) *
            math.sin(dLng / 2);
    final c = 2 * math.atan2(math.sqrt(a), math.sqrt(1 - a));
    return _earthRadiusMeters * c;
  }

  static double _toRadians(double deg) => deg * math.pi / 180.0;

  /// Returns the centroid coordinates for a recognized Barangay Moonwalk
  /// village, or `null` when [rawSector] is empty or generic.
  static ({double lat, double lng})? centroidForSector(String? rawSector) {
    if (rawSector == null || rawSector.trim().isEmpty) return null;
    final normalized = BarangaySectorHelper.normalizeSector(rawSector);
    if (normalized == 'Barangay Moonwalk' ||
        normalized == 'Other (Barangay Moonwalk)') {
      return null;
    }

    for (final entry in BarangaySectorHelper.sectorCentroids) {
      if ((entry['sector'] as String).toLowerCase() ==
          normalized.toLowerCase()) {
        return (
          lat: (entry['lat'] as num).toDouble(),
          lng: (entry['lng'] as num).toDouble(),
        );
      }
    }
    return null;
  }

  /// Determines the targeting mode of a broadcast Firestore document, including
  /// backward-compatible inference for legacy records missing `targetMode`.
  static SirenTargetMode resolveMode(Map<String, dynamic> data) {
    final rawMode = data['targetMode'];
    if (rawMode is String && rawMode.trim().isNotEmpty) {
      final normalized = rawMode.trim().toLowerCase();
      if (normalized == 'all' ||
          normalized == 'sectors' ||
          normalized == 'radius') {
        return SirenTargetMode.fromString(normalized);
      }
    }

    final rawList = data['targetSectors'];
    if (rawList is List && rawList.any((e) => e.toString().trim().isNotEmpty)) {
      return SirenTargetMode.sectors;
    }

    if (data['targetLat'] is num &&
        data['targetLng'] is num &&
        data['radiusMeters'] is num) {
      return SirenTargetMode.radius;
    }

    final legacySector =
        ((data['sector'] ?? data['targetSector']) as String? ?? '').trim();
    if (legacySector.isNotEmpty &&
        !legacySector.toLowerCase().contains('all')) {
      return SirenTargetMode.sectors;
    }

    return SirenTargetMode.all;
  }

  /// Extracts a deduplicated list of normalized village names targeted by a
  /// broadcast document.
  static List<String> resolveTargetSectors(Map<String, dynamic> data) {
    final seen = <String>{};
    final result = <String>[];

    void addNormalized(String raw) {
      final trimmed = raw.trim();
      if (trimmed.isEmpty) return;
      final normalized = BarangaySectorHelper.normalizeSector(trimmed);
      if (normalized == 'Barangay Moonwalk' ||
          normalized == 'Other (Barangay Moonwalk)') {
        return;
      }
      final key = normalized.toLowerCase();
      if (seen.add(key)) {
        result.add(normalized);
      }
    }

    final rawList = data['targetSectors'];
    if (rawList is List) {
      for (final item in rawList) {
        if (item != null) addNormalized(item.toString());
      }
    }

    if (result.isEmpty) {
      final legacyRaw =
          ((data['sector'] ?? data['targetSector']) as String? ?? '').trim();
      if (legacyRaw.isNotEmpty && !legacyRaw.toLowerCase().contains('all')) {
        // Guard against already-formatted summaries like "A, B +1 more".
        if (!legacyRaw.contains(',') && !legacyRaw.contains(' within ')) {
          addNormalized(legacyRaw);
        }
      }
    }

    return result;
  }

  static String formatRadiusLabel(num radiusMeters) {
    final r = radiusMeters.round();
    if (r >= 1000) {
      final km = r / 1000.0;
      return '${km.toStringAsFixed(r % 1000 == 0 ? 0 : 1)} km';
    }
    return '${r}m';
  }

  /// Builds a concise, human-readable summary label for display on siren cards,
  /// resident alerts, notifications, and audit logs.
  static String formatCoverageSummary({
    required SirenTargetMode mode,
    List<String> targetSectors = const [],
    String? radiusAnchorLabel,
    double? targetLat,
    double? targetLng,
    int? radiusMeters,
  }) {
    switch (mode) {
      case SirenTargetMode.all:
        return 'All Barangay Moonwalk';
      case SirenTargetMode.sectors:
        final cleaned =
            targetSectors.map((e) => e.trim()).where((e) => e.isNotEmpty).toList();
        if (cleaned.isEmpty) return 'All Barangay Moonwalk';
        if (cleaned.length <= 2) return cleaned.join(', ');
        return '${cleaned[0]}, ${cleaned[1]} +${cleaned.length - 2} more';
      case SirenTargetMode.radius:
        final radiusStr = formatRadiusLabel(radiusMeters ?? 500);
        final anchor = radiusAnchorLabel?.trim();
        if (anchor != null && anchor.isNotEmpty) {
          return '$radiusStr radius of $anchor';
        }
        if (targetLat != null && targetLng != null) {
          return '$radiusStr radius of Pin (${targetLat.toStringAsFixed(4)}, ${targetLng.toStringAsFixed(4)})';
        }
        return '$radiusStr radius alert';
    }
  }

  /// Formats a human-readable coverage summary directly from a Firestore
  /// broadcast document.
  static String formatCoverageFromData(Map<String, dynamic> data) {
    final mode = resolveMode(data);
    switch (mode) {
      case SirenTargetMode.all:
        return 'All Barangay Moonwalk';
      case SirenTargetMode.sectors:
        final sectors = resolveTargetSectors(data);
        if (sectors.isEmpty) {
          final raw =
              ((data['sector'] ?? data['targetSector']) as String? ?? '').trim();
          return raw.isNotEmpty ? raw : 'All Barangay Moonwalk';
        }
        return formatCoverageSummary(
          mode: SirenTargetMode.sectors,
          targetSectors: sectors,
        );
      case SirenTargetMode.radius:
        final lat = (data['targetLat'] as num?)?.toDouble();
        final lng = (data['targetLng'] as num?)?.toDouble();
        final radius = (data['radiusMeters'] as num?)?.round() ?? 500;
        final anchor = (data['radiusAnchor'] as String?)?.trim();
        return formatCoverageSummary(
          mode: SirenTargetMode.radius,
          radiusAnchorLabel: anchor,
          targetLat: lat,
          targetLng: lng,
          radiusMeters: radius,
        );
    }
  }

  /// Evaluates whether a resident should receive a siren alert using hybrid
  /// targeting: live GPS when available, plus registered `barangayArea` /
  /// address fallback.
  static bool shouldDeliverSiren({
    required Map<String, dynamic> broadcastData,
    double? userLat,
    double? userLng,
    String? userBarangayArea,
    String? userAddress,
  }) {
    final mode = resolveMode(broadcastData);
    if (mode == SirenTargetMode.all) return true;

    final hasGps = userLat != null &&
        userLng != null &&
        (userLat != 0.0 || userLng != 0.0);

    final rawArea =
        (userBarangayArea != null && userBarangayArea.trim().isNotEmpty)
            ? userBarangayArea.trim()
            : (userAddress?.trim() ?? '');
    final normalizedUserArea =
        rawArea.isEmpty ? '' : BarangaySectorHelper.normalizeSector(rawArea);
    final hasSpecificRegisteredArea = normalizedUserArea.isNotEmpty &&
        normalizedUserArea != 'Barangay Moonwalk' &&
        normalizedUserArea != 'Other (Barangay Moonwalk)';

    if (mode == SirenTargetMode.sectors) {
      final targets = resolveTargetSectors(broadcastData);
      if (targets.isEmpty) return true; // fail-safe

      final targetSet = targets.map((s) => s.toLowerCase()).toSet();

      if (hasSpecificRegisteredArea &&
          targetSet.contains(normalizedUserArea.toLowerCase())) {
        return true;
      }

      if (hasGps) {
        for (final target in targets) {
          final centroid = centroidForSector(target);
          if (centroid == null) continue;
          if (haversineMeters(userLat, userLng, centroid.lat, centroid.lng) <=
              defaultVillageRadiusMeters) {
            return true;
          }
        }

        final closest = BarangaySectorHelper.findClosestSector(userLat, userLng);
        final closestName = (closest['sector'] as String? ?? '').toLowerCase();
        final closestLat = (closest['lat'] as num?)?.toDouble();
        final closestLng = (closest['lng'] as num?)?.toDouble();
        if (targetSet.contains(closestName) &&
            closestLat != null &&
            closestLng != null &&
            haversineMeters(userLat, userLng, closestLat, closestLng) <=
                closestSectorMatchMaxMeters) {
          return true;
        }
        return false;
      }

      if (!hasSpecificRegisteredArea) {
        return true; // fail-safe when neither GPS nor registered village exists
      }
      return false;
    }

    // SirenTargetMode.radius
    final targetLat = (broadcastData['targetLat'] as num?)?.toDouble();
    final targetLng = (broadcastData['targetLng'] as num?)?.toDouble();
    final radiusMeters =
        (broadcastData['radiusMeters'] as num?)?.toDouble() ?? 500.0;
    if (targetLat == null || targetLng == null) return true; // fail-safe

    if (hasGps) {
      return haversineMeters(userLat, userLng, targetLat, targetLng) <=
          radiusMeters;
    }

    final centroid = centroidForSector(rawArea);
    if (centroid != null) {
      return haversineMeters(centroid.lat, centroid.lng, targetLat, targetLng) <=
          radiusMeters + registeredVillageRadiusToleranceMeters;
    }

    return true; // fail-safe when neither GPS nor village centroid is known
  }

  /// Computes Google Maps circle overlays for an active broadcast document.
  static List<({String idSuffix, double lat, double lng, double radiusMeters})>
      mapCirclesForBroadcast(Map<String, dynamic> data) {
    final mode = resolveMode(data);
    switch (mode) {
      case SirenTargetMode.all:
        return [
          (
            idSuffix: 'all',
            lat: allBarangayLat,
            lng: allBarangayLng,
            radiusMeters: allBarangayRadiusMeters,
          ),
        ];
      case SirenTargetMode.sectors:
        final targets = resolveTargetSectors(data);
        final circles =
            <({String idSuffix, double lat, double lng, double radiusMeters})>[];
        for (int i = 0; i < targets.length; i++) {
          final centroid = centroidForSector(targets[i]);
          if (centroid == null) continue;
          circles.add((
            idSuffix: 'sector_$i',
            lat: centroid.lat,
            lng: centroid.lng,
            radiusMeters: defaultVillageRadiusMeters,
          ));
        }
        if (circles.isNotEmpty) return circles;
        return [
          (
            idSuffix: 'all',
            lat: allBarangayLat,
            lng: allBarangayLng,
            radiusMeters: allBarangayRadiusMeters,
          ),
        ];
      case SirenTargetMode.radius:
        final targetLat = (data['targetLat'] as num?)?.toDouble();
        final targetLng = (data['targetLng'] as num?)?.toDouble();
        final radiusMeters =
            (data['radiusMeters'] as num?)?.toDouble() ?? 500.0;
        if (targetLat != null && targetLng != null) {
          return [
            (
              idSuffix: 'radius',
              lat: targetLat,
              lng: targetLng,
              radiusMeters: radiusMeters,
            ),
          ];
        }
        return [
          (
            idSuffix: 'all',
            lat: allBarangayLat,
            lng: allBarangayLng,
            radiusMeters: allBarangayRadiusMeters,
          ),
        ];
    }
  }
}
