class LinkoAgentStatus {
  LinkoAgentStatus({
    required this.id,
    required this.label,
    required this.available,
    required this.runtimeState,
    this.availabilityReason,
    this.protocolVersion,
    this.lastError,
  });

  final String id;
  final String label;
  final bool available;
  final String runtimeState;
  final String? availabilityReason;
  final String? protocolVersion;
  final String? lastError;

  String get displayLabel =>
      _normalizedText(label) ?? _normalizedText(id) ?? "Agent";

  factory LinkoAgentStatus.fromJson(Map<String, dynamic> json) {
    return LinkoAgentStatus(
      id: json["id"]?.toString() ?? "",
      label:
          _normalizedText(json["label"]?.toString()) ??
          _normalizedText(json["name"]?.toString()) ??
          _normalizedText(json["id"]?.toString()) ??
          "Agent",
      available: json["available"] == true,
      runtimeState: json["runtimeState"]?.toString() ?? "unknown",
      availabilityReason: _normalizedText(
        json["availabilityReason"]?.toString(),
      ),
      protocolVersion: json["protocolVersion"]?.toString(),
      lastError: _normalizedText(json["lastError"]?.toString()),
    );
  }
}

class LinkoSessionSummary {
  LinkoSessionSummary({
    required this.agentId,
    required this.sessionId,
    this.title,
    this.cwd,
    this.updatedAt,
    this.source,
    this.raw = const {},
  });

  final String agentId;
  final String sessionId;
  final String? title;
  final String? cwd;
  final String? updatedAt;
  final String? source;
  final Map<String, dynamic> raw;

  String get displayTitle =>
      _normalizedText(title) ??
      _normalizedText(sessionId) ??
      "Untitled session";

  String get displayCwd =>
      _normalizedText(cwd) ??
      _normalizedText(raw["cwd"]?.toString()) ??
      "No working directory";

  String get displayCwdName {
    final value = displayCwd.replaceAll("\\", "/");
    final parts = value.split("/").where((entry) => entry.trim().isNotEmpty).toList();
    return parts.isEmpty ? displayCwd : parts.last;
  }

  DateTime? get updatedAtDateTime => _parseDateTime(updatedAt);

  LinkoSessionSummary copyWith({
    String? title,
    String? cwd,
    String? updatedAt,
    String? source,
    Map<String, dynamic>? raw,
  }) {
    return LinkoSessionSummary(
      agentId: agentId,
      sessionId: sessionId,
      title: title ?? this.title,
      cwd: cwd ?? this.cwd,
      updatedAt: updatedAt ?? this.updatedAt,
      source: source ?? this.source,
      raw: raw ?? this.raw,
    );
  }

  factory LinkoSessionSummary.fromJson(Map<String, dynamic> json) {
    return LinkoSessionSummary(
      agentId: json["agentId"]?.toString() ?? "",
      sessionId: json["sessionId"]?.toString() ?? "",
      title: _normalizedText(json["title"]?.toString()),
      cwd: _normalizedText(json["cwd"]?.toString()),
      updatedAt: _normalizedText(json["updatedAt"]?.toString()),
      source: _normalizedText(json["source"]?.toString()),
      raw: _asMap(json["raw"]),
    );
  }
}

class LinkoDirectoryEntry {
  LinkoDirectoryEntry({required this.name, required this.path});

  final String name;
  final String path;

  factory LinkoDirectoryEntry.fromJson(Map<String, dynamic> json) {
    return LinkoDirectoryEntry(
      name: _normalizedText(json["name"]?.toString()) ?? "Folder",
      path: _normalizedText(json["path"]?.toString()) ?? "",
    );
  }
}

class LinkoDirectoryListing {
  LinkoDirectoryListing({
    required this.root,
    required this.current,
    required this.entries,
    this.parent,
  });

  final String root;
  final String current;
  final String? parent;
  final List<LinkoDirectoryEntry> entries;

  factory LinkoDirectoryListing.fromJson(Map<String, dynamic> json) {
    final entriesJson = json["entries"];
    return LinkoDirectoryListing(
      root: _normalizedText(json["root"]?.toString()) ?? "D:\\",
      current: _normalizedText(json["current"]?.toString()) ?? "D:\\",
      parent: _normalizedText(json["parent"]?.toString()),
      entries: entriesJson is List
          ? entriesJson
                .map((entry) => LinkoDirectoryEntry.fromJson(_asMap(entry)))
                .where((entry) => entry.path.isNotEmpty)
                .toList()
          : const [],
    );
  }
}

