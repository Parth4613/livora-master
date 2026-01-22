import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'dart:async';

class MembershipService {
  static final MembershipService _instance = MembershipService._internal();
  factory MembershipService() => _instance;
  MembershipService._internal();

  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  final FirebaseAuth _auth = FirebaseAuth.instance;

  // Stream controller for membership status changes
  final StreamController<bool> _membershipStatusController =
      StreamController<bool>.broadcast();
  Stream<bool> get membershipStatusStream => _membershipStatusController.stream;

  // Cache for membership status
  bool? _cachedMembershipStatus;
  DateTime? _lastCheckTime;
  static const Duration _cacheDuration = Duration(minutes: 5);
  bool _isInitialized = false;
  Timer? _debounceTimer;
  bool _hasPermissionError = false;
  DateTime? _lastErrorTime;
  static const Duration _errorRetryDuration = Duration(minutes: 1);
  bool _isEnabled = true; // Master switch to disable service if needed

  /// Check if user has active premium membership
  Future<bool> hasActiveMembership() async {
    if (!_isEnabled) return false; // Return false if service is disabled

    final user = _auth.currentUser;
    if (user == null) return false;

    // Check cache first
    if (_cachedMembershipStatus != null && _lastCheckTime != null) {
      final timeSinceLastCheck = DateTime.now().difference(_lastCheckTime!);
      if (timeSinceLastCheck < _cacheDuration) {
        return _cachedMembershipStatus!;
      }
    }

    // Check if we recently had a permission error
    if (_hasPermissionError && _lastErrorTime != null) {
      final timeSinceError = DateTime.now().difference(_lastErrorTime!);
      if (timeSinceError < _errorRetryDuration) {
        print('Skipping Firestore access due to recent permission error');
        return _cachedMembershipStatus ?? false;
      } else {
        _hasPermissionError = false; // Reset error flag
      }
    }

    try {
      final userDoc = await _firestore.collection('users').doc(user.uid).get();
      if (!userDoc.exists) {
        // User document doesn't exist, create it with default values
        await _firestore.collection('users').doc(user.uid).set({
          'plans': [],
          'lastMembershipUpdate': Timestamp.now(),
          'email': user.email,
          'name': user.displayName ?? 'User',
        });
        return false;
      }

      final data = userDoc.data();
      if (data == null || !data.containsKey('plans')) {
        // Initialize plans array if it doesn't exist
        await _firestore.collection('users').doc(user.uid).update({
          'plans': [],
          'lastMembershipUpdate': Timestamp.now(),
        });
        return false;
      }

      // Phase 3.4: Check subscriptions subcollection for ANY premium plan
      final subscriptionsSnap =
          await _firestore
              .collection('users')
              .doc(user.uid)
              .collection('subscriptions')
              .where('status', isEqualTo: 'active')
              .where('expiresAt', isGreaterThan: Timestamp.now())
              .get();

      // List of all premium plans to check
      final premiumPlans = [
        'Precision Pro',
        'precision_pro',
        'Prime Seeker',
        'prime_seeker',
        'Express Hunt',
        'express_hunt',
      ];

      bool hasActivePlan = subscriptionsSnap.docs.any((doc) {
        final data = doc.data();
        return premiumPlans.contains(data['planName']) ||
            premiumPlans.contains(data['planId']);
      });

      // BACKWARD COMPATIBILITY: Check old plans array if no active sub found
      if (!hasActivePlan) {
        final plansRaw = data['plans'];
        if (plansRaw is List) {
          final now = DateTime.now();
          for (final plan in plansRaw) {
            if (plan is Map<String, dynamic> && plan['expiresAt'] != null) {
              // Check if it's any premium plan
              final planName = plan['name'];
              if (premiumPlans.contains(planName)) {
                final expiresAt = (plan['expiresAt'] as Timestamp).toDate();
                if (expiresAt.isAfter(now)) {
                  hasActivePlan = true;
                  break;
                }
              }
            }
          }
        }
      }

      // Update cache
      _cachedMembershipStatus = hasActivePlan;
      _lastCheckTime = DateTime.now();

      // Only notify listeners if this is not the initial load
      if (_isInitialized) {
        _membershipStatusController.add(hasActivePlan);
      } else {
        _isInitialized = true;
        // Emit initial value once
        _membershipStatusController.add(hasActivePlan);
      }

      return hasActivePlan;
    } catch (e) {
      print('Error checking membership status: $e');

      // Check if this is a permission error
      if (e.toString().contains('permission-denied')) {
        _hasPermissionError = true;
        _lastErrorTime = DateTime.now();
        print('Permission denied - will retry after $_errorRetryDuration');
      }

      // Return cached value if available, otherwise false
      return _cachedMembershipStatus ?? false;
    }
  }

