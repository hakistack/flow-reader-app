import 'dart:convert';

import 'package:flutter_inappwebview/flutter_inappwebview.dart';

/// Encapsulates the JavaScript that powers the auto-scroll ("auto-read")
/// feature, heuristic Next/Prev chapter detection, and the Dart-side helpers
/// used to drive it.
///
/// The injected script only scrolls and navigates the page the user already
/// loaded. It does not read, extract, download, or modify any page content,
/// and it touches nothing related to ads, login, or other site protections.
/// Next/Prev detection is purely structural — it inspects the page's own
/// links/buttons to follow the navigation the site already provides.
class ReaderJsService {
  ReaderJsService(this._controller);

  /// Name of the JavaScript handler the page uses to notify Dart about
  /// auto-read events (via `window.flutter_inappwebview.callHandler`).
  static const String channelName = 'ReaderAssistChannel';

  /// Sent when auto-scroll stops at the bottom with no next chapter found.
  static const String atBottomMessage = 'atBottom';

  /// Sent just before navigating to the next chapter (continuous reading).
  static const String advancingMessage = 'advancing';

  final InAppWebViewController _controller;

  /// The bootstrap script injected once the page has finished loading.
  ///
  /// It defines the public reader-assist API on `window`:
  ///   * `window.__readerAssistStart(speed)` / `Stop()` / `SetSpeed(speed)`
  ///   * `window.__readerAssistIsAtBottom()`
  ///   * `window.__readerAssistSetContinuous(enabled)`
  ///   * `window.__readerAssistGoNext()` / `GoPrev()`
  ///   * `window.__readerAssistHasNext()` / `HasPrev()`
  ///
  /// The motion engine is built for a premium feel: `requestAnimationFrame`
  /// locked to the refresh rate, time-based velocity, a sub-pixel accumulator,
  /// eased speed ramps, and it forces `scroll-behavior: auto` while running.
  ///
  /// Next/Prev detection is heuristic and offline: it scans the page's own
  /// anchors/buttons for `rel="next"`/`rel="prev"`, common text in several
  /// languages ("Next", "Next Chapter", arrows, etc.) and picks the best
  /// candidate. When continuous reading is on and a chapter ends, it follows
  /// the detected next link so reading flows into the next chapter.
  static const String bootstrapScript = '''
(function () {
  if (window.__readerAssistInstalled) {
    return;
  }
  window.__readerAssistInstalled = true;

  var rafId = null;
  var running = false;
  var continuous = false;
  var targetSpeed = 10; // user units: pixels per ~30 ms
  var effSpeed = 0;     // smoothed user units (for ramping)
  var lastTs = 0;
  var carry = 0;        // sub-pixel accumulator
  var prevScrollBehavior = '';

  function post(msg) {
    try {
      if (window.flutter_inappwebview && window.flutter_inappwebview.callHandler) {
        window.flutter_inappwebview.callHandler('$channelName', msg);
      }
    } catch (e) {}
  }

  // --- Scrolling -----------------------------------------------------------
  function maxScrollTop() {
    var doc = document.documentElement;
    var body = document.body;
    var full = Math.max(
      body ? body.scrollHeight : 0,
      doc ? doc.scrollHeight : 0,
      body ? body.offsetHeight : 0,
      doc ? doc.offsetHeight : 0
    );
    return full - (window.innerHeight || 0);
  }

  function currentTop() {
    return window.pageYOffset ||
      (document.documentElement && document.documentElement.scrollTop) ||
      (document.body && document.body.scrollTop) || 0;
  }

  window.__readerAssistIsAtBottom = function () {
    return currentTop() >= (maxScrollTop() - 2);
  };

  // --- Next / Prev detection (heuristic) -----------------------------------
  var NEXT_RE = /(^|[^a-z])(next|nxt|forward|siguiente|proximo|prochain|suivant|weiter|tiep|berikutnya|seterusnya)([^a-z]|\$)/i;
  var PREV_RE = /(^|[^a-z])(prev|previous|back|anterior|precedent|zuruck|truoc|sebelumnya)([^a-z]|\$)/i;
  var NEXT_SYM = ['>', '›', '»', '→', '▶', '⇒', '>>',
    '次', '次へ', '다음'];
  var PREV_SYM = ['<', '‹', '«', '←', '◀', '⇐', '<<',
    '前', '前へ', '이전'];

  function elText(el) {
    var t = (el.getAttribute && el.getAttribute('aria-label')) ||
      el.title || el.textContent || el.value || '';
    return t.replace(/\\s+/g, ' ').trim();
  }

  function visible(el) {
    if (!el) return false;
    var s = window.getComputedStyle(el);
    if (s.display === 'none' || s.visibility === 'hidden' ||
        parseFloat(s.opacity || '1') === 0) {
      return false;
    }
    var r = el.getBoundingClientRect();
    return r.width > 1 && r.height > 1;
  }

  function matches(text, re, syms) {
    if (re.test(text)) return 2;       // word match (strong)
    if (syms.indexOf(text) >= 0) return 1; // pure symbol (weaker)
    return 0;
  }

  function findOne(dir) {
    var isNext = dir === 'next';
    var rel = document.querySelector(
      isNext ? 'a[rel~="next"][href]' : 'a[rel~="prev"][href]');
    if (rel && visible(rel)) return rel;

    var re = isNext ? NEXT_RE : PREV_RE;
    var syms = isNext ? NEXT_SYM : PREV_SYM;
    var oppRe = isNext ? PREV_RE : NEXT_RE;
    var oppSyms = isNext ? PREV_SYM : NEXT_SYM;

    var cands = document.querySelectorAll(
      'a[href], button, [role="button"], input[type="button"], ' +
      'input[type="submit"]');
    var best = null, bestScore = 0, bestPos = isNext ? -1 : 1e9;
    for (var i = 0; i < cands.length; i++) {
      var el = cands[i];
      if (!visible(el)) continue;
      var raw = elText(el);
      if (!raw || raw.length > 40) continue;
      var t = raw.toLowerCase();
      var m = matches(t, re, syms);
      if (m === 0) continue;
      var score = m;
      if (el.tagName === 'A' && el.getAttribute('href')) score += 1;
      if (matches(t, oppRe, oppSyms) > 0) score -= 2; // ambiguous both-ways
      if (score <= 0) continue;
      var left = el.getBoundingClientRect().left;
      var better = score > bestScore ||
        (score === bestScore && (isNext ? left > bestPos : left < bestPos));
      if (better) { best = el; bestScore = score; bestPos = left; }
    }
    return best;
  }

  function navTo(el) {
    if (!el) return false;
    if (el.tagName === 'A' && el.href) {
      window.location.href = el.href; // absolute for anchors
      return true;
    }
    try { el.click(); return true; } catch (e) { return false; }
  }

  window.__readerAssistHasNext = function () { return !!findOne('next'); };
  window.__readerAssistHasPrev = function () { return !!findOne('prev'); };
  window.__readerAssistGoNext = function () { return navTo(findOne('next')); };
  window.__readerAssistGoPrev = function () { return navTo(findOne('prev')); };
  window.__readerAssistSetContinuous = function (enabled) {
    continuous = (enabled === true || enabled === 'true');
  };

  // --- Animation loop ------------------------------------------------------
  function teardown() {
    running = false;
    if (rafId !== null) {
      window.cancelAnimationFrame(rafId);
      rafId = null;
    }
    lastTs = 0;
    carry = 0;
    effSpeed = 0;
    if (document.documentElement) {
      document.documentElement.style.scrollBehavior = prevScrollBehavior;
    }
  }

  function onReachedEnd() {
    teardown();
    if (continuous) {
      var nx = findOne('next');
      if (nx) {
        post('$advancingMessage');
        navTo(nx);
        return;
      }
    }
    post('$atBottomMessage');
  }

  function frame(ts) {
    if (!running) {
      return;
    }
    if (!lastTs) {
      lastTs = ts;
      rafId = window.requestAnimationFrame(frame);
      return;
    }
    var dt = ts - lastTs;
    lastTs = ts;
    if (dt > 100) { dt = 100; } // clamp stalls (GC, background, etc.)

    var k = dt / 180;
    if (k > 1) { k = 1; }
    effSpeed += (targetSpeed - effSpeed) * k;

    carry += (effSpeed / 30) * dt;
    var step = Math.floor(carry);
    if (step > 0) {
      carry -= step;
      var before = currentTop();
      window.scrollBy(0, step);
      if (window.__readerAssistIsAtBottom() || currentTop() === before) {
        onReachedEnd();
        return;
      }
    }
    rafId = window.requestAnimationFrame(frame);
  }

  window.__readerAssistSetSpeed = function (speed) {
    var value = parseFloat(speed);
    if (isNaN(value)) {
      return;
    }
    if (value < 1) value = 1;
    if (value > 25) value = 25;
    targetSpeed = value;
  };

  window.__readerAssistStart = function (speed) {
    window.__readerAssistSetSpeed(speed);
    if (running) { return; }
    if (window.__readerAssistIsAtBottom()) {
      onReachedEnd();
      return;
    }
    running = true;
    lastTs = 0;
    carry = 0;
    effSpeed = 0;
    if (document.documentElement) {
      prevScrollBehavior = document.documentElement.style.scrollBehavior || '';
      document.documentElement.style.scrollBehavior = 'auto';
    }
    rafId = window.requestAnimationFrame(frame);
  };

  window.__readerAssistStop = function () {
    teardown();
  };

  document.addEventListener('visibilitychange', function () {
    if (document.hidden && running) {
      teardown();
    }
  });
})();
''';

