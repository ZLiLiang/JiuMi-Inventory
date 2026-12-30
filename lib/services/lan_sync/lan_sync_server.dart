import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';

import 'package:jiumi_inventory/core/platform/clock.dart';
import 'package:jiumi_inventory/data/database/app_database.dart';
import 'package:jiumi_inventory/domain/backup/backup_models.dart';
import 'package:jiumi_inventory/domain/lan_sync/lan_sync_exceptions.dart';
import 'package:jiumi_inventory/domain/lan_sync/lan_sync_models.dart';
import 'package:jiumi_inventory/services/backup/backup_archive_codec.dart';
import 'package:jiumi_inventory/services/lan_sync/lan_discovery_transport.dart';
import 'package:jiumi_inventory/services/lan_sync/lan_network_utils.dart';
import 'package:jiumi_inventory/services/lan_sync/lan_sync_merge_engine.dart';
import 'package:jiumi_inventory/services/lan_sync/sync_peer_store.dart';
import 'package:path/path.dart' as p;
import 'package:shelf/shelf.dart';
import 'package:shelf/shelf_io.dart' as shelf_io;
import 'package:uuid/uuid.dart';

class LanSyncHostSession {
  const LanSyncHostSession({
    required this.host,
    required this.port,
    required this.pairCode,
    required this.deviceName,
    required this.qrPayload,
  });

  final String host;
  final int port;
  final String pairCode;
  final String deviceName;
  final LanSyncQrPayload qrPayload;
}

typedef RemoteAddressResolver = InternetAddress? Function(Request request);
typedef LanSyncBackupSnapshotProducer = Future<void> Function(
  String outputArchivePath,
);

/// Temporary local HTTP server for serverless LAN bidirectional sync.
class LanSyncServer {
  LanSyncServer({
    required this.db,
    required this.deviceId,
    required this.deviceName,
    required this.peerStore,
    Clock? clock,
    Future<String?> Function()? localIpResolver,
    this.discoveryTransport,
    Future<bool> Function(HttpServer server)? httpHealthCheck,
    this._sseDebounce = LanSyncProtocol.defaultSseDebounce,
    this._sseMaxWait = LanSyncProtocol.defaultSseMaxWait,
    this._sseHeartbeatInterval = LanSyncProtocol.defaultSseHeartbeatInterval,
    this._backupSnapshotProducer,
    this._snapshotTempParentDir,
  })  : _clock = clock ?? const SystemClock(),
        _localIpResolver = localIpResolver ?? discoverLocalLanIpv4,
        _httpHealthCheck = httpHealthCheck ?? _defaultHttpServerHealthCheck,
        _mergeEngine = LanSyncMergeEngine(
          db: db,
          deviceId: deviceId,
          clock: clock,
        );

  static const Uuid _uuid = Uuid();
  static final Random _secureRandom = Random.secure();

  final AppDatabase db;
  final String deviceId;
  final String deviceName;
  final SyncPeerStore peerStore;
  final Clock _clock;
  final Future<String?> Function() _localIpResolver;
  final LanDiscoveryTransport? discoveryTransport;
  final Future<bool> Function(HttpServer server) _httpHealthCheck;
  final Duration _sseDebounce;
  final Duration _sseMaxWait;
  final Duration _sseHeartbeatInterval;
  final LanSyncBackupSnapshotProducer? _backupSnapshotProducer;
  final Directory? _snapshotTempParentDir;
  final LanSyncMergeEngine _mergeEngine;

  final StreamController<LanSyncSummary> _syncCompletedController =
      StreamController<LanSyncSummary>.broadcast();
  final StreamController<LanSyncHostSession?> _hostSessionController =
      StreamController<LanSyncHostSession?>.broadcast();
  final Map<String, _SseClientConnection> _sseClients =
      <String, _SseClientConnection>{};

  HttpServer? _httpServer;
  LanSyncHostSession? _session;
  String? _activePairCode;
  String _hostSessionId = '';
  String? _hostSyncEpoch;
  int _revision = 0;
  Timer? _sseDebounceTimer;
  Timer? _sseMaxWaitTimer;
  Timer? _sseHeartbeatTimer;
  bool _hasPendingSseChange = false;
  String? _pendingSseOriginDeviceId;
  bool _pendingSseOriginMixed = false;
  Future<LanSyncHostSession>? _lifecycleTransitionFuture;
  int _lifecycleEpoch = 0;
  bool _disposed = false;

  Stream<LanSyncSummary> get onSyncCompleted => _syncCompletedController.stream;

