// The same probe through ioredis 5 with its default options (offline queue on, ready check
// on, maxRetriesPerRequest 20), the client BullMQ builds on. GET every 10 ms; records each
// command's latency and outcome, and every connection event.
// usage: node probe-ioredis.js OUT.json STOPFILE [maxLoadingRetryTime ms]
const fs = require('fs');
const Redis = require('ioredis');
const [out, stop, maxLoading] = process.argv.slice(2);
const opts = { host: '127.0.0.1', port: 6379 };
if (maxLoading) opts.maxLoadingRetryTime = Number(maxLoading); // default 10000
const redis = new Redis(opts);
const events = [];
const cmds = []; // [sentAt, ms, outcome]
for (const ev of ['connect', 'ready', 'close', 'reconnecting', 'end']) {
  redis.on(ev, () => events.push({ t: Date.now() / 1000, ev }));
}
redis.on('error', (e) => events.push({ t: Date.now() / 1000, ev: 'error', msg: String(e.message).slice(0, 80) }));
const timer = setInterval(() => {
  const t0 = Date.now();
  redis.get('probe:k').then(
    () => cmds.push([t0 / 1000, Date.now() - t0, 'ok']),
    (e) => cmds.push([t0 / 1000, Date.now() - t0, 'fail: ' + String(e.message).slice(0, 80)])
  );
  if (fs.existsSync(stop)) finish();
}, 10);
let done = false;
function finish() {
  if (done) return;
  done = true;
  clearInterval(timer);
  setTimeout(() => {
    const lat = cmds.map((c) => c[1]).sort((a, b) => a - b);
    const failed = cmds.filter((c) => c[2] !== 'ok');
    const slow = cmds.filter((c) => c[1] >= 100);
    fs.writeFileSync(out, JSON.stringify({
      commands: cmds.length,
      failed: failed.length,
      failures: [...new Set(failed.map((c) => c[2]))],
      max_ms: lat[lat.length - 1],
      p99_ms: lat[Math.floor(lat.length * 0.99)],
      slow_commands: slow.length,
      events,
    }, null, 1));
    process.exit(0);
  }, 3000);
}
