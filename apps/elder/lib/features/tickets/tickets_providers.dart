import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:penguin_core/contracts.dart';
import 'package:penguin_core/state.dart';
import 'package:penguin_core/offline.dart';

import '../../core/elder_providers.dart';
import '../../core/elder_repositories.dart';
import '../../core/models/models.dart';
import '../auth/elder_modules_repository.dart';

Duration? _noRetry(int retryCount, Object error) => null;

/// Active list segment on the Elder Tickets screen.
enum TicketSegment {
  /// Operational incidents (`ElderIssue.isIncident == true`).
  incidents,

  /// Non-incident issues (`ElderIssue.isIncident == false`).
  issues,

  /// Internal helpdesk tickets (`/api/v1/helpdesk/tickets`).
  helpdesk,
}

/// Allowed issue/incident status filter values.
const List<String> issueStatusValues = <String>[
  'open',
  'in_progress',
  'resolved',
  'closed',
];

/// Allowed helpdesk ticket status filter values.
const List<String> helpdeskStatusValues = <String>[
  'new',
  'open',
  'pending',
  'on_hold',
  'resolved',
  'closed',
];

/// Allowed priority filter values shared across issues and helpdesk tickets.
const List<String> ticketPriorityValues = <String>[
  'critical',
  'urgent',
  'high',
  'medium',
  'low',
];

/// Parses a positive numeric identifier from an [ElderUserProfile] string field,
/// returning `null` when absent, blank, non-numeric, or non-positive.
int? parseProfileIntId(String? raw) {
  if (raw == null) {
    return null;
  }
  final trimmed = raw.trim();
  if (trimmed.isEmpty) {
    return null;
  }
  final parsed = int.tryParse(trimmed);
  if (parsed == null || parsed <= 0) {
    return null;
  }
  return parsed;
}

/// Immutable filter and search criteria driving the Elder Tickets list view.
@immutable
class TicketsFilterState {
  /// Creates a [TicketsFilterState] with optional active filters.
  const TicketsFilterState({
    this.segment = TicketSegment.incidents,
    this.status,
    this.priority,
    this.assignedToMe = false,
    this.searchQuery = '',
  });

  /// Currently selected list segment (`incidents`, `issues`, or `helpdesk`).
  final TicketSegment segment;

  /// Optional lowercase status filter, or `null` for all statuses.
  final String? status;

  /// Optional lowercase priority filter, or `null` for all priorities.
  final String? priority;

  /// Whether to restrict results to items assigned to the current user.
  final bool assignedToMe;

  /// Current search query string (empty when browsing the standard list).
  final String searchQuery;

  /// Returns a copy with updated fields, supporting explicit clearing of
  /// nullable [status] and [priority] filters.
  TicketsFilterState copyWith({
    TicketSegment? segment,
    String? status,
    bool clearStatus = false,
    String? priority,
    bool clearPriority = false,
    bool? assignedToMe,
    String? searchQuery,
  }) {
    return TicketsFilterState(
      segment: segment ?? this.segment,
      status: clearStatus ? null : (status ?? this.status),
      priority: clearPriority ? null : (priority ?? this.priority),
      assignedToMe: assignedToMe ?? this.assignedToMe,
      searchQuery: searchQuery ?? this.searchQuery,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is TicketsFilterState &&
        other.segment == segment &&
        other.status == status &&
        other.priority == priority &&
        other.assignedToMe == assignedToMe &&
        other.searchQuery == searchQuery;
  }

  @override
  int get hashCode =>
      Object.hash(segment, status, priority, assignedToMe, searchQuery);
}

/// Manages active [TicketsFilterState] across segments, status/priority chips,
/// assignee toggle, and search bar input.
class TicketsFilterNotifier extends Notifier<TicketsFilterState> {
  @override
  TicketsFilterState build() => const TicketsFilterState();

  /// Switches the active [TicketSegment], clearing incompatible status filters
  /// and resetting tablet detail selection when moving across segments.
  void setSegment(TicketSegment segment) {
    if (state.segment == segment) {
      return;
    }
    final validStatuses = segment == TicketSegment.helpdesk
        ? helpdeskStatusValues
        : issueStatusValues;
    final keepStatus =
        state.status != null && validStatuses.contains(state.status);
    state = state.copyWith(segment: segment, clearStatus: !keepStatus);
    if (ref.exists(selectedIssueIdProvider)) {
      ref.read(selectedIssueIdProvider.notifier).select(null);
    }
    if (ref.exists(selectedHelpdeskTicketIdProvider)) {
      ref.read(selectedHelpdeskTicketIdProvider.notifier).select(null);
    }
  }

  /// Toggles [status] on or off (selecting the active chip clears it).
  void toggleStatus(String status) {
    final normalized = status.trim().toLowerCase();
    if (state.status == normalized) {
      state = state.copyWith(clearStatus: true);
    } else {
      state = state.copyWith(status: normalized);
    }
  }

