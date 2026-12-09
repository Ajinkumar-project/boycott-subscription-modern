import 'dart:io';

Future<bool?> isTrackDownloadedLocally(String title) async {
  final dir = Directory('/storage/emulated/0/Download');
  if (!dir.existsSync()) {
    return null;
  }
  final direxists = dir.listSync().any((e) => e.path.endsWith('Boycott Music'));
  if (direxists == true) {
    final musicDir = Directory('/storage/emulated/0/Download/Boycott Music');
    return musicDir.listSync().any((e) => e.path.endsWith('$title.m4a'));
  }
  return null;
}
