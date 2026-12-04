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

class RadioManager {
  static const MethodChannel _gattChannel = MethodChannel('mesh.gatt.server');

  void Function(MeshPacket packet)? onMessageReceived;

  final List<BluetoothCharacteristic> _connectedPeers = [];
  final Set<String> _seenMessageIds = {};
  final Set<DeviceIdentifier> _connecting = {};

  Future<void> initialize() async {
    try {
      if (Platform.isAndroid) {
        await [
          Permission.bluetoothScan,
          Permission.bluetoothConnect,
          Permission.bluetoothAdvertise,
          Permission.locationWhenInUse,
        ].request();
      }

      // Wait until the Bluetooth adapter is ready
      await FlutterBluePlus.adapterState
          .firstWhere((state) => state == BluetoothAdapterState.on);

      // Receive data written to us by other peers (GATT server is Android only)
      if (Platform.isAndroid) {
        _gattChannel.setMethodCallHandler((call) async {
          if (call.method == 'onBytesReceived') {
            _handleIncomingBytes(List<int>.from(call.arguments as List));
          }
        });
        await _gattChannel.invokeMethod('startGattServer');
      }

      // Make this device discoverable
      await FlutterBlePeripheral().start(
        advertiseData: const AdvertiseDataCore(serviceUuid: appServiceUuid),
      );

      // Look for other devices running the app
      FlutterBluePlus.onScanResults.listen((results) {
        for (final result in results) {
          _connectToPeer(result.device);
        }
      });
      await FlutterBluePlus.startScan(withServices: [Guid(appServiceUuid)]);
    } catch (e) {
      debugPrint("Radio init error: $e");
    }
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

      final services = await device.discoverServices();
      for (final service in services) {
        if (service.uuid != Guid(appServiceUuid)) continue;
        for (final characteristic in service.characteristics) {
          if (characteristic.uuid != Guid(rxCharacteristicUuid)) continue;
          _connectedPeers.removeWhere((c) => c.remoteId == device.remoteId);
          _connectedPeers.add(characteristic);

          // Subscribe to incoming data from this peer
          characteristic.onValueReceived.listen(_handleIncomingBytes);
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
