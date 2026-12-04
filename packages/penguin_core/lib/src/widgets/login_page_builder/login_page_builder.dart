import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:url_launcher/url_launcher.dart';
import '../theme/elder_colors.dart';
import '../form_modal_builder/sanitized_logger.dart';
import 'login_types.dart';
import 'login_color_config.dart';
import 'state/captcha_state.dart';
import 'state/cookie_consent_state.dart';
import 'utils/oauth_utils.dart';
import 'utils/saml_utils.dart';
import 'utils/token_storage.dart';
import 'widgets/mfa_modal.dart';
import 'widgets/captcha_widget.dart';
import 'widgets/social_login_buttons.dart';
import 'widgets/cookie_consent_banner.dart';
import 'widgets/login_footer.dart';

/// A full-featured login page with Elder dark theme.
///
/// Features:
/// - Email/password login with validation
/// - Remember Me checkbox
/// - Forgot Password / Sign Up links
/// - Social login (OAuth2, OIDC, SAML) via url_launcher
/// - CAPTCHA after N failed attempts
/// - MFA flow (shows MFA modal on mfa_required response)
/// - GDPR cookie consent gating
/// - Error display with transformable messages
/// - Full Elder theme via [LoginColorConfig]
/// - Optional secure token persistence via [TokenStorage]
class LoginPageBuilder extends StatefulWidget {
  /// Creates a [LoginPageBuilder] with API, branding, and auth configuration.
  const LoginPageBuilder({
    super.key,
    required this.apiConfig,
    required this.branding,
    this.socialProviders = const [],
    this.captchaConfig,
    this.mfaConfig,
    this.gdprConfig,
    this.colorConfig = LoginColorConfig.elder,
    this.onLoginSuccess,
    this.onLoginError,
    this.forgotPasswordUrl,
    this.forgotPasswordCallback,
    this.signUpUrl,
    this.signUpCallback,
    this.transformErrorMessage,
    this.onLinkTap,
    this.allowedLinkSchemes = const {},
    this.onSocialLoginInitiated,
    this.showRememberMe = true,
    this.passkeyEnabled = false,
    this.onPasskeyLogin,
    this.autoDiscoverAuthMethods = true,
    this.providersPath = '/api/v1/auth/providers',
    this.ssoOptionsPath = '/api/v1/auth/sso/options',
    this.discoveryApplicationId,
    this.footer,
    this.tokenStorage,
    this.httpClient,
  });

  /// Configuration for the login API endpoint.
  final LoginApiConfig apiConfig;

  /// Branding configuration (app name, logo, tagline).
  final BrandingConfig branding;

  /// List of social/SSO providers to display.
  final List<SocialProvider> socialProviders;

  /// Optional CAPTCHA configuration for challenge display.
  final CaptchaConfig? captchaConfig;

  /// Optional MFA configuration for multi-factor authentication.
  final MFAConfig? mfaConfig;

  /// Optional GDPR cookie consent configuration.
  final GDPRConfig? gdprConfig;

  /// Color configuration for the login page theme.
  final LoginColorConfig colorConfig;

  /// Called when a login attempt succeeds.
  final void Function(LoginResponse response)? onLoginSuccess;

  /// Called when a login attempt fails.
  final void Function(String error)? onLoginError;

  /// URL for the "Forgot Password" link.
  final String? forgotPasswordUrl;

  /// Custom callback for the "Forgot Password" action.
  final VoidCallback? forgotPasswordCallback;

  /// URL for the "Sign Up" link.
  final String? signUpUrl;

  /// Custom callback for the "Sign Up" action.
  final VoidCallback? signUpCallback;

  /// Optional function to transform error messages before display.
  final String Function(String error)? transformErrorMessage;

  /// Custom handler for link taps instead of launching URLs externally.
  final void Function(String url)? onLinkTap;

  /// Extra URL schemes (e.g. app deep links) allowed when launching external
  /// links. `https` is always allowed; `javascript`, `data`, `file` and
  /// `http` are never allowed. See [isAllowedLaunchUrl].
  final Set<String> allowedLinkSchemes;

