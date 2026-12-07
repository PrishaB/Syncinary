import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:firebase_auth_mocks/firebase_auth_mocks.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:syncinary/app.dart';
import 'package:syncinary/pages/groups/my_groups_page.dart';
import 'package:syncinary/pages/login_page.dart';
import 'package:syncinary/pages/onboarding_page.dart';
import 'package:syncinary/pages/verify_email_page.dart';
import 'package:syncinary/services/group_service.dart';
import 'package:syncinary/services/theme_preference_service.dart';
import 'package:syncinary/theme/theme_controller.dart';

import 'helpers/fake_theme_preferences.dart';

void main() {
  for (final session in ['signed-out', 'unverified', 'verified']) {
    testWidgets('[302-1] restored tutorial route respects $session session', (
      tester,
    ) async {
      tester.platformDispatcher.defaultRouteNameTestValue =
          OnboardingPage.routeName;
      addTearDown(tester.platformDispatcher.clearDefaultRouteNameTestValue);
      final auth = MockFirebaseAuth(
        signedIn: session != 'signed-out',
        mockUser: MockUser(
          uid: 'traveler',
          email: 'traveler@example.com',
          isEmailVerified: session == 'verified',
        ),
      );
      final controller = ThemeController(
        service: ThemePreferenceService(preferences: FakeThemePreferences()),
      );
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        MyApp(
          themeController: controller,
          auth: auth,
          groupService: GroupService(
            auth: auth,
            firestore: FakeFirebaseFirestore(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final expected = switch (session) {
        'signed-out' => LoginPage,
        'unverified' => VerifyEmailPage,
        _ => OnboardingPage,
      };
      for (final page in [LoginPage, VerifyEmailPage, OnboardingPage]) {
        expect(
          find.byType(page, skipOffstage: false),
          page == expected ? findsOneWidget : findsNothing,
        );
      }
      expect(find.byType(MyGroupsPage, skipOffstage: false), findsNothing);
      final context = tester.element(find.byType(expected));
      expect(Navigator.of(context).canPop(), isFalse);

      if (session == 'verified') {
        expect(find.bySemanticsLabel('Slide 1 of 3'), findsOneWidget);
        for (final tooltip in [
          'Next slide',
          'Next slide',
          'Go to main screen',
        ]) {
          await tester.tap(find.byTooltip(tooltip));
          await tester.pumpAndSettle();
        }
        expect(find.byType(OnboardingPage, skipOffstage: false), findsNothing);
        final groupsContext = tester.element(find.byType(MyGroupsPage));
        expect(ModalRoute.of(groupsContext)!.settings.name, '/');
        expect(Navigator.of(groupsContext).canPop(), isFalse);
      }
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('[302-1] sign-out removes a restored tutorial', (tester) async {
    tester.platformDispatcher.defaultRouteNameTestValue =
        OnboardingPage.routeName;
    addTearDown(tester.platformDispatcher.clearDefaultRouteNameTestValue);
    final auth = MockFirebaseAuth(
      signedIn: true,
      mockUser: MockUser(isEmailVerified: true),
    );
    final controller = ThemeController(
      service: ThemePreferenceService(preferences: FakeThemePreferences()),
    );
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MyApp(
        themeController: controller,
        auth: auth,
        groupService: GroupService(
          auth: auth,
          firestore: FakeFirebaseFirestore(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(OnboardingPage), findsOneWidget);
    await auth.signOut();
    await tester.pumpAndSettle();
    expect(find.byType(LoginPage), findsOneWidget);
    expect(find.byType(OnboardingPage, skipOffstage: false), findsNothing);
    expect(find.byType(MyGroupsPage, skipOffstage: false), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
