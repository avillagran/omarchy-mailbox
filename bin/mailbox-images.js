// Private cache of message pictures. The browser decodes each original in its
// own sandbox and hands over a fresh PNG or JPEG; this side checks that it is
// really one of those, with sane dimensions, before the panel may show it.
const crypto = require('crypto');
const fs = require('fs');
const os = require('os');
const path = require('path');

const DIR = path.join(os.homedir(), '.cache', 'omarchy', 'mailbox', 'images');
const NAME = /^[a-f0-9]{64}\.(?:png|jpg)$/;
const MAX_IMAGE_BYTES = 10 * 1024 * 1024;
const MAX_SIDE = 2560;
const BUDGET = 100 * 1024 * 1024;

function ensureDir() {
  fs.mkdirSync(DIR, { recursive: true, mode: 0o700 });
  const stat = fs.lstatSync(DIR);
  if (!stat.isDirectory() || stat.uid !== process.getuid()) throw new Error(`Unsafe directory: ${DIR}`);
}
// The same picture always has the same name, whoever asks for it.
function imageKey(account, item, size) {
  const id = item.kind === 'remote' ? ['remote', item.url] : ['part', item.th, item.attid];
  return crypto.createHash('sha256').update(JSON.stringify([account, ...id, size])).digest('hex');
}
function inspect(data) {
  if (data.length > MAX_IMAGE_BYTES || data.length < 32) return null;
  let info = null;
  if (data.subarray(0, 8).equals(Buffer.from([137, 80, 78, 71, 13, 10, 26, 10])) && data.toString('latin1', 12, 16) === 'IHDR') {
    info = { type: 'png', width: data.readUInt32BE(16), height: data.readUInt32BE(20) };
  } else if (data[0] === 0xff && data[1] === 0xd8) {
    for (let at = 2; at + 9 < data.length && data[at] === 0xff;) {
      const marker = data[at + 1];
      if (marker >= 0xc0 && marker <= 0xc2) { info = { type: 'jpg', height: data.readUInt16BE(at + 5), width: data.readUInt16BE(at + 7) }; break; }
      if (marker === 0xda) break;
      at += 2 + data.readUInt16BE(at + 2);
    }
  }
  return info && info.width > 0 && info.height > 0 && info.width <= MAX_SIDE && info.height <= MAX_SIDE ? info : null;
}
function find(key) {
  for (const type of ['png', 'jpg']) {
    const file = path.join(DIR, `${key}.${type}`);
    let fd;
    try {
      fd = fs.openSync(file, fs.constants.O_RDONLY | fs.constants.O_NOFOLLOW | fs.constants.O_NONBLOCK);
      const stat = fs.fstatSync(fd);
      if (!stat.isFile() || stat.uid !== process.getuid() || stat.size > MAX_IMAGE_BYTES) continue;
      const data = Buffer.alloc(stat.size);
      let got = 0;
      for (let count; got < data.length && (count = fs.readSync(fd, data, got, data.length - got, got)) > 0;) got += count;
      if (got !== data.length) continue;
      const info = inspect(data);
      if (!info) continue;
      const now = new Date();
      fs.futimesSync(fd, now, now);
      return { path: file, width: info.width, height: info.height };
    } catch (_) {} finally { if (fd !== undefined) fs.closeSync(fd); }
  }
  return null;
}
function store(key, data) {
  if (!/^[a-f0-9]{64}$/.test(key)) throw new Error('Invalid picture');
  const info = inspect(data);
  if (!info) throw new Error('Invalid picture');
  ensureDir();
  const file = path.join(DIR, `${key}.${info.type}`);
  const temp = path.join(DIR, `.${key}.${crypto.randomBytes(8).toString('hex')}`);
  try {
    fs.writeFileSync(temp, data, { mode: 0o600, flag: 'wx' });
    fs.renameSync(temp, file);
  } finally { fs.rmSync(temp, { force: true }); }
  trim(BUDGET);
}
// Removes the pictures not looked at for longest, one known file at a time.
function trim(budget) {
  let names;
  try { ensureDir(); names = fs.readdirSync(DIR).filter(name => NAME.test(name)); } catch (_) { return; }
  // Half-written copies of a host that was killed.
  for (const name of fs.readdirSync(DIR)) {
    if (!/^\.[a-f0-9]{64}\.[a-f0-9]{16}$/.test(name)) continue;
    try { if (Date.now() - fs.lstatSync(path.join(DIR, name)).mtimeMs > 60000) fs.unlinkSync(path.join(DIR, name)); } catch (_) {}
  }
  const files = names.flatMap(name => { try { const stat = fs.lstatSync(path.join(DIR, name)); return stat.isFile() ? [{ name, size: stat.size, at: stat.mtimeMs }] : []; } catch (_) { return []; } });
  let total = files.reduce((sum, file) => sum + file.size, 0);
  for (const file of files.sort((a, b) => a.at - b.at)) {
    if (total <= budget) break;
    try { fs.unlinkSync(path.join(DIR, file.name)); total -= file.size; } catch (_) {}
  }
}
module.exports = { DIR, imageKey, inspect, find, store, clear: () => trim(0), MAX_IMAGE_BYTES };
