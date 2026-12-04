import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:penguin_core/penguin_core.dart';

import '../../core/elder_providers.dart';
import '../../core/elder_repositories.dart';
import '../../core/models/models.dart';
import '../auth/elder_modules_repository.dart';

/// Active on-call rotation summary paired with its current shift responder.
///
/// Combines rotation metadata with optional [CurrentOnCall] status resolved
/// from `/api/v1/on-call/rotations/current/organization/{id}` or rotation detail.
@immutable
class OnCallRotationStatus {
  /// Creates an [OnCallRotationStatus] summary entry.
  const OnCallRotationStatus({
    required this.id,
    required this.name,
    this.description,
    this.scopeType,
    this.scheduleType,
    this.handoffTimezone,
    this.isActive = true,
    this.currentOncall,
  });

  /// Numeric rotation identifier.
  final int id;

  /// Human-readable rotation display name.
  final String name;

  /// Optional rotation description.
  final String? description;

  /// Rotation scope target (`organization` or `service`), if known.
  final String? scopeType;

  /// Rotation schedule algorithm (`weekly`, `cron`, etc.), if known.
  final String? scheduleType;

  /// IANA timezone used for shift handoffs, if known.
  final String? handoffTimezone;

  /// Whether the rotation is currently active.
  final bool isActive;

  /// Active shift responder, or `null` when nobody is currently scheduled.
  final CurrentOnCall? currentOncall;
}

/// Aggregated offline cache freshness status across loaded On-Call snapshots.
///
/// Reports [fromCache] as `true` whenever any cached read fell back to SQLite,
/// carrying the oldest cached [fetchedAt] timestamp for [StaleDataChip].
@immutable
class OnCallCacheStatus {
  /// Creates an [OnCallCacheStatus] descriptor.
  const OnCallCacheStatus({required this.fromCache, this.fetchedAt});

  /// Whether any loaded section is currently served from offline cache.
  final bool fromCache;

  /// Earliest fetch timestamp among snapshots served from offline cache.
  final DateTime? fetchedAt;
}

/// Aggregates [CachedSnapshot] metadata into a single [OnCallCacheStatus],
/// returning the earliest `fetchedAt` among cached snapshots when offline.
OnCallCacheStatus aggregateOnCallCacheStatus(
  Iterable<CachedSnapshot<Object?>?> snapshots,
) {
  DateTime? oldestCachedAt;
  for (final snapshot in snapshots) {
    if (snapshot == null || !snapshot.fromCache) {
      continue;
    }
    final fetchedAt = snapshot.fetchedAt;
    if (oldestCachedAt == null || fetchedAt.isBefore(oldestCachedAt)) {
      oldestCachedAt = fetchedAt;
    }
  }
  if (oldestCachedAt == null) {
    return const OnCallCacheStatus(fromCache: false);
  }
  return OnCallCacheStatus(fromCache: true, fetchedAt: oldestCachedAt);
}

/// Converts an arbitrary provider error object into a typed [Failure] so UI
/// error views can render user-safe messages without raw exception leakage.
Failure toOnCallFailure(Object error, StackTrace stackTrace) {
  if (error is Failure) {
    return error;
  }
  return UnknownFailure(error, stackTrace);
}

/// Returns priority sort rank (`critical` -> 0, `urgent` -> 1, `high` -> 2,
/// `medium` -> 3, `low` -> 4, other -> 5) for incident triage ordering.
int incidentPriorityRank(String priority) {
  return switch (priority.trim().toLowerCase()) {
    'critical' => 0,
    'urgent' => 1,
    'high' => 2,
    'medium' => 3,
    'low' => 4,
    _ => 5,
  };
}

int _compareActiveIncidents(ElderIssue a, ElderIssue b) {
  final priorityDiff = incidentPriorityRank(
    a.priority,
  ).compareTo(incidentPriorityRank(b.priority));
  if (priorityDiff != 0) {
    return priorityDiff;
  }
  final breachA = a.slaBreachAt;
  final breachB = b.slaBreachAt;
  if (breachA != null && breachB != null) {
    final breachDiff = breachA.compareTo(breachB);
    if (breachDiff != 0) {
      return breachDiff;
    }
  } else if (breachA != null) {
    return -1;
  } else if (breachB != null) {
    return 1;
  }
  return a.id.compareTo(b.id);
}

/// Disables Riverpod 3's automatic background retry loop on failed reads so
/// HTTP/cache failures fail loud immediately (HTTP retries are handled once by
/// [PenguinApiClient]'s [RetryPolicy]).
Duration? _noRetry(int retryCount, Object error) => null;

