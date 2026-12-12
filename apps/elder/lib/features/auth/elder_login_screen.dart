import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:penguin_app_shell/penguin_app_shell.dart';
import 'package:penguin_core/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:penguin_core/auth.dart';
import 'package:penguin_core/contracts.dart';
import 'package:penguin_core/state.dart';

import '../../core/elder_providers.dart';
import 'elder_portal_auth_backend.dart';

const double _tabletBreakpoint = 600;
const String _elderLogoAssetPath = 'assets/images/elder-logo.png';

/// Resolves the active [ElderPortalAuthBackend] from [authBackendProvider] so
/// the login UI and `AuthController` share one backend instance, and keeps its
/// base URL synchronized with [appConfigProvider].
final elderPortalAuthBackendProvider = Provider<ElderPortalAuthBackend>((ref) {
  final backend = ref.watch(authBackendProvider);
  if (backend is! ElderPortalAuthBackend) {
    throw StateError(
      'authBackendProvider must be overridden with an ElderPortalAuthBackend',
    );
  }
  final initialUrl = ref.read(appConfigProvider).apiBaseUrl;
  if (backend.apiBaseUrl != initialUrl) {
    backend.setBaseUrl(initialUrl);
  }
  ref.listen<AppConfig>(appConfigProvider, (previous, next) {
    if (previous?.apiBaseUrl != next.apiBaseUrl) {
      backend.setBaseUrl(next.apiBaseUrl);
    }
  });
  return backend;
});

/// Responsive dark-theme login screen for Elder mobile, supporting optional
/// server URL overrides, optional tenant slugs, automatic ALTCHA solving,
/// inline step-2 TOTP MFA challenges, and explicit error guidance.
class ElderLoginScreen extends ConsumerStatefulWidget {
  /// Creates an [ElderLoginScreen] wired to [elderPortalAuthBackendProvider]
  /// (or an explicit [backend] for isolated tests).
  const ElderLoginScreen({
    super.key,
    this.backend,
    this.appName = 'Elder',
    this.serverPresets,
  });

  /// Optional explicit portal auth backend override.
  final ElderPortalAuthBackend? backend;

  /// Application display title rendered in the branding header and side pane.
  final String appName;

  /// Optional named server presets (defaults to standard Elder presets:
  /// Global, EU, Beta, Alpha).
  final List<ServerPreset>? serverPresets;

  @override
  ConsumerState<ElderLoginScreen> createState() => _ElderLoginScreenState();
}

class _ElderLoginScreenState extends ConsumerState<ElderLoginScreen> {
  final GlobalKey<FormState> _credentialsFormKey = GlobalKey<FormState>();
  final GlobalKey<FormState> _mfaFormKey = GlobalKey<FormState>();
  final TextEditingController _serverUrlController = TextEditingController();
  final TextEditingController _tenantController = TextEditingController();
  final TextEditingController _emailController = TextEditingController();
  final TextEditingController _passwordController = TextEditingController();
  final TextEditingController _mfaController = TextEditingController();

  bool _showServerConfig = false;
  bool _obscurePassword = true;
  bool _isSubmitting = false;
  bool _isSolvingCaptcha = false;
  String? _mfaChallenge;
  int? _mfaExpiresIn;
  String? _errorMessage;
  String? _errorCode;

  ElderPortalAuthBackend _resolveBackend() {
    return widget.backend ?? ref.read(elderPortalAuthBackendProvider);
  }

  @override
  void initState() {
    super.initState();
    final initialUrl = ref.read(appConfigProvider).apiBaseUrl;
    _serverUrlController.text = initialUrl.toString();
    final backend = _resolveBackend();
    if (backend.apiBaseUrl != initialUrl) {
      backend.setBaseUrl(initialUrl);
    }
  }

  @override
  void dispose() {
    _serverUrlController.dispose();
    _tenantController.dispose();
    _emailController.dispose();
    _passwordController.dispose();
    _mfaController.dispose();
    super.dispose();
  }

  Uri? _parseValidServerUrl(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return null;
    final parsed = Uri.tryParse(trimmed);
    if (parsed == null ||
        !parsed.hasScheme ||
        (parsed.scheme != 'http' && parsed.scheme != 'https') ||
        parsed.host.isEmpty) {
      return null;
    }
    return parsed;
  }