  /// Called right before launching a social/SSO provider's authorization
  /// URL, with the CSRF `state` (and PKCE `codeVerifier`, when applicable)
  /// generated for that request. Retain these and validate `state` (via
  /// `isValidCallbackState`) — and complete the PKCE token exchange with
  /// `codeVerifier` — in your OAuth/OIDC/SAML callback handler.
  final void Function(
    SocialProvider provider,
    String state,
    String? codeVerifier,
  )?
  onSocialLoginInitiated;

  /// Whether to show the "Remember Me" checkbox.
  final bool showRememberMe;

  /// Whether to show a "Sign in with Passkey" button.
  final bool passkeyEnabled;

  /// Called when the user taps "Sign in with Passkey".
  final VoidCallback? onPasskeyLogin;

  /// Whether to query [providersPath] and [ssoOptionsPath] on the upstream
  /// host to automatically discover passkey, OAuth2, OIDC, and SAML login
  /// methods (default `true`).
  final bool autoDiscoverAuthMethods;

  /// Upstream endpoint path for enabled auth providers.
  final String providersPath;

  /// Upstream endpoint path for enabled tenant SSO options.
  final String ssoOptionsPath;

  /// Optional application/client ID used for discovered OAuth2/SSO providers.
  final String? discoveryApplicationId;

  /// Custom footer widget; if null, a default footer is shown.
  final Widget? footer;

  /// When provided, the access/refresh tokens from a successful login are
  /// persisted here automatically. This widget has no logout UI — call
  /// `tokenStorage.clear()` yourself wherever your app implements logout.
  final TokenStorage? tokenStorage;

  /// Optional [http.Client] to use for the login request, e.g. an
  /// injected [http.testing.MockClient] in tests. When omitted, a fresh
  /// client is created and closed per request.
  final http.Client? httpClient;

  @override
  State<LoginPageBuilder> createState() => _LoginPageBuilderState();
}

class _LoginPageBuilderState extends State<LoginPageBuilder> {
  final _formKey = GlobalKey<FormState>();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();

  bool _rememberMe = false;
  bool _isSubmitting = false;
  String? _errorMessage;
  bool _showMfa = false;
  List<SocialProvider> _discoveredProviders = const [];
  bool _discoveredPasskeyEnabled = false;
  String? _lastDiscoveredLoginUrl;

  late final CaptchaNotifier _captchaNotifier;
  late final CookieConsentNotifier _cookieConsentNotifier;

  @override
  void initState() {
    super.initState();
    _captchaNotifier = CaptchaNotifier(
      threshold: widget.captchaConfig?.failedAttemptsThreshold ?? 3,
      resetTimeoutMs: widget.captchaConfig?.resetTimeoutMs ?? 900000,
    );
    _cookieConsentNotifier = CookieConsentNotifier(
      enabled: widget.gdprConfig?.enabled ?? false,
    );
    _cookieConsentNotifier.load();
    _cookieConsentNotifier.addListener(_onConsentChanged);
    _maybeDiscoverAuthMethods();
  }

