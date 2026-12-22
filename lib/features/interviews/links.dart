/// Opens web and meeting links (Google Meet, Zoom, Teams, a job page) outside
/// the app: on the phone through a small Android bridge, in the Chrome
/// preview in a new tab.
library;

import 'package:flutter/foundation.dart' show debugPrint, kIsWeb;
import 'package:flutter/services.dart';

import 'links_stub.dart' if (dart.library.js_interop) 'links_web.dart' as browser;

const _channel = MethodChannel('com.ojastrack.app/links');

/// A link as typed, made openable: "meet.google.com/abc" gets https://.
/// Null when there is nothing that looks like a web address.
String? normalizeLink(String? raw) {
  final t = raw?.trim() ?? '';
  if (t.isEmpty || t.contains(' ')) return null;
  final withScheme = RegExp(r'^https?://', caseSensitive: false).hasMatch(t) ? t : 'https://$t';
  final uri = Uri.tryParse(withScheme);
  if (uri == null || uri.host.isEmpty || !uri.host.contains('.')) return null;
  return withScheme;
}

/// Opens [url] in the app that handles it, or the browser. False when it
/// can't: no app for it, or a build without the bridge.
Future<bool> openExternalLink(String url) async {
  final link = normalizeLink(url);
  if (link == null) return false;
  if (kIsWeb) return browser.openInNewTab(link);
  try {
    return await _channel.invokeMethod<bool>('open', {'url': link}) ?? false;
  } on MissingPluginException {
    return false;
  } on PlatformException catch (e) {
    debugPrint('Could not open a link: $e');
    return false;
  }
}
