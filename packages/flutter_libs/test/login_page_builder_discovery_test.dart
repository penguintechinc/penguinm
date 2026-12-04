import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_libs/flutter_libs.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  testWidgets(
    'LoginPageBuilder discovers passkey, social OAuth2, and SSO options',
    (tester) async {
      final client = MockClient((request) async {
        if (request.url.path == '/api/v1/auth/providers') {
          return http.Response(
            jsonEncode({
              'success': true,
              'passkey': true,
              'providers': [
                {'id': 'google', 'enabled': true},
                {'id': 'discord', 'enabled': true},
                {'id': 'disabled_one', 'enabled': false},
              ],
            }),
            200,
          );
        }
        if (request.url.path == '/api/v1/auth/sso/options') {
          return http.Response(
            jsonEncode({
              'success': true,
              'options': [
                {'publicId': 'okta-1', 'type': 'oidc', 'name': 'Okta SSO'},
              ],
            }),
            200,
          );
        }
        return http.Response('{}', 404);
      });

      await tester.pumpWidget(
        MaterialApp(
          home: LoginPageBuilder(
            apiConfig: LoginApiConfig(
              loginUrl: 'https://app.waddles.app/api/v1/auth/login',
            ),
            branding: const BrandingConfig(appName: 'Waddles'),
            httpClient: client,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('login_passkey_button')), findsOneWidget);
      expect(find.text('Sign in with Passkey'), findsOneWidget);
      expect(find.text('Google'), findsOneWidget);
      expect(find.text('Discord'), findsOneWidget);
      expect(find.text('Okta SSO'), findsOneWidget);
      expect(find.text('disabled_one'), findsNothing);
    },
  );
}
