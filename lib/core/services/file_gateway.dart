import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';

/// Lets the user choose where a file goes or comes from. The system picker
/// grants access to that one file, so no storage permission is needed.
abstract interface class FileGateway {
  /// Returns false when the user cancelled.
  Future<bool> save(String name, Uint8List bytes, String mimeType);

  /// Returns null when the user cancelled.
  Future<Uint8List?> pick();
}

class SystemFileGateway implements FileGateway {
  @override
  Future<bool> save(String name, Uint8List bytes, String mimeType) async =>
      await FilePicker.saveFile(
        fileName: name,
        bytes: bytes,
        mimeType: mimeType,
      ) !=
      null;

  @override
  Future<Uint8List?> pick() async =>
      (await FilePicker.pickFile())?.readAsBytes();
}
