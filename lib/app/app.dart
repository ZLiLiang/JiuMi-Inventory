import 'package:jiumi_inventory/core/bootstrap/storage_bootstrap.dart';
import 'package:jiumi_inventory/core/platform/clock.dart';
import 'package:jiumi_inventory/data/database/app_database.dart';
import 'package:jiumi_inventory/features/windows_inventory/windows_inventory_screen.dart';
import 'package:jiumi_inventory/l10n/generated/app_localizations.dart';
import 'package:jiumi_inventory/services/inventory_service.dart';
import 'package:material_ui/material_ui.dart';

class AppSession {
  const AppSession({
    required this.database,
    required this.storageMode,
    required this.deviceId,
    this.clock = const SystemClock(),
  });

  final AppDatabase database;
  final StorageMode storageMode;
  final String deviceId;
  final Clock clock;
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

        final session = snapshot.requireData;
        return WindowsInventoryScreen(
          inventoryService: InventoryService(
            db: session.database,
            deviceId: session.deviceId,
            clock: session.clock,
          ),
          storageMode: session.storageMode,
          deviceId: session.deviceId,
        );
      },
    );
  }
}
