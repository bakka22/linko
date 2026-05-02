import "dart:async";
import "dart:convert";

import "package:http/http.dart" as http;

import "../models/linko_models.dart";

class LinkoApiException implements Exception {
  LinkoApiException(this.message);

  final String message;

  @override
  String toString() => message;
}

class LinkoApiService {
  LinkoApiService({http.Client? client}) : _client = client ?? http.Client();

  final http.Client _client;

  Future<List<LinkoAgentStatus>> fetchAgents(String baseUrl) async {
    final payload = await _get(baseUrl, "/api/agents");
    final agents = payload["agents"];
    if (agents is! List) {
      return const [];
    }
    return agents
        .map((entry) => LinkoAgentStatus.fromJson(_asMap(entry)))
        .where((entry) => entry.id.isNotEmpty)
        .toList();
  }

  Future<void> connectAgent(String baseUrl, String agentId) async {
    await _post(baseUrl, "/api/agents/$agentId/connect");
  }

  Future<List<LinkoSessionSummary>> fetchSessions(
    String baseUrl,
    String agentId,
  ) async {
    final payload = await _post(baseUrl, "/api/agents/$agentId/sessions");
    final sessions = payload["sessions"];
    if (sessions is! List) {
      return const [];
    }
    return sessions
        .map((entry) => LinkoSessionSummary.fromJson(_asMap(entry)))
        .where((entry) => entry.sessionId.isNotEmpty)
        .toList();
  }

  Future<LinkoSessionSummary> createSession(
    String baseUrl,
    String agentId, {
    required String cwd,
    String? title,
    required bool createIfMissing,
  }) async {
    final payload = await _post(
      baseUrl,
      "/api/agents/$agentId/sessions/new",
      body: {
        "cwd": cwd,
        if (title != null && title.trim().isNotEmpty) "title": title.trim(),
        "createIfMissing": createIfMissing,
      },
    );
    return LinkoSessionSummary.fromJson(_asMap(payload["session"]));
  }

  Future<LinkoDirectoryListing> fetchDirectories(
    String baseUrl, {
    required String path,
  }) async {
    final payload = await _get(
      baseUrl,
      "/api/fs/list?path=${Uri.encodeQueryComponent(path)}",
    );
    return LinkoDirectoryListing.fromJson(payload);
  }

  Future<LinkoTranscriptView> loadTranscript(
    String baseUrl,
    String agentId,
    LinkoSessionSummary session,
  ) async {
    LinkoApiException? lastError;

    for (var attempt = 0; attempt < 4; attempt++) {
      try {
        final payload = await _post(
          baseUrl,
          "/api/agents/$agentId/sessions/${Uri.encodeComponent(session.sessionId)}/transcript",
          body: {
            "cwd": session.cwd,
            "title": session.title,
          },
        );
        return LinkoTranscriptView.fromJson(_asMap(payload["transcript"]));
      } on LinkoApiException catch (error) {
        lastError = error;
        if (!_shouldRetryTranscriptLoad(error.message) || attempt == 3) {
          rethrow;
        }
        await Future<void>.delayed(
          Duration(milliseconds: 350 * (attempt + 1)),
        );
      }
    }

    throw lastError ?? LinkoApiException("Unable to load transcript.");
  }

  Future<LinkoTranscriptView?> fetchLive(
    String baseUrl,
    String agentId,
    String sessionId,
  ) async {
    final payload = await _get(
      baseUrl,
      "/api/agents/$agentId/sessions/${Uri.encodeComponent(sessionId)}/live?t=${DateTime.now().millisecondsSinceEpoch}",
    );
    final transcript = payload["transcript"];
    if (transcript == null) {
      return null;
    }
    return LinkoTranscriptView.fromJson(_asMap(transcript));
  }

  Future<void> sendPrompt(
    String baseUrl,
    String agentId,
    LinkoSessionSummary session,
    String prompt,
  ) async {
    await _post(
      baseUrl,
      "/api/agents/$agentId/sessions/${Uri.encodeComponent(session.sessionId)}/prompt",
      body: {
        "prompt": prompt,
        "cwd": session.cwd,
        "title": session.title,
      },
    );
  }

  Future<void> cancelPrompt(
    String baseUrl,
    String agentId,
    String sessionId,
  ) async {
    await _post(
      baseUrl,
      "/api/agents/$agentId/sessions/${Uri.encodeComponent(sessionId)}/cancel",
    );
  }

  Future<List<LinkoPermissionRequest>> fetchPermissions(String baseUrl) async {
    final payload = await _get(baseUrl, "/api/permissions");
    final permissions = payload["permissions"];
    if (permissions is! List) {
      return const [];
    }
    return permissions
        .map((entry) => LinkoPermissionRequest.fromJson(_asMap(entry)))
        .where((entry) => entry.requestId.isNotEmpty)
        .toList();
  }

