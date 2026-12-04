import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_ble_peripheral/flutter_ble_peripheral.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'package:permission_handler/permission_handler.dart';

import '../models/mesh_packet.dart';

// Must match the UUIDs in MainActivity.kt
const String appServiceUuid = "12345678-1234-5678-1234-567812345678";
const String rxCharacteristicUuid = "87654321-4321-8765-4321-876543210987";

enum RadioState { starting, permissionDenied, unavailable, off, on }

/// Runs the Bluetooth radio and notifies listeners when its status changes.
class RadioManager extends ChangeNotifier {
  static const MethodChannel _gattChannel = MethodChannel('mesh.gatt.server');

  void Function(MeshPacket packet)? onMessageReceived;

  /// Temporary name for this session, which other devices read when they connect
  final String myId =
      'User-${Random().nextInt(0x1000000).toRadixString(16).padLeft(6, '0')}';

  final Map<String, BluetoothCharacteristic> _peers = {}; // by peer id
  final Map<String, List<MeshPacket>> _conversations = {}; // by peer id
  final Set<String> _seenMessageIds = {};
  final Set<DeviceIdentifier> _connecting = {};
  final Set<DeviceIdentifier> _failed = {};
  final List<StreamSubscription<dynamic>> _subscriptions = [];
  bool _disposed = false;

  RadioState state = RadioState.starting;
  bool isScanning = false; // looking for other devices
  bool isVisible = false; // other devices can find us
  List<ScanResult> nearbyDevices = []; // devices running this app

  List<String> get peerNames => _peers.keys.toList();

  /// Everyone we are connected to or have exchanged messages with
  List<String> get contacts => {..._peers.keys, ..._conversations.keys}.toList();

  bool isConnectedTo(String peerId) => _peers.containsKey(peerId);

  bool isConnecting(DeviceIdentifier id) => _connecting.contains(id);

  bool hasFailed(DeviceIdentifier id) => _failed.contains(id);

  /// The name of the connected peer on this device, or null if not connected
  String? peerIdFor(DeviceIdentifier id) {
    for (final entry in _peers.entries) {
      if (entry.value.remoteId == id) return entry.key;
    }
    return null;
  }

  List<MeshPacket> messagesWith(String peerId) =>
      List.unmodifiable(_conversations[peerId] ?? const <MeshPacket>[]);

  Future<void> initialize() async {
    try {
      if (Platform.isAndroid) {
        final statuses = await [
          Permission.bluetoothScan,
          Permission.bluetoothConnect,
          Permission.bluetoothAdvertise,
          Permission.locationWhenInUse,
        ].request();
        final denied = [
          Permission.bluetoothScan,
          Permission.bluetoothConnect,
          Permission.bluetoothAdvertise,
        ].any((permission) => !(statuses[permission]?.isGranted ?? false));
        if (denied) {
          _setState(RadioState.permissionDenied);
          return;
        }

        // Receive data written to us by other peers (GATT server is Android only)
        _gattChannel.setMethodCallHandler((call) async {
          if (call.method == 'onBytesReceived') {
            _handleIncomingBytes(List<int>.from(call.arguments as List));
          }
        });
      }

      _subscriptions.add(FlutterBluePlus.isScanning.listen((scanning) {
        isScanning = scanning;
        _notify();
      }));

      // Look for other devices running the app
      _subscriptions.add(FlutterBluePlus.onScanResults.listen((results) {
        nearbyDevices = results;
        _notify();
      }));

      // Start the radio every time Bluetooth is switched on
      _subscriptions.add(FlutterBluePlus.adapterState.listen(
        _onAdapterState,
        onError: (Object e) {
          debugPrint("Adapter error: $e");
          _setState(RadioState.unavailable);
        },
      ));
    } catch (e) {
      debugPrint("Radio init error: $e");
      _setState(RadioState.unavailable);
    }
  }

  Future<void> turnOnBluetooth() async {
    try {
      await FlutterBluePlus.turnOn();
    } catch (e) {
      debugPrint("Turn on error: $e");
    }
  }

  Future<void> _onAdapterState(BluetoothAdapterState adapterState) async {
    switch (adapterState) {
      case BluetoothAdapterState.on:
        if (state == RadioState.on) return;
        _setState(RadioState.on);
        await _startRadio();
      case BluetoothAdapterState.off:
        _peers.clear();
        nearbyDevices = [];
        isVisible = false;
        _setState(RadioState.off);
      case BluetoothAdapterState.unauthorized:
        _setState(RadioState.permissionDenied);
      case BluetoothAdapterState.unavailable:
        _setState(RadioState.unavailable);
      default:
        break; // unknown, turningOn, turningOff
    }
  }

  Future<void> _startRadio() async {
    // Make this device discoverable
    try {
      if (Platform.isAndroid) {
        await _gattChannel.invokeMethod('startGattServer', myId);
      }
      await FlutterBlePeripheral().start(
        advertiseData: const AdvertiseDataCore(serviceUuid: appServiceUuid),
      );
      isVisible = await FlutterBlePeripheral().isAdvertising;
    } catch (e) {
      debugPrint("Advertising error: $e");
      isVisible = false;
    }
    _notify();

    try {
      await FlutterBluePlus.startScan(
        withServices: [Guid(appServiceUuid)],
        continuousUpdates: true,
        continuousDivisor: 4,
        removeIfGone: const Duration(seconds: 30),
      );
    } catch (e) {
      debugPrint("Scan error: $e");
    }
  }