  Stream<LanSyncHostSession?> get onHostSessionChanged =>
      _hostSessionController.stream;

  LanSyncHostSession? get currentSession => _session;

  bool get isRunning => _httpServer != null;

  String? get currentHostSessionId =>
      isRunning && _hostSessionId.isNotEmpty ? _hostSessionId : null;

  int get currentRevision => _revision;

  int get activeSseClientCount => _sseClients.length;

  Future<String> rotateHostSyncEpoch() async {
    final nextEpoch = await peerStore.rotateHostSyncEpoch();
    _hostSyncEpoch = nextEpoch;
    return nextEpoch;
  }

  Future<LanSyncHostSession> start({
    InternetAddress? bindAddress,
    int? port,
    int? preferredPort,
    String? advertisedHost,
  }) async {
    if (_disposed) {
      throw StateError('LanSyncServer has been disposed');
    }
    if (_lifecycleTransitionFuture != null) {
      return _lifecycleTransitionFuture!;
    }
    if (_httpServer != null && _session != null) {
      return _session!;
    }

    final epoch = _lifecycleEpoch;
    final future = _startInternal(
      bindAddress: bindAddress,
      port: port,
      preferredPort: preferredPort,
      advertisedHost: advertisedHost,
      epoch: epoch,
    );
    _lifecycleTransitionFuture = future;
    try {
      return await future;
    } finally {
      if (identical(_lifecycleTransitionFuture, future)) {
        _lifecycleTransitionFuture = null;
      }
    }
  }

  /// Verifies that the HTTP server and UDP discovery responder are alive and
  /// bound to the current local LAN IPv4 address. Starts the host if it is not
  /// running, restarts the UDP responder if it died, or refreshes the host
  /// session when the HTTP socket is unhealthy or the local LAN IP changed.
  Future<LanSyncHostSession> ensureHostRunning({
    InternetAddress? bindAddress,
    int? port,
    int? preferredPort,
    String? advertisedHost,
  }) async {
    if (_disposed) {
      throw StateError('LanSyncServer has been disposed');
    }
    if (_lifecycleTransitionFuture != null) {
      return _lifecycleTransitionFuture!;
    }

    final epoch = _lifecycleEpoch;
    final future = _ensureHostRunningInternal(
      bindAddress: bindAddress,
      port: port,
      preferredPort: preferredPort,
      advertisedHost: advertisedHost,
      epoch: epoch,
    );
    _lifecycleTransitionFuture = future;
    try {
      return await future;
    } finally {
      if (identical(_lifecycleTransitionFuture, future)) {
        _lifecycleTransitionFuture = null;
      }
    }
  }

  Future<LanSyncHostSession> _ensureHostRunningInternal({
    InternetAddress? bindAddress,
    int? port,
    int? preferredPort,
    String? advertisedHost,
    required int epoch,
  }) async {
    if (_httpServer == null || _session == null) {
      return _startInternal(
        bindAddress: bindAddress,
        port: port,
        preferredPort: preferredPort,
        advertisedHost: advertisedHost,
        epoch: epoch,
      );
    }

    final resolvedIp = advertisedHost ?? await _localIpResolver();
    _assertTransitionActive(epoch);

    final currentSession = _session;
    final currentServer = _httpServer;
    if (currentSession == null || currentServer == null) {
      return _startInternal(
        bindAddress: bindAddress,
        port: port,
        preferredPort: preferredPort,
        advertisedHost: resolvedIp ?? advertisedHost,
        epoch: epoch,
      );
    }

    if (resolvedIp == null || resolvedIp.trim().isEmpty) {
      return currentSession;
    }

    final httpAlive = await _httpHealthCheck(currentServer);
    _assertTransitionActive(epoch);

    final ipChanged = resolvedIp.trim() != currentSession.host;
    final responderDown =
        discoveryTransport != null && !discoveryTransport!.isResponderRunning;

    if (ipChanged || !httpAlive) {
      final preservedCode = _activePairCode;
      _cancelPendingSseChange();
      await _closeAllSseClients();
      _httpServer = null;
      _session = null;
      await discoveryTransport?.stopResponder();
      await _closeHttpServerGracefully(currentServer);
      if (_disposed || epoch != _lifecycleEpoch) {
        _emitHostSession(null);
        throw StateError('LanSyncServer was stopped');
      }
      try {
        return await _startInternal(
          bindAddress: bindAddress,
          port: port,
          preferredPort: preferredPort,
          advertisedHost: resolvedIp.trim(),
          preservedPairCode: preservedCode,
          epoch: epoch,
        );
      } catch (_) {
        _emitHostSession(null);
        rethrow;
      }
    }

    if (responderDown) {
      await _startDiscoveryResponderSafe(
        LanDiscoveryHostInfo(
          deviceId: deviceId,
          deviceName: deviceName,
          host: currentSession.host,
          port: currentSession.port,
          protocolVersion: LanSyncProtocol.protocolVersion,
        ),
      );
    }

    return currentSession;
  }