/// Resolves the numeric organization ID from [elderUserProfileProvider], or
/// `null` when unavailable or non-numeric.
final onCallOrganizationIdProvider = Provider<int?>((ref) {
  final rawOrgId = ref.watch(elderUserProfileProvider)?.organizationId;
  if (rawOrgId == null) {
    return null;
  }
  final parsed = int.tryParse(rawOrgId.trim());
  if (parsed == null || parsed <= 0) {
    return null;
  }
  return parsed;
});

/// Whether the `access_reviews` Elder module is effectively enabled for the
/// active tenant and user session.
final accessReviewsEffectiveProvider = Provider<bool>((ref) {
  final modules = ref.watch(elderEffectiveModulesProvider);
  return modules.any((m) => m.name == 'access_reviews' && m.effective);
});

/// Whether the `webhooks_alerting` Elder module is effectively enabled for
/// the active tenant and user session.
final webhooksAlertingEffectiveProvider = Provider<bool>((ref) {
  final modules = ref.watch(elderEffectiveModulesProvider);
  return modules.any((m) => m.name == 'webhooks_alerting' && m.effective);
});

/// Loads active incidents via [ElderIssuesRepository.fetchIssues], filtering
/// to `isIncident == true` with `open`/`in_progress` status and sorting
/// `critical`, `urgent`, and `high` priorities first while preserving cache info.
final activeIncidentsProvider =
    FutureProvider<CachedSnapshot<List<ElderIssue>>>((ref) async {
      final repo = ref.watch(elderIssuesRepositoryProvider);
      final result = await repo.fetchIssues(perPage: 50);
      return result.fold((snapshot) {
        final active =
            snapshot.data.items
                .where(
                  (issue) =>
                      issue.isIncident &&
                      (issue.status == 'open' || issue.status == 'in_progress'),
                )
                .toList()
              ..sort(_compareActiveIncidents);
        return CachedSnapshot<List<ElderIssue>>(
          data: List<ElderIssue>.unmodifiable(active),
          fetchedAt: snapshot.fetchedAt,
          fromCache: snapshot.fromCache,
        );
      }, (failure) => throw failure);
    }, retry: _noRetry);

/// Loads active on-call rotations paired with their current shift responders,
/// using org-wide current status when a numeric org ID is known and falling
/// back to rotation detail reads otherwise, preserving cache metadata.
final onCallRotationsProvider =
    FutureProvider<CachedSnapshot<List<OnCallRotationStatus>>>((ref) async {
      if (ref.watch(elderUserProfileProvider) == null &&
          ref.watch(elderBootstrapInfoProvider.select((a) => a.isLoading))) {
        await ref
            .watch(elderBootstrapInfoProvider.future)
            .then<void>((_) {}, onError: (Object _, StackTrace _) {});
      }

      final orgId = ref.watch(onCallOrganizationIdProvider);
      final repo = ref.watch(elderOnCallRepositoryProvider);

      final rotationsResult = await repo.fetchRotations(
        orgId: orgId,
        isActive: true,
      );
      final rotationsSnap = rotationsResult.fold(
        (value) => value,
        (failure) => throw failure,
      );

      final activeRotations = rotationsSnap.data.items
          .where((r) => r.isActive)
          .toList(growable: false);

      DateTime? oldestCachedAt = rotationsSnap.fromCache
          ? rotationsSnap.fetchedAt
          : null;
      var oldestAnyAt = rotationsSnap.fetchedAt;

      void trackSnapshot(CachedSnapshot<Object?> snap) {
        if (snap.fetchedAt.isBefore(oldestAnyAt)) {
          oldestAnyAt = snap.fetchedAt;
        }
        if (snap.fromCache) {
          final currentOldest = oldestCachedAt;
          if (currentOldest == null || snap.fetchedAt.isBefore(currentOldest)) {
            oldestCachedAt = snap.fetchedAt;
          }
        }
      }

      final currentByRotationId = <int, CurrentOnCall?>{};
      final extraRotations = <OrgRotationCurrent>[];

      if (orgId != null) {
        final currentResult = await repo.fetchCurrentForOrg(orgId);
        final currentSnap = currentResult.fold(
          (value) => value,
          (failure) => throw failure,
        );
        trackSnapshot(currentSnap);
        final knownIds = <int>{for (final r in activeRotations) r.id};
        for (final entry in currentSnap.data) {
          currentByRotationId[entry.rotationId] = entry.currentOncall;
          if (!knownIds.contains(entry.rotationId)) {
            extraRotations.add(entry);
          }
        }
      }

      final missingRotations = activeRotations
          .where((r) => !currentByRotationId.containsKey(r.id))
          .toList(growable: false);

      if (missingRotations.isNotEmpty) {
        final detailResults = await Future.wait(
          <Future<Result<CachedSnapshot<OnCallRotationDetail>>>>[
            for (final rotation in missingRotations)
              repo.fetchRotationDetail(rotation.id),
          ],
        );
        for (final result in detailResults) {
          final detailSnap = result.fold(
            (value) => value,
            (failure) => throw failure,
          );
          trackSnapshot(detailSnap);
          currentByRotationId[detailSnap.data.rotation.id] =
              detailSnap.data.currentOncall;
        }
      }

      final statuses = <OnCallRotationStatus>[
        for (final rotation in activeRotations)
          OnCallRotationStatus(
            id: rotation.id,
            name: rotation.name,
            description: rotation.description,
            scopeType: rotation.scopeType,
            scheduleType: rotation.scheduleType,
            handoffTimezone: rotation.handoffTimezone,
            isActive: rotation.isActive,
            currentOncall: currentByRotationId[rotation.id],
          ),
        for (final extra in extraRotations)
          OnCallRotationStatus(
            id: extra.rotationId,
            name: extra.rotationName,
            isActive: true,
            currentOncall: extra.currentOncall,
          ),
      ];

      return CachedSnapshot<List<OnCallRotationStatus>>(
        data: List<OnCallRotationStatus>.unmodifiable(statuses),
        fetchedAt: oldestCachedAt ?? oldestAnyAt,
        fromCache: oldestCachedAt != null,
      );
    }, retry: _noRetry);

