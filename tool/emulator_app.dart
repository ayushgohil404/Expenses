// Local browser harness. Never use a production project or production endpoints.
import 'package:expenses/main.dart' show ExpenseTrackerApp;
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/widgets.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (Uri.base.host != '127.0.0.1') throw StateError('Local test only');
  await Firebase.initializeApp(
    options: const FirebaseOptions(
      apiKey: 'demo-key',
      appId: '1:123:web:demo',
      messagingSenderId: '123',
      projectId: 'demo-monetra',
      authDomain: 'demo-monetra.firebaseapp.com',
    ),
  );
  await FirebaseAuth.instance.useAuthEmulator('127.0.0.1', 9399);
  FirebaseFirestore.instance.useFirestoreEmulator('127.0.0.1', 8380);
  runApp(const ExpenseTrackerApp());
}