  void _assertTransitionActive(int epoch) {
    if (_disposed) {
      throw StateError('LanSyncServer has been disposed');
    }
    if (epoch != _lifecycleEpoch) {
      throw StateError('LanSyncServer was stopped');
    }
  }

  static Future<bool> _defaultHttpServerHealthCheck(HttpServer server) async {
    Socket? probe;
    try {
      final targetAddress = server.address == InternetAddress.anyIPv4
          ? InternetAddress.loopbackIPv4
          : server.address;
      probe = await Socket.connect(
        targetAddress,
        server.port,
        timeout: const Duration(milliseconds: 250),
      );
      return true;
    } on SocketException {
      return false;
    } on TimeoutException {
      return false;
    } finally {
      probe?.destroy();
    }
  }

  Future<LanSyncHostSession> _startInternal({
    InternetAddress? bindAddress,
    int? port,
    int? preferredPort,
    String? advertisedHost,
    String? preservedPairCode,
    required int epoch,
  }) async {
    final hostIp = advertisedHost ?? await _localIpResolver();
    _assertTransitionActive(epoch);
    if (hostIp == null || hostIp.trim().isEmpty) {
      throw const LanSyncException(LanSyncErrorCode.localNetworkUnavailable);
    }

    final effectiveBindAddress = bindAddress ?? InternetAddress.anyIPv4;
    final handler = buildHandler();
    final HttpServer server;
    if (port != null) {
      server = await shelf_io.serve(handler, effectiveBindAddress, port);
    } else {
      final targetPort = preferredPort ?? LanSyncProtocol.defaultHostPort;
      if (targetPort <= 0) {
        server = await shelf_io.serve(handler, effectiveBindAddress, 0);
      } else {
        server = await _serveWithFallback(
          handler,
          effectiveBindAddress,
          targetPort,
        );
      }
    }

    if (_disposed || epoch != _lifecycleEpoch) {
      await _forceCloseHttpServer(server);
      _assertTransitionActive(epoch);
    }

    final hostSyncEpoch = await peerStore.getOrCreateHostSyncEpoch();
    if (_disposed || epoch != _lifecycleEpoch) {
      await _forceCloseHttpServer(server);
      _assertTransitionActive(epoch);
    }

    _activePairCode = preservedPairCode ?? _generatePairCode();
    _hostSessionId = _uuid.v4();
    _hostSyncEpoch = hostSyncEpoch;
    _revision = 0;
    _httpServer = server;

    final qrPayload = LanSyncQrPayload(
      protocolVersion: LanSyncProtocol.protocolVersion,
      host: hostIp,
      port: server.port,
      pairCode: _activePairCode!,
      deviceName: deviceName,
    );

    _session = LanSyncHostSession(
      host: hostIp,
      port: server.port,
      pairCode: _activePairCode!,
      deviceName: deviceName,
      qrPayload: qrPayload,
    );
    await _startDiscoveryResponderSafe(
      LanDiscoveryHostInfo(
        deviceId: deviceId,
        deviceName: deviceName,
        host: hostIp,
        port: server.port,
        protocolVersion: LanSyncProtocol.protocolVersion,
      ),
    );
    if (_disposed || epoch != _lifecycleEpoch) {
      await discoveryTransport?.stopResponder();
      await _forceCloseHttpServer(server);
      if (identical(_httpServer, server)) {
        _httpServer = null;
        _session = null;
        _activePairCode = null;
      }
      _assertTransitionActive(epoch);
    }
    _emitHostSession(_session);
    return _session!;
  }

  Future<void> _startDiscoveryResponderSafe(
    LanDiscoveryHostInfo hostInfo,
  ) async {
    final transport = discoveryTransport;
    if (transport == null) return;
    try {
      await transport.startResponder(hostInfo: hostInfo);
    } on SocketException {
      // Discovery responder failure must never block HTTP LAN sync hosting.
    }
  }

  Future<HttpServer> _serveWithFallback(
    Handler handler,
    InternetAddress bindAddress,
    int preferredPort,
  ) async {
    try {
      return await shelf_io.serve(handler, bindAddress, preferredPort);
    } on SocketException {
      return shelf_io.serve(handler, bindAddress, 0);
    }
  }

