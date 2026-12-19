import 'dart:convert';

import 'package:excel/excel.dart';
import 'package:flutter/material.dart' show DateTimeRange;
import 'package:flutter_test/flutter_test.dart';
import 'package:community_safety_app/features/admin_dashboard/domain/entities/audit_log_entity.dart';
import 'package:community_safety_app/features/admin_dashboard/presentation/helpers/audit_log_exports.dart';

final _sampleLogs = [
  AuditLogEntity(
    id: 'log-1',
    timestamp: DateTime(2026, 11, 10, 9, 0),
    adminName: 'Zara Reyes',
    adminEmail: 'zara@moonwalk.gov.ph',
    actionType: 'STATUS_UPDATE',
    targetId: 'INC-101',
    details: 'Map Dispatch: Changed case status to "in_progress"',
  ),
  AuditLogEntity(
    id: 'log-2',
    timestamp: DateTime(2026, 11, 15, 14, 30),
    adminName: 'Alex Santos',
    adminEmail: 'alex@moonwalk.gov.ph',
    actionType: 'Emergency Siren',
    targetId: 'BR-202',
    details: 'Transmitted flood evacuation siren for Airport Village',
  ),
  AuditLogEntity(
    id: 'log-3',
    timestamp: DateTime(2026, 11, 20, 18, 45),
    adminName: 'Maria Cruz',
    adminEmail: 'maria@moonwalk.gov.ph',
    actionType: 'Citizen Moderation',
    targetId: 'USR-303',
    details: 'Verified citizen residency after reviewing ID',
  ),
];

