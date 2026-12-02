import 'filmot_capture.dart';

/// Gate Filmot's hover previews without interfering with explicit clicks,
/// subtitle seeking or the controls inside its YouTube player.
String filmotAutoplayJavaScript(bool enabled) => filmotLookupJavaScript('''
(function() {
  window.__cupitorFilmotAutoplayEnabled = $enabled;
  $kFilmotAutoplayJs
})();
''');

const kFilmotAutoplayJs = r'''
  function isAutoplayToggle(input) {
    if (!input || input.type !== 'checkbox') return false;
    var label = [input.id, input.name, input.getAttribute('aria-label'), input.title].join(' ');
    if (input.labels) Array.prototype.forEach.call(input.labels, function(el) { label += ' ' + el.textContent; });
    return /autoplay|playvideoonhover/i.test(label);
  }
  // Keep Filmot's own Autoplay switch (and its saved site preference) in sync.
  // The hover gate below also works while that switch has not mounted yet.
  var toggles = document.querySelectorAll('input[type="checkbox"]');
  for (var i = 0; i < toggles.length; i++) {
    if (isAutoplayToggle(toggles[i]) &&
        toggles[i].checked !== window.__cupitorFilmotAutoplayEnabled) {
      window.__cupitorFilmotSyncingAutoplay = true;
      try { toggles[i].click(); } finally { window.__cupitorFilmotSyncingAutoplay = false; }
    }
  }
  if (!window.__cupitorFilmotAutoplayEnabled) {
    // Cancel a preview countdown that started before the toggle was pressed.
    try { if (typeof window.stopDownTimer === 'function') window.stopDownTimer(); } catch (_) {}
  }
  if (window.__cupitorFilmotAutoplayInstalled) return;
  window.__cupitorFilmotAutoplayInstalled = true;
  document.addEventListener('change', function(event) {
    if (window.__cupitorFilmotSyncingAutoplay || !isAutoplayToggle(event.target)) return;
    var enabled = event.target.checked;
    window.__cupitorFilmotAutoplayEnabled = enabled;
    try { FilmotBridge.postMessage(JSON.stringify({action: 'autoplayChanged', enabled: enabled})); } catch (_) {}
  }, true);
  function blockPreview(event) {
    if (window.__cupitorFilmotAutoplayEnabled !== false) return;
    var target = event.target;
    if (!target || !target.closest ||
        !target.closest('[id^="vcard_"], [id^="vlink"], [id^="thumb"]')) return;
    // Capture before Filmot's inline/delegated mouse-over handlers. Clicks
    // and touch events still reach Filmot, so manual playback stays available.
    event.stopImmediatePropagation();
  }
  ['mouseover', 'mouseenter', 'pointerover', 'pointerenter'].forEach(function(type) {
    window.addEventListener(type, blockPreview, true);
  });
''';