  /// Toggles [priority] on or off (selecting the active chip clears it).
  void togglePriority(String priority) {
    final normalized = priority.trim().toLowerCase();
    if (state.priority == normalized) {
      state = state.copyWith(clearPriority: true);
    } else {
      state = state.copyWith(priority: normalized);
    }
  }

  /// Sets whether to filter tickets assigned to the signed-in user.
  void setAssignedToMe(bool value) {
    if (state.assignedToMe == value) {
      return;
    }
    state = state.copyWith(assignedToMe: value);
  }

  /// Updates the active search query string.
  void setSearchQuery(String query) {
    final normalized = query.trim();
    if (state.searchQuery == normalized) {
      return;
    }
    state = state.copyWith(searchQuery: normalized);
  }

  /// Clears status, priority, assignee, and search filters while keeping segment.
  void clearFilters() {
    state = TicketsFilterState(segment: state.segment);
  }
}

/// Riverpod provider exposing [TicketsFilterNotifier].
final ticketsFilterProvider =
    NotifierProvider<TicketsFilterNotifier, TicketsFilterState>(
      TicketsFilterNotifier.new,
    );

/// Holds the currently selected issue/incident ID for tablet master-detail.
class SelectedIssueIdNotifier extends Notifier<int?> {
  @override
  int? build() => null;

  /// Selects [issueId] or clears selection when `null`.
  void select(int? issueId) {
    state = issueId;
  }
}

/// Riverpod provider tracking the selected issue/incident ID on tablet layouts.
final selectedIssueIdProvider = NotifierProvider<SelectedIssueIdNotifier, int?>(
  SelectedIssueIdNotifier.new,
);

/// Holds the currently selected helpdesk ticket ID for tablet master-detail.
class SelectedHelpdeskTicketIdNotifier extends Notifier<int?> {
  @override
  int? build() => null;

  /// Selects [ticketId] or clears selection when `null`.
  void select(int? ticketId) {
    state = ticketId;
  }
}

/// Riverpod provider tracking the selected helpdesk ticket ID on tablet layouts.
final selectedHelpdeskTicketIdProvider =
    NotifierProvider<SelectedHelpdeskTicketIdNotifier, int?>(
      SelectedHelpdeskTicketIdNotifier.new,
    );

/// Resolves whether the `helpdesk` module is effectively enabled for the current
/// session via [elderEffectiveModulesProvider] (sourced from [ElderModulesRepository]).
final helpdeskModuleEnabledProvider = Provider<bool>((ref) {
  final modules = ref.watch(elderEffectiveModulesProvider);
  return modules.any((module) => module.name == 'helpdesk' && module.effective);
});

/// Snapshot of fetched issues/incidents paired with offline cache metadata.
@immutable
class IssuesListSnapshot {
  /// Creates an [IssuesListSnapshot] instance.
  const IssuesListSnapshot({
    required this.items,
    required this.total,
    required this.fromCache,
    this.fetchedAt,
    this.isSearchResult = false,
  });

  /// Loaded issue and incident records before segment `isIncident` split.
  final List<ElderIssue> items;

  /// Total items reported by the API or search envelope.
  final int total;

  /// `true` when served from offline SQLite cache after a [NetworkFailure].
  final bool fromCache;

  /// Timestamp when the cached snapshot was originally fetched from Elder.
  final DateTime? fetchedAt;

  /// `true` when populated from `GET /api/v1/search/issues`.
  final bool isSearchResult;

  /// Returns a copy with updated [items] and [total].
  IssuesListSnapshot copyWith({
    List<ElderIssue>? items,
    int? total,
    bool? fromCache,
    DateTime? fetchedAt,
    bool? isSearchResult,
  }) {
    return IssuesListSnapshot(
      items: items ?? this.items,
      total: total ?? this.total,
      fromCache: fromCache ?? this.fromCache,
      fetchedAt: fetchedAt ?? this.fetchedAt,
      isSearchResult: isSearchResult ?? this.isSearchResult,
    );
  }
}

/// Snapshot of fetched helpdesk tickets paired with offline cache metadata.
@immutable
class HelpdeskListSnapshot {
  /// Creates a [HelpdeskListSnapshot] instance.
  const HelpdeskListSnapshot({
    required this.items,
    required this.total,
    required this.fromCache,
    this.fetchedAt,
  });

  /// Loaded helpdesk tickets.
  final List<HelpdeskTicket> items;

  /// Total tickets reported by the API envelope.
  final int total;

  /// `true` when served from offline SQLite cache after a [NetworkFailure].
  final bool fromCache;

  /// Timestamp when the cached snapshot was originally fetched from Elder.
  final DateTime? fetchedAt;