  /// Runs [js], ignoring failures that happen when the WebView is not ready
  /// (e.g. during a navigation, before the bootstrap script is injected).
  Future<void> _run(String js) async {
    try {
      await _controller.evaluateJavascript(source: js);
    } catch (_) {
      // Page not ready / context invalidated mid-navigation — safe to skip.
    }
  }

  Future<bool> _runBool(String expr) async {
    try {
      final result = await _controller.evaluateJavascript(source: expr);
      if (result is bool) return result;
      final s = result.toString().toLowerCase();
      return s == 'true' || s == '1';
    } catch (_) {
      return false;
    }
  }

  /// Injects [bootstrapScript]. Call this from `onPageFinished`.
  Future<void> install() => _run(bootstrapScript);

  /// Measures the display's real refresh rate (Hz) by counting
  /// `requestAnimationFrame` callbacks over a short window. Returns `null` if
  /// the WebView can't run the probe (e.g. mid-navigation). It only times
  /// frame callbacks — it never scrolls or touches page content.
  Future<double?> measureRefreshHz() async {
    try {
      final result = await _controller.callAsyncJavaScript(
        functionBody: '''
return await new Promise(function (resolve) {
  var frames = 0, start = 0;
  function tick(ts) {
    if (!start) { start = ts; }
    frames++;
    var elapsed = ts - start;
    if (elapsed >= 600) {
      resolve(elapsed > 0 ? (frames / (elapsed / 1000)) : 0);
      return;
    }
    requestAnimationFrame(tick);
  }
  requestAnimationFrame(tick);
});
''',
      );
      final value = result?.value;
      if (value is num && value > 0) return value.toDouble();
      return null;
    } catch (_) {
      return null;
    }
  }