  @override
  void didUpdateWidget(covariant LoginPageBuilder oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.apiConfig.loginUrl != widget.apiConfig.loginUrl ||
        oldWidget.autoDiscoverAuthMethods != widget.autoDiscoverAuthMethods) {
      _maybeDiscoverAuthMethods();
    }
  }

  void _maybeDiscoverAuthMethods() {
    if (!widget.autoDiscoverAuthMethods || widget.socialProviders.isNotEmpty) {
      return;
    }
    final loginUrl = widget.apiConfig.loginUrl;
    if (_lastDiscoveredLoginUrl == loginUrl) return;
    _lastDiscoveredLoginUrl = loginUrl;
    unawaited(_discoverAuthMethods(loginUrl));
  }

  Future<void> _discoverAuthMethods(String loginUrl) async {
    final baseUri = Uri.tryParse(loginUrl);
    if (baseUri == null || !baseUri.hasScheme || !baseUri.hasAuthority) return;

    final appId =
        widget.discoveryApplicationId ??
        widget.branding.appName.toLowerCase().replaceAll(' ', '_');
    final discovered = <SocialProvider>[];
    var passkey = false;

    final ownedClient = widget.httpClient == null ? http.Client() : null;
    final client = widget.httpClient ?? ownedClient!;

    try {
      final providersUri = baseUri.replace(
        path: widget.providersPath,
        queryParameters: null,
      );
      final providersJson = await _getJson(client, providersUri);
      if (providersJson != null) {
        if (providersJson['passkey'] == true ||
            providersJson['passkeyEnabled'] == true) {
          passkey = true;
        }
        final raw = providersJson['providers'] as List<Object?>? ?? const [];
        for (final item in raw) {
          final map = _asMap(item);
          final enabled = (map['enabled'] as bool?) ?? true;
          if (!enabled) continue;
          final id =
              ((map['id'] ?? map['provider'] ?? map['name']) as String?)
                  ?.toLowerCase() ??
              '';
          if (id == 'passkey' || id == 'webauthn') {
            passkey = true;
            continue;
          }
          if (id.isNotEmpty) {
            discovered.add(
              _mapSocialProvider(
                id,
                baseUri,
                label: map['displayName'] as String? ?? map['label'] as String?,
                applicationId: appId,
              ),
            );
          }
        }
      }

      final ssoUri = baseUri.replace(
        path: widget.ssoOptionsPath,
        queryParameters: null,
      );
      final ssoJson = await _getJson(client, ssoUri);
      if (ssoJson != null) {
        final options = ssoJson['options'] as List<Object?>? ?? const [];
        for (final opt in options) {
          final map = _asMap(opt);
          final type = (map['type'] as String?)?.toLowerCase() ?? 'oidc';
          final label =
              (map['name'] ?? map['displayName'] ?? map['label']) as String? ??
              'SSO';
          final publicId = (map['publicId'] ?? map['id']) as String? ?? '';
          final startUrl = publicId.isNotEmpty
              ? baseUri
                    .replace(path: '/api/v1/auth/sso/$publicId/start')
                    .toString()
              : baseUri.replace(path: '/login').toString();
          if (type == 'saml') {
            discovered.add(
              SAMLProvider(
                idpSsoUrl: startUrl,
                entityId: appId,
                acsUrl: baseUri
                    .replace(path: '/api/v1/auth/sso/$publicId/acs')
                    .toString(),
                label: label,
              ),
            );
          } else {
            discovered.add(
              OIDCProvider(
                issuerUrl: startUrl,
                clientId: appId,
                redirectUri: '$appId://oauth/callback',
                label: label,
              ),
            );
          }
        }
      }
    } finally {
      ownedClient?.close();
    }

    if (!mounted || _lastDiscoveredLoginUrl != loginUrl) return;
    setState(() {
      _discoveredProviders = discovered;
      _discoveredPasskeyEnabled = passkey;
    });
  }

  Future<Map<String, Object?>?> _getJson(http.Client client, Uri uri) async {
    try {
      final resp = await client
          .get(uri, headers: const {'Accept': 'application/json'})
          .timeout(const Duration(seconds: 4));
      if (resp.statusCode < 200 || resp.statusCode >= 300) return null;
      return _asMap(jsonDecode(resp.body));
    } catch (_) {
      return null;
    }
  }

  static Map<String, Object?> _asMap(Object? value) {
    if (value is Map<String, Object?>) return value;
    if (value is Map) return value.map((k, v) => MapEntry(k.toString(), v));
    return const <String, Object?>{};
  }

  static SocialProvider _mapSocialProvider(
    String id,
    Uri baseUri, {
    String? label,
    required String applicationId,
  }) {
    final redirectUri = '$applicationId://oauth/callback';
    final authUrl = baseUri.replace(path: '/api/v1/auth/oauth/$id').toString();
    return switch (id) {
      'google' => BuiltInOAuth2Provider(
        provider: BuiltInProviderType.google,
        clientId: applicationId,
        redirectUri: redirectUri,
      ),
      'github' => BuiltInOAuth2Provider(
        provider: BuiltInProviderType.github,
        clientId: applicationId,
        redirectUri: redirectUri,
      ),
      'microsoft' => BuiltInOAuth2Provider(
        provider: BuiltInProviderType.microsoft,
        clientId: applicationId,
        redirectUri: redirectUri,
      ),
      'apple' => BuiltInOAuth2Provider(
        provider: BuiltInProviderType.apple,
        clientId: applicationId,
        redirectUri: redirectUri,
      ),
      'twitch' => BuiltInOAuth2Provider(
        provider: BuiltInProviderType.twitch,
        clientId: applicationId,
        redirectUri: redirectUri,
      ),
      'discord' => BuiltInOAuth2Provider(
        provider: BuiltInProviderType.discord,
        clientId: applicationId,
        redirectUri: redirectUri,
      ),
      _ => CustomOAuth2Provider(
        label: label ?? id[0].toUpperCase() + id.substring(1),
        authUrl: authUrl,
        clientId: applicationId,
        redirectUri: redirectUri,
      ),
    };
  }

  Future<void> _launchPasskeyFlow() async {
    final baseUri = Uri.tryParse(widget.apiConfig.loginUrl);
    if (baseUri == null) return;
    final uri = baseUri.replace(
      path: '/login',
      queryParameters: const {'method': 'passkey'},
    );
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    _captchaNotifier.dispose();
    _cookieConsentNotifier.removeListener(_onConsentChanged);
    _cookieConsentNotifier.dispose();
    super.dispose();
  }

  void _onConsentChanged() {
    if (mounted) setState(() {});
  }

  Future<void> _handleLogin({
    String? mfaCode,
    bool rememberDevice = false,
  }) async {
    if (!_formKey.currentState!.validate()) return;

    // Check CAPTCHA if required
    if (widget.captchaConfig?.enabled == true &&
        _captchaNotifier.showCaptcha &&
        !_captchaNotifier.isVerified) {
      setState(() {
        _errorMessage = 'Please complete the CAPTCHA verification';
      });
      return;
    }

    setState(() {
      _isSubmitting = true;
      _errorMessage = null;
    });

    final ownedClient = widget.httpClient == null ? http.Client() : null;
    final client = widget.httpClient ?? ownedClient!;

    try {
      final payload = LoginPayload(
        email: _emailController.text.trim(),
        password: _passwordController.text,
        rememberMe: _rememberMe,
        captchaToken: _captchaNotifier.captchaToken,
        mfaCode: mfaCode,
        rememberDevice: rememberDevice,
      );

      sanitizedLog(
        'Login attempt',
        data: {'email': payload.email, 'rememberMe': payload.rememberMe},
      );

      final uri = Uri.parse(widget.apiConfig.loginUrl);
      final headers = {
        'Content-Type': 'application/json',
        ...widget.apiConfig.headers,
      };
      final body = json.encode(payload.toJson());

      final response =
          await (widget.apiConfig.method == LoginMethod.put
                  ? client.put(uri, headers: headers, body: body)
                  : client.post(uri, headers: headers, body: body))
              .timeout(const Duration(seconds: 30));

      // Network/server failures are not genuine auth rejections — surface a
      // distinct error and do not count them toward the CAPTCHA threshold.
      if (response.statusCode >= 500) {
        const error = 'Server error. Please try again later.';
        setState(() => _errorMessage = error);
        widget.onLoginError?.call('Server error (${response.statusCode})');
        return;
      }

      Map<String, dynamic> data;
      try {
        data = json.decode(response.body) as Map<String, dynamic>;
      } on FormatException {
        const error = 'Unexpected server response. Please try again.';
        setState(() => _errorMessage = error);
        widget.onLoginError?.call('Malformed login response body');
        return;
      }

      final loginResponse = LoginResponse.fromJson(data);

      if (loginResponse.mfaRequired && widget.mfaConfig?.enabled == true) {
        setState(() {
          _isSubmitting = false;
          _showMfa = true;
        });
        return;
      }

      if (loginResponse.success) {
        _captchaNotifier.reset();
        sanitizedLog('Login successful');
        final tokenStorage = widget.tokenStorage;
        if (tokenStorage != null && loginResponse.token != null) {
          await tokenStorage.saveTokens(
            accessToken: loginResponse.token!,
            refreshToken: loginResponse.refreshToken,
          );
        }
        widget.onLoginSuccess?.call(loginResponse);
      } else {
        // Only a genuine 401 credential rejection counts toward the
        // CAPTCHA threshold — other 4xx statuses (e.g. 400 validation,
        // 429 rate limit) surface an error without penalizing the user
        // with a CAPTCHA challenge.
        if (response.statusCode == 401) {
          _captchaNotifier.recordFailure();
        }
        final error = loginResponse.error ?? 'Login failed';
        final displayError = widget.transformErrorMessage != null
            ? widget.transformErrorMessage!(error)
            : error;
        setState(() => _errorMessage = displayError);
        widget.onLoginError?.call(error);
      }
    } on TimeoutException {
      const error = 'Request timed out. Please try again.';
      setState(() => _errorMessage = error);
      widget.onLoginError?.call('Login request timed out');
    } catch (e) {
      const error = 'Connection error. Please try again.';
      setState(() => _errorMessage = error);
      widget.onLoginError?.call(e.toString());
    } finally {
      ownedClient?.close();
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  /// Launch [url] externally, surfacing a UI error if the platform reports
  /// it could not be opened (e.g. no handler for the scheme).
  Future<void> _launch(String url, {LaunchMode? mode}) async {
    if (!isAllowedLaunchUrl(url, appSchemes: widget.allowedLinkSchemes)) {
      if (mounted) {
        setState(() => _errorMessage = 'Could not open the link.');
      }
      return;
    }
    bool launched;
    try {
      launched = await launchUrl(
        Uri.parse(url),
        mode: mode ?? LaunchMode.platformDefault,
      );
    } catch (e) {
      launched = false;
    }
    if (!launched && mounted) {
      setState(() => _errorMessage = 'Could not open the link.');
    }
  }

  Future<void> _handleSocialLogin(SocialProvider provider) async {
    String url;
    String state;
    String? codeVerifier;

    try {
      if (provider is BuiltInOAuth2Provider) {
        final result = buildOAuth2Url(provider);
        url = result.url;
        state = result.state;
        codeVerifier = result.codeVerifier;
      } else if (provider is CustomOAuth2Provider) {
        final result = buildCustomOAuth2Url(provider);
        url = result.url;
        state = result.state;
        codeVerifier = result.codeVerifier;
      } else if (provider is OIDCProvider) {
        final result = await buildOIDCUrl(provider, client: widget.httpClient);
        url = result.url;
        state = result.state;
        codeVerifier = result.codeVerifier;
      } else if (provider is SAMLProvider) {
        final result = initiateSAMLLogin(provider);
        url = result.url;
        state = result.relayState;
        codeVerifier = null;
      } else {
        return;
      }
    } catch (e) {
      if (!mounted) return;
      setState(
        () => _errorMessage = 'Unable to start social login. Please try again.',
      );
      widget.onLoginError?.call(e.toString());
      return;
    }

    widget.onSocialLoginInitiated?.call(provider, state, codeVerifier);

    if (widget.onLinkTap != null) {
      widget.onLinkTap!(url);
    } else {
      await _launch(url, mode: LaunchMode.externalApplication);
    }
  }

  void _handleMfaVerify(String code, bool rememberDevice) {
    setState(() => _showMfa = false);
    _handleLogin(mfaCode: code, rememberDevice: rememberDevice);
  }

  Future<void> _handleForgotPassword() async {
    if (widget.forgotPasswordCallback != null) {
      widget.forgotPasswordCallback!();
    } else if (widget.forgotPasswordUrl != null) {
      if (widget.onLinkTap != null) {
        widget.onLinkTap!(widget.forgotPasswordUrl!);
      } else {
        await _launch(widget.forgotPasswordUrl!);
      }
    }
  }

  Future<void> _handleSignUp() async {
    if (widget.signUpCallback != null) {
      widget.signUpCallback!();
    } else if (widget.signUpUrl != null) {
      if (widget.onLinkTap != null) {
        widget.onLinkTap!(widget.signUpUrl!);
      } else {
        await _launch(widget.signUpUrl!);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = widget.colorConfig;

    return Scaffold(
      backgroundColor: colors.pageBackground,
      body: Stack(
        children: [
          // Main content
          Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 420),
                child: _buildCard(colors),
              ),
            ),
          ),

          // MFA Modal
          if (_showMfa)
            MFAModal(
              onVerify: _handleMfaVerify,
              onCancel: () => setState(() => _showMfa = false),
              codeLength: widget.mfaConfig?.codeLength ?? 6,
              allowRememberDevice:
                  widget.mfaConfig?.allowRememberDevice ?? true,
            ),

          // Cookie consent banner
          if (widget.gdprConfig != null &&
              widget.gdprConfig!.enabled &&
              !_cookieConsentNotifier.canInteract)
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: CookieConsentBanner(
                onAcceptAll: _cookieConsentNotifier.acceptAll,
                onAcceptEssential: _cookieConsentNotifier.acceptEssentialOnly,
                consentText: widget.gdprConfig!.consentText,
                privacyPolicyUrl: widget.gdprConfig!.privacyPolicyUrl,
                cookiePolicyUrl: widget.gdprConfig!.cookiePolicyUrl,
                showPreferences: widget.gdprConfig!.showPreferences,
                onLinkTap: widget.onLinkTap,
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildCard(LoginColorConfig colors) {
    return Container(
      padding: const EdgeInsets.all(32),
      decoration: BoxDecoration(
        color: colors.cardBackground,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: colors.cardBorder),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Logo — 300px height on desktop, shrinks responsively on smaller screens
          if (widget.branding.logo != null)
            Center(
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: widget.branding.logoHeight,
                ),
                child: widget.branding.logo,
              ),
            ),

          // App name
          if (widget.branding.logo == null)
            Text(
              widget.branding.appName,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: colors.titleText,
                fontSize: 28,
                fontWeight: FontWeight.bold,
              ),
            ),

          // Tagline
          if (widget.branding.tagline != null) ...[
            const SizedBox(height: 8),
            Text(
              widget.branding.tagline!,
              textAlign: TextAlign.center,
              style: TextStyle(color: colors.subtitleText, fontSize: 14),
            ),
          ],

          const SizedBox(height: 32),

          // Error message
          if (_errorMessage != null) ...[
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: colors.errorBackground,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: colors.errorText.withAlpha(50)),
              ),
              child: Text(
                _errorMessage!,
                style: TextStyle(color: colors.errorText, fontSize: 13),
              ),
            ),
            const SizedBox(height: 16),
          ],

          // Login form
          _buildForm(colors),

          // Passkey sign-in button (when enabled on upstream host)
          if (widget.passkeyEnabled || _discoveredPasskeyEnabled) ...[
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                key: const Key('login_passkey_button'),
                onPressed:
                    widget.onPasskeyLogin ??
                    () => unawaited(_launchPasskeyFlow()),
                icon: const Icon(Icons.key_outlined, size: 18),
                label: const Text('Sign in with Passkey'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: colors.socialButtonText,
                  backgroundColor: colors.socialButtonBackground,
                  side: BorderSide(color: colors.socialButtonBorder),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                  padding: const EdgeInsets.symmetric(vertical: 12),
                ),
              ),
            ),
          ],

          // Social login buttons
          if (widget.socialProviders.isNotEmpty ||
              _discoveredProviders.isNotEmpty)
            SocialLoginButtons(
              providers: widget.socialProviders.isNotEmpty
                  ? widget.socialProviders
                  : _discoveredProviders,
              onProviderTap: _handleSocialLogin,
              buttonBackground: colors.socialButtonBackground,
              buttonBorder: colors.socialButtonBorder,
              buttonText: colors.socialButtonText,
              dividerColor: colors.dividerColor,
              dividerTextColor: colors.subtitleText,
            ),

          // Footer
          if (widget.footer != null)
            widget.footer!
          else
            LoginFooter(
              githubRepo: widget.branding.githubRepo,
              privacyPolicyUrl: widget.gdprConfig?.privacyPolicyUrl,
              onLinkTap: widget.onLinkTap,
            ),
        ],
      ),
    );
  }

  Widget _buildForm(LoginColorConfig colors) {
    final canInteract = _cookieConsentNotifier.canInteract;

    return AbsorbPointer(
      absorbing: !canInteract,
      child: Opacity(
        opacity: canInteract ? 1.0 : 0.5,
        child: Form(
          key: _formKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Email field
              Text(
                'Email',
                style: TextStyle(
                  color: colors.labelText,
                  fontSize: 14,
                  fontWeight: FontWeight.w500,
                ),
              ),
              const SizedBox(height: 6),
              TextFormField(
                controller: _emailController,
                keyboardType: TextInputType.emailAddress,
                style: TextStyle(color: colors.inputText),
                decoration: _inputDecoration(
                  colors,
                  hintText: 'Enter your email',
                ),
                validator: (v) {
                  if (v == null || v.trim().isEmpty) {
                    return 'Email is required';
                  }
                  if (!RegExp(
                    r'^[^\s@]+@[^\s@]+\.[^\s@]+$',
                  ).hasMatch(v.trim())) {
                    return 'Please enter a valid email';
                  }
                  return null;
                },
              ),
              const SizedBox(height: 16),

              // Password field
              Text(
                'Password',
                style: TextStyle(
                  color: colors.labelText,
                  fontSize: 14,
                  fontWeight: FontWeight.w500,
                ),
              ),
              const SizedBox(height: 6),
              TextFormField(
                controller: _passwordController,
                obscureText: true,
                style: TextStyle(color: colors.inputText),
                decoration: _inputDecoration(
                  colors,
                  hintText: 'Enter your password',
                ),
                validator: (v) {
                  if (v == null || v.isEmpty) {
                    return 'Password is required';
                  }
                  return null;
                },
              ),
              const SizedBox(height: 12),

              // Remember Me + Forgot Password row
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  if (widget.showRememberMe)
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        SizedBox(
                          width: 20,
                          height: 20,
                          child: Checkbox(
                            value: _rememberMe,
                            activeColor: colors.checkboxActive,
                            checkColor: colors.primaryButtonText,
                            onChanged: (v) =>
                                setState(() => _rememberMe = v ?? false),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          'Remember me',
                          style: TextStyle(
                            color: colors.subtitleText,
                            fontSize: 13,
                          ),
                        ),
                      ],
                    ),
                  if (widget.forgotPasswordUrl != null ||
                      widget.forgotPasswordCallback != null)
                    GestureDetector(
                      onTap: _handleForgotPassword,
                      child: Text(
                        'Forgot password?',
                        style: TextStyle(color: colors.linkText, fontSize: 13),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 20),

              // CAPTCHA
              if (widget.captchaConfig?.enabled == true &&
                  _captchaNotifier.showCaptcha) ...[
                CaptchaWidget(
                  challengeUrl: widget.captchaConfig!.challengeUrl,
                  onVerified: _captchaNotifier.setCaptchaToken,
                  backgroundColor: colors.captchaBackground,
                  borderColor: colors.inputBorder,
                  textColor: colors.labelText,
                  accentColor: colors.primaryButton,
                ),
                const SizedBox(height: 16),
              ],

              // Submit button
              ElevatedButton(
                onPressed: _isSubmitting ? null : () => _handleLogin(),
                style: ElevatedButton.styleFrom(
                  backgroundColor: colors.primaryButton,
                  foregroundColor: colors.primaryButtonText,
                  disabledBackgroundColor: ElderColors.slate600,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  minimumSize: const Size(double.infinity, 48),
                ),
                child: _isSubmitting
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: ElderColors.slate300,
                        ),
                      )
                    : const Text(
                        'Sign In',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
              ),

              // Sign up link
              if (widget.signUpUrl != null ||
                  widget.signUpCallback != null) ...[
                const SizedBox(height: 16),
                Center(
                  child: GestureDetector(
                    onTap: _handleSignUp,
                    child: RichText(
                      text: TextSpan(
                        text: "Don't have an account? ",
                        style: TextStyle(
                          color: colors.subtitleText,
                          fontSize: 13,
                        ),
                        children: [
                          TextSpan(
                            text: 'Sign up',
                            style: TextStyle(
                              color: colors.linkText,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  InputDecoration _inputDecoration(
    LoginColorConfig colors, {
    String? hintText,
  }) {
    return InputDecoration(
      hintText: hintText,
      hintStyle: TextStyle(color: colors.inputPlaceholder),
      filled: true,
      fillColor: colors.inputBackground,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(8),
        borderSide: BorderSide(color: colors.inputBorder),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(8),
        borderSide: BorderSide(color: colors.inputBorder),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(8),
        borderSide: BorderSide(color: colors.inputFocusBorder, width: 2),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(8),
        borderSide: BorderSide(color: colors.errorText),
      ),
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
    );
  }
}
