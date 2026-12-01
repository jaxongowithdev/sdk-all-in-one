#import "AllInOneSdkPlugin.h"

#import <AppTrackingTransparency/AppTrackingTransparency.h>
#import <FBSDKCoreKit/FBSDKCoreKit.h>
#import <FirebaseAnalytics/FirebaseAnalytics.h>
#import <FirebaseCore/FirebaseCore.h>
#import <TenjinSDK/TenjinSDK.h>
#import <TikTokBusinessSDK/TikTokBusiness.h>
#import <TikTokBusinessSDK/TikTokBaseEvent.h>
#import <UIKit/UIKit.h>

static NSString *const kAllInOneFirebaseConfigKey =
    @"all_in_one_sdk_cached_firebase_config";
static NSString *const kAllInOneFacebookConfigKey =
    @"all_in_one_sdk_cached_facebook_config";
static NSString *const kAllInOneTikTokConfigKey =
    @"all_in_one_sdk_cached_tiktok_config";
static NSString *const kAllInOneTenjinConfigKey =
    @"all_in_one_sdk_cached_tenjin_config";

// Event auto-sent once TikTok SDK init succeeds (hardcoded). Fires on the
// configure call and on cached auto-init at every app launch.
static NSString *const kAllInOneTikTokAutoEvent = @"LaunchAPP";
// FBSDKCoreKit 18 still defaults to Graph v17.0, which Meta removed.
// Events are queued locally, then the server drops them.
static NSString *const kAllInOneFacebookGraphAPIVersion = @"v24.0";

static void AllInOneApplyFacebookGraphAPIVersion(void) {
  [FBSDKSettings sharedSettings].graphAPIVersion =
      kAllInOneFacebookGraphAPIVersion;
}

// iPadOS will not present the tracking alert unless the application is
// active and the scene can display it. Asking earlier completes immediately
// with notDetermined and the dialog never appears.
static const NSInteger kAllInOneAttMaxAttempts = 10;
static BOOL gAttFinished = NO;
static BOOL gAttRequestInFlight = NO;
static NSInteger gAttAttempts = 0;
static NSMutableArray *gAttWaiters = nil;
static NSArray *gAttObservers = nil;

static BOOL AllInOneTrackingUsageDescriptionPresent(void) {
  id usage = [[NSBundle mainBundle]
      objectForInfoDictionaryKey:@"NSUserTrackingUsageDescription"];
  return [usage isKindOfClass:[NSString class]] &&
         [(NSString *)usage length] > 0;
}

static NSString *AllInOneTrackingStatusName(void) {
  if (!AllInOneTrackingUsageDescriptionPresent()) {
    return @"notDetermined";
  }
  if (@available(iOS 14, *)) {
    switch ([ATTrackingManager trackingAuthorizationStatus]) {
      case ATTrackingManagerAuthorizationStatusAuthorized:
        return @"authorized";
      case ATTrackingManagerAuthorizationStatusDenied:
        return @"denied";
      case ATTrackingManagerAuthorizationStatusRestricted:
        return @"restricted";
      case ATTrackingManagerAuthorizationStatusNotDetermined:
        return @"notDetermined";
    }
  }
  return @"authorized";
}

static BOOL AllInOneTrackingAuthorized(void) {
  if (!AllInOneTrackingUsageDescriptionPresent()) {
    return NO;
  }
  if (@available(iOS 14, *)) {
    return [ATTrackingManager trackingAuthorizationStatus] ==
           ATTrackingManagerAuthorizationStatusAuthorized;
  }
  return YES;
}

static void AllInOneRequestTrackingAuthorizationWhenActive(void);

static void AllInOneStopObservingActivation(void) {
  if (gAttObservers == nil) {
    return;
  }
  NSNotificationCenter *center = [NSNotificationCenter defaultCenter];
  for (id observer in gAttObservers) {
    [center removeObserver:observer];
  }
  gAttObservers = nil;
}

static void AllInOneCompleteTrackingAuthorization(void) {
  if (gAttFinished) {
    return;
  }
  gAttFinished = YES;
  gAttRequestInFlight = NO;
  AllInOneStopObservingActivation();
  NSArray *waiters = [gAttWaiters copy];
  [gAttWaiters removeAllObjects];
  NSLog(@"[AllInOneSdk] ATT resolved status=%@", AllInOneTrackingStatusName());
  for (void (^waiter)(void) in waiters) {
    waiter();
  }
}

