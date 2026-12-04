import 'package:flutter/material.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';

import '../services/radio_manager.dart';

/// Popup listing nearby devices running this app.
/// Closes with the peer's name when the user chooses to chat.
class NearbyDevicesDialog extends StatelessWidget {
  const NearbyDevicesDialog({super.key, required this.radio});

  final RadioManager radio;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: radio,
      builder: (context, _) {
        final devices = radio.nearbyDevices;

        return AlertDialog(
          title: Text('Nearby devices (${devices.length})'),
          content: SizedBox(
            width: double.maxFinite,
            child: devices.isEmpty
                ? _emptyMessage()
                : ListView(
                    shrinkWrap: true,
                    children: [
                      for (final result in devices) _deviceTile(context, result),
                    ],
                  ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Close'),
            ),
          ],
        );
      },
    );
  }

  Widget _emptyMessage() {
    final searching = radio.state == RadioState.on && radio.isScanning;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (searching) ...[
          const CircularProgressIndicator(),
          const SizedBox(height: 16),
        ],
        Text(
          searching
              ? 'Searching... Open this app on another phone nearby.'
              : 'Not searching. Check that Bluetooth is on and allowed.',
          textAlign: TextAlign.center,
        ),
      ],
    );
  }

  Widget _deviceTile(BuildContext context, ScanResult result) {
    final id = result.device.remoteId;
    final peerId = radio.peerIdFor(id);
    final advertisedName = result.advertisementData.advName;
    final address = id.str.length > 5 ? id.str.substring(id.str.length - 5) : id.str;
    final signal = result.rssi > -70 ? 'Strong signal' : 'Weak signal';

    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: const Icon(Icons.smartphone),
      title: Text(peerId ??
          (advertisedName.isNotEmpty ? advertisedName : 'Phone $address')),
      subtitle: Text(peerId != null
          ? 'Connected'
          : radio.hasFailed(id)
              ? 'Could not connect. Try again'
              : signal),
      trailing: radio.isConnecting(id)
          ? const SizedBox.square(
              dimension: 24,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : peerId != null
              ? TextButton(
                  onPressed: () => Navigator.of(context).pop(peerId),
                  child: const Text('Chat'),
                )
              : FilledButton(
                  onPressed: () => radio.connect(result.device),
                  child: const Text('Connect'),
                ),
    );
  }
}
