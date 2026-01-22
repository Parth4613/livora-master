import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';

/// Service to check and enforce rate limits
class RateLimitService {
  static final RateLimitService _instance = RateLimitService._internal();
  factory RateLimitService() => _instance;
  RateLimitService._internal();

  final FirebaseFunctions _functions = FirebaseFunctions.instance;
  final FirebaseAuth _auth = FirebaseAuth.instance;

  /// Check if user can perform an action (increments counter)
  Future<RateLimitResult> checkRateLimit(String action) async {
    try {
      final userId = _auth.currentUser?.uid;
      if (userId == null) {
        throw Exception('User not authenticated');
      }

      final result = await _functions.httpsCallable('checkRateLimit').call({
        'action': action,
      });

      return RateLimitResult.fromMap(result.data as Map<String, dynamic>);
    } catch (e) {
      print('Rate limit check failed: $e');
      // Fail open - allow action if check fails
      return RateLimitResult(
        allowed: true,
        remaining: -1,
        resetAt: DateTime.now(),
        limit: -1,
      );
    }
  }

  /// Get current rate limit status without incrementing
  Future<RateLimitStatus> getRateLimitStatus(String action) async {
    try {
      final userId = _auth.currentUser?.uid;
      if (userId == null) {
        throw Exception('User not authenticated');
      }

      final result = await _functions.httpsCallable('getRateLimitStatus').call({
        'action': action,
      });

      return RateLimitStatus.fromMap(result.data as Map<String, dynamic>);
    } catch (e) {
      print('Get rate limit status failed: $e');
      return RateLimitStatus(
        count: 0,
        remaining: -1,
        resetAt: DateTime.now(),
        limit: -1,
      );
    }
  }

  /// Format remaining time message
  String formatResetTime(DateTime resetAt) {
    final now = DateTime.now();
    final diff = resetAt.difference(now);

    if (diff.inDays > 0) {
      return '${diff.inDays} day${diff.inDays > 1 ? 's' : ''}';
    } else if (diff.inHours > 0) {
      return '${diff.inHours} hour${diff.inHours > 1 ? 's' : ''}';
    } else if (diff.inMinutes > 0) {
      return '${diff.inMinutes} minute${diff.inMinutes > 1 ? 's' : ''}';
    } else {
      return 'less than a minute';
    }
  }

  /// Get user-friendly error message for rate limit
  String getRateLimitMessage(String action, DateTime resetAt) {
    final timeRemaining = formatResetTime(resetAt);

    switch (action) {
      case 'listings':
        return 'You\'ve reached your daily limit of 5 listings. Try again in $timeRemaining.';
      case 'subscriptions':
        return 'You\'ve reached your monthly limit of 3 subscriptions. Try again in $timeRemaining.';
      case 'messages':
        return 'You\'ve sent too many messages in a short time. Please wait $timeRemaining.';
      default:
        return 'Rate limit exceeded. Try again in $timeRemaining.';
    }
  }
}

/// Rate limit check result
class RateLimitResult {
  final bool allowed;
  final int remaining;
  final DateTime resetAt;
  final int limit;

  RateLimitResult({
    required this.allowed,
    required this.remaining,
    required this.resetAt,
    required this.limit,
  });

  factory RateLimitResult.fromMap(Map<String, dynamic> map) {
    return RateLimitResult(
      allowed: map['allowed'] as bool,
      remaining: map['remaining'] as int,
      resetAt: DateTime.parse(map['resetAt'] as String),
      limit: map['limit'] as int,
    );
  }
}

/// Rate limit status (without incrementing)
class RateLimitStatus {
  final int count;
  final int remaining;
  final DateTime resetAt;
  final int limit;

  RateLimitStatus({
    required this.count,
    required this.remaining,
    required this.resetAt,
    required this.limit,
  });

  factory RateLimitStatus.fromMap(Map<String, dynamic> map) {
    return RateLimitStatus(
      count: map['count'] as int,
      remaining: map['remaining'] as int,
      resetAt: DateTime.parse(map['resetAt'] as String),
      limit: map['limit'] as int,
    );
  }

  double get percentageUsed => limit > 0 ? (count / limit * 100) : 0;
}
