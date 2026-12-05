import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:http/http.dart' as http;

import '../models/recommendation.dart';

/// Error codes a `/recommendations` call can fail with. Mirrors the `reason`
/// values from `proxy/llmDataFilter.js` (`allowed:false`), the codes from
/// `proxy/recommendationPrompt.js` (`PROMPT_ERRORS`/`RESPONSE_ERRORS`) and
/// `proxy/geminiClient.js` (`GEMINI_ERRORS`), the route's own
/// `unauthenticated` and `persist_failed`, plus three client-only codes for failures the proxy never
/// gets a chance to report.
abstract final class RecommendationError {
  // recommendationRoute.js: missing/invalid Firebase ID token
  static const unauthenticated = 'unauthenticated';
  // llmDataFilter.js `reason`
  static const invalidInput = 'invalid_input';
  static const unknownGroup = 'unknown_group';
  static const notAMember = 'not_a_member';
  static const payloadTooLarge = 'payload_too_large';
  // recommendationPrompt.js
  static const emptyPayload = 'empty_payload';
  static const invalidJson = 'invalid_json';
  static const schemaMismatch = 'schema_mismatch';
  // geminiClient.js
  static const missingApiKey = 'missing_api_key';
  static const timeout = 'timeout';
  static const rateLimited = 'rate_limited';
  static const upstreamError = 'upstream_error';
  static const networkError = 'network_error';
  static const invalidResponse = 'invalid_response';
  // recommendationRoute.js: the result couldn't be stored, so none is returned
  static const persistFailed = 'persist_failed';
  // Client-only: the request never came back as the proxy's `{ok}` shape.
  static const unreachable = 'unreachable';
  static const malformedResponse = 'malformed_response';
  // Client-only: reading the saved recommendation from Firestore failed.
  static const savedReadFailed = 'saved_read_failed';
}

sealed class RecommendationResult {
  const RecommendationResult();
}

class RecommendationSuccess extends RecommendationResult {
  const RecommendationSuccess(this.saved);
  final SavedRecommendation saved;
  Recommendation get data => saved.data;
}

/// [RecommendationService.loadLatestSaved] found nothing for the group.
class NoSavedRecommendation extends RecommendationResult {
  const NoSavedRecommendation();
}

class RecommendationFailure extends RecommendationResult {
  const RecommendationFailure(this.error, this.message);
  final String error;
  final String message;
}

/// What an FR-104 suggestion request is grounded in: the trip's group, plus
/// optionally the search and travel results already fetched. Every request is
/// on behalf of a group — there is no personal/groupless recommendation
/// (the team decided against building that path; see issue #87).
///
/// With no search fields the proxy grounds the request in the group alone.
class SearchContext {
  const SearchContext({
    this.origin,
    this.destination,
    this.departureDate,
    required this.groupId,
    this.travelResults = const [],
  });

  final String? origin;
  final String? destination;
  final String? departureDate;
  final String groupId;
  final List<dynamic> travelResults;

  /// Whether [other] would send the same request, so callers can skip a
  /// refetch (each one is a billed Gemini call) when nothing changed.
  bool sameRequestAs(SearchContext other) =>
      groupId == other.groupId &&
      origin == other.origin &&
      destination == other.destination &&
      departureDate == other.departureDate &&
      jsonEncode(travelResults) == jsonEncode(other.travelResults);
}

/// Calls the proxy's `/recommendations` endpoint for FR-104 travel
/// suggestions. The route runs `llmDataFilter.js` -> `recommendationPrompt.js`
/// -> `geminiClient.js`; if the proxy isn't running the call fails with
/// [RecommendationError.unreachable].
///
/// Preferences, budget, available dates and search history are never sent
/// from the client — `llmDataFilter.buildRecommendationPayload` is designed
/// to load those server-side for the verified caller, identified by a
/// Firebase ID token sent as `Authorization: Bearer <token>`. The client only
/// supplies the current search and its own travel results, matching the
/// `search`/`travelResults` fields `llmDataFilter.js` allows through.
///
/// [SearchContext.groupId] is required, matching `buildRecommendationPayload`,
/// which rejects a request with no group. A caller with no group to attach
/// (e.g. `itinerary_builder.dart` today) should not build a `SearchContext`
/// at all rather than invent one. Absent or empty search fields are left out of
/// the request, since a blank one would count as a real search server-side.
///
/// `client`, `baseUrl` and `idTokenProvider` are all injectable so tests can
/// supply a `MockClient` and a fake token without touching Firebase. The
/// proxy stores each recommendation before replying; [loadLatestSaved] reads
/// the newest one back from Firestore, which is only resolved when called.
class RecommendationService {
  RecommendationService({
    http.Client? client,
    this.baseUrl = const String.fromEnvironment(
      'PROXY_URL',
      defaultValue: 'http://localhost:3000',
    ),
    Future<String?> Function()? idTokenProvider,
    this.timeout = const Duration(seconds: 30),
    FirebaseFirestore? firestore,
  })  : _firestore = firestore,
        _client = client ?? http.Client(),
        _idTokenProvider = idTokenProvider ?? _defaultIdTokenProvider;

