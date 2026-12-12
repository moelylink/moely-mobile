import 'dart:convert';
import 'dart:io';

/// A failed write must not prevent later operations from running.
class SerialQueue {
  Future<void> _tail = Future.value();

  Future<T> run<T>(Future<T> Function() job) {
    final result = _tail.then((_) => job());
    _tail = result.then<void>((_) {}, onError: (Object _) {});
    return result;
  }
}

/// Call inside the queue that owns the file. Never expose a partial JSON document.
Future<void> replaceJson(File file, Object value) async {
  await file.parent.create(recursive: true);
  final tmp = File('${file.path}.tmp');
  await tmp.writeAsString(jsonEncode(value), flush: true);
  await tmp.rename(file.path);
}
