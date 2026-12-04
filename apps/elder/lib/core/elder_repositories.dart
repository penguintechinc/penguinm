import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:penguin_api/penguin_api.dart';
import 'package:penguin_core/penguin_core.dart';
import 'package:penguin_offline/penguin_offline.dart';

import 'models/json_parsers.dart';
import 'models/models.dart';

/// Parses Elder HTTP error payloads into domain-specific [Failure] subtypes.
///
/// Maps `401`/`403` to [AuthFailure], `422` or field/details validation errors
/// (`{"error": "Validation failed", "details": [...]}`) to [ValidationFailure],
/// and remaining error codes (`400`/`404`/`409`/`429`/`5xx`) to [ServerFailure].
Failure parseElderErrorResponse(int statusCode, Object? json) {
  String? errorTitle;
  String? detailMessage;
  String? validationField;
  String? validationMessage;

  if (json is String && json.trim().isNotEmpty) {
    detailMessage = json.trim();
  } else if (json is Map<Object?, Object?>) {
    final map = JsonParsers.requireMap(json, 'error');
    errorTitle = JsonParsers.optionalString(map, 'error');
    detailMessage = JsonParsers.optionalString(map, 'message');

    final explicitField = JsonParsers.optionalString(map, 'field');
    if (explicitField != null && explicitField.trim().isNotEmpty) {
      validationField = explicitField.trim();
    }

    final rawDetails = map['details'] ?? map['validation_errors'];
    if (rawDetails is List<Object?> && rawDetails.isNotEmpty) {
      final formattedErrors = <String>[];
      for (final entry in rawDetails) {
        if (entry is Map<Object?, Object?>) {
          final entryMap = JsonParsers.requireMap(entry, 'details');
          final entryField = _extractValidationField(entryMap);
          validationField ??= entryField;
          final msg =
              JsonParsers.optionalString(entryMap, 'message', altKey: 'msg') ??
              JsonParsers.optionalString(entryMap, 'error');
          if (msg != null && msg.trim().isNotEmpty) {
            if (entryField != null) {
              formattedErrors.add('$entryField: ${msg.trim()}');
            } else {
              formattedErrors.add(msg.trim());
            }
          }
        } else if (entry is String && entry.trim().isNotEmpty) {
          formattedErrors.add(entry.trim());
        }
      }
      if (formattedErrors.isNotEmpty) {
        validationMessage = formattedErrors.join('; ');
      }
    }
  }

  final combinedMessage = _combineErrorMessage(
    statusCode: statusCode,
    errorTitle: errorTitle,
    detailMessage: detailMessage,
  );

  if (statusCode == 401 || statusCode == 403) {
    final authMessage = detailMessage?.trim().isNotEmpty == true
        ? detailMessage!.trim()
        : (errorTitle?.trim().isNotEmpty == true
              ? errorTitle!.trim()
              : (statusCode == 401
                    ? 'Authentication required'
                    : 'Access denied'));
    return AuthFailure(statusCode, authMessage);
  }

  if (statusCode == 422 ||
      validationMessage != null ||
      validationField != null) {
    return ValidationFailure(
      validationField ?? 'request',
      validationMessage ?? combinedMessage,
    );
  }

  return ServerFailure(statusCode, combinedMessage);
}

String? _extractValidationField(Map<String, Object?> entryMap) {
  final field = JsonParsers.optionalString(entryMap, 'field');
  if (field != null && field.trim().isNotEmpty) {
    return field.trim();
  }
  final loc = entryMap['loc'];
  if (loc is List<Object?> && loc.isNotEmpty) {
    final segments = <String>[
      for (final part in loc)
        if (part != null && part.toString().isNotEmpty) part.toString(),
    ];
    if (segments.isNotEmpty) {
      return segments.join('.');
    }
  }
  return null;
}

String _combineErrorMessage({
  required int statusCode,
  required String? errorTitle,
  required String? detailMessage,
}) {
  final title = errorTitle?.trim();
  final detail = detailMessage?.trim();
  if (detail != null && detail.isNotEmpty) {
    if (title != null &&
        title.isNotEmpty &&
        !detail.toLowerCase().contains(title.toLowerCase())) {
      return '$title: $detail';
    }
    return detail;
  }
  if (title != null && title.isNotEmpty) {
    return title;
  }
  return 'Request failed with HTTP $statusCode';
}

/// Wrapper pairing parsed API data with its freshness timestamp and source flag.
@immutable
class CachedSnapshot<T> {
  /// Creates a [CachedSnapshot] instance.
  const CachedSnapshot({
    required this.data,
    required this.fetchedAt,
    required this.fromCache,
  });

  /// Decoded response payload.
  final T data;

  /// Timestamp when this snapshot was fetched from the Elder API.
  final DateTime fetchedAt;

  /// `true` when served from local [OfflineStore] cache after [NetworkFailure].
  final bool fromCache;
}

/// Delivery outcome for queueable mutations executed online or offline.
enum WriteSyncStatus {
  /// Write succeeded immediately against the Elder server.
  synced,

  /// Device was offline ([NetworkFailure]); write persisted in [SyncQueue].
  queuedOffline,
}

/// Outcome returned by queueable repository mutations (`updateIssue`, `addComment`).
@immutable
class WriteResult<T> {
  /// Creates a [WriteResult] instance.
  const WriteResult({required this.status, this.data, this.idempotencyKey});

  /// Whether the mutation completed immediately or was queued for replay.
  final WriteSyncStatus status;

  /// Parsed server entity when [status] is [WriteSyncStatus.synced]; `null` if queued.
  final T? data;

  /// UUID v4 `Idempotency-Key` assigned to this mutation and preserved on replay.
  final String? idempotencyKey;

  /// Convenience flag returning `true` when queued offline for later sync.
  bool get isQueued => status == WriteSyncStatus.queuedOffline;
}

/// Shared repository utilities for deterministic cache keys, UUID v4 generation,
/// cached `GET` reads, and `SyncQueue`-backed offline writes.
abstract final class _RepoSupport {
  static String generateUuidV4(Random random) {
    final bytes = List<int>.generate(16, (_) => random.nextInt(256));
    bytes[6] = (bytes[6] & 0x0f) | 0x40;
    bytes[8] = (bytes[8] & 0x3f) | 0x80;
    String hex(int byte) => byte.toRadixString(16).padLeft(2, '0');
    final buffer = StringBuffer();
    for (var i = 0; i < 16; i++) {
      if (i == 4 || i == 6 || i == 8 || i == 10) {
        buffer.write('-');
      }
      buffer.write(hex(bytes[i]));
    }
    return buffer.toString();
  }

  static String cacheKey(String prefix, [Map<String, Object?>? params]) {
    if (params == null || params.isEmpty) {
      return prefix;
    }
    final keys = params.keys.where((k) => params[k] != null).toList()..sort();
    if (keys.isEmpty) {
      return prefix;
    }
    final queryPart = keys
        .map(
          (k) =>
              '${Uri.encodeQueryComponent(k)}=${Uri.encodeQueryComponent('${params[k]}')}',
        )
        .join('&');
    return '$prefix?$queryPart';
  }

  static Future<Result<CachedSnapshot<T>>> getWithCache<T>({
    required PenguinApiClient client,
    required OfflineStore? offlineStore,
    required Clock clock,
    required String path,
    Map<String, Object?>? query,
    required String cacheCollection,
    required String cacheKey,
    required T Function(Map<String, Object?> map) parse,
  }) async {
    final response = await client
        .get<({Map<String, Object?> rawMap, T parsed})>(
          path,
          query: query,
          onErrorResponse: parseElderErrorResponse,
          decode: (raw) {
            final map = Map<String, Object?>.unmodifiable(
              JsonParsers.requireMap(raw),
            );
            return (rawMap: map, parsed: parse(map));
          },
        );

    switch (response) {
      case Ok(:final value):
        final now = clock.now();
        if (offlineStore != null) {
          await offlineStore.put(
            cacheCollection,
            cacheKey,
            value.rawMap,
            fetchedAt: now,
          );
        }
        return Result.ok(
          CachedSnapshot<T>(
            data: value.parsed,
            fetchedAt: now.toUtc(),
            fromCache: false,
          ),
        );
      case Err(:final failure):
        if (failure is NetworkFailure && offlineStore != null) {
          final cached = await offlineStore.get(cacheCollection, cacheKey);
          if (cached != null) {
            try {
              final decoded = parse(cached.data);
              return Result.ok(
                CachedSnapshot<T>(
                  data: decoded,
                  fetchedAt: cached.fetchedAt.toUtc(),
                  fromCache: true,
                ),
              );
            } on FormatException {
              return Result.err(failure);
            }
          }
        }
        return Result.err(failure);
    }
  }

