import "dart:async";

import "package:flutter/material.dart";

import "../app/theme.dart";
import "../models/linko_models.dart";
import "../models/route_payloads.dart";
import "../services/linko_api_service.dart";
import "../widgets/linko_shell.dart";

class RuntimeWorkspaceScreen extends StatefulWidget {
  const RuntimeWorkspaceScreen({super.key, required this.payload});

  final WorkspaceRoutePayload payload;

  @override
  State<RuntimeWorkspaceScreen> createState() => _RuntimeWorkspaceScreenState();
}

class _RuntimeWorkspaceScreenState extends State<RuntimeWorkspaceScreen> {
  final _api = LinkoApiService();
  final _promptController = TextEditingController();
  final _chatScrollController = ScrollController();

  late LinkoSessionSummary _session;
  LinkoTranscriptView? _transcript;
  List<LinkoPermissionRequest> _permissions = const [];
  bool _isBootstrapping = false;
  bool _isBusy = false;
  String? _error;
  String? _notice;
  bool _permissionDialogVisible = false;
  String _lastPresentedPermissionKey = "";
  StreamSubscription<LinkoWorkspaceSnapshot>? _workspaceSubscription;
  Timer? _streamReconnectTimer;

  int get _pendingPermissionCount => _permissions.length;

  String? get _promptBlockedReason {
    if (_isBusy) {
      return "Finish the current action first.";
    }
    final turnStatus = _transcript?.turnStatus;
    if (turnStatus == "running") {
      return "Wait for the current turn to finish.";
    }
    if (turnStatus == "cancelling") {
      return "The current turn is stopping.";
    }
    if (_permissions.isNotEmpty) {
      return "Resolve the permission request before sending the next prompt.";
    }
    return null;
  }

  bool get _canSendPrompt {
    final turnStatus = _transcript?.turnStatus;
    final turnBusy = turnStatus == "running" || turnStatus == "cancelling";
    return !_isBusy && !turnBusy && _permissions.isEmpty;
  }

  bool get _canCancelPrompt {
    final turnStatus = _transcript?.turnStatus;
    return !_isBusy &&
        (turnStatus == "running" || turnStatus == "cancelling");
  }

