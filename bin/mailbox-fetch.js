#!/usr/bin/env node
// Ask the browser extension for one Gmail conversation or its pictures and
// wait for the answer. One JSON line on stdin, so nothing private is in argv:
//   { account, threadId }                       the text of the conversation
//   { account, threadId, images: [{ message, image }], size: thumb|full }
// Prints { state, body } or { state, images }. Reading this way does not mark
// the message as read, and no tab is opened.
const crypto = require('crypto');
const fs = require('fs');
const os = require('os');
const path = require('path');
const { readJson, readStdinJson, LIMITS } = require(path.join(__dirname, 'mailbox-bounded-read.js'));
const { canonicalThread } = require('./mailbox-threads.js');
const { imageKey, find } = require('./mailbox-images.js');

const CACHE_DIR = path.join(os.homedir(), '.cache', 'omarchy', 'mailbox');
const REQUESTS = path.join(CACHE_DIR, 'requests');
const WAKE = path.join(CACHE_DIR, 'wake');
const WAIT_MS = Number(process.env.MAILBOX_FETCH_WAIT_MS || 20000);
const MAX_IMAGES = 24;

function row(account, threadId) {
  const stored = readJson(path.join(CACHE_DIR, 'bridge.json'), LIMITS.cache).accounts?.[account];
  const rows = Array.isArray(stored?.emails) ? stored.emails : [];
  return stored?.provider === 'hey' ? null : rows.find(item => canonicalThread(item.threadId) === threadId);
}
// Every connected browser sleeps on its own FIFO. One that is gone refuses the
// write at once, so a closed browser is known without waiting.
function wake() {
  let names = [], woken = 0;
  try { names = fs.readdirSync(WAKE).filter(name => /^\d{1,10}$/.test(name)).slice(0, 32); } catch (_) {}
  for (const name of names) {
    const file = path.join(WAKE, name);
    let fd;
    try {
      fd = fs.openSync(file, fs.constants.O_WRONLY | fs.constants.O_NONBLOCK | fs.constants.O_NOFOLLOW);
      if (!fs.fstatSync(fd).isFIFO()) continue;
      fs.writeSync(fd, '1');
      woken++;
    } catch (error) {
      if (error.code === 'ENXIO') { try { if (fs.lstatSync(file).isFIFO()) fs.unlinkSync(file); } catch (_) {} }
    } finally { if (fd !== undefined) fs.closeSync(fd); }
  }
  return woken;
}
async function ask(request, ready) {
  fs.mkdirSync(REQUESTS, { recursive: true, mode: 0o700 });
  const stat = fs.lstatSync(REQUESTS);
  if (!stat.isDirectory() || stat.uid !== process.getuid()) throw new Error('Unsafe requests directory');
  const id = crypto.randomBytes(16).toString('hex');
  const file = path.join(REQUESTS, `${id}.json`), answer = path.join(REQUESTS, `${id}.done`);
  try {
    fs.writeFileSync(file, JSON.stringify({ ...request, id, requestedAt: Date.now() }), { mode: 0o600, flag: 'wx' });
    if (!wake()) return 'browser-closed';
    let state = 'timeout';
    for (const deadline = Date.now() + WAIT_MS; Date.now() < deadline;) {
      await new Promise(resolve => setTimeout(resolve, 60));
      let done;
      try { done = readJson(answer, LIMITS.small); } catch (_) { continue; }
      state = String(done.state || 'failed').slice(0, 32);
      // Another browser may be the one that is signed in to this account.
      if (state === 'ok' || ready()) return 'ok';
      if (Date.now() - Number(done.at || 0) > 1500) return state;
    }
    return state;
  } finally {
    fs.rmSync(file, { force: true });
    fs.rmSync(answer, { force: true });
  }
}
async function main() {
  const input = await readStdinJson(LIMITS.small);
  const account = String(input.account || '').slice(0, 320), threadId = canonicalThread(input.threadId);
  if (!/^[0-9a-f]{16}$/.test(threadId)) return { state: 'unsupported' };
  let email = row(account, threadId);
  if (!email) return { state: 'unknown' };
  if (!Array.isArray(input.images)) {
    const before = Number(email.body?.capturedAt || 0);
    const fresh = () => { try { email = row(account, threadId) || email; } catch (_) {} return Number(email.body?.capturedAt || 0) > before; };
    const state = await ask({ kind: 'thread', account, threadId }, fresh);
    fresh();
    return { state: email.bodyState === 'too-large' ? 'too-large' : state, body: email.body || null };
  }
  const size = input.size === 'full' ? 'full' : 'thumb';
  const wanted = input.images.slice(0, MAX_IMAGES).flatMap(pick => {
    const item = email.body?.messages?.[Number(pick.message)]?.images?.[Number(pick.image)];
    return item ? [{ message: Number(pick.message), image: Number(pick.image), item, key: imageKey(account, item, size) }] : [];
  });
  const missing = wanted.filter(pick => !find(pick.key));
  const state = missing.length ? await ask({ kind: 'images', account, threadId, size, items: missing.map(pick => ({ key: pick.key, ...pick.item })) }, () => missing.every(pick => find(pick.key))) : 'ok';
  return { state, size, images: wanted.map(pick => ({ message: pick.message, image: pick.image, ...(find(pick.key) || { path: '' }) })) };
}
main().then(result => { process.stdout.write(JSON.stringify(result) + '\n'); }, error => { console.error(`Could not read the message: ${error.message}`); process.exitCode = 1; });
