import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:package_info_plus/package_info_plus.dart';

const appDisplayName = '栖弦·zero';
const fallbackAppVersion = '1.0.0';

final packageInfoProvider = FutureProvider<PackageInfo>((ref) {
  return PackageInfo.fromPlatform();
});

final appVersionProvider = Provider<String>((ref) {
  return ref
      .watch(packageInfoProvider)
      .maybeWhen(
        data: (info) {
          final value = info.version.trim();
          return value.isEmpty ? fallbackAppVersion : value;
        },
        orElse: () => fallbackAppVersion,
      );
});

/// Kept as the public display label; the version is shown separately in UI.
final appVersionLabelProvider = Provider<String>((ref) => appDisplayName);