  Future<void> resolvePermission(
    String baseUrl,
    String agentId,
    String requestId, {
    required String optionId,
  }) async {
    await _post(
      baseUrl,
      "/api/agents/$agentId/permissions/${Uri.encodeComponent(requestId)}/resolve",
      body: {"optionId": optionId},
    );
  }

  Future<LinkoTranscriptView?> setSessionConfigOption(
    String baseUrl,
    String agentId,
    String sessionId, {
    required String optionId,
    required String value,
  }) async {
    final payload = await _post(
      baseUrl,
      "/api/agents/$agentId/sessions/${Uri.encodeComponent(sessionId)}/config",
      body: {"optionId": optionId, "value": value},
    );
    final transcript = payload["transcript"];
    if (transcript == null) {
      return null;
    }
    return LinkoTranscriptView.fromJson(_asMap(transcript));
  }

  Future<LinkoTranscriptView?> setSessionMode(
    String baseUrl,
    String agentId,
    String sessionId, {
    required String modeId,
  }) async {
    final payload = await _post(
      baseUrl,
      "/api/agents/$agentId/sessions/${Uri.encodeComponent(sessionId)}/mode",
      body: {"modeId": modeId},
    );
    final transcript = payload["transcript"];
    if (transcript == null) {
      return null;
    }
    return LinkoTranscriptView.fromJson(_asMap(transcript));
  }

  Stream<LinkoWorkspaceSnapshot> streamWorkspace(
    String baseUrl,
    String agentId,
    String sessionId,
  ) async* {
    final request = http.Request(
      "GET",
      _uri(
        baseUrl,
        "/api/agents/$agentId/sessions/${Uri.encodeComponent(sessionId)}/stream",
      ),
    );
    request.headers["accept"] = "text/event-stream";

    final response = await _client.send(request);
    if (response.statusCode >= 400) {
      final body = await response.stream.bytesToString();
      final payload = _asMap(body.isEmpty ? null : jsonDecode(body));
      throw LinkoApiException(
        payload["error"]?.toString() ?? "Request failed.",
      );
    }

    var eventName = "message";
    final dataLines = <String>[];

    await for (final line in response.stream
        .transform(utf8.decoder)
        .transform(const LineSplitter())) {
      if (line.isEmpty) {
        if (eventName == "workspace" && dataLines.isNotEmpty) {
          final payload = jsonDecode(dataLines.join("\n")) as Object?;
          yield LinkoWorkspaceSnapshot.fromJson(_asMap(payload));
        }
        eventName = "message";
        dataLines.clear();
        continue;
      }

      if (line.startsWith(":")) {
        continue;
      }

      if (line.startsWith("event:")) {
        eventName = line.substring(6).trim();
        continue;
      }

      if (line.startsWith("data:")) {
        dataLines.add(line.substring(5).trimLeft());
      }
    }
  }

  void dispose() {
    _client.close();
  }

  Future<Map<String, dynamic>> _get(String baseUrl, String route) async {
    final response = await _client.get(_uri(baseUrl, route));
    return _decode(response);
  }

  Future<Map<String, dynamic>> _post(
    String baseUrl,
    String route, {
    Map<String, dynamic>? body,
  }) async {
    final response = await _client.post(
      _uri(baseUrl, route),
      headers: body == null ? null : {"content-type": "application/json"},
      body: body == null ? null : jsonEncode(body),
    );
    return _decode(response);
  }

  Uri _uri(String baseUrl, String route) {
    final normalizedBase = baseUrl.trim().replaceFirst(RegExp(r"/+$"), "");
    final normalizedRoute = route.startsWith("/") ? route : "/$route";
    return Uri.parse("$normalizedBase$normalizedRoute");
  }

  Map<String, dynamic> _decode(http.Response response) {
    final decoded = response.body.isEmpty
        ? <String, dynamic>{}
        : jsonDecode(response.body) as Object?;
    final payload = _asMap(decoded);
    if (response.statusCode >= 400) {
      throw LinkoApiException(
        payload["error"]?.toString() ?? "Request failed.",
      );
    }
    return payload;
  }

  bool _shouldRetryTranscriptLoad(String message) {
    final normalized = message.toLowerCase();
    return normalized.contains("resource not found") ||
        normalized.contains("not found");
  }
}

Map<String, dynamic> _asMap(Object? value) {
  if (value is Map<String, dynamic>) {
    return value;
  }
  if (value is Map) {
    return value.map((key, entry) => MapEntry(key.toString(), entry));
  }
  return <String, dynamic>{};
}
