(() => {
  if (globalThis.__mailboxBridgeLoaded) return;
  globalThis.__mailboxBridgeLoaded = true;
  let timer = null;
  let bodyTimer = null;
  let bodyDownloadsEnabled = false;
  let allowedThreadIds = new Set();
  let lastBodySignature = '';
  let accountIdentityVerified = false;
  let lastSnapshotSignature = '';
  let lastSnapshotAt = 0;
  // Gmail's "show trimmed content" button toggles, and the same button sits in
  // the reply box. Click each expander once, and never inside a compose area.
  const expandedNodes = new WeakSet();
  const COMPOSE_SELECTOR = '[contenteditable="true"], [g_editable="true"], [role="dialog"], .M9, .ip, .aoI, .AD';
  function insideCompose(node) {
    const element = node?.nodeType === 1 ? node : node?.parentElement;
    return !!element?.closest?.(COMPOSE_SELECTOR);
  }
  function composeOpen() {
    const active = document.activeElement;
    if (active && (active.isContentEditable || insideCompose(active))) return true;
    return [...document.querySelectorAll('div[contenteditable="true"][g_editable="true"]')].some(node => node.offsetParent !== null);
  }
  const heyProvider = location.hostname === 'app.hey.com' ? globalThis.MailboxHeyProvider : null;

  // After an extension update the page keeps this copy next to the new one.
  // It can no longer talk to the extension, so it stops watching the page.
  function connected() {
    if (chrome.runtime?.id) return true;
    observer.disconnect();
    clearInterval(beat);
    clearTimeout(timer);
    clearTimeout(bodyTimer);
    return false;
  }
  function tell(message) { if (connected()) try { chrome.runtime.sendMessage(message); } catch (_) {} }
  function text(node) { return node ? (node.innerText || node.textContent || '').trim() : ''; }
  function notificationPermission() {
    const value = typeof Notification === 'undefined' ? 'unsupported' : Notification.permission;
    return ['granted', 'denied', 'default'].includes(value) ? value : 'unsupported';
  }
  function accountIndex() { const match = location.pathname.match(/\/mail\/u\/(\d+)/); return match ? match[1] : '0'; }
  function accountEmail() {
    const meta = document.querySelector('meta[name="og-profile-acct"]')?.getAttribute('content') || '';
    const metaMatch = meta.match(/[A-Z0-9._%+-]+@[A-Z0-9.-]+\.[A-Z]{2,}/i);
    if (metaMatch) { accountIdentityVerified = true; return metaMatch[0].toLowerCase(); }
    const candidates = [
      document.querySelector('a[aria-label*="Google Account"]'),
      document.querySelector('[data-email][aria-label*="Google"]'),
      document.querySelector('a[href*="SignOutOptions"]')
    ];
    for (const node of candidates) {
      const raw = `${node?.getAttribute('data-email') || ''} ${node?.getAttribute('aria-label') || ''}`;
      const match = raw.match(/[A-Z0-9._%+-]+@[A-Z0-9.-]+\.[A-Z]{2,}/i);
      if (match) { accountIdentityVerified = true; return match[0].toLowerCase(); }
    }
    return '';
  }
  function absoluteUrl(href) { try { return new URL(href, location.href).href; } catch (_) { return ''; } }
  function directLink(row) {
    const href = [...row.querySelectorAll('a[href]')].map(link => link.getAttribute('href') || '').find(value => /#(?:inbox|all|starred|important|sent|trash|spam|label\/[^/]+)\/[^/?#]+/.test(value));
    return href ? absoluteUrl(href) : '';
  }
  function rowThreadId(row) {
    const url = directLink(row);
    const fromUrl = threadIdFromUrl(url);
    if (fromUrl) return fromUrl;
    const own = row.getAttribute('data-thread-perm-id') || row.getAttribute('data-legacy-thread-id') || row.getAttribute('data-thread-id');
    const nested = row.querySelector('[data-thread-perm-id], [data-legacy-thread-id], [data-thread-id]');
    return String(own || nested?.getAttribute('data-thread-perm-id') || nested?.getAttribute('data-legacy-thread-id') || nested?.getAttribute('data-thread-id') || '').replace(/^#/, '');
  }
  function threadIdFromUrl(url) {
    try {
      const hash = new URL(url, location.href).hash.replace(/^#/, '');
      const parts = hash.split('/').filter(Boolean);
      return parts.length > 1 ? parts[parts.length - 1].split('?')[0] : '';
    } catch (_) { return ''; }
  }
  function rowSnapshot(row) {
    const direct = directLink(row);
    const threadId = rowThreadId(row);
    const url = direct || (threadId ? `https://mail.google.com/mail/u/${accountIndex()}/#inbox/${threadId}` : '');
    const dateNode = row.querySelector('.xW span[title], .xW[title], .xW span, .xW');
    const exactDate = dateNode?.getAttribute?.('datetime') || dateNode?.getAttribute?.('title') || '';
    const dateTimestamp = Date.parse(exactDate);
    return {
      from: text(row.querySelector('.yP, .zF, [email]')),
      subject: text(row.querySelector('.bog, [data-thread-id] .bog')),
      snippet: text(row.querySelector('.y2')),
      date: text(dateNode),
      dateTimestamp: Number.isFinite(dateTimestamp) ? dateTimestamp : 0,
      unread: row.classList.contains('zE') || row.getAttribute('aria-label')?.toLowerCase().includes('unread') || false,
      threadId,
      url
    };
  }
  // Mutation bursts would otherwise start a native host for every keystroke.
  function sendSnapshot(data, force) {
    const signature = JSON.stringify(data);
    if (!force && signature === lastSnapshotSignature && Date.now() - lastSnapshotAt < 25000) return;
    lastSnapshotSignature = signature;
    lastSnapshotAt = Date.now();
    tell({ type: 'mailbox-snapshot', data });
  }
  function snapshotInbox(force) {
    if (heyProvider) {
      const data = heyProvider.snapshotInbox(document, location.href);
      data.notificationPermission = notificationPermission();
      if (!data.signedOut && data.account) sendSnapshot(data, force);
      return;
    }
    const rows = [...document.querySelectorAll('tr[role="row"], tr.zA, div[role="row"]')];
    const emails = [];
    const seen = new Set();
    for (const row of rows) {
      const item = rowSnapshot(row);
      const key = item.threadId || item.url || `${item.from}\0${item.subject}\0${item.date}`;
      if (!item.subject || seen.has(key)) continue;
      seen.add(key); emails.push(item);
    }
    sendSnapshot({ account: accountEmail(), accountVerified: accountIdentityVerified, index: accountIndex(), notificationPermission: notificationPermission(), unread: emails.filter(item => item.unread).length, emails }, force);
  }
  function currentThreadId() { return heyProvider ? heyProvider.threadIdFromUrl(location.href) : threadIdFromUrl(location.href); }
  function expandConversation() {
    if (heyProvider || composeOpen()) return false;
    let clicked = false;
    for (const node of [...document.querySelectorAll('.adx[role="button"], .ajR')].slice(0, 30)) {
      if (expandedNodes.has(node) || node.offsetParent === null || insideCompose(node) || node.getAttribute('aria-expanded') === 'true') continue;
      expandedNodes.add(node);
      try { node.click(); clicked = true; } catch (_) {}
    }
    return clicked;
  }
  function conversationSnapshot() {
    const threadId = currentThreadId();
    if (!threadId || !bodyDownloadsEnabled || !allowedThreadIds.has(threadId)) return null;
    if (heyProvider) return heyProvider.conversationSnapshot(document, location.href, heyProvider.snapshotInbox(document, location.href));
    const containers = [...document.querySelectorAll('div.adn.ads')];
    const messages = containers.map(container => {
      const body = container.querySelector('.a3s.aiL, .ii.gt .a3s, .a3s');
      const sender = container.querySelector('.gD[email], [email].gD, .gD');
      const date = container.querySelector('.g3[title], .g3');
      return {
        messageId: container.getAttribute('data-legacy-message-id') || container.getAttribute('data-message-id') || body?.getAttribute('data-message-id') || '',
        from: sender?.getAttribute('email') || text(sender),
        date: date?.getAttribute('title') || text(date),
        text: text(body)
      };
    }).filter(message => message.text);
    if (!messages.length) return null;
    const collapsed = [...document.querySelectorAll('.adx[role="button"]')].some(node => node.offsetParent !== null);
    return { account: accountEmail(), accountVerified: accountIdentityVerified, index: accountIndex(), threadId, url: location.href, messages, complete: !collapsed && messages.length === containers.length, capturedAt: Date.now() };
  }
  function publishConversation() {
    if (!bodyDownloadsEnabled) return;
    if (expandConversation()) {
      clearTimeout(bodyTimer);
      bodyTimer = setTimeout(publishConversation, 700);
      return;
    }
    const data = conversationSnapshot();
    if (!data) return;
    const signature = JSON.stringify({ threadId: data.threadId, complete: data.complete, messages: data.messages });
    if (signature === lastBodySignature) return;
    lastBodySignature = signature;
    tell({ type: 'mailbox-thread-body', data });
  }
  let forceNext = false;
  function publish(force = false) {
    if (!connected()) return;
    forceNext = forceNext || force === true;
    clearTimeout(timer);
    timer = setTimeout(() => { const forced = forceNext; forceNext = false; snapshotInbox(forced); publishConversation(); }, 250);
  }
  const sleep = ms => new Promise(resolve => setTimeout(resolve, ms));
  const visible = node => node.offsetParent !== null;
  // Gmail swaps the thread id in the address for one of its own as soon as the
  // conversation opens, and until then the page still shows the previous one.
  // So the open thread is recognised by what the page says: its heading, or its
  // first message, which shares the id of the thread. The address only counts
  // when the page names nothing.
  function threadIsOpen(threadId) {
    const names = [...document.querySelectorAll('h2[data-legacy-thread-id], h2[data-thread-perm-id], div.adn[data-legacy-message-id]')].filter(visible);
    if (!names.length || !/^[a-f0-9]{1,16}$/.test(threadId)) return !!threadId && threadIdFromUrl(location.href) === threadId;
    const permanent = `thread-f:${BigInt(`0x${threadId}`)}`;
    return names.some(node => node.getAttribute('data-legacy-thread-id') === threadId
      || node.getAttribute('data-thread-perm-id') === permanent
      || node.getAttribute('data-legacy-message-id') === threadId);
  }
  const squash = value => String(value || '').replace(/\s+/g, ' ').trim();
  // A click for controls that only listen to the separate mouse events.
  function press(node) {
    for (const type of ['mouseover', 'mousedown', 'mouseup', 'click']) node.dispatchEvent(new MouseEvent(type, { bubbles: true, cancelable: true, view: window, button: 0 }));
  }
  // Fill the reply box for a reply prepared in Mailbox. Gmail only: HEY keeps
  // the text on the clipboard. The message is left for the user to review.
  // Resolves to '' when the text is in place, or to the step that failed.
  async function composeReply(threadId, value) {
    if (heyProvider) return 'provider';
    const wanted = squash(value);
    const deadline = Date.now() + 25000;
    let step = 'thread';
    let clicks = 0;
    let clickedAt = 0;
    while (Date.now() < deadline) {
      if (!threadIsOpen(threadId)) step = 'thread';
      else {
        // Only the box inside the conversation: a separate compose window may
        // be open for somebody else.
        const editor = [...document.querySelectorAll('[role="main"] div[contenteditable="true"][g_editable="true"]')].find(visible);
        if (editor) {
          step = 'text';
          // Pressing Mailbox's button twice must not paste the text twice.
          if (!wanted || squash(editor.innerText).includes(wanted)) return '';
          editor.focus();
          value.split(/\r?\n/).forEach((line, index) => {
            if (index > 0) document.execCommand('insertLineBreak');
            if (line) document.execCommand('insertText', false, line);
          });
          // Gmail may still be building the box, so look again before saying it is done.
          await sleep(600);
          if (editor.isConnected && squash(editor.innerText).includes(wanted)) return '';
          if (editor.isConnected && squash(editor.innerText)) return step;
          continue;
        }
        step = 'button';
        const button = [...document.querySelectorAll('[role="main"] .ams.bkH')].filter(visible).pop();
        if (button && clicks < 2 && Date.now() - clickedAt > 3000) {
          if (clicks === 0) button.click(); else press(button);
          clicks++;
          clickedAt = Date.now();
        }
      }
      await sleep(250);
    }
    return step;
  }
  chrome.runtime.onMessage.addListener((message, sender, sendResponse) => {
    if (message?.type === 'mailbox-compose-reply' && typeof message.text === 'string') {
      composeReply(String(message.threadId || ''), message.text.slice(0, 200000)).then(failed => sendResponse({ ok: !failed, failed }), () => sendResponse({ ok: false, failed: 'page' }));
      return true;
    }
    if (message?.type === 'mailbox-refresh') publish(true);
    if (message?.type === 'mailbox-body-policy') {
      bodyDownloadsEnabled = message.enabled === true;
      allowedThreadIds = new Set((message.allowedThreadIds || []).map(value => String(value).replace(/^#/, '')));
      if (!bodyDownloadsEnabled) lastBodySignature = '';
      publishConversation();
    }
  });
  // Typing in a compose or reply box changes nothing Mailbox reads.
  const observer = new MutationObserver(records => { if (!records.every(record => insideCompose(record.target))) publish(); });
  observer.observe(document.documentElement, { childList: true, subtree: true, attributes: true, attributeFilter: ['class', 'aria-expanded'] });
  window.addEventListener('hashchange', () => { lastBodySignature = ''; publish(); });
  document.addEventListener('turbo:load', () => { lastBodySignature = ''; publish(); });
  const beat = setInterval(() => publish(true), 30000);
  publish(true);
})();
