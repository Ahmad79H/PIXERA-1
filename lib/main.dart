import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'app.dart';
import 'core/firebase/firebase_bootstrap.dart';

/// Entry point: initializes Firebase on the owner's existing project, then runs
/// the app. A failed bootstrap renders a readable error screen rather than a
/// white crash.
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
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

  runApp(ProviderScopeRoot(hasFirebase: bootstrapError == null, bootstrapError: bootstrapError));
}

/// Thin wrapper so `main.dart` holds no UI logic.
class ProviderScopeRoot extends StatelessWidget {
  const ProviderScopeRoot({super.key, required this.hasFirebase, this.bootstrapError});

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
