const HOST = "io.github.avillagran.mailbox";
const GMAIL_URL = "https://mail.google.com/*";
const HEY_URL = "https://app.hey.com/*";
const SUPPORTED_URLS = [GMAIL_URL, HEY_URL];
let feedPollRunning = false;

function nativeRequest(message) {
  return new Promise(resolve => {
    const timer = setTimeout(() => resolve(null), 10000);
    sendNative(message, response => { clearTimeout(timer); resolve(response); });
  });
}

// Browser sends its existing session cookies itself. Never extract or export
// cookies, and never open a mail page to collect previews or renew a session.
async function fetchInboxFeed(index) {
  const controller = new AbortController();
  const timer = setTimeout(() => controller.abort(), 7000);
  let reader;
  try {
    const response = await fetch(`https://mail.google.com/mail/u/${index}/feed/atom`, {
      credentials: 'include', cache: 'no-store', redirect: 'manual', signal: controller.signal
    });
    if (response.type === 'opaqueredirect' || [301, 302, 303, 307, 308, 401, 403].includes(response.status)) return { state: 'signed-out' };
    if (!response.ok || !response.body) return { state: 'unavailable' };
    if (Number(response.headers.get('content-length') || 0) > 256 * 1024) return { state: 'too-large' };
    reader = response.body.getReader();
    const chunks = [];
    let size = 0;
    while (true) {
      const { done, value } = await reader.read();
      if (done) break;
      size += value.byteLength;
      if (size > 256 * 1024) return { state: 'too-large' };
      chunks.push(value);
    }
    const bytes = new Uint8Array(size);
    let offset = 0;
    for (const chunk of chunks) { bytes.set(chunk, offset); offset += chunk.byteLength; }
    return { state: 'ok', xml: new TextDecoder('utf-8', { fatal: true }).decode(bytes) };
  } catch (_) { return { state: controller.signal.aborted ? 'timeout' : 'network-error' }; }
  finally {
    controller.abort();
    if (reader) reader.cancel().catch(() => {});
    clearTimeout(timer);
  }
}

async function pollInboxFeeds() {
  if (feedPollRunning) return;
  feedPollRunning = true;
  try {
    const config = await nativeRequest({ type: 'mailbox-feed-targets' });
    const targets = Array.isArray(config?.targets) ? config.targets.slice(0, 16) : [];
    // Each fetch finishes within 7s; a bounded batch avoids overlapping alarms.
    for (let start = 0; start < targets.length; start += 4) {
      const results = await Promise.all(targets.slice(start, start + 4).map(async target => {
        if (!/^\d{1,3}$/.test(String(target.index)) || typeof target.account !== 'string' || target.account.length > 320) return null;
        const result = await fetchInboxFeed(String(target.index));
        return { type: 'mailbox-feed-result', account: target.account, index: String(target.index), ...result };
      }));
      for (const result of results) if (result) await nativeRequest(result);
    }
  } finally { feedPollRunning = false; }
}

// A sleeping native process says when the panel wants a message, so it opens
// right away instead of at the next minute's check. Nothing is fetched until then.
let watchPort = null;
function watchPanel() {
  if (watchPort) return;
  try {
    const port = chrome.runtime.connectNative(HOST);
    watchPort = port;
    port.onMessage.addListener(message => { if (message?.type === 'mailbox-wake') answerPanel(); });
    port.onDisconnect.addListener(() => { void chrome.runtime.lastError; if (watchPort === port) watchPort = null; });
    port.postMessage({ type: 'mailbox-watch' });
  } catch (_) { watchPort = null; }
}

