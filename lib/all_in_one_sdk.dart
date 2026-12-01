/// All-in-one SDK: quick WebView + runtime Firebase / Facebook bootstrap.

export 'all_in_one_sdk_platform_interface.dart';
export 'src/models/facebook_sdk_config.dart';
export 'src/facebook_sdk.dart';
export 'src/models/firebase_dynamic_config.dart';
export 'src/sdk_bootstrap.dart';
export 'src/models/tiktok_sdk_config.dart';
export 'src/tiktok_sdk.dart';
export 'src/models/tenjin_sdk_config.dart';

import 'all_in_one_sdk_platform_interface.dart';

class AllInOneSdk {
  Future<String?> getPlatformVersion() {
    return AllInOneSdkPlatform.instance.getPlatformVersion();
  }

  /// Presents the iOS App Tracking Transparency prompt, if still needed,
  /// and completes only after the user has answered it.
  static Future<String> requestTrackingAuthorization() {
    return AllInOneSdkPlatform.instance.requestTrackingAuthorization();
  }
}
