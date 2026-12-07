import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import '../models/group.dart';
import 'schedule_service.dart';
import 'group_access_service.dart';

/// Thrown by [GroupService.inviteMemberByEmail] when nobody has a `users`
/// profile document for the given email — i.e. they haven't signed up yet.
class UserNotFoundException implements Exception {
  UserNotFoundException(this.email);
  final String email;
}

/// Thrown by [GroupService.transferAdmin] when the chosen member is no
/// longer in the group (e.g. they left while the dialog was open).
class MemberNotFoundException implements Exception {
  MemberNotFoundException(this.username);
  final String username;
}

/// Thrown by [GroupService.transferAdmin] when the current user is no longer
/// an admin of the group (e.g. another admin demoted or removed them).
class NotAdminException implements Exception {
  const NotAdminException();
}

/// Firestore-backed data access for the Group feature.
///
/// Stateless wrapper around [FirebaseFirestore] / [FirebaseAuth] — accepts
/// both via constructor (mirroring the DI pattern already used by
/// `LoginPage`/`SignUpPage`) so tests can pass `FakeFirebaseFirestore` /
/// `MockFirebaseAuth` instead of the real singletons.
///
/// Schema is documented on [Group] and [GroupInvite] in `models/group.dart`.
/// The `users` collection (written by `signup_page.dart`) is:
/// `users/{uid}: { email, username, createdAt }`.
class GroupService {
  GroupService({
    FirebaseFirestore? firestore,
    FirebaseAuth? auth,
    Future<Map<String, dynamic>?> Function(String groupId, String email)?
    lookupInvitee,
  }) : _firestore = firestore ?? FirebaseFirestore.instance,
       _auth = auth ?? FirebaseAuth.instance,
       _lookupInvitee = lookupInvitee;

  final FirebaseFirestore _firestore;
  final FirebaseAuth _auth;
  final Future<Map<String, dynamic>?> Function(String, String)? _lookupInvitee;

  /// Keep navigation and related services on the same backend/session.
  FirebaseAuth get auth => _auth;
  ScheduleService get scheduleService =>
      ScheduleService(firestore: _firestore, auth: _auth);

  String get currentUserId => _auth.currentUser!.uid;
  String get currentUserEmail =>
      (_auth.currentUser?.email ?? '').trim().toLowerCase();

  CollectionReference<Map<String, dynamic>> get _groups =>
      _firestore.collection('groups');
  CollectionReference<Map<String, dynamic>> get _users =>
      _firestore.collection('users');
  CollectionReference<Map<String, dynamic>> get _invites =>
      _firestore.collection('invites');

  /// Maps `inviteCode -> groupId`. Exists so joining-by-code can look up a
  /// group without querying the `groups` collection directly — a query
  /// filtered on `inviteCode` isn't provably safe under the `groups` read
  /// rule (which only lets existing members read), so Firestore would deny
  /// it outright for a non-member. Doc IDs here are the invite codes
  /// themselves, so this is always a direct by-ID lookup, not a query.
  CollectionReference<Map<String, dynamic>> get _inviteCodes =>
      _firestore.collection('inviteCodes');

  Future<String> _currentUsername() async {
    final doc = await _users.doc(currentUserId).get();
    return doc.data()?['username'] as String? ??
        (_auth.currentUser?.displayName ?? currentUserEmail.split('@').first);
  }

  // ── Reads ──────────────────────────────────────────────

  Stream<List<Group>> myGroupsStream() {
    return _groups
        .where('memberIds', arrayContains: currentUserId)
        .snapshots()
        .map((snap) => snap.docs.map(Group.fromDoc).toList());
  }

  Stream<Group?> groupStream(String groupId) {
    return _groups
        .doc(groupId)
        .snapshots()
        .map((doc) => doc.exists ? Group.fromDoc(doc) : null);
  }

  Stream<List<GroupInvite>> pendingInvitesStream() {
    return _invites
        .where('recipientEmail', isEqualTo: currentUserEmail)
        .where('status', isEqualTo: 'pending')
        .snapshots()
        .map((snap) => snap.docs.map(GroupInvite.fromDoc).toList());
  }

  GroupRole roleOf(Group group) =>
      group.memberById(currentUserId)?.role ?? GroupRole.user;

  bool isAdmin(Group group) => roleOf(group) == GroupRole.admin;

  // ── Writes ─────────────────────────────────────────────