  /// Returns a copy with updated [items] and [total].
  HelpdeskListSnapshot copyWith({
    List<HelpdeskTicket>? items,
    int? total,
    bool? fromCache,
    DateTime? fetchedAt,
  }) {
    return HelpdeskListSnapshot(
      items: items ?? this.items,
      total: total ?? this.total,
      fromCache: fromCache ?? this.fromCache,
      fetchedAt: fetchedAt ?? this.fetchedAt,
    );
  }
}

/// Loads and caches issues/incidents using [ElderIssuesRepository.fetchIssues]
/// or [ElderIssuesRepository.searchIssues] based on active query criteria.
class IssuesListNotifier extends AsyncNotifier<IssuesListSnapshot> {
  @override
  Future<IssuesListSnapshot> build() async {
    final repo = ref.watch(elderIssuesRepositoryProvider);
    final queryCriteria = ref.watch(
      ticketsFilterProvider.select(
        (f) => (
          status: f.status,
          priority: f.priority,
          assignedToMe: f.assignedToMe,
          searchQuery: f.searchQuery,
        ),
      ),
    );
    final profile = ref.watch(elderUserProfileProvider);
    final myUserId = queryCriteria.assignedToMe
        ? parseProfileIntId(profile?.id)
        : null;
    if (queryCriteria.assignedToMe && myUserId == null) {
      throw const ValidationFailure(
        'user_id',
        'Numeric user profile ID is required for Assigned to me filter',
      );
    }
    return _load(
      repo: repo,
      status: queryCriteria.status,
      priority: queryCriteria.priority,
      assigneeId: myUserId,
      searchQuery: queryCriteria.searchQuery,
    );
  }

  Future<IssuesListSnapshot> _load({
    required ElderIssuesRepository repo,
    required String? status,
    required String? priority,
    required int? assigneeId,
    required String searchQuery,
  }) async {
    if (searchQuery.trim().isNotEmpty) {
      final result = await repo.searchIssues(
        q: searchQuery.trim(),
        status: status,
        priority: priority,
        assigneeId: assigneeId,
      );
      return result.fold((page) {
        final filtered = _applyClientFilters(
          page.items,
          status: status,
          priority: priority,
          assigneeId: assigneeId,
        );
        return IssuesListSnapshot(
          items: List<ElderIssue>.unmodifiable(filtered),
          total: filtered.length,
          fromCache: false,
          isSearchResult: true,
        );
      }, (failure) => throw failure);
    }

    final result = await repo.fetchIssues(
      status: status,
      priority: priority,
      assigneeId: assigneeId,
    );
    return result.fold((snapshot) {
      final filtered = _applyClientFilters(
        snapshot.data.items,
        status: status,
        priority: priority,
        assigneeId: assigneeId,
      );
      return IssuesListSnapshot(
        items: List<ElderIssue>.unmodifiable(filtered),
        total: filtered.length,
        fromCache: snapshot.fromCache,
        fetchedAt: snapshot.fetchedAt,
      );
    }, (failure) => throw failure);
  }

  List<ElderIssue> _applyClientFilters(
    List<ElderIssue> items, {
    required String? status,
    required String? priority,
    required int? assigneeId,
  }) {
    return items
        .where((issue) {
          if (status != null && issue.status != status) {
            return false;
          }
          if (priority != null && issue.priority != priority) {
            return false;
          }
          if (assigneeId != null && issue.assigneeId != assigneeId) {
            return false;
          }
          return true;
        })
        .toList(growable: false);
  }

  /// Explicitly reloads the issues/incidents list from the repository.
  Future<void> refresh() async {
    state = const AsyncLoading<IssuesListSnapshot>();
    state = await AsyncValue.guard(() async {
      final f = ref.read(ticketsFilterProvider);
      final profile = ref.read(elderUserProfileProvider);
      final myUserId = f.assignedToMe ? parseProfileIntId(profile?.id) : null;
      if (f.assignedToMe && myUserId == null) {
        throw const ValidationFailure(
          'user_id',
          'Numeric user profile ID is required for Assigned to me filter',
        );
      }
      return _load(
        repo: ref.read(elderIssuesRepositoryProvider),
        status: f.status,
        priority: f.priority,
        assigneeId: myUserId,
        searchQuery: f.searchQuery,
      );
    });
  }

