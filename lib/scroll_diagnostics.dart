/// In-page probe for diagnosing "this won't scroll" reports.
///
/// The probe answers, in order, the three questions that separate a host
/// (Flutter / platform-view) problem from a page (CSS / JS) problem:
///
///  1. Does the page receive the touch at all? If no `DOWN` line appears when
///     you drag, the WebView never got the gesture — that is host-side, and
///     nothing in the page can be at fault.
///  2. Is page JavaScript cancelling the scroll? The probe listens on
///     `document` in the capture phase (before page handlers) and on `window`
///     in the bubble phase (after them), so a `defaultPrevented` that flips
///     between the two pins the blame on a page handler.
///  3. Is CSS/layout the reason? It walks the ancestor chain under the finger
///     reporting `overflow-y`, `position`, `touch-action`, `pointer-events`
///     and `scrollHeight/clientHeight`, and flags any full-viewport
///     fixed/sticky element sitting on top of the touch point.
///
/// Every drag also reports the page-wide state (pinch-zoom scale, the zoomed
/// view's position, page scroll position, fullscreen, open pop-ups), which way
/// the finger moved, and whether the box was already at that end. Changes to
/// zoom, fullscreen, pop-ups and the page's inline style are logged as
/// `EVENT` lines, so a stuck drag can be matched to what happened before it.
///
/// Every listener is registered `passive: true`, so the probe can never
/// itself change whether the page scrolls. Output goes to `SnippetLogChannel`
/// at level `scroll`, i.e. into the existing "View snippet logs" screen.
library;

import 'dart:convert';

/// Log level the probe posts under, so the log viewer groups its output.
const String kScrollDiagLogLevel = 'scroll';

/// JS that calls the probe's one-shot snapshot. Safe if the probe is absent.
const String scrollDiagSnapshotJs =
    'window.__cupScrollDiag && window.__cupScrollDiag.snapshot();';

/// Installs the probe (idempotent) and sets its enabled flag.
///
/// [tag] labels the WebView the output came from (`main`, `dialog1`), since
/// both report into the same log.
String scrollDiagnosticsJs({required bool enabled, required String tag}) {
  return '$_installer\n'
      'if (window.__cupScrollDiag) {\n'
      '  window.__cupScrollDiag.tag = ${jsonEncode(tag)};\n'
      '  window.__cupScrollDiag.setEnabled(${enabled ? 'true' : 'false'});\n'
      '}\n';
}

