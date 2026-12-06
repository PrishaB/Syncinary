// Browser-only entry point for onboarding_refresh.test.mjs. Production routing
// and pages run unchanged; only Firebase's session and database are faked.
import 'dart:js_interop';

import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:firebase_auth_mocks/firebase_auth_mocks.dart';
import 'package:flutter/material.dart';
import 'package:syncinary/app.dart';
import 'package:syncinary/services/group_service.dart';
import 'package:syncinary/services/theme_preference_service.dart';
import 'package:syncinary/theme/theme_controller.dart';

@JS('sessionStorage.getItem')
external JSString? _readSession(JSString key);

@JS('sessionStorage.setItem')
external void _writeSession(JSString key, JSString value);

// Simulate the email verification completing at the Auth boundary. Browser
// sessionStorage restores that fake server state across real document reloads.
// ignore: must_be_immutable
class _VerificationUser extends MockUser {
  _VerificationUser(this._verified)
    : super(uid: 'refresh-traveler', email: 'refresh@example.com');

  bool _verified;

  @override
  bool get emailVerified => _verified;

  @override
  Future<void> reload() async {
    _verified = true;
    _writeSession('verified'.toJS, 'true'.toJS);
  }
}

void main() {
  // Keep Flutter's accessibility tree available for real browser input.
  WidgetsFlutterBinding.ensureInitialized().ensureSemantics();
  final session = Uri.base.queryParameters['session'];
  final auth = MockFirebaseAuth(
    signedIn: session != 'signed-out',
    mockUser: _VerificationUser(
      session != 'unverified' &&
          _readSession('verified'.toJS)?.toDart == 'true',
    ),
  );
  runApp(
    MyApp(
      themeController: ThemeController(service: ThemePreferenceService()),
      auth: auth,
      groupService: GroupService(
        auth: auth,
        firestore: FakeFirebaseFirestore(),
      ),
    ),
  );
}
