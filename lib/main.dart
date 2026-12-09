import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app.dart';
import 'core/firebase/firebase_bootstrap.dart';
import 'core/version/app_version.dart';

/// Entry point: initializes Firebase on the owner's existing project, then runs
/// the app.
///
/// A failed Firebase bootstrap renders a readable error screen. Any widget build
/// error is also rendered as readable text (see [_installErrorWidget]) instead of
/// the bare grey box release mode shows by default.
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  _installErrorWidget();
  await SystemChrome.setPreferredOrientations(const <DeviceOrientation>[
    DeviceOrientation.portraitUp,
    DeviceOrientation.portraitDown,
  ]);

  String? bootstrapError;
  try {
    await FirebaseBootstrap.initialize();
  } on FirebaseException catch (error) {
    bootstrapError = error.message ?? error.code;
  } catch (error) {
    bootstrapError = error.toString();
  }

  if (kDebugMode && bootstrapError != null) {
    debugPrint('Firebase bootstrap failed: $bootstrapError');
  }

  // The installed build number drives the update gate, so it is read from the
  // platform rather than hardcoded.
  final appVersion = await AppVersion.load();

  // ProviderScope MUST wrap the tree: PixoraApp and every screen below it read
  // Riverpod providers. Without this ancestor the first ref.watch throws and the
  // whole route collapses to an empty error box.
  runApp(
    ProviderScope(
      overrides: <Override>[
        appVersionProvider.overrideWithValue(appVersion),
      ],
      child: PixoraRoot(
        hasFirebase: bootstrapError == null,
        bootstrapError: bootstrapError,
      ),
    ),
  );
}

/// Replaces Flutter's default build-error placeholder with something that can
/// actually be reported by a user.
void _installErrorWidget() {
  ErrorWidget.builder = (FlutterErrorDetails details) {
    final message = details.exceptionAsString();
    return Material(
      color: const Color(0xFFF4F7FC),
      child: Directionality(
        textDirection: TextDirection.ltr,
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                const Icon(Icons.warning_amber_rounded, size: 40, color: Color(0xFFE5484D)),
                const SizedBox(height: 14),
                const Text(
                  'Something went wrong on this screen',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                    color: Color(0xFF172033),
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  message,
                  textAlign: TextAlign.center,
                  maxLines: 8,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 12, height: 1.5, color: Color(0xFF7C879B)),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  };
}

/// Chooses between the app and the bootstrap failure screen.
class PixoraRoot extends StatelessWidget {
  const PixoraRoot({super.key, required this.hasFirebase, this.bootstrapError});

  final bool hasFirebase;
  final String? bootstrapError;

  @override
  Widget build(BuildContext context) {
    if (!hasFirebase) {
      return MaterialApp(
        debugShowCheckedModeBanner: false,
        home: BootstrapErrorScreen(message: bootstrapError ?? 'Unknown Firebase error'),
      );
    }
    return const PixoraApp();
  }
}

/// Shown only when Firebase cannot initialize at all (config missing/corrupt).
class BootstrapErrorScreen extends StatelessWidget {
  const BootstrapErrorScreen({super.key, required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF4F7FC),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              const Icon(Icons.cloud_off_rounded, size: 44, color: Color(0xFFE5484D)),
              const SizedBox(height: 16),
              const Text(
                'Pixora could not start',
                style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: Color(0xFF172033)),
              ),
              const SizedBox(height: 10),
              Text(
                message,
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 13, color: Color(0xFF7C879B), height: 1.5),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