  LanSyncHostSession? regeneratePairCode() {
    final current = _session;
    if (current == null || _httpServer == null) return null;
    final nextCode = _generatePairCode();
    _activePairCode = nextCode;
    final qrPayload = LanSyncQrPayload(
      protocolVersion: LanSyncProtocol.protocolVersion,
      host: current.host,
      port: current.port,
      pairCode: nextCode,
      deviceName: current.deviceName,
    );
    _session = LanSyncHostSession(
      host: current.host,
      port: current.port,
      pairCode: nextCode,
      deviceName: current.deviceName,
      qrPayload: qrPayload,
    );
    _emitHostSession(_session);
    return _session;
  }

  Future<void> stop() async {
    _lifecycleEpoch++;
    _cancelPendingSseChange();
    await _closeAllSseClients();
    final server = _httpServer;
    final hadSession = _session != null || server != null;
    _httpServer = null;
    _session = null;
    _activePairCode = null;
    _hostSessionId = '';
    _revision = 0;
    final closeServerFuture =
        server == null ? null : _closeHttpServerGracefully(server);
    await discoveryTransport?.stopResponder();
    if (closeServerFuture != null) {
      await closeServerFuture;
    }
    if (hadSession) {
      _emitHostSession(null);
    }
  }

  static Future<void> _closeHttpServerGracefully(HttpServer server) async {
    server.idleTimeout = null;
    try {
      await server.close().timeout(const Duration(milliseconds: 150));
    } on TimeoutException {
      await server.close(force: true);
    }
  }

  static Future<void> _forceCloseHttpServer(HttpServer server) async {
    server.idleTimeout = null;
    await server.close(force: true);
  }

  Future<void> dispose() async {
    _disposed = true;
    await stop();
    await _syncCompletedController.close();
    await _hostSessionController.close();
  }

  void _emitHostSession(LanSyncHostSession? session) {
    if (!_hostSessionController.isClosed) {
      _hostSessionController.add(session);
    }
  }

  /// Builds the `shelf` [Handler] with RFC1918/loopback network guard and
  /// `/sync/handshake` + `/sync/exchange` routes.
  Handler buildHandler({RemoteAddressResolver? remoteAddressResolver}) {
    final resolveRemote = remoteAddressResolver ?? _defaultRemoteAddress;

    Future<Response> router(Request request) async {
      final remoteAddress = resolveRemote(request);
      if (remoteAddress == null || !isPrivateOrLoopbackAddress(remoteAddress)) {
        return _jsonResponse(
          HttpStatus.forbidden,
          {'error': 'non_private_network'},
        );
      }

      if (request.method == 'POST' && request.url.path == 'sync/handshake') {
        return _handleHandshake(request);
      }
      if (request.method == 'POST' && request.url.path == 'sync/exchange') {
        return _handleExchange(request);
      }
      if (request.method == 'GET' && request.url.path == 'sync/events') {
        return _handleEvents(request);
      }
      if (request.method == 'GET' &&
          request.url.path == 'sync/backup-snapshot') {
        return _handleBackupSnapshot(request);
      }

      return _jsonResponse(HttpStatus.notFound, {'error': 'not_found'});
    }

    return router;
  }