  static Future<Result<WriteResult<T>>> writeWithQueue<T>({
    required Future<Result<T>> Function(String idempotencyKey) send,
    required SyncQueue? syncQueue,
    required Clock clock,
    required Random random,
    required String method,
    required String path,
    required Map<String, Object?> body,
  }) async {
    final idempotencyKey = generateUuidV4(random);
    final result = await send(idempotencyKey);
    switch (result) {
      case Ok(:final value):
        return Result.ok(
          WriteResult<T>(
            status: WriteSyncStatus.synced,
            data: value,
            idempotencyKey: idempotencyKey,
          ),
        );
      case Err(:final failure):
        if (failure is NetworkFailure && syncQueue != null) {
          final write = PendingWrite(
            id: generateUuidV4(random),
            method: method,
            path: path,
            body: body,
            idempotencyKey: idempotencyKey,
            createdAt: clock.now(),
          );
          await syncQueue.enqueue(write);
          return Result.ok(
            WriteResult<T>(
              status: WriteSyncStatus.queuedOffline,
              idempotencyKey: idempotencyKey,
            ),
          );
        }
        return Result.err(failure);
    }
  }

  static PagedResult<T> parsePagedEnvelope<T>(
    Map<String, Object?> map,
    T Function(Map<String, Object?>) fromJson,
  ) {
    return PagedResult<T>.fromJson(
      map,
      (item) => fromJson(JsonParsers.requireMap(item, 'item')),
    );
  }

  static PagedResult<T> parseOffsetEnvelope<T>({
    required Map<String, Object?> map,
    required String itemsKey,
    required int limit,
    required int offset,
    required T Function(Map<String, Object?>) fromJson,
  }) {
    final items = JsonParsers.objectList<T>(map[itemsKey], itemsKey, fromJson);
    final total =
        JsonParsers.optionalInt(map, 'total_count', altKey: 'total') ??
        items.length;
    final perPage = JsonParsers.optionalInt(map, 'limit') ?? limit;
    final actualOffset = JsonParsers.optionalInt(map, 'offset') ?? offset;
    final safePerPage = perPage > 0 ? perPage : 1;
    final page = (actualOffset ~/ safePerPage) + 1;
    final pages = total == 0 ? 1 : (total + safePerPage - 1) ~/ safePerPage;
    return PagedResult<T>(
      items: items,
      total: total,
      page: page,
      perPage: perPage,
      pages: pages,
    );
  }
}

/// Repository for Elder issues, incidents, comments, links, and helpdesk
/// tickets/messages with offline SQLite caching and `SyncQueue` write queueing.
class ElderIssuesRepository {
  /// Creates an [ElderIssuesRepository] backed by [PenguinApiClient] and
  /// optional [OfflineStore] / [SyncQueue] dependencies.
  ElderIssuesRepository({
    required this._client,
    this._offlineStore,
    this._syncQueue,
    this._clock = const SystemClock(),
    Random? random,
  }) : _random = random ?? Random.secure();

  final PenguinApiClient _client;
  final OfflineStore? _offlineStore;
  final SyncQueue? _syncQueue;
  final Clock _clock;
  final Random _random;

  /// Fetches paginated issues/incidents from `GET /api/v1/issues`, caching
  /// successful responses in SQLite and falling back on [NetworkFailure].
  Future<Result<CachedSnapshot<PagedResult<ElderIssue>>>> fetchIssues({
    String? status,
    String? priority,
    int? assigneeId,
    int? reporterId,
    int? organizationId,
    int page = 1,
    int perPage = 50,
  }) {
    final query = <String, Object?>{
      'status': status,
      'priority': priority,
      'assignee_id': assigneeId,
      'reporter_id': reporterId,
      'organization_id': organizationId,
      'page': page,
      'per_page': perPage,
    };
    return _RepoSupport.getWithCache<PagedResult<ElderIssue>>(
      client: _client,
      offlineStore: _offlineStore,
      clock: _clock,
      path: '/api/v1/issues',
      query: query,
      cacheCollection: 'elder_issues_list',
      cacheKey: _RepoSupport.cacheKey('issues', query),
      parse: (map) =>
          _RepoSupport.parsePagedEnvelope<ElderIssue>(map, ElderIssue.fromJson),
    );
  }

  /// Searches issues via `GET /api/v1/search/issues` (`{issues, total_count,
  /// limit, offset}`), normalizing uppercase DB enums to lowercase.
  Future<Result<PagedResult<ElderIssue>>> searchIssues({
    String q = '',
    String? status,
    String? priority,
    int? assigneeId,
    int? organizationId,
    int limit = 50,
    int offset = 0,
  }) {
    final query = <String, Object?>{
      'q': q.trim().isEmpty ? null : q.trim(),
      'status': status,
      'priority': priority,
      'assignee_id': assigneeId,
      'organization_id': organizationId,
      'limit': limit,
      'offset': offset,
    };
    return _client.get<PagedResult<ElderIssue>>(
      '/api/v1/search/issues',
      query: query,
      onErrorResponse: parseElderErrorResponse,
      decode: (raw) => _RepoSupport.parseOffsetEnvelope<ElderIssue>(
        map: JsonParsers.requireMap(raw),
        itemsKey: 'issues',
        limit: limit,
        offset: offset,
        fromJson: ElderIssue.fromJson,
      ),
    );
  }

  /// Fetches a single issue/incident from `GET /api/v1/issues/{id}` with
  /// offline SQLite cache fallback on [NetworkFailure].
  Future<Result<CachedSnapshot<ElderIssue>>> fetchIssue(int id) {
    return _RepoSupport.getWithCache<ElderIssue>(
      client: _client,
      offlineStore: _offlineStore,
      clock: _clock,
      path: '/api/v1/issues/$id',
      cacheCollection: 'elder_issue_detail',
      cacheKey: '$id',
      parse: ElderIssue.fromJson,
    );
  }

  /// Fetches issue comments from `GET /api/v1/issues/{id}/comments` with
  /// offline cache fallback on [NetworkFailure].
  Future<Result<CachedSnapshot<List<ElderIssueComment>>>> fetchComments(
    int id,
  ) {
    return _RepoSupport.getWithCache<List<ElderIssueComment>>(
      client: _client,
      offlineStore: _offlineStore,
      clock: _clock,
      path: '/api/v1/issues/$id/comments',
      cacheCollection: 'elder_issue_comments',
      cacheKey: '$id',
      parse: (map) => JsonParsers.objectList<ElderIssueComment>(
        map['items'],
        'items',
        ElderIssueComment.fromJson,
      ),
    );
  }

  /// Fetches linked infrastructure entities from `GET /api/v1/issues/{id}/links`.
  Future<Result<List<ElderIssueLink>>> fetchIssueLinks(int id) {
    return _client.get<List<ElderIssueLink>>(
      '/api/v1/issues/$id/links',
      onErrorResponse: parseElderErrorResponse,
      decode: (raw) {
        final map = JsonParsers.requireMap(raw);
        return JsonParsers.objectList<ElderIssueLink>(
          map['items'],
          'items',
          ElderIssueLink.fromJson,
        );
      },
    );
  }

  /// Fetches attached Elder resource links from `GET /api/v1/issues/{id}/resources`.
  Future<Result<List<ElderIssueResourceLink>>> fetchIssueResources(int id) {
    return _client.get<List<ElderIssueResourceLink>>(
      '/api/v1/issues/$id/resources',
      onErrorResponse: parseElderErrorResponse,
      decode: (raw) {
        final map = JsonParsers.requireMap(raw);
        return JsonParsers.objectList<ElderIssueResourceLink>(
          map['resources'],
          'resources',
          ElderIssueResourceLink.fromJson,
        );
      },
    );
  }