/// Loads paused Stream playbook executions awaiting operator approval.
final streamApprovalsProvider = FutureProvider<List<StreamApprovalItem>>((
  ref,
) async {
  final repo = ref.watch(elderApprovalsRepositoryProvider);
  final result = await repo.fetchStreamApprovals();
  return result.fold((items) => items, (failure) => throw failure);
}, retry: _noRetry);

/// Loads pending and approved (ready-to-execute) Flow stage promotions.
final flowPromotionsProvider = FutureProvider<List<FlowPromotionItem>>((
  ref,
) async {
  final repo = ref.watch(elderApprovalsRepositoryProvider);
  final result = await repo.fetchFlowPromotions(status: null);
  return result.fold(
    (page) => List<FlowPromotionItem>.unmodifiable(
      page.items.where((p) => p.status == 'pending' || p.status == 'approved'),
    ),
    (failure) => throw failure,
  );
}, retry: _noRetry);

/// Loads pending Group access requests when [accessReviewsEffectiveProvider]
/// is `true`, returning an empty list without network I/O otherwise.
final groupAccessRequestsProvider =
    FutureProvider<List<GroupAccessRequestItem>>((ref) async {
      final isEffective = ref.watch(accessReviewsEffectiveProvider);
      if (!isEffective) {
        return const <GroupAccessRequestItem>[];
      }
      final repo = ref.watch(elderApprovalsRepositoryProvider);
      final result = await repo.fetchPendingAccessRequests();
      return result.fold((page) => page.items, (failure) => throw failure);
    }, retry: _noRetry);

/// Loads webhook alert destination configurations when
/// [webhooksAlertingEffectiveProvider] is `true`.
final alertConfigurationsProvider = FutureProvider<List<AlertConfiguration>>((
  ref,
) async {
  final isEffective = ref.watch(webhooksAlertingEffectiveProvider);
  if (!isEffective) {
    return const <AlertConfiguration>[];
  }
  final orgId = ref.watch(onCallOrganizationIdProvider);
  final repo = ref.watch(elderOnCallRepositoryProvider);
  final result = await repo.fetchAlertConfigurations(organizationId: orgId);
  return result.fold((items) => items, (failure) => throw failure);
}, retry: _noRetry);

/// Loads webhook notification routing rules when
/// [webhooksAlertingEffectiveProvider] is `true`.
final notificationRulesProvider = FutureProvider<List<NotificationRule>>((
  ref,
) async {
  final isEffective = ref.watch(webhooksAlertingEffectiveProvider);
  if (!isEffective) {
    return const <NotificationRule>[];
  }
  final orgId = ref.watch(onCallOrganizationIdProvider);
  final repo = ref.watch(elderOnCallRepositoryProvider);
  final result = await repo.fetchNotificationRules(organizationId: orgId);
  return result.fold((items) => items, (failure) => throw failure);
}, retry: _noRetry);

