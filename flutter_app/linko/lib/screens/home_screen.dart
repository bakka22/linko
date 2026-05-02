import "package:flutter/material.dart";

import "../models/linko_models.dart";
import "../models/route_payloads.dart";
import "../services/linko_api_service.dart";
import "../services/linko_preferences_service.dart";
import "../widgets/empty_state_panel.dart";
import "../widgets/linko_shell.dart";

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final _api = LinkoApiService();
  final _preferences = LinkoPreferencesService();
  final Set<String> _expandedGroups = <String>{};

  String _backendUrl = LinkoPreferencesService.defaultBackendUrl;
  bool _isBootstrapping = true;
  bool _isBusy = false;
  String? _error;
  String? _notice;
  List<LinkoAgentStatus> _agents = const [];
  final Map<String, List<LinkoSessionSummary>> _sessionsByAgent = {};
  String? _selectedAgentId;

  LinkoAgentStatus? get _selectedAgent {
    if (_selectedAgentId == null) {
      return null;
    }
    for (final agent in _agents) {
      if (agent.id == _selectedAgentId) {
        return agent;
      }
    }
    return null;
  }

  List<LinkoSessionSummary> get _sessionsForSelectedAgent {
    final agentId = _selectedAgentId;
    if (agentId == null) {
      return const [];
    }
    return _sessionsByAgent[agentId] ?? const [];
  }

  bool get _hasLoadedSessionsForSelectedAgent {
    final agentId = _selectedAgentId;
    if (agentId == null) {
      return false;
    }
    return _sessionsByAgent.containsKey(agentId);
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _bootstrap();
    });
  }

  @override
  void dispose() {
    _api.dispose();
    super.dispose();
  }

  Future<void> _bootstrap() async {
    setState(() {
      _isBootstrapping = true;
      _error = null;
    });

    try {
      _backendUrl = await _preferences.loadBackendUrl();
      await _refreshAgents(silent: true);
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

  Future<void> _refreshAgents({bool silent = false}) async {
    await _runBusy(() async {
      final agents = await _api.fetchAgents(_backendUrl);
      if (!mounted) {
        return;
      }
      setState(() {
        _agents = agents;
        if (_selectedAgentId != null &&
            !_agents.any((agent) => agent.id == _selectedAgentId)) {
          _selectedAgentId = null;
        }
        if (!silent) {
          _notice = "Agent list refreshed.";
        }
      });
    }, clearNotice: !silent);
  }

  Future<void> _selectAgent(String agentId) async {
    setState(() {
      _selectedAgentId = agentId;
      _error = null;
      _notice = "Connecting to $agentId...";
    });

    await _runBusy(() async {
      await _api.connectAgent(_backendUrl, agentId);
      final sessions = _sortSessions(
        await _api.fetchSessions(_backendUrl, agentId),
      );
      if (!mounted) {
        return;
      }
      setState(() {
        _sessionsByAgent[agentId] = sessions;
        final label = _agents
            .where((agent) => agent.id == agentId)
            .map((agent) => agent.displayLabel)
            .fold<String>(agentId, (_, value) => value);
        _notice = "Loaded ${sessions.length} session(s) for $label.";
      });
    }, clearNotice: false);
  }

  Future<void> _refreshSelectedAgentSessions() async {
    final agentId = _selectedAgentId;
    if (agentId == null) {
      return;
    }
    await _runBusy(() async {
      final sessions = _sortSessions(
        await _api.fetchSessions(_backendUrl, agentId),
      );
      if (!mounted) {
        return;
      }
      setState(() {
        _sessionsByAgent[agentId] = sessions;
        _notice = "Sessions refreshed.";
      });
    }, clearNotice: true);
  }

  Future<void> _refreshHomeWorkflow() async {
    _backendUrl = await _preferences.loadBackendUrl();
    await _refreshAgents(silent: true);
    if (_selectedAgentId != null) {
      await _refreshSelectedAgentSessions();
    }
  }

  Future<void> _openSettings() async {
    final changed = await Navigator.of(context).pushNamed(LinkoRoutes.settings);
    if (!mounted) {
      return;
    }
    if (changed == true) {
      await _refreshHomeWorkflow();
    }
  }

  Future<void> _openCreateSession() async {
    final agent = _selectedAgent;
    if (agent == null) {
      return;
    }
    final result = await Navigator.of(context).pushNamed(
      LinkoRoutes.createSession,
      arguments: CreateSessionRoutePayload(
        backendUrl: _backendUrl,
        agent: agent,
      ),
    );
    if (!mounted) {
      return;
    }
    if (result is LinkoSessionSummary) {
      _upsertSession(agent.id, result);
      setState(() {
        _notice = "Created session ${result.displayTitle}.";
      });
    }
  }

  Future<void> _openWorkspace(LinkoSessionSummary session) async {
    final agentId = _selectedAgentId ?? session.agentId;
    if (agentId.isEmpty) {
      return;
    }
    final result = await Navigator.of(context).pushNamed(
      LinkoRoutes.workspace,
      arguments: WorkspaceRoutePayload(
        backendUrl: _backendUrl,
        agentId: agentId,
        session: session,
      ),
    );
    if (!mounted) {
      return;
    }
    if (result is LinkoSessionSummary) {
      _upsertSession(agentId, result);
      setState(() {
        _notice = "Updated ${result.displayTitle}.";
      });
    }
  }

  void _upsertSession(String agentId, LinkoSessionSummary session) {
    final entries = List<LinkoSessionSummary>.from(
      _sessionsByAgent[agentId] ?? const [],
    );
    final index = entries.indexWhere(
      (entry) => entry.sessionId == session.sessionId,
    );
    if (index == -1) {
      entries.insert(0, session);
    } else {
      final current = entries[index];
      entries[index] = current.copyWith(
        title: session.title ?? current.title,
        cwd: session.cwd ?? current.cwd,
        updatedAt: session.updatedAt ?? current.updatedAt,
        source: session.source ?? current.source,
        raw: session.raw.isEmpty ? current.raw : session.raw,
      );
    }
    _sessionsByAgent[agentId] = _sortSessions(entries);
  }

  List<LinkoSessionSummary> _sortSessions(List<LinkoSessionSummary> sessions) {
    final sorted = List<LinkoSessionSummary>.from(sessions);
    sorted.sort((left, right) {
      final rightUpdatedAt = right.updatedAtDateTime;
      final leftUpdatedAt = left.updatedAtDateTime;
      if (leftUpdatedAt != null && rightUpdatedAt != null) {
        final updatedCompare = rightUpdatedAt.compareTo(leftUpdatedAt);
        if (updatedCompare != 0) {
          return updatedCompare;
        }
      } else if (rightUpdatedAt != null) {
        return 1;
      } else if (leftUpdatedAt != null) {
        return -1;
      }

      final cwdCompare = left.displayCwd.toLowerCase().compareTo(
        right.displayCwd.toLowerCase(),
      );
      if (cwdCompare != 0) {
        return cwdCompare;
      }
      return left.displayTitle.toLowerCase().compareTo(
        right.displayTitle.toLowerCase(),
      );
    });
    return sorted;
  }

  Future<void> _runBusy(
    Future<void> Function() action, {
    required bool clearNotice,
  }) async {
    if (!mounted) {
      return;
    }
    setState(() {
      _isBusy = true;
      _error = null;
      if (clearNotice) {
        _notice = null;
      }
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

  String _cleanError(Object error) {
    return error.toString().replaceFirst("Exception: ", "");
  }

  @override
  Widget build(BuildContext context) {
    final selectedAgent = _selectedAgent;
    final sessions = _sessionsForSelectedAgent;
    final groupedSessions = _groupSessionsByCwd(sessions);
    final bottomInset = MediaQuery.paddingOf(context).bottom;

    return LinkoShell(
      title: "Linko",
      isBlocking: _isBusy,
      headerBackgroundColor: Colors.black,
      headerForegroundColor: Colors.white,
      actions: [
        IconButton(
          tooltip: "Settings",
          onPressed: _openSettings,
          icon: const Icon(Icons.tune),
        ),
        IconButton(
          tooltip: "Refresh",
          onPressed: _isBusy ? null : _refreshHomeWorkflow,
          icon: const Icon(Icons.refresh),
        ),
      ],
      floatingActionButton: selectedAgent == null
          ? null
          : FloatingActionButton.extended(
              onPressed: _openCreateSession,
              label: const Text("New session"),
              icon: const Icon(Icons.add_comment_outlined),
            ),
      child: RefreshIndicator(
        onRefresh: _refreshHomeWorkflow,
        child: ListView(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          padding: EdgeInsets.only(bottom: 120 + bottomInset),
          children: [
            if (_error != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
                child: _Banner(text: _error!, isError: true),
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 14, 20, 0),
              child: const _SectionHeader(
                title: "Agents",
                subtitle: "Choose a runtime.",
              ),
            ),
            const SizedBox(height: 12),
            if (_isBootstrapping)
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 20),
                child: LinearProgressIndicator(),
              )
            else if (_agents.isEmpty)
              EmptyStatePanel(
                title: "No agents available",
                body:
                    "Open Settings, confirm the backend URL, then refresh once the desktop server is running.",
                actionLabel: "Open settings",
                onAction: _openSettings,
              )
            else
              SizedBox(
                height: 114,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  itemCount: _agents.length,
                  separatorBuilder: (_, _) => const SizedBox(width: 12),
                  itemBuilder: (context, index) {
                    final agent = _agents[index];
                    return SizedBox(
                      width: 188,
                      child: _AgentTile(
                        agent: agent,
                        selected: agent.id == selectedAgent?.id,
                        enabled: !_isBusy && agent.available,
                        onTap: () => _selectAgent(agent.id),
                      ),
                    );
                  },
                ),
              ),
            const SizedBox(height: 22),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: _SectionHeader(
                title: selectedAgent == null
                    ? "Sessions"
                    : selectedAgent.displayLabel,
                subtitle: selectedAgent == null
                    ? "Pick an agent to load its workspaces."
                    : "Sessions grouped by working directory.",
                action: selectedAgent == null
                    ? null
                    : TextButton(
                        onPressed: _isBusy ? null : _refreshSelectedAgentSessions,
                        child: const Text("Refresh"),
                      ),
              ),
            ),
            const SizedBox(height: 12),
            if (selectedAgent == null)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: EmptyStatePanel(
                  title: "Choose an agent",
                  body: "Pick a runtime to load its sessions.",
                  actionLabel: "Open settings",
                  onAction: _openSettings,
                ),
              )
            else if (!_hasLoadedSessionsForSelectedAgent && _isBusy)
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 20),
                child: LinearProgressIndicator(),
              )
            else if (groupedSessions.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: EmptyStatePanel(
                  title: "No sessions yet",
                  body:
                      "Create the first session for ${selectedAgent.displayLabel} to start a workspace from this device.",
                  actionLabel: "New session",
                  onAction: _openCreateSession,
                ),
              )
            else
              ...groupedSessions.map(
                (entry) => Padding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 14),
                  child: _SessionGroupCard(
                    cwd: entry.cwd,
                    sessions: entry.sessions,
                    expanded: _expandedGroups.contains(entry.cwd),
                    onToggleExpanded: () {
                      setState(() {
                        if (_expandedGroups.contains(entry.cwd)) {
                          _expandedGroups.remove(entry.cwd);
                        } else {
                          _expandedGroups.add(entry.cwd);
                        }
                      });
                    },
                    onTap: _openWorkspace,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({
    required this.title,
    required this.subtitle,
    this.action,
  });

  final String title;
  final String subtitle;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: 4),
              Text(
                subtitle,
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
        if (action != null) action!,
      ],
    );
  }
}

