import 'dart:async' show unawaited;

import 'package:flutter/material.dart';
import 'package:penguin_core/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:penguin_core/auth.dart';
import 'package:penguin_core/contracts.dart';
import 'package:penguin_core/state.dart';
import 'package:penguin_core/ui.dart';

import 'app_manifest.dart';
import 'providers.dart';

Uri _resolveEndpoint(Uri apiBaseUrl, String path) {
  final basePath = apiBaseUrl.path.replaceFirst(RegExp(r'/+$'), '');
  final relativePath = path.replaceFirst(RegExp(r'^/+'), '');
  final joinedPath = relativePath.isEmpty
      ? (basePath.isEmpty ? '/' : basePath)
      : '$basePath/$relativePath';
  return apiBaseUrl.replace(path: joinedPath);
}

/// The default login screen for every penguinm app: brand name/logo and a
/// single "Continue to sign in" button that opens the hosted OIDC/SAML
/// browser flow (`LoginRequest.interactive()`) — no credential fields are
/// ever rendered here, matching the server-hosted-login ruling in spec
/// §4.5. An inline error with a retry action replaces the button when the
/// hosted flow fails or is cancelled.
class HostedLoginScreen extends ConsumerStatefulWidget {
  /// Creates the hosted login screen for [appName]/[brand].
  const HostedLoginScreen({
    required this.appName,
    required this.brand,
    this.defaultBaseUrl,
    this.serverPresets = const [],
    super.key,
  });

  /// The app's display name, shown above the sign-in button.
  final String appName;

  /// Branding (logo/seed colour) applied to this screen.
  final AppBrand brand;

  /// Optional default server URL for the URL override footer.
  final Uri? defaultBaseUrl;

  /// Optional named server presets for the URL override modal.
  final List<ServerPreset> serverPresets;

  @override
  ConsumerState<HostedLoginScreen> createState() => _HostedLoginScreenState();
}

class _HostedLoginScreenState extends ConsumerState<HostedLoginScreen> {
  bool _loading = false;
  Failure? _error;

