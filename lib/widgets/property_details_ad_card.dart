import 'package:flutter/material.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';
import 'rotating_ad_banner.dart';

/// Property Details Ad Card - Compact rectangular native ad
/// Displays below lister's name on property details page
/// Dimensions: Height 100-150dp, Full device width
///
/// Ad Refresh Policy (Google Compliant):
/// - Loads ONE ad per page load
/// - NO auto-rotation
/// - Refreshes ONLY when app resumes from background
class PropertyDetailsAdCard extends StatefulWidget {
  const PropertyDetailsAdCard({Key? key}) : super(key: key);

  @override
  State<PropertyDetailsAdCard> createState() => _PropertyDetailsAdCardState();
}

class _PropertyDetailsAdCardState extends State<PropertyDetailsAdCard>
    with WidgetsBindingObserver {
  NativeAd? _nativeAd;
  bool _isAdLoaded = false;
  bool _hasLoadedOnce = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _loadAd();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _nativeAd?.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Refresh ad only when app resumes from background (Google policy compliant)
    if (state == AppLifecycleState.resumed && _hasLoadedOnce) {
      debugPrint('PropertyDetailsAd: App resumed, refreshing ad');
      _refreshAd();
    }
  }

  void _loadAd() {
    // Prevent multiple concurrent loads
    if (_isAdLoaded || _nativeAd != null) {
      debugPrint(
        '⚠️ PropertyDetailsAd: Skipping load (already loaded or loading)',
      );
      return;
    }

    debugPrint('📢 PropertyDetailsAd: Loading native ad');
    debugPrint('📢 Ad Unit ID: ${AdConfig.propertyDetailsNativeAdUnitId}');

    _nativeAd = NativeAd(
      adUnitId: AdConfig.propertyDetailsNativeAdUnitId,
      listener: NativeAdListener(
        onAdLoaded: (ad) {
          debugPrint('✅ PropertyDetailsAd: Native ad loaded successfully');
          if (mounted) {
            setState(() {
              _isAdLoaded = true;
              _hasLoadedOnce = true;
            });
          }
        },
        onAdFailedToLoad: (ad, error) {
          debugPrint('❌ PropertyDetailsAd: Failed to load - ${error.message}');
          debugPrint('❌ Error code: ${error.code}');
          debugPrint('❌ Error domain: ${error.domain}');
          ad.dispose();
          if (mounted) {
            setState(() {
              _isAdLoaded = false;
              _nativeAd = null;
            });
          }
        },
        onAdClicked: (ad) {
          debugPrint('👆 PropertyDetailsAd: Ad clicked');
        },
        onAdImpression: (ad) {
          debugPrint('👁️ PropertyDetailsAd: Ad impression recorded');
        },
      ),
      request: const AdRequest(),
      nativeTemplateStyle: NativeTemplateStyle(
        templateType: TemplateType.small,
        mainBackgroundColor: Colors.white,
        cornerRadius: 12.0,
        callToActionTextStyle: NativeTemplateTextStyle(
          textColor: Colors.white,
          backgroundColor: const Color(0xFF6C63FF), // Primary color
          style: NativeTemplateFontStyle.bold,
          size: 14.0,
        ),
        primaryTextStyle: NativeTemplateTextStyle(
          textColor: const Color(0xFF2D3142),
          style: NativeTemplateFontStyle.bold,
          size: 15.0,
        ),
        secondaryTextStyle: NativeTemplateTextStyle(
          textColor: const Color(0xFF6C757D),
          style: NativeTemplateFontStyle.normal,
          size: 13.0,
        ),
      ),
    )..load();
  }

  /// Refresh ad when app resumes (Google policy compliant)
  void _refreshAd() {
    // Dispose current ad
    _nativeAd?.dispose();
    _nativeAd = null;

    if (mounted) {
      setState(() {
        _isAdLoaded = false;
      });

      // Load new ad after brief delay
      Future.delayed(const Duration(milliseconds: 300), () {
        if (mounted) {
          _loadAd();
        }
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    if (!_isAdLoaded || _nativeAd == null) {
      // Show minimal placeholder while loading
      return _buildPlaceholder(isDark);
    }

    return Container(
      width: double.infinity,
      constraints: const BoxConstraints(minHeight: 100, maxHeight: 150),
      margin: const EdgeInsets.symmetric(vertical: 8),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1A1A1A) : Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: isDark ? Colors.grey[800]! : Colors.grey[200]!,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(isDark ? 0.18 : 0.06),
            blurRadius: 12,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: AdWidget(ad: _nativeAd!),
      ),
    );
  }

  Widget _buildPlaceholder(bool isDark) {
    return Container(
      width: double.infinity,
      height: 120,
      margin: const EdgeInsets.symmetric(vertical: 8),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1A1A1A) : Colors.grey[100],
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: isDark ? Colors.grey[800]! : Colors.grey[200]!,
        ),
      ),
      child: Center(
        child: SizedBox(
          width: 24,
          height: 24,
          child: CircularProgressIndicator(
            strokeWidth: 2,
            valueColor: AlwaysStoppedAnimation<Color>(
              isDark ? Colors.grey[600]! : Colors.grey[400]!,
            ),
          ),
        ),
      ),
    );
  }
}
