#import <Flutter/Flutter.h>

@interface AllInOneSdkPlugin : NSObject <FlutterPlugin>

/// Presents the App Tracking Transparency alert once the app is active.
/// Safe to call more than once; later calls wait on the same prompt.
+ (void)requestTrackingAuthorizationWhenActive;

@end
