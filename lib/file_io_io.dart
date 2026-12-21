import 'dart:io';
Future<String?> fileRead(String p) async {
  final f = File(p);
  return await f.exists() ? f.readAsString() : null;
}
Future<void> fileWrite(String p, String s) => File(p).writeAsString(s);
