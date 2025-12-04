import 'dart:async';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

// Model for user data from Firestore
class UserModel {
  final String uid;
  final String name;
  final String email;
  final int xp;
  final int streak;
  final DateTime lastCompletedDay;
  final int completedTasks;

  UserModel({
    required this.uid,
    required this.name,
    required this.email,
    required this.xp,
    required this.streak,
    required this.lastCompletedDay,
    required this.completedTasks,
  });

  factory UserModel.fromFirestore(DocumentSnapshot doc) {
    Map<String, dynamic> data = doc.data() as Map<String, dynamic>;
    return UserModel(
      uid: data['uid'] ?? '',
      name: data['name'] ?? 'No Name',
      email: data['email'] ?? '',
      xp: data['xp'] ?? 0,
      streak: data['streak'] ?? 0,
      lastCompletedDay: (data['lastCompletedDay'] as Timestamp? ??
              Timestamp.fromDate(DateTime(1970)))
          .toDate(),
      completedTasks: data['completedTasks'] ?? 0,
    );
  }
}

class AuthProvider with ChangeNotifier {
  final FirebaseAuth _auth = FirebaseAuth.instance;
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  User? _user;
  UserModel? _userModel;
  StreamSubscription<DocumentSnapshot>? _userSubscription;

  bool _isLoading = false;
  String? _errorMessage;

  User? get user => _user;
  UserModel? get userModel => _userModel;
  bool get isLoading => _isLoading;
  String? get errorMessage => _errorMessage;

  // Helper function to calculate the total XP needed to reach a certain level
  int _xpForLevel(int level) {
    if (level <= 1) return 0;
    // This formula creates an increasing XP gap between levels.
    // Level 2: 100 XP, Level 3: 300 XP, Level 4: 600 XP, etc.
    return (50 * (level - 1) * level);
  }

  // Getters for profile stats
  int get level {
    if (_userModel == null || _userModel!.xp == 0) return 1;
    int currentLevel = 1;
    while (true) {
      if (_userModel!.xp < _xpForLevel(currentLevel + 1)) {
        return currentLevel;
      }
      currentLevel++;
    }
  }

  int get xp => _userModel?.xp ?? 0;
  int get streak => _userModel?.streak ?? 0;
  int get completedTasks => _userModel?.completedTasks ?? 0;

  // Calculate XP boundaries for the current level's progress bar
  int get xpForNextLevel => _xpForLevel(level + 1);
  int get xpForCurrentLevel => _xpForLevel(level);

  AuthProvider() {
    _auth.authStateChanges().listen(_onAuthStateChanged);
  }

  void _onAuthStateChanged(User? user) {
    if (user == null) {
      _user = null;
      _userModel = null;
      _userSubscription?.cancel();
    } else {
      _user = user;
      _userSubscription?.cancel();
      _userSubscription = _firestore
          .collection('users')
          .doc(user.uid)
          .snapshots()
          .listen((snapshot) {
        if (snapshot.exists) {
          _userModel = UserModel.fromFirestore(snapshot);
        } else {
          _userModel = null;
        }
        notifyListeners();
      });
    }
    notifyListeners();
  }

  Future<bool> signIn(String email, String password) async {
    _isLoading = true;
    _errorMessage = null;
    notifyListeners();
    try {
      await _auth.signInWithEmailAndPassword(email: email, password: password);
      _isLoading = false;
      notifyListeners();
      return true;
    } on FirebaseAuthException catch (e) {
      _errorMessage = e.message;
      _isLoading = false;
      notifyListeners();
      return false;
    }
  }

  Future<bool> signUp(String email, String password, String name) async {
    _isLoading = true;
    _errorMessage = null;
    notifyListeners();
    try {
      UserCredential userCredential = await _auth
          .createUserWithEmailAndPassword(email: email, password: password);

      if (userCredential.user != null) {
        await userCredential.user!.updateDisplayName(name);

        await _firestore.collection('users').doc(userCredential.user!.uid).set({
          'uid': userCredential.user!.uid,
          'name': name,
          'email': email,
          'xp': 0,
          'streak': 0,
          'lastCompletedDay': Timestamp.fromDate(DateTime(1970)),
          'completedTasks': 0,
        });

        await userCredential.user!.reload();
        _user = _auth.currentUser;
      }

      _isLoading = false;
      notifyListeners();
      return true;
    } on FirebaseAuthException catch (e) {
      _errorMessage = e.message;
      _isLoading = false;
      notifyListeners();
      return false;
    }
  }

  Future<void> addXp(int amount) async {
    if (_user == null || _userModel == null) return;

    final today = DateTime.now();
    final lastCompletion = _userModel!.lastCompletedDay;
    final isSameDay = DateUtils.isSameDay(lastCompletion, today);

    // If a task was already completed today, just add XP
    if (isSameDay) {
      await _firestore
          .collection('users')
          .doc(_user!.uid)
          .update({'xp': FieldValue.increment(amount)});
      return;
    }

    final yesterday = today.subtract(const Duration(days: 1));
    final isConsecutive = DateUtils.isSameDay(lastCompletion, yesterday);
    int newStreak = isConsecutive ? _userModel!.streak + 1 : 1;

    await _firestore.collection('users').doc(_user!.uid).update({
      'xp': FieldValue.increment(amount),
      'streak': newStreak,
      'lastCompletedDay': Timestamp.now(),
    });
  }

  Future<void> signOut() async {
    await _userSubscription?.cancel();
    _userModel = null;
    await _auth.signOut();
  }

  @override
  void dispose() {
    _userSubscription?.cancel();
    super.dispose();
  }
}
