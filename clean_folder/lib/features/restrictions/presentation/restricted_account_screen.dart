import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:intl/intl.dart';
import 'package:community_safety_app/core/presentation/neo/aurora_background.dart';
import 'package:community_safety_app/core/presentation/neo/glass_card.dart';
import 'package:community_safety_app/core/presentation/neo/neo_button.dart';
import 'package:community_safety_app/core/theme/app_colors.dart';
import 'package:community_safety_app/core/utils/direct_caller_helper.dart';
import 'package:community_safety_app/features/auth/domain/entities/user_entity.dart';
import 'package:community_safety_app/features/auth/presentation/bloc/auth_bloc.dart';
import 'package:community_safety_app/features/auth/presentation/bloc/auth_event.dart';
import 'package:community_safety_app/features/restrictions/data/restriction_appeal_repository.dart';

/// Full-screen locked view shown to a resident whose account is restricted.
/// Displays the exact admin reason, keeps emergency hotlines one tap away,
/// and lets the resident submit an appeal for Super Admin review.
class RestrictedAccountScreen extends StatefulWidget {
  const RestrictedAccountScreen({
    super.key,
    required this.user,
    this.appealStream,
    this.onSubmitAppeal,
    this.onCallHotline,
    this.onSignOut,
  });

  final UserEntity user;

  /// Optional test seams.
  final Stream<RestrictionAppeal?>? appealStream;
  final Future<void> Function(String message)? onSubmitAppeal;
  final void Function(String title, String number)? onCallHotline;
  final VoidCallback? onSignOut;

  @override
  State<RestrictedAccountScreen> createState() =>
      _RestrictedAccountScreenState();
}

class _RestrictedAccountScreenState extends State<RestrictedAccountScreen> {
  final TextEditingController _appealController = TextEditingController();
  late final Stream<RestrictionAppeal?> _appealStream;
  String? _validationError;
  bool _isSubmitting = false;

  static final DateFormat _dateFmt = DateFormat('MMM d, yyyy');

  @override
  void initState() {
    super.initState();
    _appealStream = widget.appealStream ??
        RestrictionAppealRepository().watchMine(widget.user.id);
  }

  @override
  void dispose() {
    _appealController.dispose();
    super.dispose();
  }

  void _callHotline(String title, String number) {
    if (widget.onCallHotline != null) {
      widget.onCallHotline!(title, number);
      return;
    }
    DirectCallerHelper.makeDirectCall(context, number, label: title);
  }

