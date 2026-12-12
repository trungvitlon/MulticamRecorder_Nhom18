import 'dart:io';
import 'dart:typed_data';

Future<int> getFileSize(String path) async => File(path).length();
Future<Uint8List> readFileBytes(String path) async => File(path).readAsBytes();
Future<void> writeEmptyFile(String path) async => File(path).writeAsString('');
Future<bool> checkFileExists(String path) async => File(path).exists();