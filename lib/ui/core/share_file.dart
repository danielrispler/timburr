import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../data/error_log.dart';

/// Writes [bytes] to a temp file named [name] and opens the share sheet with it.
Future<ShareResult> shareFile(String name, List<int> bytes, String mimeType) async {
  final file = File('${(await getTemporaryDirectory()).path}/$name');
  await file.writeAsBytes(bytes);
  return SharePlus.instance.share(ShareParams(files: [XFile(file.path, mimeType: mimeType)]));
}

/// Runs [job], and says so when it fails; [source] names it in the error log.
Future<void> tryShare(BuildContext context, String source, Future<void> Function() job) async {
  final messenger = ScaffoldMessenger.of(context);
  try {
    await job();
  } catch (e, st) {
    reportError(source, e, st);
    messenger.showSnackBar(SnackBar(content: Text('Could not share: $e')));
  }
}

/// `yyyy-MM-dd`, for file names.
String fileDay(DateTime d) => d.toIso8601String().substring(0, 10);