  /// Creates a new issue or incident via `POST /api/v1/issues`.
  Future<Result<ElderIssue>> createIssue({
    required String title,
    required int organizationId,
    String? description,
    String? status,
    String? priority,
    String? issueType,
    int? assigneeId,
    String? assigneeType,
    bool isIncident = false,
    String? channel,
    String? category,
    Map<String, Object?>? metadata,
  }) async {
    final trimmedTitle = title.trim();
    if (trimmedTitle.isEmpty) {
      return const Result.err(
        ValidationFailure('title', 'Issue title cannot be empty'),
      );
    }
    if (organizationId <= 0) {
      return const Result.err(
        ValidationFailure(
          'organization_id',
          'organization_id must be a positive integer',
        ),
      );
    }
    final body = <String, Object?>{
      'title': trimmedTitle,
      'organization_id': organizationId,
      'is_incident': isIncident ? 1 : 0,
      'description': ?description,
      'status': ?status,
      'priority': ?priority,
      'issue_type': ?issueType,
      'assignee_id': ?assigneeId,
      'assignee_type': ?assigneeType,
      'channel': ?channel,
      'category': ?category,
      'metadata': ?metadata,
    };
    return _client.post<ElderIssue>(
      '/api/v1/issues',
      body: body,
      idempotencyKey: _RepoSupport.generateUuidV4(_random),
      onErrorResponse: parseElderErrorResponse,
      decode: (raw) => ElderIssue.fromJson(JsonParsers.requireMap(raw)),
    );
  }

  /// Partially updates an issue via `PATCH /api/v1/issues/{id}`, queueing into
  /// [SyncQueue] with a UUID v4 `Idempotency-Key` when [NetworkFailure] occurs.
  Future<Result<WriteResult<ElderIssue>>> updateIssue(
    int id, {
    String? title,
    String? description,
    String? status,
    String? priority,
    String? issueType,
    int? assigneeId,
    String? assigneeType,
    bool? isIncident,
    String? channel,
    String? category,
    Map<String, Object?>? metadata,
  }) async {
    final body = <String, Object?>{
      'title': ?title,
      'description': ?description,
      'status': ?status,
      'priority': ?priority,
      'issue_type': ?issueType,
      'assignee_id': ?assigneeId,
      'assignee_type': ?assigneeType,
      if (isIncident != null) 'is_incident': isIncident ? 1 : 0,
      'channel': ?channel,
      'category': ?category,
      'metadata': ?metadata,
    };
    if (body.isEmpty) {
      return const Result.err(
        ValidationFailure('update', 'At least one update field is required'),
      );
    }
    final path = '/api/v1/issues/$id';
    return _RepoSupport.writeWithQueue<ElderIssue>(
      send: (key) => _client.patch<ElderIssue>(
        path,
        body: body,
        idempotencyKey: key,
        onErrorResponse: parseElderErrorResponse,
        decode: (raw) => ElderIssue.fromJson(JsonParsers.requireMap(raw)),
      ),
      syncQueue: _syncQueue,
      clock: _clock,
      random: _random,
      method: 'PATCH',
      path: path,
      body: body,
    );
  }

  /// Appends a comment via `POST /api/v1/issues/{id}/comments`, queueing into
  /// [SyncQueue] with a UUID v4 `Idempotency-Key` when [NetworkFailure] occurs.
  Future<Result<WriteResult<ElderIssueComment>>> addComment(
    int id,
    String content,
  ) async {
    final trimmed = content.trim();
    if (trimmed.isEmpty) {
      return const Result.err(
        ValidationFailure('content', 'Comment content cannot be empty'),
      );
    }
    final path = '/api/v1/issues/$id/comments';
    final body = <String, Object?>{'content': trimmed};
    return _RepoSupport.writeWithQueue<ElderIssueComment>(
      send: (key) => _client.post<ElderIssueComment>(
        path,
        body: body,
        idempotencyKey: key,
        onErrorResponse: parseElderErrorResponse,
        decode: (raw) =>
            ElderIssueComment.fromJson(JsonParsers.requireMap(raw)),
      ),
      syncQueue: _syncQueue,
      clock: _clock,
      random: _random,
      method: 'POST',
      path: path,
      body: body,
    );
  }

  /// Fetches paginated helpdesk tickets from `GET /api/v1/helpdesk/tickets`
  /// with offline SQLite fallback on [NetworkFailure].
  Future<Result<CachedSnapshot<PagedResult<HelpdeskTicket>>>>
  fetchHelpdeskTickets({
    String? status,
    String? priority,
    int? assigneeId,
    int? requesterId,
    int? teamId,
    int page = 1,
    int perPage = 50,
  }) {
    final query = <String, Object?>{
      'status': status,
      'priority': priority,
      'assignee_id': assigneeId,
      'requester_id': requesterId,
      'hd_team_id': teamId,
      'page': page,
      'per_page': perPage,
    };
    return _RepoSupport.getWithCache<PagedResult<HelpdeskTicket>>(
      client: _client,
      offlineStore: _offlineStore,
      clock: _clock,
      path: '/api/v1/helpdesk/tickets',
      query: query,
      cacheCollection: 'elder_helpdesk_tickets',
      cacheKey: _RepoSupport.cacheKey('tickets', query),
      parse: (map) => _RepoSupport.parsePagedEnvelope<HelpdeskTicket>(
        map,
        HelpdeskTicket.fromJson,
      ),
    );
  }

  /// Fetches a single helpdesk ticket from `GET /api/v1/helpdesk/tickets/{id}`
  /// with offline SQLite fallback on [NetworkFailure].
  Future<Result<CachedSnapshot<HelpdeskTicket>>> fetchHelpdeskTicket(int id) {
    return _RepoSupport.getWithCache<HelpdeskTicket>(
      client: _client,
      offlineStore: _offlineStore,
      clock: _clock,
      path: '/api/v1/helpdesk/tickets/$id',
      cacheCollection: 'elder_helpdesk_ticket_detail',
      cacheKey: '$id',
      parse: HelpdeskTicket.fromJson,
    );
  }

  /// Fetches thread messages for a helpdesk ticket from
  /// `GET /api/v1/helpdesk/tickets/{ticketId}/messages`.
  Future<Result<PagedResult<HelpdeskMessage>>> fetchHelpdeskMessages(
    int ticketId, {
    int page = 1,
    int perPage = 50,
  }) {
    return _client.get<PagedResult<HelpdeskMessage>>(
      '/api/v1/helpdesk/tickets/$ticketId/messages',
      query: <String, Object?>{'page': page, 'per_page': perPage},
      onErrorResponse: parseElderErrorResponse,
      decode: (raw) => _RepoSupport.parsePagedEnvelope<HelpdeskMessage>(
        JsonParsers.requireMap(raw),
        HelpdeskMessage.fromJson,
      ),
    );
  }

  /// Fetches aggregated helpdesk SLA and volume counts from
  /// `GET /api/v1/helpdesk/dashboard/stats` with offline fallback.
  Future<Result<CachedSnapshot<HelpdeskDashboardStats>>> fetchHelpdeskStats() {
    return _RepoSupport.getWithCache<HelpdeskDashboardStats>(
      client: _client,
      offlineStore: _offlineStore,
      clock: _clock,
      path: '/api/v1/helpdesk/dashboard/stats',
      cacheCollection: 'elder_helpdesk_stats',
      cacheKey: 'dashboard',
      parse: HelpdeskDashboardStats.fromJson,
    );
  }

  /// Creates a helpdesk ticket via `POST /api/v1/helpdesk/tickets`.
  Future<Result<HelpdeskTicket>> createHelpdeskTicket({
    required String subject,
    required int requesterId,
    String priority = 'medium',
    String channel = 'web',
    int? assigneeId,
    int? teamId,
    String? category,
    List<String>? tags,
  }) async {
    final trimmedSubject = subject.trim();
    if (trimmedSubject.isEmpty) {
      return const Result.err(
        ValidationFailure('subject', 'Ticket subject cannot be empty'),
      );
    }
    return _client.post<HelpdeskTicket>(
      '/api/v1/helpdesk/tickets',
      body: <String, Object?>{
        'subject': trimmedSubject,
        'requester_id': requesterId,
        'priority': priority,
        'channel': channel,
        'assignee_id': ?assigneeId,
        'team_id': ?teamId,
        'category': ?category,
        'tags': ?tags,
      },
      idempotencyKey: _RepoSupport.generateUuidV4(_random),
      onErrorResponse: parseElderErrorResponse,
      decode: (raw) => HelpdeskTicket.fromJson(JsonParsers.requireMap(raw)),
    );
  }