  /// Updates or prepends [issue] in the currently loaded snapshot when matching
  /// active filters, avoiding an extra network round-trip.
  void upsertIssue(ElderIssue issue) {
    final current = state.value;
    if (current == null) {
      return;
    }
    final filter = ref.read(ticketsFilterProvider);
    final myUserId = filter.assignedToMe
        ? parseProfileIntId(ref.read(elderUserProfileProvider)?.id)
        : null;
    final matchesFilter =
        (filter.status == null || issue.status == filter.status) &&
        (filter.priority == null || issue.priority == filter.priority) &&
        (!filter.assignedToMe || issue.assigneeId == myUserId);

    final existingIndex = current.items.indexWhere((i) => i.id == issue.id);
    final updatedItems = <ElderIssue>[...current.items];
    if (existingIndex >= 0) {
      if (matchesFilter) {
        updatedItems[existingIndex] = issue;
      } else {
        updatedItems.removeAt(existingIndex);
      }
    } else if (matchesFilter) {
      updatedItems.insert(0, issue);
    }
    state = AsyncData<IssuesListSnapshot>(
      current.copyWith(
        items: List<ElderIssue>.unmodifiable(updatedItems),
        total: updatedItems.length,
      ),
    );
  }
}

/// Riverpod provider exposing [IssuesListNotifier].
final issuesListProvider =
    AsyncNotifierProvider<IssuesListNotifier, IssuesListSnapshot>(
      IssuesListNotifier.new,
      retry: _noRetry,
    );

/// Projects [issuesListProvider] down to either incidents (`isIncident == true`)
/// or issues (`isIncident == false`) matching the active segment.
final visibleIssuesProvider = Provider<AsyncValue<IssuesListSnapshot>>((ref) {
  final segment = ref.watch(ticketsFilterProvider.select((f) => f.segment));
  final wantIncident = segment == TicketSegment.incidents;
  final listAsync = ref.watch(issuesListProvider);
  return listAsync.whenData((snapshot) {
    final filtered = snapshot.items
        .where((issue) => issue.isIncident == wantIncident)
        .toList(growable: false);
    return snapshot.copyWith(items: filtered, total: filtered.length);
  });
});

/// Loads and filters helpdesk tickets from [ElderIssuesRepository.fetchHelpdeskTickets].
class HelpdeskListNotifier extends AsyncNotifier<HelpdeskListSnapshot> {
  @override
  Future<HelpdeskListSnapshot> build() async {
    final repo = ref.watch(elderIssuesRepositoryProvider);
    final queryCriteria = ref.watch(
      ticketsFilterProvider.select(
        (f) => (
          status: f.status,
          priority: f.priority,
          assignedToMe: f.assignedToMe,
          searchQuery: f.searchQuery,
        ),
      ),
    );
    final profile = ref.watch(elderUserProfileProvider);
    final myUserId = queryCriteria.assignedToMe
        ? parseProfileIntId(profile?.id)
        : null;
    if (queryCriteria.assignedToMe && myUserId == null) {
      throw const ValidationFailure(
        'user_id',
        'Numeric user profile ID is required for Assigned to me filter',
      );
    }
    return _load(
      repo: repo,
      status: queryCriteria.status,
      priority: queryCriteria.priority,
      assigneeId: myUserId,
      searchQuery: queryCriteria.searchQuery,
    );
  }

  Future<HelpdeskListSnapshot> _load({
    required ElderIssuesRepository repo,
    required String? status,
    required String? priority,
    required int? assigneeId,
    required String searchQuery,
  }) async {
    final result = await repo.fetchHelpdeskTickets(
      status: status,
      priority: priority,
      assigneeId: assigneeId,
    );
    return result.fold((snapshot) {
      final needle = searchQuery.trim().toLowerCase();
      final filtered = snapshot.data.items
          .where((ticket) {
            if (status != null && ticket.status != status) {
              return false;
            }
            if (priority != null && ticket.priority != priority) {
              return false;
            }
            if (assigneeId != null && ticket.assigneeId != assigneeId) {
              return false;
            }
            if (needle.isNotEmpty) {
              final haystack = <String>[
                ticket.subject,
                ticket.villageId ?? '',
                ticket.category ?? '',
                ...ticket.tags,
              ].join(' ').toLowerCase();
              if (!haystack.contains(needle)) {
                return false;
              }
            }
            return true;
          })
          .toList(growable: false);
      return HelpdeskListSnapshot(
        items: List<HelpdeskTicket>.unmodifiable(filtered),
        total: filtered.length,
        fromCache: snapshot.fromCache,
        fetchedAt: snapshot.fetchedAt,
      );
    }, (failure) => throw failure);
  }

  /// Explicitly reloads the helpdesk ticket list from the repository.
  Future<void> refresh() async {
    state = const AsyncLoading<HelpdeskListSnapshot>();
    state = await AsyncValue.guard(() async {
      final f = ref.read(ticketsFilterProvider);
      final profile = ref.read(elderUserProfileProvider);
      final myUserId = f.assignedToMe ? parseProfileIntId(profile?.id) : null;
      if (f.assignedToMe && myUserId == null) {
        throw const ValidationFailure(
          'user_id',
          'Numeric user profile ID is required for Assigned to me filter',
        );
      }
      return _load(
        repo: ref.read(elderIssuesRepositoryProvider),
        status: f.status,
        priority: f.priority,
        assigneeId: myUserId,
        searchQuery: f.searchQuery,
      );
    });
  }

