import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:penguin_core/penguin_core.dart';

/// Configuration and health status returned by the AI research config
/// endpoint, indicating available models, enabled modules, and Ollama state.
@immutable
class AiResearchConfig {
  /// Creates an AI research configuration snapshot.
  const AiResearchConfig({
    this.defaultModel,
    this.availableModels = const <String>[],
    this.mcpToolCount = 0,
    this.enabledModules = const <String>[],
    this.maxSteps = 5,
    required this.ollamaReachable,
    this.ollamaError,
  });

  /// Parses an [AiResearchConfig] from a JSON object returned by the config
  /// endpoint, supporting both snake_case and camelCase field names.
  factory AiResearchConfig.fromJson(Map<String, Object?> json) {
    final ollamaReachable = _requireBool(
      json,
      'ollama_reachable',
      altKey: 'ollamaReachable',
    );
    final defaultModel = _optionalNonEmptyString(
      json,
      'default_model',
      altKey: 'defaultModel',
    );
    final availableModels = _optionalStringList(
      json,
      'available_models',
      altKey: 'availableModels',
    );
    final mcpToolCount = _optionalInt(
      json,
      'mcp_tool_count',
      altKey: 'mcpToolCount',
      defaultValue: 0,
    );
    final enabledModules = _optionalStringList(
      json,
      'enabled_modules',
      altKey: 'enabledModules',
    );
    final maxSteps = _optionalInt(
      json,
      'max_steps',
      altKey: 'maxSteps',
      defaultValue: 5,
    );
    final ollamaError = _optionalString(
      json,
      'ollama_error',
      altKey: 'ollamaError',
    );

    return AiResearchConfig(
      defaultModel: defaultModel,
      availableModels: availableModels,
      mcpToolCount: mcpToolCount,
      enabledModules: enabledModules,
      maxSteps: maxSteps,
      ollamaReachable: ollamaReachable,
      ollamaError: ollamaError,
    );
  }

  /// Default LLM model identifier selected when no explicit model is chosen.
  final String? defaultModel;

  /// List of model identifiers the backend can route research queries to.
  final List<String> availableModels;

  /// Number of MCP tools currently registered on the backend.
  final int mcpToolCount;

  /// Product modules enabled for tool-assisted research.
  final List<String> enabledModules;

  /// Maximum reasoning/tool-call steps allowed per research request.
  final int maxSteps;

  /// Whether the backend can currently reach the Ollama inference server.
  final bool ollamaReachable;

  /// Diagnostic error message reported when [ollamaReachable] is `false`.
  final String? ollamaError;

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        other is AiResearchConfig &&
            other.defaultModel == defaultModel &&
            listEquals(other.availableModels, availableModels) &&
            other.mcpToolCount == mcpToolCount &&
            listEquals(other.enabledModules, enabledModules) &&
            other.maxSteps == maxSteps &&
            other.ollamaReachable == ollamaReachable &&
            other.ollamaError == ollamaError;
  }

  @override
  int get hashCode => Object.hash(
    defaultModel,
    Object.hashAll(availableModels),
    mcpToolCount,
    Object.hashAll(enabledModules),
    maxSteps,
    ollamaReachable,
    ollamaError,
  );
}

/// A single MCP tool execution step recorded during an AI research query.
@immutable
class AiToolStep {
  /// Creates an AI tool execution step record.
  const AiToolStep({
    required this.step,
    required this.tool,
    this.endpoint,
    this.arguments = const <String, Object?>{},
    required this.status,
    this.resultPreview,
    this.error,
  });

  /// Parses an [AiToolStep] from a JSON object in a research response.
  factory AiToolStep.fromJson(Map<String, Object?> json) {
    final step = _requireInt(json, 'step');
    final tool = _requireNonEmptyString(json, 'tool');
    final endpoint = _optionalString(json, 'endpoint');
    final arguments = _optionalMap(json, 'arguments');
    final error = _optionalString(json, 'error');
    final rawStatus = _optionalString(json, 'status');
    final status =
        rawStatus ?? (error != null && error.isNotEmpty ? 'error' : 'ok');
    final resultPreview = _optionalString(
      json,
      'result_preview',
      altKey: 'resultPreview',
    );

    return AiToolStep(
      step: step,
      tool: tool,
      endpoint: endpoint,
      arguments: arguments,
      status: status,
      resultPreview: resultPreview,
      error: error,
    );
  }

