// The browser starts one short native host per message, so several may want to
// rewrite the cache at once. Each rereads and replaces it under this lock.
const crypto = require('crypto');
const fs = require('fs');
const os = require('os');
const path = require('path');
const { LIMITS, readText } = require(path.join(__dirname, 'mailbox-bounded-read.js'));

const CACHE_DIR = path.join(os.homedir(), '.cache', 'omarchy', 'mailbox');
const WAIT_MS = 3000;
const STALE_MS = 10000;

// Private from the start, and repaired when something else created it first.
function ensureCacheDir(dir = CACHE_DIR) {
  fs.mkdirSync(dir, { recursive: true, mode: 0o700 });
  const stat = fs.lstatSync(dir);
  if (!stat.isDirectory() || stat.uid !== process.getuid()) throw new Error(`Unsafe directory: ${dir}`);
  if (stat.mode & 0o077) fs.chmodSync(dir, 0o700);
}
// Moved aside first: of several that find it, only one takes it away, and a
// lock that turns out to be in use goes back where it was.
function dropStale(file, token) {
  const stale = name => Date.now() - fs.lstatSync(name).mtimeMs > STALE_MS;
  const aside = `${file}.${token}`;
  try {
    if (!stale(file)) return;
    fs.renameSync(file, aside);
    try { if (!stale(aside)) fs.linkSync(aside, file); } finally { fs.unlinkSync(aside); }
  } catch (_) {}
}
function withCacheLock(work) {
  ensureCacheDir();
  const file = path.join(CACHE_DIR, 'cache.lock');
  const pause = new Int32Array(new SharedArrayBuffer(4));
  const token = crypto.randomBytes(8).toString('hex');
  let held = false;
  for (const deadline = Date.now() + WAIT_MS; !held && Date.now() < deadline;) {
    try { fs.writeFileSync(file, token, { flag: 'wx', mode: 0o600 }); held = true; } catch (error) {
      if (error.code !== 'EEXIST') throw error;
      // Left behind by a host that was killed.
      dropStale(file, token);
      Atomics.wait(pause, 0, 0, 15);
    }
  }
  if (!held) throw new Error('Mailbox cache is busy');
  try { return work(); } finally {
    try { if (readText(file, LIMITS.small) === token) fs.unlinkSync(file); } catch (_) {}
  }
}
module.exports = { CACHE_DIR, ensureCacheDir, withCacheLock };
