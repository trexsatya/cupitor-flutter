import 'package:flutter/widgets.dart';
import 'package:pdfrx/pdfrx.dart';
import 'package:webview_flutter/webview_flutter.dart';

import 'page_loading.dart';
import 'tab_media.dart';

/// Run in a tab's page as the tab is hidden: the page lets go of its focused
/// text field. A hidden page keeps the native keyboard focus on Android, so
/// without this, keys typed next would land in a page no longer on screen.
const String kReleasePageFocusJs = '''
(function () {
  try {
    var el = document.activeElement;
    if (el && el !== document.body && el.blur) el.blur();
  } catch (e) {}
})();
''';

/// One page of the main browser and everything that belongs to that page
/// rather than to the screen.
///
/// The screen shows one tab at a time. A tab's own callbacks write only its
/// own fields here; the screen reads the shown tab's fields to draw the
/// address bar, spinner and PDF view.
class BrowserTab {
  BrowserTab({required this.id, this.address = ''});

  /// Stable for the tab's life; keys its page in the widget tree.
  final int id;

  /// Null until the tab's page is first built (a restored tab is built on the
  /// first switch to it). Replaced after a renderer death.
  WebViewController? controller;

  /// The address to show in the address bar for this tab.
  String address;

  /// Last URL that actually finished loading. A rebuild after a renderer death
  /// navigates here, because [address] may hold a half-typed address.
  String? lastLoadedUrl;

  /// Last URL recorded to history.
  String? historyPageUrl;

  /// URL of the last navigation that started; late results for an older one
  /// are discarded against it.
  String lastStartedUrl = '';

  /// URL being navigated away from, whose scroll position is saved.
  String? prevPageUrl;

  // PDF view of this tab.
  String? currentPdfUrl;
  String? extractedPdfHtml;
  bool isTextView = false;
  bool isShowingOurHtml = false;
  bool isExtractingPdf = false;
  final Set<String> handledPdfUrls = {};
  PdfViewerController? pdfViewerController;
  double pdfFitZoom = 0.0;
  int pdfZoomLevel = 0;
  String pdfSelectedText = '';
  int? pendingScrollToPage;
  int? pendingPdfPage;

  /// Android main-frame navigations seen once; a second call for the same URL
  /// is the download listener, which means the WebView can't render it.
  final Set<String> androidPendingUrls = {};

  /// The page's own full-screen view (Android) and the callback that leaves it.
  Widget? androidFullscreenView;
  VoidCallback? hideAndroidFullscreen;

  /// This page's loading state; the toolbar spinner follows the shown tab's.
  final PageLoading loading = PageLoading();

  /// What this page last reported about its media.
  final ValueNotifier<TabMediaState> media =
      ValueNotifier(const TabMediaState.none());

  /// Set for a restored load: nothing may play until the user acts in this
  /// tab.
  bool quietUntilTouched = false;

  void dispose() {
    loading.dispose();
    media.dispose();
  }
}
