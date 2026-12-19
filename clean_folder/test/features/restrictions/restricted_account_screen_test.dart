import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:community_safety_app/core/theme/app_theme.dart';
import 'package:community_safety_app/features/auth/domain/entities/user_entity.dart';
import 'package:community_safety_app/features/restrictions/data/restriction_appeal_repository.dart';
import 'package:community_safety_app/features/restrictions/presentation/restricted_account_screen.dart';

final _restrictedUser = UserEntity(
  id: 'u1',
  email: 'resident@example.com',
  displayName: 'Maria Santos',
  isActive: false,
  restrictionCategory: 'False Emergency',
  restrictionReason: 'Multiple prank fire reports submitted on Dec 10.',
  restrictedAt: DateTime(2026, 12, 10),
  restrictedUntil: DateTime(2026, 12, 17),
);

Widget _wrap(Widget child) => MaterialApp(
      theme: AppTheme.resident(),
      home: child,
    );

void main() {
  testWidgets('displays restriction category, reason, duration, and hotlines', (
    tester,
  ) async {
    final calls = <(String, String)>[];

    await tester.pumpWidget(
      _wrap(
        RestrictedAccountScreen(
          user: _restrictedUser,
          appealStream: Stream.value(null),
          onCallHotline: (title, number) => calls.add((title, number)),
          onSignOut: () {},
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Account Restricted'), findsOneWidget);
    expect(find.text('False Emergency'), findsOneWidget);
    expect(
      find.text('Multiple prank fire reports submitted on Dec 10.'),
      findsOneWidget,
    );
    expect(find.text('Restricted until Dec 17, 2026'), findsOneWidget);

    await tester.tap(find.text('Call 911'));
    await tester.tap(find.text('Barangay Moonwalk'));
    expect(calls, [
      ('National Emergency 911', '911'),
      ('Barangay Moonwalk Desk', '888-9999'),
    ]);
  });

  testWidgets('validates short appeal text and submits valid appeal', (
    tester,
  ) async {
    String? submitted;

    await tester.pumpWidget(
      _wrap(
        RestrictedAccountScreen(
          user: _restrictedUser,
          appealStream: Stream.value(null),
          onSubmitAppeal: (msg) async => submitted = msg,
          onCallHotline: (_, _) {},
          onSignOut: () {},
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField), 'Too short');
    await tester.ensureVisible(find.text('Submit Appeal'));
    await tester.tap(find.text('Submit Appeal'));
    await tester.pump();

    expect(
      find.text('Please provide at least 10 characters explaining your appeal.'),
      findsOneWidget,
    );
    expect(submitted, isNull);

    await tester.enterText(
      find.byType(TextField),
      'It was an accidental report caused by a phone glitch.',
    );
    await tester.ensureVisible(find.text('Submit Appeal'));
    await tester.tap(find.text('Submit Appeal'));
    await tester.pumpAndSettle();

    expect(
      submitted,
      'It was an accidental report caused by a phone glitch.',
    );
  });

  testWidgets('shows pending appeal state when appeal is under review', (
    tester,
  ) async {
    final pendingAppeal = RestrictionAppeal(
      uid: 'u1',
      status: 'pending',
      message: 'Please review my case, I did not submit a prank report.',
      submittedAt: DateTime(2026, 12, 11),
    );

    await tester.pumpWidget(
      _wrap(
        RestrictedAccountScreen(
          user: _restrictedUser,
          appealStream: Stream.value(pendingAppeal),
          onCallHotline: (_, _) {},
          onSignOut: () {},
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Appeal Under Review'), findsOneWidget);
    expect(find.text(pendingAppeal.message), findsOneWidget);
    expect(find.text('Submit Appeal'), findsNothing);
  });

  testWidgets('shows previous denied appeal notes and allows resubmitting', (
    tester,
  ) async {
    final deniedAppeal = RestrictionAppeal(
      uid: 'u1',
      status: 'denied',
      message: 'Unlock me please.',
      adminDecisionNotes: 'Confirmed prank logs remain on file.',
    );

    await tester.pumpWidget(
      _wrap(
        RestrictedAccountScreen(
          user: _restrictedUser,
          appealStream: Stream.value(deniedAppeal),
          onCallHotline: (_, _) {},
          onSignOut: () {},
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Previous Appeal Denied'), findsOneWidget);
    expect(
      find.text('Confirmed prank logs remain on file.'),
      findsOneWidget,
    );
    expect(find.text('Submit Appeal'), findsOneWidget);
  });
}
