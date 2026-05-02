import "linko_models.dart";

abstract final class LinkoRoutes {
  static const home = "/";
  static const settings = "/settings";
  static const createSession = "/create-session";
  static const workspace = "/workspace";
}

class CreateSessionRoutePayload {
  const CreateSessionRoutePayload({
    required this.backendUrl,
    required this.agent,
  });

  final String backendUrl;
  final LinkoAgentStatus agent;
}

class WorkspaceRoutePayload {
  const WorkspaceRoutePayload({
    required this.backendUrl,
    required this.agentId,
    required this.session,
  });

  final String backendUrl;
  final String agentId;
  final LinkoSessionSummary session;
}