static void AllInOneObserveActivation(void) {
  if (gAttFinished || gAttObservers != nil) {
    return;
  }
  NSNotificationCenter *center = [NSNotificationCenter defaultCenter];
  NSOperationQueue *queue = [NSOperationQueue mainQueue];
  void (^onActive)(NSNotification *) = ^(__unused NSNotification *note) {
    AllInOneRequestTrackingAuthorizationWhenActive();
  };
  id appObserver =
      [center addObserverForName:UIApplicationDidBecomeActiveNotification
                          object:nil
                           queue:queue
                      usingBlock:onActive];
  id sceneObserver =
      [center addObserverForName:UISceneDidActivateNotification
                          object:nil
                           queue:queue
                      usingBlock:onActive];
  gAttObservers = @[ appObserver, sceneObserver ];
}

static void AllInOneRequestTrackingAuthorizationWhenActive(void) {
  void (^work)(void) = ^{
    if (gAttFinished || gAttRequestInFlight) {
      return;
    }
    // Asking without this key terminates the process.
    if (!AllInOneTrackingUsageDescriptionPresent()) {
      NSLog(@"[AllInOneSdk] ATT skipped "
            @"(NSUserTrackingUsageDescription missing)");
      AllInOneCompleteTrackingAuthorization();
      return;
    }
    if (@available(iOS 14, *)) {
      if ([ATTrackingManager trackingAuthorizationStatus] !=
          ATTrackingManagerAuthorizationStatusNotDetermined) {
        AllInOneCompleteTrackingAuthorization();
        return;
      }
    } else {
      AllInOneCompleteTrackingAuthorization();
      return;
    }

    if (UIApplication.sharedApplication.applicationState !=
        UIApplicationStateActive) {
      AllInOneObserveActivation();
      return;
    }

    // Same-turn requests during scene activation are ignored on iPad.
    gAttRequestInFlight = YES;
    dispatch_after(
        dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1 * NSEC_PER_SEC)),
        dispatch_get_main_queue(), ^{
          if (gAttFinished) {
            gAttRequestInFlight = NO;
            return;
          }
          if (UIApplication.sharedApplication.applicationState !=
              UIApplicationStateActive) {
            gAttRequestInFlight = NO;
            AllInOneObserveActivation();
            return;
          }
          NSLog(@"[AllInOneSdk] Requesting App Tracking Transparency "
                @"authorization");
          if (@available(iOS 14, *)) {
            [ATTrackingManager requestTrackingAuthorizationWithCompletionHandler:^(
                                   ATTrackingManagerAuthorizationStatus status) {
              dispatch_async(dispatch_get_main_queue(), ^{
                gAttRequestInFlight = NO;
                if (status == ATTrackingManagerAuthorizationStatusNotDetermined &&
                    gAttAttempts < kAllInOneAttMaxAttempts) {
                  gAttAttempts += 1;
                  NSLog(@"[AllInOneSdk] ATT prompt was not presented "
                        @"(attempt %ld), retrying",
                        (long)gAttAttempts);
                  dispatch_after(dispatch_time(DISPATCH_TIME_NOW,
                                               (int64_t)(0.5 * NSEC_PER_SEC)),
                                 dispatch_get_main_queue(), ^{
                                   AllInOneRequestTrackingAuthorizationWhenActive();
                                 });
                  return;
                }
                AllInOneCompleteTrackingAuthorization();
              });
            }];
          } else {
            AllInOneCompleteTrackingAuthorization();
          }
        });
  };

  if ([NSThread isMainThread]) {
    work();
  } else {
    dispatch_async(dispatch_get_main_queue(), work);
  }
}

static void AllInOnePerformAfterTrackingAuthorization(void (^block)(void)) {
  if (block == nil) {
    return;
  }
  void (^work)(void) = ^{
    if (gAttFinished) {
      block();
      return;
    }
    if (gAttWaiters == nil) {
      gAttWaiters = [NSMutableArray array];
    }
    [gAttWaiters addObject:[block copy]];
    AllInOneRequestTrackingAuthorizationWhenActive();
  };
  if ([NSThread isMainThread]) {
    work();
  } else {
    dispatch_async(dispatch_get_main_queue(), work);
  }
}

@implementation AllInOneSdkPlugin

+ (void)requestTrackingAuthorizationWhenActive {
  AllInOneRequestTrackingAuthorizationWhenActive();
}