  /// One-based step sequence index within the research run.
  final int step;

  /// Name of the MCP tool invoked at this step.
  final String tool;

  /// Optional backend API endpoint or URI queried by the tool.
  final String? endpoint;

  /// Structured arguments passed to [tool].
  final Map<String, Object?> arguments;

  /// Execution status reported by the backend (e.g. `ok` or `error`).
  final String status;

  /// Short preview of the tool output when the step succeeded.
  final String? resultPreview;

  /// Error description when the tool invocation failed.
  final String? error;

  /// True when this step failed according to [error] or [status].
  bool get isError {
    final normalized = status.trim().toLowerCase();
    return (error != null && error!.isNotEmpty) ||
        normalized == 'error' ||
        normalized == 'failed';
  }

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        other is AiToolStep &&
            other.step == step &&
            other.tool == tool &&
            other.endpoint == endpoint &&
            mapEquals(other.arguments, arguments) &&
            other.status == status &&
            other.resultPreview == resultPreview &&
            other.error == error;
  }

  @override
  int get hashCode => Object.hash(
    step,
    tool,
    endpoint,
    Object.hashAll(
      arguments.entries.map((entry) => Object.hash(entry.key, entry.value)),
    ),
    status,
    resultPreview,
    error,
  );
}

/// A resource citation referenced in an AI research answer.
@immutable
class AiCitation {
  /// Creates a resource citation linking an answer claim to a backend item.
  const AiCitation({
    required this.resourceType,
    required this.id,
    required this.name,
    this.url,
  });

  /// Parses an [AiCitation] from JSON, normalizing integer or string IDs to
  /// a [String].
  factory AiCitation.fromJson(Map<String, Object?> json) {
    final resourceType = _requireNonEmptyString(
      json,
      'resource_type',
      altKey: 'resourceType',
    );
    final rawId = json['id'];
    final String id;
    if (rawId is int) {
      id = rawId.toString();
    } else if (rawId is String && rawId.trim().isNotEmpty) {
      id = rawId;
    } else {
      throw const FormatException('Missing or invalid citation id');
    }
    final name = _requireNonEmptyString(json, 'name');
    final url = _optionalString(json, 'url');

    return AiCitation(resourceType: resourceType, id: id, name: name, url: url);
  }

  /// Resource category identifier (e.g. `device`, `incident`, `user`).
  final String resourceType;

  /// Resource identifier normalized as a string.
  final String id;

  /// Human-readable display name for the cited resource.
  final String name;

  /// Optional web or deep-link URL for opening the cited resource.
  final String? url;

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        other is AiCitation &&
            other.resourceType == resourceType &&
            other.id == id &&
            other.name == name &&
            other.url == url;
  }

  @override
  int get hashCode => Object.hash(resourceType, id, name, url);
}

/// Complete response payload from an AI research query, including synthesized
/// answer text, executed tool steps, and resource citations.
@immutable
class AiResearchResponse {
  /// Creates an AI research response.
  const AiResearchResponse({
    required this.answer,
    this.model = '',
    this.steps = const <AiToolStep>[],
    this.citations = const <AiCitation>[],
    this.toolCount = 0,
    this.enabledModules = const <String>[],
  });

  /// Parses an [AiResearchResponse] from JSON returned by the research
  /// endpoint.
  factory AiResearchResponse.fromJson(Map<String, Object?> json) {
    final answer = _requireString(json, 'answer');
    final model = _optionalString(json, 'model') ?? '';
    final steps = _parseObjectList<AiToolStep>(
      json['steps'],
      'steps',
      AiToolStep.fromJson,
    );
    final citations = _parseObjectList<AiCitation>(
      json['citations'],
      'citations',
      AiCitation.fromJson,
    );
    final toolCount = _optionalInt(
      json,
      'tool_count',
      altKey: 'toolCount',
      defaultValue: 0,
    );
    final enabledModules = _optionalStringList(
      json,
      'enabled_modules',
      altKey: 'enabledModules',
    );

    return AiResearchResponse(
      answer: answer,
      model: model,
      steps: steps,
      citations: citations,
      toolCount: toolCount,
      enabledModules: enabledModules,
    );
  }