  /// Refresh membership status and notify all listeners
  Future<void> refreshMembershipStatus() async {
    // Debounce rapid successive calls
    _debounceTimer?.cancel();
    _debounceTimer = Timer(const Duration(milliseconds: 500), () async {
      // Clear cache to force fresh check
      _cachedMembershipStatus = null;
      _lastCheckTime = null;

      // Check membership status
      final hasMembership = await hasActiveMembership();

      // Always notify listeners on manual refresh
      _membershipStatusController.add(hasMembership);
    });
  }

  /// Update user's premium plan after successful payment
  Future<void> updatePremiumPlan({
    required String planName,
    required int durationInDays,
    required String paymentId,
    required double amount,
  }) async {
    final user = _auth.currentUser;
    if (user == null) throw Exception('User not authenticated');

    try {
      final expiresAt = DateTime.now().add(Duration(days: durationInDays));

      final planData = {
        'name': planName,
        'expiresAt': Timestamp.fromDate(expiresAt),
        'purchasedAt': Timestamp.now(),
        'paymentId': paymentId,
        'amount': amount,
        'status': 'active',
      };

      // Update user document with new plan
      await _firestore.collection('users').doc(user.uid).update({
        'plans': FieldValue.arrayUnion([planData]),
        'lastMembershipUpdate': Timestamp.now(),
      });

      // Clear cache and refresh status
      await refreshMembershipStatus();

      print('Premium plan updated successfully: $planName');
    } catch (e) {
      print('Error updating premium plan: $e');
      throw Exception('Failed to update premium plan: $e');
    }
  }

  /// Get user's current premium plan details (returns highest tier active plan)
  Future<Map<String, dynamic>?> getCurrentPlan() async {
    final user = _auth.currentUser;
    if (user == null) return null;

    try {
      // Define plan hierarchy (higher index = higher tier)
      final planHierarchy = [
        'Express Hunt',
        'express_hunt',
        'Prime Seeker',
        'prime_seeker',
        'Precision Pro',
        'precision_pro',
      ];

      Map<String, dynamic>? highestPlan;
      int highestPlanIndex = -1;

      // First check subscriptions subcollection
      final subscriptionsSnap =
          await _firestore
              .collection('users')
              .doc(user.uid)
              .collection('subscriptions')
              .where('status', isEqualTo: 'active')
              .where('expiresAt', isGreaterThan: Timestamp.now())
              .get();

      for (final doc in subscriptionsSnap.docs) {
        final data = doc.data();
        final planName = data['planName'] ?? data['planId'] ?? '';
        final planIndex = planHierarchy.indexOf(planName);

        if (planIndex > highestPlanIndex) {
          final expiresAt = (data['expiresAt'] as Timestamp).toDate();
          highestPlanIndex = planIndex;
          // Normalize the planId to match the expected format
          final normalizedPlanId = _normalizePlanId(planName);
          highestPlan = {
            'name': _normalizePlanName(planName),
            'planId': normalizedPlanId, // Add planId field
            'expiresAt': expiresAt,
            'daysRemaining': expiresAt.difference(DateTime.now()).inDays,
            'purchasedAt': data['purchasedAt'],
            'status': data['status'],
          };
        }
      }

      // BACKWARD COMPATIBILITY: Check old plans array
      final userDoc = await _firestore.collection('users').doc(user.uid).get();
      if (userDoc.exists) {
        final data = userDoc.data();
        if (data != null && data.containsKey('plans')) {
          final plansRaw = data['plans'];
          if (plansRaw is List) {
            final now = DateTime.now();

            for (final plan in plansRaw) {
              if (plan is Map<String, dynamic> && plan['expiresAt'] != null) {
                try {
                  final expiresAt = (plan['expiresAt'] as Timestamp).toDate();
                  if (expiresAt.isAfter(now)) {
                    final planName = plan['name'] ?? '';
                    final planIndex = planHierarchy.indexOf(planName);

                    if (planIndex > highestPlanIndex) {
                      highestPlanIndex = planIndex;
                      final normalizedPlanId = _normalizePlanId(planName);
                      highestPlan = {
                        ...plan,
                        'planId':
                            normalizedPlanId, // Add planId field for backward compatibility
                        'expiresAt': expiresAt,
                        'daysRemaining': expiresAt.difference(now).inDays,
                      };
                    }
                  }
                } catch (e) {
                  print('Error parsing plan expiry date: $e');
                  continue;
                }
              }
            }
          }
        }
      }

      // Debug logging to help troubleshoot plan checking
      if (highestPlan != null) {
        print(
          'MembershipService.getCurrentPlan() returning: ${highestPlan['name']} (planId: ${highestPlan['planId']})',
        );
      } else {
        print(
          'MembershipService.getCurrentPlan() returning: null (no active plan found)',
        );
      }

      return highestPlan;
    } catch (e) {
      print('Error getting current plan: $e');
      return null;
    }
  }