+ (void)registerWithRegistrar:(NSObject<FlutterPluginRegistrar> *)registrar {
  FlutterMethodChannel *channel =
      [FlutterMethodChannel methodChannelWithName:@"all_in_one_sdk"
                                  binaryMessenger:[registrar messenger]];
  AllInOneSdkPlugin *instance = [[AllInOneSdkPlugin alloc] init];
  [registrar addMethodCallDelegate:instance channel:channel];
  AllInOneApplyFacebookGraphAPIVersion();
  AllInOneObserveActivation();
  // Cached SDK startup reads the advertising identifier. Wait until the
  // tracking prompt has been answered.
  AllInOnePerformAfterTrackingAuthorization(^{
    [instance bootstrapFromCachedConfig];
  });
}

- (void)bootstrapFromCachedConfig {
  NSDictionary *cachedFirebase = [[NSUserDefaults standardUserDefaults]
      dictionaryForKey:kAllInOneFirebaseConfigKey];
  [self configureFirebaseWithDictionary:cachedFirebase];

  NSDictionary *cachedFacebook = [[NSUserDefaults standardUserDefaults]
      dictionaryForKey:kAllInOneFacebookConfigKey];
  [self configureFacebookWithDictionary:cachedFacebook source:@"cached_config"];

  NSDictionary *cachedTikTok = [[NSUserDefaults standardUserDefaults]
      dictionaryForKey:kAllInOneTikTokConfigKey];
  [self configureTikTokWithDictionary:cachedTikTok];

  NSDictionary *cachedTenjin = [[NSUserDefaults standardUserDefaults]
      dictionaryForKey:kAllInOneTenjinConfigKey];
  [self configureTenjinWithDictionary:cachedTenjin];
}

- (BOOL)isValidFirebaseAPIKey:(NSString *)apiKey {
  // FIRInstallations raises an uncaught NSException unless the key is exactly
  // 39 characters, starts with "A", and is base64url.
  if (apiKey.length != 39) {
    return NO;
  }
  if (![[apiKey substringToIndex:1] isEqualToString:@"A"]) {
    return NO;
  }
  NSMutableCharacterSet *allowed = [NSMutableCharacterSet alphanumericCharacterSet];
  [allowed addCharactersInString:@"-_"];
  NSCharacterSet *characters =
      [NSCharacterSet characterSetWithCharactersInString:apiKey];
  return [allowed isSupersetOfSet:characters];
}

- (BOOL)configureFirebaseWithDictionary:(NSDictionary *)args {
  if (![args isKindOfClass:[NSDictionary class]])
    return NO;

  NSString *googleAppId = args[@"googleAppId"];
  if (![googleAppId isKindOfClass:[NSString class]] || googleAppId.length == 0) {
    googleAppId = args[@"androidGoogleAppId"];
  }
  NSString *gcmSenderId = args[@"gcmSenderId"];
  NSString *apiKey = args[@"apiKey"];
  NSString *projectId = args[@"projectId"];
  NSString *bundleId = args[@"bundleId"];
  NSString *storageBucket = args[@"storageBucket"];

  if ([apiKey isKindOfClass:[NSString class]]) {
    apiKey = [apiKey stringByTrimmingCharactersInSet:
                         [NSCharacterSet whitespaceAndNewlineCharacterSet]];
    NSMutableCharacterSet *allowed = [NSMutableCharacterSet alphanumericCharacterSet];
    [allowed addCharactersInString:@"-_"];
    apiKey = [[apiKey componentsSeparatedByCharactersInSet:[allowed invertedSet]]
        componentsJoinedByString:@""];
  }

  if (![googleAppId isKindOfClass:[NSString class]] ||
      googleAppId.length == 0 ||
      ![gcmSenderId isKindOfClass:[NSString class]] ||
      gcmSenderId.length == 0 || ![apiKey isKindOfClass:[NSString class]] ||
      apiKey.length == 0 || ![projectId isKindOfClass:[NSString class]] ||
      projectId.length == 0) {
    NSLog(@"[AllInOneSdk] Firebase: skipped (missing "
          @"googleAppId/gcmSenderId/apiKey/projectId)");
    return NO;
  }

  if (![self isValidFirebaseAPIKey:apiKey]) {
    NSLog(@"[AllInOneSdk] Firebase: skipped (apiKey length %lu, expected 39)",
          (unsigned long)apiKey.length);
    [[NSUserDefaults standardUserDefaults]
        removeObjectForKey:kAllInOneFirebaseConfigKey];
    return NO;
  }

  id analyticsRaw = args[@"isAnalyticsEnabled"];
  BOOL hasAnalyticsFlag = [analyticsRaw isKindOfClass:[NSNumber class]];
  BOOL analyticsEnabled =
      hasAnalyticsFlag ? [((NSNumber *)analyticsRaw) boolValue] : YES;

  if (![FIRApp defaultApp]) {
    FIROptions *options = [[FIROptions alloc] initWithGoogleAppID:googleAppId
                                                      GCMSenderID:gcmSenderId];
    options.APIKey = apiKey;
    options.projectID = projectId;
    if ([bundleId isKindOfClass:[NSString class]] && bundleId.length > 0) {
      options.bundleID = bundleId;
    } else {
      NSString *hostBundleId = [[NSBundle mainBundle] bundleIdentifier];
      if ([hostBundleId isKindOfClass:[NSString class]] &&
          hostBundleId.length > 0) {
        options.bundleID = hostBundleId;
      }
    }
    if ([storageBucket isKindOfClass:[NSString class]] &&
        storageBucket.length > 0) {
      options.storageBucket = storageBucket;
    }
    @try {
      [FIRApp configureWithOptions:options];
    } @catch (NSException *exception) {
      NSLog(@"[AllInOneSdk] Firebase configure failed (apiKey length %lu): %@",
            (unsigned long)apiKey.length, exception);
      [[NSUserDefaults standardUserDefaults]
          removeObjectForKey:kAllInOneFirebaseConfigKey];
      return NO;
    }
    NSLog(@"[AllInOneSdk] Firebase Core: FIRApp configured (projectId=%@, "
          @"googleAppId=%@)",
          projectId, googleAppId);
  } else {
    NSLog(@"[AllInOneSdk] Firebase Core: FIRApp already exists, skipped "
          @"configure (projectId=%@)",
          projectId);
  }

  if (hasAnalyticsFlag) {
    [FIRAnalytics setAnalyticsCollectionEnabled:analyticsEnabled];
    NSLog(@"[AllInOneSdk] Firebase Analytics: collectionEnabled=%@",
          analyticsEnabled ? @"YES" : @"NO");
  } else {
    [FIRAnalytics setAnalyticsCollectionEnabled:YES];
    NSLog(@"[AllInOneSdk] Firebase Analytics: collectionEnabled=YES (default)");
  }
  return YES;
}

