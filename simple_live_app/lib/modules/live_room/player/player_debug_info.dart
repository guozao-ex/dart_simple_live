class PlayerDebugInfo {
  static const String unknown = "未知";

  static String formatBitrate(num? bitsPerSecond) {
    if (bitsPerSecond == null || bitsPerSecond <= 0) {
      return unknown;
    }
    if (bitsPerSecond >= 1000000) {
      return "${_trim(bitsPerSecond / 1000000)} Mbps";
    }
    if (bitsPerSecond >= 1000) {
      return "${_trim(bitsPerSecond / 1000)} kbps";
    }
    return "${bitsPerSecond.round()} bps";
  }

  static String formatFps(double? fps) {
    if (fps == null || fps <= 0) {
      return unknown;
    }
    return _trim(fps);
  }

  static String formatSampleRate(int? hz) {
    if (hz == null || hz <= 0) {
      return unknown;
    }
    if (hz % 1000 == 0) {
      return "${hz ~/ 1000} kHz";
    }
    return "$hz Hz";
  }

  static String formatChannels(int? count, String? layout) {
    final text = layout?.trim() ?? "";
    if (count == null || count <= 0) {
      return text.isEmpty ? unknown : text;
    }
    return text.isEmpty ? "$count 声道" : "$count 声道（$text）";
  }

  static String formatResolution(int? width, int? height) {
    if (width == null || height == null || width <= 0 || height <= 0) {
      return unknown;
    }
    return "${width}x$height";
  }

  static String formatDecoder(String? decoder, String? hwPixelFormat) {
    final desc = decoder?.trim() ?? "";
    final hw = hwPixelFormat?.trim() ?? "";
    if (desc.isNotEmpty) {
      return hw.isEmpty ? desc : "$desc（硬解 $hw）";
    }
    return hw.isEmpty ? unknown : "硬解（$hw）";
  }

  static String streamFormat(String? url) {
    final uri = Uri.tryParse(url ?? "");
    if (uri == null) {
      return unknown;
    }
    final path = uri.path.toLowerCase();
    if (path.contains(".m3u8")) {
      return "HLS";
    }
    if (path.contains(".flv")) {
      return "FLV";
    }
    return unknown;
  }

  /// 只保留主机与脱敏路径；查询参数全部丢弃。
  static String summarizeStreamUrl(String? url, {bool localRelay = false}) {
    final uri = Uri.tryParse(url ?? "");
    if (uri == null || uri.host.isEmpty) {
      return unknown;
    }
    final port = uri.hasPort ? ":${uri.port}" : "";
    final rawPath = uri.path.isEmpty ? "/" : uri.path;
    final segments = rawPath.split("/").map(_sanitizeSegment).join("/");
    final path = segments.length > 96
        ? "${segments.substring(0, 93)}..."
        : segments;
    return "${uri.host}$port$path${localRelay ? "（本机续流）" : ""}";
  }

  static String _sanitizeSegment(String segment) {
    if (segment.length >= 24 &&
        RegExp(r"^[A-Za-z0-9_\-~.%]+$").hasMatch(segment)) {
      return "***";
    }
    return segment;
  }

  static String _trim(num value) {
    var text = value.toStringAsFixed(2);
    while (text.contains(".") && text.endsWith("0")) {
      text = text.substring(0, text.length - 1);
    }
    if (text.endsWith(".")) {
      text = text.substring(0, text.length - 1);
    }
    return text;
  }
}
