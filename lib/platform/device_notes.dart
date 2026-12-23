import 'device_notes_stub.dart' if (dart.library.io) 'device_notes_io.dart' as impl;

/// Small notes kept on this device only, never sent anywhere: the bill half
/// made when the app closed, and the bills on hold.
abstract class DeviceNotes {
  factory DeviceNotes() => impl.deviceNotes();

  Future<String?> read(String key);

  /// Null removes the note.
  Future<void> write(String key, String? text);
}

/// Notes that last only as long as the app is open (tests, and wherever
/// there is no place to keep them).
class MemoryNotes implements DeviceNotes {
  MemoryNotes([Map<String, String>? notes]) : notes = notes ?? {};
  final Map<String, String> notes;

  @override
  Future<String?> read(String key) async => notes[key];

  @override
  Future<void> write(String key, String? text) async {
    text == null ? notes.remove(key) : notes[key] = text;
  }
}
