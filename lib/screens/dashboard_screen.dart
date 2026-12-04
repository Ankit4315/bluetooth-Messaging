import 'package:flutter/material.dart';

import '../messageforsigledevice/one_to_one_massaging.dart';
import '../services/radio_manager.dart';
import '../widgets/radio_status_bar.dart';

class DashboardScreen extends StatefulWidget {
  const DashboardScreen({super.key});

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  // One radio for the whole app, shared with the screens opened from here
  final RadioManager _radio = RadioManager();

  @override
  void initState() {
    super.initState();
    _radio.initialize();
  }

  @override
  void dispose() {
    _radio.dispose();
    super.dispose();
  }

  void _openOneToOne() {
    Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => OneToOneMassaging(radio: _radio),
    ));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Off-Grid Mesh')),
      body: Column(
        children: [
          ListenableBuilder(
            listenable: _radio,
            builder: (context, _) => RadioStatusBar(radio: _radio),
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.all(12),
              children: [
                _FeatureCard(
                  icon: Icons.person,
                  title: 'One-to-One Message',
                  description: 'Private chat with one nearby device',
                  onTap: _openOneToOne,
                ),
                const _FeatureCard(
                  icon: Icons.campaign,
                  title: 'One-to-Many',
                  description: 'Send to many, one way',
                ),
                const _FeatureCard(
                  icon: Icons.groups,
                  title: 'Group Message',
                  description: 'Everyone can send and reply',
                ),
                const _FeatureCard(
                  icon: Icons.hub,
                  title: 'Mesh Network',
                  description: 'Pass messages from device to device',
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// A dashboard option. Without [onTap] it is shown as under construction.
class _FeatureCard extends StatelessWidget {
  const _FeatureCard({
    required this.icon,
    required this.title,
    required this.description,
    this.onTap,
  });

  final IconData icon;
  final String title;
  final String description;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final ready = onTap != null;

    return Card(
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        leading: Icon(icon, size: 32, color: ready ? null : Colors.grey),
        title: Text(title),
        subtitle: Text(ready ? description : '$description\nUnder construction'),
        trailing: Icon(ready ? Icons.chevron_right : Icons.construction),
        onTap: onTap ??
            () => ScaffoldMessenger.of(context)
              ..hideCurrentSnackBar()
              ..showSnackBar(
                  SnackBar(content: Text('$title is under construction'))),
      ),
    );
  }
}
