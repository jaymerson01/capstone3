import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:community_safety_app/features/admin_dashboard/presentation/widgets/admin_desktop_gate.dart';

void main() {
  Widget buildApp() => const MaterialApp(
        home: AdminDesktopGate(
          child: Scaffold(body: Text('ADMIN_PORTAL_CONTENT')),
        ),
      );

  testWidgets('blocks phone-sized viewports below 900px', (tester) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    await tester.pumpWidget(buildApp());

    expect(find.text('Desktop or Tablet Required'), findsOneWidget);
    expect(find.text('ADMIN_PORTAL_CONTENT'), findsNothing);
  });

  testWidgets('renders admin portal on desktop/tablet viewports >= 900px',
      (tester) async {
    tester.view.physicalSize = const Size(1024, 768);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    await tester.pumpWidget(buildApp());

    expect(find.text('ADMIN_PORTAL_CONTENT'), findsOneWidget);
    expect(find.text('Desktop or Tablet Required'), findsNothing);
  });
}
