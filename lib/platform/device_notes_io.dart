import 'dart:io';

import 'package:shared_preferences/shared_preferences.dart';

import 'device_notes.dart';

DeviceNotes deviceNotes() => Platform.isAndroid || Platform.isIOS ? _PhoneNotes() : FileNotes(_folder());

/// Beside the app's other settings (on Windows the same folder as its
/// preferences file).
Directory _folder() {
  final env = Platform.environment;
  final s = Platform.pathSeparator;
  final base = Platform.isWindows
      ? env['APPDATA'] ?? env['USERPROFILE']
      : Platform.isMacOS
          ? '${env['HOME']}${s}Library${s}Application Support'
          : env['XDG_DATA_HOME'] ?? env['HOME'];
  return Directory('${base ?? Directory.systemTemp.path}${s}com.medbills${s}MedBills${s}counter');
}

/// One file per note. The new text is written beside the old one and then
/// swapped in, so a power cut can never leave half a bill behind — nor touch
/// the app's settings, which are in a file of their own.
class FileNotes implements DeviceNotes {
  FileNotes(this.folder);
  final Directory folder;

  File _file(String key) =>
      File('${folder.path}${Platform.pathSeparator}${key.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_')}.json');

  @override
  Future<String?> read(String key) async {
    final file = _file(key);
    return await file.exists() ? file.readAsString() : null;
  }

  @override
  Future<void> write(String key, String? text) async {
    final file = _file(key);
    if (text == null) {
      if (await file.exists()) await file.delete();
      return;
    }
    await folder.create(recursive: true);
    final fresh = File('${file.path}.new');
    await fresh.writeAsString(text, flush: true);
    await fresh.rename(file.path);
  }
}

/// On a phone the system's own preferences are already safe against that.
class _PhoneNotes implements DeviceNotes {
  @override
  Future<String?> read(String key) async => (await SharedPreferences.getInstance()).getString('note.$key');

  @override
  Future<void> write(String key, String? text) async {
    final prefs = await SharedPreferences.getInstance();
    text == null ? await prefs.remove('note.$key') : await prefs.setString('note.$key', text);
  }
}
