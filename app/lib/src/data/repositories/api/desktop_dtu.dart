import 'dart:typed_data';

abstract interface class DesktopDtu {
  Stream<Uint8List> get packets;
  Future<List<Map<String, String>>> discover();
  Future<String> connect({bool reconnect = false, String? address});
  Future<void> disconnect();
  Future<void> rename(String name);
  Future<void> write(List<int> payload, {bool unsignedChecksum = false});
}
