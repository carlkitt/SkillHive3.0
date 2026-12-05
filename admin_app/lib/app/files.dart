import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class PickedFile {
  const PickedFile(this.name, this.bytes);

  final String name;
  final Uint8List bytes;
}

/// Opening and saving files through the Windows dialogs; tests replace it.
abstract class AdminFiles {
  /// A file the admin chose, or null when they cancelled.
  Future<PickedFile?> pick({required List<String> extensions, String? dialogTitle});

  /// Saves [bytes] where the admin chooses; returns where, or null when they cancelled.
  Future<String?> save({required String filename, required Uint8List bytes, String? mimeType, String? dialogTitle});
}

class SystemFiles implements AdminFiles {
  @override
  Future<PickedFile?> pick({required List<String> extensions, String? dialogTitle}) async {
    final file = await FilePicker.pickFile(type: FileType.custom, allowedExtensions: extensions, dialogTitle: dialogTitle);
    if (file == null) return null;
    return PickedFile(file.name, await file.readAsBytes());
  }

  @override
  Future<String?> save({required String filename, required Uint8List bytes, String? mimeType, String? dialogTitle}) async {
    final uri = await FilePicker.saveFile(
      fileName: filename,
      bytes: bytes,
      mimeType: mimeType ?? 'application/octet-stream',
      dialogTitle: dialogTitle,
    );
    if (uri == null) return null;
    return uri.scheme == 'file' ? uri.toFilePath() : uri.toString();
  }
}

final filesProvider = Provider<AdminFiles>((ref) => SystemFiles());