- (BOOL)configureFacebookWithDictionary:(NSDictionary *)args
                                  source:(NSString *)source {
  if (![args isKindOfClass:[NSDictionary class]])
    return NO;

  NSString *appId = args[@"applicationId"];
  if (![appId isKindOfClass:[NSString class]] || appId.length == 0) {
    NSLog(@"[AllInOneSdk] Facebook SDK: skipped (missing applicationId)");
    return NO;
  }

  FBSDKSettings *settings = [FBSDKSettings sharedSettings];
  AllInOneApplyFacebookGraphAPIVersion();
  settings.appID = appId;
  NSLog(@"[AllInOneSdk] Facebook SDK: configuring (applicationId=%@, "
        @"graphAPIVersion=%@)",
        appId, settings.graphAPIVersion);

  NSString *clientToken = args[@"clientToken"];
  if ([clientToken isKindOfClass:[NSString class]] && clientToken.length > 0) {
    settings.clientToken = clientToken;
  }

  NSString *displayName = args[@"displayName"];
  if ([displayName isKindOfClass:[NSString class]] && displayName.length > 0) {
    settings.displayName = displayName;
  }

  id autoLog = args[@"autoLogAppEventsEnabled"];
  BOOL autoLogEnabled = YES;
  if ([autoLog isKindOfClass:[NSNumber class]]) {
    autoLogEnabled = [((NSNumber *)autoLog) boolValue];
  }
  settings.autoLogAppEventsEnabled = autoLogEnabled;
  NSLog(@"[AllInOneSdk] Facebook SDK: autoLogAppEventsEnabled=%@",
        autoLogEnabled ? @"YES" : @"NO");

  id skAdItems = [[NSBundle mainBundle]
      objectForInfoDictionaryKey:@"SKAdNetworkItems"];
  BOOL skAdReportEnabled = [skAdItems isKindOfClass:[NSArray class]] &&
                           [(NSArray *)skAdItems count] > 0;
  settings.isSKAdNetworkReportEnabled = skAdReportEnabled;
  NSLog(@"[AllInOneSdk] Facebook SDK: isSKAdNetworkReportEnabled=%@",
        skAdReportEnabled ? @"YES" : @"NO");

  id advertiser = args[@"advertiserIdCollectionEnabled"];
  BOOL collectAdvertiserId = YES;
  if ([advertiser isKindOfClass:[NSNumber class]]) {
    collectAdvertiserId = [((NSNumber *)advertiser) boolValue];
  }
  // Info.plist keeps advertiser collection off so the SDK cannot read the
  // identifier before the user answers. Set it from the ATT result before
  // any event is logged. On iOS 17+ the SDK also reads ATT itself.
  BOOL advertiserTrackingEnabled =
      collectAdvertiserId && AllInOneTrackingAuthorized();
  settings.advertiserIDCollectionEnabled = advertiserTrackingEnabled;
  settings.isAdvertiserTrackingEnabled = advertiserTrackingEnabled;
  NSLog(@"[AllInOneSdk] Facebook SDK: isAdvertiserTrackingEnabled=%@ (ATT=%@)",
        advertiserTrackingEnabled ? @"YES" : @"NO",
        AllInOneTrackingStatusName());

  [settings enableLoggingBehavior:FBSDKLoggingBehaviorAppEvents];
  [settings enableLoggingBehavior:FBSDKLoggingBehaviorDeveloperErrors];
  [FBSDKAppEvents shared].loggingOverrideAppID = appId;
  // Info.plist is what makes the working build initialize with an app id.
  // Runtime config arrives later, so start the SDK only after those values
  // and Graph v24 are in place. Otherwise activateApp is sent to a removed API.
  [[FBSDKApplicationDelegate sharedInstance] initializeSDK];

  @try {
    // Meta's iOS 14 campaign check looks for this install/open event.
    // A custom event can arrive in Events Manager while this one is missing,
    // and the SDK/SKAdNetwork warning stays up.
    if (autoLogEnabled) {
      [[FBSDKAppEvents shared] activateApp];
      NSLog(@"[AllInOneSdk] Facebook SDK: activateApp logged");
    }
    NSDictionary *probeParameters = @{ @"source" : source ?: @"unknown" };
    [[FBSDKAppEvents shared] logEvent:@"all_in_one_sdk_ready"
                           parameters:probeParameters];
    [[FBSDKAppEvents shared] flush];
    NSLog(@"[AllInOneSdk] Facebook App Event: queued and flushed "
          @"(event=all_in_one_sdk_ready)");
  } @catch (NSException *exception) {
    NSLog(@"[AllInOneSdk] Facebook SDK: ready event could not be queued: %@",
          exception);
    return NO;
  }

  NSLog(@"[AllInOneSdk] Facebook SDK: settings applied (clientTokenSet=%@, "
        @"displayNameSet=%@)",
        (settings.clientToken.length > 0) ? @"YES" : @"NO",
        (settings.displayName.length > 0) ? @"YES" : @"NO");
  return YES;
}