class _AgentTile extends StatelessWidget {
  const _AgentTile({
    required this.agent,
    required this.selected,
    required this.enabled,
    required this.onTap,
  });

  final LinkoAgentStatus agent;
  final bool selected;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final stateColor = agent.available ? const Color(0xFF118A43) : scheme.error;
    final stateLabel = agent.runtimeState;

    return AnimatedOpacity(
      duration: const Duration(milliseconds: 180),
      opacity: enabled ? 1 : 0.68,
      child: InkWell(
        borderRadius: BorderRadius.circular(22),
        onTap: enabled ? onTap : null,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(22),
            border: Border.all(
              color: selected
                  ? scheme.primary.withValues(alpha: 0.26)
                  : scheme.outline.withValues(alpha: 0.45),
              width: selected ? 1.2 : 1,
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: selected ? 0.045 : 0.025),
                blurRadius: selected ? 22 : 16,
                offset: const Offset(0, 10),
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                agent.displayLabel,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              Row(
                children: [
                  Container(
                    width: 8,
                    height: 8,
                    decoration: BoxDecoration(
                      color: stateColor,
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      stateLabel,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SessionGroupCard extends StatelessWidget {
  const _SessionGroupCard({
    required this.cwd,
    required this.sessions,
    required this.expanded,
    required this.onToggleExpanded,
    required this.onTap,
  });

  final String cwd;
  final List<LinkoSessionSummary> sessions;
  final bool expanded;
  final VoidCallback onToggleExpanded;
  final ValueChanged<LinkoSessionSummary> onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(30),
        border: Border.all(color: scheme.outline.withValues(alpha: 0.45)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.025),
            blurRadius: 16,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          InkWell(
            borderRadius: const BorderRadius.vertical(top: Radius.circular(30)),
            onTap: onToggleExpanded,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      color: scheme.primary.withValues(alpha: 0.08),
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: Icon(
                      expanded ? Icons.folder_open_outlined : Icons.folder_outlined,
                      color: scheme.primary,
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _displayCwdName(cwd),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                        const SizedBox(height: 4),
                        Text(
                          cwd,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          "${sessions.length} session(s)",
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.bodySmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      _StatusChip(
                        label: "${sessions.length}",
                        color: scheme.primary,
                      ),
                      const SizedBox(height: 10),
                      Icon(
                        expanded ? Icons.expand_less : Icons.expand_more,
                        color: scheme.onSurfaceVariant,
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          if (expanded) const Divider(height: 1),
          if (expanded) ...sessions.asMap().entries.map((entry) {
            final index = entry.key;
            final session = entry.value;
            return Column(
              children: [
                InkWell(
                  onTap: () => onTap(session),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                _sessionListTitle(session),
                                style: Theme.of(context).textTheme.titleMedium,
                              ),
                              const SizedBox(height: 4),
                              Text(
                                _sessionListSubtitle(
                                  session,
                                  index: index,
                                  total: sessions.length,
                                ),
                                style: Theme.of(context).textTheme.bodySmall
                                    ?.copyWith(
                                      color: scheme.onSurfaceVariant,
                                    ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 10),
                        const Icon(Icons.chevron_right),
                      ],
                    ),
                  ),
                ),
                if (index != sessions.length - 1) const Divider(height: 1),
              ],
            );
          }),
        ],
      ),
    );
  }
}

class _StatusChip extends StatelessWidget {
  const _StatusChip({required this.label, required this.color});

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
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

List<_SessionGroup> _groupSessionsByCwd(List<LinkoSessionSummary> sessions) {
  final grouped = <String, List<LinkoSessionSummary>>{};
  for (final session in sessions) {
    final key = session.displayCwd;
    grouped.putIfAbsent(key, () => <LinkoSessionSummary>[]).add(session);
  }

  final groups = grouped.entries
      .map(
        (entry) => _SessionGroup(
          cwd: entry.key,
          sessions: _sortGroupSessions(entry.value),
        ),
      )
      .toList();

  groups.sort((left, right) {
    final rightUpdatedAt = right.mostRecentSession?.updatedAtDateTime;
    final leftUpdatedAt = left.mostRecentSession?.updatedAtDateTime;
    if (leftUpdatedAt != null && rightUpdatedAt != null) {
      final compare = rightUpdatedAt.compareTo(leftUpdatedAt);
      if (compare != 0) {
        return compare;
      }
    } else if (rightUpdatedAt != null) {
      return 1;
    } else if (leftUpdatedAt != null) {
      return -1;
    }
    return left.cwd.toLowerCase().compareTo(right.cwd.toLowerCase());
  });

  return groups;
}

String _displayCwdName(String cwd) {
  final normalized = cwd.replaceAll("\\", "/");
  final parts = normalized
      .split("/")
      .where((entry) => entry.trim().isNotEmpty)
      .toList();
  if (parts.isEmpty) {
    return cwd;
  }
  return parts.last;
}

String _sessionListTitle(LinkoSessionSummary session) {
  final dateTime = session.updatedAtDateTime;
  if (dateTime == null) {
    return "Session ${_shortSessionRef(session.sessionId)}";
  }

  final now = DateTime.now();
  final local = dateTime.toLocal();
  final today = DateTime(now.year, now.month, now.day);
  final targetDay = DateTime(local.year, local.month, local.day);
  final difference = today.difference(targetDay).inDays;

  if (difference == 0) {
    return "Today, ${_formatTime(local)}";
  }
  if (difference == 1) {
    return "Yesterday, ${_formatTime(local)}";
  }
  if (now.year == local.year) {
    return "${_monthLabel(local.month)} ${local.day}, ${_formatTime(local)}";
  }
  return "${_monthLabel(local.month)} ${local.day} ${local.year}, ${_formatTime(local)}";
}

String _sessionListSubtitle(
  LinkoSessionSummary session, {
  required int index,
  required int total,
}) {
  if (index == 0) {
    return total > 1
        ? "Latest session in this workspace"
        : "Most recent session in this workspace";
  }
  if (session.updatedAtDateTime != null) {
    return "Earlier session";
  }
  return "Session ${_shortSessionRef(session.sessionId)}";
}

String _shortSessionRef(String sessionId) {
  final cleaned = sessionId.trim();
  if (cleaned.length <= 6) {
    return cleaned.isEmpty ? "unknown" : cleaned;
  }
  return cleaned.substring(cleaned.length - 6);
}

String _formatTime(DateTime value) {
  final hour = value.hour % 12 == 0 ? 12 : value.hour % 12;
  final minute = value.minute.toString().padLeft(2, "0");
  final period = value.hour >= 12 ? "PM" : "AM";
  return "$hour:$minute $period";
}

String _monthLabel(int month) {
  const labels = [
    "Jan",
    "Feb",
    "Mar",
    "Apr",
    "May",
    "Jun",
    "Jul",
    "Aug",
    "Sep",
    "Oct",
    "Nov",
    "Dec",
  ];
  return labels[month - 1];
}

List<LinkoSessionSummary> _sortGroupSessions(List<LinkoSessionSummary> sessions) {
  final sorted = List<LinkoSessionSummary>.from(sessions);
  sorted.sort((left, right) {
    final rightUpdatedAt = right.updatedAtDateTime;
    final leftUpdatedAt = left.updatedAtDateTime;
    if (leftUpdatedAt != null && rightUpdatedAt != null) {
      final compare = rightUpdatedAt.compareTo(leftUpdatedAt);
      if (compare != 0) {
        return compare;
      }
    } else if (rightUpdatedAt != null) {
      return 1;
    } else if (leftUpdatedAt != null) {
      return -1;
    }
    return left.displayTitle.toLowerCase().compareTo(
      right.displayTitle.toLowerCase(),
    );
  });
  return sorted;
}

class _SessionGroup {
  const _SessionGroup({required this.cwd, required this.sessions});

  final String cwd;
  final List<LinkoSessionSummary> sessions;

  LinkoSessionSummary? get mostRecentSession =>
      sessions.isEmpty ? null : sessions.first;
}

class _Banner extends StatelessWidget {
  const _Banner({required this.text, required this.isError});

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