  /// Final synthesized natural-language answer returned by the model.
  final String answer;

  /// Identifier of the model that produced [answer].
  final String model;

  /// Ordered trace of MCP tool calls executed while researching the query.
  final List<AiToolStep> steps;

  /// Cited resources extracted from tool outputs.
  final List<AiCitation> citations;

  /// Number of MCP tools available during this request.
  final int toolCount;

  /// Modules enabled during this research request.
  final List<String> enabledModules;

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        other is AiResearchResponse &&
            other.answer == answer &&
            other.model == model &&
            listEquals(other.steps, steps) &&
            listEquals(other.citations, citations) &&
            other.toolCount == toolCount &&
            listEquals(other.enabledModules, enabledModules);
  }

  @override
  int get hashCode => Object.hash(
    answer,
    model,
    Object.hashAll(steps),
    Object.hashAll(citations),
    toolCount,
    Object.hashAll(enabledModules),
  );
}

/// A single message in an AI copilot conversation (`user` or `assistant`).
@immutable
class AiChatMessage {
  /// Role constant for user-authored prompts.
  static const String roleUser = 'user';

  /// Role constant for assistant-generated responses.
  static const String roleAssistant = 'assistant';

  /// Creates an AI chat message; [role] must be `'user'` or `'assistant'`.
  const AiChatMessage({
    required this.role,
    required this.content,
    this.model,
    this.steps = const <AiToolStep>[],
    this.citations = const <AiCitation>[],
    this.timestamp,
    this.errorMessage,
  }) : assert(
         role == roleUser || role == roleAssistant,
         'AiChatMessage.role must be "user" or "assistant"',
       );

  /// Parses an [AiChatMessage] from a JSON object.
  factory AiChatMessage.fromJson(Map<String, Object?> json) {
    final role = _requireNonEmptyString(json, 'role');
    if (role != roleUser && role != roleAssistant) {
      throw FormatException('Invalid chat message role: $role');
    }
    final content = _optionalString(json, 'content') ?? '';
    final model = _optionalString(json, 'model');
    final steps = _parseObjectList<AiToolStep>(
      json['steps'],
      'steps',
      AiToolStep.fromJson,
    );
    final citations = _parseObjectList<AiCitation>(
      json['citations'],
      'citations',
      AiCitation.fromJson,
    );
    final rawTimestamp = _optionalString(json, 'timestamp');
    DateTime? timestamp;
    if (rawTimestamp != null && rawTimestamp.isNotEmpty) {
      timestamp = DateTime.tryParse(rawTimestamp);
      if (timestamp == null) {
        throw FormatException('Invalid message timestamp: $rawTimestamp');
      }
    }
    final errorMessage = _optionalString(
      json,
      'error_message',
      altKey: 'errorMessage',
    );

    return AiChatMessage(
      role: role,
      content: content,
      model: model,
      steps: steps,
      citations: citations,
      timestamp: timestamp,
      errorMessage: errorMessage,
    );
  }

  /// Speaker role: `'user'` or `'assistant'`.
  final String role;

  /// Plain-text message body.
  final String content;

  /// Optional model identifier that generated an assistant message.
  final String? model;

  /// Tool execution steps associated with an assistant turn.
  final List<AiToolStep> steps;

  /// Resource citations associated with an assistant turn.
  final List<AiCitation> citations;

  /// Optional UTC/local timestamp when this message was created.
  final DateTime? timestamp;

  /// Error description attached when the turn failed to complete.
  final String? errorMessage;

  /// True when this message was authored by the user.
  bool get isUser => role == roleUser;

  /// True when this message was authored by the assistant.
  bool get isAssistant => role == roleAssistant;