  /// Updates fields on a helpdesk ticket via `PATCH /api/v1/helpdesk/tickets/{id}`.
  Future<Result<HelpdeskTicket>> updateHelpdeskTicket(
    int id, {
    String? subject,
    String? priority,
    String? status,
    int? assigneeId,
    String? category,
    List<String>? tags,
  }) async {
    final body = <String, Object?>{
      'subject': ?subject,
      'priority': ?priority,
      'status': ?status,
      'assignee_id': ?assigneeId,
      'category': ?category,
      'tags': ?tags,
    };
    if (body.isEmpty) {
      return const Result.err(
        ValidationFailure('update', 'At least one update field is required'),
      );
    }
    return _client.patch<HelpdeskTicket>(
      '/api/v1/helpdesk/tickets/$id',
      body: body,
      idempotencyKey: _RepoSupport.generateUuidV4(_random),
      onErrorResponse: parseElderErrorResponse,
      decode: (raw) => HelpdeskTicket.fromJson(JsonParsers.requireMap(raw)),
    );
  }

  /// Assigns a helpdesk ticket to [assigneeId] via
  /// `POST /api/v1/helpdesk/tickets/{id}/assign`.
  Future<Result<HelpdeskTicket>> assignHelpdeskTicket(
    int id, {
    required int assigneeId,
  }) async {
    if (assigneeId <= 0) {
      return const Result.err(
        ValidationFailure(
          'assignee_id',
          'assignee_id must be a positive integer',
        ),
      );
    }
    return _client.post<HelpdeskTicket>(
      '/api/v1/helpdesk/tickets/$id/assign',
      body: <String, Object?>{'assignee_id': assigneeId},
      idempotencyKey: _RepoSupport.generateUuidV4(_random),
      onErrorResponse: parseElderErrorResponse,
      decode: (raw) => HelpdeskTicket.fromJson(JsonParsers.requireMap(raw)),
    );
  }

  /// Posts a reply or internal note to `POST /api/v1/helpdesk/tickets/{ticketId}/messages`
  /// carrying `sender_id` explicitly as required by Elder's schema.
  Future<Result<HelpdeskMessage>> addHelpdeskMessage(
    int ticketId, {
    required int senderId,
    required String bodyText,
    String messageType = 'reply',
    String? bodyHtml,
    bool isInternal = false,
  }) async {
    final trimmedBody = bodyText.trim();
    if (trimmedBody.isEmpty) {
      return const Result.err(
        ValidationFailure('body_text', 'Message body cannot be empty'),
      );
    }
    if (senderId <= 0) {
      return const Result.err(
        ValidationFailure('sender_id', 'sender_id must be a positive integer'),
      );
    }
    return _client.post<HelpdeskMessage>(
      '/api/v1/helpdesk/tickets/$ticketId/messages',
      body: <String, Object?>{
        'sender_id': senderId,
        'body_text': trimmedBody,
        'message_type': messageType,
        'is_internal': isInternal,
        'body_html': ?bodyHtml,
      },
      idempotencyKey: _RepoSupport.generateUuidV4(_random),
      onErrorResponse: parseElderErrorResponse,
      decode: (raw) => HelpdeskMessage.fromJson(JsonParsers.requireMap(raw)),
    );
  }
}

/// Repository for Elder on-call rotations, schedules, overrides, escalations,
/// and webhook alert configurations / notification rules.
class ElderOnCallRepository {
  /// Creates an [ElderOnCallRepository] instance.
  ElderOnCallRepository({
    required this._client,
    this._offlineStore,
    this._clock = const SystemClock(),
    Random? random,
  }) : _random = random ?? Random.secure();

  final PenguinApiClient _client;
  final OfflineStore? _offlineStore;
  final Clock _clock;
  final Random _random;

  /// Fetches paginated on-call rotations from `GET /api/v1/on-call/rotations`
  /// with offline SQLite fallback on [NetworkFailure].
  Future<Result<CachedSnapshot<PagedResult<OnCallRotation>>>> fetchRotations({
    int? orgId,
    int? serviceId,
    bool? isActive,
    int page = 1,
    int perPage = 50,
  }) {
    final query = <String, Object?>{
      'org_id': orgId,
      'service_id': serviceId,
      'is_active': isActive,
      'page': page,
      'per_page': perPage,
    };
    return _RepoSupport.getWithCache<PagedResult<OnCallRotation>>(
      client: _client,
      offlineStore: _offlineStore,
      clock: _clock,
      path: '/api/v1/on-call/rotations',
      query: query,
      cacheCollection: 'elder_oncall_rotations',
      cacheKey: _RepoSupport.cacheKey('rotations', query),
      parse: (map) => _RepoSupport.parsePagedEnvelope<OnCallRotation>(
        map,
        OnCallRotation.fromJson,
      ),
    );
  }

  /// Fetches rotation detail, participants, and active shift from
  /// `GET /api/v1/on-call/rotations/{rotationId}` with offline cache fallback.
  Future<Result<CachedSnapshot<OnCallRotationDetail>>> fetchRotationDetail(
    int rotationId,
  ) {
    return _RepoSupport.getWithCache<OnCallRotationDetail>(
      client: _client,
      offlineStore: _offlineStore,
      clock: _clock,
      path: '/api/v1/on-call/rotations/$rotationId',
      cacheCollection: 'elder_oncall_rotation_detail',
      cacheKey: '$rotationId',
      parse: OnCallRotationDetail.fromJson,
    );
  }

  /// Fetches active/upcoming overrides for a rotation from
  /// `GET /api/v1/on-call/rotations/{rotationId}/overrides`.
  Future<Result<PagedResult<OnCallOverride>>> fetchOverrides(
    int rotationId, {
    int page = 1,
    int perPage = 50,
  }) {
    return _client.get<PagedResult<OnCallOverride>>(
      '/api/v1/on-call/rotations/$rotationId/overrides',
      query: <String, Object?>{'page': page, 'per_page': perPage},
      onErrorResponse: parseElderErrorResponse,
      decode: (raw) => _RepoSupport.parsePagedEnvelope<OnCallOverride>(
        JsonParsers.requireMap(raw),
        OnCallOverride.fromJson,
      ),
    );
  }

  /// Creates an on-call shift override via
  /// `POST /api/v1/on-call/rotations/{rotationId}/overrides`.
  Future<Result<OnCallOverride>> createOverride(
    int rotationId, {
    required int originalIdentityId,
    required int overrideIdentityId,
    required DateTime startDatetime,
    required DateTime endDatetime,
    String? reason,
  }) async {
    if (!endDatetime.isAfter(startDatetime)) {
      return const Result.err(
        ValidationFailure(
          'end_datetime',
          'end_datetime must be after start_datetime',
        ),
      );
    }
    return _client.post<OnCallOverride>(
      '/api/v1/on-call/rotations/$rotationId/overrides',
      body: <String, Object?>{
        'original_identity_id': originalIdentityId,
        'override_identity_id': overrideIdentityId,
        'start_datetime': startDatetime.toUtc().toIso8601String(),
        'end_datetime': endDatetime.toUtc().toIso8601String(),
        'reason': ?reason,
      },
      idempotencyKey: _RepoSupport.generateUuidV4(_random),
      onErrorResponse: parseElderErrorResponse,
      decode: (raw) => OnCallOverride.fromJson(JsonParsers.requireMap(raw)),
    );
  }

  /// Fetches escalation policies for a rotation from
  /// `GET /api/v1/on-call/rotations/{rotationId}/escalations`.
  Future<Result<PagedResult<OnCallEscalation>>> fetchEscalations(
    int rotationId, {
    int page = 1,
    int perPage = 50,
  }) {
    return _client.get<PagedResult<OnCallEscalation>>(
      '/api/v1/on-call/rotations/$rotationId/escalations',
      query: <String, Object?>{'page': page, 'per_page': perPage},
      onErrorResponse: parseElderErrorResponse,
      decode: (raw) => _RepoSupport.parsePagedEnvelope<OnCallEscalation>(
        JsonParsers.requireMap(raw),
        OnCallEscalation.fromJson,
      ),
    );
  }

