import "package:flutter/material.dart";

import "../app/theme.dart";
import "../models/linko_models.dart";
import "../models/route_payloads.dart";
import "../services/linko_api_service.dart";
import "../widgets/feature_card.dart";
import "../widgets/linko_shell.dart";

class CreateSessionScreen extends StatefulWidget {
  const CreateSessionScreen({super.key, required this.payload});

  final CreateSessionRoutePayload payload;

  @override
  State<CreateSessionScreen> createState() => _CreateSessionScreenState();
}

class _CreateSessionScreenState extends State<CreateSessionScreen> {
  final _api = LinkoApiService();
  final _cwdController = TextEditingController();
  final _titleController = TextEditingController();

  bool _createIfMissing = false;
  LinkoDirectoryListing? _directoryListing;
  bool _isLoadingDirectories = false;
  bool _isSubmitting = false;
  String? _directoryError;
  String? _submitError;

  @override
  void initState() {
    super.initState();
    _cwdController.text = r"D:\";
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _loadDirectories(path: _cwdController.text.trim());
    });
  }

  @override
  void dispose() {
    _api.dispose();
    _cwdController.dispose();
    _titleController.dispose();
    super.dispose();
  }

  Future<void> _loadDirectories({String? path}) async {
    final requestedPath = (path ?? _cwdController.text).trim();
    if (requestedPath.isEmpty) {
      return;
    }

    setState(() {
      _isLoadingDirectories = true;
      _directoryError = null;
    });

    try {
      final listing = await _api.fetchDirectories(
        widget.payload.backendUrl,
        path: requestedPath,
      );
      if (!mounted) {
        return;
      }
      setState(() {
        _directoryListing = listing;
        _cwdController.text = listing.current;
      });
    } catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        _directoryError = _cleanError(error);
      });
    } finally {
      if (!mounted) {
        return;
      }
      setState(() {
        _isLoadingDirectories = false;
      });
    }
  }

  Future<void> _submit() async {
    final cwd = _cwdController.text.trim();
    if (cwd.isEmpty) {
      setState(() {
        _submitError = "Working directory is required.";
      });
      return;
    }

    setState(() {
      _isSubmitting = true;
      _submitError = null;
    });

    try {
      final createdSession = await _api.createSession(
        widget.payload.backendUrl,
        widget.payload.agent.id,
        cwd: cwd,
        title: _titleController.text.trim(),
        createIfMissing: _createIfMissing,
      );
      if (!mounted) {
        return;
      }
      final workspaceResult = await Navigator.of(context).pushNamed(
        LinkoRoutes.workspace,
        arguments: WorkspaceRoutePayload(
          backendUrl: widget.payload.backendUrl,
          agentId: widget.payload.agent.id,
          session: createdSession,
        ),
      );
      if (!mounted) {
        return;
      }
      Navigator.of(context).pop(
        workspaceResult is LinkoSessionSummary ? workspaceResult : createdSession,
      );
    } catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        _submitError = _cleanError(error);
      });
    } finally {
      if (!mounted) {
        return;
      }
      setState(() {
        _isSubmitting = false;
      });
    }
  }

  String _cleanError(Object error) {
    return error.toString().replaceFirst("Exception: ", "");
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.paddingOf(context).bottom;

    return LinkoShell(
      title: "Create session",
      subtitle:
          "Open a fresh workspace through ${widget.payload.agent.displayLabel}.",
      isBlocking: _isSubmitting,
      child: ListView(
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        padding: EdgeInsets.fromLTRB(20, 0, 20, 32 + bottomInset),
        children: [
          Padding(
            padding: const EdgeInsets.only(bottom: 14),
            child: FeatureCard(
              title: widget.payload.agent.displayLabel,
              body:
                  "Choose the directory you want to work in, then give the session an optional title for easier recall later.",
              icon: Icons.hub_outlined,
            ),
          ),
          if (_submitError != null && _submitError!.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 14),
              child: _InlineBanner(text: _submitError!, isError: true),
            ),
          Container(
            padding: const EdgeInsets.all(22),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(30),
              border: Border.all(
                color: Theme.of(context).colorScheme.outline.withValues(alpha: 0.45),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextField(
                  controller: _cwdController,
                  style: linkoInputTextStyle(context),
                  decoration: const InputDecoration(
                    labelText: "Working directory",
                    hintText: "D:\\Projects\\linko",
                  ),
                  onSubmitted: (_) => _loadDirectories(),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 12,
                  runSpacing: 12,
                  children: [
                    ConstrainedBox(
                      constraints: const BoxConstraints(minWidth: 180),
                      child: OutlinedButton.icon(
                        onPressed: (_isSubmitting || _isLoadingDirectories)
                            ? null
                            : _loadDirectories,
                        icon: const Icon(Icons.refresh),
                        label: Text(
                          _isLoadingDirectories
                              ? "Loading folders..."
                              : "Refresh folders",
                        ),
                      ),
                    ),
                    if (_directoryListing?.parent != null)
                      OutlinedButton.icon(
                        onPressed: (_isSubmitting || _isLoadingDirectories)
                            ? null
                            : () => _loadDirectories(
                                path: _directoryListing!.parent!,
                              ),
                        icon: const Icon(Icons.arrow_upward),
                        label: const Text("Up"),
                      ),
                  ],
                ),
                const SizedBox(height: 14),
                _DirectoryBrowserCard(
                  listing: _directoryListing,
                  isLoading: _isLoadingDirectories,
                  errorText: _directoryError,
                  onOpen: (entry) => _loadDirectories(path: entry.path),
                  onUseCurrent: (path) {
                    _cwdController.text = path;
                  },
                ),
                const SizedBox(height: 16),
                TextField(
                  controller: _titleController,
                  style: linkoInputTextStyle(context),
                  decoration: const InputDecoration(
                    labelText: "Title",
                    hintText: "Optional session title",
                  ),
                ),
                const SizedBox(height: 16),
                SwitchListTile.adaptive(
                  value: _createIfMissing,
                  onChanged: (_isSubmitting || _isLoadingDirectories)
                      ? null
                      : (value) => setState(() => _createIfMissing = value),
                  contentPadding: EdgeInsets.zero,
                  title: const Text("Create directory if missing"),
                  subtitle: const Text(
                    "Use this when the target workspace should be created for you.",
                  ),
                ),
                const SizedBox(height: 20),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    onPressed: (_isSubmitting || _isLoadingDirectories)
                        ? null
                        : _submit,
                    child: Text(
                      _isSubmitting ? "Creating..." : "Create session",
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _DirectoryBrowserCard extends StatelessWidget {
  const _DirectoryBrowserCard({
    required this.listing,
    required this.isLoading,
    required this.errorText,
    required this.onOpen,
    required this.onUseCurrent,
  });

  final LinkoDirectoryListing? listing;
  final bool isLoading;
  final String? errorText;
  final ValueChanged<LinkoDirectoryEntry> onOpen;
  final ValueChanged<String> onUseCurrent;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return Container(
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: scheme.outline.withValues(alpha: 0.35)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  "Browse folders",
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 4),
                Text(
                  listing?.current ?? r"D:\",
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          if (isLoading)
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 16),
              child: LinearProgressIndicator(),
            ),
          if (errorText != null && errorText!.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
              child: Text(
                errorText!,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: scheme.error,
                ),
              ),
            ),
          if (listing != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
              child: Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: () => onUseCurrent(listing!.current),
                  icon: const Icon(Icons.check_circle_outline),
                  label: const Text("Use this directory"),
                ),
              ),
            ),
          if (listing == null && !isLoading)
            const Padding(
              padding: EdgeInsets.all(16),
              child: Text("No folder listing loaded yet."),
            )
          else if (listing != null && listing!.entries.isEmpty && !isLoading)
            const Padding(
              padding: EdgeInsets.fromLTRB(16, 0, 16, 16),
              child: Text("No subdirectories found here."),
            )
          else if (listing != null)
            ListView.separated(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
              itemCount: listing!.entries.length,
              separatorBuilder: (_, _) => const Divider(height: 1),
              itemBuilder: (context, index) {
                final entry = listing!.entries[index];
                return ListTile(
                  leading: const Icon(Icons.folder_outlined),
                  title: Text(entry.name),
                  subtitle: Text(
                    entry.path,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  onTap: () => onOpen(entry),
                );
              },
            ),
        ],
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