  /// Updates or prepends [ticket] in the loaded helpdesk snapshot in-place.
  void upsertTicket(HelpdeskTicket ticket) {
    final current = state.value;
    if (current == null) {
      return;
    }
    final filter = ref.read(ticketsFilterProvider);
    final myUserId = filter.assignedToMe
        ? parseProfileIntId(ref.read(elderUserProfileProvider)?.id)
        : null;
    final matchesFilter =
        (filter.status == null || ticket.status == filter.status) &&
        (filter.priority == null || ticket.priority == filter.priority) &&
        (!filter.assignedToMe || ticket.assigneeId == myUserId);

    final existingIndex = current.items.indexWhere((t) => t.id == ticket.id);
    final updatedItems = <HelpdeskTicket>[...current.items];
    if (existingIndex >= 0) {
      if (matchesFilter) {
        updatedItems[existingIndex] = ticket;
      } else {
        updatedItems.removeAt(existingIndex);
      }
    } else if (matchesFilter) {
      updatedItems.insert(0, ticket);
    }
    state = AsyncData<HelpdeskListSnapshot>(
      current.copyWith(
        items: List<HelpdeskTicket>.unmodifiable(updatedItems),
        total: updatedItems.length,
      ),
    );
  }
}

/// Riverpod provider exposing [HelpdeskListNotifier].
final helpdeskListProvider =
    AsyncNotifierProvider<HelpdeskListNotifier, HelpdeskListSnapshot>(
      HelpdeskListNotifier.new,
      retry: _noRetry,
    );

/// Loads and caches a single [ElderIssue] by numeric [issueId].
class IssueDetailNotifier extends AsyncNotifier<CachedSnapshot<ElderIssue>> {
  /// Creates an [IssueDetailNotifier] scoped to [issueId].
  IssueDetailNotifier(this.issueId);

  /// Numeric identifier of the issue being viewed.
  final int issueId;

  @override
  Future<CachedSnapshot<ElderIssue>> build() {
    final repo = ref.watch(elderIssuesRepositoryProvider);
    return _fetch(repo: repo);
  }

  Future<CachedSnapshot<ElderIssue>> _fetch({
    required ElderIssuesRepository repo,
  }) async {
    final result = await repo.fetchIssue(issueId);
    return result.fold((snapshot) => snapshot, (failure) => throw failure);
  }

  /// Re-fetches the issue detail from [ElderIssuesRepository.fetchIssue].
  Future<void> refresh() async {
    state = const AsyncLoading<CachedSnapshot<ElderIssue>>();
    state = await AsyncValue.guard(
      () => _fetch(repo: ref.read(elderIssuesRepositoryProvider)),
    );
  }

