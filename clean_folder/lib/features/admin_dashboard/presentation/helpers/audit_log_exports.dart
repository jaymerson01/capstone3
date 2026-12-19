import 'dart:convert';
import 'dart:typed_data';

import 'package:csv/csv.dart';
import 'package:excel/excel.dart';
import 'package:flutter/material.dart' show DateTimeRange;
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import 'package:community_safety_app/features/admin_dashboard/domain/entities/audit_log_entity.dart';

enum AuditLogDatePreset {
  allRecent('All Recent'),
  today('Today'),
  last7Days('Last 7 Days'),
  thisMonth('This Month'),
  last30Days('Last 30 Days'),
  last3Months('Last 3 Months'),
  custom('Custom Range');

  const AuditLogDatePreset(this.label);
  final String label;
}

enum AuditLogSortOption {
  newestFirst('Newest First'),
  oldestFirst('Oldest First'),
  adminAZ('Admin Officer (A–Z)'),
  actionAZ('Action Type (A–Z)');

  const AuditLogSortOption(this.label);
  final String label;
}

/// Date-range resolution, filtering, sorting, and CSV/Excel/PDF exports for
/// the administrative system audit ledger.
class AuditLogExports {
  const AuditLogExports._();

  static final DateFormat _timestampFmt = DateFormat('yyyy-MM-dd HH:mm:ss');
  static final DateFormat _fileDateFmt = DateFormat('yyyy-MM-dd');
  static final DateFormat _humanDateFmt = DateFormat('MMM d, yyyy');

  static const List<(String, double)> _excelColumns = [
    ('Log ID', 22),
    ('Timestamp', 20),
    ('Admin Name', 24),
    ('Admin Email', 28),
    ('Action Type', 22),
    ('Target ID', 22),
    ('Operational Details', 58),
  ];

  /// Computes inclusive local start (`00:00:00.000`) and end (`23:59:59.999`)
  /// bounds for [preset]. Returns `(null, null)` for `allRecent` or an unset
  /// `custom` range.
  static ({DateTime? start, DateTime? end}) resolveDateRange(
    AuditLogDatePreset preset, {
    DateTime? now,
    DateTimeRange? customRange,
  }) {
    final ref = now ?? DateTime.now();
    final todayStart = DateTime(ref.year, ref.month, ref.day);
    final todayEnd = DateTime(ref.year, ref.month, ref.day, 23, 59, 59, 999);

    return switch (preset) {
      AuditLogDatePreset.allRecent => (start: null, end: null),
      AuditLogDatePreset.today => (start: todayStart, end: todayEnd),
      AuditLogDatePreset.last7Days => (
          start: todayStart.subtract(const Duration(days: 6)),
          end: todayEnd,
        ),
      AuditLogDatePreset.thisMonth => (
          start: DateTime(ref.year, ref.month, 1),
          end: todayEnd,
        ),
      AuditLogDatePreset.last30Days => (
          start: todayStart.subtract(const Duration(days: 29)),
          end: todayEnd,
        ),
      AuditLogDatePreset.last3Months => (
          start: DateTime(ref.year, ref.month - 2, 1),
          end: todayEnd,
        ),
      AuditLogDatePreset.custom => customRange == null
          ? (start: null, end: null)
          : (
              start: DateTime(
                customRange.start.year,
                customRange.start.month,
                customRange.start.day,
              ),
              end: DateTime(
                customRange.end.year,
                customRange.end.month,
                customRange.end.day,
                23,
                59,
                59,
                999,
              ),
            ),
    };
  }

  /// Human-readable description of the active range for UI summaries and PDFs.
  static String formatRangeLabel(
    AuditLogDatePreset preset, {
    DateTime? start,
    DateTime? end,
  }) {
    if (start == null || end == null || preset == AuditLogDatePreset.allRecent) {
      return 'All Recent Entries';
    }
    return '${_humanDateFmt.format(start)} – ${_humanDateFmt.format(end)}';
  }

  /// Maps legacy action identifiers (such as `'STATUS_UPDATE'`) to canonical
  /// display labels so filter chips and exports stay consistent.
  static String normalizeActionType(String actionType) {
    final trimmed = actionType.trim();
    if (trimmed.toLowerCase() == 'status_update') {
      return 'Status Update';
    }
    return trimmed;
  }

