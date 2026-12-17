import 'dart:async';

import 'package:flutter/services.dart';
import 'package:jiumi_inventory/domain/lan_sync/lan_sync_models.dart';
import 'package:jiumi_inventory/features/lan_sync/qr_scan_page.dart';
import 'package:jiumi_inventory/features/windows_inventory/widgets/dialog_components.dart';
import 'package:jiumi_inventory/l10n/error_localizer.dart';
import 'package:jiumi_inventory/l10n/generated/app_localizations.dart';
import 'package:jiumi_inventory/services/lan_sync/lan_sync_server.dart';
import 'package:jiumi_inventory/services/lan_sync/lan_sync_service.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qr_flutter/qr_flutter.dart';

enum _LanSyncMode { connect, host }

/// Shared navigation helper used by both Android and Windows main screens to
/// open [LanSyncPage], refresh inventory upon sync completion, and display the
/// localized completion summary.
Future<LanSyncSummary?> openLanSyncPage({
  required BuildContext context,
  required LanSyncService? lanSyncService,
  required bool enableQrScanner,
  bool? defaultToHostTab,
  bool? stopHostOnDispose,
  required Future<void> Function() onRefreshInventory,
  required ValueChanged<String> onShowMessage,
}) async {
  final l10n = AppLocalizations.of(context)!;
  if (lanSyncService == null) {
    onShowMessage(l10n.featureComingSoonLanSync);
    return null;
  }

  LanSyncSummary? liveSummary;
  final poppedSummary = await Navigator.of(context).push<LanSyncSummary>(
    MaterialPageRoute(
      builder: (context) => LanSyncPage(
        lanSyncService: lanSyncService,
        enableQrScanner: enableQrScanner,
        defaultToHostTab: defaultToHostTab,
        stopHostOnDispose: stopHostOnDispose,
        onSyncCompleted: (summary) {
          liveSummary = summary;
        },
      ),
    ),
  );
  if (!context.mounted) return null;
  final summary = poppedSummary ?? liveSummary;
  if (summary != null) {
    await onRefreshInventory();
    if (!context.mounted) return summary;
    onShowMessage(
      l10n.lanSyncCompletedSnack(summary.sentCount, summary.receivedCount),
    );
  }
  return summary;
}

class LanSyncPage extends StatefulWidget {
  const LanSyncPage({
    super.key,
    required this.lanSyncService,
    required this.enableQrScanner,
    bool? defaultToHostTab,
    bool? stopHostOnDispose,
    this.onSyncCompleted,
    this.scanQrOverride,
  })  : defaultToHostTab = defaultToHostTab ?? !enableQrScanner,
        stopHostOnDispose = stopHostOnDispose ?? enableQrScanner;

  final LanSyncService lanSyncService;
  final bool enableQrScanner;
  final bool defaultToHostTab;
  final bool stopHostOnDispose;
  final ValueChanged<LanSyncSummary>? onSyncCompleted;
  final Future<String?> Function(BuildContext context)? scanQrOverride;

  @override
  State<LanSyncPage> createState() => _LanSyncPageState();
}

class _LanSyncPageState extends State<LanSyncPage> {
  final TextEditingController _hostController = TextEditingController();
  final TextEditingController _portController = TextEditingController();
  final TextEditingController _pairCodeController = TextEditingController();

  late _LanSyncMode _mode;
  List<SyncPeerRecord> _peers = const [];
  bool _isLoadingPeers = true;
  bool _isSyncing = false;
  bool _isStartingHost = false;
  LanSyncHostSession? _hostSession;
  String? _errorMessage;
  bool _showReconnectFallbackHint = false;
  LanSyncSummary? _lastSummary;
  StreamSubscription<LanSyncSummary>? _hostSyncSub;
  StreamSubscription<LanSyncHostSession?>? _hostSessionSub;

