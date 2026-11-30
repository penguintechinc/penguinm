import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../l10n/app_localizations.dart';
import '../l10n/waddles_error_text.dart';
import '../models/streaming_destination.dart';
import '../providers/waddles_provider.dart';
import '../services/destination_filter.dart';
import '../services/waddles_client.dart';
import 'waddles_login_dialog.dart';

/// Invoked when the user picks a supported [WaddlesDestination] or finishes
/// creating/rotating its stream key.
typedef WaddlesDestinationSelected =
    FutureOr<void> Function(
      WaddlesDestination destination, {
      String? mintedStreamKey,
    });

/// Opens [WaddlesDestinationsSection] inside a scrollable modal bottom sheet
/// so [HomeScreen] users can optionally sign in and pick a community streaming
/// endpoint without navigating away.
Future<void> showWaddlesDestinationsSheet(
  BuildContext context, {
  String? currentTargetUrl,
  required WaddlesDestinationSelected onDestinationSelected,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (BuildContext sheetContext) {
      final AppLocalizations l10n = AppLocalizations.of(sheetContext);
      return FractionallySizedBox(
        heightFactor: 0.85,
        child: SafeArea(
          child: Column(
            children: <Widget>[
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 8, 0),
                child: Row(
                  children: <Widget>[
                    Expanded(
                      child: Text(
                        l10n.waddlesSectionTitle,
                        style: Theme.of(sheetContext).textTheme.titleLarge,
                      ),
                    ),
                    IconButton(
                      key: const Key('waddlesSheetCloseButton'),
                      tooltip: l10n.waddlesSheetCloseTooltip,
                      icon: const Icon(Icons.close),
                      onPressed: () => Navigator.of(sheetContext).pop(),
                    ),
                  ],
                ),
              ),
              const Divider(height: 1),
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 40),
                  child: WaddlesDestinationsSection(
                    currentTargetUrl: currentTargetUrl,
                    onDestinationSelected:
                        (
                          WaddlesDestination destination, {
                          String? mintedStreamKey,
                        }) async {
                          await onDestinationSelected(
                            destination,
                            mintedStreamKey: mintedStreamKey,
                          );
                          if (sheetContext.mounted) {
                            Navigator.of(sheetContext).pop();
                          }
                        },
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    },
  );
}

/// Optional Waddles destination picker rendered inside Settings and Home's
/// destinations sheet behind `FlagKeys.waddlesLogin`.
///
/// Signed-out users see a compact optional "Login to Waddles" card that never
/// blocks manual target entry. Signed-in users see protocol filter chips
/// (defaulting to supported publish protocols), endpoint cards, one-tap
/// selection for supported protocols, and user-confirmed stream key actions.
class WaddlesDestinationsSection extends ConsumerStatefulWidget {
  const WaddlesDestinationsSection({
    super.key,
    this.currentTargetUrl,
    required this.onDestinationSelected,
  });

  /// Currently configured RTMP URL, highlighted with a "Selected" badge when
  /// it matches a destination's URL.
  final String? currentTargetUrl;

  /// Callback invoked when the user chooses a supported destination or mints
  /// / rotates a stream key.
  final WaddlesDestinationSelected onDestinationSelected;

  @override
  ConsumerState<WaddlesDestinationsSection> createState() =>
      _WaddlesDestinationsSectionState();
}

class _WaddlesDestinationsSectionState
    extends ConsumerState<WaddlesDestinationsSection> {
  String? _busyKeyDestinationId;

  /// Localized label for a [DestinationProtocolFilter] chip.
  String _filterLabel(AppLocalizations l10n, DestinationProtocolFilter filter) {
    return switch (filter) {
      DestinationProtocolFilter.supportedPublish =>
        l10n.waddlesFilterSupportedLabel,
      DestinationProtocolFilter.rtmp => l10n.waddlesFilterRtmpLabel,
      DestinationProtocolFilter.rtmps => l10n.waddlesFilterRtmpsLabel,
      DestinationProtocolFilter.whip => l10n.waddlesFilterWhipLabel,
      DestinationProtocolFilter.whep => l10n.waddlesFilterWhepLabel,
      DestinationProtocolFilter.srt => l10n.waddlesFilterSrtLabel,
      DestinationProtocolFilter.all => l10n.waddlesFilterAllLabel,
    };
  }

  /// Localized disabled status label for a protocol Gazer cannot publish to
  /// directly yet.
  String _unsupportedReason(AppLocalizations l10n, StreamingProtocol protocol) {
    return switch (protocol) {
      StreamingProtocol.whep => l10n.waddlesDestinationPlaybackOnlyLabel,
      StreamingProtocol.rtmps => l10n.waddlesDestinationRtmpsPendingLabel,
      StreamingProtocol.whip ||
      StreamingProtocol.srt ||
      StreamingProtocol.rtmp => l10n.waddlesDestinationNotSupportedLabel,
    };
  }

  /// Localized stream-key status subtitle for broadcast ingest destinations.
  String _keyStatusLabel(AppLocalizations l10n, WaddlesDestination dest) {
    if (!dest.streamKeySet) return l10n.waddlesDestinationKeyNotSetLabel;
    final String? fp = dest.streamKeyFingerprint?.trim();
    if (fp != null && fp.isNotEmpty) {
      return l10n.waddlesDestinationKeySetLabel(fp);
    }
    return l10n.waddlesDestinationKeySetNoFingerprintLabel;
  }

  /// Prompts for destructive confirmation before rotating an existing stream
  /// key, then calls [WaddlesClient.createOrRotateStreamKey] and notifies
  /// [WaddlesDestinationsSection.onDestinationSelected] with the new key.
  Future<void> _handleKeyAction({
    required WaddlesSession session,
    required WaddlesDestination destination,
  }) async {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
    final bool rotate = destination.streamKeySet;

    if (rotate) {
      final bool? confirmed = await showDialog<bool>(
        context: context,
        builder: (BuildContext dialogContext) => AlertDialog(
          key: const Key('waddlesRotateKeyDialog'),
          title: Text(l10n.waddlesRotateKeyConfirmTitle),
          content: Text(
            l10n.waddlesRotateKeyConfirmMessage(destination.communityName),
          ),
          actions: <Widget>[
            TextButton(
              key: const Key('waddlesRotateKeyCancelButton'),
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: Text(l10n.waddlesLoginCancelLabel),
            ),
            FilledButton(
              key: const Key('waddlesRotateKeyConfirmButton'),
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: Text(l10n.waddlesRotateKeyConfirmAction),
            ),
          ],
        ),
      );
      if (confirmed != true || !mounted) return;
    }

    setState(() => _busyKeyDestinationId = destination.id);
    try {
      final WaddlesClient client = ref.read(waddlesClientProvider);
      final WaddlesKeyMintResult result = await client.createOrRotateStreamKey(
        session: session,
        destination: destination,
        rotate: rotate,
      );
      if (!mounted) return;
      ref.invalidate(waddlesDestinationsProvider);
      await widget.onDestinationSelected(
        result.destination,
        mintedStreamKey: result.streamKey,
      );
      if (!mounted) return;
      messenger
        ..clearSnackBars()
        ..showSnackBar(
          SnackBar(content: Text(l10n.waddlesKeyActionSuccessMessage)),
        );
    } on WaddlesApiException catch (e) {
      if (!mounted) return;
      messenger
        ..clearSnackBars()
        ..showSnackBar(
          SnackBar(
            content: Text(
              waddlesApiErrorText(
                l10n,
                e,
                fallback: l10n.waddlesKeyActionErrorMessage,
              ),
            ),
          ),
        );
    } catch (_) {
      if (!mounted) return;
      messenger
        ..clearSnackBars()
        ..showSnackBar(
          SnackBar(content: Text(l10n.waddlesKeyActionErrorMessage)),
        );
    } finally {
      if (mounted) {
        setState(() => _busyKeyDestinationId = null);
      }
    }
  }

  /// Clears an expired session and re-opens the login dialog so the user can
  /// re-authenticate cleanly.
  Future<void> _reauthenticate(WaddlesSession expired) async {
    await ref.read(waddlesAuthProvider.notifier).clearExpiredSession();
    if (!mounted) return;
    await showWaddlesLoginDialog(context, initialServerUrl: expired.serverUrl);
  }

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final AsyncValue<WaddlesSession?> authAsync = ref.watch(
      waddlesAuthProvider,
    );
    final WaddlesSession? session = authAsync.value;

    if (session == null) {
      return Card(
        key: const Key('waddlesSignedOutCard'),
        margin: const EdgeInsets.symmetric(vertical: 8),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                l10n.waddlesSectionTitle,
                style: Theme.of(context).textTheme.titleSmall,
              ),
              const SizedBox(height: 4),
              Text(
                l10n.waddlesSignedOutHint,
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                key: const Key('waddlesLoginButton'),
                icon: const Icon(Icons.login),
                label: Text(l10n.waddlesLoginButtonLabel),
                onPressed: () => showWaddlesLoginDialog(context),
              ),
            ],
          ),
        ),
      );
    }

    final DestinationProtocolFilter activeFilter = ref.watch(
      destinationProtocolFilterProvider,
    );
    final AsyncValue<List<WaddlesDestination>> destinationsAsync = ref.watch(
      waddlesDestinationsProvider,
    );
    final List<WaddlesDestination>? allDestinations = destinationsAsync.value;
    final Map<DestinationProtocolFilter, int>? counts = allDestinations == null
        ? null
        : DestinationFilter.countsByFilter(allDestinations);
    final String headerText = session.displayName.trim().isNotEmpty
        ? l10n.waddlesConnectedAsHeader(session.displayName, session.serverHost)
        : l10n.waddlesConnectedHeader(session.serverHost);

    return Card(
      key: const Key('waddlesSignedInCard'),
      margin: const EdgeInsets.symmetric(vertical: 8),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                Expanded(
                  child: Text(
                    headerText,
                    key: const Key('waddlesConnectedHeader'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                ),
                IconButton(
                  key: const Key('waddlesRefreshButton'),
                  tooltip: l10n.waddlesRefreshTooltip,
                  icon: const Icon(Icons.refresh),
                  onPressed: () => ref.invalidate(waddlesDestinationsProvider),
                ),
                TextButton(
                  key: const Key('waddlesSignOutButton'),
                  onPressed: () =>
                      ref.read(waddlesAuthProvider.notifier).logout(),
                  child: Text(l10n.waddlesSignOutLabel),
                ),
              ],
            ),
            const SizedBox(height: 4),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: <Widget>[
                  for (final DestinationProtocolFilter filter
                      in DestinationProtocolFilter.values)
                    Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: ChoiceChip(
                        key: Key('waddlesFilter_${filter.name}'),
                        label: Text(
                          counts == null
                              ? _filterLabel(l10n, filter)
                              : l10n.waddlesFilterChipWithCount(
                                  _filterLabel(l10n, filter),
                                  counts[filter] ?? 0,
                                ),
                        ),
                        selected: activeFilter == filter,
                        onSelected: (_) => ref
                            .read(destinationProtocolFilterProvider.notifier)
                            .select(filter),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            destinationsAsync.when(
              loading: () => Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: Row(
                  children: <Widget>[
                    const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                    const SizedBox(width: 8),
                    Expanded(child: Text(l10n.waddlesDestinationsLoadingLabel)),
                  ],
                ),
              ),
              error: (Object error, StackTrace _) {
                final bool expired =
                    error is WaddlesAuthException &&
                    error.kind == WaddlesAuthErrorKind.sessionExpired;
                final String errorMessage = expired
                    ? l10n.waddlesDestinationsSessionExpiredLabel
                    : error is WaddlesApiException
                    ? waddlesApiErrorText(
                        l10n,
                        error,
                        fallback: l10n.waddlesDestinationsLoadErrorLabel,
                      )
                    : l10n.waddlesDestinationsLoadErrorLabel;
                return Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        errorMessage,
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: Theme.of(context).colorScheme.error,
                        ),
                      ),
                      const SizedBox(height: 6),
                      if (expired)
                        OutlinedButton(
                          key: const Key('waddlesReauthButton'),
                          onPressed: () => _reauthenticate(session),
                          child: Text(l10n.waddlesLoginButtonLabel),
                        )
                      else
                        OutlinedButton(
                          key: const Key('waddlesDestinationsRetryButton'),
                          onPressed: () =>
                              ref.invalidate(waddlesDestinationsProvider),
                          child: Text(l10n.waddlesDestinationsRetryLabel),
                        ),
                    ],
                  ),
                );
              },
              data: (List<WaddlesDestination> all) {
                if (all.isEmpty) {
                  return Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Text(
                      l10n.waddlesDestinationsEmptyAllLabel,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  );
                }
                final List<WaddlesDestination> filtered =
                    DestinationFilter.filter(all, activeFilter);
                if (filtered.isEmpty) {
                  return Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Text(
                      l10n.waddlesDestinationsEmptyFilteredLabel,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  );
                }
                return Column(
                  children: <Widget>[
                    for (final WaddlesDestination dest in filtered)
                      _buildDestinationCard(context, l10n, session, dest),
                  ],
                );
              },
            ),
          ],
        ),
      ),
    );
  }

  /// Renders a single [WaddlesDestination] card with protocol badge, metadata,
  /// one-tap selection (when supported), and optional key management controls.
  Widget _buildDestinationCard(
    BuildContext context,
    AppLocalizations l10n,
    WaddlesSession session,
    WaddlesDestination dest,
  ) {
    final bool isSelected =
        widget.currentTargetUrl != null &&
        widget.currentTargetUrl!.trim() == dest.url.trim();
    final bool keyBusy = _busyKeyDestinationId == dest.id;
    final ThemeData theme = Theme.of(context);

    return Card(
      key: Key('waddlesDestination_${dest.id}'),
      color: theme.colorScheme.surfaceContainerHighest,
      margin: const EdgeInsets.only(top: 8),
      child: Padding(
        padding: const EdgeInsets.all(10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: dest.isSupportedForPublish
                        ? theme.colorScheme.primaryContainer
                        : theme.colorScheme.surfaceContainerLow,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    dest.protocol.displayLabel,
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: dest.isSupportedForPublish
                          ? theme.colorScheme.onPrimaryContainer
                          : theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    dest.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleSmall,
                  ),
                ),
                if (isSelected)
                  Chip(
                    key: Key('waddlesSelectedBadge_${dest.id}'),
                    label: Text(l10n.waddlesDestinationSelectedBadge),
                    visualDensity: VisualDensity.compact,
                  ),
              ],
            ),
            if (dest.communityName.isNotEmpty &&
                dest.communityName != dest.label)
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Text(
                  dest.communityName,
                  style: theme.textTheme.bodySmall,
                ),
              ),
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                dest.url,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ),
            if (dest.forwardingPlatforms.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  l10n.waddlesDestinationForwardingLabel(
                    dest.forwardingPlatforms.join(', '),
                  ),
                  style: theme.textTheme.bodySmall,
                ),
              ),
            if (dest.kind == WaddlesEndpointKind.broadcastIngest)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  _keyStatusLabel(l10n, dest),
                  style: theme.textTheme.bodySmall,
                ),
              ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: <Widget>[
                if (dest.isSupportedForPublish)
                  FilledButton.tonal(
                    key: Key('waddlesSelect_${dest.id}'),
                    onPressed: () => widget.onDestinationSelected(dest),
                    child: Text(l10n.waddlesDestinationUseButtonLabel),
                  )
                else
                  Chip(
                    key: Key('waddlesUnsupported_${dest.id}'),
                    label: Text(_unsupportedReason(l10n, dest.protocol)),
                    visualDensity: VisualDensity.compact,
                  ),
                if (dest.isSupportedForPublish &&
                    dest.canManageKey &&
                    dest.kind == WaddlesEndpointKind.broadcastIngest)
                  OutlinedButton(
                    key: Key('waddlesKeyAction_${dest.id}'),
                    onPressed: keyBusy
                        ? null
                        : () => _handleKeyAction(
                            session: session,
                            destination: dest,
                          ),
                    child: Text(
                      dest.streamKeySet
                          ? l10n.waddlesRotateKeyButtonLabel
                          : l10n.waddlesCreateKeyButtonLabel,
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
