import 'dart:io';

Future<bool> fileExists(String path) => File(path).exists();

Future<void> deleteFileIfExists(String path) async {
  final file = File(path);
  if (await file.exists()) await file.delete();
}
