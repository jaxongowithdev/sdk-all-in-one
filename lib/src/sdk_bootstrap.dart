import 'package:flutter/foundation.dart';

import '../all_in_one_sdk_platform_interface.dart';
import 'models/facebook_sdk_config.dart';
import 'models/firebase_dynamic_config.dart';
import 'models/tenjin_sdk_config.dart';
import 'models/tiktok_sdk_config.dart';

/// Initializes Firebase and Facebook using configs from your host / API.
///
/// Mirrors the idea of passing SDK config into native shell once.
/// Native side caches config and auto-initializes on subsequent launches.
class SdkBootstrap {
  SdkBootstrap._();

  /// Call only when API returns new SDK config.
  ///
  /// Logs `[AllInOneSdk]` to Flutter logcat (visible in release) when done or on error.
  static Future<void> apply({
    FirebaseDynamicConfig? firebase,
    FacebookSdkConfig? facebook,
    TikTokSdkConfig? tiktok,
    TenjinSdkConfig? tenjin,
  }) async {
    var firebaseOk = firebase == null;
    var facebookOk = facebook == null;
    var tiktokOk = tiktok == null;
    var tenjinOk = tenjin == null;
    Object? fatalError;
    StackTrace? fatalStack;

    if (firebase != null) {
      try {
        await AllInOneSdkPlatform.instance.configureFirebaseSdk(
          firebase.toPersistMap(),
        );
        firebaseOk = true;
      } catch (e, stack) {
        // A bad Firebase key must not block Facebook or TikTok.
        // ignore: avoid_print — intentional for release logcat
        print('[AllInOneSdk] Firebase configure failed, continuing: $e');
        if (kDebugMode) {
          debugPrint(stack.toString());
        }
      }
    }

    if (facebook != null) {
      try {
        await AllInOneSdkPlatform.instance.configureFacebookSdk(
          facebook.toChannelMap(),
        );
        facebookOk = true;
      } catch (e, stack) {
        fatalError ??= e;
        fatalStack ??= stack;
        // ignore: avoid_print — intentional for release logcat
        print('[AllInOneSdk] Facebook configure failed: $e');
        if (kDebugMode) {
          debugPrint(stack.toString());
        }
      }
    }

    if (tiktok != null) {
      try {
        await AllInOneSdkPlatform.instance.configureTikTokSdk(
          tiktok.toChannelMap(),
        );
        tiktokOk = true;
      } catch (e, stack) {
        fatalError ??= e;
        fatalStack ??= stack;
        // ignore: avoid_print — intentional for release logcat
        print('[AllInOneSdk] TikTok configure failed: $e');
        if (kDebugMode) {
          debugPrint(stack.toString());
        }
      }
    }

    if (tenjin != null) {
      try {
        await AllInOneSdkPlatform.instance.configureTenjinSdk(
          tenjin.toChannelMap(),
        );
        tenjinOk = true;
      } catch (e, stack) {
        // A missing Tenjin key must not block the other SDKs.
        // ignore: avoid_print — intentional for release logcat
        print('[AllInOneSdk] Tenjin configure failed, continuing: $e');
        if (kDebugMode) {
          debugPrint(stack.toString());
        }
      }
    }

    // ignore: avoid_print — intentional for release logcat
    print(
      '[AllInOneSdk] SdkBootstrap.apply done '
      '(firebase=$firebaseOk, facebook=$facebookOk, tiktok=$tiktokOk, '
      'tenjin=$tenjinOk)',
    );

    if (fatalError != null) {
      Error.throwWithStackTrace(
        fatalError,
        fatalStack ?? StackTrace.current,
      );
    }
  }
}