class LinkoTranscriptMessage {
  LinkoTranscriptMessage({required this.role, required this.text});

  final String role;
  final String text;

  factory LinkoTranscriptMessage.fromJson(Map<String, dynamic> json) {
    return LinkoTranscriptMessage(
      role: json["role"]?.toString() ?? "assistant",
      text: json["text"]?.toString() ?? "",
    );
  }
}

class LinkoConfigChoice {
  LinkoConfigChoice({
    required this.value,
    required this.name,
    this.description,
  });

  final String value;
  final String name;
  final String? description;

  factory LinkoConfigChoice.fromJson(Map<String, dynamic> json) {
    return LinkoConfigChoice(
      value: json["value"]?.toString() ?? "",
      name: json["name"]?.toString() ?? json["value"]?.toString() ?? "",
      description: json["description"]?.toString(),
    );
  }
}

class LinkoConfigOption {
  LinkoConfigOption({
    required this.id,
    required this.name,
    required this.category,
    required this.type,
    required this.currentValue,
    required this.options,
    this.description,
  });

  final String id;
  final String name;
  final String category;
  final String type;
  final String currentValue;
  final List<LinkoConfigChoice> options;
  final String? description;

  factory LinkoConfigOption.fromJson(Map<String, dynamic> json) {
    final optionsJson = json["options"];
    return LinkoConfigOption(
      id: json["id"]?.toString() ?? "",
      name: json["name"]?.toString() ?? json["id"]?.toString() ?? "Option",
      category: json["category"]?.toString() ?? "general",
      type: json["type"]?.toString() ?? "select",
      currentValue: json["currentValue"]?.toString() ?? "",
      description: json["description"]?.toString(),
      options: optionsJson is List
          ? optionsJson
                .map((entry) => LinkoConfigChoice.fromJson(_asMap(entry)))
                .where((entry) => entry.value.isNotEmpty)
                .toList()
          : const [],
    );
  }
}

class LinkoModeInfo {
  LinkoModeInfo({required this.id, required this.name, this.description});

  final String id;
  final String name;
  final String? description;

  factory LinkoModeInfo.fromJson(Map<String, dynamic> json) {
    return LinkoModeInfo(
      id: json["id"]?.toString() ?? "",
      name: json["name"]?.toString() ?? json["id"]?.toString() ?? "Mode",
      description: json["description"]?.toString(),
    );
  }
}

class LinkoModesMetadata {
  LinkoModesMetadata({
    required this.currentModeId,
    required this.availableModes,
  });

  final String currentModeId;
  final List<LinkoModeInfo> availableModes;

  factory LinkoModesMetadata.fromJson(Map<String, dynamic> json) {
    final modesJson = json["availableModes"];
    return LinkoModesMetadata(
      currentModeId: json["currentModeId"]?.toString() ?? "",
      availableModes: modesJson is List
          ? modesJson
                .map((entry) => LinkoModeInfo.fromJson(_asMap(entry)))
                .where((entry) => entry.id.isNotEmpty)
                .toList()
          : const [],
    );
  }
}

class LinkoTranscriptView {
  LinkoTranscriptView({
    required this.agentId,
    required this.sessionId,
    required this.messages,
    required this.rawEventCount,
    this.title,
    this.cwd,
    this.sessionMetadata = const {},
    this.turnStatus,
    this.lastStopReason,
    this.lastError,
  });

  final String agentId;
  final String sessionId;
  final String? title;
  final String? cwd;
  final Map<String, dynamic> sessionMetadata;
  final List<LinkoTranscriptMessage> messages;
  final int rawEventCount;
  final String? turnStatus;
  final String? lastStopReason;
  final String? lastError;

  List<LinkoConfigOption> get configOptions {
    final raw = sessionMetadata["configOptions"];
    if (raw is! List) {
      return const [];
    }
    return raw
        .map((entry) => LinkoConfigOption.fromJson(_asMap(entry)))
        .where((entry) => entry.id.isNotEmpty)
        .toList();
  }

  LinkoModesMetadata? get modes {
    final raw = sessionMetadata["modes"];
    if (raw is! Map) {
      return null;
    }
    return LinkoModesMetadata.fromJson(_asMap(raw));
  }

  LinkoTranscriptView copyWith({
    String? title,
    String? cwd,
    Map<String, dynamic>? sessionMetadata,
    List<LinkoTranscriptMessage>? messages,
    int? rawEventCount,
    String? turnStatus,
    String? lastStopReason,
    String? lastError,
  }) {
    return LinkoTranscriptView(
      agentId: agentId,
      sessionId: sessionId,
      title: title ?? this.title,
      cwd: cwd ?? this.cwd,
      sessionMetadata: sessionMetadata ?? this.sessionMetadata,
      messages: messages ?? this.messages,
      rawEventCount: rawEventCount ?? this.rawEventCount,
      turnStatus: turnStatus ?? this.turnStatus,
      lastStopReason: lastStopReason ?? this.lastStopReason,
      lastError: lastError ?? this.lastError,
    );
  }

