// Add these properties inside your RadioManager class:
import 'package:flutter_blue_plus/flutter_blue_plus.dart';

import '../models/mesh_packet.dart';

final String rxCharacteristicUuid = "87654321-4321-8765-4321-876543210987";
final List<BluetoothCharacteristic> _connectedPeers = [];
final Set<String> _seenMessageIds = {};

Future<void> _connectToPeer(BluetoothDevice device) async {
  if (device.isConnected) return;

  try {
    await device.connect(autoConnect: false);

    // Request a larger MTU on Android so messages don't get cut off at 20 bytes
    await device.requestMtu(512);

    List<BluetoothService> services = await device.discoverServices();
    for (var service in services) {
      if (service.uuid.toString().toLowerCase() == appServiceUuid.toLowerCase()) {
        for (var characteristic in service.characteristics) {
          if (characteristic.uuid.toString().toLowerCase() == rxCharacteristicUuid.toLowerCase()) {
            _connectedPeers.add(characteristic);

            // Subscribe to incoming data from this peer
            await characteristic.setNotifyValue(true);
            characteristic.onValueReceived.listen((rawBytes) {
              _handleIncomingBytes(rawBytes);
            });
          }
        }
      }
    }
  } catch (e) {
    print("Connection error: $e");
  }
}

void _handleIncomingBytes(List<int> rawBytes) {
  try {
    final packet = MeshPacket.fromBytes(rawBytes);

    // 1. Deduplication check
    if (_seenMessageIds.contains(packet.msgId)) return;
    _seenMessageIds.add(packet.msgId);

    // 2. Deliver to the Chat UI
    onMessageReceived?.call(packet);

    // 3. Mesh Forwarding (if hops remain)
    if (packet.ttl > 1) {
      packet.ttl -= 1;
      _writeToAllPeers(packet.toBytes());
    }
  } catch (e) {
    print("Packet parse error: $e");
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

Future<void> _writeToAllPeers(List<int> bytes) async {
  for (var characteristic in _connectedPeers) {
    try {
      await characteristic.write(bytes, withoutResponse: false);
    } catch (e) {
      print("Write failed: $e");
    }
  }
}