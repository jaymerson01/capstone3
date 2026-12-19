import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:printing/printing.dart';
import 'package:community_safety_app/core/config/app_config.dart';
import 'package:community_safety_app/core/services/injection_container.dart';
import 'package:community_safety_app/core/theme/admin_colors.dart';
import 'package:community_safety_app/features/admin_dashboard/data/datasources/audit_log_remote_data_source.dart';
import 'package:community_safety_app/features/admin_dashboard/domain/entities/audit_log_entity.dart';
import 'package:community_safety_app/features/admin_dashboard/presentation/helpers/audit_log_exports.dart';
import 'package:community_safety_app/features/admin_dashboard/presentation/widgets/admin_ui.dart';
import 'package:community_safety_app/features/auth/presentation/bloc/auth_bloc.dart';
import 'package:community_safety_app/features/auth/presentation/bloc/auth_state.dart';

class AdminAuditLogsPage extends StatefulWidget {
  const AdminAuditLogsPage({super.key});

  @override
  State<AdminAuditLogsPage> createState() => _AdminAuditLogsPageState();
}

class _AdminAuditLogsPageState extends State<AdminAuditLogsPage> {
  String _searchQuery = "";
  String _actionFilter = "All";
  AuditLogDatePreset _datePreset = AuditLogDatePreset.allRecent;
  DateTimeRange? _customRange;
  AuditLogSortOption _sortOption = AuditLogSortOption.newestFirst;
  bool _isExporting = false;

  bool _isSuperAdmin(BuildContext context) {
    final state = context.watch<AuthBloc>().state;
    return state is Authenticated && state.user.isSuperAdmin;
  }

  ({DateTime? start, DateTime? end}) _activeRange() {
    return AuditLogExports.resolveDateRange(
      _datePreset,
      customRange: _customRange,
    );
  }

  Future<void> _onDatePresetChanged(AuditLogDatePreset next) async {
    if (next == AuditLogDatePreset.custom) {
      final previous = _datePreset;
      final picked = await _pickCustomRange();
      if (!mounted) return;
      if (picked != null) {
        setState(() {
          _customRange = picked;
          _datePreset = AuditLogDatePreset.custom;
        });
      } else if (_customRange == null) {
        setState(() => _datePreset = previous);
      }
      return;
    }
    setState(() => _datePreset = next);
  }