  /// Applies a freshly synced [ElderIssue] without triggering an extra HTTP read.
  void applySyncedIssue(ElderIssue updated) {
    final clock = ref.read(clockProvider);
    state = AsyncData<CachedSnapshot<ElderIssue>>(
      CachedSnapshot<ElderIssue>(
        data: updated,
        fetchedAt: clock.now().toUtc(),
        fromCache: false,
      ),
    );
  }
}

/// Riverpod family provider exposing [IssueDetailNotifier] keyed by `issueId`.
final issueDetailProvider =
    AsyncNotifierProvider.family<
      IssueDetailNotifier,
      CachedSnapshot<ElderIssue>,
      int
    >(IssueDetailNotifier.new, retry: _noRetry);

/// Loads and caches comments for an issue by numeric [issueId].
class IssueCommentsNotifier
    extends AsyncNotifier<CachedSnapshot<List<ElderIssueComment>>> {
  /// Creates an [IssueCommentsNotifier] scoped to [issueId].
  IssueCommentsNotifier(this.issueId);

  /// Numeric identifier of the parent issue.
  final int issueId;

  @override
  Future<CachedSnapshot<List<ElderIssueComment>>> build() {
    final repo = ref.watch(elderIssuesRepositoryProvider);
    return _fetch(repo: repo);
  }

  Future<CachedSnapshot<List<ElderIssueComment>>> _fetch({
    required ElderIssuesRepository repo,
  }) async {
    final result = await repo.fetchComments(issueId);
    return result.fold((snapshot) => snapshot, (failure) => throw failure);
  }

  /// Re-fetches comments from [ElderIssuesRepository.fetchComments].
  Future<void> refresh() async {
    state = const AsyncLoading<CachedSnapshot<List<ElderIssueComment>>>();
    state = await AsyncValue.guard(
      () => _fetch(repo: ref.read(elderIssuesRepositoryProvider)),
    );
  }

  /// Appends a synced [ElderIssueComment] to the loaded timeline in-place.
  void appendComment(ElderIssueComment comment) {
    final current = state.value;
    final clock = ref.read(clockProvider);
    if (current == null) {
      state = AsyncData<CachedSnapshot<List<ElderIssueComment>>>(
        CachedSnapshot<List<ElderIssueComment>>(
          data: List<ElderIssueComment>.unmodifiable(<ElderIssueComment>[
            comment,
          ]),
          fetchedAt: clock.now().toUtc(),
          fromCache: false,
        ),
      );
      return;
    }
    state = AsyncData<CachedSnapshot<List<ElderIssueComment>>>(
      CachedSnapshot<List<ElderIssueComment>>(
        data: List<ElderIssueComment>.unmodifiable(<ElderIssueComment>[
          ...current.data,
          comment,
        ]),
        fetchedAt: clock.now().toUtc(),
        fromCache: current.fromCache,
      ),
    );
  }
}

/// Riverpod family provider exposing [IssueCommentsNotifier] keyed by `issueId`.
final issueCommentsProvider =
    AsyncNotifierProvider.family<
      IssueCommentsNotifier,
      CachedSnapshot<List<ElderIssueComment>>,
      int
    >(IssueCommentsNotifier.new, retry: _noRetry);

/// Loads linked infrastructure entities from `GET /api/v1/issues/{id}/links`.
final issueLinksProvider = FutureProvider.family<List<ElderIssueLink>, int>((
  ref,
  issueId,
) async {
  final result = await ref
      .watch(elderIssuesRepositoryProvider)
      .fetchIssueLinks(issueId);
  return result.fold((links) => links, (failure) => throw failure);
}, retry: _noRetry);

/// Loads attached polymorphic resources from `GET /api/v1/issues/{id}/resources`.
final issueResourcesProvider =
    FutureProvider.family<List<ElderIssueResourceLink>, int>((
      ref,
      issueId,
    ) async {
      final result = await ref
          .watch(elderIssuesRepositoryProvider)
          .fetchIssueResources(issueId);
      return result.fold((resources) => resources, (failure) => throw failure);
    }, retry: _noRetry);

/// Loads and caches a single [HelpdeskTicket] by numeric [ticketId].
class HelpdeskTicketDetailNotifier
    extends AsyncNotifier<CachedSnapshot<HelpdeskTicket>> {
  /// Creates a [HelpdeskTicketDetailNotifier] scoped to [ticketId].
  HelpdeskTicketDetailNotifier(this.ticketId);

  /// Numeric identifier of the helpdesk ticket.
  final int ticketId;

  @override
  Future<CachedSnapshot<HelpdeskTicket>> build() {
    final repo = ref.watch(elderIssuesRepositoryProvider);
    return _fetch(repo: repo);
  }

  Future<CachedSnapshot<HelpdeskTicket>> _fetch({
    required ElderIssuesRepository repo,
  }) async {
    final result = await repo.fetchHelpdeskTicket(ticketId);
    return result.fold((snapshot) => snapshot, (failure) => throw failure);
  }

  /// Re-fetches the helpdesk ticket from [ElderIssuesRepository.fetchHelpdeskTicket].
  Future<void> refresh() async {
    state = const AsyncLoading<CachedSnapshot<HelpdeskTicket>>();
    state = await AsyncValue.guard(
      () => _fetch(repo: ref.read(elderIssuesRepositoryProvider)),
    );
  }

  /// Applies a freshly updated [HelpdeskTicket] without an extra HTTP GET.
  void applySyncedTicket(HelpdeskTicket updated) {
    final clock = ref.read(clockProvider);
    state = AsyncData<CachedSnapshot<HelpdeskTicket>>(
      CachedSnapshot<HelpdeskTicket>(
        data: updated,
        fetchedAt: clock.now().toUtc(),
        fromCache: false,
      ),
    );
  }
}

/// Riverpod family provider exposing [HelpdeskTicketDetailNotifier] by `ticketId`.
final helpdeskTicketDetailProvider =
    AsyncNotifierProvider.family<
      HelpdeskTicketDetailNotifier,
      CachedSnapshot<HelpdeskTicket>,
      int
    >(HelpdeskTicketDetailNotifier.new, retry: _noRetry);

/// Loads thread messages for a helpdesk ticket by numeric [ticketId].
class HelpdeskMessagesNotifier extends AsyncNotifier<List<HelpdeskMessage>> {
  /// Creates a [HelpdeskMessagesNotifier] scoped to [ticketId].
  HelpdeskMessagesNotifier(this.ticketId);

  /// Numeric identifier of the parent helpdesk ticket.
  final int ticketId;

  @override
  Future<List<HelpdeskMessage>> build() {
    final repo = ref.watch(elderIssuesRepositoryProvider);
    return _fetch(repo: repo);
  }

  Future<List<HelpdeskMessage>> _fetch({
    required ElderIssuesRepository repo,
  }) async {
    final result = await repo.fetchHelpdeskMessages(ticketId);
    return result.fold((page) => page.items, (failure) => throw failure);
  }

  /// Re-fetches thread messages from the repository.
  Future<void> refresh() async {
    state = const AsyncLoading<List<HelpdeskMessage>>();
    state = await AsyncValue.guard(
      () => _fetch(repo: ref.read(elderIssuesRepositoryProvider)),
    );
  }