  factory LinkoTranscriptView.fromJson(Map<String, dynamic> json) {
    final messagesJson = json["messages"];
    return LinkoTranscriptView(
      agentId: json["agentId"]?.toString() ?? "",
      sessionId: json["sessionId"]?.toString() ?? "",
      title: json["title"]?.toString(),
      cwd: json["cwd"]?.toString(),
      sessionMetadata: _asMap(json["sessionMetadata"]),
      messages: messagesJson is List
          ? messagesJson
                .map((entry) => LinkoTranscriptMessage.fromJson(_asMap(entry)))
                .toList()
          : const [],
      rawEventCount: _asInt(json["rawEventCount"]),
      turnStatus: json["turnStatus"]?.toString(),
      lastStopReason: json["lastStopReason"]?.toString(),
      lastError: json["lastError"]?.toString(),
    );
  }
}

class LinkoPermissionOption {
  LinkoPermissionOption({
    required this.optionId,
    required this.name,
    this.kind,
    this.description,
  });

  final String optionId;
  final String name;
  final String? kind;
  final String? description;

  factory LinkoPermissionOption.fromJson(Map<String, dynamic> json) {
    return LinkoPermissionOption(
      optionId: json["optionId"]?.toString() ?? "",
      name: json["name"]?.toString() ?? json["optionId"]?.toString() ?? "",
      kind: json["kind"]?.toString(),
      description: json["description"]?.toString(),
    );
  }
}

class LinkoPermissionRequest {
  LinkoPermissionRequest({
    required this.requestId,
    required this.agentId,
    required this.sessionId,
    required this.requestedAt,
    required this.options,
    this.toolCall = const {},
    this.status,
  });

  final String requestId;
  final String agentId;
  final String sessionId;
  final String requestedAt;
  final List<LinkoPermissionOption> options;
  final Map<String, dynamic> toolCall;
  final String? status;

  String get toolLabel {
    final values = [
      _permissionHeadlineFromReason(_readString(toolCall, "reason")),
      _readString(toolCall, "title"),
      _readString(toolCall, "kind"),
      _readString(toolCall, "toolName"),
      _readString(toolCall, "name"),
      _readString(toolCall, "toolCallId"),
    ];
    for (final value in values) {
      if (value != null && value.isNotEmpty) {
        return value;
      }
    }
    return "Permission request";
  }

  String? get permissionSummary {
    final reason = _cleanReason(_readString(toolCall, "reason"));
    if (reason != null) {
      return reason;
    }
    final description = _cleanSentence(_readString(toolCall, "description"));
    if (description != null) {
      return description;
    }
    final path = targetPath;
    if (path != null) {
      return "Allow access to $path?";
    }
    return null;
  }

  String? get targetPath {
    final values = [
      _readString(toolCall, "path"),
      _extractPathFromReason(_readString(toolCall, "reason")),
      _extractPathFromCommand(_readString(toolCall, "command")),
    ];
    for (final value in values) {
      if (value != null && value.isNotEmpty) {
        return value;
      }
    }
    return null;
  }

  String? get workingDirectory {
    return _readString(toolCall, "cwd");
  }

  String? get toolDetails {
    final values = [
      _cleanSentence(_readString(toolCall, "description")),
      _cleanSentence(_readString(toolCall, "kind")),
      _cleanSentence(_readString(toolCall, "title")),
      _cleanSentence(_readString(toolCall, "toolName")),
    ];
    for (final value in values) {
      if (value != null &&
          value.isNotEmpty &&
          value != toolLabel &&
          value != permissionSummary) {
        return value;
      }
    }
    return null;
  }

  factory LinkoPermissionRequest.fromJson(Map<String, dynamic> json) {
    final optionsJson = json["options"];
    return LinkoPermissionRequest(
      requestId: json["requestId"]?.toString() ?? "",
      agentId: json["agentId"]?.toString() ?? "",
      sessionId: json["sessionId"]?.toString() ?? "",
      requestedAt: json["requestedAt"]?.toString() ?? "",
      toolCall: _asMap(json["toolCall"]),
      status: json["status"]?.toString(),
      options: optionsJson is List
          ? optionsJson
                .map((entry) => LinkoPermissionOption.fromJson(_asMap(entry)))
                .where((entry) => entry.optionId.isNotEmpty)
                .toList()
          : const [],
    );
  }
}

