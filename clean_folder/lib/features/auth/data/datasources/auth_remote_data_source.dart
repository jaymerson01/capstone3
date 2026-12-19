import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:firebase_auth/firebase_auth.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:hive/hive.dart';
import '../models/user_model.dart';

abstract class AuthRemoteDataSource {
  Future<UserModel> signInWithEmailAndPassword(String email, String password);
  Future<UserModel> signInWithGoogle();
  Future<UserModel> signUpWithEmailAndPassword(
    String email,
    String password, {
    String? fullName,
    String role = 'resident',
  });
  Future<void> signOut();
  Future<UserModel?> getCurrentUser();
  Future<UserModel> updateUserProfile(UserModel user);
  Future<void> changePassword(String currentPassword, String newPassword);
  Future<void> deleteAccount();
}

class AuthRemoteDataSourceImpl implements AuthRemoteDataSource {
  final FirebaseAuth _firebaseAuth;
  final FirebaseFirestore _firestore;

  AuthRemoteDataSourceImpl({
    FirebaseAuth? firebaseAuth,
    FirebaseFirestore? firestore,
  })  : _firebaseAuth = firebaseAuth ?? FirebaseAuth.instance,
        _firestore = firestore ?? FirebaseFirestore.instance;

  @override
  Future<UserModel> signInWithEmailAndPassword(
    String email,
    String password,
  ) async {
    final credential = await _firebaseAuth.signInWithEmailAndPassword(
      email: email.trim(),
      password: password,
    );

    final firebaseUser = credential.user;
    if (firebaseUser == null) {
      throw FirebaseAuthException(
        code: 'user-not-found',
        message: 'No authenticated user record returned.',
      );
    }

    final docRef = _firestore.collection('users').doc(firebaseUser.uid);
    final docSnapshot = await docRef.get();

    if (!docSnapshot.exists) {
      // Auto-initialize profile document if first time
      // Role defaults to 'resident'. Admin role is assigned via Firestore only.
      final newModel = UserModel(
        id: firebaseUser.uid,
        email: firebaseUser.email ?? email.trim(),
        displayName: firebaseUser.displayName ?? 'Resident Citizen',
        role: 'resident',
        isVerified: false,
        isActive: true,
        createdAt: DateTime.now(),
      );

      await docRef.set(newModel.toMap());
      return newModel;
    }

    // isVerified means an admin checked the resident's residency; confirming
    // an email address doesn't change it.
    final model = UserModel.fromFirestore(docSnapshot);
    await _ensureAccountActive(model);
    return model;
  }

  /// Signs inactive non-resident accounts (admins/responders) out and throws.
  /// Restricted residents stay signed in so the app can display their
  /// restriction reason and allow them to submit an appeal (Firestore rules
  /// still block writes via `isActiveUser()`).
  Future<void> _ensureAccountActive(UserModel user) async {
    if (user.isActive || user.isResident) return;
    await signOut();
    throw FirebaseAuthException(
      code: 'user-disabled',
      message:
          'This account has been suspended by the Barangay Moonwalk admin. Please contact the barangay help desk.',
    );
  }

  @override
  Future<UserModel> signUpWithEmailAndPassword(
    String email,
    String password, {
    String? fullName,
    String role = 'resident',
  }) async {
    final credential = await _firebaseAuth.createUserWithEmailAndPassword(
      email: email.trim(),
      password: password,
    );

    final firebaseUser = credential.user;
    if (firebaseUser == null) {
      throw FirebaseAuthException(
        code: 'user-not-found',
        message: 'Failed to create user account.',
      );
    }

    if (fullName != null && fullName.isNotEmpty) {
      await firebaseUser.updateDisplayName(fullName);
    }

    // Send verification email link
    try {
      await firebaseUser.sendEmailVerification();
    } catch (_) {}

    // Self-registration always creates a resident. Admin accounts are
    // promoted by an existing admin (Firestore rules block anything else).
    const enforcedRole = 'resident';

    final newUser = UserModel(
      id: firebaseUser.uid,
      email: firebaseUser.email ?? email.trim(),
      displayName: fullName ?? 'Resident Citizen',
      role: enforcedRole,
      isVerified: false,
      isActive: true,
      createdAt: DateTime.now(),
    );

    await _firestore.collection('users').doc(firebaseUser.uid).set(newUser.toMap());

    return newUser;
  }

