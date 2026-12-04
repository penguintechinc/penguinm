import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../config/constants.dart';
import '../l10n/app_localizations.dart';
import '../l10n/waddles_error_text.dart';
import '../models/streaming_destination.dart';
import '../providers/waddles_provider.dart';
import '../services/waddles_client.dart';

/// Opens the optional [WaddlesLoginDialog] and returns the authenticated
/// [WaddlesSession], or `null` if the user cancelled.
Future<WaddlesSession?> showWaddlesLoginDialog(
  BuildContext context, {
  String? initialServerUrl,
}) {
  return showDialog<WaddlesSession>(
    context: context,
    builder: (BuildContext dialogContext) =>
        WaddlesLoginDialog(initialServerUrl: initialServerUrl),
  );
}

/// Optional login dialog for connecting Gazer to a Waddles `hub_api` server
/// so the user can pick community `svc-streaming` destinations instead of
/// typing URLs manually.
///
/// Passwords are obscured by default with a reveal toggle, server URLs are
/// validated to `https://` (or explicit dev loopback) before submission, and
/// error messages are mapped strictly from typed exception kinds so raw
/// server payloads or credentials never reach the UI.
class WaddlesLoginDialog extends ConsumerStatefulWidget {
  const WaddlesLoginDialog({super.key, this.initialServerUrl});

  /// Pre-filled server URL; defaults to [kWaddlesDefaultUrl].
  final String? initialServerUrl;

  @override
  ConsumerState<WaddlesLoginDialog> createState() => _WaddlesLoginDialogState();
}