  /// Returns a filtered and sorted copy of [logs].
  static List<AuditLogEntity> filterAndSortLogs(
    List<AuditLogEntity> logs, {
    String searchQuery = '',
    String actionFilter = 'All',
    AuditLogSortOption sortBy = AuditLogSortOption.newestFirst,
  }) {
    final q = searchQuery.trim().toLowerCase();
    final filterLower = actionFilter.trim().toLowerCase();

    final filtered = logs.where((log) {
      final normalizedAction = normalizeActionType(log.actionType);
      final matchesSearch = q.isEmpty ||
          log.adminName.toLowerCase().contains(q) ||
          log.adminEmail.toLowerCase().contains(q) ||
          log.actionType.toLowerCase().contains(q) ||
          normalizedAction.toLowerCase().contains(q) ||
          log.details.toLowerCase().contains(q) ||
          (log.targetId ?? '').toLowerCase().contains(q);

      final matchesAction = actionFilter == 'All' ||
          normalizedAction.toLowerCase() == filterLower;

      return matchesSearch && matchesAction;
    }).toList();

    filtered.sort((a, b) {
      return switch (sortBy) {
        AuditLogSortOption.newestFirst => b.timestamp.compareTo(a.timestamp),
        AuditLogSortOption.oldestFirst => a.timestamp.compareTo(b.timestamp),
        AuditLogSortOption.adminAZ => () {
            final cmp = a.adminName.toLowerCase().compareTo(
                  b.adminName.toLowerCase(),
                );
            return cmp != 0 ? cmp : b.timestamp.compareTo(a.timestamp);
          }(),
        AuditLogSortOption.actionAZ => () {
            final cmp = normalizeActionType(a.actionType).toLowerCase().compareTo(
                  normalizeActionType(b.actionType).toLowerCase(),
                );
            return cmp != 0 ? cmp : b.timestamp.compareTo(a.timestamp);
          }(),
      };
    });

    return filtered;
  }

  /// Builds a date-stamped filename for audit log exports.
  static String buildFilename({
    required String extension,
    DateTime? startDate,
    DateTime? endDate,
    DateTime? now,
  }) {
    final ext = extension.replaceFirst(RegExp(r'^\.'), '');
    if (startDate != null && endDate != null) {
      return 'Barangay_Moonwalk_Audit_${_fileDateFmt.format(startDate)}_to_${_fileDateFmt.format(endDate)}.$ext';
    }
    final ref = now ?? DateTime.now();
    return 'Barangay_Moonwalk_Audit_AllRecent_${_fileDateFmt.format(ref)}.$ext';
  }

  /// Serializes [logs] as UTF-8 CSV bytes.
  static Uint8List toCsvBytes(List<AuditLogEntity> logs) {
    final List<List<dynamic>> rows = [
      [
        'Log ID',
        'Timestamp',
        'Admin Name',
        'Admin Email',
        'Action Type',
        'Target ID',
        'Operational Details',
      ],
      for (final log in logs)
        [
          log.id,
          log.timestamp.toIso8601String(),
          log.adminName,
          log.adminEmail,
          normalizeActionType(log.actionType),
          log.targetId ?? '',
          log.details,
        ],
    ];
    final csvString = const ListToCsvConverter().convert(rows);
    return Uint8List.fromList(utf8.encode(csvString));
  }

  /// Serializes [logs] as an Excel (`.xlsx`) workbook matching the styling
  /// conventions of `ReportExports.reportsWorkbook`.
  static Uint8List toExcelBytes(List<AuditLogEntity> logs) {
    final excel = Excel.createExcel();
    const sheetName = 'Audit Logs';
    excel.rename(excel.getDefaultSheet() ?? 'Sheet1', sheetName);
    final sheet = excel[sheetName];

    sheet.appendRow([
      for (final (title, _) in _excelColumns) TextCellValue(title),
    ]);
    final header = CellStyle(
      bold: true,
      fontColorHex: ExcelColor.white,
      backgroundColorHex: ExcelColor.fromHexString('#1E40AF'),
      textWrapping: TextWrapping.WrapText,
    );
    for (var i = 0; i < _excelColumns.length; i++) {
      sheet
          .cell(CellIndex.indexByColumnRow(columnIndex: i, rowIndex: 0))
          .cellStyle = header;
      sheet.setColumnWidth(i, _excelColumns[i].$2);
    }

    for (final log in logs) {
      sheet.appendRow([
        TextCellValue(log.id),
        TextCellValue(_timestampFmt.format(log.timestamp)),
        TextCellValue(log.adminName),
        TextCellValue(log.adminEmail),
        TextCellValue(normalizeActionType(log.actionType)),
        TextCellValue(log.targetId ?? ''),
        TextCellValue(log.details),
      ]);
    }
    return Uint8List.fromList(excel.encode()!);
  }

