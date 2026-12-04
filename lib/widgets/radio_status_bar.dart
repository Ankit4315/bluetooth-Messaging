import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';

import '../services/radio_manager.dart';

/// Shows whether Bluetooth is on and who we are connected to.
class RadioStatusBar extends StatelessWidget {
  const RadioStatusBar({super.key, required this.radio});

  final RadioManager radio;

  @override
  Widget build(BuildContext context) {
    final peers = radio.peerNames;
    final (IconData icon, Color color, String title, String detail) =
        switch (radio.state) {
      RadioState.starting => (
          Icons.bluetooth,
          Colors.grey,
          'Checking Bluetooth...',
          '',
        ),
      RadioState.permissionDenied => (
          Icons.bluetooth_disabled,
          Colors.red,
          'Bluetooth permission needed',
          'Allow "Nearby devices", then restart the app',
        ),
      RadioState.unavailable => (
          Icons.bluetooth_disabled,
          Colors.red,
          'Bluetooth is not available',
          '',
        ),
      RadioState.off => (
          Icons.bluetooth_disabled,
          Colors.red,
          'Bluetooth is off',
          'Turn it on to find other devices',
        ),
      RadioState.on when peers.isNotEmpty => (
          Icons.bluetooth_connected,
          Colors.green,
          'Connected to ${peers.length} device(s)',
          peers.join(', '),
        ),
      RadioState.on => (
          Icons.bluetooth_searching,
          Colors.orange,
          'Bluetooth is on. No one connected',
          '${radio.isScanning ? 'Searching' : 'Not searching'} - '
              '${radio.isVisible ? 'visible to others' : 'not visible to others'}',
        ),
    };

    return Material(
      color: color.withValues(alpha: 0.12),
      child: ListTile(
        dense: true,
        leading: Icon(icon, color: color),
        title: Text(title),
        subtitle: detail.isEmpty ? null : Text(detail),
        trailing: switch (radio.state) {
          RadioState.off when Theme.of(context).platform == TargetPlatform.android =>
            TextButton(
              onPressed: radio.turnOnBluetooth,
              child: const Text('Turn on'),
            ),
          RadioState.permissionDenied => const TextButton(
              onPressed: openAppSettings,
              child: Text('Settings'),
            ),
          _ => null,
        },
      ),
    );
  }
}
