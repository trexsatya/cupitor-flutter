/// Pages on accounts.google.com that start or continue a Google account
/// sign-in. Other pages on that host (cookie checks, account lists, the
/// sign-in client script) are not part of the visible flow.
const _signInPaths = <String>[
  '/o/oauth2/auth',
  '/o/oauth2/v2/auth',
  '/signin/oauth',
  '/v3/signin/',
  '/servicelogin',
  '/accountchooser',
  '/gsi/select',
];

/// True for a main-frame load of Google's account sign-in.
bool isGoogleSignInStart(String url) {
  final uri = Uri.tryParse(url);
  if (uri == null || !uri.hasScheme) return false;
  if (uri.scheme != 'https' || uri.host.toLowerCase() != 'accounts.google.com') {
    return false;
  }
  // prompt=none is a silent check that shows nothing to the user.
  if (uri.queryParameters['prompt'] == 'none') return false;
  final path = uri.path.toLowerCase();
  return _signInPaths.any(path.startsWith);
}

/// Hosts Google's sign-in may pass through: google.com and youtube.com and
/// their subdomains, and country domains such as accounts.google.co.in.
bool isGoogleAccountHost(String host) =>
    host == 'google.com' || host.endsWith('.google.com') ||
    host == 'youtube.com' || host.endsWith('.youtube.com') ||
    RegExp(r'^(?:[a-z0-9-]+\.)*google\.(?:com?\.)?[a-z]{2}$').hasMatch(host);

/// What the browser views remember about the hand-off of Google sign-in to
/// Cupitor Browser. A view is told apart by any object, e.g. its controller.
class GoogleSignInHandoff {
  /// True while the question is on screen; only one at a time.
  bool asking = false;

  final Map<Object, String> _continuing = {};
  Object? _pending;

  /// Whether this request should ask the user. Leaving the site that began
  /// the sign-in ends the "continue here" answer; Google's own account pages
  /// on the way (YouTube, country domains) do not.
  bool shouldAsk(Object view, String url) {
    final host = Uri.tryParse(url)?.host.toLowerCase() ?? '';
    final site = _continuing[view];
    if (site != null && host != site && !isGoogleAccountHost(host)) {
      _continuing.remove(view);
    }
    return isGoogleSignInStart(url) && !_continuing.containsKey(view);
  }

  /// The user chose to carry on in this view, on the site [siteUrl].
  void continueHere(Object view, String? siteUrl) {
    _continuing[view] = Uri.tryParse(siteUrl ?? '')?.host.toLowerCase() ?? '';
  }

  /// The user sent the sign-in to Cupitor Browser; [view] reloads when it closes.
  void sentAway(Object view) => _pending = view;

  /// The view waiting for Cupitor Browser, if any. Handed out once.
  Object? takePending() {
    final view = _pending;
    _pending = null;
    return view;
  }

  void forget(Object view) {
    _continuing.remove(view);
    if (identical(_pending, view)) _pending = null;
  }
}