  void _setState(RadioState newState) {
    state = newState;
    _notify();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    for (final subscription in _subscriptions) {
      subscription.cancel();
    }
    super.dispose();
  }

  /// Sends a message to one connected device only. Returns false if it failed.
  Future<bool> sendDirectMessage(String peerId, String text) async {
    final peer = _peers[peerId];
    if (peer == null) return false;

    final packet = _newPacket(text, recipientId: peerId, ttl: 1);
    try {
      await peer.write(packet.toBytes(), withoutResponse: false);
    } catch (e) {
      debugPrint("Write failed: $e");
      return false;
    }
    _addToConversation(peerId, packet);
    return true;
  }

  Future<void> broadcastMessage(String text) async {
    final packet = _newPacket(text);
    _seenMessageIds.add(packet.msgId);
    await _writeToAllPeers(packet.toBytes());
  }

  MeshPacket _newPacket(String text,
      {String? recipientId, int ttl = 3, bool isHello = false}) {
    return MeshPacket(
      msgId: '$myId-${DateTime.now().microsecondsSinceEpoch}',
      senderId: myId,
      recipientId: recipientId,
      isHello: isHello,
      ttl: ttl,
      payload: text,
    );
  }

  void _addToConversation(String peerId, MeshPacket packet) {
    _conversations.putIfAbsent(peerId, () => []).add(packet);
    _notify();
  }

  /// Connects to a nearby device. Returns its name, or null if it failed.
  /// With [sayHello] the other device is asked to connect back, so it can reply.
  Future<String?> connect(BluetoothDevice device, {bool sayHello = true}) async {
    final existing = peerIdFor(device.remoteId);
    if (existing != null) return existing;
    if (!_connecting.add(device.remoteId)) return null;
    _failed.remove(device.remoteId);
    _notify();

    try {
      // connect() also requests a 512 byte MTU on Android
      await device.connect(timeout: const Duration(seconds: 15));

      // Drop the peer from the list when the link is lost
      final connection = device.connectionState.listen((connectionState) {
        if (connectionState == BluetoothConnectionState.disconnected) {
          _peers.removeWhere((_, c) => c.remoteId == device.remoteId);
          _notify();
        }
      });
      device.cancelWhenDisconnected(connection, delayed: true, next: true);

      final services = await device.discoverServices();
      final characteristic = services
          .where((s) => s.uuid == Guid(appServiceUuid))
          .expand((s) => s.characteristics)
          .firstWhere((c) => c.uuid == Guid(rxCharacteristicUuid));

      // Ask the other device who it is
      final peerId = utf8.decode(await characteristic.read());
      if (peerId.isEmpty) throw StateError('Device did not send a name');

      if (sayHello) {
        final hello = _newPacket('', recipientId: peerId, ttl: 1, isHello: true);
        await characteristic.write(hello.toBytes(), withoutResponse: false);
      }
      _peers[peerId] = characteristic;
      return peerId;
    } catch (e) {
      debugPrint("Connection error: $e");
      _failed.add(device.remoteId);
      await device.disconnect().catchError((_) {});
      return null;
    } finally {
      _connecting.remove(device.remoteId);
      _notify();
    }
  }

  /// Someone connected to us. Find them among the nearby devices and connect.
  Future<void> _connectBack(String wantedPeerId) async {
    for (final result in List.of(nearbyDevices)) {
      if (isConnectedTo(wantedPeerId)) return;
      if (peerIdFor(result.device.remoteId) != null) continue;
      final peerId = await connect(result.device, sayHello: false);
      if (peerId != null && peerId != wantedPeerId) {
        // Not the one who called, and the user did not ask for this link
        _peers.remove(peerId);
        await result.device.disconnect().catchError((_) {});
        _notify();
      }
    }
  }

  void _handleIncomingBytes(List<int> rawBytes) {
    try {
      final packet = MeshPacket.fromBytes(rawBytes);

      // 1. Deduplication check
      if (!_seenMessageIds.add(packet.msgId)) return;

      // 2. One-to-one messages are only for the named device, never forwarded
      if (packet.recipientId != null) {
        if (packet.recipientId != myId) return;
        if (packet.isHello) {
          _conversations.putIfAbsent(packet.senderId, () => []);
          _notify();
          _connectBack(packet.senderId);
        } else {
          _addToConversation(packet.senderId, packet);
        }
        return;
      }

      // 3. Deliver broadcasts
      onMessageReceived?.call(packet);

      // 4. Mesh Forwarding (if hops remain)
      if (packet.ttl > 1) {
        packet.ttl -= 1;
        _writeToAllPeers(packet.toBytes());
      }
    } catch (e) {
      debugPrint("Packet parse error: $e");
    }
  }

  Future<void> _writeToAllPeers(List<int> bytes) async {
    for (final characteristic in List.of(_peers.values)) {
      try {
        await characteristic.write(bytes, withoutResponse: false);
      } catch (e) {
        debugPrint("Write failed: $e");
      }
    }
  }
}