/// Exposes combined cache freshness status across dashboard cached snapshots
/// so [StaleDataChip] displays whenever any section falls back to offline cache.
final onCallDashboardCacheStatusProvider = Provider<OnCallCacheStatus>((ref) {
  final incidents = ref.watch(activeIncidentsProvider).asData?.value;
  final rotations = ref.watch(onCallRotationsProvider).asData?.value;
  return aggregateOnCallCacheStatus(<CachedSnapshot<Object?>?>[
    incidents,
    rotations,
  ]);
});

/// Loads rotation metadata, ordered participants, and current shift responder
/// for [rotationId] with offline SQLite fallback.
final rotationDetailProvider =
    FutureProvider.family<CachedSnapshot<OnCallRotationDetail>, int>((
      ref,
      rotationId,
    ) async {
      final repo = ref.watch(elderOnCallRepositoryProvider);
      final result = await repo.fetchRotationDetail(rotationId);
      return result.fold((snapshot) => snapshot, (failure) => throw failure);
    }, retry: _noRetry);

/// Loads active and upcoming shift overrides for [rotationId].
final rotationOverridesProvider =
    FutureProvider.family<List<OnCallOverride>, int>((ref, rotationId) async {
      final repo = ref.watch(elderOnCallRepositoryProvider);
      final result = await repo.fetchOverrides(rotationId);
      return result.fold((page) => page.items, (failure) => throw failure);
    }, retry: _noRetry);

/// Loads escalation policy tiers for [rotationId], sorted by `level` ascending.
final rotationEscalationsProvider =
    FutureProvider.family<List<OnCallEscalation>, int>((ref, rotationId) async {
      final repo = ref.watch(elderOnCallRepositoryProvider);
      final result = await repo.fetchEscalations(rotationId);
      return result.fold((page) {
        final sorted = List<OnCallEscalation>.of(page.items)
          ..sort((a, b) => a.level.compareTo(b.level));
        return List<OnCallEscalation>.unmodifiable(sorted);
      }, (failure) => throw failure);
    }, retry: _noRetry);

/// Loads shift history records with alert and incident counts for [rotationId].
final rotationHistoryProvider = FutureProvider.family<List<OnCallShift>, int>((
  ref,
  rotationId,
) async {
  final repo = ref.watch(elderOnCallRepositoryProvider);
  final result = await repo.fetchHistory(rotationId);
  return result.fold((page) => page.items, (failure) => throw failure);
}, retry: _noRetry);

/// Action coordinator for On-Call refreshes, approval mutations, and shift
/// override creation, keeping affected Riverpod providers synchronized.
class OnCallActions {
  /// Creates an [OnCallActions] bound to Riverpod [Ref].
  const OnCallActions(this._ref);

  final Ref _ref;

  /// Refreshes all On-Call dashboard data providers concurrently.
  Future<void> refreshDashboard() async {
    await Future.wait(<Future<void>>[
      _ref
          .refresh(activeIncidentsProvider.future)
          .then<void>((_) {}, onError: (Object _, StackTrace _) {}),
      _ref
          .refresh(onCallRotationsProvider.future)
          .then<void>((_) {}, onError: (Object _, StackTrace _) {}),
      _ref
          .refresh(streamApprovalsProvider.future)
          .then<void>((_) {}, onError: (Object _, StackTrace _) {}),
      _ref
          .refresh(flowPromotionsProvider.future)
          .then<void>((_) {}, onError: (Object _, StackTrace _) {}),
      _ref
          .refresh(groupAccessRequestsProvider.future)
          .then<void>((_) {}, onError: (Object _, StackTrace _) {}),
      _ref
          .refresh(alertConfigurationsProvider.future)
          .then<void>((_) {}, onError: (Object _, StackTrace _) {}),
      _ref
          .refresh(notificationRulesProvider.future)
          .then<void>((_) {}, onError: (Object _, StackTrace _) {}),
    ]);
  }

  /// Refreshes rotation detail, overrides, escalations, and history for
  /// [rotationId].
  Future<void> refreshRotation(int rotationId) async {
    await Future.wait(<Future<void>>[
      _ref
          .refresh(rotationDetailProvider(rotationId).future)
          .then<void>((_) {}, onError: (Object _, StackTrace _) {}),
      _ref
          .refresh(rotationOverridesProvider(rotationId).future)
          .then<void>((_) {}, onError: (Object _, StackTrace _) {}),
      _ref
          .refresh(rotationEscalationsProvider(rotationId).future)
          .then<void>((_) {}, onError: (Object _, StackTrace _) {}),
      _ref
          .refresh(rotationHistoryProvider(rotationId).future)
          .then<void>((_) {}, onError: (Object _, StackTrace _) {}),
    ]);
  }

