import "dart:async";

/// Sends a report and returns its HTTP status code. Throws when offline.
typedef ErrorSender = Future<int> Function(Map<String, dynamic> report);

/// Delivers error reports, one per request as the error endpoint requires.
///
/// Reports are kept in memory and retried on the next [flush] when they fail
/// with a network error, 408, 429 or 5xx. Any other status drops the report,
/// including 403, which means the monthly error quota is exhausted.
class ErrorDispatcher {
  ErrorDispatcher(this._send, this._log);

  /// New reports are dropped when full, to keep the ones closest to the cause.
  static const maxQueueSize = 25;

  final ErrorSender _send;
  final void Function(String message) _log;

  final _queue = <Map<String, dynamic>>[];
  Future<void>? _flushing;

  Future<void> add(Map<String, dynamic> report) {
    if (_queue.length >= maxQueueSize) {
      _log("Error report queue is full. Dropping report.");
      return Future.value();
    }

    _queue.add(report);
    return flush();
  }

  /// Reports added while a flush is running are sent by that same flush.
  Future<void> flush() =>
      _flushing ??= _drain().whenComplete(() => _flushing = null);

  Future<void> _drain() async {
    while (_queue.isNotEmpty) {
      if (!await _isSettled(_queue.first)) return;
      _queue.removeAt(0);
    }
  }

  Future<bool> _isSettled(Map<String, dynamic> report) async {
    try {
      final status = await _send(report);
      if (status < 300) return true;

      final retry = status == 408 || status == 429 || status >= 500;
      _log(
        "Error report failed with status code $status. "
        "${retry ? "Will retry later" : "Will not retry"}.",
      );
      return !retry;
    } catch (e) {
      _log("Error report failed: $e. Will retry later.");
      return false;
    }
  }
}