  /// Helper to normalize plan names to display format
  String _normalizePlanName(String planId) {
    switch (planId.toLowerCase().replaceAll('_', '')) {
      case 'precisionpro':
        return 'Precision Pro';
      case 'primeseeker':
        return 'Prime Seeker';
      case 'expresshunt':
        return 'Express Hunt';
      default:
        return planId;
    }
  }

  /// Helper to normalize plan IDs to standard format
  String _normalizePlanId(String planName) {
    switch (planName.toLowerCase().replaceAll('_', '').replaceAll(' ', '')) {
      case 'precisionpro':
        return 'plan_precision_pro';
      case 'primeseeker':
        return 'plan_prime_seeker';
      case 'expresshunt':
        return 'plan_express_hunt';
      default:
        // If already in plan_ format, return as is
        if (planName.startsWith('plan_')) return planName;
        // Otherwise, convert to plan_ format
        return 'plan_${planName.toLowerCase().replaceAll(' ', '_')}';
    }
  }

  /// Cancel user's premium membership
  Future<void> cancelMembership() async {
    final user = _auth.currentUser;
    if (user == null) throw Exception('User not authenticated');

    try {
      // Get current plans
      final userDoc = await _firestore.collection('users').doc(user.uid).get();
      if (!userDoc.exists) return;

      final data = userDoc.data();
      if (data == null || !data.containsKey('plans')) return;

      final plansRaw = data['plans'];
      if (plansRaw is! List) return;

      // Filter out active plans
      final now = DateTime.now();
      final updatedPlans = <Map<String, dynamic>>[];

      for (final plan in plansRaw) {
        if (plan is Map<String, dynamic>) {
          if (plan['expiresAt'] != null) {
            final expiresAt = (plan['expiresAt'] as Timestamp).toDate();
            if (expiresAt.isBefore(now)) {
              // Keep expired plans for history
              updatedPlans.add(plan);
            }
          } else {
            // Keep plans without expiry
            updatedPlans.add(plan);
          }
        }
      }

      // Update user document
      await _firestore.collection('users').doc(user.uid).update({
        'plans': updatedPlans,
        'lastMembershipUpdate': Timestamp.now(),
      });

      // Refresh status
      await refreshMembershipStatus();

      print('Membership cancelled successfully');
    } catch (e) {
      print('Error cancelling membership: $e');
      throw Exception('Failed to cancel membership: $e');
    }
  }

  /// Reset error state and force refresh
  void resetErrorState() {
    _hasPermissionError = false;
    _lastErrorTime = null;
    _cachedMembershipStatus = null;
    _lastCheckTime = null;
  }

  /// Enable or disable the membership service
  void setEnabled(bool enabled) {
    _isEnabled = enabled;
    if (!enabled) {
      // Clear cache and stop emitting when disabled
      _cachedMembershipStatus = null;
      _lastCheckTime = null;
      _membershipStatusController.add(false);
    }
  }

  /// Test method to verify service is working
  Future<bool> testConnection() async {
    try {
      final user = _auth.currentUser;
      if (user == null) return false;

      // Try to read user document
      final userDoc = await _firestore.collection('users').doc(user.uid).get();
      return true; // If we get here, connection is working
    } catch (e) {
      print('Connection test failed: $e');
      return false;
    }
  }

  /// Clear cache and dispose resources
  void dispose() {
    _membershipStatusController.close();
    _debounceTimer?.cancel();
    _cachedMembershipStatus = null;
    _lastCheckTime = null;
    _hasPermissionError = false;
    _lastErrorTime = null;
  }
}
