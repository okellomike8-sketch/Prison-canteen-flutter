import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';

import 'firebase_options.dart';
import 'screens/admin_dashboard.dart';
import 'screens/auth_screen.dart';
import 'screens/canteen_manager_dashboard.dart';
import 'screens/visitor_dashboard.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp(
    options: DefaultFirebaseOptions.currentPlatform,
  );
  runApp(const UgandaPrisonsApp());
}

class UgandaPrisonsApp extends StatelessWidget {
  const UgandaPrisonsApp({super.key});

  static const Color _maroonPrimary = Color(0xFF7A001E);
  static const Color _maroonDark = Color(0xFF500013);
  static const Color _goldAccent = Color(0xFFD4AF37);

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Uganda Prisons Service Canteen Portal',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        primaryColor: _maroonPrimary,
        colorScheme: ColorScheme.fromSeed(
          seedColor: _maroonPrimary,
          primary: _maroonPrimary,
          onPrimary: Colors.white,
          secondary: _goldAccent,
          onSecondary: _maroonDark,
          surface: Colors.white,
          error: const Color(0xFFB00020),
        ),
        scaffoldBackgroundColor: const Color(0xFFFBF8F8),
        appBarTheme: const AppBarTheme(
          backgroundColor: _maroonPrimary,
          foregroundColor: Colors.white,
          elevation: 4,
          centerTitle: true,
        ),
        elevatedButtonTheme: ElevatedButtonThemeData(
          style: ElevatedButton.styleFrom(
            backgroundColor: _maroonPrimary,
            foregroundColor: Colors.white,
            padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 20),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(8),
            ),
            elevation: 2,
          ),
        ),
        inputDecorationTheme: InputDecorationTheme(
          filled: true,
          fillColor: Colors.white,
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
          focusedBorder: OutlineInputBorder(
            borderSide: const BorderSide(color: _maroonPrimary, width: 2),
            borderRadius: BorderRadius.circular(8),
          ),
          labelStyle: const TextStyle(color: _maroonPrimary),
        ),
      ),
      home: const AuthGate(),
    );
  }
}

class AuthGate extends StatelessWidget {
  const AuthGate({super.key});

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<User?>(
      stream: FirebaseAuth.instance.authStateChanges(),
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Scaffold(
            body: Center(
              child: CircularProgressIndicator(color: Color(0xFF7A001E)),
            ),
          );
        }
        if (snapshot.hasData && snapshot.data != null) {
          return RoleRouter(uid: snapshot.data!.uid);
        }
        return const AuthScreen();
      },
    );
  }
}

class RoleRouter extends StatelessWidget {
  final String uid;

  const RoleRouter({super.key, required this.uid});

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<DocumentSnapshot>(
      future: FirebaseFirestore.instance.collection('users').doc(uid).get(),
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Scaffold(
            body: Center(
              child: CircularProgressIndicator(color: Color(0xFF7A001E)),
            ),
          );
        }

        if (snapshot.hasError || !snapshot.hasData || !snapshot.data!.exists) {
          return const AuthScreen();
        }

        final rawData = snapshot.data!.data();
        final Map<String, dynamic> data =
            rawData is Map ? Map<String, dynamic>.from(rawData) : {};
        final role =
            (data['role'] ?? 'visitor').toString().toLowerCase().trim();

        if (role == 'admin') {
          return const AdminDashboard();
        }
        if (role == 'canteen_manager' || role == 'canteen manager') {
          return const CanteenManagerDashboard();
        }
        return VisitorDashboard(userData: data, uid: uid);
      },
    );
  }
}