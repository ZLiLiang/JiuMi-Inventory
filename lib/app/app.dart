import 'package:jiumi_inventory/core/bootstrap/storage_bootstrap.dart';
import 'package:jiumi_inventory/data/database/app_database.dart';
import 'package:jiumi_inventory/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

class AppSession {
  const AppSession({
    required this.database,
    required this.storageMode,
    required this.deviceId,
  });

  final AppDatabase database;
  final StorageMode storageMode;
  final String deviceId;
}

class JiuMiInventoryApp extends StatelessWidget {
  const JiuMiInventoryApp({
    super.key,
    required this.sessionFuture,
  });

  final Future<AppSession> sessionFuture;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      locale: const Locale('zh'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        ...GlobalMaterialLocalizations.delegates,
      ],
      onGenerateTitle: (context) => AppLocalizations.of(context)!.appTitle,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF1F6F5F)),
        useMaterial3: true,
      ),
      home: _BootstrapGate(sessionFuture: sessionFuture),
    );
  }
}

class _BootstrapGate extends StatelessWidget {
  const _BootstrapGate({required this.sessionFuture});

  final Future<AppSession> sessionFuture;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;

    return FutureBuilder<AppSession>(
      future: sessionFuture,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return Scaffold(
            body: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const CircularProgressIndicator(),
                  const SizedBox(height: 16),
                  Text(l10n.bootstrapInitializing),
                ],
              ),
            ),
          );
        }

        if (snapshot.hasError) {
          final error = snapshot.error;
          final message = error is StorageBootstrapException
              ? error.message
              : error.toString();
          return Scaffold(
            appBar: AppBar(title: Text(l10n.bootstrapFailedTitle)),
            body: Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(message, textAlign: TextAlign.center),
              ),
            ),
          );
        }

        return _InventoryHomeShell(session: snapshot.requireData);
      },
    );
  }
}

class _InventoryHomeShell extends StatefulWidget {
  const _InventoryHomeShell({required this.session});

  final AppSession session;

  @override
  State<_InventoryHomeShell> createState() => _InventoryHomeShellState();
}

class _InventoryHomeShellState extends State<_InventoryHomeShell> {
  late Future<List<Warehouse>> _warehousesFuture;

  @override
  void initState() {
    super.initState();
    _warehousesFuture = widget.session.database.listWarehouses();
  }

  String _storageModeLabel(AppLocalizations l10n) {
    switch (widget.session.storageMode) {
      case StorageMode.windowsInstalled:
        return l10n.storageModeInstalled;
      case StorageMode.windowsPortable:
        return l10n.storageModePortable;
      case StorageMode.androidPrivate:
        return l10n.storageModeAndroid;
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;

    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.appTitle),
      ),
      body: FutureBuilder<List<Warehouse>>(
        future: _warehousesFuture,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          final warehouses = snapshot.data ?? const <Warehouse>[];
          final activeWarehouse = warehouses.firstWhere(
            (w) => w.isDefault == 1,
            orElse: () => warehouses.first,
          );

          return Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Wrap(
                    spacing: 8,
                    children: [
                      for (final w in warehouses)
                        Chip(
                          label: Text(w.name),
                          avatar: w.id == activeWarehouse.id
                              ? const Icon(Icons.check, size: 16)
                              : null,
                        ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Text(
                    l10n.emptyInventoryTitle,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    l10n.emptyInventorySubtitle,
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 16),
                  Text(
                    '${_storageModeLabel(l10n)} · ${l10n.warehouseCountLabel(warehouses.length)}',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}