  Future<Response> _handleHandshake(Request request) async {
    final body = await _readJsonObject(request);
    if (body == null) {
      return _jsonResponse(HttpStatus.badRequest, {'error': 'invalid_json'});
    }

    final peerDeviceId = body['peerDeviceId'];
    final peerName = body['peerName'];
    final pairCode = body['pairCode'];
    final pairToken = body['pairToken'];

    if (peerDeviceId is! String ||
        peerDeviceId.trim().isEmpty ||
        peerName is! String ||
        peerName.trim().isEmpty) {
      return _jsonResponse(HttpStatus.badRequest, {'error': 'invalid_peer'});
    }

    final trimmedPeerId = peerDeviceId.trim();
    final trimmedPeerName = peerName.trim();
    final now = _clock.nowUtcEpochMs();
    final expiresAtUtc = now + LanSyncProtocol.defaultTokenTtl.inMilliseconds;
    String? issuedToken;

    if (pairCode is String && pairCode.trim().isNotEmpty) {
      if (_activePairCode != null && pairCode.trim() == _activePairCode) {
        issuedToken = '${_uuid.v4()}-${_uuid.v4()}';
      }
    } else if (pairToken is String && pairToken.trim().isNotEmpty) {
      final lookup = await peerStore.lookupIssuedToken(
        peerDeviceId: trimmedPeerId,
        token: pairToken.trim(),
        nowUtcMs: now,
      );
      if (lookup != null) {
        if (lookup.matchedPreviousToken) {
          // Client missed the rotated handshake response; re-deliver the active token
          // while preserving the grace token until /sync/exchange confirms it.
          issuedToken = lookup.activeToken;
        } else {
          final remainingMs = lookup.activeExpiresAtUtc - now;
          if (remainingMs > LanSyncProtocol.tokenRenewalThreshold.inMilliseconds) {
            issuedToken = lookup.activeToken;
          } else {
            issuedToken = '${_uuid.v4()}-${_uuid.v4()}';
          }
        }
      }
    }

    if (issuedToken == null) {
      return _jsonResponse(HttpStatus.unauthorized, {'error': 'unauthorized'});
    }

    await peerStore.saveIssuedToken(
      peerDeviceId: trimmedPeerId,
      displayName: trimmedPeerName,
      token: issuedToken,
      expiresAtUtc: expiresAtUtc,
      nowUtcMs: now,
      retainPreviousAsGrace: true,
    );

    final hostSyncEpoch = await peerStore.getOrCreateHostSyncEpoch();
    _hostSyncEpoch = hostSyncEpoch;

    return _jsonResponse(HttpStatus.ok, {
      'hostDeviceId': deviceId,
      'hostName': deviceName,
      'protocolVersion': LanSyncProtocol.protocolVersion,
      'schemaVersion': db.schemaVersion,
      'pairToken': issuedToken,
      'tokenExpiresAtUtc': expiresAtUtc,
      'hostSyncEpoch': hostSyncEpoch,
    });
  }

  Future<({String peerDeviceId, String token})?> _authenticateBearerToken(
    Request request, {
    required int nowUtcMs,
  }) async {
    final authHeader = request.headers[HttpHeaders.authorizationHeader];
    if (authHeader == null || !authHeader.startsWith('Bearer ')) {
      return null;
    }
    final token = authHeader.substring('Bearer '.length).trim();
    if (token.isEmpty) {
      return null;
    }
    final peerDeviceId = await peerStore.findPeerByIssuedToken(
      token: token,
      nowUtcMs: nowUtcMs,
    );
    if (peerDeviceId == null) {
      return null;
    }
    return (peerDeviceId: peerDeviceId, token: token);
  }

  Future<Response> _handleEvents(Request request) async {
    final now = _clock.nowUtcEpochMs();
    final auth = await _authenticateBearerToken(request, nowUtcMs: now);
    if (auth == null) {
      return _jsonResponse(HttpStatus.unauthorized, {'error': 'unauthorized'});
    }

    final controller = StreamController<List<int>>();
    final connection = _SseClientConnection(
      peerDeviceId: auth.peerDeviceId,
      controller: controller,
    );
    final previous = _sseClients.remove(auth.peerDeviceId);
    if (previous != null) {
      unawaited(previous.close());
    }
    _sseClients[auth.peerDeviceId] = connection;
    _ensureSseHeartbeatTimer();
    controller.onCancel = () {
      if (identical(_sseClients[auth.peerDeviceId], connection)) {
        _sseClients.remove(auth.peerDeviceId);
        if (_sseClients.isEmpty) {
          _stopSseHeartbeatTimer();
        }
      }
      if (!controller.isClosed) {
        unawaited(controller.close());
      }
    };

    final hostSyncEpoch = await peerStore.getOrCreateHostSyncEpoch();
    _hostSyncEpoch = hostSyncEpoch;

    final helloEvent = LanSyncSseEvent(
      type: LanSyncSseEventType.hello,
      hostSessionId: _hostSessionId.isNotEmpty ? _hostSessionId : _uuid.v4(),
      revision: _revision,
      hostSyncEpoch: hostSyncEpoch,
    );
    connection.sendFrame(helloEvent.toSseFrame());

    return Response.ok(
      controller.stream,
      headers: const {
        HttpHeaders.contentTypeHeader: 'text/event-stream; charset=utf-8',
        HttpHeaders.cacheControlHeader: 'no-cache, no-transform',
        HttpHeaders.connectionHeader: 'keep-alive',
      },
      context: const {'shelf.io.buffer_output': false},
    );
  }