  @override
  Future<UserModel> signInWithGoogle() async {
    GoogleSignInAccount? googleUser;
    final UserCredential userCredential;
    if (kIsWeb) {
      // On the web, Firebase's own Google popup signs in. The google_sign_in
      // plugin would need a separate web client ID.
      try {
        userCredential = await _firebaseAuth.signInWithPopup(GoogleAuthProvider());
      } on FirebaseAuthException catch (e) {
        if (e.code == 'popup-closed-by-user' || e.code == 'cancelled-popup-request') {
          throw FirebaseAuthException(
            code: 'sign-in-canceled',
            message: 'Google Sign-In was cancelled by the user.',
          );
        }
        rethrow;
      }
    } else {
      final GoogleSignIn googleSignIn = GoogleSignIn();
      googleUser = await googleSignIn.signIn();
      if (googleUser == null) {
        throw FirebaseAuthException(
          code: 'sign-in-canceled',
          message: 'Google Sign-In was cancelled by the user.',
        );
      }

      final GoogleSignInAuthentication googleAuth = await googleUser.authentication;
      final AuthCredential credential = GoogleAuthProvider.credential(
        accessToken: googleAuth.accessToken,
        idToken: googleAuth.idToken,
      );

      userCredential = await _firebaseAuth.signInWithCredential(credential);
    }

    final User? firebaseUser = userCredential.user;
    if (firebaseUser == null) {
      throw FirebaseAuthException(
        code: 'user-not-found',
        message: 'No authenticated user record returned from Google.',
      );
    }

    final docRef = _firestore.collection('users').doc(firebaseUser.uid);
    final docSnapshot = await docRef.get();

    if (!docSnapshot.exists) {
      final newModel = UserModel(
        id: firebaseUser.uid,
        email: firebaseUser.email ?? '',
        displayName: firebaseUser.displayName ?? (googleUser?.displayName ?? 'Resident Citizen'),
        photoUrl: firebaseUser.photoURL ?? googleUser?.photoUrl,
        role: 'resident',
        // Residency is verified by an admin, not by signing in with Google.
        isVerified: false,
        isActive: true,
        createdAt: DateTime.now(),
      );
      await docRef.set(newModel.toMap());
      return newModel;
    } else {
      final existingUser = UserModel.fromFirestore(docSnapshot);
      await _ensureAccountActive(existingUser);
      return existingUser;
    }
  }

  @override
  Future<void> signOut() async {
    await _firebaseAuth.signOut();
    if (kIsWeb) return;
    try {
      await GoogleSignIn().signOut();
    } catch (_) {}
  }

  @override
  Future<UserModel?> getCurrentUser() async {
    User? firebaseUser = _firebaseAuth.currentUser;
    if (firebaseUser == null && kIsWeb) {
      // On Flutter Web, Firebase Auth restores the persisted IndexedDB session
      // asynchronously right after initializeApp(); wait briefly for the first
      // emission so cold reloads do not falsely treat a signed-in user as
      // signed out.
      try {
        firebaseUser = await _firebaseAuth
            .authStateChanges()
            .first
            .timeout(const Duration(seconds: 3));
      } catch (_) {}
    }
    if (firebaseUser == null) return null;

    UserModel? onlineUser;
    try {
      final docRef = _firestore.collection('users').doc(firebaseUser.uid);
      final docSnapshot =
          await docRef.get().timeout(const Duration(seconds: 4));

      if (!docSnapshot.exists) {
        // Role defaults to 'resident'. Admin role is assigned via Firestore only.
        final fallbackModel = UserModel(
          id: firebaseUser.uid,
          email: firebaseUser.email ?? '',
          displayName: firebaseUser.displayName ?? 'Resident Citizen',
          role: 'resident',
          isVerified: false,
          isActive: true,
          createdAt: DateTime.now(),
        );
        try {
          await docRef
              .set(fallbackModel.toMap())
              .timeout(const Duration(seconds: 2));
        } catch (_) {}
        return fallbackModel;
      }

      onlineUser = UserModel.fromFirestore(docSnapshot);
    } catch (_) {
      // Offline fallback: Use Hive cache or fallback to firebaseUser credentials
      String cachedRole = 'resident';
      try {
        if (Hive.isBoxOpen('auth')) {
          cachedRole = Hive.box('auth').get('userRole', defaultValue: 'resident')
                  as String? ??
              'resident';
        }
      } catch (_) {}

      return UserModel(
        id: firebaseUser.uid,
        email: firebaseUser.email ?? '',
        displayName: firebaseUser.displayName ?? 'Resident Citizen',
        role: cachedRole,
        isVerified: false,
        isActive: true,
        createdAt: DateTime.now(),
      );
    }

    // Suspended non-resident accounts end their session on next app start.
    // Restricted residents remain signed in to view the restriction reason
    // and submit an appeal on RestrictedAccountScreen.
    final current = onlineUser;
    if (!current.isActive && !current.isResident) {
      await signOut();
      return null;
    }
    return current;
  }

  @override
  Future<UserModel> updateUserProfile(UserModel user) async {
    final docRef = _firestore.collection('users').doc(user.id);
    // Role, suspension, verification and creation date are managed by admins
    // only; never send them from a profile edit.
    final updates = Map<String, dynamic>.from(user.toMap())
      ..remove('role')
      ..remove('isActive')
      ..remove('isVerified')
      ..remove('createdAt');
    await docRef.update(updates);

    if (user.displayName != null && user.displayName!.isNotEmpty) {
      await _firebaseAuth.currentUser?.updateDisplayName(user.displayName);
    }
    if (user.photoUrl != null && user.photoUrl!.isNotEmpty) {
      await _firebaseAuth.currentUser?.updatePhotoURL(user.photoUrl);
    }

    return user;
  }

  @override
  Future<void> changePassword(String currentPassword, String newPassword) async {
    final user = _firebaseAuth.currentUser;
    if (user == null || user.email == null) {
      throw FirebaseAuthException(
        code: 'no-current-user',
        message: 'No logged in user found to change password.',
      );
    }

    final cred = EmailAuthProvider.credential(
      email: user.email!,
      password: currentPassword,
    );
    await user.reauthenticateWithCredential(cred);
    await user.updatePassword(newPassword);
  }

  @override
  Future<void> deleteAccount() async {
    final user = _firebaseAuth.currentUser;
    if (user == null) return;

    // Right to erasure (RA 10173): remove the profile, then the login.
    await _firestore.collection('users').doc(user.uid).delete();
    await user.delete();
  }
}