  /// Generates a printable landscape A4 PDF of [logs].
  static Future<Uint8List> toPdfBytes(
    List<AuditLogEntity> logs, {
    required String rangeLabel,
    DateTime? generatedAt,
  }) {
    final printed = generatedAt ?? DateTime.now();
    final pdf = pw.Document(title: 'Barangay Moonwalk Audit Logs');
    String pdfSafe(String s) => s
        .replaceAll('\u2014', '-')
        .replaceAll('\u2013', '-')
        .replaceAll('\u00d1', 'N')
        .replaceAll('\u00f1', 'n');
    final safeRange = pdfSafe(rangeLabel);

    pdf.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4.landscape,
        margin: const pw.EdgeInsets.fromLTRB(32, 28, 32, 28),
        footer: (context) => pw.Row(
          mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
          children: [
            pw.Text(
              'Generated by ResQ Admin Portal | ${_timestampFmt.format(printed)}',
              style: const pw.TextStyle(fontSize: 8, color: PdfColors.grey600),
            ),
            pw.Text(
              'Page ${context.pageNumber} of ${context.pagesCount}',
              style: const pw.TextStyle(fontSize: 8, color: PdfColors.grey600),
            ),
          ],
        ),
        build: (context) => [
          pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Text(
                    'REPUBLIC OF THE PHILIPPINES | CITY OF PARANAQUE',
                    style: const pw.TextStyle(
                      fontSize: 8,
                      color: PdfColors.grey700,
                    ),
                  ),
                  pw.SizedBox(height: 2),
                  pw.Text(
                    'BARANGAY MOONWALK - SYSTEM AUDIT LOG LEDGER',
                    style: pw.TextStyle(
                      fontSize: 13,
                      fontWeight: pw.FontWeight.bold,
                      color: PdfColors.blue900,
                    ),
                  ),
                ],
              ),
              pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.end,
                children: [
                  pw.Text(
                    'Range: $safeRange',
                    style: pw.TextStyle(
                      fontSize: 9,
                      fontWeight: pw.FontWeight.bold,
                      color: PdfColors.grey800,
                    ),
                  ),
                  pw.SizedBox(height: 2),
                  pw.Text(
                    'Entries: ${logs.length}',
                    style: const pw.TextStyle(
                      fontSize: 8.5,
                      color: PdfColors.grey700,
                    ),
                  ),
                ],
              ),
            ],
          ),
          pw.SizedBox(height: 8),
          pw.Container(height: 1.5, color: PdfColors.blue900),
          pw.SizedBox(height: 10),
          pw.TableHelper.fromTextArray(
            headers: const [
              'Timestamp',
              'Admin Officer',
              'Action Type',
              'Target ID',
              'Operational Details',
            ],
            data: [
              for (final log in logs)
                [
                  _timestampFmt.format(log.timestamp),
                  '${pdfSafe(log.adminName)}\n${pdfSafe(log.adminEmail)}',
                  pdfSafe(normalizeActionType(log.actionType)),
                  (log.targetId != null && log.targetId!.isNotEmpty)
                      ? pdfSafe(log.targetId!)
                      : '-',
                  pdfSafe(log.details),
                ],
            ],
            headerStyle: pw.TextStyle(
              color: PdfColors.white,
              fontSize: 8.5,
              fontWeight: pw.FontWeight.bold,
            ),
            headerDecoration: const pw.BoxDecoration(
              color: PdfColor.fromInt(0xFF1E40AF),
            ),
            cellStyle: const pw.TextStyle(fontSize: 7.5),
            cellPadding: const pw.EdgeInsets.symmetric(
              horizontal: 6,
              vertical: 4,
            ),
            oddRowDecoration: const pw.BoxDecoration(
              color: PdfColor.fromInt(0xFFF1F5F9),
            ),
            border: pw.TableBorder.all(
              color: PdfColors.grey300,
              width: 0.4,
            ),
            columnWidths: const {
              0: pw.FlexColumnWidth(1.4),
              1: pw.FlexColumnWidth(1.8),
              2: pw.FlexColumnWidth(1.3),
              3: pw.FlexColumnWidth(1.1),
              4: pw.FlexColumnWidth(3.4),
            },
          ),
        ],
      ),
    );

    return pdf.save();
  }
}