  /// True when this message carries a non-empty [errorMessage].
  bool get hasError => errorMessage != null && errorMessage!.isNotEmpty;

  /// Serializes this message to the minimal `{role, content}` history item
  /// expected by the research endpoint.
  Map<String, Object?> toHistoryJson() => <String, Object?>{
    'role': role,
    'content': content,
  };

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        other is AiChatMessage &&
            other.role == role &&
            other.content == content &&
            other.model == model &&
            listEquals(other.steps, steps) &&
            listEquals(other.citations, citations) &&
            other.timestamp == timestamp &&
            other.errorMessage == errorMessage;
  }

  @override
  int get hashCode => Object.hash(
    role,
    content,
    model,
    Object.hashAll(steps),
    Object.hashAll(citations),
    timestamp,
    errorMessage,
  );
}

/// Quick-prompt preset chip configuration shown in [AiCopilotView].
@immutable
class AiPromptPreset {
  /// Creates a quick-prompt preset with display [label], submitted [prompt],
  /// and optional leading [icon].
  const AiPromptPreset({required this.label, required this.prompt, this.icon});

  /// Short chip label displayed in the UI.
  final String label;

  /// Full prompt string submitted when the preset is tapped.
  final String prompt;

  /// Optional leading icon shown on the preset chip.
  final IconData? icon;

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        other is AiPromptPreset &&
            other.label == label &&
            other.prompt == prompt &&
            other.icon == icon;
  }

  @override
  int get hashCode => Object.hash(label, prompt, icon);
}

/// Incremental event emitted while streaming an AI research run over SSE.
sealed class AiResearchStreamEvent {
  /// Base const constructor for [AiResearchStreamEvent] subclasses.
  const AiResearchStreamEvent();
}

/// Live progress message emitted while connecting to MCP, thinking, or
/// calling a tool during a streamed AI research run.
@immutable
final class AiResearchStatusEvent extends AiResearchStreamEvent {
  /// Creates a status update with progress [message] and optional [step] index.
  const AiResearchStatusEvent({required this.message, this.step = 0});

  /// Human-readable status text shown while work is in progress.
  final String message;

  /// Associated 0-based or 1-based step counter reported by the backend.
  final int step;

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        other is AiResearchStatusEvent &&
            other.message == message &&
            other.step == step;
  }

  @override
  int get hashCode => Object.hash(message, step);
}

/// Incremental MCP tool step emitted as soon as the tool call finishes.
@immutable
final class AiResearchStepEvent extends AiResearchStreamEvent {
  /// Creates a tool-step event wrapping the completed [step].
  const AiResearchStepEvent(this.step);

  /// Completed MCP tool step record.
  final AiToolStep step;

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        other is AiResearchStepEvent && other.step == step;
  }

  @override
  int get hashCode => step.hashCode;
}

/// Partial answer text chunk streamed incrementally from the assistant.
@immutable
final class AiResearchTokenEvent extends AiResearchStreamEvent {
  /// Creates a token delta event carrying partial text [delta].
  const AiResearchTokenEvent(this.delta);

  /// Incremental text appended to the streamed assistant answer.
  final String delta;

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        other is AiResearchTokenEvent && other.delta == delta;
  }

  @override
  int get hashCode => delta.hashCode;
}

/// Terminal completion event delivering the full [AiResearchResponse].
@immutable
final class AiResearchDoneEvent extends AiResearchStreamEvent {
  /// Creates a completion event carrying the finalized [response].
  const AiResearchDoneEvent(this.response);

  /// Final research response payload with answer, steps, and citations.
  final AiResearchResponse response;

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        other is AiResearchDoneEvent && other.response == response;
  }

  @override
  int get hashCode => response.hashCode;
}

/// Terminal failure event emitted when a streamed research run errors out.
@immutable
final class AiResearchErrorEvent extends AiResearchStreamEvent {
  /// Creates a terminal error event wrapping [failure].
  const AiResearchErrorEvent(this.failure);

  /// Typed failure explaining why the streamed research run did not finish.
  final Failure failure;

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        other is AiResearchErrorEvent && other.failure == failure;
  }

  @override
  int get hashCode => failure.hashCode;
}

