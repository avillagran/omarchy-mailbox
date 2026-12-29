// The browser starts one short native host per message, so several may want to
// rewrite the cache at once. Each rereads and replaces it under this lock.
const fs = require('fs');
const os = require('os');
const path = require('path');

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
function withCacheLock(work) {
  ensureCacheDir();
  const file = path.join(CACHE_DIR, 'cache.lock');
  const pause = new Int32Array(new SharedArrayBuffer(4));
  let held = false;
  for (const deadline = Date.now() + WAIT_MS; !held && Date.now() < deadline;) {
    try { fs.closeSync(fs.openSync(file, 'wx', 0o600)); held = true; } catch (error) {
      if (error.code !== 'EEXIST') throw error;
      // Left behind by a host that was killed.
      try { if (Date.now() - fs.lstatSync(file).mtimeMs > STALE_MS) fs.unlinkSync(file); } catch (_) {}
      Atomics.wait(pause, 0, 0, 15);
    }
  }
  if (!held) throw new Error('Mailbox cache is busy');
  try { return work(); } finally { fs.rmSync(file, { force: true }); }
}
module.exports = { CACHE_DIR, ensureCacheDir, withCacheLock };
