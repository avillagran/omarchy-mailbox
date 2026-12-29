const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');
const { TextEncoder, TextDecoder } = require('node:util');
const reports = [];
let scenario = 'ok', opened = 0, calls = 0;
let receive = null;
const event = () => ({ addListener() {} });
const chrome = {
  runtime: { id: 'own', getURL: file => 'chrome-extension://own/' + file, onMessage: { addListener(fn) { receive = fn; } }, onStartup: event(), onInstalled: event(), getManifest: () => ({ version: 'test' }),
    sendNativeMessage(host, message, callback) {
      if (message.type === 'mailbox-feed-targets') callback({ targets: [{ account: 'reader@example.test', index: '0' }] });
      else { reports.push(message); callback({ ok: true }); }
    }
  }, tabs: { onUpdated: event(), create() { opened++; } }, alarms: { onAlarm: event() }
};
async function fetch(url, options) {
  calls++;
  assert.equal(url, 'https://mail.google.com/mail/u/0/feed/atom');
  assert.equal(options.credentials, 'include');
  assert.equal(options.redirect, 'manual');
  if (scenario === 'network') throw Error('offline');
  if (scenario === 'timeout') return new Promise((resolve, reject) => options.signal.addEventListener('abort', () => reject(Error('aborted'))));
  if (scenario === 'redirect') return { type: 'opaqueredirect', status: 0 };
  const bytes = scenario === 'large' ? new Uint8Array(256 * 1024 + 1) : new TextEncoder().encode('<feed/>');
  let read = false;
  return { ok: true, status: 200, headers: { get: () => null }, body: { getReader: () => ({
    async read() { if (read) return { done: true }; read = true; return { done: false, value: bytes }; },
    async cancel() {}
  }) } };
}
const context = vm.createContext({ chrome, fetch, AbortController, TextDecoder, Uint8Array, URL, URLSearchParams, DataView,
  setTimeout: (fn, delay) => setTimeout(fn, delay === 7000 ? 30 : delay), clearTimeout });
vm.runInContext(fs.readFileSync('bridge-extension/source/background.js', 'utf8'), context);
(async () => {
  for (const [input, expected] of [['ok', 'ok'], ['redirect', 'signed-out'], ['large', 'too-large'], ['network', 'network-error'], ['timeout', 'timeout']]) {
    scenario = input;
    await vm.runInContext('pollInboxFeeds()', context);
    assert.equal(reports.at(-1).state, expected);
    if (expected !== 'ok') assert.equal(reports.at(-1).xml, undefined);
  }
  scenario = 'timeout';
  const before = calls;
  await Promise.all([vm.runInContext('pollInboxFeeds()', context), vm.runInContext('pollInboxFeeds()', context)]);
  assert.equal(calls - before, 1);
  assert.equal(opened, 0);
  const address = (item, size = 'thumb') => { context.item = item; context.target = { index: '1', size }; return vm.runInContext('imageUrl(target, item)', context); };
  const attached = { kind: 'attached', th: '1a2c0f3e4b5d6a7c', attid: '0.1', realattid: 'f_abc' };
  assert.match(address(attached), /^https:\/\/mail\.google\.com\/mail\/u\/1\/\?.*disp=thd/);
  assert.match(address(attached, 'full'), /disp=inline/);
  assert.equal(address({ ...attached, th: '../../x' }), '');
  assert.equal(address({ ...attached, attid: '0.1&act=tr' }), '');
  assert.equal(address({ kind: 'remote', url: 'https://ci3.googleusercontent.com/meips/abc=s0-d' }), 'https://ci3.googleusercontent.com/meips/abc=s0-d');
  for (const url of ['https://tracker.example.test/p.gif', 'http://ci3.googleusercontent.com/meips/a', 'https://ci3.googleusercontent.com.example.test/meips/a', 'https://mail.google.com/mail/u/0/?act=tr', 'https://ci3.googleusercontent.com/meips/../../elsewhere', 'https://ci3.googleusercontent.com/meips/%2e%2e/elsewhere', 'https://ci3.googleusercontent.com:8443/meips/a']) assert.equal(address({ kind: 'remote', url }), '');
  // Declared sizes, read without decoding anything.
  const size = bytes => { context.bytes = Uint8Array.from([...bytes, ...Array(40).fill(0)]); const found = vm.runInContext('declaredSize(bytes)', context); return found && [...found]; };
  const text = value => [...value].map(letter => letter.charCodeAt(0));
  assert.deepEqual(size([0x89, 0x50, 0x4e, 0x47, 13, 10, 26, 10, 0, 0, 0, 13, ...text('IHDR'), 0, 0, 0x75, 0x30, 0, 0, 0x75, 0x30]), [30000, 30000]);
  assert.deepEqual(size([...text('GIF89a'), 0x40, 0x01, 0xf0, 0x00]), [320, 240]);
  assert.deepEqual(size([0xff, 0xd8, 0xff, 0xe0, 0, 4, 0, 0, 0xff, 0xc2, 0, 17, 8, 0x01, 0xe0, 0x02, 0x80]), [640, 480]);
  assert.deepEqual(size([...text('RIFF'), 0, 0, 0, 0, ...text('WEBPVP8X'), 10, 0, 0, 0, 0, 0, 0, 0, 0x7f, 0x02, 0, 0xdf, 0x01, 0]), [640, 480]);
  assert.equal(size(text('<svg xmlns="http://www.w3.org/2000/svg">')), null);
  // Only the top frame of a mail page may report mail, and only as mail.
  const count = () => reports.length;
  const page = { id: 'own', frameId: 0, url: 'https://mail.google.com/mail/u/0/' };
  const sent = { type: 'mailbox-thread-body', data: { type: 'mailbox-reply-request', id: 'x' } };
  const start = count();
  receive(sent, { ...page, id: 'other' });
  receive(sent, { ...page, frameId: 3 });
  receive(sent, { ...page, url: 'https://evil.example.test/' });
  assert.equal(count(), start);
  receive(sent, page);
  assert.equal(count(), start + 1);
  assert.equal(reports.at(-1).type, 'mailbox-thread-body');
  // An attachment may be redirected; a page or a linked picture may not.
  const redirects = vm.runInContext('[PAGE, LINKED, ATTACHMENT].map(rule => [rule.redirect, rule.credentials].join())', context);
  assert.deepEqual([...redirects], ['manual,include', 'manual,omit', 'follow,include']);
  assert.equal(vm.runInContext("ATTACHMENT.host.test('storage.googleusercontent.com') || PAGE.host.test('accounts.google.com')", context), false);
  console.log('PASS picture sizes are read before decoding, senders are checked and redirects are limited');
  console.log('PASS fetch credentials, redirect refusal, streaming cap, timeout, offline errors, overlap prevention, zero opened tabs and allowlisted picture addresses');
})().catch(error => { console.error(error); process.exitCode = 1; });
