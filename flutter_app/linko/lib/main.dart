import "package:flutter/material.dart";

import "app/theme.dart";
import "models/route_payloads.dart";
import "screens/add_connection_screen.dart";
import "screens/create_session_screen.dart";
import "screens/home_screen.dart";
import "screens/runtime_workspace_screen.dart";

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const LinkoApp());
}

class LinkoApp extends StatelessWidget {
  const LinkoApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: "Linko",
      debugShowCheckedModeBanner: false,
      theme: buildLinkoTheme(),
      initialRoute: LinkoRoutes.home,
      routes: {
        LinkoRoutes.home: (_) => const HomeScreen(),
        LinkoRoutes.settings: (_) => const AddConnectionScreen(),
      },
      onGenerateRoute: (settings) {
        switch (settings.name) {
          case LinkoRoutes.createSession:
            final payload = settings.arguments;
            if (payload is! CreateSessionRoutePayload) {
              return MaterialPageRoute(
                builder: (_) => const _RouteErrorScreen(
                  message: "Missing create-session route payload.",
                ),
              );
            }
            return MaterialPageRoute(
              settings: settings,
              builder: (_) => CreateSessionScreen(payload: payload),
            );
          case LinkoRoutes.workspace:
            final payload = settings.arguments;
            if (payload is! WorkspaceRoutePayload) {
              return MaterialPageRoute(
                builder: (_) => const _RouteErrorScreen(
                  message: "Missing workspace route payload.",
                ),
              );
            }
            return MaterialPageRoute(
              settings: settings,
              builder: (_) => RuntimeWorkspaceScreen(payload: payload),
            );
          default:
            return null;
        }
      },
    );
  }
}

class _RouteErrorScreen extends StatelessWidget {
  const _RouteErrorScreen({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(message, textAlign: TextAlign.center),
        ),
      ),
    );
  }
}
