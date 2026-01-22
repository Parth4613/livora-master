import 'package:flutter/material.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';
import 'rotating_ad_banner.dart';

/// Sponsored Native Ad Card - Custom native ad matching app's sponsored card design
/// Displays below "Search Nearby" section with image, title, subtitle, and CTA button
///
/// Ad Refresh Policy (Google Compliant):
/// - Loads ONE ad per page load
/// - NO auto-rotation while scrolling
/// - Refreshes ONLY when app resumes from background
class SponsoredNativeAdCard extends StatefulWidget {
  const SponsoredNativeAdCard({Key? key}) : super(key: key);

  @override
  State<SponsoredNativeAdCard> createState() => _SponsoredNativeAdCardState();
}

class _SponsoredNativeAdCardState extends State<SponsoredNativeAdCard>
    with WidgetsBindingObserver {
  NativeAd? _nativeAd;
  bool _isAdLoaded = false;
  bool _hasLoadedOnce = false; // Track if ad loaded this session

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
      debugPrint('SponsoredNativeAd: App resumed, refreshing ad');
      _refreshAd();
    }
  }

  void _loadAd() {
    // Prevent multiple concurrent loads
    if (_isAdLoaded || _nativeAd != null) {
      debugPrint(
        '⚠️ SponsoredNativeAd: Skipping load (already loaded or loading)',
      );
      return;
    }

    debugPrint('📢 SponsoredNativeAd: Loading native ad (initial load)');
    debugPrint('📢 Ad Unit ID: ${AdConfig.nativeAdUnitId}');

    _nativeAd = NativeAd(
      adUnitId: AdConfig.nativeAdUnitId,
      listener: NativeAdListener(
        onAdLoaded: (ad) {
          debugPrint('✅ SponsoredNativeAd: Native ad loaded successfully');
          if (mounted) {
            setState(() {
              _isAdLoaded = true;
              _hasLoadedOnce = true;
            });
          }
        },
        onAdFailedToLoad: (ad, error) {
          debugPrint('❌ SponsoredNativeAd: Failed to load - ${error.message}');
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
          debugPrint('👆 SponsoredNativeAd: Ad clicked');
        },
        onAdImpression: (ad) {
          debugPrint('👁️ SponsoredNativeAd: Ad impression recorded');
        },
      ),
      request: const AdRequest(),
      nativeTemplateStyle: NativeTemplateStyle(
        templateType: TemplateType.medium,
        mainBackgroundColor: const Color(0xFF2C2F38),
        cornerRadius: 12.0,
        callToActionTextStyle: NativeTemplateTextStyle(
          textColor: Colors.black,
          backgroundColor: const Color(0xFFFFC107), // Yellow button
          style: NativeTemplateFontStyle.bold,
          size: 14.0,
        ),
        primaryTextStyle: NativeTemplateTextStyle(
          textColor: Colors.white,
          style: NativeTemplateFontStyle.bold,
          size: 16.0,
        ),
        secondaryTextStyle: NativeTemplateTextStyle(
          textColor: Colors.white70,
          style: NativeTemplateFontStyle.normal,
          size: 14.0,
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
    if (!_isAdLoaded || _nativeAd == null) {
      // Show placeholder matching sponsored card style
      return _buildPlaceholder();
    }

    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      decoration: BoxDecoration(
        color: const Color(0xFF2C2F38),
        borderRadius: BorderRadius.circular(12),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.2),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Sponsored label
          Padding(
            padding: const EdgeInsets.only(left: 16, top: 12, bottom: 8),
            child: Row(
              children: [
                Icon(Icons.monetization_on, color: Colors.amber, size: 16),
                const SizedBox(width: 6),
                const Text(
                  'Sponsored',
                  style: TextStyle(
                    color: Colors.white70,
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
          // Native ad content
          ClipRRect(
            borderRadius: const BorderRadius.only(
              bottomLeft: Radius.circular(12),
              bottomRight: Radius.circular(12),
            ),
            child: Container(height: 200, child: AdWidget(ad: _nativeAd!)),
          ),
        ],
      ),
    );
  }

  Widget _buildPlaceholder() {
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      height: 240,
      decoration: BoxDecoration(
        color: const Color(0xFF2C2F38),
        borderRadius: BorderRadius.circular(12),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.2),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Sponsored label
          Padding(
            padding: const EdgeInsets.only(left: 16, top: 12, bottom: 8),
            child: Row(
              children: [
                Icon(Icons.monetization_on, color: Colors.amber, size: 16),
                const SizedBox(width: 6),
                const Text(
                  'Sponsored',
                  style: TextStyle(
                    color: Colors.white70,
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
          // Placeholder content
          Expanded(
            child: Center(
              child: CircularProgressIndicator(color: Colors.amber),
            ),
          ),
        ],
      ),
    );
  }
}