  /// Reads the group's current `members` map, lets [mutate] modify it, then
  /// writes `members` + a `memberIds` array kept in sync with its keys.
  /// Deletes the group doc entirely if [mutate] empties the member list.
  ///
  /// `memberIds` doubles as the join order: joining appends with
  /// `arrayUnion`, so index 0 is the longest-tenured member. [mutate] gets
  /// that order as `joinOrder`, and the rewrite below preserves it (map key
  /// order from Firestore is not join order, so it can't be rebuilt from
  /// `members.keys`).
  ///
  /// Runs in a transaction so a membership change made by someone else
  /// between the read and the write (e.g. a member leaving) can't be
  /// overwritten: Firestore retries [mutate] against the fresh data instead.
  ///
  /// [mutate] may throw to abort without writing anything; the exception
  /// reaches the caller unchanged. It is caught inside the transaction and
  /// rethrown only after the transaction ends, because on web cloud_firestore
  /// wraps any Dart error thrown inside a transaction in a JS error, so
  /// `on MemberNotFoundException` etc. would never match (BUG-003).
  Future<void> _updateMembers(
    String groupId,
    void Function(
      Map<String, Map<String, dynamic>> members,
      List<String> joinOrder,
    )
    mutate,
  ) async {
    final ref = _groups.doc(groupId);
    Object? failure;
    StackTrace? failureStack;
    await _firestore.runTransaction((tx) async {
      failure = null; // reset if Firestore retries the transaction
      final snap = await tx.get(ref);
      final data = Map<String, dynamic>.from(snap.data() ?? const {});
      final raw = data['members'] as Map<String, dynamic>? ?? const {};
      final members = raw.map(
        (key, value) => MapEntry(key, Map<String, dynamic>.from(value as Map)),
      );
      final joinOrder = List<String>.from(
        data['memberIds'] as List? ?? const [],
      );
      try {
        mutate(members, joinOrder);
      } catch (e, st) {
        failure = e;
        failureStack = st;
        return; // no writes, so the transaction changes nothing
      }
      if (members.isEmpty) {
        tx.delete(ref);
      } else {
        // set() rather than update(): passing a nested map to update() gets
        // deep-merged by some Firestore client/test implementations instead of
        // replacing the field outright, which would silently resurrect a
        // removed member. set() with the full document data avoids that.
        data['members'] = members;
        data['memberIds'] = [
          ...joinOrder.where(members.containsKey),
          // Safety net: a member missing from memberIds goes to the end.
          ...members.keys.where((id) => !joinOrder.contains(id)),
        ];
        tx.set(ref, data);
      }
    });
    final error = failure;
    if (error != null) {
      Error.throwWithStackTrace(error, failureStack ?? StackTrace.current);
    }
  }

  Future<Group> createGroup(String name) async {
    final username = await _currentUsername();
    final ref = _groups.doc();
    final inviteCode = ref.id.substring(0, 6).toUpperCase();
    await ref.set({
      'name': name,
      'inviteCode': inviteCode,
      'createdAt': FieldValue.serverTimestamp(),
      'memberIds': [currentUserId],
      'members': {
        currentUserId: {
          'username': username,
          'email': currentUserEmail,
          'role': 'admin',
        },
      },
    });
    await _inviteCodes.doc(inviteCode).set({'groupId': ref.id});
    final snap = await ref.get();
    return Group.fromDoc(snap);
  }

  /// Admin only. The check reads the group as stored now, not the possibly
  /// stale [group], so an admin who was demoted after their screen loaded is
  /// refused too. The Firestore rules enforce the same on the server.
  ///
  /// Throws [NotAdminException] if the current user isn't an admin.
  Future<void> renameGroup(Group group, String newName) async {
    final current = await _groups.doc(group.id).get();
    if (!current.exists || !isAdmin(Group.fromDoc(current))) {
      throw const NotAdminException();
    }
    await _groups.doc(group.id).update({'name': newName});
  }

  /// If [members] is non-empty but has no admin, promotes the longest-tenured
  /// member (earliest in [joinOrder]), so a group is never left without one.
  static void _ensureAdmin(
    Map<String, Map<String, dynamic>> members,
    List<String> joinOrder,
  ) {
    if (members.isEmpty) return;
    if (members.values.any((m) => m['role'] == 'admin')) return;
    final heir = joinOrder.firstWhere(
      members.containsKey,
      orElse: () => members.keys.first,
    );
    members[heir]!['role'] = 'admin';
  }

  /// Removes the current user, promoting a new admin if needed.
  Future<void> leaveGroup(Group group) =>
      _updateMembers(group.id, (members, joinOrder) {
        members.remove(currentUserId);
        _ensureAdmin(members, joinOrder);
      });

  Future<void> deleteGroup(Group group) => _groups.doc(group.id).delete();

  /// Removes [member], promoting a new admin if needed. The UI never lets an
  /// admin remove themselves, but two admins on stale screens can remove
  /// each other.
  Future<void> removeMember(Group group, GroupMember member) =>
      _updateMembers(group.id, (members, joinOrder) {
        members.remove(member.id);
        _ensureAdmin(members, joinOrder);
      });

