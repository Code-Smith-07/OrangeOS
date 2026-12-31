// Runs before a page's own scripts on debug images (ORANGE_BROWSER_START):
// logs the life of every video request, fetch and XMLHttpRequest alike, to
// find one that never ends (docs/design/015, stage A6).
(function () {
  var n = 0, t0 = Date.now(), say = function (s) { console.log('REQ ' + (Date.now() - t0) + ' ' + s); };
  var interesting = function (u) { return /videoplayback|initplayback/.test(u); };
  var f = window.fetch;
  window.fetch = function (u, o) {
    var url = String((u && u.url) || u), p = f.apply(this, arguments);
    if (!interesting(url)) return p;
    var id = ++n, signal = (o && o.signal) || (u && u.signal);
    say(id + ' fetch ' + ((o && o.method) || (u && u.method) || 'GET') + ' ' + new URL(url, location).host + ' rn=' + (url.match(/[?&]rn=(\d+)/) || [])[1]);
    if (signal) signal.addEventListener('abort', function () { say(id + ' aborted by the page'); });
    return p.then(function (r) {
      say(id + ' status ' + r.status + ' length ' + r.headers.get('content-length') + ' type ' + r.headers.get('content-type'));
      if (!r.body) return r;
      var get = r.body.getReader.bind(r.body);
      r.body.getReader = function () {
        var reader = get.apply(null, arguments), read = reader.read.bind(reader), cancel = reader.cancel.bind(reader), total = 0;
        reader.read = function () { return read().then(function (x) { if (x.done) say(id + ' done after ' + total); else total += x.value.byteLength; return x; }, function (e) { say(id + ' read failed ' + e + ' after ' + total); throw e; }); };
        reader.cancel = function (why) { say(id + ' cancelled by the page after ' + total); return cancel(why); };
        return reader;
      };
      return r;
    }, function (e) { say(id + ' failed ' + e); throw e; });
  };
  var open = XMLHttpRequest.prototype.open, send = XMLHttpRequest.prototype.send;
  XMLHttpRequest.prototype.open = function (m, u) { this.__orange = interesting(String(u)) ? m + ' ' + new URL(u, location).host : null; return open.apply(this, arguments); };
  XMLHttpRequest.prototype.send = function () {
    if (this.__orange) { var id = ++n, x = this; say(id + ' xhr ' + this.__orange); ['load', 'error', 'abort', 'timeout'].forEach(function (e) { x.addEventListener(e, function () { say(id + ' ' + e + ' ' + x.status); }); }); }
    return send.apply(this, arguments);
  };
})();
