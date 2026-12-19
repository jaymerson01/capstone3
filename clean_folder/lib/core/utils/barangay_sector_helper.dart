class BarangaySectorHelper {
  const BarangaySectorHelper._();

  /// Official Barangay Moonwalk villages/subdivisions aligned 1:1 with the
  /// RESQ Survey Questionnaire, plus an "Other" fallback for unlisted streets.
  static const List<String> recognizedSectors = [
    'Airport Village',
    'Ambassador Hills Village',
    'Armstrong Villas',
    'Brentwood Heights',
    'Bricktown Subdivision',
    'Cecilia Village',
    'Cristina Village',
    'Cristina Village 2',
    'Moonwalk Village Phase 1',
    'Moonwalk Village Phase II',
    'Moonwalk Village Phase III',
    'Multinational Village',
    'Romvi Subdivision',
    'San Agustin Village',
    'Scarlet Homes',
    'Sherwood Heights',
    'St. Francis Subdivision',
    'Other (Barangay Moonwalk)',
  ];

  /// Known center coordinates for each Barangay Moonwalk village/subdivision
  /// used for offline reverse-geocoding, map centering, and sector-based alerts.
  static const List<Map<String, dynamic>> sectorCentroids = [
    {
      'sector': 'Airport Village',
      'lat': 14.4914,
      'lng': 121.0191,
      'address': 'Airport Village, Barangay Moonwalk, Parañaque City',
    },
    {
      'sector': 'Ambassador Hills Village',
      'lat': 14.4953,
      'lng': 121.0108,
      'address': 'Ambassador Hills Village, Barangay Moonwalk, Parañaque City',
    },
    {
      'sector': 'Armstrong Villas',
      'lat': 14.4985,
      'lng': 121.0148,
      'address': 'Armstrong Villas, Barangay Moonwalk, Parañaque City',
    },
    {
      'sector': 'Brentwood Heights',
      'lat': 14.4903,
      'lng': 121.0125,
      'address': 'Brentwood Heights, Barangay Moonwalk, Parañaque City',
    },
    {
      'sector': 'Bricktown Subdivision',
      'lat': 14.4965,
      'lng': 121.0140,
      'address': 'Bricktown Subdivision, Barangay Moonwalk, Parañaque City',
    },
    {
      'sector': 'Cecilia Village',
      'lat': 14.4894,
      'lng': 121.0183,
      'address': 'Cecilia Village, Barangay Moonwalk, Parañaque City',
    },
    {
      'sector': 'Cristina Village',
      'lat': 14.4960,
      'lng': 121.0095,
      'address': 'Cristina Village, Barangay Moonwalk, Parañaque City',
    },
    {
      'sector': 'Cristina Village 2',
      'lat': 14.4968,
      'lng': 121.0102,
      'address': 'Cristina Village 2, Barangay Moonwalk, Parañaque City',
    },
    {
      'sector': 'Moonwalk Village Phase 1',
      'lat': 14.4998,
      'lng': 121.0156,
      'address': 'Moonwalk Village Phase 1, Barangay Moonwalk, Parañaque City',
    },
    {
      'sector': 'Moonwalk Village Phase II',
      'lat': 14.4975,
      'lng': 121.0165,
      'address': 'Moonwalk Village Phase II, Barangay Moonwalk, Parañaque City',
    },
    {
      'sector': 'Moonwalk Village Phase III',
      'lat': 14.4945,
      'lng': 121.0160,
      'address': 'Moonwalk Village Phase III, Barangay Moonwalk, Parañaque City',
    },
    {
      'sector': 'Multinational Village',
      'lat': 14.4883,
      'lng': 121.0031,
      'address': 'Multinational Village, Barangay Moonwalk, Parañaque City',
    },
    {
      'sector': 'Romvi Subdivision',
      'lat': 14.4950,
      'lng': 121.0110,
      'address': 'Romvi Subdivision, Barangay Moonwalk, Parañaque City',
    },
    {
      'sector': 'San Agustin Village',
      'lat': 14.4886,
      'lng': 121.0089,
      'address': 'San Agustin Village, Barangay Moonwalk, Parañaque City',
    },
    {
      'sector': 'Scarlet Homes',
      'lat': 14.4867,
      'lng': 121.0172,
      'address': 'Scarlet Homes, Barangay Moonwalk, Parañaque City',
    },
    {
      'sector': 'Sherwood Heights',
      'lat': 14.4890,
      'lng': 121.0055,
      'address': 'Sherwood Heights, Barangay Moonwalk, Parañaque City',
    },
    {
      'sector': 'St. Francis Subdivision',
      'lat': 14.4892,
      'lng': 121.0097,
      'address': 'St. Francis Subdivision, Barangay Moonwalk, Parañaque City',
    },
    {
      'sector': 'Other (Barangay Moonwalk)',
      'lat': 14.4918,
      'lng': 121.0147,
      'address': 'Barangay Moonwalk, Parañaque City',
    },
  ];

  /// Finds the closest recognized Barangay Moonwalk village/subdivision based
  /// on coordinates. Skips the generic "Other" entry unless no specific village
  /// is available.
  static Map<String, dynamic> findClosestSector(double lat, double lng) {
    final specific = sectorCentroids
        .where((s) => s['sector'] != 'Other (Barangay Moonwalk)')
        .toList();
    final pool = specific.isNotEmpty ? specific : sectorCentroids;

    if (pool.isEmpty) {
      return {
        'sector': 'Other (Barangay Moonwalk)',
        'address': 'Barangay Moonwalk, Parañaque City',
      };
    }

    Map<String, dynamic> closest = pool.first;
    double minDistanceSquared = double.infinity;

    for (final s in pool) {
      final sLat = s['lat'] as double;
      final sLng = s['lng'] as double;
      final dLat = lat - sLat;
      final dLng = lng - sLng;
      final distSq = (dLat * dLat) + (dLng * dLng);

      if (distSq < minDistanceSquared) {
        minDistanceSquared = distSq;
        closest = s;
      }
    }

    return closest;
  }

  /// Checks whether a location string is just raw coordinates or "Pinned Location (...)"
  static bool isRawCoordinateOrGeneric(String? text) {
    if (text == null || text.trim().isEmpty) return true;
    final trimmed = text.trim();
    if (trimmed.startsWith('Pinned Location') ||
        trimmed.startsWith('GPS (') ||
        trimmed.startsWith('GPS Coordinates:')) {
      return true;
    }
    // Matches e.g. "14.485100, 121.011600" or "(14.4851, 121.0116)"
    final clean = trimmed.replaceAll(RegExp(r'[()\[\]]'), '').trim();
    final coordPattern = RegExp(r'^-?\d+\.\d+[\s,]+-?\d+\.\d+$');
    return coordPattern.hasMatch(clean);
  }

  /// Returns a clean, human-readable address from an incident or coordinate.
  static String formatReadableAddress({
    String? resolvedAddress,
    String? areaSector,
    double? latitude,
    double? longitude,
  }) {
    if (resolvedAddress != null &&
        resolvedAddress.trim().isNotEmpty &&
        !isRawCoordinateOrGeneric(resolvedAddress)) {
      return resolvedAddress.trim();
    }

    if (areaSector != null &&
        areaSector.trim().isNotEmpty &&
        !isRawCoordinateOrGeneric(areaSector)) {
      final normSector = normalizeSector(areaSector);
      if (normSector == 'Other (Barangay Moonwalk)' ||
          normSector == 'Barangay Moonwalk') {
        return 'Barangay Moonwalk, Parañaque City';
      }
      return "$normSector, Barangay Moonwalk, Parañaque City";
    }

    if (latitude != null &&
        longitude != null &&
        (latitude != 0.0 || longitude != 0.0)) {
      final nearest = findClosestSector(latitude, longitude);
      return nearest['address'] as String;
    }

    return "Barangay Moonwalk, Parañaque City";
  }

  /// Normalizes any raw address or sector string into one of the official
  /// Barangay Moonwalk village names (or cleaned neighborhood name) for
  /// accurate chart aggregation and backward compatibility with legacy records.
  static String normalizeSector(String? rawSector, [String? fallbackAddress]) {
    String input = (rawSector != null && rawSector.trim().isNotEmpty)
        ? rawSector.trim()
        : (fallbackAddress != null && fallbackAddress.trim().isNotEmpty
            ? fallbackAddress.trim()
            : '');

    if (input.isEmpty) {
      return 'Barangay Moonwalk';
    }

    final exactLower = input.toLowerCase();
    if (exactLower == 'other (barangay moonwalk)') {
      return 'Other (Barangay Moonwalk)';
    }

    // 1. Strip landmark notes in parentheses, e.g. "(Near Gate 1)" -> ""
    input = input.replaceAll(RegExp(r'\(.*?\)'), '').trim();

    // 2. Remove bullet separators, e.g. "Gate 1 • Moonwalk"
    if (input.contains('•')) {
      final parts = input.split('•');
      input = parts.first.trim();
    }

    final lower = input.toLowerCase();

    // 3. Match against the 17 official Barangay Moonwalk villages/subdivisions.
    // Specific numbered phases / suffixes are checked before shorter prefixes.
    if (lower.contains('airport village')) {
      return 'Airport Village';
    }
    if (lower.contains('ambassador hills')) {
      return 'Ambassador Hills Village';
    }
    if (lower.contains('armstrong')) {
      return 'Armstrong Villas';
    }
    if (lower.contains('brentwood')) {
      return 'Brentwood Heights';
    }
    if (lower.contains('bricktown')) {
      return 'Bricktown Subdivision';
    }
    if (lower.contains('cecilia')) {
      return 'Cecilia Village';
    }
    if (lower.contains('cristina village 2') || lower.contains('cristina 2')) {
      return 'Cristina Village 2';
    }
    if (lower.contains('cristina')) {
      return 'Cristina Village';
    }
    if (lower.contains('phase iii') || lower.contains('phase 3')) {
      return 'Moonwalk Village Phase III';
    }
    if (lower.contains('phase ii') || lower.contains('phase 2')) {
      return 'Moonwalk Village Phase II';
    }
    if (lower.contains('phase i') || lower.contains('phase 1')) {
      return 'Moonwalk Village Phase 1';
    }
    if (lower.contains('multinational')) {
      return 'Multinational Village';
    }
    if (lower.contains('romvi')) {
      return 'Romvi Subdivision';
    }
    if (lower.contains('san agustin')) {
      return 'San Agustin Village';
    }
    if (lower.contains('scarlet')) {
      return 'Scarlet Homes';
    }
    if (lower.contains('sherwood')) {
      return 'Sherwood Heights';
    }
    if (lower.contains('st. francis') ||
        lower.contains('st francis') ||
        lower.contains('st, francis')) {
      return 'St. Francis Subdivision';
    }

    // Legacy "Moonwalk Proper" / "Moonwalk Core" records map to Phase 1
    if (lower.contains('moonwalk proper') || lower.contains('moonwalk core')) {
      return 'Moonwalk Village Phase 1';
    }

    // 4. Strip boilerplate city and region names
    String cleaned = input;
    final removals = [
      ', parañaque city',
      ', paranaque city',
      ', parañaque',
      ', paranaque',
      'parañaque city',
      'paranaque city',
      'parañaque',
      'paranaque',
      ', metro manila',
      'metro manila',
      ', southern manila district',
      ', ncr',
      ', philippines',
      'philippines',
      'barangay moonwalk',
      'moonwalk',
    ];

    for (final r in removals) {
      cleaned = cleaned.replaceAll(RegExp(r, caseSensitive: false), '').trim();
    }

    // Strip trailing or leading commas/dashes/spaces
    cleaned = cleaned.replaceAll(RegExp(r'^[\s,\-]+|[\s,\-]+$'), '').trim();

    // If cleaned contains comma (e.g. "Subic Street, Villa San Antonio"), take the compound/neighborhood part
    if (cleaned.contains(',')) {
      final segments = cleaned
          .split(',')
          .map((s) => s.trim())
          .where((s) => s.isNotEmpty)
          .toList();
      if (segments.length >= 2) {
        cleaned = segments.last;
      } else if (segments.isNotEmpty) {
        cleaned = segments.first;
      }
    }

    // Strip numeric street numbers at beginning (e.g. "1709 E Rodriguez" -> "E Rodriguez")
    cleaned = cleaned.replaceFirst(RegExp(r'^\d+[\s\-/]+'), '').trim();

    if (cleaned.isEmpty || RegExp(r'^\d+$').hasMatch(cleaned)) {
      return 'Other (Barangay Moonwalk)';
    }

    // Convert to Title Case
    return cleaned
        .split(' ')
        .map((word) => word.isEmpty
            ? ''
            : '${word[0].toUpperCase()}${word.length > 1 ? word.substring(1).toLowerCase() : ''}')
        .join(' ')
        .trim();
  }
}
