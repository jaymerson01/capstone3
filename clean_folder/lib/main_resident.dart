import 'package:flutter/material.dart';
import 'package:community_safety_app/core/utils/resident_access.dart';
import 'package:community_safety_app/features/verification/presentation/verification_watcher.dart';
import 'package:community_safety_app/core/theme/app_colors.dart';
import 'package:community_safety_app/core/theme/app_theme.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:community_safety_app/firebase_options.dart';
import 'package:community_safety_app/core/services/injection_container.dart';
import 'package:community_safety_app/core/services/fcm_service.dart';
import 'package:community_safety_app/core/services/locale_controller.dart';
import 'package:community_safety_app/core/services/sync_service.dart';
import 'package:community_safety_app/l10n/app_localizations.dart';
import 'package:community_safety_app/core/widgets/emergency_broadcast_listener.dart';
import 'package:community_safety_app/features/auth/presentation/bloc/auth_bloc.dart';
import 'package:community_safety_app/features/auth/presentation/bloc/auth_event.dart';
import 'package:community_safety_app/features/auth/presentation/bloc/auth_state.dart';
import 'package:community_safety_app/features/incident/presentation/bloc/incident_bloc.dart';
import 'package:community_safety_app/features/incident/data/models/incident_model.dart';
import 'package:community_safety_app/features/incident/presentation/pages/incident_detail_page.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:community_safety_app/features/auth/presentation/pages/welcome_page.dart';
import 'package:community_safety_app/features/auth/presentation/pages/login_page.dart';
import 'package:community_safety_app/features/auth/presentation/pages/sign_up_page.dart';
import 'package:community_safety_app/features/auth/presentation/pages/email_verification_page.dart';
import 'package:community_safety_app/features/auth/presentation/widgets/auth_modals.dart';
import 'package:community_safety_app/features/incident_reporting/presentation/pages/report_incident_page.dart';
import 'package:community_safety_app/features/incident_reporting/presentation/pages/my_reports_page.dart';
import 'package:community_safety_app/features/incident_reporting/presentation/pages/maps_page.dart';
import 'package:community_safety_app/features/incident_reporting/presentation/pages/emergency_hotlines_page.dart';
import 'package:community_safety_app/features/incident_reporting/presentation/pages/settings_page.dart';
import 'package:community_safety_app/features/incident_reporting/presentation/pages/resident_nav_shell.dart';
import 'package:community_safety_app/features/notifications/data/datasources/notification_service.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:community_safety_app/features/auth/presentation/pages/terms_page.dart';
import 'package:community_safety_app/features/restrictions/presentation/account_status_watcher.dart';
import 'package:community_safety_app/features/restrictions/presentation/restricted_account_screen.dart';
import 'package:community_safety_app/core/widgets/nearby_incident_alerts.dart';


final GlobalKey<NavigatorState> residentNavigatorKey =
    GlobalKey<NavigatorState>();

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  try {
    await dotenv.load(fileName: ".env");
  } catch (e) {
    debugPrint("Notice: .env loading skipped or warning: $e");
  }

  await LocaleController.load();

  try {
    await Hive.initFlutter();
    if (!Hive.isAdapterRegistered(1)) {
      Hive.registerAdapter(IncidentModelAdapter());
    }
    await Hive.openBox('auth');
    await Hive.openBox<IncidentModel>('incidents');
  } catch (e) {
    debugPrint("Notice: Hive initialization warning: $e");
  }

  try {
    await Firebase.initializeApp(
      options: DefaultFirebaseOptions.currentPlatform,
    );
  } catch (e) {
    debugPrint("Notice: Firebase initialization warning: $e");
  }

  try {
    await init();
  } catch (e) {
    debugPrint("Notice: Service locator initialization warning: $e");
  }

  try {
    // Register background message handler
    FirebaseMessaging.onBackgroundMessage(firebaseMessagingBackgroundHandler);

    // Initialize FCM, local channels, and foreground/background listeners
    sl<FCMService>().initialize(
      onNotificationTap: (incidentId) {
        if (incidentId != null && incidentId.isNotEmpty) {
          void attemptNav(int retries) {
            final ctx = residentNavigatorKey.currentContext;
            if (ctx != null) {
              IncidentDetailPage.openById(ctx, incidentId);
            } else if (retries > 0) {
              Future.delayed(const Duration(milliseconds: 500), () => attemptNav(retries - 1));
            }
          }
          attemptNav(10); // Wait up to 5 seconds for the app to mount
        }
      },
    );
  } catch (e) {
    debugPrint("Notice: FCM / Notification service offline or skipped: $e");
  }

  SyncService().startSyncTimer();

  runApp(const ResQResidentApp());
}