const String _installer = r'''
(function () {
  if (window.__cupScrollDiag) return;
  var S = window.__cupScrollDiag = { on: false, tag: '?', seq: 0, last: null };

  function post(msg) {
    try { SnippetLogChannel.postMessage('scroll|[' + S.tag + '] ' + msg); } catch (e) {}
  }
  S.post = post;

  function desc(el) {
    if (!el) return '(none)';
    if (el === document.documentElement) return 'html';
    if (el === document.body) return 'body';
    var s = el.tagName ? el.tagName.toLowerCase() : '?';
    if (el.id) s += '#' + el.id;
    var c = (typeof el.className === 'string') ? el.className.trim() : '';
    if (c) s += '.' + c.split(/\s+/).slice(0, 3).join('.');
    return s;
  }

  // CSS overflow propagation: the viewport takes its overflow from <html>,
  // unless html computes to `visible`, in which case it is taken from <body>
  // instead. So the usual modal lock — `body { overflow: hidden }` with html
  // left alone — makes the whole document unscrollable even though html still
  // computes to `visible`. Reading html's own value would report the document
  // as scrollable when the user cannot scroll it at all.
  function viewportOverflowY() {
    try {
      var hy = getComputedStyle(document.documentElement).overflowY;
      if (hy !== 'visible') return hy;
      var b = document.body;
      return b ? getComputedStyle(b).overflowY : 'visible';
    } catch (e) { return 'visible'; }
  }
  S.viewportOverflowY = viewportOverflowY;

  // "Can a drag here actually move this box right now?" — needs both an
  // overflow that allows scrolling AND content taller than the box.
  function scrollableY(el) {
    try {
      var de = document.documentElement;
      if (el === de || el === document.body || el === document.scrollingElement) {
        // These all drive the one viewport scroller.
        var vy = viewportOverflowY();
        if (vy === 'hidden' || vy === 'clip') return false;
        var se = document.scrollingElement || de;
        return se.scrollHeight > se.clientHeight + 1;
      }
      var oy = getComputedStyle(el).overflowY;
      return (oy === 'auto' || oy === 'scroll' || oy === 'overlay')
        && el.scrollHeight > el.clientHeight + 1;
    } catch (e) { return false; }
  }
  S.scrollableY = scrollableY;

  // All the way up: app UIs (ChatGPT's thread, say) nest the text well over a
  // dozen levels below the box that actually scrolls.
  function nearestScrollable(el) {
    while (el) {
      if (scrollableY(el)) return el;
      el = el.parentElement;
    }
    return null;
  }

  function chain(el) {
    var out = [], n = 0;
    while (el && n++ < 12) {
      var cs;
      try { cs = getComputedStyle(el); } catch (e) { break; }
      out.push(desc(el)
        + ' {oy:' + cs.overflowY
        + ' pos:' + cs.position
        + ' ta:' + (cs.touchAction || '-')
        + ' pe:' + cs.pointerEvents
        + ' sh/ch:' + el.scrollHeight + '/' + el.clientHeight
        + (scrollableY(el) ? ' SCROLLABLE' : '') + '}');
      el = el.parentElement;
    }
    return out.join('\n       -> ');
  }
  S.chain = chain;

  // A full-viewport fixed/sticky element on top of the touch point that
  // cannot itself scroll is the classic invisible backdrop eating the drag.
  function coverAt(x, y) {
    var el = document.elementFromPoint(x, y), n = 0;
    while (el && n++ < 12) {
      var cs;
      try { cs = getComputedStyle(el); } catch (e) { break; }
      if (cs.position === 'fixed' || cs.position === 'sticky') {
        var r = el.getBoundingClientRect();
        if (r.width >= innerWidth * 0.9 && r.height >= innerHeight * 0.9) {
          return desc(el) + ' (' + cs.position + ', '
            + Math.round(r.width) + 'x' + Math.round(r.height)
            + ', scrollable=' + scrollableY(el) + ')';
        }
      }
      el = el.parentElement;
    }
    return null;
  }

  S.snapshot = function () {
    try {
      var pt = S.last
        || { x: Math.round(innerWidth / 2), y: Math.round(innerHeight / 2) };
      var de = document.documentElement, b = document.body;
      var dcs = getComputedStyle(de), bcs = b ? getComputedStyle(b) : null;
      var se = document.scrollingElement || de;
      var vv = window.visualViewport;
      var at = document.elementFromPoint(pt.x, pt.y);
      var lines = [
        '--- snapshot at (' + pt.x + ',' + pt.y + ')'
          + (S.last ? ' [last touch]' : ' [viewport centre]'),
        'url   ' + String(location.href).slice(0, 140),
        'html  oy:' + dcs.overflowY
          + ' inline:' + (de.style.overflow || de.style.overflowY || '-')
          + ' transform:' + dcs.transform
          + ' zoom:' + (dcs.zoom || '-'),
        'body  oy:' + (bcs ? bcs.overflowY : '-')
          + ' inline:' + (b ? (b.style.overflow || b.style.overflowY || '-') : '-')
          + ' pos:' + (bcs ? bcs.position : '-')
          + ' height:' + (bcs ? bcs.height : '-'),
        'root  ' + desc(se) + ' scrollTop:' + se.scrollTop
          + ' sh/ch:' + se.scrollHeight + '/' + se.clientHeight
          + (scrollableY(se) ? ' SCROLLABLE' : ' NOT-SCROLLABLE'),
        'vpoy  ' + viewportOverflowY()
          + (scrollableY(se) ? '' : ' — DOCUMENT SCROLL LOCKED'),
        'view  layout:' + de.clientWidth + 'x' + de.clientHeight
          + ' inner:' + innerWidth + 'x' + innerHeight
          + (vv ? ' visual:' + Math.round(vv.width) + 'x' + Math.round(vv.height)
                  + ' scale:' + vv.scale.toFixed(4) : ''),
      ];
      // The layout viewport is what fixed-position boxes and the compositor's
      // hit-testing use. When the page is zoomed out these diverge, and a page
      // that sizes a floating panel from innerWidth/innerHeight builds it
      // bigger than the box it is actually positioned in.
      if (vv && Math.abs(vv.scale - 1) > 0.01) {
        lines.push('!! PAGE SCALE ' + vv.scale.toFixed(4)
          + ' — layout viewport is ' + de.clientWidth + 'x' + de.clientHeight
          + ' but window.inner* reports ' + innerWidth + 'x' + innerHeight
          + '; anything sized from innerWidth/innerHeight overflows the box'
          + ' fixed elements are laid out in. Suspect this first.');
      }
      var cov = coverAt(pt.x, pt.y);
      if (cov) lines.push('COVERED BY ' + cov);
      var sc = nearestScrollable(at);
      lines.push('nearest scrollable under point: ' + (sc ? desc(sc) : 'NONE'));
      lines.push('chain: ' + chain(at));
      post(lines.join('\n  '));
    } catch (e) { post('snapshot failed: ' + e); }
  };

  var g = null;

  // The page-wide state that can leave scrolling stuck after a pinch zoom,
  // fullscreen or a pop-up: printed with every drag, so a "did not move"
  // can be read against it.
  function modals() {
    var out = [];
    try {
      var open = document.querySelectorAll('dialog[open]');
      for (var i = 0; i < open.length; i++) {
        var modal = false;
        try { modal = open[i].matches(':modal'); } catch (e) {}
        out.push(desc(open[i]) + (modal ? '(modal)' : ''));
      }
    } catch (e) {}
    return out.length ? out.join(',') : '-';
  }
  function state() {
    var se = document.scrollingElement || document.documentElement;
    var vv = window.visualViewport;
    var fs = document.fullscreenElement || document.webkitFullscreenElement;
    return 'state scale:' + (vv ? vv.scale.toFixed(3) : '?')
      + ' visualAt:(' + (vv ? Math.round(vv.offsetLeft) + ',' + Math.round(vv.offsetTop) : '?') + ')'
      + ' pageAt:(' + Math.round(se.scrollLeft) + ',' + Math.round(se.scrollTop) + ')'
      + ' of ' + se.scrollWidth + 'x' + se.scrollHeight
      + ' view:' + se.clientWidth + 'x' + se.clientHeight
      + ' pageOverflow:' + viewportOverflowY()
      + ' fullscreen:' + (fs ? desc(fs) : '-')
      + ' dialogs:' + modals();
  }
  S.state = state;
  function vvAt() {
    var vv = window.visualViewport;
    return vv ? { s: vv.scale, x: vv.offsetLeft, y: vv.offsetTop } : null;
  }
  function pos(el) { return el ? { x: el.scrollLeft, y: el.scrollTop } : null; }
  function moved(a, b) {
    return !!(a && b && (Math.abs(a.x - b.x) >= 1 || Math.abs(a.y - b.y) >= 1));
  }
  function horizontal(el) {
    try {
      if (el === document.body || el === document.documentElement) return false;
      var ox = getComputedStyle(el).overflowX;
      return (ox === 'auto' || ox === 'scroll' || ox === 'overlay')
        && el.scrollWidth > el.clientWidth + 1;
    } catch (e) { return false; }
  }

  document.addEventListener('touchstart', function (e) {
    if (!S.on) return;
    try {
      var t = (e.touches && e.touches[0]) || {};
      var x = Math.round(t.clientX || 0), y = Math.round(t.clientY || 0);
      S.last = { x: x, y: y };
      var el = document.elementFromPoint(x, y);
      var se = document.scrollingElement || document.documentElement;
      var sc = nearestScrollable(el);
      // A box that only scrolls sideways (a zoomed word map that fits top to
      // bottom) is invisible to nearestScrollable, which looks up and down.
      var sx = el;
      while (sx && !horizontal(sx)) sx = sx.parentElement;
      g = {
        id: ++S.seq, el: el, x0: x, y0: y, tid: t.identifier,
        root0: pos(se), sc: sc, sc0: pos(sc), sx: sx, sx0: pos(sx), vv0: vvAt(),
        moves: 0, dx: 0, dy: 0, lastX: x, lastY: y, fingers: e.touches ? e.touches.length : 1,
        prevented: false, cancelable: null,
      };
      // touch id + finger count: a second DOWN for the same id with no UP in
      // between means the host delivered the press twice.
      post('DOWN #' + g.id + ' at (' + x + ',' + y + ') on ' + desc(el)
        + ' touch:' + t.identifier + ' fingers:' + g.fingers
        + ' nearestScrollable:' + (sc ? desc(sc) : 'NONE')
        + (sx && sx !== sc ? ' sideways:' + desc(sx) : '')
        + '\n  ' + state());
    } catch (err) { post('touchstart probe failed: ' + err); }
  }, { capture: true, passive: true });

  // Capture phase on document: runs BEFORE page handlers.
  document.addEventListener('touchmove', function (e) {
    if (!S.on || !g) return;
    if (g.cancelable === null) g.cancelable = e.cancelable;
  }, { capture: true, passive: true });

  // Bubble phase on window: runs AFTER page handlers, so defaultPrevented
  // here means a page handler cancelled the scroll.
  window.addEventListener('touchmove', function (e) {
    if (!S.on || !g) return;
    g.moves++;
    var t = (e.touches && e.touches[0]) || {};
    if (e.touches && e.touches.length > g.fingers) g.fingers = e.touches.length;
    g.lastX = t.clientX || 0;
    g.lastY = t.clientY || 0;
    g.dx = Math.max(g.dx, Math.abs(g.lastX - g.x0));
    g.dy = Math.max(g.dy, Math.abs(g.lastY - g.y0));
    if (e.defaultPrevented) g.prevented = true;
  }, { capture: false, passive: true });

  // Was the box already at the end the drag pushes towards? A finger moving
  // down scrolls content up, so it can only move a box that is not at its top.
  function atEdge(el, at, dirX, dirY) {
    if (!el || !at) return '';
    var maxX = el.scrollWidth - el.clientWidth, maxY = el.scrollHeight - el.clientHeight;
    if (Math.abs(dirY) >= Math.abs(dirX)) {
      if (dirY > 0 && at.y <= 0) return 'already at the top';
      if (dirY < 0 && at.y >= maxY - 1) return 'already at the bottom';
    } else {
      if (dirX > 0 && at.x <= 0) return 'already at the left end';
      if (dirX < 0 && at.x >= maxX - 1) return 'already at the right end';
    }
    return '';
  }

  function end() {
    if (!g) return;
    if (!S.on) { g = null; return; }
    try {
      var se = document.scrollingElement || document.documentElement;
      var rootMoved = moved(g.root0, pos(se));
      var scMoved = moved(g.sc0, pos(g.sc));
      var sxMoved = moved(g.sx0, pos(g.sx));
      var vv1 = vvAt();
      var zoomed = !!(g.vv0 && vv1 && Math.abs(g.vv0.s - vv1.s) > 0.001);
      var vvPanned = !zoomed && moved(g.vv0, vv1);
      var dirX = g.lastX - g.x0, dirY = g.lastY - g.y0;
      var way = Math.abs(dirY) >= Math.abs(dirX)
        ? (dirY > 0 ? 'down' : 'up') : (dirX > 0 ? 'right' : 'left');
      var verdict;
      if (g.moves === 0) {
        verdict = 'NO touchmove reached the page — a tap, or the host swallowed the drag '
          + '(Flutter / platform-view side, not the page)';
      } else if (g.fingers > 1) {
        verdict = (zoomed ? 'pinch zoomed the page to ' + vv1.s.toFixed(3)
          : rootMoved || scMoved || sxMoved || vvPanned ? 'two-finger drag moved something'
          : 'two-finger gesture, nothing moved')
          + ' (fingers:' + g.fingers + ')';
      } else if (rootMoved || scMoved || sxMoved) {
        verdict = 'scrolled OK (' + (scMoved ? desc(g.sc) : sxMoved ? desc(g.sx) + ' sideways' : 'root') + ')';
      } else if (vvPanned) {
        verdict = 'PANNED THE ZOOMED-IN VIEW, not the page — the page is pinch-zoomed'
          + ' (scale ' + vv1.s.toFixed(3) + '); the drag moved the visible part of the'
          + ' zoomed page instead of scrolling it';
      } else if (Math.max(g.dx, g.dy) < 8) {
        // Checked after the moved checks: under a pinch zoom the finger stays
        // over the same content while the view pans, so dx/dy look tiny.
        verdict = 'finger barely moved (dx=' + Math.round(g.dx) + ' dy=' + Math.round(g.dy)
          + ') — inconclusive, drag further';
      } else if (g.prevented) {
        verdict = 'BLOCKED BY PAGE JS — a touchmove handler called preventDefault';
      } else if (atEdge(g.sc || se, g.sc ? g.sc0 : g.root0, dirX, dirY)) {
        verdict = 'nothing to scroll that way — ' + desc(g.sc || se) + ' was '
          + atEdge(g.sc || se, g.sc ? g.sc0 : g.root0, dirX, dirY);
      } else if (!g.sc && !g.sx) {
        verdict = 'BLOCKED BY CSS/LAYOUT — nothing under the finger is scrollable: '
          + 'no ancestor pairs overflow-y auto/scroll with content taller than its box';
      } else {
        verdict = 'delivered and not prevented, but ' + desc(g.sc || g.sx)
          + ' did not move';
        var vv = window.visualViewport;
        var de = document.documentElement;
        if (vv && Math.abs(vv.scale - 1) > 0.01) {
          // The compositor picks the scroll layer using the layout viewport.
          // Zoomed out, the coordinates the page reasons about no longer sit
          // inside it, so the gesture latches onto the root scroller — which
          // a modal's body-scroll lock has usually pinned. Hence: touch
          // delivered, gesture consumed (cancelable:false), nothing moves.
          verdict += ' — PAGE SCALE ' + vv.scale.toFixed(4)
            + ': layout viewport is only ' + de.clientWidth + 'x' + de.clientHeight
            + ' while the page sees ' + innerWidth + 'x' + innerHeight
            + '. Suspect the zoom-out, not the scroll container.';
        } else {
          verdict += ' — check nested scroll containers / transforms';
        }
      }
      post('UP   #' + g.id + ' moves:' + g.moves + ' way:' + way
        + ' dx:' + Math.round(g.dx) + ' dy:' + Math.round(g.dy)
        + ' cancelable:' + g.cancelable + ' prevented:' + g.prevented
        + ' rootMoved:' + rootMoved + ' scMoved:' + scMoved
        + (g.sx && g.sx !== g.sc ? ' sidewaysMoved:' + sxMoved : '')
        + ' visualMoved:' + vvPanned
        + '\n  => ' + verdict
        + '\n  ' + state()
        + '\n  chain: ' + chain(g.el));
    } catch (err) { post('touchend probe failed: ' + err); }
    g = null;
  }
  document.addEventListener('touchend', end, { capture: false, passive: true });
  document.addEventListener('touchcancel', end, { capture: false, passive: true });

  // Timeline of the changes that are suspected of leaving scrolling stuck,
  // so a failed drag can be matched to what happened just before it.
  // A pinch changes the scale every frame; report only where it settles.
  var lastScale = window.visualViewport ? window.visualViewport.scale : 1;
  var zoomTimer = null;
  if (window.visualViewport) {
    window.visualViewport.addEventListener('resize', function () {
      clearTimeout(zoomTimer);
      zoomTimer = setTimeout(function () {
        var s = window.visualViewport.scale;
        if (!S.on || Math.abs(s - lastScale) < 0.01) return;
        post('EVENT zoom ' + lastScale.toFixed(3) + ' -> ' + s.toFixed(3) + '\n  ' + state());
        lastScale = s;
      }, 300);
    }, { passive: true });
  }
  function onFullscreen() {
    if (S.on) post('EVENT fullscreen change\n  ' + state());
  }
  document.addEventListener('fullscreenchange', onFullscreen, { passive: true });
  document.addEventListener('webkitfullscreenchange', onFullscreen, { passive: true });
  window.addEventListener('resize', function () {
    if (S.on) post('EVENT window resized to ' + innerWidth + 'x' + innerHeight + '\n  ' + state());
  }, { passive: true });
  try {
    new MutationObserver(function (records) {
      if (!S.on) return;
      for (var i = 0; i < records.length; i++) {
        var r = records[i];
        if (r.attributeName === 'open' && r.target.tagName === 'DIALOG') {
          post('EVENT ' + desc(r.target) + (r.target.open ? ' opened' : ' closed')
            + '\n  ' + state());
        } else if (r.attributeName === 'style' && (r.target === document.body
            || r.target === document.documentElement)) {
          post('EVENT ' + desc(r.target) + ' style changed: "'
            + String(r.target.getAttribute('style') || '').slice(0, 120) + '"\n  ' + state());
        }
      }
    }).observe(document.documentElement, {
      attributes: true, subtree: true, attributeFilter: ['open', 'style'],
    });
  } catch (e) {}

  S.setEnabled = function (on) {
    var was = S.on;
    S.on = !!on;
    g = null;
    if (S.on && !was) {
      post('probe armed — drag on the stuck area now. '
        + 'If no DOWN line follows, the page never received the touch.');
    } else if (!S.on && was) {
      post('probe disarmed');
    }
  };
})();
''';
