import 'dart:io';

import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

/// Writes [bytes] to a temp file named [name] and opens the share sheet with it.
Future<ShareResult> shareFile(String name, List<int> bytes, String mimeType) async {
  final file = File('${(await getTemporaryDirectory()).path}/$name');
  await file.writeAsBytes(bytes);
  return SharePlus.instance.share(ShareParams(files: [XFile(file.path, mimeType: mimeType)]));
}

/// `yyyy-MM-dd`, for file names.
String fileDay(DateTime d) => d.toIso8601String().substring(0, 10);