  @override
  void initState() {
    super.initState();
    _session = widget.payload.session;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _bootstrap();
    });
  }

  @override
  void dispose() {
    _streamReconnectTimer?.cancel();
    _workspaceSubscription?.cancel();
    _chatScrollController.dispose();
    _api.dispose();
    _promptController.dispose();
    super.dispose();
  }

  Future<void> _bootstrap() async {
    setState(() {
      _isBootstrapping = true;
      _error = null;
      _notice = "Loading ${_session.displayTitle}...";
    });

    try {
      _subscribeToWorkspaceStream();
      await _loadSelectedTranscript();
    } catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        _error = _cleanError(error);
      });
    } finally {
      if (!mounted) {
        return;
      }
      setState(() {
        _isBootstrapping = false;
      });
    }
  }

  Future<void> _loadSelectedTranscript() async {
    final loadedTranscript = await _api.loadTranscript(
      widget.payload.backendUrl,
      widget.payload.agentId,
      _session,
    );
    if (!mounted) {
      return;
    }
    _applyTranscript(loadedTranscript);
    _notice = "Loaded ${_session.displayTitle}.";
    await _refreshPermissions(silent: true);
  }

  void _applyTranscript(LinkoTranscriptView transcript) {
    final previousCount = _transcript?.messages.length ?? 0;
    final nextCount = transcript.messages.length;
    final shouldFollow = previousCount == 0 || _isChatNearBottom();
    _transcript = transcript;
    _session = LinkoSessionSummary(
      agentId: transcript.agentId,
      sessionId: transcript.sessionId,
      title: transcript.title,
      cwd: transcript.cwd,
      updatedAt: _session.updatedAt,
      source: _session.source,
      raw: _session.raw,
    );
    if (mounted) {
      setState(() {});
      if (nextCount > previousCount && shouldFollow) {
        _scheduleScrollToChatEnd(animated: previousCount > 0);
      } else if (previousCount == 0 && nextCount > 0) {
        _scheduleScrollToChatEnd(animated: false);
      }
    }
  }

  bool _isChatNearBottom() {
    if (!_chatScrollController.hasClients) {
      return true;
    }
    final position = _chatScrollController.position;
    return position.maxScrollExtent - position.pixels < 120;
  }

  void _scheduleScrollToChatEnd({required bool animated}) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_chatScrollController.hasClients) {
        return;
      }
      final target = _chatScrollController.position.maxScrollExtent;
      if (animated) {
        _chatScrollController.animateTo(
          target,
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOut,
        );
      } else {
        _chatScrollController.jumpTo(target);
      }
    });
  }

  Future<void> _refreshWorkspaceWorkflow() async {
    await _refreshPermissions(silent: true);
    await _refreshLiveTranscript();
  }

  void _subscribeToWorkspaceStream() {
    _streamReconnectTimer?.cancel();
    _workspaceSubscription?.cancel();
    _workspaceSubscription = _api
        .streamWorkspace(
          widget.payload.backendUrl,
          widget.payload.agentId,
          _session.sessionId,
        )
        .listen(
          _applyWorkspaceSnapshot,
          onError: (Object error, StackTrace _) {
            if (!mounted) {
              return;
            }
            setState(() {
              _error = _cleanError(error);
            });
            _scheduleWorkspaceReconnect();
          },
          onDone: _scheduleWorkspaceReconnect,
        );
  }

  void _scheduleWorkspaceReconnect() {
    if (!mounted) {
      return;
    }
    _streamReconnectTimer?.cancel();
    _streamReconnectTimer = Timer(const Duration(seconds: 1), () {
      if (!mounted) {
        return;
      }
      _subscribeToWorkspaceStream();
    });
  }

  void _applyWorkspaceSnapshot(LinkoWorkspaceSnapshot snapshot) {
    if (!mounted) {
      return;
    }
    if (snapshot.transcript != null) {
      _applyTranscript(snapshot.transcript!);
    }
    setState(() {
      _permissions = snapshot.permissions
          .where(
            (entry) =>
                entry.agentId == widget.payload.agentId &&
                entry.sessionId == _session.sessionId,
          )
          .toList();
    });
    _presentPermissionDialogIfNeeded();
  }

  Future<void> _refreshPermissions({bool silent = false}) async {
    try {
      final allPermissions = await _api.fetchPermissions(widget.payload.backendUrl);
      if (!mounted) {
        return;
      }
      setState(() {
        _permissions = allPermissions
            .where(
              (entry) =>
                  entry.agentId == widget.payload.agentId &&
                  entry.sessionId == _session.sessionId,
            )
            .toList();
      });
      _presentPermissionDialogIfNeeded();
    } catch (error) {
      if (!mounted || silent) {
        return;
      }
      setState(() {
        _error = _cleanError(error);
      });
    }
  }

  Future<void> _refreshLiveTranscript() async {
    try {
      final liveTranscript = await _api.fetchLive(
        widget.payload.backendUrl,
        widget.payload.agentId,
        _session.sessionId,
      );
      if (!mounted || liveTranscript == null) {
        return;
      }
      _applyTranscript(liveTranscript);
    } catch (_) {}
  }

  Future<void> _sendPrompt(String prompt) async {
    final trimmed = prompt.trim();
    if (trimmed.isEmpty) {
      return;
    }

    final optimisticMessages = List<LinkoTranscriptMessage>.from(
      _transcript?.messages ?? const [],
    )..add(LinkoTranscriptMessage(role: "user", text: trimmed));

    setState(() {
      _transcript = (_transcript ??
              LinkoTranscriptView(
                agentId: widget.payload.agentId,
                sessionId: _session.sessionId,
                title: _session.title,
                cwd: _session.cwd,
                sessionMetadata: const {},
                messages: const [],
                rawEventCount: 0,
              ))
          .copyWith(
            messages: optimisticMessages,
            rawEventCount: (_transcript?.rawEventCount ?? 0) + 1,
            turnStatus: "running",
          );
      _error = null;
      _notice = "Prompt sent.";
    });

    try {
      await _api.sendPrompt(
        widget.payload.backendUrl,
        widget.payload.agentId,
        _session,
        trimmed,
      );
      await _refreshLiveTranscript();
    } catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        _error = _cleanError(error);
      });
    }
  }

  Future<void> _cancelCurrentTurn() async {
    try {
      await _api.cancelPrompt(
        widget.payload.backendUrl,
        widget.payload.agentId,
        _session.sessionId,
      );
      if (!mounted) {
        return;
      }
      setState(() {
        if (_transcript != null) {
          _transcript = _transcript!.copyWith(
            turnStatus: "cancelling",
            lastStopReason: "cancelled",
          );
        }
        _notice = "Cancel requested.";
      });
      await _refreshPermissions(silent: true);
      await _refreshLiveTranscript();
    } catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        _error = _cleanError(error);
      });
      await _refreshPermissions(silent: true);
      await _refreshLiveTranscript();
    }
  }

  Future<void> _resolvePermission(
    LinkoPermissionRequest request,
    String optionId,
  ) async {
    await _runBusy(() async {
      await _api.resolvePermission(
        widget.payload.backendUrl,
        request.agentId,
        request.requestId,
        optionId: optionId,
      );
      await _refreshPermissions(silent: true);
      await _refreshLiveTranscript();
      _notice = "Permission resolved.";
    });
  }

  void _presentPermissionDialogIfNeeded() {
    if (!mounted || _permissionDialogVisible) {
      return;
    }
    if (_permissions.isEmpty) {
      _lastPresentedPermissionKey = "";
      return;
    }
    final permissionKey = _permissions.map((entry) => entry.requestId).join("|");
    if (permissionKey == _lastPresentedPermissionKey) {
      return;
    }
    _lastPresentedPermissionKey = permissionKey;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _permissions.isEmpty || _permissionDialogVisible) {
        return;
      }
      _showPermissionDialog();
    });
  }

  Future<void> _showPermissionDialog() async {
    if (_permissionDialogVisible || !mounted || _permissions.isEmpty) {
      return;
    }
    _permissionDialogVisible = true;
    await showDialog<void>(
      context: context,
      barrierDismissible: true,
      builder: (context) => _PermissionDialog(
        requests: _permissions,
        busy: _isBusy,
        onSelect: (request, optionId) async {
          Navigator.of(context).pop();
          await _resolvePermission(request, optionId);
        },
      ),
    );
    _permissionDialogVisible = false;
    if (mounted) {
      _presentPermissionDialogIfNeeded();
    }
  }

  Future<void> _setCurrentSessionConfigOption(
    String optionId,
    String value,
  ) async {
    await _runBusy(() async {
      final updatedTranscript = await _api.setSessionConfigOption(
        widget.payload.backendUrl,
        widget.payload.agentId,
        _session.sessionId,
        optionId: optionId,
        value: value,
      );
      if (updatedTranscript != null) {
        _applyTranscript(updatedTranscript);
      }
      _notice = "Updated $optionId.";
    });
  }

  Future<void> _setCurrentSessionMode(String modeId) async {
    await _runBusy(() async {
      final updatedTranscript = await _api.setSessionMode(
        widget.payload.backendUrl,
        widget.payload.agentId,
        _session.sessionId,
        modeId: modeId,
      );
      if (updatedTranscript != null) {
        _applyTranscript(updatedTranscript);
      }
      _notice = "Switched mode to $modeId.";
    });
  }

  Future<void> _runBusy(Future<void> Function() action) async {
    if (!mounted) {
      return;
    }
    setState(() {
      _isBusy = true;
      _error = null;
      _notice = null;
    });
    try {
      await action();
    } catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        _error = _cleanError(error);
      });
    } finally {
      if (!mounted) {
        return;
      }
      setState(() {
        _isBusy = false;
      });
    }
  }

  void _showSessionSheet(BuildContext context) {
    final transcript = _transcript;
    showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) {
        final metadata = transcript?.sessionMetadata ?? const <String, dynamic>{};
        final details = <({String label, String value})>[
          if (_session.cwd != null && _session.cwd!.isNotEmpty)
            (label: "Working directory", value: _session.cwd!),
          if (metadata["currentModeId"] != null)
            (
              label: "Current mode",
              value: metadata["currentModeId"].toString(),
            ),
          if (transcript?.turnStatus != null)
            (label: "Turn status", value: transcript!.turnStatus!),
        ];

        return _WorkspaceSheet(
          maxHeightFactor: 0.48,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                "Session details",
                style: Theme.of(context).textTheme.headlineSmall,
              ),
              const SizedBox(height: 8),
              Text(
                "Current session context and runtime state.",
                style: Theme.of(
                  context,
                ).textTheme.bodyMedium?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 18),
              ...details.map(
                (detail) => Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: _SheetDetailRow(
                    label: detail.label,
                    value: detail.value,
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  void _showControlsSheet(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) {
        final transcript = _transcript;
        final configOptions =
            transcript?.configOptions ?? const <LinkoConfigOption>[];
        final modes = transcript?.modes;

        return _WorkspaceSheet(
          child: StatefulBuilder(
            builder: (context, setModalState) {
              final scheme = Theme.of(context).colorScheme;

              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    "Workspace controls",
                    style: Theme.of(context).textTheme.headlineSmall,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    "Change the active mode or session-level options without leaving the conversation.",
                    style: Theme.of(
                      context,
                    ).textTheme.bodyMedium?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                  if (modes != null && modes.availableModes.isNotEmpty) ...[
                    const SizedBox(height: 20),
                    Text(
                      "Primary mode",
                      style: Theme.of(context).textTheme.labelLarge,
                    ),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: modes.availableModes.map((mode) {
                        final isSelected = modes.currentModeId == mode.id;
                        return ChoiceChip(
                          showCheckmark: false,
                          label: Text(mode.name),
                          labelStyle: Theme.of(context).textTheme.labelLarge
                              ?.copyWith(
                                color: isSelected
                                    ? scheme.onPrimary
                                    : scheme.onSurface,
                              ),
                          selected: isSelected,
                          backgroundColor: scheme.surfaceContainerHighest
                              .withValues(alpha: 0.72),
                          selectedColor: scheme.primary,
                          side: BorderSide(
                            color: isSelected
                                ? scheme.primary
                                : scheme.outline.withValues(alpha: 0.3),
                          ),
                          onSelected: _isBusy
                              ? null
                              : (_) async {
                                  await _setCurrentSessionMode(mode.id);
                                  if (mounted) {
                                    setModalState(() {});
                                  }
                                },
                        );
                      }).toList(),
                    ),
                  ],
                  if (configOptions.isNotEmpty) ...[
                    const SizedBox(height: 22),
                    ...configOptions.map(
                      (option) => Padding(
                        padding: const EdgeInsets.only(bottom: 18),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              option.name,
                              style: Theme.of(context).textTheme.labelLarge,
                            ),
                            if (option.description != null &&
                                option.description!.isNotEmpty) ...[
                              const SizedBox(height: 4),
                              Text(
                                option.description!,
                                style: Theme.of(context).textTheme.bodySmall
                                    ?.copyWith(
                                      color: scheme.onSurfaceVariant,
                                    ),
                              ),
                            ],
                            const SizedBox(height: 8),
                            DropdownButtonFormField<String>(
                              key: ValueKey("${option.id}-${option.currentValue}"),
                              isExpanded: true,
                              style: linkoInputTextStyle(
                                context,
                              ).copyWith(fontSize: 15),
                              initialValue: option.currentValue.isEmpty
                                  ? null
                                  : option.currentValue,
                              hint: Text(
                                "Select ${option.name.toLowerCase()}",
                                style: Theme.of(context).textTheme.bodyMedium
                                    ?.copyWith(
                                      color: scheme.onSurfaceVariant,
                                    ),
                              ),
                              items: option.options
                                  .map(
                                    (choice) => DropdownMenuItem(
                                      value: choice.value,
                                      child: Text(
                                        choice.name,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                  )
                                  .toList(),
                              selectedItemBuilder: (context) {
                                return option.options
                                    .map(
                                      (choice) => Align(
                                        alignment: Alignment.centerLeft,
                                        child: Text(
                                          choice.name,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                    )
                                    .toList();
                              },
                              onChanged: _isBusy
                                  ? null
                                  : (value) async {
                                      if (value == null ||
                                          value == option.currentValue) {
                                        return;
                                      }
                                      await _setCurrentSessionConfigOption(
                                        option.id,
                                        value,
                                      );
                                      if (mounted) {
                                        setModalState(() {});
                                      }
                                    },
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                  if (modes == null &&
                      configOptions.isEmpty &&
                      !_isBusy) ...[
                    const SizedBox(height: 18),
                    Text(
                      "No adjustable controls are available for this session.",
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ],
              );
            },
          ),
        );
      },
    );
  }

  String _cleanError(Object error) {
    return error.toString().replaceFirst("Exception: ", "");
  }

  Future<bool> _handleBack() async {
    Navigator.of(context).pop(_session);
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final modeLabel = _transcript?.sessionMetadata["currentModeId"]?.toString();
    final scheme = Theme.of(context).colorScheme;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (_, __) {
        _handleBack();
      },
      child: LinkoShell(
        title: _session.displayTitle,
        subtitle: _transcript?.cwd ?? _session.displayCwd,
        isBlocking: _isBootstrapping || _isBusy,
        actions: [
          IconButton(
            tooltip: "Refresh",
            onPressed: _isBusy ? null : _refreshWorkspaceWorkflow,
            icon: const Icon(Icons.refresh),
          ),
          IconButton(
            tooltip: "Controls",
            onPressed: () => _showControlsSheet(context),
            icon: const Icon(Icons.tune),
          ),
          IconButton(
            tooltip: "Details",
            onPressed: () => _showSessionSheet(context),
            icon: const Icon(Icons.info_outline),
          ),
        ],
        child: LayoutBuilder(
          builder: (context, constraints) {
            return Column(
              children: [
                Expanded(
                  child: RefreshIndicator(
                    onRefresh: _refreshWorkspaceWorkflow,
                    child: ListView(
                      controller: _chatScrollController,
                      keyboardDismissBehavior:
                          ScrollViewKeyboardDismissBehavior.onDrag,
                      padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
                      children: [
                        if (_error != null)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 12),
                            child: _InlineBanner(text: _error!, isError: true),
                          ),
                        if (_notice != null)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 12),
                            child: _InlineBanner(text: _notice!, isError: false),
                          ),
                        _StatusSurface(
                          turnStatus: _transcript?.turnStatus ?? "idle",
                          modeLabel: modeLabel,
                          pendingPermissionCount: _pendingPermissionCount,
                          stopReason: _transcript?.lastStopReason,
                        ),
                        const SizedBox(height: 14),
                        if (_transcript == null || _transcript!.messages.isEmpty)
                          Container(
                            padding: const EdgeInsets.all(26),
                            decoration: BoxDecoration(
                              color: scheme.surfaceContainerLowest,
                              borderRadius: BorderRadius.circular(28),
                              border: Border.all(
                                color: scheme.outline.withValues(alpha: 0.45),
                              ),
                              boxShadow: [
                                BoxShadow(
                                  color: Colors.black.withValues(alpha: 0.02),
                                  blurRadius: 14,
                                  offset: const Offset(0, 8),
                                ),
                              ],
                            ),
                            child: const Text(
                              "No messages yet. Send a prompt to begin the workspace conversation.",
                              textAlign: TextAlign.center,
                            ),
                          )
                        else
                          ..._transcript!.messages.asMap().entries.map(
                            (entry) => Padding(
                              padding: const EdgeInsets.only(bottom: 12),
                              child: _MessageBubble(
                                key: ValueKey(
                                  "${entry.key}-${entry.value.role}-${entry.value.text.length}",
                                ),
                                message: entry.value,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
                Container(
                  decoration: BoxDecoration(
                    color: scheme.surface,
                    border: Border(
                      top: BorderSide(
                        color: scheme.outline.withValues(alpha: 0.22),
                      ),
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.03),
                        blurRadius: 18,
                        offset: const Offset(0, -4),
                      ),
                    ],
                  ),
                  child: SafeArea(
                    top: false,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (_permissions.isNotEmpty)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 12),
                              child: SizedBox(
                                width: double.infinity,
                                child: OutlinedButton.icon(
                                  onPressed: _showPermissionDialog,
                                  icon: const Icon(Icons.verified_user_outlined),
                                  label: Text(
                                    _permissions.length == 1
                                        ? "Review permission request"
                                        : "Review ${_permissions.length} permission requests",
                                  ),
                                ),
                              ),
                            ),
                          if (_promptBlockedReason != null)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 10),
                              child: Align(
                                alignment: Alignment.centerLeft,
                                child: Text(
                                  _promptBlockedReason!,
                                  style: Theme.of(context).textTheme.bodySmall
                                      ?.copyWith(
                                        color: scheme.onSurfaceVariant,
                                      ),
                                ),
                              ),
                            ),
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              Expanded(
                                child: TextField(
                                  controller: _promptController,
                                  style: linkoInputTextStyle(context),
                                  textInputAction: TextInputAction.send,
                                  minLines: 1,
                                  maxLines: 5,
                                  onSubmitted: (_) async {
                                    if (!_canSendPrompt) {
                                      return;
                                    }
                                    final prompt = _promptController.text.trim();
                                    if (prompt.isEmpty) {
                                      return;
                                    }
                                    await _sendPrompt(prompt);
                                    if (mounted && _error == null) {
                                      _promptController.clear();
                                    }
                                  },
                                  decoration: const InputDecoration(
                                    hintText: "Send a prompt",
                                  ),
                                ),
                              ),
                              const SizedBox(width: 12),
                              SizedBox(
                                width: 56,
                                height: 56,
                                child: FilledButton(
                                  onPressed: _canSendPrompt
                                      ? () async {
                                          final prompt =
                                              _promptController.text.trim();
                                          if (prompt.isEmpty) {
                                            return;
                                          }
                                          await _sendPrompt(prompt);
                                          if (mounted && _error == null) {
                                            _promptController.clear();
                                          }
                                        }
                                      : null,
                                  style: FilledButton.styleFrom(
                                    padding: EdgeInsets.zero,
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(18),
                                    ),
                                  ),
                                  child: const Icon(Icons.arrow_upward),
                                ),
                              ),
                            ],
                          ),
                          AnimatedSwitcher(
                            duration: const Duration(milliseconds: 180),
                            child: _canCancelPrompt
                                ? Padding(
                                    key: const ValueKey("stop-turn"),
                                    padding: const EdgeInsets.only(top: 10),
                                    child: SizedBox(
                                      width: double.infinity,
                                      child: OutlinedButton.icon(
                                        onPressed: _cancelCurrentTurn,
                                        icon: const Icon(
                                          Icons.stop_circle_outlined,
                                        ),
                                        label: const Text("Stop turn"),
                                      ),
                                    ),
                                  )
                                : const SizedBox.shrink(
                                    key: ValueKey("no-stop"),
                                  ),
                          ),
                        ],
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
}

class _StatusSurface extends StatelessWidget {
  const _StatusSurface({
    required this.turnStatus,
    required this.modeLabel,
    required this.pendingPermissionCount,
    required this.stopReason,
  });

  final String turnStatus;
  final String? modeLabel;
  final int pendingPermissionCount;
  final String? stopReason;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(28),
        border: Border.all(color: scheme.outline.withValues(alpha: 0.45)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.02),
            blurRadius: 14,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _StatusPill(label: turnStatus, color: scheme.primary),
              if (modeLabel != null && modeLabel!.isNotEmpty)
                _StatusPill(label: modeLabel!, color: scheme.primary),
              if (pendingPermissionCount > 0)
                _StatusPill(
                  label: "$pendingPermissionCount permission",
                  color: scheme.tertiary,
                ),
            ],
          ),
          if (stopReason != null && stopReason!.isNotEmpty) ...[
            const SizedBox(height: 10),
            Text(
              "Last stop reason: $stopReason",
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _PermissionDialog extends StatelessWidget {
  const _PermissionDialog({
    required this.requests,
    required this.busy,
    required this.onSelect,
  });

  final List<LinkoPermissionRequest> requests;
  final bool busy;
  final Future<void> Function(LinkoPermissionRequest request, String optionId)
      onSelect;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 24),
      backgroundColor: scheme.surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(32)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 720, maxHeight: 640),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(22, 22, 22, 18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      requests.length == 1
                          ? "Permission needed"
                          : "Permissions needed",
                      style: Theme.of(context).textTheme.headlineSmall
                          ?.copyWith(color: scheme.onSurface),
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                "Review exactly what Linko wants to do before approving it.",
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 18),
              Expanded(
                child: SingleChildScrollView(
                  child: Column(
                    children: requests
                        .map(
                          (request) => Padding(
                            padding: const EdgeInsets.only(bottom: 14),
                            child: _PermissionCard(
                              request: request,
                              busy: busy,
                              onSelect: (optionId) => onSelect(
                                request,
                                optionId,
                              ),
                            ),
                          ),
                        )
                        .toList(),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PermissionCard extends StatelessWidget {
  const _PermissionCard({
    required this.request,
    required this.busy,
    required this.onSelect,
  });

  final LinkoPermissionRequest request;
  final bool busy;
  final ValueChanged<String> onSelect;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final summary = request.permissionSummary;
    final detailText = request.toolDetails;
    final targetPath = request.targetPath;
    final workingDirectory = request.workingDirectory;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: scheme.outline.withValues(alpha: 0.28)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            request.toolLabel,
            style: Theme.of(context).textTheme.titleMedium?.copyWith(
              color: scheme.onSurface,
              fontWeight: FontWeight.w700,
            ),
          ),
          if (summary != null) ...[
            const SizedBox(height: 8),
            Text(
              summary,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                color: scheme.onSurfaceVariant,
                height: 1.35,
              ),
            ),
          ],
          if (targetPath != null || workingDirectory != null || detailText != null) ...[
            const SizedBox(height: 14),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: scheme.surface,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(
                  color: scheme.outline.withValues(alpha: 0.18),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (targetPath != null)
                    _PermissionMetaRow(
                      label: "Target",
                      value: targetPath,
                    ),
                  if (workingDirectory != null)
                    _PermissionMetaRow(
                      label: "From",
                      value: workingDirectory,
                    ),
                  if (detailText != null)
                    _PermissionMetaRow(
                      label: "Action",
                      value: detailText,
                      isLast: true,
                    ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 14),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: request.options
                .map(
                  (option) => option.kind?.contains("reject") == true
                      ? OutlinedButton(
                          onPressed: busy ? null : () => onSelect(option.optionId),
                          child: Text(option.name),
                        )
                      : FilledButton(
                          style: FilledButton.styleFrom(
                            backgroundColor: scheme.primary,
                            foregroundColor: scheme.onPrimary,
                          ),
                          onPressed: busy ? null : () => onSelect(option.optionId),
                          child: Text(option.name),
                        ),
                )
                .toList(),
          ),
        ],
      ),
    );
  }
}

class _PermissionMetaRow extends StatelessWidget {
  const _PermissionMetaRow({
    required this.label,
    required this.value,
    this.isLast = false,
  });

  final String label;
  final String value;
  final bool isLast;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: EdgeInsets.only(bottom: isLast ? 0 : 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: Theme.of(context).textTheme.labelMedium?.copyWith(
              color: scheme.onSurfaceVariant,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 4),
          SelectableText(
            value,
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
              color: scheme.onSurface,
              height: 1.3,
            ),
          ),
        ],
      ),
    );
  }
}

class _MessageBubble extends StatefulWidget {
  const _MessageBubble({super.key, required this.message});

  final LinkoTranscriptMessage message;

  @override
  State<_MessageBubble> createState() => _MessageBubbleState();
}

class _MessageBubbleState extends State<_MessageBubble> {
  static const _collapsedMaxLines = 8;

  bool _isExpanded = false;

  @override
  Widget build(BuildContext context) {
    final message = widget.message;
    final scheme = Theme.of(context).colorScheme;
    final isUser = message.role == "user";
    final isThought = message.role == "thought";
    final background = isUser
        ? scheme.primary
        : isThought
            ? scheme.surfaceContainerHighest
            : scheme.surfaceContainerLowest;
    final foreground = isUser ? scheme.onPrimary : scheme.onSurface;
    final textStyle = Theme.of(context).textTheme.bodyMedium?.copyWith(
      color: foreground,
      fontSize: 14,
      height: 1.38,
    );

    return Align(
      alignment: isUser ? Alignment.centerRight : Alignment.centerLeft,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOut,
        constraints: const BoxConstraints(maxWidth: 520),
        padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 11),
        decoration: BoxDecoration(
          color: background,
          borderRadius: BorderRadius.circular(22),
          border: isUser
              ? null
              : Border.all(color: scheme.outline.withValues(alpha: 0.55)),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.02),
              blurRadius: 10,
              offset: const Offset(0, 6),
            ),
          ],
        ),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final painter = TextPainter(
              text: TextSpan(text: message.text, style: textStyle),
              textDirection: Directionality.of(context),
              maxLines: _collapsedMaxLines,
            )..layout(maxWidth: constraints.maxWidth);
            final isLong = painter.didExceedMaxLines || message.text.length > 420;

            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  message.text,
                  softWrap: true,
                  maxLines: _isExpanded || !isLong ? null : _collapsedMaxLines,
                  overflow: _isExpanded || !isLong
                      ? TextOverflow.visible
                      : TextOverflow.fade,
                  style: textStyle,
                ),
                if (isLong) ...[
                  const SizedBox(height: 8),
                  InkWell(
                    onTap: () {
                      setState(() {
                        _isExpanded = !_isExpanded;
                      });
                    },
                    borderRadius: BorderRadius.circular(999),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 2,
                        vertical: 2,
                      ),
                      child: Text(
                        _isExpanded ? "Show less" : "Show more",
                        style: Theme.of(context).textTheme.labelMedium?.copyWith(
                          color: foreground.withValues(alpha: 0.82),
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            );
          },
        ),
      ),
    );
  }
}