- (void)trackFacebookEvent:(NSString *)eventName
                parameters:(NSDictionary *)parameters {
  if (![eventName isKindOfClass:[NSString class]] || eventName.length == 0) {
    @throw [NSException exceptionWithName:@"AllInOneSdkBadEvent"
                                   reason:@"eventName is required"
                                 userInfo:nil];
  }

  NSMutableDictionary *safeParameters = [NSMutableDictionary dictionary];
  if ([parameters isKindOfClass:[NSDictionary class]]) {
    [parameters enumerateKeysAndObjectsUsingBlock:^(id key, id value, BOOL *stop) {
      if ([key isKindOfClass:[NSString class]] &&
          ([value isKindOfClass:[NSString class]] ||
           [value isKindOfClass:[NSNumber class]])) {
        safeParameters[key] = value;
      }
    }];
  }
  [[FBSDKAppEvents shared] logEvent:eventName parameters:safeParameters];
  [[FBSDKAppEvents shared] flush];
  NSLog(@"[AllInOneSdk] Facebook App Event: queued and flushed (event=%@)",
        eventName);
}

- (void)configureTikTokWithDictionary:(NSDictionary *)args {
  if (![args isKindOfClass:[NSDictionary class]])
    return;

  NSString *appId = args[@"appId"];
  NSString *tiktokAppId = args[@"tiktokAppId"];
  if (![appId isKindOfClass:[NSString class]] || appId.length == 0 ||
      ![tiktokAppId isKindOfClass:[NSString class]] ||
      tiktokAppId.length == 0) {
    NSLog(@"[AllInOneSdk] TikTok SDK: skipped (missing appId/tiktokAppId)");
    return;
  }

  if ([TikTokBusiness isInitialized]) {
    NSLog(@"[AllInOneSdk] TikTok SDK: already initialized, skipped");
    return;
  }

  NSString *accessToken = args[@"accessToken"];
  TikTokConfig *config = nil;
  if ([accessToken isKindOfClass:[NSString class]] && accessToken.length > 0) {
    config = [TikTokConfig configWithAccessToken:accessToken
                                           appId:appId
                                     tiktokAppId:tiktokAppId];
  } else {
    // Fallback to the deprecated initializer when no access token is supplied.
    config = [[TikTokConfig alloc] initWithAppId:appId tiktokAppId:tiktokAppId];
    NSLog(@"[AllInOneSdk] TikTok SDK: no accessToken, using deprecated init");
  }

  if (config == nil) {
    NSLog(@"[AllInOneSdk] TikTok SDK: config creation failed (check "
          @"appId/tiktokAppId match)");
    return;
  }

  id debugMode = args[@"debugModeEnabled"];
  if ([debugMode isKindOfClass:[NSNumber class]] &&
      [((NSNumber *)debugMode) boolValue]) {
    [config enableDebugMode];
    NSLog(@"[AllInOneSdk] TikTok SDK: debugMode ON");
  }

  id autoTracking = args[@"autoTrackingEnabled"];
  if ([autoTracking isKindOfClass:[NSNumber class]] &&
      ![((NSNumber *)autoTracking) boolValue]) {
    [config disableAutomaticTracking];
    NSLog(@"[AllInOneSdk] TikTok SDK: automatic tracking disabled");
  }

  id tracking = args[@"trackingEnabled"];
  if ([tracking isKindOfClass:[NSNumber class]] &&
      ![((NSNumber *)tracking) boolValue]) {
    [config disableTracking];
    NSLog(@"[AllInOneSdk] TikTok SDK: tracking disabled");
  } else if (!AllInOneTrackingAuthorized()) {
    [config disableTracking];
    NSLog(@"[AllInOneSdk] TikTok SDK: tracking disabled (ATT not authorized)");
  }

  NSLog(@"[AllInOneSdk] TikTok SDK: initializing (appId=%@, tiktokAppId=%@, "
        @"accessTokenSet=%@)",
        appId, tiktokAppId,
        ([accessToken isKindOfClass:[NSString class]] && accessToken.length > 0)
            ? @"YES"
            : @"NO");
  [TikTokBusiness
          initializeSdk:config
      completionHandler:^(BOOL success, NSError *_Nullable error) {
        if (success) {
          NSLog(@"[AllInOneSdk] TikTok SDK: initialize SUCCESS");
          // Auto-fire one hardcoded event right after init.
          TikTokBaseEvent *autoEvent =
              [[TikTokBaseEvent alloc] initWithEventName:kAllInOneTikTokAutoEvent];
          [TikTokBusiness trackTTEvent:autoEvent];
          NSLog(@"[AllInOneSdk] TikTok SDK: auto event sent (%@)",
                kAllInOneTikTokAutoEvent);
        } else {
          NSLog(@"[AllInOneSdk] TikTok SDK: initialize FAILED: %@", error);
        }
      }];
}

