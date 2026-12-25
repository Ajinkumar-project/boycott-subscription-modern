import 'package:boycott_subscription/core/storage/preferences_storage.dart';

/// Default scoped-storage folder name inside the device's public Music folder.
const String kDefaultDownloadMusicFolder = 'Boycott Sub';

/// Default relative public MediaStore export directory (`Music/Boycott Sub`).
const String kDefaultDownloadRelativePath = 'Music/Boycott Sub';

/// Storage backend backing the user's configured Download Song Path.
enum DownloadDestinationType {
  mediaStoreDefault('default'),
  customSaf('saf');

  const DownloadDestinationType(this.wireValue);

  final String wireValue;

  static DownloadDestinationType fromWire(String? value) {
    final normalized = value?.trim().toLowerCase();
    if (normalized == customSaf.wireValue) {
      return DownloadDestinationType.customSaf;
    }
    return DownloadDestinationType.mediaStoreDefault;
  }
}

/// Persisted destination configuration for automatic saving of downloaded audio
/// and matching `.lrc` lyrics files.
class DownloadDestination {
  const DownloadDestination({
    required this.type,
    required this.displayPath,
    this.treeUri,
    this.isAccessValid = true,
    this.statusMessage,
  });

  static const DownloadDestination defaultDestination = DownloadDestination(
    type: DownloadDestinationType.mediaStoreDefault,
    displayPath: kDefaultDownloadRelativePath,
    isAccessValid: true,
  );

  final DownloadDestinationType type;
  final String displayPath;
  final String? treeUri;
  final bool isAccessValid;
  final String? statusMessage;

  bool get isDefault => type == DownloadDestinationType.mediaStoreDefault;

  bool get isCustomSaf =>
      type == DownloadDestinationType.customSaf &&
      treeUri != null &&
      treeUri!.trim().isNotEmpty;

  String get formattedLabel {
    final trimmed = displayPath.trim();
    if (trimmed.isEmpty) {
      return kDefaultDownloadRelativePath;
    }
    return isDefault ? '$trimmed (default)' : trimmed;
  }

  DownloadDestination copyWith({
    DownloadDestinationType? type,
    String? displayPath,
    String? treeUri,
    bool clearTreeUri = false,
    bool? isAccessValid,
    String? statusMessage,
    bool clearStatusMessage = false,
  }) {
    return DownloadDestination(
      type: type ?? this.type,
      displayPath: displayPath ?? this.displayPath,
      treeUri: clearTreeUri ? null : (treeUri ?? this.treeUri),
      isAccessValid: isAccessValid ?? this.isAccessValid,
      statusMessage: clearStatusMessage
          ? null
          : (statusMessage ?? this.statusMessage),
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is DownloadDestination &&
        other.type == type &&
        other.displayPath == displayPath &&
        other.treeUri == treeUri &&
        other.isAccessValid == isAccessValid &&
        other.statusMessage == statusMessage;
  }

  @override
  int get hashCode =>
      Object.hash(type, displayPath, treeUri, isAccessValid, statusMessage);
}

/// Persists and restores the configured [DownloadDestination] in the existing
/// non-sensitive [PreferencesStorage] (Hive `settings` box).
abstract final class DownloadDestinationStore {
  static const String keyType = 'download_destination_type';
  static const String keyTreeUri = 'download_destination_uri';
  static const String keyDisplayPath = 'download_destination_label';

  static DownloadDestination read(PreferencesStorage? storage) {
    if (storage == null) {
      return DownloadDestination.defaultDestination;
    }
    final type = DownloadDestinationType.fromWire(storage.readString(keyType));
    if (type != DownloadDestinationType.customSaf) {
      return DownloadDestination.defaultDestination;
    }
    final treeUri = storage.readString(keyTreeUri)?.trim();
    if (treeUri == null || treeUri.isEmpty) {
      return DownloadDestination.defaultDestination;
    }
    final label = storage.readString(keyDisplayPath)?.trim();
    return DownloadDestination(
      type: DownloadDestinationType.customSaf,
      treeUri: treeUri,
      displayPath: (label != null && label.isNotEmpty)
          ? label
          : 'Selected folder',
      isAccessValid: true,
    );
  }

  static Future<void> save(
    PreferencesStorage? storage,
    DownloadDestination destination,
  ) async {
    if (storage == null) {
      return;
    }
    if (!destination.isCustomSaf) {
      await resetToDefault(storage);
      return;
    }
    await storage.writeString(
      keyType,
      DownloadDestinationType.customSaf.wireValue,
    );
    await storage.writeString(keyTreeUri, destination.treeUri!.trim());
    await storage.writeString(
      keyDisplayPath,
      destination.displayPath.trim().isNotEmpty
          ? destination.displayPath.trim()
          : 'Selected folder',
    );
  }

  static Future<void> resetToDefault(PreferencesStorage? storage) async {
    if (storage == null) {
      return;
    }
    await storage.writeString(
      keyType,
      DownloadDestinationType.mediaStoreDefault.wireValue,
    );
    await storage.remove(keyTreeUri);
    await storage.remove(keyDisplayPath);
  }
}