  /// Starts auto-scrolling at [speed] (1-25, fractional allowed).
  Future<void> start(double speed) => _run(
        'if (window.__readerAssistStart) { window.__readerAssistStart($speed); }',
      );

  /// Stops auto-scrolling. Safe to call before the script is installed.
  Future<void> stop() => _run(
        'if (window.__readerAssistStop) { window.__readerAssistStop(); }',
      );

  /// Updates the target scroll speed; the engine eases to it smoothly while
  /// auto-read keeps running.
  Future<void> setSpeed(double speed) => _run(
        'if (window.__readerAssistSetSpeed) { window.__readerAssistSetSpeed($speed); }',
      );

  /// Enables/disables auto-advancing to the next chapter at the bottom.
  Future<void> setContinuous(bool enabled) => _run(
        'if (window.__readerAssistSetContinuous) { window.__readerAssistSetContinuous($enabled); }',
      );

  /// Navigates to the detected next chapter, if any.
  Future<void> goNext() => _run(
        'if (window.__readerAssistGoNext) { window.__readerAssistGoNext(); }',
      );

  /// Navigates to the detected previous chapter, if any.
  Future<void> goPrev() => _run(
        'if (window.__readerAssistGoPrev) { window.__readerAssistGoPrev(); }',
      );

  /// Whether a next-chapter link/button was detected on the current page.
  Future<bool> hasNext() => _runBool(
        'window.__readerAssistHasNext ? window.__readerAssistHasNext() : false',
      );

  /// Whether a previous-chapter link/button was detected on the current page.
  Future<bool> hasPrev() => _runBool(
        'window.__readerAssistHasPrev ? window.__readerAssistHasPrev() : false',
      );

