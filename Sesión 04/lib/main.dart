import 'auth.dart';
import 'session_app.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'wallet.dart';
import 'wallet_firestore.dart';

const useEmulators = bool.fromEnvironment('WALLET_EMULATORS');
const useFirebase = bool.fromEnvironment('WALLET_FIREBASE');

const firebaseOptions = FirebaseOptions(
  apiKey: String.fromEnvironment('FIREBASE_API_KEY'),
  appId: "1:109517112904:web:2a589138a4eb4ac3487a7d",
  messagingSenderId: "109517112904",
  projectId: "desrrlloguia5",
  authDomain: "desrrlloguia5.firebaseapp.com",
  storageBucket: "desrrlloguia5.firebasestorage.app",
  measurementId: "G-2BKS7GCB14",
);

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (!useEmulators && !useFirebase) {
    runApp(SessionApp(auth: LocalAuth(), wallet: InMemoryWalletRepository.new));
    return;
  }
  await Firebase.initializeApp(
    options: useEmulators
        ? const FirebaseOptions(
            apiKey: 'fake-api-key',
            appId: '1:123456789:web:0000000000000000000000',
            messagingSenderId: '123456789',
            projectId: 'demo-wallet',
          )
        : firebaseOptions,
  );
  final auth = FirebaseAuth.instance;
  final db = FirebaseFirestore.instance;
  if (useEmulators) {
    await auth.useAuthEmulator('127.0.0.1', 9099);
    db.useFirestoreEmulator('127.0.0.1', 8080);
  }
  runApp(
    SessionApp(
      auth: FirebaseSessionRepository(auth),
      wallet: () => FirestoreWalletRepository(db, auth),
    ),
  );
}
