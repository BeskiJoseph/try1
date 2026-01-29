import 'package:flutter/foundation.dart';
import '../services/media_upload_service.dart';

class ProxyHelper {
  /// Rewrites a URL to go through our backend proxy if needed.
  /// 
  /// On Android, R2 SSL certificates are often untrusted by emulators/older devices.
  /// We solve this by "tunneling" the image through our trusted backend.
  static String getUrl(String originalUrl) {
    if (originalUrl.isEmpty) return '';

    // Production recommendation: use a proper public R2 domain with valid TLS
    // so you can return originalUrl directly.
    //
    // If you still need to proxy media (debug/emulator TLS issues), enable it via:
    // --dart-define=USE_MEDIA_PROXY=true
    const bool useProxy = bool.fromEnvironment('USE_MEDIA_PROXY', defaultValue: false);
    if (!useProxy) return originalUrl;

    if (kDebugMode) {
      debugPrint('Proxying media URL through backend');
    }

    final encoded = Uri.encodeComponent(originalUrl);
    return '${MediaUploadService.baseUrl}/api/proxy?url=$encoded';
  }
}
