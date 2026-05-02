# Linko

A mobile app to control AI coding agents on your desktop remotely.

## Overview

Linko lets you monitor and control AI coding agents from your phone:

- **Monitor agents** - See all agents running on your desktop
- **Track progress** - View current task, progress %, active file, live logs, current tool
- **Communicate** - Send commands to agents
- **Interrupt** - Stop or interrupt agent tasks
- **Approve/deny** - Respond to permission requests in real-time

## Architecture

```
┌─────────────────┐     HTTP/WS      ┌────────────────┐     WebSocket     ┌──────────────────┐
│   Flutter App   │ ◄───────────────► │   Backend API  │ ◄───────────────► │  AI Agents       │
│   (Mobile)      │                  │  (Dart)        │                   │  (Desktop)       │
└─────────────────┘                  └────────────────┘                   └──────────────────┘
```

- **Backend**: Manages WebSocket connections, broadcasts events, stores agent state, handles JWT auth
- **Agents**: Connect directly to backend WebSocket, share config via `agent_config.json`
- **Flutter App**: Real-time updates via WebSocket, REST for auth

## Project Structure

```
/backend/        → Dart API server (WebSocket + HTTP)
/flutter_app/    → Flutter mobile application
```

## Configuration

Agents read connection settings from a shared config file:

```json
{
  "api_url": "ws://your-server:8080/ws",
  "api_key": "your-api-key"
}
```

## Features

- Real-time WebSocket communication
- JWT authentication
- Agent status updates (task, progress, active file, tool, logs)
- Permission approval flow
- Command & interrupt support