  /// Fetches shift history for a rotation from
  /// `GET /api/v1/on-call/rotations/{rotationId}/history`.
  Future<Result<PagedResult<OnCallShift>>> fetchHistory(
    int rotationId, {
    DateTime? startDate,
    DateTime? endDate,
    int? identityId,
    int page = 1,
    int perPage = 50,
  }) {
    return _client.get<PagedResult<OnCallShift>>(
      '/api/v1/on-call/rotations/$rotationId/history',
      query: <String, Object?>{
        'start_date': startDate?.toUtc().toIso8601String(),
        'end_date': endDate?.toUtc().toIso8601String(),
        'identity_id': identityId,
        'page': page,
        'per_page': perPage,
      },
      onErrorResponse: parseElderErrorResponse,
      decode: (raw) => _RepoSupport.parsePagedEnvelope<OnCallShift>(
        JsonParsers.requireMap(raw),
        OnCallShift.fromJson,
      ),
    );
  }

  /// Fetches currently active on-call responders across all rotations in [orgId]
  /// via `GET /api/v1/on-call/rotations/current/organization/{orgId}`.
  Future<Result<CachedSnapshot<List<OrgRotationCurrent>>>> fetchCurrentForOrg(
    int orgId,
  ) {
    return _RepoSupport.getWithCache<List<OrgRotationCurrent>>(
      client: _client,
      offlineStore: _offlineStore,
      clock: _clock,
      path: '/api/v1/on-call/rotations/current/organization/$orgId',
      cacheCollection: 'elder_oncall_current_org',
      cacheKey: '$orgId',
      parse: (map) => JsonParsers.objectList<OrgRotationCurrent>(
        map['rotations'],
        'rotations',
        OrgRotationCurrent.fromJson,
      ),
    );
  }

  /// Fetches currently active on-call responders for [serviceId] via
  /// `GET /api/v1/on-call/rotations/current/service/{serviceId}`.
  Future<Result<CachedSnapshot<List<OrgRotationCurrent>>>>
  fetchCurrentForService(int serviceId) {
    return _RepoSupport.getWithCache<List<OrgRotationCurrent>>(
      client: _client,
      offlineStore: _offlineStore,
      clock: _clock,
      path: '/api/v1/on-call/rotations/current/service/$serviceId',
      cacheCollection: 'elder_oncall_current_service',
      cacheKey: '$serviceId',
      parse: (map) => JsonParsers.objectList<OrgRotationCurrent>(
        map['rotations'],
        'rotations',
        OrgRotationCurrent.fromJson,
      ),
    );
  }

  /// Fetches alert destination configurations from
  /// `GET /api/v1/webhooks/alert-configurations`.
  Future<Result<List<AlertConfiguration>>> fetchAlertConfigurations({
    int? organizationId,
    String? destinationType,
  }) {
    return _client.get<List<AlertConfiguration>>(
      '/api/v1/webhooks/alert-configurations',
      query: <String, Object?>{
        'organization_id': organizationId,
        'destination_type': destinationType,
      },
      onErrorResponse: parseElderErrorResponse,
      decode: (raw) {
        final map = JsonParsers.requireMap(raw);
        return JsonParsers.objectList<AlertConfiguration>(
          map['alert_configurations'],
          'alert_configurations',
          AlertConfiguration.fromJson,
        );
      },
    );
  }

  /// Fetches alerting notification routing rules from
  /// `GET /api/v1/webhooks/notification-rules`.
  Future<Result<List<NotificationRule>>> fetchNotificationRules({
    int? organizationId,
    String? channel,
  }) {
    return _client.get<List<NotificationRule>>(
      '/api/v1/webhooks/notification-rules',
      query: <String, Object?>{
        'organization_id': organizationId,
        'channel': channel,
      },
      onErrorResponse: parseElderErrorResponse,
      decode: (raw) {
        final map = JsonParsers.requireMap(raw);
        return JsonParsers.objectList<NotificationRule>(
          map['rules'],
          'rules',
          NotificationRule.fromJson,
        );
      },
    );
  }
}

/// Repository for Elder operational approval queues: Stream playbook gates,
/// Flow stage promotions, and Group membership access requests.
class ElderApprovalsRepository {
  /// Creates an [ElderApprovalsRepository] instance.
  ElderApprovalsRepository({required this._client, Random? random})
    : _random = random ?? Random.secure();

  final PenguinApiClient _client;
  final Random _random;

  /// Fetches paused Stream approvals awaiting the caller via
  /// `GET /api/v1/streams/my-approvals`.
  Future<Result<List<StreamApprovalItem>>> fetchStreamApprovals() {
    return _client.get<List<StreamApprovalItem>>(
      '/api/v1/streams/my-approvals',
      onErrorResponse: parseElderErrorResponse,
      decode: (raw) {
        final map = JsonParsers.requireMap(raw);
        return JsonParsers.objectList<StreamApprovalItem>(
          map['pending_approvals'],
          'pending_approvals',
          StreamApprovalItem.fromJson,
        );
      },
    );
  }

  /// Approves a paused stream execution via
  /// `POST /api/v1/streams/executions/{executionId}/approve`.
  Future<Result<Map<String, Object?>>> approveStreamExecution(
    String executionId, {
    String comment = '',
  }) async {
    final trimmedId = executionId.trim();
    if (trimmedId.isEmpty) {
      return const Result.err(
        ValidationFailure('execution_id', 'execution_id cannot be empty'),
      );
    }
    return _client.post<Map<String, Object?>>(
      '/api/v1/streams/executions/${Uri.encodeComponent(trimmedId)}/approve',
      body: <String, Object?>{'comment': comment},
      idempotencyKey: _RepoSupport.generateUuidV4(_random),
      onErrorResponse: parseElderErrorResponse,
      decode: (raw) =>
          Map<String, Object?>.unmodifiable(JsonParsers.requireMap(raw)),
    );
  }

  /// Rejects a paused stream execution via
  /// `POST /api/v1/streams/executions/{executionId}/reject`.
  ///
  /// Enforces a non-empty [comment] client-side before sending the request.
  Future<Result<Map<String, Object?>>> rejectStreamExecution(
    String executionId, {
    required String comment,
  }) async {
    final trimmedId = executionId.trim();
    if (trimmedId.isEmpty) {
      return const Result.err(
        ValidationFailure('execution_id', 'execution_id cannot be empty'),
      );
    }
    final trimmedComment = comment.trim();
    if (trimmedComment.isEmpty) {
      return const Result.err(
        ValidationFailure(
          'comment',
          'Rejection reason comment must not be empty',
        ),
      );
    }
    return _client.post<Map<String, Object?>>(
      '/api/v1/streams/executions/${Uri.encodeComponent(trimmedId)}/reject',
      body: <String, Object?>{'comment': trimmedComment},
      idempotencyKey: _RepoSupport.generateUuidV4(_random),
      onErrorResponse: parseElderErrorResponse,
      decode: (raw) =>
          Map<String, Object?>.unmodifiable(JsonParsers.requireMap(raw)),
    );
  }

  /// Fetches CI/CD flow stage promotion requests from `GET /api/v1/flows/promotions`.
  Future<Result<PagedResult<FlowPromotionItem>>> fetchFlowPromotions({
    String? status = 'pending',
    int? flowId,
    int page = 1,
    int perPage = 50,
  }) {
    return _client.get<PagedResult<FlowPromotionItem>>(
      '/api/v1/flows/promotions',
      query: <String, Object?>{
        'status': status,
        'flow_id': flowId,
        'page': page,
        'per_page': perPage,
      },
      onErrorResponse: parseElderErrorResponse,
      decode: (raw) => _RepoSupport.parsePagedEnvelope<FlowPromotionItem>(
        JsonParsers.requireMap(raw),
        FlowPromotionItem.fromJson,
      ),
    );
  }

  /// Approves a flow promotion by numeric [id] via
  /// `POST /api/v1/flows/promotions/{id}/approve`, sending plural `comments`.
  Future<Result<FlowPromotionItem>> approveFlowPromotion(
    int id, {
    String comments = '',
  }) {
    return _client.post<FlowPromotionItem>(
      '/api/v1/flows/promotions/$id/approve',
      body: <String, Object?>{'comments': comments},
      idempotencyKey: _RepoSupport.generateUuidV4(_random),
      onErrorResponse: parseElderErrorResponse,
      decode: (raw) => FlowPromotionItem.fromJson(JsonParsers.requireMap(raw)),
    );
  }

