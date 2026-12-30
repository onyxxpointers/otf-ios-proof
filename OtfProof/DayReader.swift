/// Reads Today's ring and list off the page. Kept apart so that it can be tried in any browser.
enum DayReader {
    static let script = #"""
    (function () {
      var last = '', waiting = null;
      function tint(el) { var m = el && el.closest('[class*="tint-"]'); m = m && m.className.match(/tint-(\w+)/); return m ? m[1] : 'none'; }
      function read() {
        var ring = document.querySelector('.hero .ring[role="img"]');
        if (!ring) return;
        var hero = ring.closest('.hero');
        if (hero.querySelector('[aria-pressed="true"]')) return;
        var m = (ring.getAttribute('aria-label') || '').match(/^(\d+) of (\d+) done today/);
        var done = m ? +m[1] : 0, total = m ? +m[2] : 0, areas = [];
        hero.querySelectorAll('.hero-areas button').forEach(function (b) {
          var a = (b.getAttribute('aria-label') || '').match(/, (\d+) of (\d+) done$/);
          if (a) areas.push({ k: tint(b), d: +a[1], t: +a[2] });
        });
        if (!areas.length && total) areas.push({ k: 'none', d: done, t: total });
        var next = [];
        function take(el, row) {
          var label = el.getAttribute('aria-label') || '';
          if (label.indexOf('Done: ') !== 0 || el.checked || next.length >= 3) return;
          var title = label.slice(6);
          if (next.some(function (n) { return n.title === title; })) return;
          var when = row && row.querySelector('.dl-time, .nextup-head p');
          when = when && when.textContent.match(/\d{1,2}:\d{2}/);
          next.push({ title: title, k: tint(el), h: when ? when[0] : '' });
        }
        var card = document.querySelector('.today .nextup');
        if (card) card.querySelectorAll('.nextup-done').forEach(function (el) { take(el, card); });
        document.querySelectorAll('.today-list [aria-label^="Done: "]').forEach(function (el) { take(el, el.closest('li')); });
        var day = { cmd: 'day', done: done, total: total, areas: areas, next: next };
        var text = JSON.stringify(day);
        if (text === last) return;
        last = text;
        window.webkit.messageHandlers.otfNative.postMessage(day);
      }
      function soon() { clearTimeout(waiting); waiting = setTimeout(read, 600); }
      new MutationObserver(soon).observe(document.documentElement, { subtree: true, childList: true, attributes: true });
      soon();
    })();
    """#
}