  /// Heuristically detects the page chrome surrounding the reading content and
  /// returns CSS selectors the caller can cache and inject to declutter the
  /// page. Fully local and structural: it scores elements purely by layout
  /// (image area, size, sticky/fixed positioning, position relative to the
  /// main content) — it never reads, extracts, or transmits page text/content,
  /// and it deliberately ignores anything that looks ad/monetization-related
  /// rather than targeting it. Returns an empty list if no confident content
  /// region is found (so the page is left untouched).
  Future<List<String>> detectHideRules() async {
    try {
      final result = await _controller.callAsyncJavaScript(
        functionBody: _detectHideRulesBody,
      );
      final value = result?.value;
      if (value is List) {
        return value.map((e) => e.toString()).toList();
      }
      if (value is String && value.isNotEmpty) {
        final decoded = jsonDecode(value);
        if (decoded is List) return decoded.map((e) => e.toString()).toList();
      }
      return const [];
    } catch (_) {
      return const [];
    }
  }

  /// The detection routine, kept as a separate constant for readability. Runs
  /// inside `callAsyncJavaScript` and returns a JSON array of selectors.
  static const String _detectHideRulesBody = '''
try {
  var vw = window.innerWidth || document.documentElement.clientWidth;
  var vh = window.innerHeight || document.documentElement.clientHeight;
  if (!vw || !vh) return [];

  // --- 1. Find the reading content -----------------------------------------
  // Manga/comic readers are vertical strips of large images; articles are a
  // dominant text/image column. Score by on-screen-width images first, then
  // fall back to the largest text block. We only look at geometry, not text.
  function rect(el) { try { return el.getBoundingClientRect(); } catch (e) { return null; } }
  function area(r) { return r ? Math.max(0, r.width) * Math.max(0, r.height) : 0; }

  var media = Array.prototype.slice.call(document.querySelectorAll('img,canvas'));
  var big = media.filter(function (el) {
    var r = rect(el);
    return r && r.width >= vw * 0.45 && r.height >= 180;
  });

  var content = null;
  if (big.length >= 2) {
    // Lowest common ancestor of the big images is the reading container.
    function ancestors(el) { var a = []; while (el && el !== document.body) { a.push(el); el = el.parentElement; } return a; }
    var lists = big.map(ancestors);
    var base = lists[0];
    for (var i = 0; i < base.length; i++) {
      var cand = base[i];
      var inAll = lists.every(function (l) { return l.indexOf(cand) !== -1; });
      if (inAll) { content = cand; break; }
    }
  }
  if (!content) {
    // Fallback: the block with the most descendant text length, biased to
    // reasonably wide elements. Length only — content is never inspected.
    var best = null, bestScore = 0;
    var blocks = document.querySelectorAll('article,main,section,div');
    for (var j = 0; j < blocks.length; j++) {
      var b = blocks[j], r = rect(b);
      if (!r || r.width < vw * 0.4 || r.height < vh * 0.5) continue;
      var len = (b.textContent || '').length;
      var score = len;
      if (score > bestScore) { bestScore = score; best = b; }
    }
    content = best;
  }
  if (!content) return [];

  // Path from content up to body; never hide these or the content itself.
  var keep = new Set();
  var p = content;
  while (p) { keep.add(p); p = p.parentElement; }
  keep.add(document.documentElement);
  keep.add(document.body);

  // --- 2. Collect chrome candidates ----------------------------------------
  var candidates = new Set();
  // (a) Sticky / fixed bars anywhere (headers, floating nav, bottom bars).
  var all = document.body.getElementsByTagName('*');
  for (var k = 0; k < all.length; k++) {
    var el = all[k];
    if (keep.has(el) || content.contains(el)) continue;
    var cs = window.getComputedStyle(el);
    if (cs.position === 'fixed' || cs.position === 'sticky') {
      var rr = rect(el);
      if (rr && rr.width > 40 && rr.height > 20) candidates.add(el);
    }
  }
  // (b) Direct siblings of the content path that aren't part of it: the
  // header above / sidebar beside / footer below the reading column.
  var node = content;
  while (node && node !== document.body) {
    var parent = node.parentElement;
    if (!parent) break;
    var kids = parent.children;
    for (var m = 0; m < kids.length; m++) {
      var sib = kids[m];
      if (keep.has(sib) || content.contains(sib) || sib.contains(content)) continue;
      var sr = rect(sib);
      if (!sr) continue;
      if (area(sr) >= vw * 40 || sr.height >= 60) candidates.add(sib);
    }
    node = parent;
  }

  // --- 3. Turn elements into stable selectors -------------------------------
  function cssEscape(s) {
    if (window.CSS && CSS.escape) return CSS.escape(s);
    return s.replace(/[^a-zA-Z0-9_-]/g, '\\\\\$&');
  }
  function selectorFor(el) {
    if (el.id) return '#' + cssEscape(el.id);
    var tag = (el.tagName || '').toLowerCase();
    if (tag === 'header' || tag === 'footer' || tag === 'nav' || tag === 'aside') {
      // Semantic chrome tags are safe and stable on their own.
      var cls0 = (el.className && typeof el.className === 'string')
        ? el.className.trim().split(/\\s+/)[0] : '';
      return cls0 ? tag + '.' + cssEscape(cls0) : tag;
    }
    if (el.className && typeof el.className === 'string') {
      var classes = el.className.trim().split(/\\s+/).filter(function (c) {
        // Skip framework/state noise that won't be stable across loads.
        return c && c.length < 40 && !/^(is-|has-|js-|active|open|show)/.test(c);
      }).slice(0, 2);
      if (classes.length) {
        return tag + classes.map(function (c) { return '.' + cssEscape(c); }).join('');
      }
    }
    return null; // No stable handle — safer to leave it visible.
  }

  var out = [];
  var seen = new Set();
  candidates.forEach(function (el) {
    var sel = selectorFor(el);
    if (!sel || seen.has(sel)) return;
    // Guard: a generated selector must not also match the content container
    // or its ancestors, or we'd hide what we're trying to read.
    var bad = false;
    try {
      var hit = document.querySelectorAll(sel);
      for (var q = 0; q < hit.length; q++) {
        if (keep.has(hit[q]) || hit[q].contains(content)) { bad = true; break; }
      }
    } catch (e) { bad = true; }
    if (bad) return;
    seen.add(sel);
    out.push(sel);
  });

  return out.slice(0, 40);
} catch (e) {
  return [];
}
''';

