import 'package:flutter/material.dart';
import 'app.dart';
import 'services/theme_preference_service.dart';
import 'theme/theme_controller.dart';
import 'package:firebase_core/firebase_core.dart';
import 'firebase_options.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'services/proxy_auth.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
  // The proxy's search routes require the signed-in user's ID token (#155).
  ProxyAuth.idToken = () async =>
      FirebaseAuth.instance.currentUser?.getIdToken();
  final themeController = ThemeController(service: ThemePreferenceService());
  await themeController.load();
  runApp(MyApp(themeController: themeController));
}
