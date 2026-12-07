// Keep the bundled Material API for compatibility with Flutter stable clients.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../l10n/app_localizations.dart';
import 'app_controller.dart';
import 'ui_format.dart';

/// First launch: explains what the app does and why the system will ask for
/// local network access, before that prompt appears.
class OnboardingScreen extends StatefulWidget {
  const OnboardingScreen({super.key, required this.controller});
  final AppController controller;

  @override
  State<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends State<OnboardingScreen> {
  final _pages = PageController();
  int _page = 0;
  bool _finishing = false;

  AppLocalizations get l => AppLocalizations.of(context);

  List<(IconData, String, String)> get _steps => [
    (Icons.swap_horiz_rounded, l.onbTitle1, l.onbBody1),
    (Icons.qr_code_rounded, l.onbTitle2, l.onbBody2),
    (Icons.wifi_rounded, l.onbTitle3, l.onbBody3),
  ];

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  Future<void> _goTo(int page) async {
    if (MediaQuery.disableAnimationsOf(context)) {
      _pages.jumpToPage(page);
      return;
    }
    await _pages.animateToPage(
      page,
      duration: const Duration(milliseconds: 280),
      curve: Curves.easeOutCubic,
    );
  }

  Future<void> _next() async {
    if (_finishing) return;
    if (_page < _steps.length - 1) {
      await _goTo(_page + 1);
      return;
    }
    setState(() => _finishing = true);
    try {
      await widget.controller.completeOnboarding();
    } finally {
      if (mounted) setState(() => _finishing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final last = _page == _steps.length - 1;
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
              child: Column(
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Ulash',
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                      ),
                      if (!last)
                        TextButton(
                          key: const Key('onboarding-skip'),
                          onPressed: _finishing
                              ? null
                              : () => _goTo(_steps.length - 1),
                          child: Text(l.skip),
                        ),
                    ],
                  ),
                  Expanded(
                    child: PageView.builder(
                      controller: _pages,
                      itemCount: _steps.length,
                      onPageChanged: (value) => setState(() => _page = value),
                      itemBuilder: (context, index) {
                        final (icon, title, body) = _steps[index];
                        return LayoutBuilder(
                          builder: (context, viewport) => SingleChildScrollView(
                            child: Padding(
                              padding: const EdgeInsets.fromLTRB(4, 24, 4, 16),
                              child: ConstrainedBox(
                                constraints: BoxConstraints(
                                  minHeight: (viewport.maxHeight - 40).clamp(
                                    0.0,
                                    double.infinity,
                                  ),
                                ),
                                child: Column(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    Container(
                                      width: 88,
                                      height: 88,
                                      decoration: BoxDecoration(
                                        color: scheme.primaryContainer,
                                        borderRadius: BorderRadius.circular(24),
                                      ),
                                      child: Icon(
                                        icon,
                                        size: 44,
                                        color: scheme.onPrimaryContainer,
                                      ),
                                    ),
                                    const SizedBox(height: 24),
                                    Semantics(
                                      header: true,
                                      child: Text(
                                        title,
                                        textAlign: TextAlign.center,
                                        style: Theme.of(context)
                                            .textTheme
                                            .headlineSmall,
                                      ),
                                    ),
                                    const SizedBox(height: 16),
                                    Text(
                                      body,
                                      textAlign: TextAlign.center,
                                      style: Theme.of(context)
                                          .textTheme
                                          .bodyLarge
                                          ?.copyWith(
                                            color: scheme.onSurfaceVariant,
                                            height: 1.45,
                                          ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                  Semantics(
                    liveRegion: true,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      child: Text(
                        l.onbStep(_page + 1, _steps.length),
                        style: Theme.of(context).textTheme.bodySmall
                            ?.copyWith(color: scheme.onSurfaceVariant),
                      ),
                    ),
                  ),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton(
                      key: const Key('onboarding-next'),
                      onPressed: _finishing ? null : _next,
                      child: Text(last ? l.start : l.next),
                    ),
                  ),
                  const SizedBox(height: 8),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Startup failed: offer the recovery that matches the cause instead of a
/// dead end. Resetting keys or moving a journal aside always needs consent.
class StartupIssueScreen extends StatefulWidget {
  const StartupIssueScreen({super.key, required this.controller});
  final AppController controller;

  @override
  State<StartupIssueScreen> createState() => _StartupIssueScreenState();
}

class _StartupIssueScreenState extends State<StartupIssueScreen> {
  bool _working = false;
  AppController get c => widget.controller;
  AppLocalizations get l => AppLocalizations.of(context);

  Future<void> _run(Future<void> Function() action) async {
    setState(() => _working = true);
    try {
      await action();
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  Future<void> _confirmReset() async {
    final accepted = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        scrollable: true,
        title: Text(l.resetKeysQuestion),
        content: Text(l.resetKeysStartupBody),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(l.cancel),
          ),
          FilledButton(
            key: const Key('confirm-reset-keys'),
            onPressed: () => Navigator.pop(context, true),
            child: Text(l.reset),
          ),
        ],
      ),
    );
    if (accepted == true && mounted) await _run(c.resetDeviceKeys);
  }

  Future<void> _confirmRepair() async {
    final accepted = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        scrollable: true,
        title: Text(l.repairQuestion),
        content: Text(l.repairBody),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(l.cancel),
          ),
          FilledButton(
            key: const Key('confirm-repair-journal'),
            onPressed: () => Navigator.pop(context, true),
            child: Text(l.repair),
          ),
        ],
      ),
    );
    if (accepted == true && mounted) await _run(c.repairStorage);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 480),
              child: Column(
                children: [
                  Icon(
                    Icons.error_outline_rounded,
                    size: 64,
                    color: scheme.error,
                  ),
                  const SizedBox(height: 24),
                  Text(
                    l.startupFailedTitle,
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.headlineSmall,
                  ),
                  const SizedBox(height: 14),
                  Text(
                    c.errorMessage ?? '',
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.bodyLarge
                        ?.copyWith(color: scheme.onSurfaceVariant),
                  ),
                  const SizedBox(height: 28),
                  if (_working)
                    const Padding(
                      padding: EdgeInsets.all(12),
                      child: CircularProgressIndicator(),
                    )
                  else ...[
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton.icon(
                        key: const Key('startup-retry'),
                        onPressed: () => _run(c.retryStartup),
                        icon: const Icon(Icons.refresh_rounded),
                        label: Text(l.retry),
                      ),
                    ),
                    if (c.startupIssue == StartupIssue.secureStorage) ...[
                      const SizedBox(height: 12),
                      SizedBox(
                        width: double.infinity,
                        child: OutlinedButton(
                          key: const Key('startup-reset-keys'),
                          onPressed: _confirmReset,
                          child: Text(l.resetKeys),
                        ),
                      ),
                    ],
                    if (c.startupIssue == StartupIssue.journal &&
                        c.canRepairStorage) ...[
                      const SizedBox(height: 12),
                      SizedBox(
                        width: double.infinity,
                        child: OutlinedButton(
                          key: const Key('startup-repair'),
                          onPressed: _confirmRepair,
                          child: Text(l.repairJournal),
                        ),
                      ),
                    ],
                    if (c.capabilities.diagnostics) ...[
                      const SizedBox(height: 12),
                      Builder(
                        builder: (context) => TextButton(
                          onPressed: () {
                            final origin = shareOrigin(context);
                            _run(() => c.exportDiagnostics(origin: origin));
                          },
                          child: Text(l.sendDiagnostics),
                        ),
                      ),
                    ],
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
