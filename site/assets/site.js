// The project site's one script: the search box, the guide list on a phone, and the "you are here" mark.
(function () {
  'use strict';
  var root = document.body.getAttribute('data-root') || '';
  var MOST_RESULTS = 12;
  var SNIPPET_BEFORE = 40;
  var SNIPPET_LENGTH = 140;
  var POINTS_IN_TITLE = 10;
  var POINTS_PHRASE_IN_TEXT = 40;
  var POINTS_PHRASE_IN_TITLE = 80;

  // ── Search ──
  var box = document.querySelector('.search input');
  var panel = document.querySelector('.search .results');
  var loading = false;

  function loadIndex() {
    if (window.FHJ_SEARCH || loading) { return; }
    loading = true;
    var script = document.createElement('script');
    script.src = root + 'assets/search-index.js';
    script.onload = showResults;
    document.head.appendChild(script);
  }

  function escapeHtml(text) {
    return text.replace(/[&<>"]/g, function (c) { return {'&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;'}[c]; });
  }

  // Every word asked for must be in the section. A word in the page's or the section's name counts for more,
  // and the words together, exactly as typed, count for most.
  function score(entry, words, phrase) {
    var title = (entry.p + ' ' + entry.h).toLowerCase();
    var text = entry.x.toLowerCase();
    var total = 0;
    for (var i = 0; i < words.length; i++) {
      var inTitle = title.indexOf(words[i]) >= 0;
      if (!inTitle && text.indexOf(words[i]) < 0) { return 0; }
      total += inTitle ? POINTS_IN_TITLE : 1;
    }
    if (words.length > 1 && title.indexOf(phrase) >= 0) { total += POINTS_PHRASE_IN_TITLE; }
    if (words.length > 1 && text.indexOf(phrase) >= 0) { total += POINTS_PHRASE_IN_TEXT; }
    return total;
  }

  function snippet(entry, words, phrase) {
    var text = entry.x.toLowerCase();
    var at = text.indexOf(phrase) >= 0 ? text.indexOf(phrase) : text.indexOf(words[0]);
    var from = Math.max(0, at - SNIPPET_BEFORE);
    var piece = (from > 0 ? '…' : '') + entry.x.substr(from, SNIPPET_LENGTH) + '…';
    var marked = escapeHtml(piece);
    words.forEach(function (word) {
      var pattern = new RegExp('(' + word.replace(/[.*+?^${}()|[\]\\]/g, '\\$&') + ')', 'ig');
      marked = marked.replace(pattern, '<mark>$1</mark>');
    });
    return marked;
  }

  function showResults() {
    if (!box || !panel) { return; }
    var words = box.value.toLowerCase().split(/\s+/).filter(function (word) { return word.length > 1; });
    if (!words.length || !window.FHJ_SEARCH) { panel.hidden = true; return; }
    var phrase = words.join(' ');
    var found = [];
    window.FHJ_SEARCH.forEach(function (entry) {
      var points = score(entry, words, phrase);
      if (points) { found.push([points, entry]); }
    });
    found.sort(function (a, b) { return b[0] - a[0]; });
    var html = found.slice(0, MOST_RESULTS).map(function (pair) {
      var entry = pair[1];
      return '<a href="' + root + entry.u + '"><small>' + escapeHtml(entry.t.toUpperCase()) + '</small><b>' +
        escapeHtml(entry.p) + (entry.h ? ' › ' + escapeHtml(entry.h) : '') + '</b><span>' + snippet(entry, words, phrase) +
        '</span></a>';
    }).join('');
    panel.innerHTML = html || '<div class="none">Nothing found. Try one word, as it is written on screen.</div>';
    panel.hidden = false;
  }

  function moveChoice(step) {
    var links = [].slice.call(panel.querySelectorAll('a'));
    if (!links.length) { return; }
    var at = links.findIndex(function (link) { return link.classList.contains('on'); });
    if (at >= 0) { links[at].classList.remove('on'); }
    var next = links[(at + step + links.length) % links.length];
    next.classList.add('on');
    next.scrollIntoView({block: 'nearest'});
  }

  if (box && panel) {
    box.addEventListener('focus', loadIndex);
    box.addEventListener('input', function () { loadIndex(); showResults(); });
    box.addEventListener('keydown', function (event) {
      if (event.key === 'ArrowDown') { moveChoice(1); event.preventDefault(); }
      if (event.key === 'ArrowUp') { moveChoice(-1); event.preventDefault(); }
      if (event.key === 'Escape') { panel.hidden = true; box.blur(); }
      if (event.key === 'Enter') {
        var chosen = panel.querySelector('a.on') || panel.querySelector('a');
        if (chosen) { location.href = chosen.href; }
      }
    });
    document.addEventListener('click', function (event) {
      if (!event.target.closest('.search')) { panel.hidden = true; }
    });
    document.addEventListener('keydown', function (event) {
      var typing = /^(INPUT|TEXTAREA)$/.test(document.activeElement.tagName);
      if (event.key === '/' && !typing) { box.focus(); event.preventDefault(); }
    });
  }

  // ── The guide list on a narrow window ──
  var toggle = document.querySelector('.navtoggle');
  var list = document.getElementById('tracknav');
  if (toggle && list) {
    toggle.addEventListener('click', function () {
      var open = list.classList.toggle('open');
      toggle.setAttribute('aria-expanded', open ? 'true' : 'false');
    });
  }

  // ── Which section of the page the reader is in, marked in the list ──
  var sectionLinks = [].slice.call(document.querySelectorAll('aside li.now ul a, aside .versions a'));
  if (sectionLinks.length && 'IntersectionObserver' in window) {
    var byId = {};
    sectionLinks.forEach(function (link) { byId[decodeURIComponent(link.hash.slice(1))] = link; });
    var watcher = new IntersectionObserver(function (entries) {
      entries.forEach(function (entry) {
        if (!entry.isIntersecting) { return; }
        sectionLinks.forEach(function (link) { link.classList.remove('here'); });
        var link = byId[entry.target.id];
        if (link) { link.classList.add('here'); }
      });
    }, {rootMargin: '-80px 0px -70% 0px'});
    Object.keys(byId).forEach(function (id) {
      var heading = document.getElementById(id);
      if (heading) { watcher.observe(heading); }
    });
  }
})();