  /// Approves a paused stream execution and invalidates [streamApprovalsProvider]
  /// on success.
  Future<Result<Map<String, Object?>>> approveStreamExecution(
    String executionId, {
    String comment = '',
  }) async {
    final result = await _ref
        .read(elderApprovalsRepositoryProvider)
        .approveStreamExecution(executionId, comment: comment);
    if (result.isOk) {
      _ref.invalidate(streamApprovalsProvider);
    }
    return result;
  }

  /// Rejects a paused stream execution with required non-empty [comment] and
  /// invalidates [streamApprovalsProvider] on success.
  Future<Result<Map<String, Object?>>> rejectStreamExecution(
    String executionId, {
    required String comment,
  }) async {
    final result = await _ref
        .read(elderApprovalsRepositoryProvider)
        .rejectStreamExecution(executionId, comment: comment);
    if (result.isOk) {
      _ref.invalidate(streamApprovalsProvider);
    }
    return result;
  }

  /// Approves a CI/CD flow stage promotion by numeric [id] and invalidates
  /// [flowPromotionsProvider] on success.
  Future<Result<FlowPromotionItem>> approveFlowPromotion(
    int id, {
    String comments = '',
  }) async {
    final result = await _ref
        .read(elderApprovalsRepositoryProvider)
        .approveFlowPromotion(id, comments: comments);
    if (result.isOk) {
      _ref.invalidate(flowPromotionsProvider);
    }
    return result;
  }

  /// Rejects a CI/CD flow stage promotion by numeric [id] and invalidates
  /// [flowPromotionsProvider] on success.
  Future<Result<FlowPromotionItem>> rejectFlowPromotion(
    int id, {
    String comments = '',
  }) async {
    final result = await _ref
        .read(elderApprovalsRepositoryProvider)
        .rejectFlowPromotion(id, comments: comments);
    if (result.isOk) {
      _ref.invalidate(flowPromotionsProvider);
    }
    return result;
  }

  /// Queues execution of an approved flow promotion by numeric [id] and
  /// invalidates [flowPromotionsProvider] on success.
  Future<Result<Map<String, Object?>>> executeFlowPromotion(int id) async {
    final result = await _ref
        .read(elderApprovalsRepositoryProvider)
        .executeFlowPromotion(id);
    if (result.isOk) {
      _ref.invalidate(flowPromotionsProvider);
    }
    return result;
  }

  /// Approves a pending group access request and invalidates
  /// [groupAccessRequestsProvider] on success.
  Future<Result<GroupAccessRequestItem>> approveAccessRequest(
    int id, {
    String? comment,
  }) async {
    final result = await _ref
        .read(elderApprovalsRepositoryProvider)
        .approveAccessRequest(id, comment: comment);
    if (result.isOk) {
      _ref.invalidate(groupAccessRequestsProvider);
    }
    return result;
  }

  /// Denies a pending group access request and invalidates
  /// [groupAccessRequestsProvider] on success.
  Future<Result<GroupAccessRequestItem>> denyAccessRequest(
    int id, {
    String? comment,
  }) async {
    final result = await _ref
        .read(elderApprovalsRepositoryProvider)
        .denyAccessRequest(id, comment: comment);
    if (result.isOk) {
      _ref.invalidate(groupAccessRequestsProvider);
    }
    return result;
  }

  /// Creates an on-call shift override on [rotationId] and refreshes rotation
  /// detail, overrides, and dashboard status on success.
  Future<Result<OnCallOverride>> createOverride(
    int rotationId, {
    required int originalIdentityId,
    required int overrideIdentityId,
    required DateTime startDatetime,
    required DateTime endDatetime,
    String? reason,
  }) async {
    final result = await _ref
        .read(elderOnCallRepositoryProvider)
        .createOverride(
          rotationId,
          originalIdentityId: originalIdentityId,
          overrideIdentityId: overrideIdentityId,
          startDatetime: startDatetime,
          endDatetime: endDatetime,
          reason: reason,
        );
    if (result.isOk) {
      _ref.invalidate(rotationDetailProvider(rotationId));
      _ref.invalidate(rotationOverridesProvider(rotationId));
      _ref.invalidate(onCallRotationsProvider);
    }
    return result;
  }
}

/// Exposes [OnCallActions] for On-Call dashboard and rotation detail screens.
final onCallActionsProvider = Provider<OnCallActions>(OnCallActions.new);
