import 'dart:convert';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:http/http.dart' as http;

/// Authenticated access to the small, public results derived from private profiles.
class GroupAccessService {
  GroupAccessService({
    required FirebaseAuth auth,
    http.Client? client,
    this.baseUrl = const String.fromEnvironment(
      'PROXY_URL',
      defaultValue: 'http://localhost:3000',
    ),
  }) : _auth = auth,
       _client = client;

  final FirebaseAuth _auth;
  final http.Client? _client;
  final String baseUrl;

  Future<Map<String, dynamic>> get(
    String groupId,
    String operation, {
    String? email,
  }) async {
    final user = _auth.currentUser;
    if (user == null) throw FirebaseAuthException(code: 'not-signed-in');
    final token = await user.getIdToken();
    final uri = Uri.parse(
      '$baseUrl/groups/${Uri.encodeComponent(groupId)}/$operation',
    ).replace(queryParameters: email == null ? null : {'email': email});
    final headers = {'Authorization': 'Bearer $token'};
    final response =
        await (_client == null
                ? http.get(uri, headers: headers)
                : _client.get(uri, headers: headers))
            .timeout(const Duration(seconds: 15));
    if (_auth.currentUser?.uid != user.uid) {
      throw FirebaseAuthException(code: 'user-changed');
    }
    if (response.statusCode != 200) {
      throw FirebaseException(
        plugin: 'group-access',
        code: '${response.statusCode}',
      );
    }
    return jsonDecode(response.body) as Map<String, dynamic>;
  }
}