  final http.Client _client;
  final String baseUrl;
  final Duration timeout;
  final Future<String?> Function() _idTokenProvider;
  final FirebaseFirestore? _firestore;

  /// The group's newest saved recommendation, if any. Never calls the proxy.
  Future<RecommendationResult> loadLatestSaved(String groupId) async {
    try {
      final snapshot = await (_firestore ?? FirebaseFirestore.instance)
          .collection('groups')
          .doc(groupId)
          .collection('previousRecommendations')
          .orderBy('createdAt', descending: true)
          .limit(1)
          .get();
      if (snapshot.docs.isEmpty) return const NoSavedRecommendation();
      return RecommendationSuccess(SavedRecommendation.fromDoc(snapshot.docs.first));
    } on Exception catch (_) {
      return const RecommendationFailure(
        RecommendationError.savedReadFailed,
        'Could not read the saved recommendation.',
      );
    } on TypeError {
      return const RecommendationFailure(
        RecommendationError.malformedResponse,
        'The saved recommendation was in an unexpected shape.',
      );
    }
  }

  static Future<String?> _defaultIdTokenProvider() =>
      FirebaseAuth.instance.currentUser?.getIdToken() ?? Future.value(null);

  // Mirrors llmDataFilter.js's ALLOWED_TRAVEL_RESULT_FIELDS / MAX_ARRAY_ITEMS —
  // the server re-enforces these caps itself, but there's no reason to send a
  // raw SerpApi blob (or more than it will use) over the wire in the first place.
  static const int _maxTravelResults = 15;
  static const _allowedTravelResultFields = {
    'type',
    'price',
    'carrier',
    'departureTime',
    'arrivalTime',
    'location',
    'name',
  };

  Future<RecommendationResult> fetchRecommendations(SearchContext context) async {
    final token = await _idTokenProvider();
    final origin = context.origin;
    final destination = context.destination;
    final startDate = context.departureDate;
    final body = jsonEncode({
      'groupId': context.groupId,
      'search': {
        if (destination != null && destination.isNotEmpty) 'destination': destination,
        if (startDate != null && startDate.isNotEmpty) 'startDate': startDate,
        if (origin != null && origin.isNotEmpty && destination != null && destination.isNotEmpty)
          'query': '$origin to $destination',
      },
      'travelResults': _reduceTravelResults(context.travelResults),
    });

    http.Response response;
    try {
      response = await _client
          .post(
            Uri.parse('$baseUrl/recommendations'),
            headers: {
              'Content-Type': 'application/json',
              if (token != null) 'Authorization': 'Bearer $token',
            },
            body: body,
          )
          .timeout(timeout);
    } on Exception {
      return const RecommendationFailure(
        RecommendationError.unreachable,
        'Could not reach the recommendations service.',
      );
    }

    final Map<String, dynamic> json;
    try {
      json = jsonDecode(response.body) as Map<String, dynamic>;
    } on FormatException {
      return const RecommendationFailure(
        RecommendationError.malformedResponse,
        'The recommendations service returned an unreadable response.',
      );
    } on TypeError {
      return const RecommendationFailure(
        RecommendationError.malformedResponse,
        'The recommendations service returned an unreadable response.',
      );
    }

    if (json['ok'] != true) {
      return RecommendationFailure(
        (json['error'] as String?) ?? RecommendationError.malformedResponse,
        (json['message'] as String?) ?? 'The recommendations service returned an error.',
      );
    }

    try {
      return RecommendationSuccess(SavedRecommendation.fromResponse(json));
    } on TypeError {
      return const RecommendationFailure(
        RecommendationError.malformedResponse,
        'The recommendations service returned data in an unexpected shape.',
      );
    }
  }

  List<Map<String, dynamic>> _reduceTravelResults(List<dynamic> raw) {
    return raw.whereType<Map>().take(_maxTravelResults).map((item) {
      final out = <String, dynamic>{};
      for (final field in _allowedTravelResultFields) {
        if (item.containsKey(field)) out[field] = item[field];
      }
      return out;
    }).toList();
  }
}
