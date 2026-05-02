import 'package:flutter/material.dart';

class LinkoShell extends StatelessWidget {
  const LinkoShell({
    super.key,
    required this.child,
    this.title,
    this.subtitle,
    this.actions = const [],
    this.floatingActionButton,
    this.isBlocking = false,
    this.compactHeader = false,
    this.headerBackgroundColor,
    this.headerForegroundColor,
  });

  final Widget child;
  final String? title;
  final String? subtitle;
  final List<Widget> actions;
  final Widget? floatingActionButton;
  final bool isBlocking;
  final bool compactHeader;
  final Color? headerBackgroundColor;
  final Color? headerForegroundColor;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final headerBackground = headerBackgroundColor ?? Colors.transparent;
    final headerForeground = headerForegroundColor ?? scheme.onSurface;
    final subtitleColor = headerForeground.withValues(alpha: 0.72);
    final canPop = Navigator.of(context).canPop();
    return Scaffold(
      floatingActionButton: floatingActionButton,
      body: Stack(
        children: [
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  scheme.surface,
                  scheme.surfaceContainerHighest.withValues(alpha: 0.35),
                  scheme.surface,
                ],
              ),
            ),
            child: SafeArea(
              bottom: false,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Material(
                    color: headerBackground,
                    child: Padding(
                      padding: compactHeader
                          ? const EdgeInsets.fromLTRB(16, 6, 16, 8)
                          : const EdgeInsets.fromLTRB(16, 8, 16, 10),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          if (canPop) ...[
                            Padding(
                              padding: const EdgeInsets.only(right: 10),
                              child: IconButton.filledTonal(
                                tooltip: "Back",
                                onPressed: () => Navigator.of(context).maybePop(),
                                padding: const EdgeInsets.all(10),
                                constraints: const BoxConstraints.tightFor(
                                  width: 42,
                                  height: 42,
                                ),
                                style: IconButton.styleFrom(
                                  backgroundColor: headerBackgroundColor == null
                                      ? null
                                      : Colors.white.withValues(alpha: 0.12),
                                  foregroundColor: headerForeground,
                                ),
                                visualDensity: VisualDensity.compact,
                                icon: const Icon(Icons.arrow_back),
                              ),
                            ),
                          ],
                          Expanded(
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                if (title != null)
                                  Text(
                                    title!,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: (compactHeader
                                            ? Theme.of(context).textTheme.titleMedium
                                            : Theme.of(context).textTheme.titleLarge)
                                        ?.copyWith(
                                          color: headerForeground,
                                          fontWeight: FontWeight.w700,
                                          height: 1.1,
                                        ),
                                  ),
                                if (subtitle != null) ...[
                                  const SizedBox(height: 3),
                                  Text(
                                    subtitle!,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: Theme.of(context).textTheme.bodySmall
                                        ?.copyWith(
                                          color: subtitleColor,
                                          height: 1.15,
                                        ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                          if (actions.isNotEmpty) ...[
                            const SizedBox(width: 6),
                            IconTheme(
                              data: IconThemeData(
                                color: headerForeground,
                                size: compactHeader ? 20 : 22,
                              ),
                              child: IconButtonTheme(
                                data: IconButtonThemeData(
                                  style: IconButton.styleFrom(
                                    foregroundColor: headerForeground,
                                    backgroundColor: headerBackgroundColor == null
                                        ? null
                                        : Colors.white.withValues(alpha: 0.12),
                                    visualDensity: VisualDensity.compact,
                                    padding: const EdgeInsets.all(8),
                                    minimumSize: Size(
                                      compactHeader ? 34 : 38,
                                      compactHeader ? 34 : 38,
                                    ),
                                  ),
                                ),
                                child: Wrap(
                                  alignment: WrapAlignment.end,
                                  spacing: 2,
                                  runSpacing: 2,
                                  children: actions,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                  Expanded(child: child),
                ],
              ),
            ),
          ),
          if (isBlocking) ...[
            ModalBarrier(
              dismissible: false,
              color: scheme.surface.withValues(alpha: 0.55),
            ),
            const Center(child: CircularProgressIndicator()),
          ],
        ],
      ),
    );
  }
}