- (BOOL)configureTenjinWithDictionary:(NSDictionary *)args {
  if (![args isKindOfClass:[NSDictionary class]]) {
    return NO;
  }
  NSString *sdkKey = args[@"sdkKey"];
  if (![sdkKey isKindOfClass:[NSString class]] || sdkKey.length == 0) {
    NSLog(@"[AllInOneSdk] Tenjin: skipped (missing sdkKey)");
    return NO;
  }

  id debugRaw = args[@"debugLogs"];
  if ([debugRaw isKindOfClass:[NSNumber class]] &&
      [((NSNumber *)debugRaw) boolValue]) {
    [TenjinSDK setLogHandler:^(NSString *message) {
      NSLog(@"[Tenjin] %@", message);
    }];
    [TenjinSDK debugLogs];
    NSLog(@"[AllInOneSdk] Tenjin: debugLogs ON");
  }

  NSLog(@"[AllInOneSdk] Tenjin: initialize keyLength=%lu",
        (unsigned long)sdkKey.length);
  [TenjinSDK initialize:sdkKey];
  NSLog(@"[AllInOneSdk] Tenjin: connect");
  [TenjinSDK connect];
  [[TenjinSDK sharedInstance]
      getAttributionInfo:^(NSDictionary *attributionInfo, NSError *error) {
        if (error != nil) {
          NSLog(@"[AllInOneSdk] Tenjin connect FAILED domain=%@ code=%ld %@",
                error.domain, (long)error.code, error.localizedDescription);
          return;
        }
        NSLog(@"[AllInOneSdk] Tenjin connect OK attribution=%@",
              attributionInfo ?: @{});
      }];
  return YES;
}

- (BOOL)callUsesTrackingData:(NSString *)method {
  return [@[
    @"configureFacebookSdk",
    @"trackFacebookEvent",
    @"flushFacebookEvents",
    @"configureFirebaseSdk",
    @"configureTikTokSdk",
    @"trackTikTokEvent",
    @"flushTikTokEvents",
    @"configureTenjinSdk",
  ] containsObject:method];
}