  Future<DateTimeRange?> _pickCustomRange() {
    return showDateRangePicker(
      context: context,
      firstDate: DateTime(2024, 1, 1),
      lastDate: DateTime.now(),
      initialDateRange: _customRange,
      builder: (ctx, child) {
        return Theme(
          data: ThemeData.dark().copyWith(
            colorScheme: const ColorScheme.dark(
              primary: AdminColors.primary,
              onPrimary: Colors.white,
              surface: AdminColors.cardBackground,
              onSurface: AdminColors.textStrong,
            ),
            dialogTheme: const DialogThemeData(
              backgroundColor: AdminColors.dialogBackground,
            ),
          ),
          child: child ?? const SizedBox.shrink(),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final iAmSuperAdmin = _isSuperAdmin(context);
    final range = _activeRange();
    final rangeLabel = AuditLogExports.formatRangeLabel(
      _datePreset,
      start: range.start,
      end: range.end,
    );
    final descending = _sortOption != AuditLogSortOption.oldestFirst;
    final auditStream = sl<AuditLogRemoteDataSource>().streamAuditLogs(
      startDate: range.start,
      endDate: range.end,
      descending: descending,
      limit: _datePreset == AuditLogDatePreset.allRecent ? 200 : null,
    );

    return Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // ── Header Bar ─────────────────────────────────────────────
          AdminPageTitle(
            title: "Administrative System Audit Logs",
            subtitle:
                "Immutable ledger of dispatch status updates, sirens, moderation, and blotter exports",
            trailing: [
              if (iAmSuperAdmin)
                _buildExportMenuButton()
              else
                const AdminPill(
                  label: "Read-only · Exports require Super Admin",
                  tone: AdminTone.slate,
                  icon: Icons.visibility_outlined,
                ),
            ],
          ),
          const SizedBox(height: 18),

          // ── Search, Date Range & Sort Row ──────────────────────────
          LayoutBuilder(
            builder: (context, constraints) {
              final wide = constraints.maxWidth >= 900;
              final controls = <Widget>[
                AdminSelect<AuditLogDatePreset>(
                  value: _datePreset,
                  accent: _datePreset != AuditLogDatePreset.allRecent,
                  icon: Icons.date_range_rounded,
                  items: [
                    for (final preset in AuditLogDatePreset.values)
                      (preset, preset.label),
                  ],
                  onChanged: _onDatePresetChanged,
                ),
                if (_datePreset == AuditLogDatePreset.custom)
                  AdminButton(
                    label: "Pick Dates",
                    icon: Icons.edit_calendar_rounded,
                    style: AdminButtonStyle.slate,
                    onPressed: () async {
                      final picked = await _pickCustomRange();
                      if (picked != null && mounted) {
                        setState(() => _customRange = picked);
                      }
                    },
                  ),
                AdminSelect<AuditLogSortOption>(
                  value: _sortOption,
                  accent: _sortOption != AuditLogSortOption.newestFirst,
                  icon: Icons.sort_rounded,
                  items: [
                    for (final option in AuditLogSortOption.values)
                      (option, option.label),
                  ],
                  onChanged: (val) => setState(() => _sortOption = val),
                ),
              ];

              if (wide) {
                return Row(
                  children: [
                    Expanded(
                      child: AdminSearchField(
                        hint:
                            "Search audit logs by admin, action, target, or details...",
                        onChanged: (val) => setState(() => _searchQuery = val),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Wrap(
                      spacing: 10,
                      runSpacing: 10,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: controls,
                    ),
                  ],
                );
              }

              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  AdminSearchField(
                    hint:
                        "Search audit logs by admin, action, target, or details...",
                    onChanged: (val) => setState(() => _searchQuery = val),
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 10,
                    runSpacing: 10,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: controls,
                  ),
                ],
              );
            },
          ),
          const SizedBox(height: 12),

          // Action Filter Chips
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final (value, label) in const [
                ("All", "All Actions"),
                ("Status Update", "Status Updates"),
                if (AppConfig.enableResponderPortal)
                  ("Responder Dispatch", "Responder Dispatch"),
                ("Emergency Siren", "Emergency Sirens"),
                ("Citizen Moderation", "Citizen Moderation"),
                ("Admin Accounts", "Admin Accounts"),
                ("Security", "Security"),
                ("Report Export", "Report Exports"),
                ("Profile Update", "Profile Updates"),
              ])
                _ActionFilterChip(
                  label: label,
                  selected: _actionFilter == value,
                  onTap: () => setState(() => _actionFilter = value),
                ),
            ],
          ),
          const SizedBox(height: 14),

          // ── Streamed Audit Log Table ───────────────────────────────
          Expanded(
            child: StreamBuilder<List<AuditLogEntity>>(
              stream: auditStream,
              builder: (context, snapshot) {
                if (snapshot.hasError) {
                  return Center(
                    child: Padding(
                      padding: const EdgeInsets.all(20),
                      child: Text(
                        "Error streaming audit records: ${snapshot.error}",
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          color: AdminColors.dangerText,
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  );
                }

                if (!snapshot.hasData) {
                  return const Center(
                    child: CircularProgressIndicator(color: AdminColors.cyan),
                  );
                }

                final filteredLogs = AuditLogExports.filterAndSortLogs(
                  snapshot.data!,
                  searchQuery: _searchQuery,
                  actionFilter: _actionFilter,
                  sortBy: _sortOption,
                );

                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: Wrap(
                        spacing: 10,
                        runSpacing: 6,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          AdminPill(
                            label:
                                "Showing ${filteredLogs.length} ${filteredLogs.length == 1 ? 'entry' : 'entries'} · $rangeLabel",
                            tone: _datePreset == AuditLogDatePreset.allRecent
                                ? AdminTone.slate
                                : AdminTone.cyan,
                            icon: Icons.filter_list_rounded,
                          ),
                          if (_datePreset == AuditLogDatePreset.allRecent &&
                              snapshot.data!.length >= 200)
                            const Text(
                              "Select a date range to inspect older records.",
                              style: TextStyle(
                                color: AdminColors.textHint,
                                fontSize: 11.5,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                        ],
                      ),
                    ),
                    Expanded(
                      child: AdminPanel(
                        padding: EdgeInsets.zero,
                        child: filteredLogs.isEmpty
                            ? const Center(
                                child: SingleChildScrollView(
                                  child: AdminEmptyState(
                                    icon: Icons.verified_user_outlined,
                                    title:
                                        "No audit log entries found for this filter.",
                                  ),
                                ),
                              )
                            : ClipRRect(
                                borderRadius: BorderRadius.circular(22),
                                // Fills the card on wide screens and scrolls
                                // sideways on narrow ones.
                                child: LayoutBuilder(
                                  builder: (context, constraints) =>
                                      SingleChildScrollView(
                                    scrollDirection: Axis.vertical,
                                    child: SingleChildScrollView(
                                      scrollDirection: Axis.horizontal,
                                      child: ConstrainedBox(
                                        constraints: BoxConstraints(
                                          minWidth: constraints.maxWidth,
                                        ),
                                        child: DividerTheme(
                                          data: const DividerThemeData(
                                            color: AdminTable.divider,
                                          ),
                                          child: _buildAuditTable(filteredLogs),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildExportMenuButton() {
    return PopupMenuButton<String>(
      enabled: !_isExporting,
      tooltip: "Export filtered audit logs",
      color: AdminColors.dialogBackground,
      elevation: 16,
      offset: const Offset(0, 50),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: Colors.white.withValues(alpha: 0.12)),
      ),
      onSelected: _exportAuditLogs,
      itemBuilder: (_) => const [
        PopupMenuItem<String>(
          value: 'xlsx',
          child: Row(
            children: [
              Icon(Icons.table_chart_outlined,
                  color: AdminColors.successText, size: 18),
              SizedBox(width: 10),
              Text(
                "Export Excel (.xlsx)",
                style: TextStyle(
                  color: AdminColors.textStrong,
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
        PopupMenuItem<String>(
          value: 'csv',
          child: Row(
            children: [
              Icon(Icons.description_outlined,
                  color: AdminColors.cyanSoft, size: 18),
              SizedBox(width: 10),
              Text(
                "Export CSV (.csv)",
                style: TextStyle(
                  color: AdminColors.textStrong,
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
        PopupMenuItem<String>(
          value: 'pdf',
          child: Row(
            children: [
              Icon(Icons.picture_as_pdf_outlined,
                  color: AdminColors.dangerText, size: 18),
              SizedBox(width: 10),
              Text(
                "Export Audit PDF (.pdf)",
                style: TextStyle(
                  color: AdminColors.textStrong,
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ],
      child: AbsorbPointer(
        child: AdminButton(
          label: _isExporting ? "Exporting..." : "Export Audit Logs",
          icon: Icons.download_rounded,
          style: AdminButtonStyle.ghost,
          busy: _isExporting,
          onPressed: _isExporting ? null : () {},
        ),
      ),
    );
  }

  Widget _buildAuditTable(List<AuditLogEntity> filteredLogs) {
    return DataTable(
      headingRowHeight: 48,
      dataRowMinHeight: 52,
      dataRowMaxHeight: 52,
      horizontalMargin: 18,
      columnSpacing: 28,
      dataRowColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.hovered)
            ? AdminTable.hoverRow
            : Colors.transparent,
      ),
      dividerThickness: 1,
      columns: [
        _tableColumn("Timestamp"),
        _tableColumn("Admin Officer"),
        _tableColumn("Action Type"),
        _tableColumn("Target ID"),
        _tableColumn("Operational Details"),
      ],
      rows: filteredLogs.map((log) {
        final displayAction =
            AuditLogExports.normalizeActionType(log.actionType);
        final tone = _actionTone(displayAction);
        final d = log.timestamp;
        final timeStr =
            "${d.day}/${d.month}/${d.year} ${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}:${d.second.toString().padLeft(2, '0')}";

        return DataRow(
          cells: [
            DataCell(Text(timeStr, style: AdminTable.cellMuted)),
            DataCell(
              Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    log.adminName,
                    style: const TextStyle(
                      color: AdminColors.textBody,
                      fontWeight: FontWeight.w700,
                      fontSize: 13,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    log.adminEmail,
                    style: const TextStyle(
                      color: AdminColors.textHint,
                      fontWeight: FontWeight.w500,
                      fontSize: 11,
                    ),
                  ),
                ],
              ),
            ),
            DataCell(AdminPill(label: displayAction, tone: tone)),
            DataCell(
              Text(
                (log.targetId != null && log.targetId!.isNotEmpty)
                    ? (log.targetId!.length > 10
                        ? log.targetId!.substring(0, 10)
                        : log.targetId!)
                    : "—",
                style: AdminTable.cellStrong,
              ),
            ),
            DataCell(
              SizedBox(
                width: 320,
                child: Tooltip(
                  message: log.details,
                  waitDuration: const Duration(milliseconds: 300),
                  child: Text(
                    log.details,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AdminTable.cellMuted,
                  ),
                ),
              ),
            ),
          ],
        );
      }).toList(),
    );
  }

  /// A table heading, in capitals as on the board.
  DataColumn _tableColumn(String label) {
    return DataColumn(
      label: Text(label.toUpperCase(), style: AdminTable.header),
    );
  }

  AdminTone _actionTone(String action) {
    final a = action.toLowerCase();
    if (a.contains('siren') || a.contains('broadcast')) {
      return AdminTone.red;
    }
    if (a.contains('moderation') || a.contains('suspend')) {
      return AdminTone.yellow;
    }
    if (a.contains('export') || a.contains('pdf') || a.contains('csv')) {
      return AdminTone.cyan;
    }
    if (a.contains('responder')) {
      return AdminTone.orange;
    }
    if (a.contains('security') || a.contains('admin accounts')) {
      return AdminTone.violet;
    }
    if (a.contains('status') || a.contains('solved')) {
      return AdminTone.blue;
    }
    if (a.contains('profile')) {
      return AdminTone.green;
    }
    return AdminTone.slate;
  }

  Future<void> _exportAuditLogs(String format) async {
    setState(() => _isExporting = true);
    try {
      final range = _activeRange();
      final rangeLabel = AuditLogExports.formatRangeLabel(
        _datePreset,
        start: range.start,
        end: range.end,
      );
      final rawLogs = await sl<AuditLogRemoteDataSource>().fetchAuditLogsInRange(
        startDate: range.start,
        endDate: range.end,
        descending: _sortOption != AuditLogSortOption.oldestFirst,
      );
      final filtered = AuditLogExports.filterAndSortLogs(
        rawLogs,
        searchQuery: _searchQuery,
        actionFilter: _actionFilter,
        sortBy: _sortOption,
      );

      if (filtered.isEmpty) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text("No audit log entries match the current range and filters."),
              backgroundColor: AdminColors.amber,
              behavior: SnackBarBehavior.floating,
            ),
          );
        }
        return;
      }

      final filename = AuditLogExports.buildFilename(
        extension: format,
        startDate: range.start,
        endDate: range.end,
      );

      final bytes = switch (format) {
        'xlsx' => AuditLogExports.toExcelBytes(filtered),
        'csv' => AuditLogExports.toCsvBytes(filtered),
        'pdf' => await AuditLogExports.toPdfBytes(
            filtered,
            rangeLabel: rangeLabel,
          ),
        _ => throw UnsupportedError('Unsupported export format: $format'),
      };

      await Printing.sharePdf(bytes: bytes, filename: filename);

      await sl<AuditLogRemoteDataSource>().recordLog(
        actionType: 'Report Export',
        details:
            'Exported ${filtered.length} audit log entries ($rangeLabel) as ${format.toUpperCase()}.',
      );

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              "✓ Exported ${filtered.length} audit entries: $filename",
            ),
            backgroundColor: AdminColors.success,
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text("Failed to export audit logs: $e"),
            backgroundColor: AdminColors.danger,
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isExporting = false);
    }
  }
}

/// A pill for one action filter. Selected is ResQuick blue, the rest faint
/// glass, as on the audit board.
class _ActionFilterChip extends StatelessWidget {
  const _ActionFilterChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(999),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 150),
            height: 36,
            padding: const EdgeInsets.symmetric(horizontal: 14),
            decoration: BoxDecoration(
              gradient: selected
                  ? LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        AdminColors.primary,
                        Color.lerp(
                          AdminColors.primary,
                          AdminColors.primaryDeep,
                          0.5,
                        )!,
                      ],
                    )
                  : null,
              color: selected ? null : Colors.white.withValues(alpha: 0.05),
              borderRadius: BorderRadius.circular(999),
              border: Border.all(
                color: selected
                    ? Colors.transparent
                    : Colors.white.withValues(alpha: 0.14),
              ),
              boxShadow: selected
                  ? [
                      BoxShadow(
                        color: AdminColors.primary.withValues(alpha: 0.4),
                        blurRadius: 12,
                        offset: const Offset(0, 4),
                      ),
                    ]
                  : null,
            ),
            child: Center(
              widthFactor: 1,
              child: Text(
                label,
                style: TextStyle(
                  color: selected ? Colors.white : AdminColors.textBody,
                  fontSize: 12,
                  fontWeight: selected ? FontWeight.w800 : FontWeight.w700,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