  Future<void> _submitAppeal() async {
    final message = _appealController.text.trim();
    if (message.length < 10) {
      setState(() {
        _validationError =
            'Please provide at least 10 characters explaining your appeal.';
      });
      return;
    }

    setState(() {
      _validationError = null;
      _isSubmitting = true;
    });

    try {
      if (widget.onSubmitAppeal != null) {
        await widget.onSubmitAppeal!(message);
      } else {
        await RestrictionAppealRepository().submitAppeal(
          user: widget.user,
          message: message,
        );
      }
      _appealController.clear();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Your appeal has been submitted for review.'),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Could not submit appeal: $e'),
            backgroundColor: AppColors.danger,
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  void _handleSignOut() {
    if (widget.onSignOut != null) {
      widget.onSignOut!();
      return;
    }
    context.read<AuthBloc>().add(const LogoutRequested());
  }

  @override
  Widget build(BuildContext context) {
    final user = widget.user;
    final category = (user.restrictionCategory ?? '').trim().isNotEmpty
        ? user.restrictionCategory!.trim()
        : 'Policy Violation';
    final reason = (user.restrictionReason ?? '').trim().isNotEmpty
        ? user.restrictionReason!.trim()
        : 'Your account has been restricted by Barangay Moonwalk administration.';
    final durationLabel = user.restrictedUntil != null
        ? 'Restricted until ${_dateFmt.format(user.restrictedUntil!)}'
        : 'Indefinite · Subject to appeal review';

    return Scaffold(
      backgroundColor: AppColors.background,
      body: AuroraBackground(
        child: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 480),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // Header Icon & Title
                    Center(
                      child: Container(
                        width: 72,
                        height: 72,
                        decoration: BoxDecoration(
                          color: AppColors.danger.withValues(alpha: 0.14),
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: AppColors.danger.withValues(alpha: 0.4),
                            width: 1.5,
                          ),
                        ),
                        child: Icon(
                          Icons.gpp_bad_rounded,
                          size: 38,
                          color: AppColors.danger,
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      'Account Restricted',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 26,
                        fontWeight: FontWeight.w800,
                        color: AppColors.textDark,
                        letterSpacing: -0.3,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'You cannot submit reports or access community features while this restriction is active.',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 13.5,
                        color: AppColors.textLight,
                        height: 1.45,
                      ),
                    ),
                    const SizedBox(height: 22),

                    // Restriction Details Card
                    GlassCard(
                      padding: const EdgeInsets.all(18),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Wrap(
                            spacing: 8,
                            runSpacing: 6,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 4,
                                ),
                                decoration: BoxDecoration(
                                  color:
                                      AppColors.danger.withValues(alpha: 0.15),
                                  borderRadius: BorderRadius.circular(999),
                                  border: Border.all(
                                    color: AppColors.danger
                                        .withValues(alpha: 0.35),
                                  ),
                                ),
                                child: Text(
                                  category,
                                  style: TextStyle(
                                    color: AppColors.danger,
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                              if (user.restrictedAt != null)
                                Text(
                                  _dateFmt.format(user.restrictedAt!),
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: AppColors.textLight,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                            ],
                          ),
                          const SizedBox(height: 12),
                          Text(
                            'Reason from Administration',
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 0.5,
                              color: AppColors.textLight,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            reason,
                            style: TextStyle(
                              fontSize: 14,
                              color: AppColors.textDark,
                              height: 1.45,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 12),
                          Row(
                            children: [
                              Icon(
                                Icons.schedule_rounded,
                                size: 16,
                                color: AppColors.textLight,
                              ),
                              const SizedBox(width: 6),
                              Expanded(
                                child: Text(
                                  durationLabel,
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    color: AppColors.textLight,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 14),

                    // Emergency Escape Hatch Card
                    GlassCard(
                      padding: const EdgeInsets.all(18),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            children: [
                              Icon(
                                Icons.emergency_rounded,
                                color: AppColors.danger,
                                size: 20,
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  'Emergency Hotlines Always Available',
                                  style: TextStyle(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w800,
                                    color: AppColors.textDark,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          Text(
                            'If you are in immediate danger, you can always reach emergency responders directly.',
                            style: TextStyle(
                              fontSize: 12.5,
                              color: AppColors.textLight,
                              height: 1.4,
                            ),
                          ),
                          const SizedBox(height: 12),
                          Row(
                            children: [
                              Expanded(
                                child: NeoButton(
                                  label: 'Call 911',
                                  icon: Icons.call_rounded,
                                  variant: NeoButtonVariant.emergency,
                                  height: 46,
                                  expand: true,
                                  onPressed: () => _callHotline(
                                    'National Emergency 911',
                                    '911',
                                  ),
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: NeoButton(
                                  label: 'Barangay Moonwalk',
                                  icon: Icons.local_police_rounded,
                                  variant: NeoButtonVariant.primary,
                                  height: 46,
                                  expand: true,
                                  onPressed: () => _callHotline(
                                    'Barangay Moonwalk Desk',
                                    '888-9999',
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 14),

                    // Appeal Section
                    StreamBuilder<RestrictionAppeal?>(
                      stream: _appealStream,
                      builder: (context, snapshot) {
                        final appeal = snapshot.data;
                        if (appeal != null && appeal.isPending) {
                          return _buildPendingAppealCard(appeal);
                        }
                        return _buildAppealFormCard(appeal);
                      },
                    ),
                    const SizedBox(height: 18),

                    // Sign Out Button
                    NeoButton(
                      label: 'Sign Out',
                      icon: Icons.logout_rounded,
                      variant: NeoButtonVariant.standard,
                      height: 48,
                      expand: true,
                      onPressed: _handleSignOut,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildPendingAppealCard(RestrictionAppeal appeal) {
    return GlassCard(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.hourglass_top_rounded,
                color: AppColors.primary,
                size: 20,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Appeal Under Review',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                    color: AppColors.textDark,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            appeal.submittedAt != null
                ? 'Submitted on ${_dateFmt.format(appeal.submittedAt!)}. A Super Admin will review your request shortly.'
                : 'Submitted for Super Admin review. Please check back later.',
            style: TextStyle(
              fontSize: 12.5,
              color: AppColors.textLight,
              height: 1.4,
            ),
          ),
          const SizedBox(height: 10),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: AppColors.primary.withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: AppColors.primary.withValues(alpha: 0.2),
              ),
            ),
            child: Text(
              appeal.message,
              style: TextStyle(
                fontSize: 13,
                color: AppColors.textDark,
                height: 1.4,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildAppealFormCard(RestrictionAppeal? previousAppeal) {
    final wasDenied = previousAppeal != null && previousAppeal.isDenied;

    return GlassCard(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(
                Icons.gavel_rounded,
                color: AppColors.primary,
                size: 20,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Submit an Appeal',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                    color: AppColors.textDark,
                  ),
                ),
              ),
            ],
          ),
          if (wasDenied) ...[
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppColors.danger.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: AppColors.danger.withValues(alpha: 0.35),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Previous Appeal Denied',
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w800,
                      color: AppColors.danger,
                    ),
                  ),
                  if ((previousAppeal.adminDecisionNotes ?? '').trim().isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(
                      previousAppeal.adminDecisionNotes!.trim(),
                      style: TextStyle(
                        fontSize: 12.5,
                        color: AppColors.textDark,
                        height: 1.4,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
          const SizedBox(height: 8),
          Text(
            'If you believe this restriction was made in error, explain your side below for Super Admin review.',
            style: TextStyle(
              fontSize: 12.5,
              color: AppColors.textLight,
              height: 1.4,
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _appealController,
            maxLines: 4,
            maxLength: 1000,
            style: TextStyle(color: AppColors.textDark, fontSize: 13.5),
            decoration: InputDecoration(
              hintText: 'Explain why your account restriction should be lifted...',
              hintStyle: TextStyle(color: AppColors.textLight, fontSize: 13),
              errorText: _validationError,
              filled: true,
              fillColor: AppColors.surface.withValues(alpha: 0.5),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide(
                  color: AppColors.border,
                ),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide(
                  color: AppColors.border,
                ),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide(
                  color: AppColors.primary,
                  width: 1.5,
                ),
              ),
            ),
            onChanged: (_) {
              if (_validationError != null) {
                setState(() => _validationError = null);
              }
            },
          ),
          const SizedBox(height: 12),
          NeoButton(
            label: _isSubmitting ? 'Submitting...' : 'Submit Appeal',
            icon: Icons.send_rounded,
            variant: NeoButtonVariant.primary,
            height: 46,
            expand: true,
            onPressed: _isSubmitting ? null : _submitAppeal,
          ),
        ],
      ),
    );
  }
}
