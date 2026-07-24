import 'package:flutter/material.dart';

class OneToOneMassaging extends StatelessWidget {
  const OneToOneMassaging({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        backgroundColor: Theme.of(context).colorScheme.inversePrimary,
        title: Text("One to One Massaging"),
      ),
        body: const Center(
        child: Text("One to One Massaging Content"),
      ),
    );
  }
}
