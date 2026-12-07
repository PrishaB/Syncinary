import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import 'pages/onboarding_page.dart';
import 'services/group_service.dart';
import 'theme/app_theme.dart';
import 'theme/theme_controller.dart';
import 'widgets/auth_gate.dart';

class MyApp extends StatelessWidget {
  const MyApp({
    super.key,
    required this.themeController,
    this.home,
    this.auth,
    this.groupService,
  });

  final ThemeController themeController;
  final Widget? home;
  final FirebaseAuth? auth;
  final GroupService? groupService;

  @override
  Widget build(BuildContext context) {
    return ThemeScope(
      controller: themeController,
      child: ListenableBuilder(
        listenable: themeController,
        builder: (context, child) => MaterialApp(
          title: 'Syncinary',
          debugShowCheckedModeBanner: false,
          theme: buildAppTheme(brightness: Brightness.light),
          darkTheme: buildAppTheme(),
          themeMode: themeController.mode,
          routes: {
            Navigator.defaultRouteName: (_) => child!,
            OnboardingPage.routeName: (_) => AuthGate(
              auth: auth,
              groupService: groupService,
              showOnboarding: true,
            ),
          },
          // Restore only the requested page. Flutter's default deep-link stack
          // would also mount My Groups underneath the unfinished tutorial.
          onGenerateInitialRoutes: (name) => [
            MaterialPageRoute<void>(
              settings: RouteSettings(
                name: name == OnboardingPage.routeName
                    ? name
                    : Navigator.defaultRouteName,
              ),
              builder: (_) => name == OnboardingPage.routeName
                  ? AuthGate(
                      auth: auth,
                      groupService: groupService,
                      showOnboarding: true,
                    )
                  : child!,
            ),
          ],
        ),
        child: home ?? AuthGate(auth: auth, groupService: groupService),
      ),
    );
  }
}