  Future<bool> _applyServerUrl() async {
    final parsed = _parseValidServerUrl(_serverUrlController.text);
    if (parsed == null) {
      setState(() {
        _errorMessage = 'Please enter a valid http:// or https:// server URL.';
        _errorCode = null;
      });
      return false;
    }

    final backend = _resolveBackend();
    await ref.read(appConfigProvider.notifier).setApiBaseUrl(parsed);
    backend.setBaseUrl(parsed);
    ref.invalidate(elderSessionScopeProvider);
    if (!mounted) return false;
    setState(() {
      _mfaChallenge = null;
      _mfaExpiresIn = null;
      _errorMessage = null;
      _errorCode = null;
    });
    return true;
  }

  Future<void> _submitCredentials() async {
    if (_isSubmitting) return;
    setState(() {
      _errorMessage = null;
      _errorCode = null;
    });

    if (!_credentialsFormKey.currentState!.validate()) {
      return;
    }

    if (_showServerConfig) {
      final currentUrl = ref.read(appConfigProvider).apiBaseUrl.toString();
      if (_serverUrlController.text.trim() != currentUrl) {
        final applied = await _applyServerUrl();
        if (!applied || !mounted) return;
      }
    }

    final backend = _resolveBackend();
    setState(() {
      _isSubmitting = true;
      _isSolvingCaptcha = false;
    });

    final tenant = _tenantController.text.trim();
    final result = await backend.startLogin(
      email: _emailController.text.trim(),
      password: _passwordController.text,
      tenant: tenant.isEmpty ? null : tenant,
      onSolvingCaptcha: () {
        if (!mounted) return;
        setState(() {
          _isSolvingCaptcha = true;
        });
      },
    );

    if (!mounted) return;
    switch (result) {
      case Ok(:final value):
        switch (value) {
          case PortalLoginAuthenticated(:final session):
            await _completeSessionLogin(session);
          case PortalMfaChallengeRequired(
            :final mfaChallenge,
            :final expiresIn,
          ):
            _mfaController.clear();
            setState(() {
              _isSubmitting = false;
              _isSolvingCaptcha = false;
              _mfaChallenge = mfaChallenge;
              _mfaExpiresIn = expiresIn;
              _errorMessage = null;
              _errorCode = null;
            });
          case PortalMfaEnrollmentRequired(:final message):
            setState(() {
              _isSubmitting = false;
              _isSolvingCaptcha = false;
              _errorMessage = message;
              _errorCode = 'MFA_ENROLLMENT_REQUIRED';
            });
        }
      case Err(:final failure):
        setState(() {
          _isSubmitting = false;
          _isSolvingCaptcha = false;
          _errorMessage = _formatFailure(failure);
          _errorCode = failure is PortalAuthFailure ? failure.errorCode : null;
        });
    }
  }

  Future<void> _submitMfa() async {
    if (_isSubmitting) return;
    final challenge = _mfaChallenge;
    if (challenge == null) return;

    setState(() {
      _errorMessage = null;
      _errorCode = null;
    });

    if (!_mfaFormKey.currentState!.validate()) {
      return;
    }

    setState(() {
      _isSubmitting = true;
    });

    final backend = _resolveBackend();
    final result = await backend.verifyMfaChallenge(
      mfaChallenge: challenge,
      totpCode: _mfaController.text.trim(),
    );

    if (!mounted) return;
    switch (result) {
      case Ok(:final value):
        await _completeSessionLogin(value);
      case Err(:final failure):
        final code = failure is PortalAuthFailure ? failure.errorCode : null;
        setState(() {
          _isSubmitting = false;
          _errorMessage = _formatFailure(failure);
          _errorCode = code;
          if (code == 'MFA_CHALLENGE_EXPIRED') {
            _mfaChallenge = null;
            _mfaExpiresIn = null;
          }
        });
    }
  }

