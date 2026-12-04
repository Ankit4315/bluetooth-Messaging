import 'dart:convert';

class MeshPacket {
  final String msgId;
  final String senderId;
  int ttl;
  final String payload;

  MeshPacket({
    required this.msgId,
    required this.senderId,
    this.ttl = 3,
    required this.payload
  });

  List<int> toBytes() {
    final jsonStr = jsonEncode({
      'i': msgId,
      's': senderId,
      't': ttl,
      'p': payload,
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
    );
  }
}