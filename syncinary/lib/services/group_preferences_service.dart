import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

import '../models/group_preferences_summary.dart';
import 'group_access_service.dart';

class GroupPreferencesAccessException implements Exception {
  const GroupPreferencesAccessException();
}

/// Reads only server aggregates. Membership and session changes clear the UI
/// immediately; other members' preference changes refresh every five seconds.
class GroupPreferencesService {
  GroupPreferencesService({
    FirebaseFirestore? firestore,
    FirebaseAuth? auth,
    Future<GroupPreferencesSummary> Function(String groupId)? loadSummary,
  }) : _firestore = firestore ?? FirebaseFirestore.instance,
       _auth = auth ?? FirebaseAuth.instance,
       _loadSummary = loadSummary;

  final FirebaseFirestore _firestore;
  final FirebaseAuth _auth;
  final Future<GroupPreferencesSummary> Function(String)? _loadSummary;

  Stream<GroupPreferencesSummary?> watchSummary(String groupId) {
    late final StreamController<GroupPreferencesSummary?> controller;
    StreamSubscription<User?>? authSubscription;
    StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>?
    groupSubscription;
    StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>? ownSubscription;
    Timer? timer;
    var generation = 0;
    var stopped = false;
    var allowed = false;
    var loading = false;
    final user = _auth.currentUser;
    bool sameUser() =>
        user != null &&
        _auth.currentUser?.uid == user.uid &&
        _auth.currentUser?.emailVerified == true;

    void denyAccess() {
      if (stopped) return;
      stopped = true;
      generation++;
      timer?.cancel();
      controller.addError(const GroupPreferencesAccessException());
      unawaited(groupSubscription?.cancel());
      unawaited(ownSubscription?.cancel());
    }

    Future<void> refresh() async {
      if (stopped || !allowed || loading) return;
      if (!sameUser()) {
        denyAccess();
        return;
      }
      final version = generation;
      loading = true;
      try {
        final summary = _loadSummary != null
            ? await _loadSummary(groupId)
            : GroupPreferencesSummary.fromMap(
                await GroupAccessService(
                  auth: _auth,
                ).get(groupId, 'preferences'),
              );
        if (stopped || version != generation) return;
        if (!sameUser()) {
          denyAccess();
          return;
        }
        controller.add(summary);
      } catch (error, stack) {
        if (!stopped && version == generation) {
          controller.addError(error, stack);
        }
      } finally {
        loading = false;
        if (!stopped && version != generation) unawaited(refresh());
      }
    }

    void start() {
      if (!sameUser()) {
        denyAccess();
        return;
      }
      authSubscription = _auth.authStateChanges().listen((_) {
        if (!sameUser()) denyAccess();
      }, onError: (Object error) => denyAccess());
      groupSubscription = _firestore
          .collection('groups')
          .doc(groupId)
          .snapshots()
          .listen((document) {
            if (stopped) return;
            final data = document.data();
            final members = data?['members'];
            final ids = data?['memberIds'];
            if (!sameUser() ||
                members is! Map ||
                ids is! List ||
                !members.containsKey(user!.uid) ||
                !ids.contains(user.uid)) {
              denyAccess();
              return;
            }
            allowed = true;
            generation++;
            controller.add(null);
            unawaited(refresh());
          }, onError: (Object error) => denyAccess());
      // Own preferences remain readable and can trigger an immediate refresh.
      ownSubscription = _firestore
          .collection('users')
          .doc(user!.uid)
          .snapshots()
          .listen((_) {
            if (stopped) return;
            generation++;
            unawaited(refresh());
          }, onError: (Object error) => denyAccess());
      timer = Timer.periodic(
        const Duration(seconds: 5),
        (_) => unawaited(refresh()),
      );
    }

    controller = StreamController<GroupPreferencesSummary?>(
      onListen: start,
      onCancel: () async {
        stopped = true;
        generation++;
        timer?.cancel();
        await authSubscription?.cancel();
        await groupSubscription?.cancel();
        await ownSubscription?.cancel();
      },
    );
    return controller.stream;
  }
}