  Future<Response> _handleBackupSnapshot(Request request) async {
    final now = _clock.nowUtcEpochMs();
    final auth = await _authenticateBearerToken(request, nowUtcMs: now);
    if (auth == null) {
      return _jsonResponse(HttpStatus.unauthorized, {'error': 'unauthorized'});
    }

    final rawSchemaVersion = request.url.queryParameters['schemaVersion'] ??
        request.headers[LanSyncProtocol.schemaVersionHeader];
    final clientSchemaVersion = rawSchemaVersion == null
        ? null
        : int.tryParse(rawSchemaVersion.trim());
    if (clientSchemaVersion == null) {
      return _jsonResponse(
        HttpStatus.badRequest,
        {'error': 'invalid_schema_version'},
      );
    }
    if (clientSchemaVersion != db.schemaVersion) {
      return _jsonResponse(HttpStatus.conflict, {
        'error': 'schema_version_mismatch',
        'message': '两端数据结构版本不一致，请先升级低版本端后再同步。',
        'hostSchemaVersion': db.schemaVersion,
        'clientSchemaVersion': clientSchemaVersion,
      });
    }

    final parentDir = _snapshotTempParentDir ?? Directory.systemTemp;
    final tempDir = await parentDir.createTemp('jiumi_lan_snapshot_');
    final archivePath = p.join(
      tempDir.path,
      'snapshot.${BackupConstants.fileExtension}',
    );
    try {
      final producer = _backupSnapshotProducer;
      if (producer != null) {
        await producer(archivePath);
      } else {
        await _createDefaultBackupSnapshot(archivePath, tempDir);
      }

      final archiveFile = File(archivePath);
      if (!await archiveFile.exists()) {
        throw const FileSystemException('Snapshot archive was not created');
      }
      final length = await archiveFile.length();
      await peerStore.confirmIssuedToken(
        peerDeviceId: auth.peerDeviceId,
        token: auth.token,
      );
      final hostSyncEpoch = await peerStore.getOrCreateHostSyncEpoch();
      _hostSyncEpoch = hostSyncEpoch;

      return Response.ok(
        _streamSnapshotAndCleanup(archiveFile, tempDir),
        headers: {
          HttpHeaders.contentTypeHeader: BackupConstants.mimeType,
          HttpHeaders.contentLengthHeader: '$length',
          LanSyncProtocol.hostSyncEpochHeader: hostSyncEpoch,
        },
      );
    } catch (_) {
      await _deleteDirectorySafe(tempDir);
      return _jsonResponse(
        HttpStatus.internalServerError,
        {'error': 'snapshot_create_failed'},
      );
    }
  }

  Future<void> _createDefaultBackupSnapshot(
    String outputArchivePath,
    Directory scratchDir,
  ) async {
    final snapshotDbPath = p.join(
      scratchDir.path,
      BackupConstants.databaseEntryName,
    );
    final escapedPath = snapshotDbPath.replaceAll("'", "''");
    await db.customStatement("VACUUM INTO '$escapedPath';");

    final schemaVersion = db.schemaVersion;
    final createdAtUtc = _clock.nowUtc();
    await Isolate.run(
      () => packBackupArchiveSync(
        snapshotDbPath: snapshotDbPath,
        outputArchivePath: outputArchivePath,
        schemaVersion: schemaVersion,
        appVersion: BackupConstants.defaultAppVersion,
        createdAtUtc: createdAtUtc,
      ),
    );
  }

  Stream<List<int>> _streamSnapshotAndCleanup(
    File archiveFile,
    Directory tempDir,
  ) async* {
    try {
      yield* archiveFile.openRead();
    } finally {
      await _deleteDirectorySafe(tempDir);
    }
  }

  static Future<void> _deleteDirectorySafe(Directory dir) async {
    try {
      if (await dir.exists()) {
        await dir.delete(recursive: true);
      }
    } catch (_) {
      // Best-effort cleanup of temporary snapshot artifacts.
    }
  }

  /// Schedules a debounced SSE `change` broadcast to all connected clients.
  ///
  /// Uses a trailing debounce window ([_sseDebounce]) capped by a maximum wait
  /// duration ([_sseMaxWait]) so rapid edits coalesce while continuous edits
  /// still flush promptly. When all mutations in a batch originate from the
  /// same remote peer, [originDeviceId] is preserved so that peer can suppress
  /// its own echo; mixed-origin batches clear `originDeviceId` so all peers pull.
  void notifyDataChanged({String? originDeviceId}) {
    if (_disposed || !isRunning || _hostSessionId.isEmpty) return;

    final normalizedOrigin =
        originDeviceId != null && originDeviceId.trim().isNotEmpty
            ? originDeviceId.trim()
            : null;
    if (!_hasPendingSseChange) {
      _hasPendingSseChange = true;
      _pendingSseOriginDeviceId = normalizedOrigin;
      _pendingSseOriginMixed = false;
    } else if (!_pendingSseOriginMixed &&
        _pendingSseOriginDeviceId != normalizedOrigin) {
      _pendingSseOriginMixed = true;
      _pendingSseOriginDeviceId = null;
    }

    _sseDebounceTimer?.cancel();
    _sseDebounceTimer = Timer(_sseDebounce, _flushPendingSseChange);
    _sseMaxWaitTimer ??= Timer(_sseMaxWait, _flushPendingSseChange);
  }

