import 'package:flutter/material.dart';

import '../services/radio_manager.dart';
import '../widgets/nearby_devices_dialog.dart';
import '../widgets/radio_status_bar.dart';
import 'one_to_one_chat.dart';

/// Lists nearby devices so the user can pick one to chat with.
class OneToOneMassaging extends StatelessWidget {
  const OneToOneMassaging({super.key, required this.radio});

  final RadioManager radio;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('One-to-One Message')),
      floatingActionButton: ListenableBuilder(
        listenable: radio,
        builder: (context, _) => FloatingActionButton.extended(
          icon: const Icon(Icons.bluetooth_searching),
          label: Text('Connect (${radio.nearbyDevices.length})'),
          onPressed: () => _showNearbyDevices(context),
        ),
      ),
      body: ListenableBuilder(
        listenable: radio,
        builder: (context, _) {
          final contacts = radio.contacts;

          return Column(
            children: [
              RadioStatusBar(radio: radio),
              ListTile(dense: true, title: Text('Your name: ${radio.myId}')),
              Expanded(
                child: contacts.isEmpty
                    ? const Center(
                        child: Padding(
                          padding: EdgeInsets.all(24),
                          child: Text(
                            'No one connected yet.\n'
                            'Tap Connect to see devices nearby.',
                            textAlign: TextAlign.center,
                          ),
                        ),
                      )
                    : ListView(
                        children: [
                          for (final peerId in contacts)
                            _contactTile(context, peerId),
                        ],
                      ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _contactTile(BuildContext context, String peerId) {
    final messages = radio.messagesWith(peerId);
    final connected = radio.isConnectedTo(peerId);

    return ListTile(
      leading: CircleAvatar(
        backgroundColor: connected ? Colors.green : Colors.grey,
        child: const Icon(Icons.person, color: Colors.white),
      ),
      title: Text(peerId),
      subtitle: Text(
        messages.isNotEmpty
            ? messages.last.payload
            : (connected ? 'Connected' : 'Not connected'),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      onTap: () => _openChat(context, peerId),
    );
  }

  Future<void> _showNearbyDevices(BuildContext context) async {
    final peerId = await showDialog<String>(
      context: context,
      builder: (_) => NearbyDevicesDialog(radio: radio),
    );
    if (peerId != null && context.mounted) _openChat(context, peerId);
  }

  void _openChat(BuildContext context, String peerId) {
    Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => OneToOneChat(radio: radio, peerId: peerId),
    ));
  }
}
