import 'package:boycott_subscription/core/platform/platform_capabilities.dart';
import 'package:dio/browser.dart';
import 'package:dio/dio.dart';

HttpClientAdapter? createAdapter(PlatformCapabilities capabilities) {
  if (!capabilities.isWeb) {
    return null;
  }
  return BrowserHttpClientAdapter(withCredentials: true);
}