  /// Appends a newly posted [HelpdeskMessage] to the thread in-place.
  void appendMessage(HelpdeskMessage message) {
    final current = state.value ?? const <HelpdeskMessage>[];
    state = AsyncData<List<HelpdeskMessage>>(
      List<HelpdeskMessage>.unmodifiable(<HelpdeskMessage>[
        ...current,
        message,
      ]),
    );
  }
}

/// Riverpod family provider exposing [HelpdeskMessagesNotifier] by `ticketId`.
final helpdeskMessagesProvider =
    AsyncNotifierProvider.family<
      HelpdeskMessagesNotifier,
      List<HelpdeskMessage>,
      int
    >(HelpdeskMessagesNotifier.new, retry: _noRetry);

/// Loads aggregated helpdesk SLA and volume stats with offline cache fallback.
final helpdeskStatsProvider =
    FutureProvider<CachedSnapshot<HelpdeskDashboardStats>>((ref) async {
      final result = await ref
          .watch(elderIssuesRepositoryProvider)
          .fetchHelpdeskStats();
      return result.fold((snapshot) => snapshot, (failure) => throw failure);
    }, retry: _noRetry);

/// Coordinates create, update, assign, and comment/message mutations across
/// issues, incidents, and helpdesk tickets, tracking in-flight submission state.
class TicketsMutationNotifier extends Notifier<bool> {
  @override
  bool build() => false;

  /// Creates a new issue or incident via [ElderIssuesRepository.createIssue]
  /// and inserts it into the active list on success.
  Future<Result<ElderIssue>> createIssue({
    required String title,
    required int organizationId,
    String? description,
    String? priority,
    String? issueType,
    bool isIncident = false,
  }) async {
    state = true;
    try {
      final result = await ref
          .read(elderIssuesRepositoryProvider)
          .createIssue(
            title: title,
            organizationId: organizationId,
            description: description,
            priority: priority,
            issueType: issueType,
            isIncident: isIncident,
          );
      if (!ref.mounted) {
        return result;
      }
      result.fold(
        (created) {
          _recordMetric('create_issue', 'synced');
          if (ref.exists(issuesListProvider)) {
            ref.read(issuesListProvider.notifier).upsertIssue(created);
          }
        },
        (failure) {
          _recordFailure('create_issue', failure);
        },
      );
      return result;
    } finally {
      if (ref.mounted) {
        state = false;
      }
    }
  }

  /// Updates an issue's status or priority via [ElderIssuesRepository.updateIssue],
  /// supporting both immediate sync and offline [SyncQueue] queueing.
  Future<Result<WriteResult<ElderIssue>>> updateIssue(
    int id, {
    String? status,
    String? priority,
  }) async {
    state = true;
    try {
      final result = await ref
          .read(elderIssuesRepositoryProvider)
          .updateIssue(id, status: status, priority: priority);
      if (!ref.mounted) {
        return result;
      }
      result.fold(
        (writeResult) {
          _recordMetric('update_issue', writeResult.status.name);
          final updated = writeResult.data;
          if (writeResult.status == WriteSyncStatus.synced && updated != null) {
            if (ref.exists(issueDetailProvider(id))) {
              ref
                  .read(issueDetailProvider(id).notifier)
                  .applySyncedIssue(updated);
            }
            if (ref.exists(issuesListProvider)) {
              ref.read(issuesListProvider.notifier).upsertIssue(updated);
            }
          }
        },
        (failure) {
          _recordFailure('update_issue', failure);
        },
      );
      return result;
    } finally {
      if (ref.mounted) {
        state = false;
      }
    }
  }

  /// Adds a comment to an issue via [ElderIssuesRepository.addComment],
  /// supporting immediate sync and offline [SyncQueue] queueing.
  Future<Result<WriteResult<ElderIssueComment>>> addComment(
    int id,
    String content,
  ) async {
    state = true;
    try {
      final result = await ref
          .read(elderIssuesRepositoryProvider)
          .addComment(id, content);
      if (!ref.mounted) {
        return result;
      }
      result.fold(
        (writeResult) {
          _recordMetric('add_comment', writeResult.status.name);
          final comment = writeResult.data;
          if (writeResult.status == WriteSyncStatus.synced && comment != null) {
            if (ref.exists(issueCommentsProvider(id))) {
              ref
                  .read(issueCommentsProvider(id).notifier)
                  .appendComment(comment);
            }
          }
        },
        (failure) {
          _recordFailure('add_comment', failure);
        },
      );
      return result;
    } finally {
      if (ref.mounted) {
        state = false;
      }
    }
  }

