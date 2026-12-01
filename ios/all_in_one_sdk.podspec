#
# To learn more about a Podspec see http://guides.cocoapods.org/syntax/podspec.html.
# Run `pod lib lint all_in_one_sdk.podspec` to validate before publishing.
#
Pod::Spec.new do |s|
  s.name             = 'all_in_one_sdk'
  s.version          = '0.0.1'
  s.summary          = 'All-in-one Flutter SDK plugin.'
  s.description      = <<-DESC
All-in-one Flutter SDK plugin.
                       DESC
  s.homepage         = 'http://example.com'
  s.license          = { :file => '../LICENSE' }
  s.author           = { 'Your Company' => 'email@example.com' }
  s.source           = { :path => '.' }
  s.source_files = 'Classes/**/*'
  s.dependency 'Flutter'
  s.dependency 'FirebaseCore'
  s.dependency 'FirebaseAnalytics'
  s.dependency 'FBSDKCoreKit', '~> 19.0'
  s.dependency 'TikTokBusinessSDK'
  s.dependency 'TenjinSDK'
  s.frameworks = 'AppTrackingTransparency'
  s.platform = :ios, '15.0'
  # Do not run scripts/import_facebook_plist.rb. It writes
  # NSUserTrackingUsageDescription and SKAdNetworkItems into the host
  # Info.plist. Facebook, TikTok, and Tenjin still start from remote
  # sdk.json; ATT and SKAdNetwork stay off when those keys are absent.

  # Flutter.framework does not contain a i386 slice.
  s.pod_target_xcconfig = { 'DEFINES_MODULE' => 'YES', 'EXCLUDED_ARCHS[sdk=iphonesimulator*]' => 'i386' }
  # If your plugin requires a privacy manifest, for example if it uses any
  # required reason APIs, update the PrivacyInfo.xcprivacy file to describe your
  # plugin's privacy impact, and then uncomment this line. For more information,
  # see https://developer.apple.com/documentation/bundleresources/privacy_manifest_files
  # s.resource_bundles = {'all_in_one_sdk_privacy' => ['Resources/PrivacyInfo.xcprivacy']}
end