class _StatusPill extends StatelessWidget {
  const _StatusPill({required this.label, required this.color});

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        style: Theme.of(context).textTheme.labelLarge?.copyWith(color: color),
      ),
    );
  }
}

class _InlineBanner extends StatelessWidget {
  const _InlineBanner({required this.text, required this.isError});

  final String text;
  final bool isError;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: isError
            ? scheme.error.withValues(alpha: 0.09)
            : scheme.tertiary.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(18),
      ),
      child: Text(
        text,
        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
          color: isError ? scheme.error : scheme.tertiary,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

class _WorkspaceSheet extends StatelessWidget {
  const _WorkspaceSheet({
    required this.child,
    this.maxHeightFactor = 0.82,
  });

  final Widget child;
  final double maxHeightFactor;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: Align(
        alignment: Alignment.bottomCenter,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(context).height * maxHeightFactor,
          ),
          child: Material(
            color: scheme.surface,
            surfaceTintColor: Colors.transparent,
            borderRadius: const BorderRadius.vertical(
              top: Radius.circular(32),
            ),
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 14, 20, 28),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Center(
                    child: Container(
                      width: 42,
                      height: 4,
                      decoration: BoxDecoration(
                        color: scheme.outline.withValues(alpha: 0.45),
                        borderRadius: BorderRadius.circular(999),
                      ),
                    ),
                  ),
                  const SizedBox(height: 18),
                  child,
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _SheetDetailRow extends StatelessWidget {
  const _SheetDetailRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: scheme.outline.withValues(alpha: 0.38)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: Theme.of(context).textTheme.labelLarge?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 6),
          Text(value, style: Theme.of(context).textTheme.bodyLarge),
        ],
      ),
    );
  }
}
