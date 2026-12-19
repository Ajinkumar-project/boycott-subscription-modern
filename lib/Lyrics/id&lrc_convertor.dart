class LyricLine {
  final Duration timestamp;
  final String text;

  LyricLine({required this.timestamp, required this.text});
}

List<LyricLine> parseLRC(String lrc) {
  final lines = lrc.split('\n');
  List<LyricLine> result = [];

  for (var line in lines) {
    line = line.trim();
    if (line.isEmpty) continue;

    // Match [mm:ss.xx] or [mm:ss.xxx]
    final match = RegExp(
      r'\[(\d{2}):(\d{2})\.(\d{2,3})\](.*)',
    ).firstMatch(line);
    if (match != null) {
      final minutes = int.parse(match.group(1)!);
      final seconds = int.parse(match.group(2)!);
      final millisPart = match.group(3)!;
      int milliseconds;

      // Convert 2 or 3 digit fractions to milliseconds
      if (millisPart.length == 2) {
        milliseconds = int.parse(millisPart) * 10;
      } else {
        milliseconds = int.parse(millisPart);
      }

      final text = match.group(4)!.trim();

      result.add(
        LyricLine(
          timestamp: Duration(
            minutes: minutes,
            seconds: seconds,
            milliseconds: milliseconds,
          ),
          text: text,
        ),
      );
    }
  }

  return result;
}
