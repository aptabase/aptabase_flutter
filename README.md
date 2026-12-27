![Aptabase](https://aptabase.com/og.png)

# aptabase_flutter

[![pub package](https://img.shields.io/pub/v/aptabase_flutter.svg)](https://pub.dev/packages/aptabase_flutter)
[![pub points](https://img.shields.io/pub/points/aptabase_flutter?color=2E8B57&label=pub%20points)](https://pub.dev/packages/aptabase_flutter/score)

Instrument your app with Aptabase, an Open Source, Privacy-First, and Simple Analytics for Mobile, Desktop, and Web Apps.

## Platform Support

| Android | iOS | MacOS | Web | Linux | Windows |
| :-----: | :-: | :---: | :-: | :---: | :-----: |
|   ✔️    | ✔️  |  ✔️   | ✔️  |  ✔️   |   ✔️    |

## Install

You can install the SDK by running the following command:

```shell
flutter pub add aptabase_flutter
```

## Android Requirements

If you're targeting Android, you'll need to add the following permissions to your `AndroidManifest.xml`:

```xml
<uses-permission android:name="android.permission.INTERNET" />
```

## Usage

First, you need to get your `App Key` from Aptabase, you can find it in the `Instructions` menu on the left side menu.

On your `main.dart`, import `package:aptabase_flutter/aptabase_flutter.dart` and initialized the SDK.

```diff
void main() async {
+ WidgetsFlutterBinding.ensureInitialized();
+ await Aptabase.init("<YOUR_APP_KEY>"); // 👈 this is where you enter your App Key

  runApp(const MyApp());
}
```

`Note:` You need to change your main function to be `async` and call `WidgetsFlutterBinding.ensureInitialized();` before initializing the SDK.

Afterward, you can start tracking events with `Aptabase.instance` anywhere in your Dart. Here's an example:

```dart
import 'package:aptabase_flutter/aptabase_flutter.dart';

class _CounterState extends State<Counter> {
  int _counter = 0;

  // Tracking how many times the user has clicked the button, alongside the current counter value
  void _incrementCounter() {
    Aptabase.instance.trackEvent("increment", { "counter": _counter });
    
    setState(() {
      _counter++;
    });
  }
}
```

A few important notes:

1. The SDK will automatically enhance the event with some useful information, like the OS, the app version, and other things.
2. You're in control of what gets sent to Aptabase. This SDK does not automatically track any events, you need to call `trackEvent` manually.
    - Because of this, it's generally recommended to at least track an event at startup
3. You do not need to await for the `trackEvent` function, it'll run in the background.
3. Only strings and numbers values are allowed on custom properties

## Error Reporting

> Error reporting is in beta. Reports appear on the `Errors` page of your Aptabase dashboard.

Use `trackError` to report errors you've caught and handled:

```dart
try {
  await doSomething();
} catch (error, stackTrace) {
  Aptabase.instance.trackError(error, stackTrace: stackTrace); // severity: error
}
```

For errors your app can't recover from, mark the report as fatal:

```dart
Aptabase.instance.trackError(error, stackTrace: stackTrace, fatal: true); // severity: fatal
```

To also report uncaught errors, call it from Flutter's error handlers after initializing the SDK:

```dart
// Errors caught by the framework, such as the ones thrown while building widgets
final onFlutterError = FlutterError.onError;
FlutterError.onError = (details) {
  onFlutterError?.call(details);
  Aptabase.instance.trackError(details.exception, stackTrace: details.stack);
};

// Any other error, including the ones in async code (not called on the web)
PlatformDispatcher.instance.onError = (error, stackTrace) {
  Aptabase.instance.trackError(error, stackTrace: stackTrace);
  return false; // let Flutter print the error
};
```

On the web, use [runZonedGuarded](https://api.flutter.dev/flutter/dart-async/runZonedGuarded.html) around the whole body of `main` instead of `PlatformDispatcher.instance.onError`.

A few important notes about error reporting:

1. Each report includes the error type, message, stack trace, severity (`error` or `fatal`), OS and app version.
2. Reports are sent right away. If the network or the server is unavailable, up to 25 are kept in memory and retried; they're lost if the app is closed.
3. Errors are only reported when you call `trackError`; uncaught errors and native crashes are not captured automatically.
4. Stack traces are not readable in release builds for the web, nor in apps built with `--obfuscate`, where error types aren't either.
5. Errors count against a separate monthly error quota. When the quota is exhausted, the server rejects new reports until it resets.

## Preparing for Submission to Apple App Store

When submitting your app to the Apple App Store, you'll need to fill out the `App Privacy` form. You can find all the answers on our [How to fill out the Apple App Privacy when using Aptabase](https://aptabase.com/docs/apple-app-privacy) guide.

For AI/LLM integration instructions, see [llms.txt](./llms.txt)
