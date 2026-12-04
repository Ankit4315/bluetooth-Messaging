import 'dart:async';
import 'dart:io';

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

  final List<BluetoothCharacteristic> _connectedPeers = [];
  final Set<String> _seenMessageIds = {};
  final Set<DeviceIdentifier> _connecting = {};
  final List<StreamSubscription<dynamic>> _subscriptions = [];
  bool _disposed = false;

  RadioState state = RadioState.starting;
  bool isScanning = false; // looking for other devices
  bool isVisible = false; // other devices can find us

  List<String> get peerNames => [
        for (final peer in _connectedPeers)
          peer.device.platformName.isNotEmpty
              ? peer.device.platformName
              : peer.remoteId.str,
      ];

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
        for (final result in results) {
          _connectToPeer(result.device);
        }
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
        _connectedPeers.clear();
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
        await _gattChannel.invokeMethod('startGattServer');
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
        continuousUpdates: true, // lets us reconnect to a lost peer
        continuousDivisor: 8,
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

  Future<void> broadcastMessage(String text, String myUserId) async {
    final packet = MeshPacket(
      msgId: DateTime.now().millisecondsSinceEpoch.toString(),
      senderId: myUserId,
      payload: text,
    );

    _seenMessageIds.add(packet.msgId);
    await _writeToAllPeers(packet.toBytes());
  }

  Future<void> _connectToPeer(BluetoothDevice device) async {
    if (device.isConnected || !_connecting.add(device.remoteId)) return;

    try {
      // connect() also requests a 512 byte MTU on Android
      await device.connect(autoConnect: false);

      // Drop the peer from the list when the link is lost
      final connection = device.connectionState.listen((connectionState) {
        if (connectionState == BluetoothConnectionState.disconnected) {
          _connectedPeers.removeWhere((c) => c.remoteId == device.remoteId);
          _notify();
        }
      });
      device.cancelWhenDisconnected(connection, delayed: true, next: true);

      final services = await device.discoverServices();
      for (final service in services) {
        if (service.uuid != Guid(appServiceUuid)) continue;
        for (final characteristic in service.characteristics) {
          if (characteristic.uuid != Guid(rxCharacteristicUuid)) continue;
          _connectedPeers.removeWhere((c) => c.remoteId == device.remoteId);
          _connectedPeers.add(characteristic);
          _notify();

          // Subscribe to incoming data from this peer
          device.cancelWhenDisconnected(
              characteristic.onValueReceived.listen(_handleIncomingBytes));
          await characteristic.setNotifyValue(true);
        }
      }
    } catch (e) {
      debugPrint("Connection error: $e");
    } finally {
      _connecting.remove(device.remoteId);
    }
  }

  void _handleIncomingBytes(List<int> rawBytes) {
    try {
      final packet = MeshPacket.fromBytes(rawBytes);

      // 1. Deduplication check
      if (!_seenMessageIds.add(packet.msgId)) return;

      // 2. Deliver to the Chat UI
      onMessageReceived?.call(packet);

      // 3. Mesh Forwarding (if hops remain)
      if (packet.ttl > 1) {
        packet.ttl -= 1;
        _writeToAllPeers(packet.toBytes());
      }
    } catch (e) {
      debugPrint("Packet parse error: $e");
    }
  }

  Future<void> _writeToAllPeers(List<int> bytes) async {
    for (final characteristic in List.of(_connectedPeers)) {
      try {
        await characteristic.write(bytes, withoutResponse: false);
      } catch (e) {
        debugPrint("Write failed: $e");
      }
    }
  }
}
