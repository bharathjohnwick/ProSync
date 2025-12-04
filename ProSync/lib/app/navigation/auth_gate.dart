import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:prosync/features/onboarding/screens/login_screen.dart';
import 'package:prosync/app/navigation/main_scaffold.dart';
import 'package:prosync/firebase_options.dart'; // --- NEW: Import the options file ---

// --- Converted to a StatefulWidget ---
class AuthGate extends StatefulWidget {
  const AuthGate({super.key});

  @override
  State<AuthGate> createState() => _AuthGateState();
}

class _AuthGateState extends State<AuthGate> {
  // --- A Future to track Firebase initialization ---
  late final Future<FirebaseApp> _initialization;

  @override
  void initState() {
    super.initState();
    // --- UPDATED: Pass the configuration options to Firebase ---
    _initialization = Firebase.initializeApp(
      options: DefaultFirebaseOptions.currentPlatform,
    );
  }

  // --- A dedicated splash screen widget ---
  Widget _buildSplashScreen(BuildContext context) {
    return Scaffold(
      body: Container(
        width: double.infinity,
        height: double.infinity,
        decoration: BoxDecoration(
          gradient: LinearGradient(
            colors: [
              Theme.of(context).colorScheme.primary,
              Theme.of(context).scaffoldBackgroundColor,
            ],
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
          ),
        ),
        child: Center(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                Icons.sync_lock,
                size: 80,
                color: Colors.white.withOpacity(0.9),
              ),
              const SizedBox(height: 24),
              Text(
                'ProSync',
                style: Theme.of(context).textTheme.displaySmall?.copyWith(
                      color: Colors.white,
                      fontWeight: FontWeight.bold,
                    ),
              ),
              const SizedBox(height: 48),
              const CircularProgressIndicator(
                valueColor: AlwaysStoppedAnimation<Color>(Colors.white),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    // --- Use a FutureBuilder to handle initialization ---
    return FutureBuilder(
      future: _initialization,
      builder: (context, snapshot) {
        // If there's an error during initialization, show it
        if (snapshot.hasError) {
          return Scaffold(
            body: Center(
              child: Padding(
                padding: const EdgeInsets.all(16.0),
                child: Text(
                  'Error initializing Firebase: ${snapshot.error}. Please check your configuration and the debug console.',
                  textAlign: TextAlign.center,
                ),
              ),
            ),
          );
        }

        // Once initialization is complete, check the auth state
        if (snapshot.connectionState == ConnectionState.done) {
          return StreamBuilder<User?>(
            stream: FirebaseAuth.instance.authStateChanges(),
            builder: (context, authSnapshot) {
              if (authSnapshot.hasData) {
                // User is logged in
                return const MainScaffold();
              } else {
                // User is not logged in
                return const LoginScreen();
              }
            },
          );
        }

        // While initializing, show the splash screen
        return _buildSplashScreen(context);
      },
    );
  }
}
