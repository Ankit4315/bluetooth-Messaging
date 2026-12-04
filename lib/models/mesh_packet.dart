import 'dart:convert';

class MeshPacket {
  final String msgId;
  final String senderId;
  int ttl;
  final String payload;
  final String? recipientId; // set for one-to-one messages
  final bool isHello; // tells the recipient that we connected to them

  MeshPacket({
    required this.msgId,
    required this.senderId,
    this.ttl = 3,
    required this.payload,
    this.recipientId,
    this.isHello = false,
  });

  List<int> toBytes() {
    final jsonStr = jsonEncode({
      'i': msgId,
      's': senderId,
      't': ttl,
      'p': payload,
      if (recipientId != null) 'r': recipientId,
      if (isHello) 'h': true,
    });
    return utf8.encode(jsonStr);
  }

  factory MeshPacket.fromBytes(List<int> bytes) {
    final data = jsonDecode(utf8.decode(bytes));
    return MeshPacket(
      msgId: data['i'],
      senderId: data['s'],
      ttl: data['t'],
      payload: data['p'],
      recipientId: data['r'],
      isHello: data['h'] == true,
    );
  }
}