void main() {
  group('AuditLogExports.resolveDateRange', () {
    final now = DateTime(2026, 11, 20, 15, 30);

    test('allRecent returns null bounds', () {
      final range = AuditLogExports.resolveDateRange(
        AuditLogDatePreset.allRecent,
        now: now,
      );
      expect(range.start, isNull);
      expect(range.end, isNull);
    });

    test('today spans 00:00:00.000 to 23:59:59.999', () {
      final range = AuditLogExports.resolveDateRange(
        AuditLogDatePreset.today,
        now: now,
      );
      expect(range.start, DateTime(2026, 11, 20, 0, 0, 0, 0));
      expect(range.end, DateTime(2026, 11, 20, 23, 59, 59, 999));
    });

    test('last7Days includes today and 6 prior days', () {
      final range = AuditLogExports.resolveDateRange(
        AuditLogDatePreset.last7Days,
        now: now,
      );
      expect(range.start, DateTime(2026, 11, 14, 0, 0, 0, 0));
      expect(range.end, DateTime(2026, 11, 20, 23, 59, 59, 999));
    });

    test('thisMonth starts on day 1 of current month', () {
      final range = AuditLogExports.resolveDateRange(
        AuditLogDatePreset.thisMonth,
        now: now,
      );
      expect(range.start, DateTime(2026, 11, 1, 0, 0, 0, 0));
      expect(range.end, DateTime(2026, 11, 20, 23, 59, 59, 999));
    });

    test('last30Days includes today and 29 prior days', () {
      final range = AuditLogExports.resolveDateRange(
        AuditLogDatePreset.last30Days,
        now: now,
      );
      expect(range.start, DateTime(2026, 10, 22, 0, 0, 0, 0));
      expect(range.end, DateTime(2026, 11, 20, 23, 59, 59, 999));
    });

    test('last3Months starts on day 1 two months prior', () {
      final range = AuditLogExports.resolveDateRange(
        AuditLogDatePreset.last3Months,
        now: now,
      );
      expect(range.start, DateTime(2026, 9, 1, 0, 0, 0, 0));
      expect(range.end, DateTime(2026, 11, 20, 23, 59, 59, 999));
    });

    test('custom normalizes start and end times', () {
      final range = AuditLogExports.resolveDateRange(
        AuditLogDatePreset.custom,
        now: now,
        customRange: DateTimeRange(
          start: DateTime(2026, 11, 1, 11, 22),
          end: DateTime(2026, 11, 30, 3, 44),
        ),
      );
      expect(range.start, DateTime(2026, 11, 1, 0, 0, 0, 0));
      expect(range.end, DateTime(2026, 11, 30, 23, 59, 59, 999));
    });
  });

  group('AuditLogExports.normalizeActionType & filterAndSortLogs', () {
    test('normalizes legacy STATUS_UPDATE', () {
      expect(AuditLogExports.normalizeActionType('STATUS_UPDATE'), 'Status Update');
      expect(AuditLogExports.normalizeActionType('status_update'), 'Status Update');
      expect(AuditLogExports.normalizeActionType('Emergency Siren'), 'Emergency Siren');
    });

    test('matches legacy STATUS_UPDATE when filtering by Status Update', () {
      final result = AuditLogExports.filterAndSortLogs(
        _sampleLogs,
        actionFilter: 'Status Update',
      );
      expect(result.map((e) => e.id).toList(), ['log-1']);
    });

    test('filters by search query across fields', () {
      final result = AuditLogExports.filterAndSortLogs(
        _sampleLogs,
        searchQuery: 'airport village',
      );
      expect(result.map((e) => e.id).toList(), ['log-2']);
    });

    test('sorts by all 4 sort options', () {
      expect(
        AuditLogExports.filterAndSortLogs(
          _sampleLogs,
          sortBy: AuditLogSortOption.newestFirst,
        ).map((e) => e.id).toList(),
        ['log-3', 'log-2', 'log-1'],
      );
      expect(
        AuditLogExports.filterAndSortLogs(
          _sampleLogs,
          sortBy: AuditLogSortOption.oldestFirst,
        ).map((e) => e.id).toList(),
        ['log-1', 'log-2', 'log-3'],
      );
      expect(
        AuditLogExports.filterAndSortLogs(
          _sampleLogs,
          sortBy: AuditLogSortOption.adminAZ,
        ).map((e) => e.adminName).toList(),
        ['Alex Santos', 'Maria Cruz', 'Zara Reyes'],
      );
      expect(
        AuditLogExports.filterAndSortLogs(
          _sampleLogs,
          sortBy: AuditLogSortOption.actionAZ,
        ).map((e) => AuditLogExports.normalizeActionType(e.actionType)).toList(),
        ['Citizen Moderation', 'Emergency Siren', 'Status Update'],
      );
    });
  });

  group('AuditLogExports serialization & filenames', () {
    test('buildFilename formats dated and all-recent names', () {
      expect(
        AuditLogExports.buildFilename(
          extension: 'xlsx',
          startDate: DateTime(2026, 11, 1),
          endDate: DateTime(2026, 11, 30),
        ),
        'Barangay_Moonwalk_Audit_2026-11-01_to_2026-11-30.xlsx',
      );
      expect(
        AuditLogExports.buildFilename(
          extension: '.csv',
          now: DateTime(2026, 12, 19),
        ),
        'Barangay_Moonwalk_Audit_AllRecent_2026-12-19.csv',
      );
    });

    test('toCsvBytes includes headers and normalized action types', () {
      final csv = utf8.decode(AuditLogExports.toCsvBytes(_sampleLogs));
      expect(csv, contains('Log ID,Timestamp,Admin Name,Admin Email,Action Type,Target ID,Operational Details'));
      expect(csv, contains('Status Update'));
      expect(csv, isNot(contains('STATUS_UPDATE')));
    });

    test('toExcelBytes produces a valid Audit Logs worksheet', () {
      final bytes = AuditLogExports.toExcelBytes(_sampleLogs);
      final sheet = Excel.decodeBytes(bytes).tables['Audit Logs']!;
      expect(sheet.maxRows, 4);
      expect(sheet.rows[0][0]?.value.toString(), 'Log ID');
      expect(sheet.rows[1][4]?.value.toString(), 'Status Update');
      expect(sheet.rows[2][2]?.value.toString(), 'Alex Santos');
    });

    test('toPdfBytes produces a valid PDF document', () async {
      final bytes = await AuditLogExports.toPdfBytes(
        _sampleLogs,
        rangeLabel: 'Nov 1, 2026 – Nov 30, 2026',
        generatedAt: DateTime(2026, 12, 1, 9, 0),
      );
      expect(ascii.decode(bytes.sublist(0, 5)), '%PDF-');
      expect(bytes.length, greaterThan(1500));
    });
  });
}
