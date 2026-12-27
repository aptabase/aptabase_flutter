import "package:aptabase_flutter/sys_info.dart";

/// Builds the body of a request to the error endpoint.
///
/// The server rejects the whole report when a field is longer than its limit,
/// so every field is truncated here.
Map<String, dynamic> buildErrorReport({
  required Object error,
  required StackTrace? stackTrace,
  required bool fatal,
  required DateTime timestamp,
  required String sessionId,
  required String sdkVersion,
  required bool isDebug,
  required SystemInfo? sysInfo,
}) {
  final description = _describe(error);
  final type = _typeName(error, description);
  // Most exceptions already include their type, like "FormatException: ..."
  final message =
      description.startsWith(type) ? description : "$type: $description";
  final stack = stackTrace?.toString() ?? "";

  return {
    "errorType": _truncate(type, 100),
    "errorMessage": _truncate("${fatal ? "Fatal " : ""}$message", 5000),
    if (stack.isNotEmpty) "stackTrace": _truncate(stack, 10000),
    "timestamp": timestamp.toIso8601String(),
    "sessionId": sessionId,
    "platform": "Flutter",
    if (sysInfo != null) ...{
      "osName": _truncate(sysInfo.osName, 30),
      "osVersion": _truncate(sysInfo.osVersion, 100),
      "appVersion": _truncate(sysInfo.appVersion, 50),
    },
    "sdkVersion": sdkVersion,
    "severity": fatal ? "fatal" : "error",
    "kind": fatal ? "crash" : "handled",
    "isDebug": isDebug,
  };
}

/// The public name of the type, as `Exception("...")` is an `_Exception`.
String _typeName(Object error, String description) {
  // Errors aren't always exceptions, Dart can throw any object
  if (error is String) return "Error";

  final name = error.runtimeType.toString().replaceFirst(RegExp("^_+"), "");
  if (name.isNotEmpty && !name.startsWith("minified:")) return name;

  // Release builds for the web replace the names with others that may change on
  // every build, so use the one in the description when there is one
  return RegExp(r"^\w*(Exception|Error)\b").stringMatch(description) ??
      (error is Exception ? "Exception" : "Error");
}

String _describe(Object error) {
  try {
    return error.toString();
  } catch (_) {
    return "[unserializable error]";
  }
}

String _truncate(String value, int maxLength) {
  if (value.length <= maxLength) return value;

  // Don't cut a surrogate pair in half, the server can't parse unpaired ones
  final lastChar = value.codeUnitAt(maxLength - 1);
  final isHighSurrogate = lastChar >= 0xD800 && lastChar <= 0xDBFF;
  return value.substring(0, isHighSurrogate ? maxLength - 1 : maxLength);
}