Object? _lookup(Map<String, Object?> json, String key, {String? altKey}) {
  if (json.containsKey(key)) {
    return json[key];
  }
  if (altKey != null && json.containsKey(altKey)) {
    return json[altKey];
  }
  return null;
}

bool _requireBool(Map<String, Object?> json, String key, {String? altKey}) {
  final value = _lookup(json, key, altKey: altKey);
  if (value is bool) {
    return value;
  }
  throw FormatException('Missing or invalid boolean field: $key');
}

int _requireInt(Map<String, Object?> json, String key) {
  final value = json[key];
  if (value is int) {
    return value;
  }
  throw FormatException('Missing or invalid integer field: $key');
}

int _optionalInt(
  Map<String, Object?> json,
  String key, {
  String? altKey,
  required int defaultValue,
}) {
  final value = _lookup(json, key, altKey: altKey);
  if (value == null) {
    return defaultValue;
  }
  if (value is int) {
    return value;
  }
  throw FormatException('Invalid integer field: $key');
}

String _requireString(Map<String, Object?> json, String key) {
  final value = json[key];
  if (value is String) {
    return value;
  }
  throw FormatException('Missing or invalid string field: $key');
}

String _requireNonEmptyString(
  Map<String, Object?> json,
  String key, {
  String? altKey,
}) {
  final value = _lookup(json, key, altKey: altKey);
  if (value is String && value.trim().isNotEmpty) {
    return value;
  }
  throw FormatException('Missing or invalid non-empty string field: $key');
}

String? _optionalString(
  Map<String, Object?> json,
  String key, {
  String? altKey,
}) {
  final value = _lookup(json, key, altKey: altKey);
  if (value == null) {
    return null;
  }
  if (value is String) {
    return value;
  }
  throw FormatException('Invalid string field: $key');
}

String? _optionalNonEmptyString(
  Map<String, Object?> json,
  String key, {
  String? altKey,
}) {
  final value = _optionalString(json, key, altKey: altKey);
  if (value == null) {
    return null;
  }
  final trimmed = value.trim();
  return trimmed.isEmpty ? null : trimmed;
}

List<String> _optionalStringList(
  Map<String, Object?> json,
  String key, {
  String? altKey,
}) {
  final value = _lookup(json, key, altKey: altKey);
  if (value == null) {
    return const <String>[];
  }
  if (value is! List<Object?>) {
    throw FormatException('Invalid string list field: $key');
  }
  final items = <String>[];
  for (var i = 0; i < value.length; i++) {
    final element = value[i];
    if (element is! String) {
      throw FormatException('Expected string at $key[$i]');
    }
    items.add(element);
  }
  return List<String>.unmodifiable(items);
}

Map<String, Object?> _optionalMap(Map<String, Object?> json, String key) {
  final value = json[key];
  if (value == null) {
    return const <String, Object?>{};
  }
  return _asStringMap(value, key);
}

Map<String, Object?> _asStringMap(Object? raw, String field) {
  if (raw is Map<String, Object?>) {
    return Map<String, Object?>.unmodifiable(raw);
  }
  if (raw is Map<Object?, Object?>) {
    final typed = <String, Object?>{};
    for (final entry in raw.entries) {
      final key = entry.key;
      if (key is! String) {
        throw FormatException('Expected string keys in $field');
      }
      typed[key] = entry.value;
    }
    return Map<String, Object?>.unmodifiable(typed);
  }
  throw FormatException('Expected JSON object for $field');
}

List<T> _parseObjectList<T>(
  Object? raw,
  String field,
  T Function(Map<String, Object?>) fromJson,
) {
  if (raw == null) {
    return List<T>.empty();
  }
  if (raw is! List<Object?>) {
    throw FormatException('Invalid list field: $field');
  }
  final items = <T>[];
  for (var i = 0; i < raw.length; i++) {
    items.add(fromJson(_asStringMap(raw[i], '$field[$i]')));
  }
  return List<T>.unmodifiable(items);
}
