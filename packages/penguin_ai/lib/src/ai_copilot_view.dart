import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:penguin_core/penguin_core.dart';
import 'package:penguin_ui/penguin_ui.dart';

import 'ai_research_client.dart';
import 'models.dart';
import 'providers.dart';

/// Interactive AI copilot conversation view backed by [AiResearchClient].
///
/// Loads availability and model metadata on mount, displays loud error/offline
/// banners when Ollama or the backend is unreachable, supports model selection,
/// quick-prompt presets, collapsible tool-execution steps, tappable citations,
/// and copyable assistant responses.
class AiCopilotView extends ConsumerStatefulWidget {
  /// Creates an AI copilot view.
  ///
  /// Uses [client] when supplied, otherwise resolves [aiResearchClientProvider]
  /// from Riverpod. When [initialQuery] is non-empty, pre-fills the composer
  /// and automatically submits it on ready unless [autoSubmitInitialQuery] is
  /// `false`.
  const AiCopilotView({
    super.key,
    this.client,
    this.initialQuery,
    this.autoSubmitInitialQuery = true,
    this.presets = const <AiPromptPreset>[],
    this.onCitationTap,
    this.title = 'AI Copilot',
    this.showAppBar = true,
  });

  /// Optional explicit research client; falls back to
  /// [aiResearchClientProvider] when omitted.
  final AiResearchClient? client;

  /// Optional initial prompt to pre-fill (and auto-submit when
  /// [autoSubmitInitialQuery] is `true`).
  final String? initialQuery;

  /// Whether a non-empty [initialQuery] is submitted automatically once the
  /// backend reports `ollamaReachable == true`.
  final bool autoSubmitInitialQuery;

  /// Quick-prompt preset chips displayed for one-tap submission.
  final List<AiPromptPreset> presets;

  /// Callback invoked when the user taps a citation chip on an assistant turn.
  final ValueChanged<AiCitation>? onCitationTap;

  /// Title shown in the view's app bar when [showAppBar] is `true`.
  final String title;

  /// Whether to render a top [AppBar] with [title] and refresh button.
  final bool showAppBar;

  @override
  ConsumerState<AiCopilotView> createState() => _AiCopilotViewState();
}

class _AiCopilotViewState extends ConsumerState<AiCopilotView> {
  final TextEditingController _textController = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  final List<AiChatMessage> _messages = <AiChatMessage>[];

  AiResearchConfig? _config;
  Failure? _configFailure;
  bool _isLoadingConfig = true;
  bool _isSending = false;
  String? _selectedModel;
  String? _pendingInitialQuery;
  StreamSubscription<AiResearchStreamEvent>? _activeSubscription;
  Completer<void>? _activeCompleter;
  String? _streamStatusMessage;
  final List<AiToolStep> _streamingSteps = <AiToolStep>[];
  final StringBuffer _streamingAnswer = StringBuffer();

  AiResearchClient get _client =>
      widget.client ?? ref.read(aiResearchClientProvider);

  bool get _canSend =>
      !_isLoadingConfig &&
      _configFailure == null &&
      (_config?.ollamaReachable ?? false);

  @override
  void initState() {
    super.initState();
    final initial = widget.initialQuery?.trim();
    if (initial != null && initial.isNotEmpty) {
      _textController.text = initial;
      if (widget.autoSubmitInitialQuery) {
        _pendingInitialQuery = initial;
      }
    }
    unawaited(_loadConfig());
  }