  @override
  void initState() {
    super.initState();
    _mode = widget.defaultToHostTab ? _LanSyncMode.host : _LanSyncMode.connect;
    _hostSession = widget.lanSyncService.currentHostSession;
    _hostSessionSub = widget.lanSyncService.onHostSessionChanged.listen((
      session,
    ) {
      if (!mounted) return;
      setState(() {
        _hostSession = session;
      });
    });
    _hostSyncSub = widget.lanSyncService.onHostSyncCompleted.listen((summary) {
      if (!mounted) return;
      setState(() {
        _lastSummary = summary;
        _errorMessage = null;
      });
      widget.onSyncCompleted?.call(summary);
      _loadPeers();
    });
    _loadPeers();
    if (widget.defaultToHostTab && _hostSession == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _hostSession == null) {
          unawaited(_startHost());
        }
      });
    }
  }

  @override
  void dispose() {
    _hostSyncSub?.cancel();
    _hostSessionSub?.cancel();
    _hostController.dispose();
    _portController.dispose();
    _pairCodeController.dispose();
    if (widget.stopHostOnDispose) {
      // Stop temporary LAN server when leaving the sync page.
      unawaited(widget.lanSyncService.stopHost());
    }
    super.dispose();
  }

  Future<void> _loadPeers() async {
    try {
      final peers = await widget.lanSyncService.listRememberedPeers();
      if (!mounted) return;
      setState(() {
        _peers = peers;
        _isLoadingPeers = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _isLoadingPeers = false;
      });
    }
  }

  Future<void> _runSync(
    Future<LanSyncSummary> Function() action, {
    bool showReconnectFallbackOnError = false,
  }) async {
    if (_isSyncing) return;
    setState(() {
      _isSyncing = true;
      _errorMessage = null;
      _showReconnectFallbackHint = false;
    });
    try {
      final summary = await action();
      if (!mounted) return;
      setState(() {
        _isSyncing = false;
        _lastSummary = summary;
      });
      widget.onSyncCompleted?.call(summary);
      await _loadPeers();
      if (!mounted) return;
      Navigator.of(context).pop(summary);
    } catch (error) {
      if (!mounted) return;
      final l10n = AppLocalizations.of(context)!;
      setState(() {
        _isSyncing = false;
        _errorMessage = l10n.localizeLanSyncError(error);
        _showReconnectFallbackHint = showReconnectFallbackOnError;
      });
    }
  }

  Future<void> _syncWithRememberedPeer(SyncPeerRecord peer) {
    return _runSync(
      () => widget.lanSyncService.syncWithPeer(peer),
      showReconnectFallbackOnError: true,
    );
  }

  Future<void> _forgetPeer(SyncPeerRecord peer) async {
    await widget.lanSyncService.removeRememberedPeer(peer.peerDeviceId);
    await _loadPeers();
  }

  Future<void> _scanQrAndSync() async {
    if (_isSyncing) return;
    final String? scanned = widget.scanQrOverride != null
        ? await widget.scanQrOverride!(context)
        : await Navigator.of(context).push<String>(
            MaterialPageRoute(builder: (_) => const QrScanPage()),
          );
    if (!mounted || scanned == null || scanned.trim().isEmpty) return;

    await _runSync(() => widget.lanSyncService.syncWithQrPayload(scanned));
  }

  Future<void> _syncManual() async {
    if (_isSyncing) return;
    final l10n = AppLocalizations.of(context)!;
    final host = _hostController.text.trim();
    final port = int.tryParse(_portController.text.trim());
    final pairCode = _pairCodeController.text.trim();

    if (host.isEmpty || port == null || port <= 0 || port > 65535) {
      setState(() {
        _errorMessage = l10n.lanSyncErrorInvalidHostOrPort;
        _showReconnectFallbackHint = false;
      });
      return;
    }

    await _runSync(
      () => widget.lanSyncService.syncWithPairCode(
        host: host,
        port: port,
        pairCode: pairCode,
      ),
    );
  }

  Future<void> _startHost() async {
    if (_isStartingHost) return;
    setState(() {
      _isStartingHost = true;
      _errorMessage = null;
      _showReconnectFallbackHint = false;
    });
    try {
      final session = await widget.lanSyncService.startHost();
      if (!mounted) return;
      setState(() {
        _hostSession = session;
        _isStartingHost = false;
      });
    } catch (error) {
      if (!mounted) return;
      final l10n = AppLocalizations.of(context)!;
      setState(() {
        _isStartingHost = false;
        _errorMessage = l10n.localizeLanSyncError(error);
      });
    }
  }

  Future<void> _stopHost() async {
    await widget.lanSyncService.stopHost();
    if (!mounted) return;
    setState(() {
      _hostSession = null;
    });
  }

  void _refreshPairCode() {
    final updated = widget.lanSyncService.regeneratePairCode();
    if (updated == null) return;
    setState(() {
      _hostSession = updated;
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        Navigator.of(context).pop(_lastSummary);
      },
      child: Scaffold(
        backgroundColor: colorScheme.surfaceContainerLowest,
        appBar: AppBar(
          title: Text(l10n.lanSyncPageTitle),
          leading: IconButton(
            key: const Key('lan_sync_back_button'),
            icon: const Icon(Icons.arrow_back),
            onPressed: () => Navigator.of(context).pop(_lastSummary),
          ),
        ),
        body: SafeArea(
          top: false,
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 640),
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
                children: [
                  Text(
                    l10n.lanSyncSubtitle,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 16),
                  SegmentedButton<_LanSyncMode>(
                    key: const Key('lan_sync_mode_segmented'),
                    segments: [
                      ButtonSegment<_LanSyncMode>(
                        value: _LanSyncMode.connect,
                        label: Text(l10n.lanSyncTabConnect),
                        icon: const Icon(Icons.sync_alt_outlined),
                      ),
                      ButtonSegment<_LanSyncMode>(
                        value: _LanSyncMode.host,
                        label: Text(l10n.lanSyncTabHost),
                        icon: const Icon(Icons.qr_code_2_outlined),
                      ),
                    ],
                    selected: {_mode},
                    onSelectionChanged: (selection) {
                      setState(() {
                        _mode = selection.first;
                        _errorMessage = null;
                        _showReconnectFallbackHint = false;
                      });
                    },
                  ),
                  const SizedBox(height: 16),
                  if (_errorMessage != null) ...[
                    DialogErrorBanner(message: _errorMessage!),
                    if (_showReconnectFallbackHint) ...[
                      const SizedBox(height: 8),
                      Text(
                        l10n.lanSyncReconnectFallbackHint,
                        key: const Key('lan_sync_reconnect_fallback_hint'),
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                    const SizedBox(height: 12),
                  ],
                  if (_lastSummary != null) ...[
                    _SyncSuccessBanner(
                      message: l10n.lanSyncCompletedSnack(
                        _lastSummary!.sentCount,
                        _lastSummary!.receivedCount,
                      ),
                    ),
                    const SizedBox(height: 12),
                  ],
                  if (_mode == _LanSyncMode.connect)
                    _buildConnectSection(l10n, theme, colorScheme)
                  else
                    _buildHostSection(l10n, theme, colorScheme),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildConnectSection(
    AppLocalizations l10n,
    ThemeData theme,
    ColorScheme colorScheme,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!_isLoadingPeers && _peers.isNotEmpty) ...[
          _SectionCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  l10n.lanSyncRememberedPeerTitle,
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 12),
                for (final peer in _peers) ...[
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Row(
                      children: [
                        Expanded(
                          child: FilledButton.icon(
                            key: Key('lan_sync_one_tap_${peer.peerDeviceId}'),
                            onPressed: _isSyncing
                                ? null
                                : () => _syncWithRememberedPeer(peer),
                            icon: _isSyncing
                                ? const SizedBox(
                                    width: 16,
                                    height: 16,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                    ),
                                  )
                                : const Icon(Icons.flash_on_outlined),
                            label: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  l10n.lanSyncOneTapSyncButton(
                                    peer.displayName,
                                  ),
                                ),
                                Text(
                                  l10n.lanSyncLastAddressLabel(
                                    peer.lastHost,
                                    peer.lastPort,
                                  ),
                                  style: theme.textTheme.labelSmall?.copyWith(
                                    color: colorScheme.onPrimary
                                        .withValues(alpha: 0.85),
                                  ),
                                ),
                              ],
                            ),
                            style: FilledButton.styleFrom(
                              alignment: Alignment.centerLeft,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 16,
                                vertical: 12,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 4),
                        IconButton(
                          tooltip: l10n.lanSyncForgetPeerTooltip,
                          onPressed:
                              _isSyncing ? null : () => _forgetPeer(peer),
                          icon: const Icon(Icons.delete_outline, size: 20),
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 16),
        ],
        if (widget.enableQrScanner) ...[
          FilledButton.tonalIcon(
            key: const Key('lan_sync_scan_qr_button'),
            onPressed: _isSyncing ? null : _scanQrAndSync,
            icon: const Icon(Icons.qr_code_scanner),
            label: Text(l10n.lanSyncScanQrButton),
            style: FilledButton.styleFrom(
              padding: const EdgeInsets.symmetric(vertical: 14),
            ),
          ),
          const SizedBox(height: 16),
        ],
        _SectionCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                l10n.lanSyncManualSectionTitle,
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    flex: 2,
                    child: TextField(
                      key: const Key('lan_sync_host_field'),
                      controller: _hostController,
                      enabled: !_isSyncing,
                      keyboardType: TextInputType.url,
                      decoration: InputDecoration(
                        labelText: l10n.lanSyncHostLabel,
                        hintText: l10n.lanSyncHostHint,
                        border: const OutlineInputBorder(),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: TextField(
                      key: const Key('lan_sync_port_field'),
                      controller: _portController,
                      enabled: !_isSyncing,
                      keyboardType: TextInputType.number,
                      inputFormatters: [
                        FilteringTextInputFormatter.digitsOnly,
                        LengthLimitingTextInputFormatter(5),
                      ],
                      decoration: InputDecoration(
                        labelText: l10n.lanSyncPortLabel,
                        hintText: l10n.lanSyncPortHint,
                        border: const OutlineInputBorder(),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              TextField(
                key: const Key('lan_sync_pair_code_field'),
                controller: _pairCodeController,
                enabled: !_isSyncing,
                keyboardType: TextInputType.number,
                inputFormatters: [
                  FilteringTextInputFormatter.digitsOnly,
                  LengthLimitingTextInputFormatter(6),
                ],
                decoration: InputDecoration(
                  labelText: l10n.lanSyncPairCodeLabel,
                  hintText: l10n.lanSyncPairCodeHint,
                  border: const OutlineInputBorder(),
                ),
                onSubmitted: (_) => _syncManual(),
              ),
              const SizedBox(height: 16),
              FilledButton.icon(
                key: const Key('lan_sync_start_manual_button'),
                onPressed: _isSyncing ? null : _syncManual,
                icon: _isSyncing
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.sync),
                label: Text(
                  _isSyncing
                      ? l10n.lanSyncSyncingLabel
                      : l10n.lanSyncStartSyncButton,
                ),
                style: FilledButton.styleFrom(
                  padding: const EdgeInsets.symmetric(vertical: 14),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildHostSection(
    AppLocalizations l10n,
    ThemeData theme,
    ColorScheme colorScheme,
  ) {
    final session = _hostSession;
    if (session == null) {
      return _SectionCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              l10n.lanSyncHostIdleHint,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 16),
            FilledButton.icon(
              key: const Key('lan_sync_start_host_button'),
              onPressed: _isStartingHost ? null : _startHost,
              icon: _isStartingHost
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.wifi_tethering),
              label: Text(l10n.lanSyncStartHostButton),
              style: FilledButton.styleFrom(
                padding: const EdgeInsets.symmetric(vertical: 14),
              ),
            ),
          ],
        ),
      );
    }

    return _SectionCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(Icons.check_circle, color: colorScheme.primary, size: 20),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  widget.stopHostOnDispose
                      ? l10n.lanSyncHostRunningBadge
                      : l10n.lanSyncHostBackgroundRunningBadge,
                  style: theme.textTheme.titleSmall?.copyWith(
                    color: colorScheme.primary,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Center(
            child: Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: colorScheme.outlineVariant.withValues(alpha: 0.7),
                ),
              ),
              child: QrImageView(
                key: const Key('lan_sync_host_qr'),
                data: session.qrPayload.toJsonString(),
                version: QrVersions.auto,
                size: 200,
                backgroundColor: Colors.white,
              ),
            ),
          ),
          const SizedBox(height: 10),
          Text(
            l10n.lanSyncQrCaption,
            textAlign: TextAlign.center,
            style: theme.textTheme.bodySmall?.copyWith(
              color: colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 18),
          Text(
            l10n.lanSyncManualFallbackTitle,
            style: theme.textTheme.labelLarge?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 8),
          _InfoRow(
            label: l10n.lanSyncDeviceNameLabel,
            value: session.deviceName,
            valueKey: const Key('lan_sync_host_name_text'),
          ),
          _InfoRow(
            label: l10n.lanSyncHostLabel,
            value: session.host,
            valueKey: const Key('lan_sync_host_ip_text'),
          ),
          _InfoRow(
            label: l10n.lanSyncPortLabel,
            value: '${session.port}',
            valueKey: const Key('lan_sync_host_port_text'),
          ),
          _InfoRow(
            label: l10n.lanSyncPairCodeLabel,
            value: session.pairCode,
            valueKey: const Key('lan_sync_host_code_text'),
            emphasize: true,
          ),
          const SizedBox(height: 12),
          Text(
            l10n.lanSyncWaitingForPeerHint,
            style: theme.textTheme.bodySmall?.copyWith(
              color: colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  key: const Key('lan_sync_refresh_code_button'),
                  onPressed: _refreshPairCode,
                  icon: const Icon(Icons.refresh, size: 18),
                  label: Text(l10n.lanSyncRefreshPairCodeButton),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: FilledButton.tonalIcon(
                  key: const Key('lan_sync_stop_host_button'),
                  onPressed: _stopHost,
                  icon: const Icon(Icons.stop_circle_outlined, size: 18),
                  label: Text(l10n.lanSyncStopHostButton),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _SectionCard extends StatelessWidget {
  const _SectionCard({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Card(
      elevation: 0,
      margin: EdgeInsets.zero,
      color: colorScheme.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(
          color: colorScheme.outlineVariant.withValues(alpha: 0.7),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: child,
      ),
    );
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({
    required this.label,
    required this.value,
    required this.valueKey,
    this.emphasize = false,
  });

  final String label;
  final String value;
  final Key valueKey;
  final bool emphasize;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          SizedBox(
            width: 112,
            child: Text(
              label,
              style: theme.textTheme.bodySmall?.copyWith(
                color: colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          Expanded(
            child: SelectableText(
              value,
              key: valueKey,
              style: (emphasize
                      ? theme.textTheme.titleMedium?.copyWith(
                          color: colorScheme.primary,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 3,
                        )
                      : theme.textTheme.bodyMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                        ))
                  ?.copyWith(
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SyncSuccessBanner extends StatelessWidget {
  const _SyncSuccessBanner({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Container(
      key: const Key('lan_sync_success_banner'),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: colorScheme.primaryContainer,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Icon(
            Icons.check_circle_outline,
            size: 18,
            color: colorScheme.onPrimaryContainer,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              message,
              style: TextStyle(
                color: colorScheme.onPrimaryContainer,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
