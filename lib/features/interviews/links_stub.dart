/// Away from the browser there is no tab to open: the phone opens links
/// through its own bridge (see links.dart).
library;

/// Always false here.
Future<bool> openInNewTab(String url) async => false;
