# Linko Migration Audit

This audit supports the Mobvibe pivot without discarding useful work already present in `flutter_app/linko`.

## Keep As-Is

- `lib/app/theme.dart`
  - visual direction is reusable
- `lib/widgets/linko_shell.dart`
  - generic shell/layout component
- `lib/widgets/feature_card.dart`
  - reusable list/action card
- `lib/widgets/empty_state_panel.dart`
  - reusable empty state UI

## Adapt To Mobvibe

- `lib/app/app.dart`
  - keep app bootstrapping structure
  - add auth provider and Mobvibe services
- `lib/screens/home_screen.dart`
  - keep as the main product shell
  - add Mobvibe auth status and entry point
- `lib/services/preferences_service.dart`
  - keep for lightweight local preferences
  - extend with gateway URL storage

## Retired Ferngeist Path

- `lib/providers/app_state.dart`
  - rewritten to Mobvibe inventory/socket/reducer state
- `lib/models/connection_source.dart`
- `lib/models/helper_models.dart`
- `lib/services/helper_api_service.dart`
- `lib/services/helper_proof_auth.dart`
- `lib/services/acp_runtime_client.dart`
- `lib/screens/helper_pair_screen.dart`
- `lib/screens/manual_server_screen.dart`
- `lib/screens/source_detail_screen.dart`

These were part of the Ferngeist/helper implementation path and have now been removed from the active app.

## Legacy Prototype Files Still Present

- `lib/models/agent.dart`
- `lib/providers/agent_provider.dart`
- `lib/screens/agent_list_screen.dart`
- `lib/screens/agent_detail_screen.dart`
- `lib/services/websocket_service.dart`

These are not the active app path. They should only be removed after the new Mobvibe path is proven and all references are gone.

## Migration Rule

Do not rewrite the app from scratch.

Preferred approach:

1. keep the shell, theme, and reusable UI
2. add Mobvibe-specific models and services beside existing code
3. introduce Mobvibe auth and storage first
4. adapt screens progressively
5. remove Ferngeist-specific plumbing once the replacement path is live
