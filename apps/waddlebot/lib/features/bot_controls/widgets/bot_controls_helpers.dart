import 'package:flutter/material.dart';
import 'package:penguin_core/penguin_core.dart';
import 'package:penguin_ui/penguin_ui.dart';

/// Displays a [SnackBar] with [message], styled as an error when [isError] is
/// `true`.
void showBotControlsSnackBar(
  BuildContext context,
  String message, {
  bool isError = false,
}) {
  if (!context.mounted) {
    return;
  }
  final messenger = ScaffoldMessenger.maybeOf(context);
  if (messenger == null) {
    return;
  }
  final colorScheme = Theme.of(context).colorScheme;
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text(
          message,
          style: isError ? TextStyle(color: colorScheme.onError) : null,
        ),
        backgroundColor: isError ? colorScheme.error : null,
      ),
    );
}

/// Returns a user-safe failure message for [failure].
String failureMessage(Failure failure) => ErrorView.messageForFailure(failure);

/// Returns `true` when [failure] indicates AI Chatter is unavailable (`503` or
/// `AI_CHATTER_UNAVAILABLE`).
bool isAiChatterUnavailable(Object failure) {
  return failure is ServerFailure &&
      (failure.statusCode == 503 ||
          failure.message.contains('AI_CHATTER_UNAVAILABLE'));
}

/// Ensures [currentValue] is present in [options] so dropdowns never assert on
/// unexpected server values.
List<String> normalizedDropdownOptions(
  List<String> options,
  String currentValue,
) {
  if (options.contains(currentValue)) {
    return options;
  }
  return [currentValue, ...options];
}
