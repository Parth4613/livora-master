import 'package:flutter/material.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';
import 'dart:async';

/// Rotating Ad Banner Widget - Policy-safe slot-based ad rotation
/// Destroys and recreates ad instances instead of mutating creatives
class RotatingAdBanner extends StatefulWidget {
  final Duration rotationInterval;
  final List<String> adUnitIds;

  const RotatingAdBanner({
    Key? key,
    this.rotationInterval = const Duration(seconds: 12),
    required this.adUnitIds,
  }) : super(key: key);

  @override
  State<RotatingAdBanner> createState() => _RotatingAdBannerState();
}

class _RotatingAdBannerState extends State<RotatingAdBanner>
    with WidgetsBindingObserver {
  Timer? _rotationTimer;
  BannerAd? _currentAd;
  int _currentSlotIndex = 0;
  bool _isAdLoaded = false;
  bool _isLoadingAd = false;
  bool _isPaused = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _loadInitialAd();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _stopRotation();
    _disposeCurrentAd();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    switch (state) {
      case AppLifecycleState.paused:
      case AppLifecycleState.inactive:
        _pauseRotation();
        break;
      case AppLifecycleState.resumed:
        _resumeRotation();
        break;
      case AppLifecycleState.detached:
        _stopRotation();
        break;
      case AppLifecycleState.hidden:
        _pauseRotation();
        break;
    }
  }

  /// Load initial ad
  void _loadInitialAd() {
    if (widget.adUnitIds.isEmpty) {
      debugPrint('RotatingAdBanner: No ad unit IDs provided');
      return;
    }

    _loadAdSlot(_currentSlotIndex);
  }

  /// Load ad for specific slot index
  void _loadAdSlot(int slotIndex) {
    if (_isLoadingAd || slotIndex >= widget.adUnitIds.length) {
      return;
    }

    _isLoadingAd = true;
    final adUnitId = widget.adUnitIds[slotIndex];

    debugPrint(
      'RotatingAdBanner: Loading ad slot $slotIndex with ID $adUnitId',
    );

    // Use MEDIUM_RECTANGLE (300x250) to better match original banner size
    final ad = BannerAd(
      adUnitId: adUnitId,
      size: AdSize.mediumRectangle, // 300x250 - matches original banner better
      request: const AdRequest(),
      listener: BannerAdListener(
        onAdLoaded: (Ad ad) {
          debugPrint('RotatingAdBanner: Ad loaded for slot $slotIndex');
          if (!mounted) {
            ad.dispose();
            return;
          }
          setState(() {
            _currentAd = ad as BannerAd;
            _isAdLoaded = true;
            _isLoadingAd = false;
          });
          _startRotation();
        },
        onAdFailedToLoad: (Ad ad, LoadAdError error) {
          debugPrint('RotatingAdBanner: Ad failed to load: ${error.message}');
          ad.dispose();
          if (!mounted) return;
          setState(() {
            _isLoadingAd = false;
            _isAdLoaded = false;
          });
          // Retry with next slot after delay
          Future.delayed(const Duration(seconds: 5), () {
            if (mounted && !_isPaused) {
              final nextSlot = (slotIndex + 1) % widget.adUnitIds.length;
              _loadAdSlot(nextSlot);
            }
          });
        },
        onAdOpened: (Ad ad) {
          debugPrint('RotatingAdBanner: Ad opened');
        },
        onAdClosed: (Ad ad) {
          debugPrint('RotatingAdBanner: Ad closed');
        },
      ),
    );

    ad.load();
  }

  /// Start rotation timer
  void _startRotation() {
    if (_rotationTimer != null || widget.adUnitIds.length <= 1) {
      return;
    }

    // Enforce minimum 10-second rotation (Google policy)
    final interval =
        widget.rotationInterval.inSeconds < 10
            ? const Duration(seconds: 10)
            : widget.rotationInterval;

    _rotationTimer = Timer.periodic(interval, (timer) {
      if (!mounted || _isPaused) {
        timer.cancel();
        return;
      }
      _rotateToNextAd();
    });
  }

  /// Rotate to next ad slot
  void _rotateToNextAd() {
    if (_isLoadingAd || _isPaused) return;

    // Dispose current ad
    _disposeCurrentAd();

    // Move to next slot
    _currentSlotIndex = (_currentSlotIndex + 1) % widget.adUnitIds.length;

    // Load next ad
    _loadAdSlot(_currentSlotIndex);
  }

  /// Pause rotation (app backgrounded)
  void _pauseRotation() {
    if (!_isPaused) {
      debugPrint('RotatingAdBanner: Pausing rotation');
      _isPaused = true;
      _rotationTimer?.cancel();
      _rotationTimer = null;
    }
  }

  /// Resume rotation (app foregrounded)
  void _resumeRotation() {
    if (_isPaused) {
      debugPrint('RotatingAdBanner: Resuming rotation');
      _isPaused = false;
      if (_isAdLoaded && widget.adUnitIds.length > 1) {
        _startRotation();
      } else if (!_isAdLoaded && !_isLoadingAd) {
        _loadAdSlot(_currentSlotIndex);
      }
    }
  }

  /// Stop rotation completely
  void _stopRotation() {
    _rotationTimer?.cancel();
    _rotationTimer = null;
  }

  /// Dispose current ad instance
  void _disposeCurrentAd() {
    _currentAd?.dispose();
    _currentAd = null;
    _isAdLoaded = false;
  }

  @override
  Widget build(BuildContext context) {
    if (!_isAdLoaded || _currentAd == null) {
      // Show placeholder while loading
      return _buildPlaceholder();
    }

    // Wrap ad in container matching original banner style
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 1),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(12),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.08),
            blurRadius: 6,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: Column(
          children: [
            // Ad label (Google policy requirement)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
              color: Colors.grey[300],
              child: Text(
                'Ad',
                style: TextStyle(
                  fontSize: 10,
                  color: Colors.grey[600],
                  fontWeight: FontWeight.w500,
                ),
                textAlign: TextAlign.center,
              ),
            ),
            // Ad widget
            Container(
              width: _currentAd!.size.width.toDouble(),
              height: _currentAd!.size.height.toDouble(),
              child: AdWidget(ad: _currentAd!),
            ),
          ],
        ),
      ),
    );
  }

  /// Build placeholder widget
  Widget _buildPlaceholder() {
    return Container(
      height: 120, // Match original banner height
      margin: const EdgeInsets.symmetric(horizontal: 1),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(12),
        color: Colors.grey[200],
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.08),
            blurRadius: 6,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Center(
        child:
            _isLoadingAd
                ? const CircularProgressIndicator()
                : Icon(Icons.ad_units, color: Colors.grey[400], size: 32),
      ),
    );
  }
}

/// Ad Configuration - Centralized ad unit management
class AdConfig {
  // Production AdMob Ad Unit IDs
  static const String appId = 'ca-app-pub-6425198390990278~4885455505';

  static const List<String> bannerAdUnitIds = [
    'ca-app-pub-6425198390990278/6062805804', // Production Ad Unit
  ];

  // Native ad unit for custom sponsored cards
  static const String nativeAdUnitId = 'ca-app-pub-6425198390990278/6062805804';

  // Native ad unit for property details page (below lister's name)
  static const String propertyDetailsNativeAdUnitId =
      'ca-app-pub-6425198390990278/7245310366';

  /// Get ad unit IDs for rotation
  static List<String> getRotationAdUnits() {
    return bannerAdUnitIds;
  }

  /// Initialize Mobile Ads SDK
  static Future<void> initialize() async {
    await MobileAds.instance.initialize();
  }
}