class ResQResidentApp extends StatelessWidget {
  const ResQResidentApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MultiBlocProvider(
      providers: [
        BlocProvider<AuthBloc>(
          create: (context) => sl<AuthBloc>()..add(const AuthCheckRequested()),
        ),
        BlocProvider<IncidentBloc>(
          create: (context) =>
              // Streams once signed in: what a resident sees depends on whether
              // their ID is verified (see ResidentAccess).
              sl<IncidentBloc>(),
        ),
      ],
      child: ListenableBuilder(
        listenable: Listenable.merge([
          AppColors.isDarkModeNotifier,
          LocaleController.localeNotifier,
        ]),
        builder: (context, child) {
          return MaterialApp(
            navigatorKey: residentNavigatorKey,
            title: 'ResQ Community Safety',
            debugShowCheckedModeBanner: false,
            locale: LocaleController.locale,
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            theme: AppTheme.resident(),
        home: const ResidentAuthWrapper(),
        routes: {
          '/welcome': (context) => const ResidentAuthWrapper(),
          '/login': (context) => const LoginPage(),
          '/sign-up': (context) => const SignUpPage(),
          '/email-verification': (context) => const EmailVerificationPage(),
          '/dashboard': (context) => const ResidentAuthWrapper(),
          '/report-incident': (context) => const ReportIncidentPage(),
          '/my-reports': (context) => const MyReportsPage(),
          '/maps': (context) => const MapsPage(),
          '/emergency-hotlines': (context) => const EmergencyHotlinesPage(),
          '/settings': (context) => const SettingsPage(),
        },
        builder: (context, child) {
          return EmergencyBroadcastListener(
            navigatorKey: residentNavigatorKey,
            child: child ?? const SizedBox.shrink(),
          );
        },
      );
    }
  ),
);
  }
}

class ResidentAuthWrapper extends StatelessWidget {
  const ResidentAuthWrapper({super.key});

  @override
  Widget build(BuildContext context) {
    return BlocConsumer<AuthBloc, AuthState>(
      listener: (context, state) {
        if (state is Authenticated) {
          if (state.user.isAdmin || state.user.isResponder) {
            context.read<AuthBloc>().add(const LogoutRequested());
            final navContext = residentNavigatorKey.currentContext ?? context;
            AuthModals.showAdminAccountBlocked(navContext);
            return;
          }

          if (!state.user.isActive) {
            NotificationService().stopForegroundNotificationListener();
            return;
          }

          // Neighbors' reports once verified, otherwise only their own.
          context.read<IncidentBloc>().add(ResidentAccess.streamFor(state.user));

          final isVerified = (FirebaseAuth.instance.currentUser?.emailVerified ?? false) || state.user.isVerified;
          if (isVerified) {
            sl<FCMService>().syncUserToken(state.user.id);
            NotificationService().startForegroundNotificationListener(
              userId: state.user.id,
              onNotificationReceived: (title, body, incidentId) {
                sl<FCMService>().showLocalNotification(
                  title: title,
                  body: body,
                  incidentId: incidentId,
                );
              },
            );
          }
        } else if (state is Unauthenticated) {
          NotificationService().stopForegroundNotificationListener();
        }
      },
      builder: (context, state) {
        if (state is AuthInitial || state is AuthLoading) {
          return const _ResidentAuthLoadingScreen();
        }

        if (state is Authenticated && !state.user.isAdmin && !state.user.isResponder) {
          if (!state.user.isActive) {
            return AccountStatusWatcher(
              key: ValueKey('account_status_${state.user.id}'),
              user: state.user,
              child: RestrictedAccountScreen(user: state.user),
            );
          }

          final isVerified = (FirebaseAuth.instance.currentUser?.emailVerified ?? false) || state.user.isVerified;
          if (!isVerified) {
            return AccountStatusWatcher(
              key: ValueKey('account_status_${state.user.id}'),
              user: state.user,
              child: EmailVerificationPage(user: state.user),
            );
          }

          return AccountStatusWatcher(
            key: ValueKey('account_status_${state.user.id}'),
            user: state.user,
            child: TermsGate(
              user: state.user,
              child: VerificationWatcher(
                key: ValueKey(state.user.id),
                user: state.user,
                child: NearbyIncidentAlerts(
                  user: state.user,
                  navigatorKey: residentNavigatorKey,
                  child: const ResidentNavShell(),
                ),
              ),
            ),
          );
        }

        return const WelcomePage();
      },
    );
  }
}

/// Shown while Firebase restores a persisted session so reloads never flash
/// [WelcomePage] before resolving into [ResidentNavShell].
class _ResidentAuthLoadingScreen extends StatelessWidget {
  const _ResidentAuthLoadingScreen();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ClipOval(
              child: Image.asset(
                'assets/images/logo.png',
                width: 72,
                height: 72,
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) => Container(
                  width: 72,
                  height: 72,
                  color: AppColors.primary,
                  child: const Icon(Icons.shield, color: Colors.white, size: 36),
                ),
              ),
            ),
            const SizedBox(height: 18),
            SizedBox(
              width: 26,
              height: 26,
              child: CircularProgressIndicator(
                strokeWidth: 2.5,
                color: AppColors.primary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

