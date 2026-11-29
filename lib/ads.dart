import 'dart:async';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';

class AdConsent extends ChangeNotifier {
  AdConsent({bool? android}) : supported = android ?? Platform.isAndroid;
  static final instance = AdConsent();
  bool ready = false, privacyRequired = false;
  Future<bool>? _pending;
  final bool supported;
  Future<bool> prepare(bool Function() canShow) async {
    if (!supported) return false;
    if (_pending != null) return _pending!;
    final task = _prepare(canShow);
    _pending = task;
    try {
      return await task;
    } finally {
      _pending = null;
    }
  }

  Future<bool> _prepare(bool Function() canShow) async {
    final completion = Completer<bool>();
    bool finished = false;
    Future<void> finish() async {
      if (finished || completion.isCompleted) return;
      finished = true;
      try {
        privacyRequired =
            await ConsentInformation.instance
                .getPrivacyOptionsRequirementStatus() ==
            PrivacyOptionsRequirementStatus.required;
        final permitted = await ConsentInformation.instance.canRequestAds();
        if (permitted && canShow()) {
          if (!ready) await MobileAds.instance.initialize();
          ready = true;
        } else {
          ready = false;
        }
        notifyListeners();
        completion.complete(ready && canShow());
      } catch (_) {
        completion.complete(false);
      }
    }

    try {
      ConsentInformation.instance.requestConsentInfoUpdate(
        ConsentRequestParameters(),
        () async {
          if (finished) return;
          if (!canShow()) {
            await finish();
            return;
          }
          try {
            await ConsentForm.loadAndShowConsentFormIfRequired(
              (_) => unawaited(finish()),
            );
          } catch (_) {
            await finish();
          }
        },
        (_) => unawaited(finish()),
      );
      return await completion.future.timeout(
        const Duration(seconds: 25),
        onTimeout: () {
          finished = true;
          return false;
        },
      );
    } catch (_) {
      return false;
    }
  }

  Future<void> showPrivacy() async {
    if (!supported) return;
    final completion = Completer<void>();
    await ConsentForm.showPrivacyOptionsForm((_) {
      if (!completion.isCompleted) completion.complete();
    });
    await completion.future;
    ready = await ConsentInformation.instance.canRequestAds();
    notifyListeners();
  }
}

class HomeBanner extends StatefulWidget {
  const HomeBanner({super.key});
  static const productionId = 'ca-app-pub-7281323779944158/4860024441';
  static const testId = 'ca-app-pub-3940256099942544/9214589741';
  static const useTestAds = bool.fromEnvironment(
    'AIRLINK_TEST_ADS',
    defaultValue: !kReleaseMode,
  );
  @override
  State<HomeBanner> createState() => _HomeBannerState();
}

class _HomeBannerState extends State<HomeBanner> {
  BannerAd? ad;
  Timer? retry;
  int width = 0, attempts = 0, generation = 0;
  bool loading = false, loaded = false;
  @override
  void dispose() {
    generation++;
    retry?.cancel();
    ad?.dispose();
    super.dispose();
  }

  Future<void> load(int targetWidth) async {
    if (loading || !mounted || targetWidth < 250) return;
    loading = true;
    width = targetWidth;
    final request = ++generation;
    try {
      if (!await AdConsent.instance.prepare(
        () => mounted && request == generation,
      )) {
        schedule();
        return;
      }
      if (!mounted || request != generation) return;
      final size = await AdSize.getLargeAnchoredAdaptiveBannerAdSize(
        targetWidth,
      );
      if (!mounted || request != generation || size == null) return;
      final next = BannerAd(
        adUnitId: HomeBanner.useTestAds
            ? HomeBanner.testId
            : HomeBanner.productionId,
        size: size,
        request: const AdRequest(),
        listener: BannerAdListener(
          onAdLoaded: (value) {
            if (!mounted || request != generation) {
              value.dispose();
              return;
            }
            setState(() {
              ad = value as BannerAd;
              loaded = true;
              attempts = 0;
            });
          },
          onAdFailedToLoad: (value, error) {
            value.dispose();
            if (mounted && request == generation) {
              setState(() {
                ad = null;
                loaded = false;
              });
              schedule();
            }
          },
        ),
      );
      ad?.dispose();
      ad = next;
      await next.load();
    } catch (_) {
      schedule();
    } finally {
      loading = false;
    }
  }

  void schedule() {
    if (!mounted) return;
    retry?.cancel();
    attempts++;
    final seconds = (10 * attempts).clamp(10, 60);
    retry = Timer(Duration(seconds: seconds), () {
      if (mounted) unawaited(load(width));
    });
  }

  @override
  Widget build(BuildContext context) {
    if (!AdConsent.instance.supported) return const SizedBox.shrink();
    return LayoutBuilder(
      builder: (_, constraints) {
        final available = constraints.maxWidth.floor();
        if (available != width && !loading) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted && available != width) {
              setState(() => loaded = false);
              unawaited(load(available));
            }
          });
        }
        if (!loaded || ad == null) return const SizedBox.shrink();
        return Padding(
          padding: const EdgeInsets.only(top: 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                Localizations.localeOf(context).languageCode == 'ar'
                    ? 'إعلان'
                    : 'Advertisement',
                style: const TextStyle(fontSize: 10, color: Colors.grey),
              ),
              const SizedBox(height: 8),
              Center(
                child: SizedBox(
                  width: ad!.size.width.toDouble(),
                  height: ad!.size.height.toDouble(),
                  child: AdWidget(ad: ad!),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
