import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';
import 'services/radio_manager.dart';
import 'models/mesh_packet.dart';

void main() {
  runApp(const MeshApp());
}

class MeshApp extends StatelessWidget {
  const MeshApp({super.key});

  @override
  Widget build(BuildContext context) {
    return const MaterialApp(
      debugShowCheckedModeBanner: false,
      home: ChatScreen(),
    );
  }
}

class ChatScreen extends StatefulWidget {
  const ChatScreen({super.key});

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  final RadioManager _radioManager = RadioManager();
  final List<MeshPacket> _messages = [];
  final TextEditingController _controller = TextEditingController();

  // Generate a temporary mock user ID for this session
  final String _myUserId = "user_${DateTime.now().millisecondsSinceEpoch}";

  @override
  void initState() {
    super.initState();
    _initRadio();
  }

  Future<void> _initRadio() async {
    // Listen for incoming hardware data and update UI
    _radioManager.onMessageReceived = (packet) {
      if (!mounted) return;
      setState(() {
        _messages.add(packet);
      });
    };

    await _radioManager.initialize();
  }

  @override
  void dispose() {
    _radioManager.dispose();
    _controller.dispose();
    super.dispose();
  }

  void _sendMessage() {
    if (_controller.text.trim().isEmpty) return;

    if (_radioManager.peerNames.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('No device connected. Message was not delivered.'),
      ));
      return;
    }

    // 1. Send over the radio waves
    _radioManager.broadcastMessage(_controller.text, _myUserId);

    // 2. Optimistically add to our local screen
    setState(() {
      _messages.add(MeshPacket(
        msgId: "local",
        senderId: _myUserId,
        payload: _controller.text,
      ));
    });

    _controller.clear();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Off-Grid Mesh'),
        backgroundColor: Colors.blueGrey,
      ),
      body: Column(
        children: [
          ListenableBuilder(
            listenable: _radioManager,
            builder: (context, _) => RadioStatusBar(radio: _radioManager),
          ),
          Expanded(
            child: ListView.builder(
              padding: const EdgeInsets.all(16),
              itemCount: _messages.length,
              itemBuilder: (context, index) {
                final msg = _messages[index];
                final isMe = msg.senderId == _myUserId;

                return Align(
                  alignment: isMe ? Alignment.centerRight : Alignment.centerLeft,
                  child: Container(
                    margin: const EdgeInsets.only(bottom: 8),
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: isMe ? Colors.blueAccent : Colors.grey[300],
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(
                      msg.payload,
                      style: TextStyle(color: isMe ? Colors.white : Colors.black87),
                    ),
                  ),
                );
              },
            ),
          ),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(8.0),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _controller,
                      decoration: InputDecoration(
                        hintText: 'Broadcast a message...',
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(24),
                        ),
                        contentPadding: const EdgeInsets.symmetric(horizontal: 16),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  CircleAvatar(
                    radius: 24,
                    backgroundColor: Colors.blueAccent,
                    child: IconButton(
                      icon: const Icon(Icons.send, color: Colors.white),
                      onPressed: _sendMessage,
                    ),
                  )
                ],
              ),
            ),
          )
        ],
      ),
    );
  }
}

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
