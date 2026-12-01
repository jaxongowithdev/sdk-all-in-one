/// Tenjin SDK key supplied by the host app / API.
///
/// Flutter forwards [sdkKey] to native. iOS calls `TenjinSDK.initialize`
/// and `connect`. The value is cached and applied again on the next launch.
class TenjinSdkConfig {
  const TenjinSdkConfig({
    required this.sdkKey,
    this.debugLogs,
  });

  /// Tenjin SDK key from the Tenjin dashboard.
  final String sdkKey;

  /// When true, native turns on Tenjin's own debug logs in addition to the
  /// connect result line.
  final bool? debugLogs;

  factory TenjinSdkConfig.fromApiMap(Map<Object?, Object?> map) {
    bool? parseBool(Object? raw) {
      if (raw is bool) return raw;
      if (raw is num) return raw != 0;
      if (raw is String) {
        final v = raw.trim().toLowerCase();
        if (v == 'true' || v == '1') return true;
        if (v == 'false' || v == '0') return false;
      }
      return null;
    }

    final sdkKey = map['sdkKey'] ?? map['apiKey'] ?? map['apiToken'];
    if (sdkKey is! String || sdkKey.trim().isEmpty) {
      throw ArgumentError(
        'Tenjin config requires sdkKey (or apiKey / apiToken)',
      );
    }

    return TenjinSdkConfig(
      sdkKey: sdkKey.trim(),
      debugLogs: parseBool(map['debugLogs']),
    );
  }

  static TenjinSdkConfig? tryFromApiMap(Map<Object?, Object?>? map) {
    if (map == null || map.isEmpty) return null;
    try {
      return TenjinSdkConfig.fromApiMap(map);
    } catch (_) {
      return null;
    }
  }

  Map<String, Object?> toChannelMap() => {
        'sdkKey': sdkKey,
        if (debugLogs != null) 'debugLogs': debugLogs,
      };
}
