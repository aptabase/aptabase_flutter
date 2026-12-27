import "dart:convert";
import "dart:io";

import "package:aptabase_flutter/aptabase_flutter.dart";
import "package:aptabase_flutter/error_dispatcher.dart";
import "package:aptabase_flutter/error_report.dart";
import "package:flutter_test/flutter_test.dart";
import "package:package_info_plus/package_info_plus.dart";
import "package:shared_preferences/shared_preferences.dart";

class _BrokenError implements Exception {
  @override
  String toString() => throw StateError("no message");
}

class _MinifiedType implements Type {
  @override
  String toString() => "minified:bq";
}

class _MinifiedError extends Error {
  _MinifiedError(this.message);

  final String message;

  @override
  Type get runtimeType => _MinifiedType();

  @override
  String toString() => message;
}

Map<String, dynamic> _report(Object error, {bool fatal = false}) =>
    buildErrorReport(
      error: error,
      stackTrace: StackTrace.fromString("stack" * 5000),
      fatal: fatal,
      timestamp: DateTime.utc(2026),
      sessionId: "1",
      sdkVersion: "aptabase_flutter@test",
      isDebug: true,
      sysInfo: null,
    );

void main() {
  group("buildErrorReport", () {
    test("names the type once", () {
      expect(
          _report(const FormatException("x"))["errorType"], "FormatException");
      expect(
        _report(const FormatException("x"))["errorMessage"],
        "FormatException: x",
      );
      expect(_report(Exception("x"))["errorType"], "Exception");
      expect(_report(Exception("x"))["errorMessage"], "Exception: x");
      expect(
          _report(StateError("x"))["errorMessage"], "StateError: Bad state: x");
      expect(_report("x")["errorMessage"], "Error: x");
    });

    test("doesn't report the minified types of web release builds", () {
      final report = _report(_MinifiedError("FormatException: x"));
      expect(report["errorType"], "FormatException");
      expect(report["errorMessage"], "FormatException: x");
      expect(_report(_MinifiedError("Bad state: x"))["errorType"], "Error");
    });

    test("marks fatal errors", () {
      final report = _report(Exception("x"), fatal: true);
      expect(report["errorMessage"], "Fatal Exception: x");
      expect(report["severity"], "fatal");
      expect(report["kind"], "crash");
    });

    test("survives errors that can't be converted to a string", () {
      expect(
        _report(_BrokenError())["errorMessage"],
        "BrokenError: [unserializable error]",
      );
    });

    test("truncates without splitting surrogate pairs", () {
      final report = _report("😀" * 6000);
      final message = report["errorMessage"] as String;
      expect(message.length, lessThanOrEqualTo(5000));
      expect(message, endsWith("😀"));
      expect(report["stackTrace"], hasLength(10000));
    });
  });

  group("ErrorDispatcher", () {
    late List<int> statuses;
    late List<Object?> sent;
    late ErrorDispatcher dispatcher;

    setUp(() {
      statuses = [];
      sent = [];
      dispatcher = ErrorDispatcher(
        (report) async {
          sent.add(report["id"]);
          final status = statuses.isEmpty ? 202 : statuses.removeAt(0);
          if (status == 0) throw const SocketException("offline");
          return status;
        },
        (_) {},
      );
    });

    for (final status in [0, 408, 429, 500, 503]) {
      test("retries in order after $status", () async {
        statuses = [status];
        await dispatcher.add({"id": 1});
        expect(sent, [1]);

        await dispatcher.add({"id": 2});
        await dispatcher.flush();
        expect(sent, [1, 1, 2]);
      });
    }

    for (final status in [400, 401, 403]) {
      test("drops the report after $status", () async {
        statuses = [status];
        await dispatcher.add({"id": 1});
        await dispatcher.flush();
        expect(sent, [1]);
      });
    }

    test("sends each report once when flushed concurrently", () async {
      await Future.wait([
        for (var i = 0; i < 5; i++) dispatcher.add({"id": i}),
        dispatcher.flush(),
      ]);
      expect(sent, [0, 1, 2, 3, 4]);
    });

    test("keeps the first reports when the queue is full", () async {
      statuses = List.filled(30, 0, growable: true);
      for (var i = 0; i < 30; i++) {
        await dispatcher.add({"id": i});
      }

      statuses = [];
      sent = [];
      await dispatcher.flush();
      expect(sent, List.generate(ErrorDispatcher.maxQueueSize, (i) => i));
    });
  });

  test("trackError reports to a server and shares the session with events",
      () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    HttpOverrides.global = null; // the test binding mocks HTTP requests
    SharedPreferences.setMockInitialValues({});
    PackageInfo.setMockInitialValues(
      appName: "app",
      packageName: "app",
      version: "1.2.3",
      buildNumber: "4",
      buildSignature: "",
    );

    // Doesn't throw before the SDK is initialized
    await Aptabase.instance.trackError(Exception("too early"));

    final requests = <String, List<dynamic>>{};
    var errorStatus = 503;
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen((request) async {
      expect(request.headers.value("App-Key"), "A-SH-1234567890");
      final body = json.decode(await utf8.decodeStream(request));
      requests.putIfAbsent(request.uri.path, () => []).add(body);
      request.response.statusCode =
          request.uri.path.endsWith("/error") ? errorStatus : 200;
      await request.response.close();
    });

    await Aptabase.init(
      "A-SH-1234567890",
      InitOptions(
        host: "http://localhost:${server.port}",
        tickDuration: const Duration(milliseconds: 200),
      ),
    );
    await Aptabase.instance.trackEvent("started");

    late StackTrace stack;
    try {
      int.parse("nope");
    } catch (error, stackTrace) {
      stack = stackTrace;
      await Aptabase.instance.trackError(error, stackTrace: stackTrace);
    }

    errorStatus = 202;
    await Future<void>.delayed(const Duration(milliseconds: 700));

    final errors = requests["/api/v0/error"]!;
    expect(errors.length, greaterThanOrEqualTo(2)); // 503, then retried
    final report = errors.last as Map<String, dynamic>;
    expect(report, errors.first);
    expect(report["errorType"], "FormatException");
    expect(report["stackTrace"], stack.toString());
    expect(report["platform"], "Flutter");
    expect(report["appVersion"], "1.2.3");
    expect(report["osName"], isNotEmpty);
    expect(report["severity"], "error");
    expect(report["kind"], "handled");
    expect(report["isDebug"], true);

    final event = (requests["/api/v0/events"]!.first as List).first as Map;
    expect(report["sessionId"], event["sessionId"]);
  });
}
