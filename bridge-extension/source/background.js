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
const answered = new Set();
async function fetchBounded(url, limit, credentials) {
  const controller = new AbortController();
  const timer = setTimeout(() => controller.abort(), 12000);
  try {
    const response = await fetch(url, { credentials, cache: 'no-store', signal: controller.signal });
    const { protocol, hostname } = new URL(response.url);
    if (protocol !== 'https:' || (hostname !== 'mail.google.com' && !hostname.endsWith('.googleusercontent.com'))) return { state: 'signed-out' };
    if (!response.ok || !response.body) return { state: [401, 403].includes(response.status) ? 'signed-out' : 'unavailable' };
    const reader = response.body.getReader(), chunks = [];
    let size = 0;
    while (true) {
      const { done, value } = await reader.read();
      if (done) break;
      size += value.byteLength;
      if (size > limit) { reader.cancel().catch(() => {}); return { state: 'too-large' }; }
      chunks.push(value);
    }
    return { state: 'ok', blob: new Blob(chunks) };
  } catch (_) { return { state: controller.signal.aborted ? 'timeout' : 'network-error' }; }
  finally { clearTimeout(timer); }
}
// Gmail's print page: one conversation, no script run, never marked as read.
async function fetchConversation(target) {
  const page = await fetchBounded(`https://mail.google.com/mail/u/${target.index}/?ui=2&view=pt&search=all&permthid=thread-f:${target.thread}`, PAGE_LIMIT, 'include');
  return page.state === 'ok' ? { state: 'ok', html: await page.blob.text() } : { state: page.state };
}
function imageUrl(target, item) {
  if (item.kind === 'remote') return /^https:\/\/(?:ci|lh)\d\.googleusercontent\.com\/(?:meips|proxy|mail-sig)\//.test(item.url) ? item.url : '';
  if (!/^[0-9a-f]{12,20}$/.test(item.th) || !/^[0-9]+(?:\.[0-9]+){0,6}$/.test(item.attid)) return '';
  const query = new URLSearchParams({ ui: '2', view: 'att', th: item.th, attid: item.attid, disp: target.size === 'full' ? 'inline' : 'thd', realattid: item.realattid || '', safe: '1', zw: '' });
  return `https://mail.google.com/mail/u/${target.index}/?${query}`;
}
// Decoding happens here, inside the browser's sandbox. Only a fresh copy with a
// bounded size leaves it, never the bytes a sender chose.
async function safePicture(blob, side) {
  const bitmap = await createImageBitmap(blob);
  try {
    if (!bitmap.width || !bitmap.height || bitmap.width * bitmap.height > 100e6) throw new Error('Unsupported size');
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
    return await canvas.convertToBlob({ type: 'image/jpeg', quality: 0.9 });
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
  const original = await fetchBounded(url, IMAGE_LIMIT, item.kind === 'remote' ? 'omit' : 'include');
  if (original.state !== 'ok') return false;
  const picture = await safePicture(original.blob, target.size === 'full' ? 2560 : 480);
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
    const queue = target.items.slice(0, 24);
    let done = 0;
    const work = async () => { while (queue.length) if (await fetchPicture(target, queue.shift()).catch(() => false)) done++; };
    await Promise.all([work(), work(), work(), work()]);
    await nativeRequest({ type: 'mailbox-fetch-result', id: target.id, state: done ? 'ok' : 'failed' });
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
  if (message?.type === "mailbox-force-capture") { requestSnapshots(); pollInboxFeeds(); return; }
  if (!message?.data || (message.type !== "mailbox-snapshot" && message.type !== "mailbox-thread-body")) return;
  sendNative({ type: message.type, ...message.data }, response => {
    if (message.type !== "mailbox-snapshot" || !sender.tab?.id || !response?.ok) return;
    chrome.tabs.sendMessage(sender.tab.id, {
      type: "mailbox-body-policy",
      enabled: response.bodyDownloadsEnabled === true,
      allowedThreadIds: response.allowedThreadIds || []
    }, () => void chrome.runtime.lastError);
  });
});