  @override
  void didUpdateWidget(covariant AiCopilotView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.client != oldWidget.client) {
      _cancelActiveStream(updateState: _isSending);
      unawaited(_loadConfig());
    }
    if (widget.initialQuery != oldWidget.initialQuery) {
      final updated = widget.initialQuery?.trim();
      if (updated != null && updated.isNotEmpty) {
        _textController.text = updated;
        if (widget.autoSubmitInitialQuery) {
          if (_isLoadingConfig) {
            _pendingInitialQuery = updated;
          } else if (_canSend && !_isSending) {
            _pendingInitialQuery = null;
            unawaited(_submitQuery(updated));
          }
        }
      }
    }
  }

  @override
  void dispose() {
    _cancelActiveStream();
    _textController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _loadConfig() async {
    setState(() {
      _isLoadingConfig = true;
      _configFailure = null;
    });

    final result = await _client.fetchConfig();
    if (!mounted) {
      return;
    }

    String? queryToAutoSubmit;
    setState(() {
      _isLoadingConfig = false;
      result.fold(
        (config) {
          _config = config;
          _configFailure = null;
          _selectedModel = _resolveInitialModel(config, _selectedModel);
          if (config.ollamaReachable && _pendingInitialQuery != null) {
            queryToAutoSubmit = _pendingInitialQuery;
          }
          _pendingInitialQuery = null;
        },
        (failure) {
          _configFailure = failure;
          _pendingInitialQuery = null;
        },
      );
    });

    if (queryToAutoSubmit != null && !_isSending) {
      await _submitQuery(queryToAutoSubmit!);
    }
  }

  String? _resolveInitialModel(AiResearchConfig config, String? current) {
    if (config.availableModels.isEmpty) {
      return config.defaultModel;
    }
    if (current != null && config.availableModels.contains(current)) {
      return current;
    }
    final preferred = config.defaultModel;
    if (preferred != null && config.availableModels.contains(preferred)) {
      return preferred;
    }
    return config.availableModels.first;
  }

  void _handleSubmit() {
    if (!_canSend || _isSending) {
      return;
    }
    final query = _textController.text.trim();
    if (query.isEmpty) {
      return;
    }
    unawaited(_submitQuery(query));
  }

  void _cancelActiveStream({bool updateState = false}) {
    final sub = _activeSubscription;
    _activeSubscription = null;
    if (sub != null) {
      unawaited(sub.cancel());
    }
    final completer = _activeCompleter;
    _activeCompleter = null;
    if (completer != null && !completer.isCompleted) {
      completer.complete();
    }
    _streamStatusMessage = null;
    _streamingSteps.clear();
    _streamingAnswer.clear();
    if (updateState && mounted) {
      setState(() {
        _isSending = false;
      });
    }
  }

  Future<void> _submitQuery(String rawQuery) {
    final query = rawQuery.trim();
    if (query.isEmpty || !_canSend || _isSending) {
      return Future<void>.value();
    }

    final historySnapshot = List<AiChatMessage>.unmodifiable(_messages);
    final completer = Completer<void>();
    _activeCompleter = completer;

    _textController.clear();
    setState(() {
      _isSending = true;
      _streamStatusMessage = null;
      _streamingSteps.clear();
      _streamingAnswer.clear();
      _messages.add(
        AiChatMessage(
          role: AiChatMessage.roleUser,
          content: query,
          timestamp: DateTime.now().toUtc(),
        ),
      );
    });
    _scrollToBottom();

    final stream = _client.researchStream(
      query: query,
      model: _selectedModel,
      history: historySnapshot,
      maxSteps: _config?.maxSteps,
    );
    _activeSubscription = stream.listen(
      (event) => _handleStreamEvent(event, completer),
      onError: (Object error, StackTrace st) {
        _finishStreamWithFailure(UnknownFailure(error, st), completer);
      },
      onDone: () => _handleStreamClosed(completer),
      cancelOnError: true,
    );

    return completer.future;
  }

  void _handleStreamEvent(
    AiResearchStreamEvent event,
    Completer<void> completer,
  ) {
    switch (event) {
      case AiResearchStatusEvent(:final message):
        if (!mounted) {
          return;
        }
        setState(() {
          _streamStatusMessage = message;
        });
        _scrollToBottom();
      case AiResearchStepEvent(:final step):
        if (!mounted) {
          return;
        }
        setState(() {
          _streamingSteps.add(step);
        });
        _scrollToBottom();
      case AiResearchTokenEvent(:final delta):
        if (!mounted) {
          return;
        }
        setState(() {
          _streamingAnswer.write(delta);
        });
        _scrollToBottom();
      case AiResearchDoneEvent(:final response):
        final sub = _activeSubscription;
        _activeSubscription = null;
        if (sub != null) {
          unawaited(sub.cancel());
        }
        if (mounted) {
          final resolvedContent = response.answer.isNotEmpty
              ? response.answer
              : _streamingAnswer.toString().trim();
          final resolvedSteps = response.steps.isNotEmpty
              ? response.steps
              : List<AiToolStep>.of(_streamingSteps);
          setState(() {
            _isSending = false;
            _streamStatusMessage = null;
            _streamingSteps.clear();
            _streamingAnswer.clear();
            _messages.add(
              AiChatMessage(
                role: AiChatMessage.roleAssistant,
                content: resolvedContent,
                model: response.model.isNotEmpty
                    ? response.model
                    : _selectedModel,
                steps: resolvedSteps,
                citations: response.citations,
                timestamp: DateTime.now().toUtc(),
              ),
            );
          });
          _scrollToBottom();
        }
        if (identical(_activeCompleter, completer)) {
          _activeCompleter = null;
        }
        if (!completer.isCompleted) {
          completer.complete();
        }
      case AiResearchErrorEvent(:final failure):
        _finishStreamWithFailure(failure, completer);
    }
  }

  void _finishStreamWithFailure(Failure failure, Completer<void> completer) {
    final sub = _activeSubscription;
    _activeSubscription = null;
    if (sub != null) {
      unawaited(sub.cancel());
    }
    if (mounted) {
      final completedSteps = List<AiToolStep>.of(_streamingSteps);
      setState(() {
        _isSending = false;
        _streamStatusMessage = null;
        _streamingSteps.clear();
        _streamingAnswer.clear();
        _messages.add(
          AiChatMessage(
            role: AiChatMessage.roleAssistant,
            content: '',
            model: _selectedModel,
            steps: completedSteps,
            timestamp: DateTime.now().toUtc(),
            errorMessage: _messageForFailure(failure),
          ),
        );
      });
      _scrollToBottom();
    }
    if (identical(_activeCompleter, completer)) {
      _activeCompleter = null;
    }
    if (!completer.isCompleted) {
      completer.complete();
    }
  }

  void _handleStreamClosed(Completer<void> completer) {
    _activeSubscription = null;
    if (mounted && _isSending) {
      setState(() {
        _isSending = false;
        _streamStatusMessage = null;
        _streamingSteps.clear();
        _streamingAnswer.clear();
      });
    }
    if (identical(_activeCompleter, completer)) {
      _activeCompleter = null;
    }
    if (!completer.isCompleted) {
      completer.complete();
    }
  }

  Future<void> _copyText(String text) async {
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) {
      return;
    }
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      const SnackBar(
        content: Text('Copied to clipboard'),
        duration: Duration(seconds: 2),
      ),
    );
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scrollController.hasClients) {
        return;
      }
      unawaited(
        _scrollController.animateTo(
          _scrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOut,
        ),
      );
    });
  }

  String _messageForFailure(Failure failure) {
    if (failure is AiErrorCoded) {
      return failure.message;
    }
    return ErrorView.messageForFailure(failure);
  }

  @override
  Widget build(BuildContext context) {
    if (widget.client == null) {
      ref.watch(aiResearchClientProvider);
    }

    final config = _config;
    final showUnavailableBanner =
        _configFailure != null || (config != null && !config.ollamaReachable);

    return Scaffold(
      appBar: widget.showAppBar
          ? AppBar(
              title: Text(widget.title),
              actions: <Widget>[
                IconButton(
                  tooltip: 'Refresh AI configuration',
                  onPressed: _isLoadingConfig
                      ? null
                      : () => unawaited(_loadConfig()),
                  icon: const Icon(Icons.refresh),
                ),
              ],
            )
          : null,
      body: Column(
        children: <Widget>[
          if (_isLoadingConfig) const LinearProgressIndicator(minHeight: 2),
          if (showUnavailableBanner) _buildStatusBanner(context),
          if (config != null && config.availableModels.isNotEmpty)
            _buildModelSelector(context, config),
          Expanded(child: _buildConversationBody(context)),
          if (_messages.isNotEmpty && widget.presets.isNotEmpty)
            _buildCompactPresetStrip(context),
          _buildComposer(context),
        ],
      ),
    );
  }

  Widget _buildStatusBanner(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final failure = _configFailure;
    final String message;
    if (failure != null) {
      message = _messageForFailure(failure);
    } else {
      final rawError = _config?.ollamaError?.trim();
      message = (rawError != null && rawError.isNotEmpty)
          ? rawError
          : 'AI research service is currently unavailable.';
    }

    return Material(
      color: colorScheme.errorContainer,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        child: Row(
          children: <Widget>[
            Icon(
              Icons.warning_amber_rounded,
              color: colorScheme.onErrorContainer,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                message,
                style: textTheme.bodyMedium?.copyWith(
                  color: colorScheme.onErrorContainer,
                ),
              ),
            ),
            const SizedBox(width: 8),
            TextButton(
              onPressed: _isLoadingConfig
                  ? null
                  : () => unawaited(_loadConfig()),
              child: Text(
                'Retry',
                style: TextStyle(color: colorScheme.onErrorContainer),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildModelSelector(BuildContext context, AiResearchConfig config) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: colorScheme.outlineVariant)),
      ),
      child: Wrap(
        spacing: 8,
        runSpacing: 4,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: <Widget>[
          Text(
            'Model:',
            style: textTheme.labelMedium?.copyWith(
              color: colorScheme.onSurfaceVariant,
            ),
          ),
          for (final model in config.availableModels)
            ChoiceChip(
              label: Text(model),
              selected: _selectedModel == model,
              onSelected: _isSending
                  ? null
                  : (selected) {
                      if (selected) {
                        setState(() {
                          _selectedModel = model;
                        });
                      }
                    },
            ),
          if (config.mcpToolCount > 0)
            Text(
              '${config.mcpToolCount} tools',
              style: textTheme.labelSmall?.copyWith(
                color: colorScheme.onSurfaceVariant,
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildConversationBody(BuildContext context) {
    if (_messages.isEmpty && !_isSending) {
      return _buildEmptyState(context);
    }

    final itemCount = _messages.length + (_isSending ? 1 : 0);
    return ListView.separated(
      controller: _scrollController,
      padding: const EdgeInsets.all(16),
      itemCount: itemCount,
      separatorBuilder: (_, _) => const SizedBox(height: 12),
      itemBuilder: (context, index) {
        if (index >= _messages.length) {
          return _buildPendingAssistantBubble(context);
        }
        final message = _messages[index];
        return message.isUser
            ? _buildUserBubble(context, message)
            : _buildAssistantCard(context, message);
      },
    );
  }

  Widget _buildEmptyState(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Icon(Icons.auto_awesome, size: 48, color: colorScheme.primary),
              const SizedBox(height: 12),
              Text(
                'Ask a question to start researching',
                textAlign: TextAlign.center,
                style: textTheme.titleMedium,
              ),
              if (widget.presets.isNotEmpty) ...<Widget>[
                const SizedBox(height: 16),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  alignment: WrapAlignment.center,
                  children: <Widget>[
                    for (final preset in widget.presets)
                      _buildPresetChip(preset),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildCompactPresetStrip(BuildContext context) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      child: Row(
        children: <Widget>[
          for (var i = 0; i < widget.presets.length; i++) ...<Widget>[
            if (i > 0) const SizedBox(width: 8),
            _buildPresetChip(widget.presets[i]),
          ],
        ],
      ),
    );
  }

  Widget _buildPresetChip(AiPromptPreset preset) {
    return ActionChip(
      avatar: preset.icon != null ? Icon(preset.icon, size: 18) : null,
      label: Text(preset.label),
      onPressed: (_canSend && !_isSending)
          ? () => unawaited(_submitQuery(preset.prompt))
          : null,
    );
  }

  Widget _buildUserBubble(BuildContext context, AiChatMessage message) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return Align(
      alignment: Alignment.centerRight,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 680),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            color: colorScheme.primaryContainer,
            borderRadius: BorderRadius.circular(12),
          ),
          child: SelectableText(
            message.content,
            style: textTheme.bodyMedium?.copyWith(
              color: colorScheme.onPrimaryContainer,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildAssistantCard(BuildContext context, AiChatMessage message) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final isError = message.hasError;

    return Align(
      alignment: Alignment.centerLeft,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 760),
        child: Card(
          color: isError
              ? colorScheme.errorContainer
              : colorScheme.surfaceContainerHigh,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                if (isError)
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Icon(
                        Icons.error_outline,
                        size: 20,
                        color: colorScheme.onErrorContainer,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: SelectableText(
                          message.errorMessage!,
                          style: textTheme.bodyMedium?.copyWith(
                            color: colorScheme.onErrorContainer,
                          ),
                        ),
                      ),
                    ],
                  )
                else ...<Widget>[
                  Row(
                    children: <Widget>[
                      if (message.model != null && message.model!.isNotEmpty)
                        Text(
                          message.model!,
                          style: textTheme.labelSmall?.copyWith(
                            color: colorScheme.onSurfaceVariant,
                          ),
                        ),
                      const Spacer(),
                      if (message.content.isNotEmpty)
                        IconButton(
                          tooltip: 'Copy answer',
                          icon: const Icon(Icons.copy, size: 18),
                          onPressed: () =>
                              unawaited(_copyText(message.content)),
                        ),
                    ],
                  ),
                  SelectableText(message.content, style: textTheme.bodyMedium),
                ],
                if (message.steps.isNotEmpty) ...<Widget>[
                  const SizedBox(height: 8),
                  _buildToolStepsExpansion(context, message.steps),
                ],
                if (message.citations.isNotEmpty) ...<Widget>[
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    children: <Widget>[
                      for (final citation in message.citations)
                        ActionChip(
                          avatar: const Icon(Icons.link, size: 16),
                          label: Text(citation.name),
                          tooltip: '${citation.resourceType} #${citation.id}',
                          onPressed: widget.onCitationTap == null
                              ? null
                              : () => widget.onCitationTap!(citation),
                        ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildStepTile(BuildContext context, AiToolStep step) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final isError = step.isError;
    final badgeBackground = isError
        ? colorScheme.errorContainer
        : colorScheme.secondaryContainer;
    final badgeForeground = isError
        ? colorScheme.onErrorContainer
        : colorScheme.onSecondaryContainer;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: colorScheme.surfaceContainer,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: colorScheme.outlineVariant),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                Text(
                  '#${step.step}',
                  style: textTheme.labelMedium?.copyWith(
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    step.tool,
                    style: textTheme.titleSmall,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: badgeBackground,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    step.status,
                    style: textTheme.labelSmall?.copyWith(
                      color: badgeForeground,
                    ),
                  ),
                ),
              ],
            ),
            if (step.endpoint != null && step.endpoint!.isNotEmpty) ...<Widget>[
              const SizedBox(height: 4),
              Text(
                step.endpoint!,
                style: textTheme.bodySmall?.copyWith(
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
            ],
            if (step.resultPreview != null &&
                step.resultPreview!.isNotEmpty) ...<Widget>[
              const SizedBox(height: 4),
              Text(step.resultPreview!, style: textTheme.bodySmall),
            ],
            if (step.error != null && step.error!.isNotEmpty) ...<Widget>[
              const SizedBox(height: 4),
              Text(
                step.error!,
                style: textTheme.bodySmall?.copyWith(color: colorScheme.error),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildPendingAssistantBubble(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final partialAnswer = _streamingAnswer.toString();

    return Align(
      alignment: Alignment.centerLeft,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 760),
        child: Card(
          color: colorScheme.surfaceContainerHigh,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                    const SizedBox(width: 12),
                    Flexible(
                      child: Text(
                        _streamStatusMessage ?? 'Researching...',
                        style: textTheme.bodyMedium,
                      ),
                    ),
                  ],
                ),
                if (partialAnswer.isNotEmpty) ...<Widget>[
                  const SizedBox(height: 10),
                  SelectableText(partialAnswer, style: textTheme.bodyMedium),
                ],
                if (_streamingSteps.isNotEmpty) ...<Widget>[
                  const SizedBox(height: 8),
                  _buildToolStepsExpansion(context, _streamingSteps),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildToolStepsExpansion(
    BuildContext context,
    List<AiToolStep> steps,
  ) {
    final textTheme = Theme.of(context).textTheme;
    return ExpansionTile(
      tilePadding: EdgeInsets.zero,
      childrenPadding: const EdgeInsets.only(bottom: 8),
      title: Text('Tool steps (${steps.length})', style: textTheme.labelLarge),
      children: <Widget>[
        for (final step in steps) _buildStepTile(context, step),
      ],
    );
  }

  Widget _buildComposer(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final hint = _isLoadingConfig
        ? 'Checking AI availability...'
        : (_canSend
              ? 'Ask AI Copilot...'
              : 'AI research is currently unavailable');

    return SafeArea(
      top: false,
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          border: Border(top: BorderSide(color: colorScheme.outlineVariant)),
        ),
        child: Row(
          children: <Widget>[
            Expanded(
              child: TextField(
                controller: _textController,
                textInputAction: TextInputAction.send,
                onSubmitted: (_) => _handleSubmit(),
                decoration: InputDecoration(
                  hintText: hint,
                  border: const OutlineInputBorder(),
                  isDense: true,
                ),
              ),
            ),
            const SizedBox(width: 8),
            IconButton.filled(
              tooltip: _isSending ? 'Stop' : 'Send',
              onPressed: _isSending
                  ? () => _cancelActiveStream(updateState: true)
                  : (_canSend ? _handleSubmit : null),
              icon: Icon(_isSending ? Icons.stop : Icons.send),
            ),
          ],
        ),
      ),
    );
  }
}