class _WaddlesLoginDialogState extends ConsumerState<WaddlesLoginDialog> {
  late final TextEditingController _serverUrl;
  final TextEditingController _email = TextEditingController();
  final TextEditingController _password = TextEditingController();
  final TextEditingController _tenantSlug = TextEditingController();
  bool _passwordObscured = true;
  bool _submitting = false;
  String? _serverUrlError;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _serverUrl = TextEditingController(
      text: widget.initialServerUrl ?? kWaddlesDefaultUrl,
    );
  }

  @override
  void dispose() {
    _serverUrl.dispose();
    _email.dispose();
    _password.dispose();
    _tenantSlug.dispose();
    super.dispose();
  }

  /// Applies a server preset chip with a collapsed cursor at the end so
  /// Android IME editing immediately after tapping a preset stays clean, and
  /// clears any stale validation error.
  void _selectPreset(String url) {
    _serverUrl.value = TextEditingValue(
      text: url,
      selection: TextSelection.collapsed(offset: url.length),
    );
    setState(() {
      _serverUrlError = null;
      _errorMessage = null;
    });
  }

  /// Maps a typed [WaddlesAuthException] kind to its localized user message.
  String _authErrorMessage(AppLocalizations l10n, WaddlesAuthErrorKind kind) {
    return switch (kind) {
      WaddlesAuthErrorKind.invalidServerUrl =>
        l10n.waddlesLoginInvalidServerUrlError,
      WaddlesAuthErrorKind.invalidCredentials ||
      WaddlesAuthErrorKind.sessionExpired =>
        l10n.waddlesLoginInvalidCredentialsError,
      WaddlesAuthErrorKind.emailVerificationRequired =>
        l10n.waddlesLoginEmailVerificationRequiredError,
    };
  }

  /// Validates inputs locally, signs in via [waddlesAuthProvider], and closes
  /// the dialog with the resulting [WaddlesSession] on success.
  Future<void> _submit() async {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final String rawServer = _serverUrl.text.trim();
    final String email = _email.text.trim();
    final String password = _password.text;
    final String tenant = _tenantSlug.text.trim();

    final String normalizedServer;
    try {
      normalizedServer = WaddlesClient.normalizeServerUrl(rawServer).toString();
    } on WaddlesAuthException catch (e) {
      setState(() {
        _serverUrlError = _authErrorMessage(l10n, e.kind);
        _errorMessage = null;
      });
      return;
    }

    if (email.isEmpty || password.isEmpty) {
      setState(() {
        _serverUrlError = null;
        _errorMessage = l10n.waddlesLoginMissingCredentialsError;
      });
      return;
    }

    setState(() {
      _submitting = true;
      _serverUrlError = null;
      _errorMessage = null;
    });

    try {
      final WaddlesSession session = await ref
          .read(waddlesAuthProvider.notifier)
          .login(
            serverUrl: normalizedServer,
            email: email,
            password: password,
            tenantSlug: tenant.isEmpty ? null : tenant,
          );
      if (!mounted) return;
      Navigator.of(context).pop(session);
    } on WaddlesAuthException catch (e) {
      if (!mounted) return;
      final String message = _authErrorMessage(l10n, e.kind);
      setState(() {
        _submitting = false;
        if (e.kind == WaddlesAuthErrorKind.invalidServerUrl) {
          _serverUrlError = message;
          _errorMessage = null;
        } else {
          _serverUrlError = null;
          _errorMessage = message;
        }
      });
    } on WaddlesApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _submitting = false;
        _errorMessage = waddlesApiErrorText(
          l10n,
          e,
          fallback: l10n.waddlesLoginGenericError,
        );
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _submitting = false;
        _errorMessage = l10n.waddlesLoginGenericError;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final String currentUrl = _serverUrl.text.trim();
    final List<(Key, String, String)> presets = <(Key, String, String)>[
      (
        const Key('waddlesPresetProd'),
        l10n.waddlesServerPresetProdLabel,
        kWaddlesDefaultUrl,
      ),
      (
        const Key('waddlesPresetBeta'),
        l10n.waddlesServerPresetBetaLabel,
        kWaddlesBetaUrl,
      ),
      (
        const Key('waddlesPresetAlpha'),
        l10n.waddlesServerPresetAlphaLabel,
        kWaddlesAlphaUrl,
      ),
    ];

    return AlertDialog(
      title: Text(l10n.waddlesLoginDialogTitle),
      content: SingleChildScrollView(
        child: SizedBox(
          width: 400,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                l10n.waddlesLoginDialogSubtitle,
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 4,
                children: <Widget>[
                  for (final (Key key, String label, String url) in presets)
                    ChoiceChip(
                      key: key,
                      label: Text(label),
                      selected: currentUrl == url,
                      onSelected: _submitting
                          ? null
                          : (_) => _selectPreset(url),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              TextFormField(
                key: const Key('waddlesServerUrlField'),
                controller: _serverUrl,
                enabled: !_submitting,
                keyboardType: TextInputType.url,
                autocorrect: false,
                enableSuggestions: false,
                decoration: InputDecoration(
                  labelText: l10n.waddlesServerUrlLabel,
                  hintText: l10n.waddlesServerUrlHint,
                  errorText: _serverUrlError,
                ),
                onChanged: (_) => setState(() {
                  _serverUrlError = null;
                  _errorMessage = null;
                }),
              ),
              const SizedBox(height: 8),
              TextFormField(
                key: const Key('waddlesEmailField'),
                controller: _email,
                enabled: !_submitting,
                keyboardType: TextInputType.emailAddress,
                autofillHints: const <String>[AutofillHints.email],
                decoration: InputDecoration(labelText: l10n.waddlesEmailLabel),
              ),
              const SizedBox(height: 8),
              TextFormField(
                key: const Key('waddlesPasswordField'),
                controller: _password,
                enabled: !_submitting,
                obscureText: _passwordObscured,
                autofillHints: const <String>[AutofillHints.password],
                decoration: InputDecoration(
                  labelText: l10n.waddlesPasswordLabel,
                  suffixIcon: Semantics(
                    label: l10n.revealPasswordLabel,
                    button: true,
                    excludeSemantics: true,
                    child: IconButton(
                      key: const Key('waddlesPasswordRevealButton'),
                      icon: Icon(
                        _passwordObscured
                            ? Icons.visibility
                            : Icons.visibility_off,
                      ),
                      onPressed: () => setState(
                        () => _passwordObscured = !_passwordObscured,
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              TextFormField(
                key: const Key('waddlesTenantSlugField'),
                controller: _tenantSlug,
                enabled: !_submitting,
                decoration: InputDecoration(
                  labelText: l10n.waddlesTenantSlugLabel,
                ),
              ),
              if (_errorMessage != null) ...<Widget>[
                const SizedBox(height: 12),
                Text(
                  _errorMessage!,
                  key: const Key('waddlesLoginErrorText'),
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: Theme.of(context).colorScheme.error,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: <Widget>[
        TextButton(
          key: const Key('waddlesLoginCancelButton'),
          onPressed: _submitting ? null : () => Navigator.of(context).pop(),
          child: Text(l10n.waddlesLoginCancelLabel),
        ),
        FilledButton(
          key: const Key('waddlesLoginSubmitButton'),
          onPressed: _submitting ? null : _submit,
          child: Text(
            _submitting
                ? l10n.waddlesLoginSubmittingLabel
                : l10n.waddlesLoginSubmitLabel,
          ),
        ),
      ],
    );
  }
}