const PAGE_LIMIT = 2 * 1024 * 1024;
const IMAGE_LIMIT = 25 * 1024 * 1024;
const PICTURE_PIXELS = 64e6;
const PICTURE_BYTES = 8 * 1024 * 1024;
const answered = new Set();
// What each request may reach. Only an attachment is expected to redirect, to
// the server Google keeps them on; anywhere else a redirect is refused.
const PAGE = { limit: PAGE_LIMIT, credentials: 'include', redirect: 'manual', host: /^mail\.google\.com$/ };
const ATTACHMENT = { limit: IMAGE_LIMIT, credentials: 'include', redirect: 'follow', host: /^(?:mail\.google|mail-attachment\.googleusercontent)\.com$/ };
const LINKED = { limit: IMAGE_LIMIT, credentials: 'omit', redirect: 'manual', host: /^(?:ci|lh)[3-6]\.googleusercontent\.com$/ };
async function fetchBounded(url, { limit, credentials, redirect, host }) {
  const controller = new AbortController();
  const timer = setTimeout(() => controller.abort(), 12000);
  try {
    const response = await fetch(url, { credentials, redirect, cache: 'no-store', signal: controller.signal });
    if (response.type === 'opaqueredirect') return { state: 'signed-out' };
    const { protocol, hostname } = new URL(response.url);
    if (protocol !== 'https:' || !host.test(hostname)) return { state: 'signed-out' };
    if (!response.ok || !response.body) return { state: [401, 403].includes(response.status) ? 'signed-out' : 'unavailable' };
    if (Number(response.headers.get('content-length') || 0) > limit) return { state: 'too-large' };
    const reader = response.body.getReader(), chunks = [];
    let size = 0;
    while (true) {
      const { done, value } = await reader.read();
      if (done) break;
      size += value.byteLength;
      if (size > limit) return { state: 'too-large' };
      chunks.push(value);
    }
    return { state: 'ok', blob: new Blob(chunks) };
  } catch (_) { return { state: controller.signal.aborted ? 'timeout' : 'network-error' }; }
  finally { clearTimeout(timer); controller.abort(); }
}
// Gmail's print page: one conversation, no script run, never marked as read.
async function fetchConversation(target) {
  const page = await fetchBounded(`https://mail.google.com/mail/u/${target.index}/?ui=2&view=pt&search=all&permthid=thread-f:${target.thread}`, PAGE);
  return page.state === 'ok' ? { state: 'ok', html: await page.blob.text() } : { state: page.state };
}
function imageUrl(target, item) {
  if (item.kind === 'remote') {
    let url;
    try { url = new URL(item.url); } catch (_) { return ''; }
    // Read back after parsing, so "../" cannot leave these folders.
    return url.protocol === 'https:' && !url.port && !url.username && LINKED.host.test(url.hostname) && /^\/(?:meips|proxy|mail-sig)\//.test(url.pathname) ? url.href : '';
  }
  if (!/^[0-9a-f]{12,20}$/.test(item.th) || !/^[0-9]+(?:\.[0-9]+){0,6}$/.test(item.attid)) return '';
  const query = new URLSearchParams({ ui: '2', view: 'att', th: item.th, attid: item.attid, disp: target.size === 'full' ? 'inline' : 'thd', realattid: item.realattid || '', safe: '1', zw: '' });
  return `https://mail.google.com/mail/u/${target.index}/?${query}`;
}
// The size a picture declares, read before anything decodes it: a small file
// can claim to be enormous. Null for a format Mailbox does not show.
function declaredSize(bytes) {
  const view = new DataView(bytes.buffer, bytes.byteOffset, bytes.byteLength);
  const name = (at, length) => String.fromCharCode(...bytes.subarray(at, at + length));
  if (bytes.length < 32) return null;
  if (view.getUint32(0) === 0x89504e47) return [view.getUint32(16), view.getUint32(20)];
  if (name(0, 4) === 'GIF8') return [view.getUint16(6, true), view.getUint16(8, true)];
  if (name(0, 2) === 'BM') return [Math.abs(view.getInt32(18, true)), Math.abs(view.getInt32(22, true))];
  if (name(0, 4) === 'RIFF' && name(8, 4) === 'WEBP') {
    const kind = name(12, 4), three = at => view.getUint16(at, true) + (bytes[at + 2] << 16);
    if (kind === 'VP8X') return [1 + three(24), 1 + three(27)];
    if (kind === 'VP8L') { const bits = view.getUint32(21, true); return [1 + (bits & 0x3fff), 1 + ((bits >>> 14) & 0x3fff)]; }
    return kind === 'VP8 ' ? [view.getUint16(26, true) & 0x3fff, view.getUint16(28, true) & 0x3fff] : null;
  }
  if (name(4, 8) === 'ftypavif') {
    // Every image inside the file declares its own size; the largest counts.
    let size = null;
    for (let at = 12; at + 16 < Math.min(bytes.length, 65536); at++) {
      if (name(at, 4) !== 'ispe') continue;
      const found = [view.getUint32(at + 8), view.getUint32(at + 12)];
      if (!size || found[0] * found[1] > size[0] * size[1]) size = found;
    }
    return size;
  }
  if (view.getUint16(0) !== 0xffd8) return null;
  for (let at = 2; at + 9 < bytes.length && bytes[at] === 0xff;) {
    const marker = bytes[at + 1];
    if (marker === 0xff) { at++; continue; }
    if (marker >= 0xc0 && marker <= 0xcf && ![0xc4, 0xc8, 0xcc].includes(marker)) return [view.getUint16(at + 7), view.getUint16(at + 5)];
    if (marker === 0xda) return null;
    at += 2 + view.getUint16(at + 2);
  }
  return null;
}
// At most this many at a time, however many messages and pictures were asked.
function limiter(room) {
  const waiting = [];
  return async work => {
    if (room > 0) room--; else await new Promise(resolve => waiting.push(resolve));
    try { return await work(); } finally { const next = waiting.shift(); if (next) next(); else room++; }
  };
}
const downloading = limiter(4), decoding = limiter(1);
// Decoding happens here, inside the browser's sandbox. Only a fresh copy with a
// bounded size leaves it, never the bytes a sender chose.
async function safePicture(blob, side) {
  const [width, height] = declaredSize(new Uint8Array(await blob.arrayBuffer())) || [0, 0];
  if (!width || !height || width * height > PICTURE_PIXELS) throw new Error('Unsupported picture');
  const bitmap = await createImageBitmap(blob);
  try {
    if (!bitmap.width || !bitmap.height || bitmap.width * bitmap.height > PICTURE_PIXELS) throw new Error('Unsupported size');
    const scale = Math.min(1, side / Math.max(bitmap.width, bitmap.height));
    const canvas = new OffscreenCanvas(Math.max(1, Math.round(bitmap.width * scale)), Math.max(1, Math.round(bitmap.height * scale)));
    const context = canvas.getContext('2d');
    context.imageSmoothingQuality = 'high';
    context.drawImage(bitmap, 0, 0, canvas.width, canvas.height);
    const png = await canvas.convertToBlob({ type: 'image/png' });
    if (png.size <= 4 * 1024 * 1024) return png;
    context.globalCompositeOperation = 'destination-over';
    context.fillStyle = '#ffffff';
    context.fillRect(0, 0, canvas.width, canvas.height);
    const jpeg = await canvas.convertToBlob({ type: 'image/jpeg', quality: 0.9 });
    if (jpeg.size > PICTURE_BYTES) throw new Error('Picture too large');
    return jpeg;
  } finally { bitmap.close(); }
}
async function base64(blob) {
  const bytes = new Uint8Array(await blob.arrayBuffer());
  let text = '';
  for (let at = 0; at < bytes.length; at += 32768) text += String.fromCharCode(...bytes.subarray(at, at + 32768));
  return btoa(text);
}
async function fetchPicture(target, item) {
  const url = imageUrl(target, item);
  if (!url) return false;
  const original = await fetchBounded(url, item.kind === 'remote' ? LINKED : ATTACHMENT);
  if (original.state !== 'ok') return false;
  const picture = await decoding(() => safePicture(original.blob, target.size === 'full' ? 2560 : 480));
  const saved = await nativeRequest({ type: 'mailbox-fetch-image', id: target.id, key: item.key, data: await base64(picture) });
  return saved?.ok === true;
}
async function answerPanel() {
  const next = await nativeRequest({ type: 'mailbox-fetch-next' });
  const targets = (Array.isArray(next?.targets) ? next.targets : []).slice(0, 8);
  await Promise.all(targets.map(async target => {
    if (answered.has(target.id) || !/^\d{1,3}$/.test(target.index) || !/^\d{1,20}$/.test(target.thread)) return;
    answered.add(target.id);
    if (answered.size > 200) answered.delete(answered.values().next().value);
    if (target.kind !== 'images') {
      await nativeRequest({ type: 'mailbox-fetch-result', id: target.id, ...await fetchConversation(target) });
      return;
    }
    const saved = await Promise.all(target.items.slice(0, 24).map(item => downloading(() => fetchPicture(target, item)).catch(() => false)));
    await nativeRequest({ type: 'mailbox-fetch-result', id: target.id, state: saved.includes(true) ? 'ok' : 'failed' });
  }));
}