  void _flushPendingSseChange() {
    _sseDebounceTimer?.cancel();
    _sseDebounceTimer = null;
    _sseMaxWaitTimer?.cancel();
    _sseMaxWaitTimer = null;

    if (!_hasPendingSseChange) return;
    final origin = _pendingSseOriginMixed ? null : _pendingSseOriginDeviceId;
    _hasPendingSseChange = false;
    _pendingSseOriginDeviceId = null;
    _pendingSseOriginMixed = false;

    if (_disposed || !isRunning || _hostSessionId.isEmpty) return;

    _revision++;
    final event = LanSyncSseEvent(
      type: LanSyncSseEventType.change,
      hostSessionId: _hostSessionId,
      revision: _revision,
      originDeviceId: origin,
      hostSyncEpoch: _hostSyncEpoch,
    );
    final frame = event.toSseFrame();
    for (final client in _sseClients.values.toList(growable: false)) {
      client.sendFrame(frame);
    }
  }

  void _cancelPendingSseChange() {
    _sseDebounceTimer?.cancel();
    _sseDebounceTimer = null;
    _sseMaxWaitTimer?.cancel();
    _sseMaxWaitTimer = null;
    _hasPendingSseChange = false;
    _pendingSseOriginDeviceId = null;
    _pendingSseOriginMixed = false;
  }

  void _ensureSseHeartbeatTimer() {
    if (_sseHeartbeatTimer != null ||
        _sseClients.isEmpty ||
        _sseHeartbeatInterval <= Duration.zero) {
      return;
    }
    _sseHeartbeatTimer = Timer.periodic(_sseHeartbeatInterval, (_) {
      if (_disposed || !isRunning || _sseClients.isEmpty) {
        _stopSseHeartbeatTimer();
        return;
      }
      for (final client in _sseClients.values.toList(growable: false)) {
        client.sendFrame(LanSyncProtocol.sseHeartbeatFrame);
      }
    });
  }

  void _stopSseHeartbeatTimer() {
    _sseHeartbeatTimer?.cancel();
    _sseHeartbeatTimer = null;
  }

  Future<void> _closeAllSseClients() async {
    _stopSseHeartbeatTimer();
    if (_sseClients.isEmpty) return;
    final clients = _sseClients.values.toList(growable: false);
    _sseClients.clear();
    await Future.wait(clients.map((client) => client.close()));
  }

  Future<Response> _handleExchange(Request request) async {
    final now = _clock.nowUtcEpochMs();
    final auth = await _authenticateBearerToken(request, nowUtcMs: now);
    if (auth == null) {
      return _jsonResponse(HttpStatus.unauthorized, {'error': 'unauthorized'});
    }
    final peerDeviceId = auth.peerDeviceId;
    final token = auth.token;

    final body = await _readJsonObject(request);
    if (body == null) {
      return _jsonResponse(HttpStatus.badRequest, {'error': 'invalid_json'});
    }

    final SyncPayload incoming;
    try {
      incoming = SyncPayload.fromJson(body);
    } catch (_) {
      return _jsonResponse(HttpStatus.badRequest, {'error': 'invalid_payload'});
    }

    if (incoming.schemaVersion != db.schemaVersion) {
      return _jsonResponse(HttpStatus.conflict, {
        'error': 'schema_version_mismatch',
        'message': '两端数据结构版本不一致，请先升级低版本端后再同步。',
        'hostSchemaVersion': db.schemaVersion,
        'clientSchemaVersion': incoming.schemaVersion,
      });
    }

    final mergeResult = await _mergeEngine.mergeIncoming(incoming);
    final mergedSnapshot = await _mergeEngine.exportSnapshot();
    await peerStore.confirmIssuedToken(
      peerDeviceId: peerDeviceId,
      token: token,
    );

    final deltaPayload = _buildPeerDeltaPayload(
      mergedSnapshot: mergedSnapshot,
      clientSnapshot: incoming,
    );
    final sentCount = deltaPayload.totalRecords;

    final peerName =
        await peerStore.findPeerDisplayName(peerDeviceId) ?? incoming.deviceId;
    if (!_syncCompletedController.isClosed) {
      _syncCompletedController.add(
        LanSyncSummary(
          peerDeviceId: peerDeviceId,
          peerName: peerName,
          sentCount: sentCount,
          receivedCount: mergeResult.receivedCount,
          syncedAtUtc: now,
        ),
      );
    }
    if (mergeResult.receivedCount > 0) {
      notifyDataChanged(originDeviceId: peerDeviceId);
    }

    return _jsonResponse(HttpStatus.ok, {
      'sentCount': sentCount,
      'receivedCount': mergeResult.receivedCount,
      'payload': deltaPayload.toJson(),
    });
  }

