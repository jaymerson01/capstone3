import 'package:bloc_test/bloc_test.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:community_safety_app/core/theme/app_theme.dart';
import 'package:community_safety_app/features/auth/domain/entities/user_entity.dart';
import 'package:community_safety_app/features/auth/presentation/bloc/auth_bloc.dart';
import 'package:community_safety_app/features/auth/presentation/bloc/auth_event.dart';
import 'package:community_safety_app/features/auth/presentation/bloc/auth_state.dart';
import 'package:community_safety_app/features/auth/presentation/pages/welcome_page.dart';
import 'package:community_safety_app/features/incident/presentation/bloc/incident_bloc.dart';
import 'package:community_safety_app/features/incident/presentation/bloc/incident_event.dart';
import 'package:community_safety_app/features/incident/presentation/bloc/incident_state.dart';
import 'package:community_safety_app/features/incident_reporting/presentation/pages/resident_nav_shell.dart';
import 'package:community_safety_app/l10n/app_localizations.dart';
import 'package:community_safety_app/main_resident.dart';

class _MockAuthBloc extends MockBloc<AuthEvent, AuthState> implements AuthBloc {}

class _MockIncidentBloc extends MockBloc<IncidentEvent, IncidentState>
    implements IncidentBloc {}

void main() {
  late _MockAuthBloc authBloc;
  late _MockIncidentBloc incidentBloc;

  setUp(() {
    authBloc = _MockAuthBloc();
    incidentBloc = _MockIncidentBloc();
    when(() => incidentBloc.state).thenReturn(IncidentInitial());
  });

  Widget wrap(Widget child) {
    return MultiBlocProvider(
      providers: [
        BlocProvider<AuthBloc>.value(value: authBloc),
        BlocProvider<IncidentBloc>.value(value: incidentBloc),
      ],
      child: MaterialApp(
        theme: AppTheme.resident(),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        home: child,
      ),
    );
  }

  group('ResidentAuthWrapper', () {
    testWidgets('shows loading screen (not WelcomePage) while auth is restoring',
        (tester) async {
      when(() => authBloc.state).thenReturn(AuthInitial());
      await tester.pumpWidget(wrap(const ResidentAuthWrapper()));
      await tester.pump();

      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(find.byType(WelcomePage), findsNothing);

      when(() => authBloc.state).thenReturn(AuthLoading());
      await tester.pumpWidget(wrap(const ResidentAuthWrapper()));
      await tester.pump();

      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(find.byType(WelcomePage), findsNothing);
    });

    testWidgets('shows WelcomePage once auth resolves to Unauthenticated',
        (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      when(() => authBloc.state).thenReturn(Unauthenticated());
      await tester.pumpWidget(wrap(const ResidentAuthWrapper()));
      await tester.pump(const Duration(seconds: 2));

      expect(find.byType(WelcomePage), findsOneWidget);
    });
  });

  group('ResidentNavShell map lifecycle', () {
    testWidgets(
      'only mounts the Map tab when active and unmounts it while reporting',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        when(() => authBloc.state).thenReturn(
          const Authenticated(
            UserEntity(id: 'resident_1', email: 'juan@example.com', isVerified: true),
          ),
        );

        await tester.pumpWidget(
          wrap(
            ResidentNavShell(
              tabOverrides: const [
                Center(child: Text('tab-home')),
                Center(child: Text('tab-reports')),
                Center(child: Text('tab-map-mounted')),
                Center(child: Text('tab-settings')),
              ],
              reportPageBuilder: (ctx) => Scaffold(
                body: Center(
                  child: TextButton(
                    onPressed: () => Navigator.of(ctx).pop(),
                    child: const Text('close-report'),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pump();

        // On Home tab: Map tab must NOT be mounted in memory.
        expect(find.text('tab-map-mounted'), findsNothing);

        // Switch to Map tab: Map tab mounts.
        await tester.tap(find.text('Map'));
        await tester.pump();
        expect(find.text('tab-map-mounted'), findsOneWidget);

        // Open Report Incident flow: background Map tab unmounts immediately.
        await tester.tap(find.text('REPORT'));
        await tester.pumpAndSettle();
        expect(find.text('close-report'), findsOneWidget);
        expect(find.text('tab-map-mounted'), findsNothing);

        // Close Report Incident flow: Map tab remounts cleanly.
        await tester.tap(find.text('close-report'));
        await tester.pumpAndSettle();
        expect(find.text('tab-map-mounted'), findsOneWidget);

        // Switch back to Home tab: Map tab unmounts again.
        await tester.tap(find.text('Home'));
        await tester.pump();
        expect(find.text('tab-map-mounted'), findsNothing);
      },
    );
  });
}