  /// Rejects a flow promotion by numeric [id] via
  /// `POST /api/v1/flows/promotions/{id}/reject`, sending plural `comments`.
  Future<Result<FlowPromotionItem>> rejectFlowPromotion(
    int id, {
    String comments = '',
  }) {
    return _client.post<FlowPromotionItem>(
      '/api/v1/flows/promotions/$id/reject',
      body: <String, Object?>{'comments': comments},
      idempotencyKey: _RepoSupport.generateUuidV4(_random),
      onErrorResponse: parseElderErrorResponse,
      decode: (raw) => FlowPromotionItem.fromJson(JsonParsers.requireMap(raw)),
    );
  }

  /// Queues execution of an approved flow promotion via
  /// `POST /api/v1/flows/promotions/{id}/execute`.
  Future<Result<Map<String, Object?>>> executeFlowPromotion(int id) {
    return _client.post<Map<String, Object?>>(
      '/api/v1/flows/promotions/$id/execute',
      body: const <String, Object?>{},
      idempotencyKey: _RepoSupport.generateUuidV4(_random),
      onErrorResponse: parseElderErrorResponse,
      decode: (raw) =>
          Map<String, Object?>.unmodifiable(JsonParsers.requireMap(raw)),
    );
  }

  /// Fetches pending identity-group access requests from
  /// `GET /api/v1/group-membership/requests/pending`.
  Future<Result<PagedResult<GroupAccessRequestItem>>>
  fetchPendingAccessRequests({int limit = 50, int offset = 0}) {
    return _client.get<PagedResult<GroupAccessRequestItem>>(
      '/api/v1/group-membership/requests/pending',
      query: <String, Object?>{'limit': limit, 'offset': offset},
      onErrorResponse: parseElderErrorResponse,
      decode: (raw) => _RepoSupport.parseOffsetEnvelope<GroupAccessRequestItem>(
        map: JsonParsers.requireMap(raw),
        itemsKey: 'requests',
        limit: limit,
        offset: offset,
        fromJson: GroupAccessRequestItem.fromJson,
      ),
    );
  }

  /// Approves a group access request via
  /// `POST /api/v1/group-membership/requests/{id}/approve`.
  Future<Result<GroupAccessRequestItem>> approveAccessRequest(
    int id, {
    String? comment,
  }) {
    return _client.post<GroupAccessRequestItem>(
      '/api/v1/group-membership/requests/$id/approve',
      body: <String, Object?>{'comment': ?comment},
      idempotencyKey: _RepoSupport.generateUuidV4(_random),
      onErrorResponse: parseElderErrorResponse,
      decode: (raw) =>
          GroupAccessRequestItem.fromJson(JsonParsers.requireMap(raw)),
    );
  }

  /// Denies a group access request via
  /// `POST /api/v1/group-membership/requests/{id}/deny`.
  Future<Result<GroupAccessRequestItem>> denyAccessRequest(
    int id, {
    String? comment,
  }) {
    return _client.post<GroupAccessRequestItem>(
      '/api/v1/group-membership/requests/$id/deny',
      body: <String, Object?>{'comment': ?comment},
      idempotencyKey: _RepoSupport.generateUuidV4(_random),
      onErrorResponse: parseElderErrorResponse,
      decode: (raw) =>
          GroupAccessRequestItem.fromJson(JsonParsers.requireMap(raw)),
    );
  }
}

/// Repository for Elder global search, `village_id` lookup, infrastructure
/// entities, services, SBOM vulnerabilities, docs, pages, diagrams, flows,
/// streams, CodeRuns, and governed AI resources.
class ElderLookupRepository {
  /// Creates an [ElderLookupRepository] instance.
  ElderLookupRepository({
    required this._client,
    this._offlineStore,
    this._clock = const SystemClock(),
    Random? random,
  }) : _random = random ?? Random.secure();

  final PenguinApiClient _client;
  final OfflineStore? _offlineStore;
  final Clock _clock;
  final Random _random;

  /// Runs universal search across Elder resources via `GET /api/v1/search`.
  Future<Result<ElderSearchResults>> search(
    String query, {
    List<String> types = const <String>['entity', 'organization', 'issue'],
    int limit = 30,
    int offset = 0,
  }) {
    return _client.get<ElderSearchResults>(
      '/api/v1/search',
      query: <String, Object?>{
        'q': query,
        'types': types.isEmpty ? null : types.join(','),
        'limit': limit,
        'offset': offset,
      },
      onErrorResponse: parseElderErrorResponse,
      decode: (raw) => ElderSearchResults.fromJson(JsonParsers.requireMap(raw)),
    );
  }

  /// Fetches autocomplete suggestions via `GET /api/v1/search/suggest`.
  Future<Result<List<ElderSearchSuggestion>>> suggest(
    String query, {
    String? type,
    int limit = 10,
  }) {
    return _client.get<List<ElderSearchSuggestion>>(
      '/api/v1/search/suggest',
      query: <String, Object?>{'q': query, 'type': type, 'limit': limit},
      onErrorResponse: parseElderErrorResponse,
      decode: (raw) {
        final map = JsonParsers.requireMap(raw);
        return JsonParsers.objectList<ElderSearchSuggestion>(
          map['suggestions'],
          'suggestions',
          ElderSearchSuggestion.fromJson,
        );
      },
    );
  }

  /// Resolves a short `vlg-*` permalink ID via `GET /api/v1/id/{villageId}`.
  Future<Result<VillageIdResolution>> resolveVillageId(String villageId) async {
    final trimmed = villageId.trim();
    if (trimmed.isEmpty) {
      return const Result.err(
        ValidationFailure('village_id', 'village_id cannot be empty'),
      );
    }
    return _client.get<VillageIdResolution>(
      '/api/v1/id/${Uri.encodeComponent(trimmed)}',
      onErrorResponse: parseElderErrorResponse,
      decode: (raw) =>
          VillageIdResolution.fromJson(JsonParsers.requireMap(raw)),
    );
  }

  /// Fetches paginated infrastructure entities from `GET /api/v1/entities`
  /// with offline SQLite fallback on [NetworkFailure].
  Future<Result<CachedSnapshot<PagedResult<ElderEntity>>>> fetchEntities({
    int? organizationId,
    String? entityType,
    String? subType,
    String? name,
    int page = 1,
    int perPage = 50,
  }) {
    final query = <String, Object?>{
      'organization_id': organizationId,
      'entity_type': entityType,
      'sub_type': subType,
      'name': name,
      'page': page,
      'per_page': perPage,
    };
    return _RepoSupport.getWithCache<PagedResult<ElderEntity>>(
      client: _client,
      offlineStore: _offlineStore,
      clock: _clock,
      path: '/api/v1/entities',
      query: query,
      cacheCollection: 'elder_entities',
      cacheKey: _RepoSupport.cacheKey('entities', query),
      parse: (map) => _RepoSupport.parsePagedEnvelope<ElderEntity>(
        map,
        ElderEntity.fromJson,
      ),
    );
  }

  /// Fetches full entity metadata from `GET /api/v1/entities/{id}` with
  /// offline SQLite fallback on [NetworkFailure].
  Future<Result<CachedSnapshot<ElderEntity>>> fetchEntityDetail(int id) {
    return _RepoSupport.getWithCache<ElderEntity>(
      client: _client,
      offlineStore: _offlineStore,
      clock: _clock,
      path: '/api/v1/entities/$id',
      cacheCollection: 'elder_entity_detail',
      cacheKey: '$id',
      parse: ElderEntity.fromJson,
    );
  }

  /// Fetches paginated services from `GET /api/v1/services` with offline
  /// SQLite fallback on [NetworkFailure].
  Future<Result<CachedSnapshot<PagedResult<ElderService>>>> fetchServices({
    int? organizationId,
    String? status,
    String? search,
    int page = 1,
    int perPage = 50,
  }) {
    final query = <String, Object?>{
      'organization_id': organizationId,
      'status': status,
      'search': search,
      'page': page,
      'per_page': perPage,
    };
    return _RepoSupport.getWithCache<PagedResult<ElderService>>(
      client: _client,
      offlineStore: _offlineStore,
      clock: _clock,
      path: '/api/v1/services',
      query: query,
      cacheCollection: 'elder_services',
      cacheKey: _RepoSupport.cacheKey('services', query),
      parse: (map) => _RepoSupport.parsePagedEnvelope<ElderService>(
        map,
        ElderService.fromJson,
      ),
    );
  }