  Future<void> _completeSessionLogin(Session session) async {
    final loginResponse = LoginResponse(
      success: true,
      token: session.accessToken,
      refreshToken: session.refreshToken,
    );
    final authResult = await ref
        .read(authControllerProvider.notifier)
        .login(LoginRequest.fromLoginResponse(loginResponse));
    if (!mounted) return;
    if (authResult case Err(:final failure)) {
      setState(() {
        _isSubmitting = false;
        _isSolvingCaptcha = false;
        _errorMessage = _formatFailure(failure);
        _errorCode = failure is PortalAuthFailure ? failure.errorCode : null;
      });
      return;
    }
    setState(() {
      _isSubmitting = false;
      _isSolvingCaptcha = false;
    });
  }

  String _formatFailure(Failure failure) {
    if (failure is PortalAuthFailure) {
      return switch (failure.errorCode) {
        'INVALID_CREDENTIALS' =>
          'Invalid email or password. Please check your credentials and try again.',
        'INVALID_MFA_CODE' =>
          'Invalid verification code. Please check your 6-digit authenticator code and try again.',
        'MFA_LOCKED' =>
          'Account temporarily locked due to too many failed MFA attempts. Please try again later.',
        'MFA_ENROLLMENT_REQUIRED' => failure.message,
        _ => failure.message,
      };
    }
    return switch (failure) {
      NetworkFailure() =>
        'Unable to reach the Elder server. Check your connection and server URL.',
      ServerFailure(:final statusCode) =>
        'Elder server error (HTTP $statusCode). Please try again later.',
      ValidationFailure(:final message) => message,
      AuthFailure(:final message) => message,
      StorageFailure(:final message) => message,
      UnknownFailure() => 'An unexpected error occurred. Please try again.',
    };
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<AppConfig>(appConfigProvider, (previous, next) {
      if (previous?.apiBaseUrl != next.apiBaseUrl) {
        _resolveBackend().setBaseUrl(next.apiBaseUrl);
        final nextText = next.apiBaseUrl.toString();
        if (_serverUrlController.text != nextText) {
          _serverUrlController.text = nextText;
        }
      }
    });

    final elder =
        Theme.of(context).extension<ElderThemeData>() ?? ElderThemeData.dark;
    final apiBaseUrl = ref.watch(appConfigProvider).apiBaseUrl;

    return Scaffold(
      backgroundColor: elder.pageBackground,
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final card = _buildCard(elder, apiBaseUrl);
            if (constraints.maxWidth < _tabletBreakpoint) {
              return Center(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 16,
                  ),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 420),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        _CompactBrandHeader(
                          appName: widget.appName,
                          elder: elder,
                        ),
                        const SizedBox(height: 16),
                        card,
                      ],
                    ),
                  ),
                ),
              );
            }
            return Row(
              children: <Widget>[
                Expanded(
                  child: _BrandingPane(appName: widget.appName, elder: elder),
                ),
                Expanded(
                  child: Center(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.all(32),
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 420),
                        child: card,
                      ),
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _buildCard(ElderThemeData elder, Uri apiBaseUrl) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: elder.cardBackground,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: elder.cardBorder),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Text(
            _mfaChallenge == null
                ? 'Sign in to ${widget.appName}'
                : 'Two-Factor Authentication',
            style: TextStyle(
              color: elder.titleText,
              fontSize: 20,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            _mfaChallenge == null
                ? 'Connect to ${apiBaseUrl.host.isEmpty ? apiBaseUrl.toString() : apiBaseUrl.host}'
                : 'Enter the 6-digit code from your authenticator app.',
            overflow: TextOverflow.ellipsis,
            maxLines: 2,
            style: TextStyle(color: elder.subtitleText, fontSize: 13),
          ),
          const SizedBox(height: 14),
          _buildServerUrlSection(elder, apiBaseUrl),
          if (_isSolvingCaptcha) ...<Widget>[
            const SizedBox(height: 12),
            _buildCaptchaProgress(elder),
          ],
          if (_errorMessage != null) ...<Widget>[
            const SizedBox(height: 12),
            _buildErrorBanner(elder),
          ],
          const SizedBox(height: 14),
          if (_mfaChallenge == null)
            _buildCredentialsForm(elder)
          else
            _buildMfaForm(elder),
        ],
      ),
    );
  }

  Widget _buildServerUrlSection(ElderThemeData elder, Uri apiBaseUrl) {
    return Container(
      decoration: BoxDecoration(
        color: elder.inputBackground,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: elder.cardBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          InkWell(
            key: const Key('serverUrlToggle'),
            borderRadius: BorderRadius.circular(10),
            onTap: _isSubmitting
                ? null
                : () {
                    setState(() {
                      _showServerConfig = !_showServerConfig;
                    });
                  },
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              child: Row(
                children: <Widget>[
                  Icon(Icons.dns_outlined, size: 18, color: elder.labelText),
                  const SizedBox(width: 8),
                  Text(
                    'Server URL',
                    style: TextStyle(
                      color: elder.bodyText,
                      fontSize: 13,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      apiBaseUrl.host.isEmpty
                          ? apiBaseUrl.toString()
                          : apiBaseUrl.host,
                      textAlign: TextAlign.end,
                      overflow: TextOverflow.ellipsis,
                      maxLines: 1,
                      style: TextStyle(color: elder.subtitleText, fontSize: 12),
                    ),
                  ),
                  const SizedBox(width: 4),
                  Icon(
                    _showServerConfig ? Icons.expand_less : Icons.expand_more,
                    size: 18,
                    color: elder.subtitleText,
                  ),
                ],
              ),
            ),
          ),
          if (_showServerConfig)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      for (final preset
                          in widget.serverPresets ??
                              ServerPreset.forProduct(
                                domain: 'elderrms.app',
                                productSlug: 'elder',
                              ))
                        ChoiceChip(
                          key: Key('serverPreset_${preset.label}'),
                          label: Text(preset.label),
                          selected: apiBaseUrl == preset.url,
                          onSelected: _isSubmitting
                              ? null
                              : (_) {
                                  _serverUrlController.text = preset.url
                                      .toString();
                                  _applyServerUrl();
                                },
                        ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  TextFormField(
                    key: const Key('serverUrlField'),
                    controller: _serverUrlController,
                    enabled: !_isSubmitting,
                    keyboardType: TextInputType.url,
                    style: TextStyle(color: elder.inputText, fontSize: 14),
                    decoration: _inputDecoration(
                      elder,
                      hintText: 'https://app.elderrms.app',
                    ),
                    validator: (value) {
                      if (!_showServerConfig) return null;
                      if (_parseValidServerUrl(value ?? '') == null) {
                        return 'Enter a valid http:// or https:// URL';
                      }
                      return null;
                    },
                  ),
                  const SizedBox(height: 8),
                  Align(
                    alignment: Alignment.centerRight,
                    child: OutlinedButton(
                      key: const Key('applyServerUrlButton'),
                      onPressed: _isSubmitting ? null : _applyServerUrl,
                      style: OutlinedButton.styleFrom(
                        foregroundColor: elder.linkText,
                        side: BorderSide(color: elder.secondaryButtonBorder),
                      ),
                      child: const Text('Apply Server URL'),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildCaptchaProgress(ElderThemeData elder) {
    return Semantics(
      liveRegion: true,
      child: Container(
        key: const Key('captchaProgressIndicator'),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: elder.inputBackground,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: elder.inputFocusBorder),
        ),
        child: Row(
          children: <Widget>[
            SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: elder.primaryButton,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                'Solving security check...',
                style: TextStyle(
                  color: elder.labelText,
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildErrorBanner(ElderThemeData elder) {
    final isEnrollment = _errorCode == 'MFA_ENROLLMENT_REQUIRED';
    return Semantics(
      liveRegion: true,
      child: Container(
        key: const Key('loginErrorBanner'),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: ElderColors.red600.withAlpha(32),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: elder.errorText.withAlpha(140)),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Icon(
              isEnrollment ? Icons.verified_user_outlined : Icons.error_outline,
              color: elder.errorText,
              size: 20,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  if (_errorCode != null)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 2),
                      child: Text(
                        _errorCode!,
                        style: TextStyle(
                          color: elder.errorText,
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.4,
                        ),
                      ),
                    ),
                  Text(
                    _errorMessage!,
                    style: TextStyle(color: elder.errorText, fontSize: 13),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildCredentialsForm(ElderThemeData elder) {
    return AutofillGroup(
      child: Form(
        key: _credentialsFormKey,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Text(
              'Tenant (optional)',
              style: TextStyle(
                color: elder.labelText,
                fontSize: 13,
                fontWeight: FontWeight.w500,
              ),
            ),
            const SizedBox(height: 6),
            TextFormField(
              key: const Key('tenantField'),
              controller: _tenantController,
              enabled: !_isSubmitting,
              textInputAction: TextInputAction.next,
              style: TextStyle(color: elder.inputText),
              decoration: _inputDecoration(elder, hintText: 'e.g. acme-corp'),
            ),
            const SizedBox(height: 12),
            Text(
              'Email',
              style: TextStyle(
                color: elder.labelText,
                fontSize: 13,
                fontWeight: FontWeight.w500,
              ),
            ),
            const SizedBox(height: 6),
            TextFormField(
              key: const Key('emailField'),
              controller: _emailController,
              enabled: !_isSubmitting,
              keyboardType: TextInputType.emailAddress,
              autofillHints: const <String>[AutofillHints.email],
              textInputAction: TextInputAction.next,
              style: TextStyle(color: elder.inputText),
              decoration: _inputDecoration(elder, hintText: 'you@company.com'),
              validator: (value) {
                final trimmed = value?.trim() ?? '';
                if (trimmed.isEmpty) {
                  return 'Email is required';
                }
                if (!RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(trimmed)) {
                  return 'Enter a valid email address';
                }
                return null;
              },
            ),
            const SizedBox(height: 12),
            Text(
              'Password',
              style: TextStyle(
                color: elder.labelText,
                fontSize: 13,
                fontWeight: FontWeight.w500,
              ),
            ),
            const SizedBox(height: 6),
            TextFormField(
              key: const Key('passwordField'),
              controller: _passwordController,
              enabled: !_isSubmitting,
              obscureText: _obscurePassword,
              autofillHints: const <String>[AutofillHints.password],
              textInputAction: TextInputAction.done,
              onFieldSubmitted: (_) => _submitCredentials(),
              style: TextStyle(color: elder.inputText),
              decoration: _inputDecoration(
                elder,
                hintText: 'Enter your password',
                suffixIcon: Semantics(
                  label: _obscurePassword ? 'Show password' : 'Hide password',
                  button: true,
                  child: IconButton(
                    key: const Key('passwordVisibilityToggle'),
                    onPressed: _isSubmitting
                        ? null
                        : () {
                            setState(() {
                              _obscurePassword = !_obscurePassword;
                            });
                          },
                    icon: Icon(
                      _obscurePassword
                          ? Icons.visibility_outlined
                          : Icons.visibility_off_outlined,
                      color: elder.subtitleText,
                    ),
                  ),
                ),
              ),
              validator: (value) {
                if (value == null || value.isEmpty) {
                  return 'Password is required';
                }
                return null;
              },
            ),
            const SizedBox(height: 16),
            ElevatedButton(
              key: const Key('signInButton'),
              onPressed: _isSubmitting ? null : _submitCredentials,
              style: ElevatedButton.styleFrom(
                backgroundColor: elder.primaryButton,
                foregroundColor: elder.primaryButtonText,
                disabledBackgroundColor: ElderColors.slate600,
                minimumSize: const Size(double.infinity, 48),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8),
                ),
              ),
              child: _isSubmitting
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: ElderColors.slate200,
                      ),
                    )
                  : const Text(
                      'Sign In',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMfaForm(ElderThemeData elder) {
    final expiryHint = _mfaExpiresIn != null
        ? 'Challenge expires in ${_mfaExpiresIn}s.'
        : 'Enter your 6-digit verification code.';
    return Form(
      key: _mfaFormKey,
      child: Column(
        key: const Key('mfaChallengeSection'),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Text(
            '6-Digit TOTP Code',
            style: TextStyle(
              color: elder.labelText,
              fontSize: 13,
              fontWeight: FontWeight.w500,
            ),
          ),
          const SizedBox(height: 6),
          TextFormField(
            key: const Key('mfaCodeField'),
            controller: _mfaController,
            enabled: !_isSubmitting,
            keyboardType: TextInputType.number,
            maxLength: 6,
            autofillHints: const <String>[AutofillHints.oneTimeCode],
            inputFormatters: <TextInputFormatter>[
              FilteringTextInputFormatter.digitsOnly,
            ],
            textInputAction: TextInputAction.done,
            onFieldSubmitted: (_) => _submitMfa(),
            style: TextStyle(
              color: elder.inputText,
              fontSize: 18,
              letterSpacing: 4,
            ),
            decoration: _inputDecoration(
              elder,
              hintText: '000000',
            ).copyWith(counterText: ''),
            validator: (value) {
              final trimmed = value?.trim() ?? '';
              if (!RegExp(r'^\d{6}$').hasMatch(trimmed)) {
                return 'Enter a 6-digit verification code';
              }
              return null;
            },
          ),
          const SizedBox(height: 6),
          Text(
            expiryHint,
            style: TextStyle(color: elder.subtitleText, fontSize: 12),
          ),
          const SizedBox(height: 18),
          ElevatedButton(
            key: const Key('verifyMfaButton'),
            onPressed: _isSubmitting ? null : _submitMfa,
            style: ElevatedButton.styleFrom(
              backgroundColor: elder.primaryButton,
              foregroundColor: elder.primaryButtonText,
              disabledBackgroundColor: ElderColors.slate600,
              minimumSize: const Size(double.infinity, 48),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
              ),
            ),
            child: _isSubmitting
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: ElderColors.slate200,
                    ),
                  )
                : const Text(
                    'Verify Code',
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
                  ),
          ),
          const SizedBox(height: 10),
          TextButton(
            key: const Key('mfaBackButton'),
            onPressed: _isSubmitting
                ? null
                : () {
                    _mfaController.clear();
                    setState(() {
                      _mfaChallenge = null;
                      _mfaExpiresIn = null;
                      _errorMessage = null;
                      _errorCode = null;
                    });
                  },
            child: Text(
              'Back to Sign In',
              style: TextStyle(color: elder.linkText),
            ),
          ),
        ],
      ),
    );
  }

  InputDecoration _inputDecoration(
    ElderThemeData elder, {
    String? hintText,
    Widget? suffixIcon,
  }) {
    return InputDecoration(
      hintText: hintText,
      hintStyle: TextStyle(color: elder.subtitleText),
      filled: true,
      fillColor: elder.inputBackground,
      suffixIcon: suffixIcon,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(8),
        borderSide: BorderSide(color: elder.inputBorder),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(8),
        borderSide: BorderSide(color: elder.inputBorder),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(8),
        borderSide: BorderSide(color: elder.inputFocusBorder, width: 2),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(8),
        borderSide: BorderSide(color: elder.errorText),
      ),
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
    );
  }
}

class _ElderLogo extends StatelessWidget {
  const _ElderLogo({
    required this.size,
    required this.appName,
    required this.elder,
  });

  final double size;
  final String appName;
  final ElderThemeData elder;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(size * 0.22);
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        borderRadius: radius,
        border: Border.all(color: elder.inputBorder),
      ),
      clipBehavior: Clip.antiAlias,
      child: Image.asset(
        _elderLogoAssetPath,
        key: const Key('elderLoginLogo'),
        width: size,
        height: size,
        fit: BoxFit.cover,
        semanticLabel: '$appName logo',
      ),
    );
  }
}

class _CompactBrandHeader extends StatelessWidget {
  const _CompactBrandHeader({required this.appName, required this.elder});

  final String appName;
  final ElderThemeData elder;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        _ElderLogo(size: 80, appName: appName, elder: elder),
        const SizedBox(height: 6),
        Text(
          appName,
          style: TextStyle(
            color: elder.titleText,
            fontSize: 24,
            fontWeight: FontWeight.bold,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          'Remote Management & Security',
          style: TextStyle(color: elder.subtitleText, fontSize: 13),
        ),
      ],
    );
  }
}

class _BrandingPane extends StatelessWidget {
  const _BrandingPane({required this.appName, required this.elder});

  final String appName;
  final ElderThemeData elder;

  @override
  Widget build(BuildContext context) {
    return Container(
      color: elder.inputBackground,
      child: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(48),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              _ElderLogo(size: 128, appName: appName, elder: elder),
              const SizedBox(height: 24),
              Text(
                appName,
                style: TextStyle(
                  color: elder.titleText,
                  fontSize: 34,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 10),
              Text(
                'Remote Management & Security',
                textAlign: TextAlign.center,
                style: TextStyle(color: elder.subtitleText, fontSize: 16),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
