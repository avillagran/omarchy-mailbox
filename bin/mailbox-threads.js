// One name per Gmail thread. The feed gives a decimal number and Gmail's page
// the same number in hexadecimal, which is also the form its links accept.
function canonicalThread(value) {
  const id = String(value ?? '').slice(0, 256).replace(/^#/, '').replace(/^thread-[af]:/, '');
  if (!/^[1-9]\d{16,19}$/.test(id)) return id;
  const number = BigInt(id);
  return number < (1n << 64n) ? number.toString(16).padStart(16, '0') : id;
}
function decimalThread(value) {
  const id = canonicalThread(value);
  return /^[0-9a-f]{16}$/.test(id) ? BigInt(`0x${id}`).toString() : '';
}
function clip(value, max) { return String(value ?? '').slice(0, max); }
function keyFor(message) {
  if (message.threadId) return `thread:${canonicalThread(message.threadId)}`;
  if (message.url) return `url:${clip(message.url, 2048)}`;
  return `row:${clip(message.from, 512)}\u0000${clip(message.subject, 1024)}\u0000${clip(message.date, 128)}`;
}
function accountMessages(account) {
  const rows = Array.isArray(account?.emails) ? account.emails : (Array.isArray(account?.messages) ? account.messages : []);
  const byKey = new Map();
  for (const stored of rows) {
    const row = { ...stored, firstSeenAt: Number(stored.firstSeenAt || stored.lastSeenAt || Date.now()), lastSeenAt: Number(stored.lastSeenAt || stored.firstSeenAt || Date.now()) };
    const threadId = canonicalThread(row.threadId);
    if (threadId && threadId !== row.threadId) {
      row.url = String(row.url || '').replace(row.threadId, threadId);
      row.threadId = threadId;
    }
    row.key = threadId ? keyFor(row) : row.key || keyFor(row);
    // Earlier versions kept the feed's copy and the page's copy of a message.
    const twin = byKey.get(row.key);
    if (!twin) { byKey.set(row.key, row); continue; }
    const [older, newer] = twin.lastSeenAt <= row.lastSeenAt ? [twin, row] : [row, twin];
    byKey.set(row.key, { ...older, ...newer, firstSeenAt: Math.min(older.firstSeenAt, newer.firstSeenAt), ...(newer.body || !older.body ? {} : { body: older.body, bodyState: older.bodyState }) });
  }
  return [...byKey.values()];
}
module.exports = { canonicalThread, decimalThread, keyFor, accountMessages };
