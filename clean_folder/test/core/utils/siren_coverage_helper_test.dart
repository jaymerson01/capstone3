import 'package:flutter_test/flutter_test.dart';
import 'package:community_safety_app/core/utils/siren_coverage_helper.dart';

void main() {
  group('SirenCoverageHelper.haversineMeters', () {
    test('returns 0 for identical coordinates', () {
      expect(
        SirenCoverageHelper.haversineMeters(14.4918, 121.0147, 14.4918, 121.0147),
        closeTo(0, 0.01),
      );
    });

    test('calculates realistic distance across Barangay Moonwalk villages', () {
      // Moonwalk Village Phase 1 (14.4998, 121.0156) to Multinational Village (14.4883, 121.0031)
      final dist = SirenCoverageHelper.haversineMeters(
        14.4998,
        121.0156,
        14.4883,
        121.0031,
      );
      expect(dist, greaterThan(1500));
      expect(dist, lessThan(2100));
    });
  });

  group('SirenCoverageHelper.resolveMode', () {
    test('respects explicit targetMode values', () {
      expect(
        SirenCoverageHelper.resolveMode({'targetMode': 'all'}),
        SirenTargetMode.all,
      );
      expect(
        SirenCoverageHelper.resolveMode({'targetMode': 'sectors'}),
        SirenTargetMode.sectors,
      );
      expect(
        SirenCoverageHelper.resolveMode({'targetMode': 'radius'}),
        SirenTargetMode.radius,
      );
    });

    test('infers mode for legacy broadcast documents without targetMode', () {
      expect(
        SirenCoverageHelper.resolveMode({'sector': 'All Barangay Moonwalk'}),
        SirenTargetMode.all,
      );
      expect(
        SirenCoverageHelper.resolveMode({'sector': 'Airport Village'}),
        SirenTargetMode.sectors,
      );
      expect(
        SirenCoverageHelper.resolveMode({
          'targetLat': 14.4998,
          'targetLng': 121.0156,
          'radiusMeters': 500,
        }),
        SirenTargetMode.radius,
      );
    });
  });

  group('SirenCoverageHelper.shouldDeliverSiren', () {
    test('all mode delivers to everyone', () {
      expect(
        SirenCoverageHelper.shouldDeliverSiren(
          broadcastData: {'targetMode': 'all'},
          userLat: 14.4883,
          userLng: 121.0031,
          userBarangayArea: 'Multinational Village',
        ),
        isTrue,
      );
    });

    test('sectors mode matches registered village or live GPS', () {
      final broadcast = {
        'targetMode': 'sectors',
        'targetSectors': ['Airport Village', 'Cecilia Village'],
      };

      // Registered village match without GPS
      expect(
        SirenCoverageHelper.shouldDeliverSiren(
          broadcastData: broadcast,
          userBarangayArea: 'Airport Village',
        ),
        isTrue,
      );

      // Live GPS match even if registered in another village
      expect(
        SirenCoverageHelper.shouldDeliverSiren(
          broadcastData: broadcast,
          userLat: 14.4914,
          userLng: 121.0191,
          userBarangayArea: 'Multinational Village',
        ),
        isTrue,
      );

      // Outside both registered village and GPS range
      expect(
        SirenCoverageHelper.shouldDeliverSiren(
          broadcastData: broadcast,
          userLat: 14.4883,
          userLng: 121.0031,
          userBarangayArea: 'Multinational Village',
        ),
        isFalse,
      );

      // Registered elsewhere, no GPS -> do not alert
      expect(
        SirenCoverageHelper.shouldDeliverSiren(
          broadcastData: broadcast,
          userBarangayArea: 'Multinational Village',
        ),
        isFalse,
      );

      // Unknown profile and no GPS -> fail-safe true
      expect(
        SirenCoverageHelper.shouldDeliverSiren(
          broadcastData: broadcast,
        ),
        isTrue,
      );
    });

    test('radius mode checks live GPS strictly and village centroid with tolerance', () {
      final broadcast = {
        'targetMode': 'radius',
        'targetLat': 14.4998,
        'targetLng': 121.0156,
        'radiusMeters': 500,
        'radiusAnchor': 'Moonwalk Village Phase 1',
      };

      // GPS inside 500m
      expect(
        SirenCoverageHelper.shouldDeliverSiren(
          broadcastData: broadcast,
          userLat: 14.4990,
          userLng: 121.0156,
          userBarangayArea: 'Multinational Village',
        ),
        isTrue,
      );

      // GPS far outside 500m
      expect(
        SirenCoverageHelper.shouldDeliverSiren(
          broadcastData: broadcast,
          userLat: 14.4883,
          userLng: 121.0031,
          userBarangayArea: 'Moonwalk Village Phase 1',
        ),
        isFalse,
      );

      // Fallback without GPS: exact anchor village matches
      expect(
        SirenCoverageHelper.shouldDeliverSiren(
          broadcastData: broadcast,
          userBarangayArea: 'Moonwalk Village Phase 1',
        ),
        isTrue,
      );

      // Fallback without GPS: far village rejected
      expect(
        SirenCoverageHelper.shouldDeliverSiren(
          broadcastData: broadcast,
          userBarangayArea: 'Multinational Village',
        ),
        isFalse,
      );

      // Fallback without GPS or recognized village -> fail-safe true
      expect(
        SirenCoverageHelper.shouldDeliverSiren(
          broadcastData: broadcast,
        ),
        isTrue,
      );
    });
  });

  group('SirenCoverageHelper.formatCoverageSummary & mapCirclesForBroadcast', () {
    test('formats summaries cleanly for all 3 modes', () {
      expect(
        SirenCoverageHelper.formatCoverageSummary(mode: SirenTargetMode.all),
        'All Barangay Moonwalk',
      );
      expect(
        SirenCoverageHelper.formatCoverageSummary(
          mode: SirenTargetMode.sectors,
          targetSectors: ['Airport Village', 'Cecilia Village'],
        ),
        'Airport Village, Cecilia Village',
      );
      expect(
        SirenCoverageHelper.formatCoverageSummary(
          mode: SirenTargetMode.sectors,
          targetSectors: [
            'Airport Village',
            'Cecilia Village',
            'Scarlet Homes',
            'Romvi Subdivision',
          ],
        ),
        'Airport Village, Cecilia Village +2 more',
      );
      expect(
        SirenCoverageHelper.formatCoverageSummary(
          mode: SirenTargetMode.radius,
          radiusAnchorLabel: 'Moonwalk Village Phase 1',
          radiusMeters: 1000,
        ),
        '1 km radius of Moonwalk Village Phase 1',
      );
      expect(
        SirenCoverageHelper.formatCoverageSummary(
          mode: SirenTargetMode.radius,
          targetLat: 14.4998,
          targetLng: 121.0156,
          radiusMeters: 250,
        ),
        '250m radius of Pin (14.4998, 121.0156)',
      );
    });

    test('builds expected map circle descriptors', () {
      final allCircles = SirenCoverageHelper.mapCirclesForBroadcast({
        'targetMode': 'all',
      });
      expect(allCircles.length, 1);
      expect(
        allCircles.first.radiusMeters,
        SirenCoverageHelper.allBarangayRadiusMeters,
      );

      final sectorCircles = SirenCoverageHelper.mapCirclesForBroadcast({
        'targetMode': 'sectors',
        'targetSectors': ['Airport Village', 'Multinational Village'],
      });
      expect(sectorCircles.length, 2);
      expect(sectorCircles[0].lat, closeTo(14.4914, 0.0001));
      expect(sectorCircles[1].lat, closeTo(14.4883, 0.0001));

      final radiusCircles = SirenCoverageHelper.mapCirclesForBroadcast({
        'targetMode': 'radius',
        'targetLat': 14.4950,
        'targetLng': 121.0110,
        'radiusMeters': 1500,
      });
      expect(radiusCircles.length, 1);
      expect(radiusCircles.first.radiusMeters, 1500);
      expect(radiusCircles.first.lat, 14.4950);
    });
  });
}