  /// Applies per-site reading tweaks: an optional mobile viewport fix and a
  /// declutter stylesheet (hide sticky header/footer + custom CSS). Idempotent
  /// and reversible — toggling a tweak off restores the page, so the user can
  /// still reach the site's login/menu by turning "hide header" off.
  ///
  /// Scoped to layout/comfort only; not for removing ads or monetization.
  Future<void> applyTweaks({
    required bool fitToScreen,
    required bool hideHeader,
    required bool hideFooter,
    required String customCss,
    List<String> autoHideSelectors = const [],
  }) {
    final css = StringBuffer();
    if (hideHeader) {
      css.write(
        'header,[class*="header" i],[class*="navbar" i],[class*="topbar" i],'
        '[id*="header" i]{display:none !important;}',
      );
    }
    if (hideFooter) {
      css.write(
        'footer,[class*="footer" i],[class*="bottombar" i]{display:none !important;}',
      );
    }
    final selectors = autoHideSelectors
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .toList();
    if (selectors.isNotEmpty) {
      css.write('\n${selectors.join(',')}{display:none !important;}');
    }
    if (customCss.trim().isNotEmpty) {
      css.write('\n${customCss.trim()}');
    }
    final cssLiteral = jsonEncode(css.toString());
    final fit = fitToScreen ? 'true' : 'false';
    return _run('''
(function () {
  try {
    var fit = $fit;
    var head = document.head || document.documentElement;
    var meta = document.querySelector('meta[name=viewport]');
    if (window.__mfVpInit === undefined) {
      window.__mfVpInit = true;
      window.__mfVpHad = !!meta;
      window.__mfVpOrig = meta ? meta.getAttribute('content') : null;
    }
    if (fit) {
      if (!meta) { meta = document.createElement('meta'); meta.setAttribute('name', 'viewport'); head.appendChild(meta); }
      meta.setAttribute('content', 'width=device-width, initial-scale=1, viewport-fit=cover');
    } else {
      if (window.__mfVpHad && meta && window.__mfVpOrig != null) {
        meta.setAttribute('content', window.__mfVpOrig);
      } else if (!window.__mfVpHad && meta && meta.parentNode) {
        meta.parentNode.removeChild(meta);
      }
    }
    var style = document.getElementById('__mfTweaks');
    if (!style) { style = document.createElement('style'); style.id = '__mfTweaks'; head.appendChild(style); }
    style.textContent = $cssLiteral;
  } catch (e) {}
})();
''');
  }
}
