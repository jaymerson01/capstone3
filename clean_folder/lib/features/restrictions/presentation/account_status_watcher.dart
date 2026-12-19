import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:community_safety_app/features/auth/data/models/user_model.dart';
import 'package:community_safety_app/features/auth/domain/entities/user_entity.dart';
import 'package:community_safety_app/features/auth/presentation/bloc/auth_bloc.dart';
import 'package:community_safety_app/features/auth/presentation/bloc/auth_event.dart';
import 'package:community_safety_app/features/auth/presentation/bloc/auth_state.dart';

/// Keeps the signed-in resident's restriction status in sync with Firestore
/// in real time so restricting or reactivating an account takes effect
/// immediately without requiring a sign-out.
class AccountStatusWatcher extends StatefulWidget {
  const AccountStatusWatcher({
    super.key,
    required this.user,
    required this.child,
    this.userStream,
  });

  final UserEntity user;
  final Widget child;

  /// Optional override stream for widget tests.
  final Stream<UserEntity>? userStream;

  @override
  State<AccountStatusWatcher> createState() => _AccountStatusWatcherState();
}

class _AccountStatusWatcherState extends State<AccountStatusWatcher> {
  StreamSubscription<UserEntity>? _subscription;

  @override
  void initState() {
    super.initState();
    try {
      final stream = widget.userStream ??
          FirebaseFirestore.instance
              .collection('users')
              .doc(widget.user.id)
              .snapshots()
              .where((doc) => doc.exists)
              .map((doc) => UserModel.fromFirestore(doc));
      _subscription = stream.listen(
        _onUserUpdated,
        onError: (Object e) => debugPrint('[AccountStatusWatcher] $e'),
      );
    } catch (e) {
      // Safe when Firebase is not initialized (e.g. isolated widget tests).
      debugPrint('[AccountStatusWatcher] stream unavailable: $e');
    }
  }

  void _onUserUpdated(UserEntity updated) {
    if (!mounted) return;
    final bloc = context.read<AuthBloc>();
    final state = bloc.state;
    if (state is! Authenticated || state.user.id != widget.user.id) return;

    final current = state.user;
    final changed = current.isActive != updated.isActive ||
        current.restrictionCategory != updated.restrictionCategory ||
        current.restrictionReason != updated.restrictionReason ||
        current.restrictedAt != updated.restrictedAt ||
        current.restrictedBy != updated.restrictedBy ||
        current.restrictedUntil != updated.restrictedUntil;

    if (changed) {
      bloc.add(AuthUserChanged(updated));
    }
  }

  @override
  void dispose() {
    _subscription?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
