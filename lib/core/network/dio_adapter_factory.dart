import 'package:boycott_subscription/core/platform/platform_capabilities.dart';
import 'package:dio/dio.dart';

import 'dio_adapter_factory_stub.dart'
    if (dart.library.js_interop) 'dio_adapter_factory_web.dart'
    as impl;

/// Creates a platform-configured [HttpClientAdapter] when required (for example
/// Web `BrowserHttpClientAdapter(withCredentials: true)`), or returns `null` to
/// retain Dio's default native adapter.
HttpClientAdapter? createPlatformHttpClientAdapter(
  PlatformCapabilities capabilities,
) {
  return impl.createAdapter(capabilities);
}