  static SyncPayload _buildPeerDeltaPayload({
    required SyncPayload mergedSnapshot,
    required SyncPayload clientSnapshot,
  }) {
    final clientWh = {for (final w in clientSnapshot.warehouses) w.id: w};
    final missingWarehouses = <SyncWarehouseDto>[];
    for (final w in mergedSnapshot.warehouses) {
      final c = clientWh[w.id];
      if (c == null ||
          c.updatedAt != w.updatedAt ||
          c.updatedByDeviceId != w.updatedByDeviceId ||
          c.isDefault != w.isDefault ||
          c.deletedAt != w.deletedAt) {
        missingWarehouses.add(w);
      }
    }

    final clientStyles = {for (final s in clientSnapshot.styles) s.id: s};
    final missingStyles = <SyncStyleDto>[];
    for (final s in mergedSnapshot.styles) {
      final c = clientStyles[s.id];
      if (c == null ||
          c.updatedAt != s.updatedAt ||
          c.updatedByDeviceId != s.updatedByDeviceId ||
          c.sortOrder != s.sortOrder ||
          c.deletedAt != s.deletedAt) {
        missingStyles.add(s);
      }
    }

    final clientSkus = {for (final k in clientSnapshot.skus) k.id: k};
    final missingSkus = <SyncSkuDto>[];
    for (final k in mergedSnapshot.skus) {
      final c = clientSkus[k.id];
      if (c == null ||
          c.updatedAt != k.updatedAt ||
          c.updatedByDeviceId != k.updatedByDeviceId ||
          c.styleId != k.styleId ||
          c.deletedAt != k.deletedAt) {
        missingSkus.add(k);
      }
    }

    final clientMovementIds = {
      for (final m in clientSnapshot.stockMovements) m.id,
    };
    final missingMovements = mergedSnapshot.stockMovements
        .where((m) => !clientMovementIds.contains(m.id))
        .toList(growable: false);

    return SyncPayload(
      schemaVersion: mergedSnapshot.schemaVersion,
      deviceId: mergedSnapshot.deviceId,
      warehouses: missingWarehouses,
      styles: missingStyles,
      skus: missingSkus,
      stockMovements: missingMovements,
    );
  }

  static InternetAddress? _defaultRemoteAddress(Request request) {
    final info = request.context['shelf.io.connection_info'];
    if (info is HttpConnectionInfo) {
      return info.remoteAddress;
    }
    return null;
  }

  static String _generatePairCode() {
    final value = _secureRandom.nextInt(1000000);
    return value.toString().padLeft(6, '0');
  }

  static Future<Map<String, dynamic>?> _readJsonObject(Request request) async {
    try {
      final raw = await request.readAsString();
      final decoded = jsonDecode(raw);
      return decoded is Map<String, dynamic> ? decoded : null;
    } on FormatException {
      return null;
    }
  }

  static Response _jsonResponse(int statusCode, Map<String, Object?> body) {
    return Response(
      statusCode,
      body: jsonEncode(body),
      headers: const {
        HttpHeaders.contentTypeHeader: 'application/json; charset=utf-8',
      },
    );
  }
}

class _SseClientConnection {
  _SseClientConnection({
    required this.peerDeviceId,
    required this.controller,
  });

  final String peerDeviceId;
  final StreamController<List<int>> controller;

  void sendFrame(String frame) {
    if (controller.isClosed) return;
    try {
      controller.add(utf8.encode(frame));
    } catch (_) {
      // Ignore writes to closing/cancelled streams.
    }
  }

  Future<void> close() async {
    if (!controller.isClosed) {
      await controller.close();
    }
  }
}