  /// Makes [newAdmin] the admin and demotes the current user. Both checks run
  /// against the group as stored now, not the possibly stale [group], and
  /// happen before either role changes, so a failed transfer never leaves
  /// the group without an admin.
  ///
  /// Throws [NotAdminException] if the current user is no longer an admin,
  /// or [MemberNotFoundException] if [newAdmin] is no longer in the group.
  Future<void> transferAdmin(Group group, GroupMember newAdmin) =>
      _updateMembers(group.id, (members, _) {
        final me = members[currentUserId];
        final target = members[newAdmin.id];
        if (me == null || me['role'] != 'admin') {
          throw const NotAdminException();
        }
        if (target == null) throw MemberNotFoundException(newAdmin.username);
        me['role'] = 'user';
        target['role'] = 'admin';
      });

  /// Looks the invitee up through the authenticated proxy and creates a pending invite
  /// for them — they must accept it from the Join Group screen. No email is
  /// sent. Returns the invitee's username (or [email] if their profile has
  /// none) so the caller can say who was invited.
  ///
  /// Any member can invite, but only an admin can invite someone as an
  /// admin. The admin check reads the group as stored now, not the possibly
  /// stale [group].
  ///
  /// Throws [UserNotFoundException] if nobody has signed up with that email
  /// yet, or [NotAdminException] if a non-admin asks for [GroupRole.admin].
  Future<String> inviteMemberByEmail(
    Group group,
    String email,
    GroupRole role,
  ) async {
    if (role == GroupRole.admin) {
      final current = await _groups.doc(group.id).get();
      if (!current.exists || !isAdmin(Group.fromDoc(current))) {
        throw const NotAdminException();
      }
    }
    final trimmed = email.trim().toLowerCase();
    final uid = currentUserId;
    final recipient = _lookupInvitee != null
        ? await _lookupInvitee(group.id, trimmed)
        : (await GroupAccessService(
                auth: _auth,
              ).get(group.id, 'invitee', email: trimmed))['recipient']
              as Map<String, dynamic>?;
    if (_auth.currentUser?.uid != uid) {
      throw FirebaseAuthException(code: 'user-changed');
    }
    if (recipient == null) {
      throw UserNotFoundException(trimmed);
    }
    final recipientUsername = recipient['username'];
    final senderUsername = await _currentUsername();

    await _invites.add({
      'groupId': group.id,
      'groupName': group.name,
      'senderUid': currentUserId,
      'senderUsername': senderUsername,
      'recipientUid': recipient['uid'],
      'recipientEmail': trimmed,
      'role': groupRoleToString(role),
      'status': 'pending',
      'createdAt': FieldValue.serverTimestamp(),
    });
    return recipientUsername is String && recipientUsername.trim().isNotEmpty
        ? recipientUsername
        : trimmed;
  }

  /// Adds the current user to a group they're not a member of yet, without
  /// reading the group doc first — the `groups` read rule only allows
  /// existing members, so a prior `.get()` would be denied for a joiner.
  /// `arrayUnion` + a dotted-path field update let Firestore apply this
  /// server-side against the doc it already has, so only "write" permission
  /// is needed, not "read".
  Future<void> _joinAsMember(
    String groupId, {
    required GroupRole role,
    String? inviteId,
  }) async {
    final username = await _currentUsername();
    final batch = _firestore.batch();
    batch.update(_groups.doc(groupId), {
      'memberIds': FieldValue.arrayUnion([currentUserId]),
      'members.$currentUserId': {
        'username': username,
        'email': currentUserEmail,
        'role': groupRoleToString(role),
        'inviteId': ?inviteId,
      },
    });
    if (inviteId != null) batch.delete(_invites.doc(inviteId));
    await batch.commit();
  }

  /// Joins the group whose invite code is [code]. Also accepts a whole
  /// invite link (e.g. `syncinary.app/join/ABC123`, which older versions of
  /// the Invite Members dialog shared) by using the part after the last `/`.
  Future<bool> joinByCode(String code) async {
    var input = code.trim();
    while (input.endsWith('/')) {
      input = input.substring(0, input.length - 1);
    }
    final trimmed = input
        .substring(input.lastIndexOf('/') + 1)
        .trim()
        .toUpperCase();
    if (trimmed.isEmpty) return false;
    final mapping = await _inviteCodes.doc(trimmed).get();
    final groupId = mapping.data()?['groupId'] as String?;
    if (groupId == null) return false;

    await _joinAsMember(groupId, role: GroupRole.user);
    return true;
  }

  Future<void> acceptInvite(GroupInvite invite) async {
    await _joinAsMember(invite.groupId, role: invite.role, inviteId: invite.id);
  }

  Future<void> declineInvite(GroupInvite invite) =>
      _invites.doc(invite.id).delete();
}
