/// Opens links in a new tab in the Chrome preview.
library;

import 'dart:js_interop';
import 'dart:js_interop_unsafe';

/// Opens [url] in a new browser tab. The page opened gets no handle back
/// to the app's tab, so it cannot send the app somewhere else.
Future<bool> openInNewTab(String url) async {
  globalContext.callMethod('open'.toJS, url.toJS, '_blank'.toJS, 'noopener,noreferrer'.toJS);
  return true;
}