- (void)handleMethodCall:(FlutterMethodCall *)call
                  result:(FlutterResult)result {
  if ([@"requestTrackingAuthorization" isEqualToString:call.method]) {
    AllInOnePerformAfterTrackingAuthorization(^{
      result(AllInOneTrackingStatusName());
    });
    return;
  }
  if ([self callUsesTrackingData:call.method]) {
    AllInOnePerformAfterTrackingAuthorization(^{
      [self handleMethodCallAfterTrackingAuthorization:call result:result];
    });
    return;
  }
  [self handleMethodCallAfterTrackingAuthorization:call result:result];
}

- (void)handleMethodCallAfterTrackingAuthorization:(FlutterMethodCall *)call
                                            result:(FlutterResult)result {
  if ([@"getPlatformVersion" isEqualToString:call.method]) {
    result([@"iOS "
        stringByAppendingString:[[UIDevice currentDevice] systemVersion]]);
    return;
  }

  if ([@"configureFacebookSdk" isEqualToString:call.method]) {
    if (![call.arguments isKindOfClass:[NSDictionary class]]) {
      result([FlutterError errorWithCode:@"bad_args"
                                 message:@"configureFacebookSdk expects a map"
                                 details:nil]);
      return;
    }

    NSDictionary *args = (NSDictionary *)call.arguments;
    NSString *appId = args[@"applicationId"];
    if (![appId isKindOfClass:[NSString class]] || appId.length == 0) {
      result([FlutterError errorWithCode:@"bad_app_id"
                                 message:@"applicationId is required"
                                 details:nil]);
      return;
    }
    if (![self configureFacebookWithDictionary:args source:@"api_config"]) {
      result([FlutterError errorWithCode:@"facebook_init_failed"
                                 message:@"Facebook SDK could not initialize or queue its probe event"
                                 details:nil]);
      return;
    }
    [[NSUserDefaults standardUserDefaults]
        setObject:args
           forKey:kAllInOneFacebookConfigKey];
    [[NSUserDefaults standardUserDefaults] synchronize];

    result(nil);
    return;
  }

  if ([@"trackFacebookEvent" isEqualToString:call.method]) {
    if (![call.arguments isKindOfClass:[NSDictionary class]]) {
      result([FlutterError errorWithCode:@"bad_args"
                                 message:@"trackFacebookEvent expects a map"
                                 details:nil]);
      return;
    }
    NSDictionary *args = (NSDictionary *)call.arguments;
    NSString *eventName = args[@"eventName"];
    if (![eventName isKindOfClass:[NSString class]] || eventName.length == 0) {
      result([FlutterError errorWithCode:@"bad_args"
                                 message:@"eventName is required"
                                 details:nil]);
      return;
    }
    @try {
      [self trackFacebookEvent:eventName parameters:args[@"parameters"]];
      result(nil);
    } @catch (NSException *exception) {
      NSLog(@"[AllInOneSdk] Facebook trackEvent failed: %@", exception);
      result([FlutterError errorWithCode:@"facebook_event_failed"
                                 message:@"Facebook SDK could not queue the event; call SdkBootstrap.apply first"
                                 details:nil]);
    }
    return;
  }

  if ([@"flushFacebookEvents" isEqualToString:call.method]) {
    @try {
      [[FBSDKAppEvents shared] flush];
      NSLog(@"[AllInOneSdk] Facebook App Events: flush requested");
      result(nil);
    } @catch (NSException *exception) {
      NSLog(@"[AllInOneSdk] Facebook flush failed: %@", exception);
      result([FlutterError errorWithCode:@"facebook_event_failed"
                                 message:@"Facebook SDK could not flush events"
                                 details:nil]);
    }
    return;
  }

  if ([@"configureFirebaseSdk" isEqualToString:call.method]) {
    if (![call.arguments isKindOfClass:[NSDictionary class]]) {
      result([FlutterError errorWithCode:@"bad_args"
                                 message:@"configureFirebaseSdk expects a map"
                                 details:nil]);
      return;
    }
    NSDictionary *args = (NSDictionary *)call.arguments;
    if (![self configureFirebaseWithDictionary:args]) {
      [[NSUserDefaults standardUserDefaults]
          removeObjectForKey:kAllInOneFirebaseConfigKey];
      result([FlutterError
          errorWithCode:@"firebase_init_failed"
                message:@"Firebase API key is missing or not 39 characters"
                details:nil]);
      return;
    }
    [[NSUserDefaults standardUserDefaults]
        setObject:args
           forKey:kAllInOneFirebaseConfigKey];
    [[NSUserDefaults standardUserDefaults] synchronize];
    result(nil);
    return;
  }

  if ([@"trackTikTokEvent" isEqualToString:call.method]) {
    if (![call.arguments isKindOfClass:[NSDictionary class]]) {
      result([FlutterError errorWithCode:@"bad_args"
                                 message:@"trackTikTokEvent expects a map"
                                 details:nil]);
      return;
    }
    NSDictionary *args = (NSDictionary *)call.arguments;
    NSString *eventName = args[@"eventName"];
    if (![eventName isKindOfClass:[NSString class]] || eventName.length == 0) {
      result([FlutterError errorWithCode:@"bad_args"
                                 message:@"eventName is required"
                                 details:nil]);
      return;
    }
    if (![TikTokBusiness isInitialized]) {
      NSLog(@"[AllInOneSdk] TikTok trackEvent: skipped (SDK not initialized) "
            @"event=%@",
            eventName);
      result([FlutterError errorWithCode:@"not_initialized"
                                 message:@"TikTok SDK not initialized"
                                 details:nil]);
      return;
    }
    NSString *eventId = args[@"eventId"];
    NSDictionary *properties = args[@"properties"];
    TikTokBaseEvent *event = nil;
    if ([properties isKindOfClass:[NSDictionary class]] && properties.count > 0) {
      event = [[TikTokBaseEvent alloc]
          initWithEventName:eventName
                 properties:properties
                    eventId:([eventId isKindOfClass:[NSString class]] &&
                             eventId.length > 0)
                                ? eventId
                                : nil];
    } else if ([eventId isKindOfClass:[NSString class]] &&
               eventId.length > 0) {
      event = [[TikTokBaseEvent alloc] initWithEventName:eventName
                                                 eventId:eventId];
    } else {
      event = [[TikTokBaseEvent alloc] initWithEventName:eventName];
    }
    [TikTokBusiness trackTTEvent:event];
    NSLog(@"[AllInOneSdk] TikTok trackEvent: %@ (props=%lu)", eventName,
          (unsigned long)(properties.count));
    result(nil);
    return;
  }

  if ([@"flushTikTokEvents" isEqualToString:call.method]) {
    if ([TikTokBusiness isInitialized]) {
      [TikTokBusiness explicitlyFlush];
      NSLog(@"[AllInOneSdk] TikTok: explicitlyFlush called");
    }
    result(nil);
    return;
  }

  if ([@"configureTikTokSdk" isEqualToString:call.method]) {
    if (![call.arguments isKindOfClass:[NSDictionary class]]) {
      result([FlutterError errorWithCode:@"bad_args"
                                 message:@"configureTikTokSdk expects a map"
                                 details:nil]);
      return;
    }
    NSDictionary *args = (NSDictionary *)call.arguments;
    NSString *appId = args[@"appId"];
    NSString *tiktokAppId = args[@"tiktokAppId"];
    if (![appId isKindOfClass:[NSString class]] || appId.length == 0 ||
        ![tiktokAppId isKindOfClass:[NSString class]] ||
        tiktokAppId.length == 0) {
      result([FlutterError errorWithCode:@"bad_args"
                                 message:@"appId and tiktokAppId are required"
                                 details:nil]);
      return;
    }
    [self configureTikTokWithDictionary:args];
    [[NSUserDefaults standardUserDefaults] setObject:args
                                              forKey:kAllInOneTikTokConfigKey];
    [[NSUserDefaults standardUserDefaults] synchronize];
    result(nil);
    return;
  }

  if ([@"configureTenjinSdk" isEqualToString:call.method]) {
    if (![call.arguments isKindOfClass:[NSDictionary class]]) {
      result([FlutterError errorWithCode:@"bad_args"
                                 message:@"configureTenjinSdk expects a map"
                                 details:nil]);
      return;
    }
    NSDictionary *args = (NSDictionary *)call.arguments;
    if (![self configureTenjinWithDictionary:args]) {
      result([FlutterError errorWithCode:@"tenjin_init_failed"
                                 message:@"Tenjin sdkKey is missing"
                                 details:nil]);
      return;
    }
    [[NSUserDefaults standardUserDefaults] setObject:args
                                              forKey:kAllInOneTenjinConfigKey];
    [[NSUserDefaults standardUserDefaults] synchronize];
    result(nil);
    return;
  }

  result(FlutterMethodNotImplemented);
}

@end
