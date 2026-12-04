import 'package:go_router/go_router.dart';
import 'auth_state.dart';

/// Routes unauthenticated users to login and authenticated users away from it.
/// For use with [GoRouter.redirect]. Returns the redirect path or null to
/// proceed normally.
///
/// - If [state] is [Unknown] (startup session load still in flight) → return
///   `null` so startup finishes without login flicker or losing deep links
/// - If unauthenticated/expired and accessing a protected route (not
///   [loginPath] and not matching [publicPaths]) → redirect to [loginPath]
/// - If authenticated and accessing [loginPath] → redirect to [homePath]
/// - Otherwise, allow the navigation to proceed (`null`)
String? authRedirect(
  AuthState state,
  GoRouterState routeState, {
  required String loginPath,
  required String homePath,
  Set<String> publicPaths = const <String>{},
}) {
  if (state is Unknown) {
    // Wait for initial session load so startup doesn't flicker to login or
    // drop an incoming deep link.
    return null;
  }

  final currentPath = routeState.uri.path;
  final isAuthenticated = state is Authenticated;
  final isLoggingIn = currentPath == loginPath;

  if (!isAuthenticated &&
      !isLoggingIn &&
      !_isPublicPath(currentPath, publicPaths)) {
    // Unauthenticated and not on login or an exempted public route → login.
    return loginPath;
  }

  if (isAuthenticated && isLoggingIn) {
    // Authenticated and on login → go to home.
    return homePath;
  }

  return null; // Proceed normally.
}

bool _isPublicPath(String currentPath, Set<String> publicPaths) {
  for (final rawPublic in publicPaths) {
    if (rawPublic.isEmpty) continue;
    final trimmed = rawPublic.replaceFirst(RegExp(r'/+$'), '');
    if (trimmed.isEmpty) {
      // Root path '/' matches exact '/' only so it doesn't exempt every route.
      if (currentPath == '/') return true;
      continue;
    }
    if (currentPath == trimmed || currentPath.startsWith('$trimmed/')) {
      return true;
    }
  }
  return false;
}