function isSupportedUrl(url) {
  return String(url || "").startsWith("https://mail.google.com/") || String(url || "").startsWith("https://app.hey.com/");
}

function sendNative(message, callback = () => {}) {
  chrome.runtime.sendNativeMessage(HOST, message, response => {
    if (chrome.runtime.lastError) { callback(null); return; }
    callback(response || null);
  });
}
function refreshTab(tabId) {
  chrome.tabs.sendMessage(tabId, { type: "mailbox-refresh" }, () => {
    if (!chrome.runtime.lastError) return;
    chrome.scripting.executeScript({ target: { tabId }, files: ["hey-provider.js", "content.js"] }, () => {
      void chrome.runtime.lastError;
      chrome.tabs.sendMessage(tabId, { type: "mailbox-refresh" }, () => void chrome.runtime.lastError);
    });
  });
}
function requestSnapshots() {
  chrome.tabs.query({ url: SUPPORTED_URLS }, tabs => {
    sendNative({ type: "bridge-diagnostics", bridgeVersion: chrome.runtime.getManifest().version, tabs: tabs.map(tab => ({ id: tab.id, url: tab.url || "", title: tab.title || "" })), capturedAt: Date.now() });
    for (const tab of tabs) refreshTab(tab.id);
  });
}
// Unpacked installs read files from the plugin folder, but the running copy
// only changes on reload. Reload once when the manifest on disk is newer, so a
// plugin update reaches the browser without a trip to chrome://extensions.
async function reloadIfUpdated() {
  try {
    const response = await fetch(chrome.runtime.getURL("manifest.json"), { cache: "no-store" });
    const onDisk = (await response.json()).version;
    if (onDisk && onDisk !== chrome.runtime.getManifest().version) chrome.runtime.reload();
  } catch (_) {}
}
function startupProbe() {
  reloadIfUpdated();
  sendNative({ type: "bridge-health", bridgeVersion: chrome.runtime.getManifest().version, capturedAt: Date.now() });
  chrome.alarms.create("mailbox-refresh", { periodInMinutes: 1 });
  requestSnapshots();
  pollInboxFeeds();
  watchPanel();
}
chrome.runtime.onStartup.addListener(startupProbe);
chrome.runtime.onInstalled.addListener(startupProbe);
chrome.alarms.onAlarm.addListener(alarm => { if (alarm.name === "mailbox-refresh") { reloadIfUpdated(); requestSnapshots(); pollInboxFeeds(); watchPanel(); } });
chrome.tabs.onUpdated.addListener((tabId, change, tab) => {
  if ((change.status === "complete" || change.url) && isSupportedUrl(tab.url || change.url)) refreshTab(tabId);
});

chrome.runtime.onMessage.addListener((message, sender) => {
  if (sender.id !== chrome.runtime.id) return;
  if (message?.type === "mailbox-force-capture") {
    if (String(sender.url || "").startsWith(chrome.runtime.getURL("refresh.html"))) { requestSnapshots(); pollInboxFeeds(); }
    return;
  }
  // Mail comes only from the top frame of a Gmail or HEY page, and it cannot
  // turn itself into another kind of message.
  if (sender.frameId !== 0 || !isSupportedUrl(sender.url)) return;
  if (!message?.data || (message.type !== "mailbox-snapshot" && message.type !== "mailbox-thread-body")) return;
  sendNative({ ...message.data, type: message.type }, response => {
    if (message.type !== "mailbox-snapshot" || !sender.tab?.id || !response?.ok) return;
    chrome.tabs.sendMessage(sender.tab.id, {
      type: "mailbox-body-policy",
      enabled: response.bodyDownloadsEnabled === true,
      allowedThreadIds: response.allowedThreadIds || []
    }, () => void chrome.runtime.lastError);
  });
});
// Also after the browser put this worker to sleep and woke it again.
watchPanel();