  Future<void> _signIn() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    final result = await ref
        .read(authControllerProvider.notifier)
        .login(const LoginRequest.interactive());
    if (!mounted) return;
    setState(() {
      _loading = false;
      _error = result.fold((_) => null, (failure) => failure);
    });
  }

  @override
  Widget build(BuildContext context) {
    final logoAsset = widget.brand.logoAsset;
    final defaultUrl = widget.defaultBaseUrl;
    return Scaffold(
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (logoAsset != null) Image.asset(logoAsset, height: 96),
              const SizedBox(height: 16),
              Text(
                widget.appName,
                style: Theme.of(context).textTheme.headlineSmall,
              ),
              const SizedBox(height: 32),
              if (_error != null) ...[
                Text(
                  ErrorView.messageForFailure(_error!),
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
                const SizedBox(height: 16),
              ],
              FilledButton(
                onPressed: _loading ? null : _signIn,
                child: _loading
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : Text(
                        _error == null
                            ? 'Continue to sign in'
                            : 'Retry sign in',
                      ),
              ),
              if (defaultUrl != null) ...[
                const SizedBox(height: 24),
                _ServerUrlFooter(
                  defaultUrl: defaultUrl,
                  serverPresets: widget.serverPresets,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Builds the login screen for [manifest]: `HostedLoginScreen` by default,
/// or the flutter_libs `LoginPageBuilder` when `manifest.auth` is
/// `AuthConfig.password` — wired with upstream passkey/social/SSO discovery
/// and a common server URL override footer. Honours a caller-supplied
/// `manifest.loginBuilder` above either default.
Widget buildLoginScreen(
  BuildContext context,
  WidgetRef ref,
  AppManifest manifest,
) {
  final override = manifest.loginBuilder;
  if (override != null) return override(context, ref);

  final displayName = manifest.brand.displayName ?? manifest.appName;
  final auth = manifest.auth;
  if (auth is PasswordAuthConfig) {
    return _PasswordLoginScreen(manifest: manifest, auth: auth);
  }
  return HostedLoginScreen(
    appName: displayName,
    brand: manifest.brand,
    defaultBaseUrl: manifest.config.apiBaseUrl,
    serverPresets: manifest.serverPresets,
  );
}

/// In-app login wrapping flutter_libs `LoginPageBuilder`, which automatically
/// discovers upstream passkey/social/SSO options, paired with the shared
/// server URL override and telemetry/privacy footer.
class _PasswordLoginScreen extends ConsumerWidget {
  const _PasswordLoginScreen({required this.manifest, required this.auth});

  final AppManifest manifest;
  final PasswordAuthConfig auth;

  Uri _activeBaseUrl(WidgetRef ref) {
    try {
      return ref.watch(apiBaseUrlProvider);
    } catch (_) {
      try {
        return ref.watch(appConfigProvider).apiBaseUrl;
      } catch (_) {
        return manifest.config.apiBaseUrl;
      }
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final baseUrl = _activeBaseUrl(ref);
    final loginUrl = _resolveEndpoint(baseUrl, auth.loginPath).toString();
    final logoAsset = manifest.brand.logoAsset;

    return LoginPageBuilder(
      apiConfig: LoginApiConfig(loginUrl: loginUrl),
      branding: BrandingConfig(
        appName: manifest.brand.displayName ?? manifest.appName,
        logo: logoAsset != null ? Image.asset(logoAsset, height: 96) : null,
        logoHeight: 96,
      ),
      discoveryApplicationId: manifest.applicationId ?? manifest.productKey,
      mfaConfig: MFAConfig(enabled: auth.mfa),
      footer: _ServerUrlFooter(
        defaultUrl: manifest.config.apiBaseUrl,
        serverPresets: manifest.serverPresets,
      ),
      onLoginSuccess: (response) {
        unawaited(
          ref
              .read(authControllerProvider.notifier)
              .login(LoginRequest.fromLoginResponse(response))
              .then((_) {}),
        );
      },
    );
  }
}

/// Shared footer toward the bottom of the login screen displaying the active
/// server URL and allowing the user to override or reset it.
class _ServerUrlFooter extends ConsumerWidget {
  const _ServerUrlFooter({
    required this.defaultUrl,
    this.serverPresets = const [],
  });

  final Uri defaultUrl;
  final List<ServerPreset> serverPresets;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    Uri currentUrl;
    var hasProvider = true;
    try {
      currentUrl = ref.watch(apiBaseUrlProvider);
    } catch (_) {
      currentUrl = defaultUrl;
      hasProvider = false;
    }

    final theme = Theme.of(context);
    final label = currentUrl.hasPort
        ? '${currentUrl.host}:${currentUrl.port}'
        : currentUrl.host;

    return Padding(
      padding: const EdgeInsets.only(top: 20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            'Server: $label',
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 8,
            children: [
              TextButton(
                key: const Key('login_server_url_button'),
                onPressed: hasProvider
                    ? () => _openOverrideDialog(context, ref, currentUrl)
                    : null,
                child: const Text('Override server URL'),
              ),
              TextButton(
                key: const Key('login_telemetry_privacy_button'),
                onPressed: () => _openPrivacyDialog(context),
                child: const Text('Telemetry & Privacy'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Future<void> _openPrivacyDialog(BuildContext context) async {
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => Consumer(
        builder: (context, ref, _) {
          bool enabled;
          var hasOptInProvider = true;
          try {
            enabled = ref.watch(telemetryLogsAndTracesOptInProvider);
          } catch (_) {
            enabled = true;
            hasOptInProvider = false;
          }
          return AlertDialog(
            title: const Text('Telemetry & Privacy'),
            content: SwitchListTile(
              key: const Key('telemetry_opt_in_switch'),
              contentPadding: EdgeInsets.zero,
              title: const Text('Share anonymized logs & traces'),
              subtitle: const Text(
                'Helps diagnose crashes and performance. Endpoint is discovered from penguintech.io.',
              ),
              value: enabled,
              onChanged: hasOptInProvider
                  ? (value) => ref
                        .read(telemetryLogsAndTracesOptInProvider.notifier)
                        .setEnabled(value)
                  : null,
            ),
            actions: [
              FilledButton(
                onPressed: () => Navigator.of(dialogContext).pop(),
                child: const Text('Done'),
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _openOverrideDialog(
    BuildContext context,
    WidgetRef ref,
    Uri currentUrl,
  ) async {
    final next = await showDialog<Uri?>(
      context: context,
      builder: (_) => _ServerUrlOverrideDialog(
        currentUrl: currentUrl,
        defaultUrl: defaultUrl,
        serverPresets: serverPresets,
      ),
    );

    if (next != null) {
      ref.read(apiBaseUrlProvider.notifier).setBaseUrl(next);
    }
  }
}

class _ServerUrlOverrideDialog extends StatefulWidget {
  const _ServerUrlOverrideDialog({
    required this.currentUrl,
    required this.defaultUrl,
    required this.serverPresets,
  });

  final Uri currentUrl;
  final Uri defaultUrl;
  final List<ServerPreset> serverPresets;

  @override
  State<_ServerUrlOverrideDialog> createState() =>
      _ServerUrlOverrideDialogState();
}

class _ServerUrlOverrideDialogState extends State<_ServerUrlOverrideDialog> {
  late final TextEditingController _controller;
  int? _selectedPresetIndex;
  String? _validationError;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.currentUrl.toString());
    final matchIndex = widget.serverPresets.indexWhere(
      (preset) => preset.url == widget.currentUrl,
    );
    _selectedPresetIndex = matchIndex >= 0 ? matchIndex : null;
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  bool get _isOtherSelected => _selectedPresetIndex == null;

  @override
  Widget build(BuildContext context) {
    final presets = widget.serverPresets;
    return AlertDialog(
      title: const Text('Server URL Override'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (presets.isNotEmpty) ...[
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (var i = 0; i < presets.length; i++)
                    ChoiceChip(
                      key: Key(
                        'server_preset_${presets[i].label.toLowerCase()}',
                      ),
                      label: Text(presets[i].label),
                      selected: _selectedPresetIndex == i,
                      onSelected: (_) {
                        setState(() {
                          _selectedPresetIndex = i;
                          _validationError = null;
                          _controller.text = presets[i].url.toString();
                        });
                      },
                    ),
                  ChoiceChip(
                    key: const Key('server_preset_other'),
                    label: const Text('Other'),
                    selected: _isOtherSelected,
                    onSelected: (_) {
                      setState(() {
                        _selectedPresetIndex = null;
                        _validationError = null;
                      });
                    },
                  ),
                ],
              ),
              const SizedBox(height: 16),
            ],
            if (_isOtherSelected || presets.isEmpty)
              TextField(
                key: const Key('server_url_override_field'),
                controller: _controller,
                keyboardType: TextInputType.url,
                decoration: InputDecoration(
                  labelText: 'Self-Hosted API Base URL',
                  hintText: widget.defaultUrl.toString(),
                  errorText: _validationError,
                ),
              )
            else
              Text(
                presets[_selectedPresetIndex!].url.toString(),
                style: Theme.of(context).textTheme.bodySmall,
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(widget.defaultUrl),
          child: const Text('Reset'),
        ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () {
            if (!_isOtherSelected && presets.isNotEmpty) {
              Navigator.of(context).pop(presets[_selectedPresetIndex!].url);
              return;
            }
            final parsed = Uri.tryParse(_controller.text.trim());
            if (parsed != null && parsed.hasScheme && parsed.hasAuthority) {
              Navigator.of(context).pop(parsed);
            } else {
              setState(() {
                _validationError = 'Enter a valid http:// or https:// URL';
              });
            }
          },
          child: const Text('Apply'),
        ),
      ],
    );
  }
}