  /// Fetches full service detail from `GET /api/v1/services/{id}` with
  /// offline SQLite fallback on [NetworkFailure].
  Future<Result<CachedSnapshot<ElderService>>> fetchServiceDetail(int id) {
    return _RepoSupport.getWithCache<ElderService>(
      client: _client,
      offlineStore: _offlineStore,
      clock: _clock,
      path: '/api/v1/services/$id',
      cacheCollection: 'elder_service_detail',
      cacheKey: '$id',
      parse: ElderService.fromJson,
    );
  }

  /// Fetches paginated SBOM vulnerabilities from `GET /api/v1/vulnerabilities`
  /// with offline SQLite fallback on [NetworkFailure].
  Future<Result<CachedSnapshot<PagedResult<ElderVulnerability>>>>
  fetchVulnerabilities({
    String? severity,
    String? cveId,
    String? search,
    int? ownerOrganizationId,
    int? ownerEntityId,
    int page = 1,
    int perPage = 50,
  }) {
    final query = <String, Object?>{
      'severity': severity,
      'cve_id': cveId,
      'search': search,
      'owner_organization_id': ownerOrganizationId,
      'owner_entity_id': ownerEntityId,
      'page': page,
      'per_page': perPage,
    };
    return _RepoSupport.getWithCache<PagedResult<ElderVulnerability>>(
      client: _client,
      offlineStore: _offlineStore,
      clock: _clock,
      path: '/api/v1/vulnerabilities',
      query: query,
      cacheCollection: 'elder_vulnerabilities',
      cacheKey: _RepoSupport.cacheKey('vulns', query),
      parse: (map) => _RepoSupport.parsePagedEnvelope<ElderVulnerability>(
        map,
        ElderVulnerability.fromJson,
      ),
    );
  }

  /// Fetches a single vulnerability detail from `GET /api/v1/vulnerabilities/{id}`
  /// with offline SQLite fallback on [NetworkFailure].
  Future<Result<CachedSnapshot<ElderVulnerability>>> fetchVulnerabilityDetail(
    int id,
  ) {
    return _RepoSupport.getWithCache<ElderVulnerability>(
      client: _client,
      offlineStore: _offlineStore,
      clock: _clock,
      path: '/api/v1/vulnerabilities/$id',
      cacheCollection: 'elder_vulnerability_detail',
      cacheKey: '$id',
      parse: ElderVulnerability.fromJson,
    );
  }

  /// Fetches vulnerability dashboard metrics from
  /// `GET /api/v1/vulnerabilities/dashboard` with offline fallback.
  Future<Result<CachedSnapshot<VulnerabilityDashboard>>>
  fetchVulnerabilityDashboard() {
    return _RepoSupport.getWithCache<VulnerabilityDashboard>(
      client: _client,
      offlineStore: _offlineStore,
      clock: _clock,
      path: '/api/v1/vulnerabilities/dashboard',
      cacheCollection: 'elder_vulnerability_dashboard',
      cacheKey: 'dashboard',
      parse: VulnerabilityDashboard.fromJson,
    );
  }

  /// Creates and links a remediation issue for vulnerability [id] via
  /// `POST /api/v1/vulnerabilities/{id}/create-issue`.
  Future<Result<VulnerabilityIssueLinkResult>> createVulnerabilityIssue(
    int id, {
    int? organizationId,
    String? title,
    String? description,
    String? priority,
  }) {
    return _client.post<VulnerabilityIssueLinkResult>(
      '/api/v1/vulnerabilities/$id/create-issue',
      body: <String, Object?>{
        'organization_id': ?organizationId,
        'title': ?title,
        'description': ?description,
        'priority': ?priority,
      },
      idempotencyKey: _RepoSupport.generateUuidV4(_random),
      onErrorResponse: parseElderErrorResponse,
      decode: (raw) =>
          VulnerabilityIssueLinkResult.fromJson(JsonParsers.requireMap(raw)),
    );
  }

  /// Fetches paginated knowledge documents from `GET /api/v1/documents`.
  Future<Result<PagedResult<ElderDocument>>> fetchDocuments({
    String? status,
    String? category,
    String? q,
    int page = 1,
    int perPage = 20,
  }) {
    return _client.get<PagedResult<ElderDocument>>(
      '/api/v1/documents',
      query: <String, Object?>{
        'status': status,
        'category': category,
        'q': q,
        'page': page,
        'per_page': perPage,
      },
      onErrorResponse: parseElderErrorResponse,
      decode: (raw) => _RepoSupport.parsePagedEnvelope<ElderDocument>(
        JsonParsers.requireMap(raw),
        ElderDocument.fromJson,
      ),
    );
  }

  /// Fetches full rendered document content from `GET /api/v1/documents/{slug}`
  /// with offline SQLite cache fallback on [NetworkFailure].
  Future<Result<CachedSnapshot<ElderDocument>>> fetchDocumentDetail(
    String slug,
  ) async {
    final trimmed = slug.trim();
    if (trimmed.isEmpty) {
      return const Result.err(
        ValidationFailure('slug', 'Document slug cannot be empty'),
      );
    }
    return _RepoSupport.getWithCache<ElderDocument>(
      client: _client,
      offlineStore: _offlineStore,
      clock: _clock,
      path: '/api/v1/documents/${Uri.encodeComponent(trimmed)}',
      cacheCollection: 'elder_document_detail',
      cacheKey: trimmed,
      parse: ElderDocument.fromJson,
    );
  }

  /// Fetches paginated portal pages from `GET /api/v1/pages`.
  Future<Result<PagedResult<ElderPage>>> fetchPages({
    String? status,
    String? visibility,
    int page = 1,
    int perPage = 20,
  }) {
    return _client.get<PagedResult<ElderPage>>(
      '/api/v1/pages',
      query: <String, Object?>{
        'status': status,
        'visibility': visibility,
        'page': page,
        'per_page': perPage,
      },
      onErrorResponse: parseElderErrorResponse,
      decode: (raw) => _RepoSupport.parsePagedEnvelope<ElderPage>(
        JsonParsers.requireMap(raw),
        ElderPage.fromJson,
      ),
    );
  }

  /// Fetches full page HTML body from `GET /api/v1/pages/{slug}` with offline
  /// SQLite cache fallback on [NetworkFailure].
  Future<Result<CachedSnapshot<ElderPage>>> fetchPageDetail(String slug) async {
    final trimmed = slug.trim();
    if (trimmed.isEmpty) {
      return const Result.err(
        ValidationFailure('slug', 'Page slug cannot be empty'),
      );
    }
    return _RepoSupport.getWithCache<ElderPage>(
      client: _client,
      offlineStore: _offlineStore,
      clock: _clock,
      path: '/api/v1/pages/${Uri.encodeComponent(trimmed)}',
      cacheCollection: 'elder_page_detail',
      cacheKey: trimmed,
      parse: ElderPage.fromJson,
    );
  }

  /// Fetches paginated diagrams with vector previews from `GET /api/v1/diagrams`.
  Future<Result<PagedResult<ElderDiagramSummary>>> fetchDiagrams({
    String? status,
    String? q,
    bool? isTemplate,
    int page = 1,
    int perPage = 20,
  }) {
    return _client.get<PagedResult<ElderDiagramSummary>>(
      '/api/v1/diagrams',
      query: <String, Object?>{
        'status': status,
        'q': q,
        'is_template': isTemplate,
        'page': page,
        'per_page': perPage,
      },
      onErrorResponse: parseElderErrorResponse,
      decode: (raw) => _RepoSupport.parsePagedEnvelope<ElderDiagramSummary>(
        JsonParsers.requireMap(raw),
        ElderDiagramSummary.fromJson,
      ),
    );
  }

  /// Fetches full React Flow diagram detail from `GET /api/v1/diagrams/{id}`
  /// with offline SQLite fallback on [NetworkFailure].
  Future<Result<CachedSnapshot<ElderDiagramDetail>>> fetchDiagramDetail(
    int id,
  ) {
    return _RepoSupport.getWithCache<ElderDiagramDetail>(
      client: _client,
      offlineStore: _offlineStore,
      clock: _clock,
      path: '/api/v1/diagrams/$id',
      cacheCollection: 'elder_diagram_detail',
      cacheKey: '$id',
      parse: ElderDiagramDetail.fromJson,
    );
  }

