import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:penguin_core/contracts.dart';
import 'package:penguin_core/state.dart';
import 'package:penguin_core/offline.dart';
import 'package:penguin_core/ui.dart';

import '../../core/models/models.dart';
import '../auth/elder_modules_repository.dart';
import 'helpdesk_detail_screen.dart';
import 'issue_detail_screen.dart';
import 'tickets_providers.dart';
import 'tickets_widgets.dart';

/// Main Elder tickets screen displaying Incidents, Issues, and (when enabled by
/// module permissions) Helpdesk tickets with responsive tablet master-detail.
class TicketsListScreen extends ConsumerStatefulWidget {
  /// Creates a [TicketsListScreen].
  const TicketsListScreen({super.key});

  @override
  ConsumerState<TicketsListScreen> createState() => _TicketsListScreenState();
}

class _TicketsListScreenState extends ConsumerState<TicketsListScreen> {
  final TextEditingController _searchController = TextEditingController();
  Timer? _searchDebounce;

  @override
  void initState() {
    super.initState();
    _searchController.text = ref.read(ticketsFilterProvider).searchQuery;
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  void _onSearchChanged(String value) {
    setState(() {});
    _searchDebounce?.cancel();
    _searchDebounce = Timer(const Duration(milliseconds: 300), () {
      if (!mounted) {
        return;
      }
      ref.read(ticketsFilterProvider.notifier).setSearchQuery(value);
    });
  }

  void _submitSearch(String value) {
    _searchDebounce?.cancel();
    ref.read(ticketsFilterProvider.notifier).setSearchQuery(value);
  }

  void _clearSearch() {
    _searchDebounce?.cancel();
    _searchController.clear();
    setState(() {});
    ref.read(ticketsFilterProvider.notifier).setSearchQuery('');
  }

  Future<void> _openCreateDialog(
    BuildContext context,
    TicketSegment activeSegment,
    ElderUserProfile? profile,
  ) async {
    if (activeSegment == TicketSegment.helpdesk) {
      final requesterId = parseProfileIntId(profile?.id);
      if (requesterId == null) {
        showTicketFailureSnackBar(
          context,
          const ValidationFailure(
            'requester_id',
            'Numeric user profile ID is required to create a helpdesk ticket',
          ),
        );
        return;
      }
      final created = await showDialog<HelpdeskTicket>(
        context: context,
        builder: (_) => _CreateHelpdeskTicketDialog(requesterId: requesterId),
      );
      if (created != null && mounted) {
        if (FormFactor.of(this.context) != FormFactor.phone) {
          ref
              .read(selectedHelpdeskTicketIdProvider.notifier)
              .select(created.id);
        }
        showTicketInfoSnackBar(
          this.context,
          'Created helpdesk ticket #${created.id}',
        );
      }
      return;
    }

    final initialIsIncident = activeSegment == TicketSegment.incidents;
    final orgId = parseProfileIntId(profile?.organizationId);
    final created = await showDialog<ElderIssue>(
      context: context,
      builder: (_) => _CreateIssueDialog(
        initialIsIncident: initialIsIncident,
        initialOrganizationId: orgId,
      ),
    );
    if (created != null && mounted) {
      ref
          .read(ticketsFilterProvider.notifier)
          .setSegment(
            created.isIncident ? TicketSegment.incidents : TicketSegment.issues,
          );
      if (FormFactor.of(this.context) != FormFactor.phone) {
        ref.read(selectedIssueIdProvider.notifier).select(created.id);
      }
      showTicketInfoSnackBar(
        this.context,
        'Created ${created.isIncident ? 'incident' : 'issue'} #${created.id}',
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final filter = ref.watch(ticketsFilterProvider);
    final helpdeskEnabled = ref.watch(helpdeskModuleEnabledProvider);
    final profile = ref.watch(elderUserProfileProvider);
    final activeSegment =
        (!helpdeskEnabled && filter.segment == TicketSegment.helpdesk)
        ? TicketSegment.incidents
        : filter.segment;
    final isWide = FormFactor.of(context) != FormFactor.phone;
    final canCreateHelpdesk =
        activeSegment == TicketSegment.helpdesk &&
        parseProfileIntId(profile?.id) != null;
    final showFab =
        activeSegment != TicketSegment.helpdesk || canCreateHelpdesk;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Tickets'),
        actions: [
          IconButton(
            tooltip: 'Refresh tickets',
            icon: const Icon(Icons.refresh),
            onPressed: () {
              if (activeSegment == TicketSegment.helpdesk) {
                unawaited(ref.read(helpdeskListProvider.notifier).refresh());
              } else {
                unawaited(ref.read(issuesListProvider.notifier).refresh());
              }
            },
          ),
        ],
      ),
      floatingActionButton: showFab
          ? FloatingActionButton.extended(
              key: const ValueKey<String>('create-ticket-fab'),
              onPressed: () =>
                  unawaited(_openCreateDialog(context, activeSegment, profile)),
              icon: const Icon(Icons.add),
              label: Text(switch (activeSegment) {
                TicketSegment.incidents => 'New Incident',
                TicketSegment.issues => 'New Issue',
                TicketSegment.helpdesk => 'New Ticket',
              }),
            )
          : null,
      body: isWide
          ? Row(
              children: [
                Expanded(
                  flex: 4,
                  child: _buildListPane(
                    context,
                    filter: filter,
                    activeSegment: activeSegment,
                    helpdeskEnabled: helpdeskEnabled,
                    profile: profile,
                    isWide: true,
                  ),
                ),
                const VerticalDivider(width: 1),
                Expanded(
                  flex: 6,
                  child: _buildDetailPane(context, activeSegment),
                ),
              ],
            )
          : _buildListPane(
              context,
              filter: filter,
              activeSegment: activeSegment,
              helpdeskEnabled: helpdeskEnabled,
              profile: profile,
              isWide: false,
            ),
    );
  }

  Widget _buildDetailPane(BuildContext context, TicketSegment activeSegment) {
    if (activeSegment == TicketSegment.helpdesk) {
      final selectedId = ref.watch(selectedHelpdeskTicketIdProvider);
      if (selectedId == null) {
        return const EmptyView(message: 'Select a helpdesk ticket to inspect');
      }
      return HelpdeskDetailBody(
        key: ValueKey<String>('tablet-helpdesk-$selectedId'),
        ticketId: selectedId,
      );
    }

    final selectedIssueId = ref.watch(selectedIssueIdProvider);
    if (selectedIssueId == null) {
      return const EmptyView(message: 'Select a ticket to inspect');
    }
    return IssueDetailBody(
      key: ValueKey<String>('tablet-issue-$selectedIssueId'),
      issueId: selectedIssueId,
    );
  }

  Widget _buildListPane(
    BuildContext context, {
    required TicketsFilterState filter,
    required TicketSegment activeSegment,
    required bool helpdeskEnabled,
    required ElderUserProfile? profile,
    required bool isWide,
  }) {
    final clock = ref.watch(clockProvider);
    final statuses = activeSegment == TicketSegment.helpdesk
        ? helpdeskStatusValues
        : issueStatusValues;

    return CustomScrollView(
      slivers: [
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SegmentedButton<TicketSegment>(
                  key: const ValueKey<String>('tickets-segment-control'),
                  showSelectedIcon: false,
                  style: SegmentedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                  ),
                  segments: <ButtonSegment<TicketSegment>>[
                    const ButtonSegment<TicketSegment>(
                      value: TicketSegment.incidents,
                      label: Text(
                        'Incidents',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    const ButtonSegment<TicketSegment>(
                      value: TicketSegment.issues,
                      label: Text(
                        'Issues',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    if (helpdeskEnabled)
                      const ButtonSegment<TicketSegment>(
                        value: TicketSegment.helpdesk,
                        label: Text(
                          'Helpdesk',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                  ],
                  selected: <TicketSegment>{activeSegment},
                  onSelectionChanged: (selection) {
                    if (selection.isNotEmpty) {
                      ref
                          .read(ticketsFilterProvider.notifier)
                          .setSegment(selection.first);
                    }
                  },
                ),
                const SizedBox(height: 10),
                TextField(
                  key: const ValueKey<String>('tickets-search-input'),
                  controller: _searchController,
                  textInputAction: TextInputAction.search,
                  onChanged: _onSearchChanged,
                  onSubmitted: _submitSearch,
                  decoration: InputDecoration(
                    hintText: activeSegment == TicketSegment.helpdesk
                        ? 'Search helpdesk tickets...'
                        : 'Search issues & incidents...',
                    prefixIcon: const Icon(Icons.search),
                    suffixIcon: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (_searchController.text.isNotEmpty)
                          IconButton(
                            tooltip: 'Clear search',
                            icon: const Icon(Icons.clear),
                            onPressed: _clearSearch,
                          ),
                        IconButton(
                          key: const ValueKey<String>('tickets-search-submit'),
                          tooltip: 'Search',
                          icon: const Icon(Icons.arrow_forward),
                          onPressed: () =>
                              _submitSearch(_searchController.text),
                        ),
                      ],
                    ),
                    isDense: true,
                    border: const OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: [
                    FilterChip(
                      key: const ValueKey<String>('filter-assigned-to-me'),
                      label: const Text('Assigned to me'),
                      selected: filter.assignedToMe,
                      visualDensity: VisualDensity.compact,
                      onSelected: (selected) {
                        if (selected &&
                            parseProfileIntId(profile?.id) == null) {
                          showTicketFailureSnackBar(
                            context,
                            const ValidationFailure(
                              'user_id',
                              'Numeric user profile ID required to filter assigned tickets',
                            ),
                          );
                          return;
                        }
                        ref
                            .read(ticketsFilterProvider.notifier)
                            .setAssignedToMe(selected);
                      },
                    ),
                    for (final status in statuses)
                      FilterChip(
                        key: ValueKey<String>('filter-status-$status'),
                        label: Text(formatTicketEnumLabel(status)),
                        selected: filter.status == status,
                        visualDensity: VisualDensity.compact,
                        onSelected: (_) => ref
                            .read(ticketsFilterProvider.notifier)
                            .toggleStatus(status),
                      ),
                    for (final priority in ticketPriorityValues)
                      FilterChip(
                        key: ValueKey<String>('filter-priority-$priority'),
                        label: Text(formatTicketEnumLabel(priority)),
                        selected: filter.priority == priority,
                        visualDensity: VisualDensity.compact,
                        onSelected: (_) => ref
                            .read(ticketsFilterProvider.notifier)
                            .togglePriority(priority),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
        if (activeSegment == TicketSegment.helpdesk)
          ..._buildHelpdeskSlivers(context, clock: clock, isWide: isWide)
        else
          ..._buildIssuesSlivers(
            context,
            activeSegment: activeSegment,
            clock: clock,
            isWide: isWide,
          ),
      ],
    );
  }

  List<Widget> _buildIssuesSlivers(
    BuildContext context, {
    required TicketSegment activeSegment,
    required Clock clock,
    required bool isWide,
  }) {
    final visibleAsync = ref.watch(visibleIssuesProvider);
    final selectedId = ref.watch(selectedIssueIdProvider);

    return switch (visibleAsync) {
      AsyncData(:final value) => <Widget>[
        if (value.fromCache && value.fetchedAt != null)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
              child: Align(
                alignment: Alignment.centerLeft,
                child: StaleDataChip(fetchedAt: value.fetchedAt!, clock: clock),
              ),
            ),
          ),
        if (value.items.isEmpty)
          SliverFillRemaining(
            hasScrollBody: false,
            child: EmptyView(
              message: activeSegment == TicketSegment.incidents
                  ? 'No incidents match the active filters'
                  : 'No issues match the active filters',
            ),
          )
        else
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(12, 4, 12, 88),
            sliver: SliverList.separated(
              itemCount: value.items.length,
              separatorBuilder: (_, _) => const SizedBox(height: 8),
              itemBuilder: (context, index) {
                final issue = value.items[index];
                final isSelected = isWide && selectedId == issue.id;
                return _IssueListTile(
                  issue: issue,
                  selected: isSelected,
                  clock: clock,
                  onTap: () {
                    if (isWide) {
                      ref
                          .read(selectedIssueIdProvider.notifier)
                          .select(issue.id);
                    } else {
                      unawaited(context.push('/tickets/${issue.id}'));
                    }
                  },
                );
              },
            ),
          ),
      ],
      AsyncError(:final error, :final stackTrace) => <Widget>[
        SliverFillRemaining(
          hasScrollBody: false,
          child: ErrorView(
            failure: error is Failure
                ? error
                : UnknownFailure(error, stackTrace),
            onRetry: () =>
                unawaited(ref.read(issuesListProvider.notifier).refresh()),
          ),
        ),
      ],
      _ => const <Widget>[
        SliverFillRemaining(hasScrollBody: false, child: LoadingView()),
      ],
    };
  }

  List<Widget> _buildHelpdeskSlivers(
    BuildContext context, {
    required Clock clock,
    required bool isWide,
  }) {
    final helpdeskAsync = ref.watch(helpdeskListProvider);
    final selectedId = ref.watch(selectedHelpdeskTicketIdProvider);

    return switch (helpdeskAsync) {
      AsyncData(:final value) => <Widget>[
        if (value.fromCache && value.fetchedAt != null)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
              child: Align(
                alignment: Alignment.centerLeft,
                child: StaleDataChip(fetchedAt: value.fetchedAt!, clock: clock),
              ),
            ),
          ),
        if (value.items.isEmpty)
          const SliverFillRemaining(
            hasScrollBody: false,
            child: EmptyView(
              message: 'No helpdesk tickets match the active filters',
            ),
          )
        else
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(12, 4, 12, 88),
            sliver: SliverList.separated(
              itemCount: value.items.length,
              separatorBuilder: (_, _) => const SizedBox(height: 8),
              itemBuilder: (context, index) {
                final ticket = value.items[index];
                final isSelected = isWide && selectedId == ticket.id;
                return _HelpdeskListTile(
                  ticket: ticket,
                  selected: isSelected,
                  clock: clock,
                  onTap: () {
                    if (isWide) {
                      ref
                          .read(selectedHelpdeskTicketIdProvider.notifier)
                          .select(ticket.id);
                    } else {
                      unawaited(context.push('/tickets/helpdesk/${ticket.id}'));
                    }
                  },
                );
              },
            ),
          ),
      ],
      AsyncError(:final error, :final stackTrace) => <Widget>[
        SliverFillRemaining(
          hasScrollBody: false,
          child: ErrorView(
            failure: error is Failure
                ? error
                : UnknownFailure(error, stackTrace),
            onRetry: () =>
                unawaited(ref.read(helpdeskListProvider.notifier).refresh()),
          ),
        ),
      ],
      _ => const <Widget>[
        SliverFillRemaining(hasScrollBody: false, child: LoadingView()),
      ],
    };
  }
}

class _IssueListTile extends StatelessWidget {
  const _IssueListTile({
    required this.issue,
    required this.selected,
    required this.clock,
    required this.onTap,
  });

  final ElderIssue issue;
  final bool selected;
  final Clock clock;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Card(
      color: selected ? colors.primaryContainer.withValues(alpha: 0.25) : null,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: selected
            ? BorderSide(color: colors.primary, width: 1.5)
            : BorderSide.none,
      ),
      child: InkWell(
        key: ValueKey<String>('issue-card-${issue.id}'),
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    issue.isIncident
                        ? Icons.local_fire_department
                        : Icons.bug_report_outlined,
                    size: 18,
                    color: issue.isIncident ? colors.error : colors.primary,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      issue.title,
                      style: theme.textTheme.titleSmall,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  TicketStatusBadge(status: issue.status),
                  TicketPriorityBadge(priority: issue.priority),
                  if (issue.villageId != null && issue.villageId!.isNotEmpty)
                    Text(
                      issue.villageId!,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  if (issue.slaBreachAt != null)
                    TicketSlaChip(
                      slaBreachAt: issue.slaBreachAt!,
                      status: issue.status,
                      clock: clock,
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _HelpdeskListTile extends StatelessWidget {
  const _HelpdeskListTile({
    required this.ticket,
    required this.selected,
    required this.clock,
    required this.onTap,
  });

  final HelpdeskTicket ticket;
  final bool selected;
  final Clock clock;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Card(
      color: selected ? colors.primaryContainer.withValues(alpha: 0.25) : null,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: selected
            ? BorderSide(color: colors.primary, width: 1.5)
            : BorderSide.none,
      ),
      child: InkWell(
        key: ValueKey<String>('helpdesk-card-${ticket.id}'),
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    Icons.support_agent_outlined,
                    size: 18,
                    color: colors.primary,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      ticket.subject,
                      style: theme.textTheme.titleSmall,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  TicketStatusBadge(status: ticket.status),
                  TicketPriorityBadge(priority: ticket.priority),
                  Text(
                    formatTicketEnumLabel(ticket.channel),
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                  if (ticket.villageId != null && ticket.villageId!.isNotEmpty)
                    Text(
                      ticket.villageId!,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  if (ticket.slaBreachAt != null)
                    TicketSlaChip(
                      slaBreachAt: ticket.slaBreachAt!,
                      status: ticket.status,
                      clock: clock,
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CreateIssueDialog extends ConsumerStatefulWidget {
  const _CreateIssueDialog({
    required this.initialIsIncident,
    required this.initialOrganizationId,
  });

  final bool initialIsIncident;
  final int? initialOrganizationId;

  @override
  ConsumerState<_CreateIssueDialog> createState() => _CreateIssueDialogState();
}

class _CreateIssueDialogState extends ConsumerState<_CreateIssueDialog> {
  final TextEditingController _titleController = TextEditingController();
  final TextEditingController _descriptionController = TextEditingController();
  late final TextEditingController _orgController;
  late bool _isIncident;
  late String _priority;
  late String _issueType;
  String? _errorText;
  bool _submitting = false;

  @override
  void initState() {
    super.initState();
    _isIncident = widget.initialIsIncident;
    _priority = widget.initialIsIncident ? 'high' : 'medium';
    _issueType = widget.initialIsIncident ? 'incident' : 'bug';
    _orgController = TextEditingController(
      text: widget.initialOrganizationId?.toString() ?? '',
    );
  }

  @override
  void dispose() {
    _titleController.dispose();
    _descriptionController.dispose();
    _orgController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final title = _titleController.text.trim();
    if (title.isEmpty) {
      setState(() => _errorText = 'Title is required');
      return;
    }
    final orgId =
        widget.initialOrganizationId ?? parseProfileIntId(_orgController.text);
    if (orgId == null) {
      setState(() => _errorText = 'Enter a positive numeric organization ID');
      return;
    }

    setState(() {
      _errorText = null;
      _submitting = true;
    });

    final description = _descriptionController.text.trim();
    final result = await ref
        .read(ticketsMutationProvider.notifier)
        .createIssue(
          title: title,
          organizationId: orgId,
          description: description.isEmpty ? null : description,
          priority: _priority,
          issueType: _issueType,
          isIncident: _isIncident,
        );
    if (!mounted) {
      return;
    }
    result.fold(
      (created) => Navigator.of(context).pop(created),
      (failure) => setState(() {
        _submitting = false;
        _errorText = failure is ValidationFailure
            ? failure.message
            : ErrorView.messageForFailure(failure);
      }),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(_isIncident ? 'New Incident' : 'New Issue'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              key: const ValueKey<String>('create-issue-title'),
              controller: _titleController,
              decoration: const InputDecoration(
                labelText: 'Title',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              key: const ValueKey<String>('create-issue-description'),
              controller: _descriptionController,
              minLines: 2,
              maxLines: 4,
              decoration: const InputDecoration(
                labelText: 'Description (optional)',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 10),
            if (widget.initialOrganizationId != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Text(
                  'Organization ID: ${widget.initialOrganizationId}',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              )
            else
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: TextField(
                  key: const ValueKey<String>('create-issue-org-id'),
                  controller: _orgController,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'Organization ID',
                    hintText: 'Numeric organization ID',
                    border: OutlineInputBorder(),
                  ),
                ),
              ),
            DropdownButtonFormField<String>(
              initialValue: _priority,
              decoration: const InputDecoration(
                labelText: 'Priority',
                border: OutlineInputBorder(),
              ),
              items: [
                for (final priority in ticketPriorityValues)
                  DropdownMenuItem<String>(
                    value: priority,
                    child: Text(formatTicketEnumLabel(priority)),
                  ),
              ],
              onChanged: _submitting
                  ? null
                  : (value) {
                      if (value != null) {
                        setState(() => _priority = value);
                      }
                    },
            ),
            const SizedBox(height: 10),
            DropdownButtonFormField<String>(
              initialValue: _issueType,
              decoration: const InputDecoration(
                labelText: 'Issue Type',
                border: OutlineInputBorder(),
              ),
              items: const <DropdownMenuItem<String>>[
                DropdownMenuItem(value: 'incident', child: Text('Incident')),
                DropdownMenuItem(value: 'bug', child: Text('Bug')),
                DropdownMenuItem(value: 'security', child: Text('Security')),
                DropdownMenuItem(
                  value: 'operations',
                  child: Text('Operations'),
                ),
                DropdownMenuItem(value: 'task', child: Text('Task')),
                DropdownMenuItem(value: 'support', child: Text('Support')),
              ],
              onChanged: _submitting
                  ? null
                  : (value) {
                      if (value != null) {
                        setState(() => _issueType = value);
                      }
                    },
            ),
            const SizedBox(height: 6),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Mark as Incident'),
              value: _isIncident,
              onChanged: _submitting
                  ? null
                  : (value) => setState(() => _isIncident = value),
            ),
            if (_errorText != null) ...[
              const SizedBox(height: 8),
              Text(
                _errorText!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _submitting ? null : () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          key: const ValueKey<String>('create-issue-submit'),
          onPressed: _submitting ? null : () => unawaited(_submit()),
          child: const Text('Create'),
        ),
      ],
    );
  }
}

class _CreateHelpdeskTicketDialog extends ConsumerStatefulWidget {
  const _CreateHelpdeskTicketDialog({required this.requesterId});

  final int requesterId;

  @override
  ConsumerState<_CreateHelpdeskTicketDialog> createState() =>
      _CreateHelpdeskTicketDialogState();
}

class _CreateHelpdeskTicketDialogState
    extends ConsumerState<_CreateHelpdeskTicketDialog> {
  final TextEditingController _subjectController = TextEditingController();
  final TextEditingController _categoryController = TextEditingController();
  String _priority = 'medium';
  String _channel = 'web';
  String? _errorText;
  bool _submitting = false;

  @override
  void dispose() {
    _subjectController.dispose();
    _categoryController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final subject = _subjectController.text.trim();
    if (subject.isEmpty) {
      setState(() => _errorText = 'Subject is required');
      return;
    }

    setState(() {
      _errorText = null;
      _submitting = true;
    });

    final category = _categoryController.text.trim();
    final result = await ref
        .read(ticketsMutationProvider.notifier)
        .createHelpdeskTicket(
          subject: subject,
          requesterId: widget.requesterId,
          priority: _priority,
          channel: _channel,
          category: category.isEmpty ? null : category,
        );
    if (!mounted) {
      return;
    }
    result.fold(
      (created) => Navigator.of(context).pop(created),
      (failure) => setState(() {
        _submitting = false;
        _errorText = failure is ValidationFailure
            ? failure.message
            : ErrorView.messageForFailure(failure);
      }),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('New Helpdesk Ticket'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              key: const ValueKey<String>('create-helpdesk-subject'),
              controller: _subjectController,
              decoration: const InputDecoration(
                labelText: 'Subject',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 10),
            DropdownButtonFormField<String>(
              initialValue: _priority,
              decoration: const InputDecoration(
                labelText: 'Priority',
                border: OutlineInputBorder(),
              ),
              items: [
                for (final priority in ticketPriorityValues)
                  DropdownMenuItem<String>(
                    value: priority,
                    child: Text(formatTicketEnumLabel(priority)),
                  ),
              ],
              onChanged: _submitting
                  ? null
                  : (value) {
                      if (value != null) {
                        setState(() => _priority = value);
                      }
                    },
            ),
            const SizedBox(height: 10),
            DropdownButtonFormField<String>(
              initialValue: _channel,
              decoration: const InputDecoration(
                labelText: 'Channel',
                border: OutlineInputBorder(),
              ),
              items: const <DropdownMenuItem<String>>[
                DropdownMenuItem(value: 'web', child: Text('Web')),
                DropdownMenuItem(value: 'email', child: Text('Email')),
                DropdownMenuItem(value: 'api', child: Text('API')),
                DropdownMenuItem(value: 'slack', child: Text('Slack')),
              ],
              onChanged: _submitting
                  ? null
                  : (value) {
                      if (value != null) {
                        setState(() => _channel = value);
                      }
                    },
            ),
            const SizedBox(height: 10),
            TextField(
              key: const ValueKey<String>('create-helpdesk-category'),
              controller: _categoryController,
              decoration: const InputDecoration(
                labelText: 'Category (optional)',
                border: OutlineInputBorder(),
              ),
            ),
            if (_errorText != null) ...[
              const SizedBox(height: 8),
              Text(
                _errorText!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _submitting ? null : () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          key: const ValueKey<String>('create-helpdesk-submit'),
          onPressed: _submitting ? null : () => unawaited(_submit()),
          child: const Text('Create'),
        ),
      ],
    );
  }
}
