/// Typed wrapper around a successful HTTP response from the Django backend.
class ApiResponse<T> {
  const ApiResponse({
    required this.data,
    required this.statusCode,
    this.headers = const <String, List<String>>{},
  });

  final T data;
  final int statusCode;
  final Map<String, List<String>> headers;
}

/// Reusable paginated response model supporting the backend's documented
/// pagination patterns (`results` with `page`/`page_size`/`total`, or
/// domain-specific list keys such as `songs`).
class PaginatedResponse<T> {
  const PaginatedResponse({
    required this.items,
    this.page,
    this.pageSize,
    this.total,
    this.query,
    this.rawMetadata = const <String, dynamic>{},
  });

  final List<T> items;
  final int? page;
  final int? pageSize;
  final int? total;
  final String? query;
  final Map<String, dynamic> rawMetadata;

  bool get hasMore {
    final currentPage = page;
    final currentPageSize = pageSize;
    final totalCount = total;
    if (currentPage == null || totalCount == null) {
      return false;
    }
    if (currentPageSize != null && currentPageSize > 0) {
      return currentPage * currentPageSize < totalCount;
    }
    return items.length < totalCount;
  }

  /// Parses a paginated payload without assuming a single fixed key or wrapper.
  factory PaginatedResponse.fromJson(
    Map<String, dynamic> json,
    T Function(Map<String, dynamic> itemJson) itemFromJson, {
    String itemsKey = 'results',
    bool oneIndexedPage = true,
  }) {
    final rawList = json[itemsKey];
    final items = <T>[];
    if (rawList is List) {
      for (final entry in rawList) {
        if (entry is Map) {
          items.add(itemFromJson(Map<String, dynamic>.from(entry)));
        }
      }
    }

    final metadata = Map<String, dynamic>.from(json)..remove(itemsKey);

    final parsedPage = _asInt(json['page']);
    final normalizedPage = parsedPage == null
        ? null
        : (oneIndexedPage ? parsedPage : parsedPage + 1);

    return PaginatedResponse<T>(
      items: List<T>.unmodifiable(items),
      page: normalizedPage,
      pageSize: _asInt(json['page_size']),
      total: _asInt(json['total']),
      query: json['query']?.toString(),
      rawMetadata: Map<String, dynamic>.unmodifiable(metadata),
    );
  }

  static int? _asInt(Object? value) {
    if (value is int) return value;
    if (value is num) return value.toInt();
    if (value is String) return int.tryParse(value.trim());
    return null;
  }
}