  /// Creates a helpdesk ticket via [ElderIssuesRepository.createHelpdeskTicket]
  /// and inserts it into the active helpdesk list on success.
  Future<Result<HelpdeskTicket>> createHelpdeskTicket({
    required String subject,
    required int requesterId,
    String priority = 'medium',
    String channel = 'web',
    String? category,
  }) async {
    state = true;
    try {
      final result = await ref
          .read(elderIssuesRepositoryProvider)
          .createHelpdeskTicket(
            subject: subject,
            requesterId: requesterId,
            priority: priority,
            channel: channel,
            category: category,
          );
      if (!ref.mounted) {
        return result;
      }
      result.fold(
        (created) {
          _recordMetric('create_helpdesk_ticket', 'synced');
          if (ref.exists(helpdeskListProvider)) {
            ref.read(helpdeskListProvider.notifier).upsertTicket(created);
          }
        },
        (failure) {
          _recordFailure('create_helpdesk_ticket', failure);
        },
      );
      return result;
    } finally {
      if (ref.mounted) {
        state = false;
      }
    }
  }

  /// Updates a helpdesk ticket's status or priority and syncs local state.
  Future<Result<HelpdeskTicket>> updateHelpdeskTicket(
    int id, {
    String? status,
    String? priority,
  }) async {
    state = true;
    try {
      final result = await ref
          .read(elderIssuesRepositoryProvider)
          .updateHelpdeskTicket(id, status: status, priority: priority);
      if (!ref.mounted) {
        return result;
      }
      result.fold(
        (updated) {
          _recordMetric('update_helpdesk_ticket', 'synced');
          if (ref.exists(helpdeskTicketDetailProvider(id))) {
            ref
                .read(helpdeskTicketDetailProvider(id).notifier)
                .applySyncedTicket(updated);
          }
          if (ref.exists(helpdeskListProvider)) {
            ref.read(helpdeskListProvider.notifier).upsertTicket(updated);
          }
        },
        (failure) {
          _recordFailure('update_helpdesk_ticket', failure);
        },
      );
      return result;
    } finally {
      if (ref.mounted) {
        state = false;
      }
    }
  }

  /// Assigns a helpdesk ticket to [assigneeId] and syncs local state.
  Future<Result<HelpdeskTicket>> assignHelpdeskTicket(
    int id, {
    required int assigneeId,
  }) async {
    state = true;
    try {
      final result = await ref
          .read(elderIssuesRepositoryProvider)
          .assignHelpdeskTicket(id, assigneeId: assigneeId);
      if (!ref.mounted) {
        return result;
      }
      result.fold(
        (updated) {
          _recordMetric('assign_helpdesk_ticket', 'synced');
          if (ref.exists(helpdeskTicketDetailProvider(id))) {
            ref
                .read(helpdeskTicketDetailProvider(id).notifier)
                .applySyncedTicket(updated);
          }
          if (ref.exists(helpdeskListProvider)) {
            ref.read(helpdeskListProvider.notifier).upsertTicket(updated);
          }
        },
        (failure) {
          _recordFailure('assign_helpdesk_ticket', failure);
        },
      );
      return result;
    } finally {
      if (ref.mounted) {
        state = false;
      }
    }
  }

  /// Posts a reply or internal note to a helpdesk ticket using [senderId].
  Future<Result<HelpdeskMessage>> addHelpdeskMessage(
    int ticketId, {
    required int senderId,
    required String bodyText,
    required bool isInternal,
  }) async {
    state = true;
    try {
      final result = await ref
          .read(elderIssuesRepositoryProvider)
          .addHelpdeskMessage(
            ticketId,
            senderId: senderId,
            bodyText: bodyText,
            messageType: isInternal ? 'note' : 'reply',
            isInternal: isInternal,
          );
      if (!ref.mounted) {
        return result;
      }
      result.fold(
        (message) {
          _recordMetric('add_helpdesk_message', 'synced');
          if (ref.exists(helpdeskMessagesProvider(ticketId))) {
            ref
                .read(helpdeskMessagesProvider(ticketId).notifier)
                .appendMessage(message);
          }
        },
        (failure) {
          _recordFailure('add_helpdesk_message', failure);
        },
      );
      return result;
    } finally {
      if (ref.mounted) {
        state = false;
      }
    }
  }

  void _recordMetric(String action, String outcome) {
    ref
        .read(metricsSinkProvider)
        .counter(
          'elder.tickets.mutation',
          1,
          attributes: <String, Object?>{'action': action, 'outcome': outcome},
        );
    ref
        .read(loggerProvider)
        .info(
          'Ticket mutation completed',
          attributes: <String, Object?>{'action': action, 'outcome': outcome},
        );
  }

  void _recordFailure(String action, Failure failure) {
    ref
        .read(metricsSinkProvider)
        .counter(
          'elder.tickets.mutation',
          1,
          attributes: <String, Object?>{
            'action': action,
            'outcome': 'error',
            'failure_type': failure.runtimeType.toString(),
          },
        );
    ref
        .read(loggerProvider)
        .warn(
          'Ticket mutation failed',
          attributes: <String, Object?>{
            'action': action,
            'failure_type': failure.runtimeType.toString(),
          },
        );
  }
}

/// Riverpod provider exposing [TicketsMutationNotifier] (`true` while submitting).
final ticketsMutationProvider = NotifierProvider<TicketsMutationNotifier, bool>(
  TicketsMutationNotifier.new,
);
