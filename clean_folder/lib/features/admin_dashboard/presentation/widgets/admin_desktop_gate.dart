import 'package:flutter/material.dart';
import 'package:community_safety_app/core/theme/admin_colors.dart';

/// Restricts the ResQ Admin Command Center to desktop and tablet viewports
/// ([minWidth] px or wider) for operational security, siren safety, and data
/// table readability.
class AdminDesktopGate extends StatelessWidget {
  const AdminDesktopGate({
    super.key,
    required this.child,
    this.minWidth = 900,
  });

  final Widget child;
  final double minWidth;

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    if (width >= minWidth) {
      return child;
    }

    return Scaffold(
      backgroundColor: AdminColors.background,
      body: DecoratedBox(
        decoration: const BoxDecoration(gradient: AdminColors.pageGradient),
        child: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 420),
                child: Container(
                  padding: const EdgeInsets.all(28),
                  decoration: BoxDecoration(
                    color: AdminColors.cardBackground,
                    borderRadius: BorderRadius.circular(24),
                    border: Border.all(
                      color: Colors.white.withValues(alpha: 0.12),
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.45),
                        blurRadius: 36,
                        offset: const Offset(0, 18),
                      ),
                    ],
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      ClipOval(
                        child: Image.asset(
                          'assets/images/logo.png',
                          width: 56,
                          height: 56,
                          fit: BoxFit.cover,
                          errorBuilder: (_, _, _) => Container(
                            width: 56,
                            height: 56,
                            color: AdminColors.primary,
                            child: const Icon(
                              Icons.shield_rounded,
                              color: Colors.white,
                              size: 28,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 18),
                      Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: AdminColors.cyan.withValues(alpha: 0.12),
                          border: Border.all(
                            color: AdminColors.cyan.withValues(alpha: 0.35),
                          ),
                        ),
                        child: const Icon(
                          Icons.desktop_windows_rounded,
                          color: AdminColors.cyanSoft,
                          size: 32,
                        ),
                      ),
                      const SizedBox(height: 18),
                      const Text(
                        'Desktop or Tablet Required',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: AdminColors.textStrong,
                          fontSize: 20,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 10),
                      const Text(
                        'The ResQ Admin Command Center is restricted to desktop and tablet workstations (minimum width 900px) for operational security and data visibility.',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: AdminColors.textSoft,
                          fontSize: 13.5,
                          height: 1.5,
                        ),
                      ),
                      const SizedBox(height: 16),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 12,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.04),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: Colors.white.withValues(alpha: 0.08),
                          ),
                        ),
                        child: const Text(
                          'Please open this portal on a desktop computer or landscape tablet. Residents can report incidents using the ResQ Resident App.',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: AdminColors.textHint,
                            fontSize: 12.5,
                            height: 1.45,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