  /// Fetches paginated CI/CD pipeline summaries from `GET /api/v1/flows`.
  Future<Result<PagedResult<ElderFlowSummary>>> fetchFlows({
    String? status,
    String? search,
    int page = 1,
    int perPage = 50,
  }) {
    return _client.get<PagedResult<ElderFlowSummary>>(
      '/api/v1/flows',
      query: <String, Object?>{
        'status': status,
        'search': search,
        'page': page,
        'per_page': perPage,
      },
      onErrorResponse: parseElderErrorResponse,
      decode: (raw) => _RepoSupport.parsePagedEnvelope<ElderFlowSummary>(
        JsonParsers.requireMap(raw),
        ElderFlowSummary.fromJson,
      ),
    );
  }

  /// Fetches full flow pipeline with ordered [FlowStageNode] stages from
  /// `GET /api/v1/flows/{id}` with offline SQLite fallback.
  Future<Result<CachedSnapshot<ElderFlowDetail>>> fetchFlowDetail(int id) {
    return _RepoSupport.getWithCache<ElderFlowDetail>(
      client: _client,
      offlineStore: _offlineStore,
      clock: _clock,
      path: '/api/v1/flows/$id',
      cacheCollection: 'elder_flow_detail',
      cacheKey: '$id',
      parse: ElderFlowDetail.fromJson,
    );
  }

  /// Fetches paginated stream automation playbooks from `GET /api/v1/streams`.
  Future<Result<PagedResult<ElderStreamSummary>>> fetchStreams({
    String? status,
    String? q,
    bool? isTemplate,
    int page = 1,
    int perPage = 50,
  }) {
    return _client.get<PagedResult<ElderStreamSummary>>(
      '/api/v1/streams',
      query: <String, Object?>{
        'status': status,
        'q': q,
        'is_template': isTemplate,
        'page': page,
        'per_page': perPage,
      },
      onErrorResponse: parseElderErrorResponse,
      decode: (raw) => _RepoSupport.parsePagedEnvelope<ElderStreamSummary>(
        JsonParsers.requireMap(raw),
        ElderStreamSummary.fromJson,
      ),
    );
  }

  /// Fetches full stream canvas and lock detail from `GET /api/v1/streams/{id}`
  /// with offline SQLite fallback.
  Future<Result<CachedSnapshot<ElderStreamDetail>>> fetchStreamDetail(int id) {
    return _RepoSupport.getWithCache<ElderStreamDetail>(
      client: _client,
      offlineStore: _offlineStore,
      clock: _clock,
      path: '/api/v1/streams/$id',
      cacheCollection: 'elder_stream_detail',
      cacheKey: '$id',
      parse: ElderStreamDetail.fromJson,
    );
  }

  /// Fetches recent stream playbook execution runs from
  /// `GET /api/v1/streams/executions`.
  Future<Result<PagedResult<StreamExecutionItem>>> fetchStreamExecutions({
    int? streamId,
    String? status,
    String? source,
    int page = 1,
    int perPage = 50,
  }) {
    return _client.get<PagedResult<StreamExecutionItem>>(
      '/api/v1/streams/executions',
      query: <String, Object?>{
        'stream_id': streamId,
        'status': status,
        'source': source,
        'page': page,
        'per_page': perPage,
      },
      onErrorResponse: parseElderErrorResponse,
      decode: (raw) => _RepoSupport.parsePagedEnvelope<StreamExecutionItem>(
        JsonParsers.requireMap(raw),
        StreamExecutionItem.fromJson,
      ),
    );
  }

  /// Fetches paginated serverless CodeRun functions from `GET /api/v1/runs`.
  Future<Result<PagedResult<ElderRunFunction>>> fetchRuns({
    String? runtime,
    String? search,
    bool? isEnabled,
    int page = 1,
    int perPage = 50,
  }) {
    return _client.get<PagedResult<ElderRunFunction>>(
      '/api/v1/runs',
      query: <String, Object?>{
        'runtime': runtime,
        'search': search,
        'is_enabled': isEnabled,
        'page': page,
        'per_page': perPage,
      },
      onErrorResponse: parseElderErrorResponse,
      decode: (raw) => _RepoSupport.parsePagedEnvelope<ElderRunFunction>(
        JsonParsers.requireMap(raw),
        ElderRunFunction.fromJson,
      ),
    );
  }

  /// Fetches full CodeRun function definition and recent executions from
  /// `GET /api/v1/runs/{id}` with offline SQLite fallback.
  Future<Result<CachedSnapshot<ElderRunFunction>>> fetchRunDetail(int id) {
    return _RepoSupport.getWithCache<ElderRunFunction>(
      client: _client,
      offlineStore: _offlineStore,
      clock: _clock,
      path: '/api/v1/runs/$id',
      cacheCollection: 'elder_run_detail',
      cacheKey: '$id',
      parse: ElderRunFunction.fromJson,
    );
  }

  /// Fetches CodeRun execution history from `GET /api/v1/runs/executions`.
  Future<Result<PagedResult<ElderRunExecution>>> fetchRunExecutions({
    int? functionId,
    String? status,
    String? triggerType,
    int page = 1,
    int perPage = 50,
  }) {
    return _client.get<PagedResult<ElderRunExecution>>(
      '/api/v1/runs/executions',
      query: <String, Object?>{
        'function_id': functionId,
        'status': status,
        'trigger_type': triggerType,
        'page': page,
        'per_page': perPage,
      },
      onErrorResponse: parseElderErrorResponse,
      decode: (raw) => _RepoSupport.parsePagedEnvelope<ElderRunExecution>(
        JsonParsers.requireMap(raw),
        ElderRunExecution.fromJson,
      ),
    );
  }

  /// Fetches stdout/stderr logs and exit metadata for one CodeRun execution via
  /// `GET /api/v1/runs/executions/{executionId}`.
  Future<Result<ElderRunExecution>> fetchRunExecutionDetail(
    String executionId,
  ) async {
    final trimmed = executionId.trim();
    if (trimmed.isEmpty) {
      return const Result.err(
        ValidationFailure('execution_id', 'execution_id cannot be empty'),
      );
    }
    return _client.get<ElderRunExecution>(
      '/api/v1/runs/executions/${Uri.encodeComponent(trimmed)}',
      onErrorResponse: parseElderErrorResponse,
      decode: (raw) => ElderRunExecution.fromJson(JsonParsers.requireMap(raw)),
    );
  }

  /// Enqueues an on-demand invocation of CodeRun function [funcId] via
  /// `POST /api/v1/runs/{funcId}/invoke`.
  Future<Result<ElderRunExecution>> invokeRunFunction(
    int funcId, {
    Map<String, Object?>? inputData,
    String triggerType = 'manual',
  }) {
    return _client.post<ElderRunExecution>(
      '/api/v1/runs/$funcId/invoke',
      body: <String, Object?>{
        'trigger_type': triggerType,
        'input_data': ?inputData,
      },
      idempotencyKey: _RepoSupport.generateUuidV4(_random),
      onErrorResponse: parseElderErrorResponse,
      decode: (raw) {
        final map = JsonParsers.requireMap(raw);
        final nested = JsonParsers.optionalMap(map['execution'], 'execution');
        return ElderRunExecution.fromJson(nested ?? map);
      },
    );
  }

  /// Fetches paginated AI governance resources from `GET /api/v1/ai/resources`.
  Future<Result<PagedResult<ElderAiResource>>> fetchAiResources({
    String? search,
    String? resourceType,
    String? status,
    int? organizationId,
    int page = 1,
    int perPage = 50,
  }) {
    return _client.get<PagedResult<ElderAiResource>>(
      '/api/v1/ai/resources',
      query: <String, Object?>{
        'search': search,
        'resource_type': resourceType,
        'status': status,
        'organization_id': organizationId,
        'page': page,
        'per_page': perPage,
      },
      onErrorResponse: parseElderErrorResponse,
      decode: (raw) => _RepoSupport.parsePagedEnvelope<ElderAiResource>(
        JsonParsers.requireMap(raw),
        ElderAiResource.fromJson,
      ),
    );
  }
}