String? _readString(Map<String, dynamic> map, String key) {
  final value = map[key];
  if (value == null) {
    return null;
  }
  final text = value.toString().trim();
  return text.isEmpty ? null : text;
}

String? _permissionHeadlineFromReason(String? reason) {
  if (reason == null || reason.isEmpty) {
    return null;
  }
  final lower = reason.toLowerCase();
  if (lower.contains("create")) {
    return "Create file";
  }
  if (lower.contains("delete") || lower.contains("remove")) {
    return "Delete file";
  }
  if (lower.contains("write") || lower.contains("modify") || lower.contains("edit")) {
    return "Modify file";
  }
  if (lower.contains("read")) {
    return "Read file";
  }
  if (lower.contains("run") || lower.contains("execute")) {
    return "Run command";
  }
  return null;
}

String? _cleanReason(String? reason) {
  if (reason == null || reason.isEmpty) {
    return null;
  }
  var text = reason.trim();
  final prefix = RegExp(r"^Do you want me to\s*", caseSensitive: false);
  text = text.replaceFirst(prefix, "");
  text = text.replaceFirst(RegExp(r"\?$"), "");
  if (text.isEmpty) {
    return null;
  }
  final normalized = text[0].toUpperCase() + text.substring(1);
  return "$normalized.";
}

String? _cleanSentence(String? text) {
  if (text == null || text.isEmpty) {
    return null;
  }
  final cleaned = text.trim().replaceAll(RegExp(r"\s+"), " ");
  if (cleaned.isEmpty) {
    return null;
  }
  return cleaned.length > 140 ? "${cleaned.substring(0, 137)}..." : cleaned;
}

String? _extractPathFromReason(String? reason) {
  if (reason == null || reason.isEmpty) {
    return null;
  }
  final match = RegExp(r"[A-Za-z]:\\[^?]+").firstMatch(reason);
  return match?.group(0)?.trim();
}

String? _extractPathFromCommand(String? command) {
  if (command == null || command.isEmpty) {
    return null;
  }
  final quoted = RegExp(r"'([A-Za-z]:\\[^']+)'").allMatches(command);
  for (final match in quoted) {
    final value = match.group(1);
    if (value != null &&
        value.contains("\\") &&
        !value.endsWith(".exe") &&
        !value.toLowerCase().contains("powershell")) {
      return value.trim();
    }
  }
  final plain = RegExp(r"[A-Za-z]:\\[^\s,]+").allMatches(command);
  for (final match in plain) {
    final value = match.group(0);
    if (value != null &&
        value.contains("\\") &&
        !value.endsWith(".exe") &&
        !value.toLowerCase().contains("powershell")) {
      return value.trim();
    }
  }
  return null;
}

class LinkoWorkspaceSnapshot {
  LinkoWorkspaceSnapshot({
    required this.transcript,
    required this.permissions,
  });

  final LinkoTranscriptView? transcript;
  final List<LinkoPermissionRequest> permissions;

  factory LinkoWorkspaceSnapshot.fromJson(Map<String, dynamic> json) {
    final permissionsJson = json["permissions"];
    final transcriptJson = json["transcript"];
    return LinkoWorkspaceSnapshot(
      transcript: transcriptJson == null
          ? null
          : LinkoTranscriptView.fromJson(_asMap(transcriptJson)),
      permissions: permissionsJson is List
          ? permissionsJson
                .map((entry) => LinkoPermissionRequest.fromJson(_asMap(entry)))
                .where((entry) => entry.requestId.isNotEmpty)
                .toList()
          : const [],
    );
  }
}

Map<String, dynamic> _asMap(Object? value) {
  if (value is Map<String, dynamic>) {
    return value;
  }
  if (value is Map) {
    return value.map((key, entry) => MapEntry(key.toString(), entry));
  }
  return const {};
}

String? _normalizedText(String? value) {
  if (value == null) {
    return null;
  }
  final trimmed = value.trim();
  if (trimmed.isEmpty || trimmed.toLowerCase() == "null") {
    return null;
  }
  return trimmed;
}

DateTime? _parseDateTime(String? value) {
  final normalized = _normalizedText(value);
  if (normalized == null) {
    return null;
  }
  return DateTime.tryParse(normalized)?.toUtc();
}

int _asInt(Object? value) {
  if (value is int) {
    return value;
  }
  return int.tryParse(value?.toString() ?? "") ?? 0;
}
