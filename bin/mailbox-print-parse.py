#!/usr/bin/env python3
"""Turn Gmail's print page of one conversation into plain text.

Reads the page on stdin and writes JSON. No network. Markup never leaves this
process: only text, attachment names and validated image references do.
"""
import json
import re
import sys
from html.parser import HTMLParser
from urllib.parse import parse_qs, urlsplit

MAX_BYTES = 2 * 1024 * 1024
MAX_MESSAGES = 200
MAX_ITEMS = 60
VOID = {'area', 'base', 'br', 'col', 'embed', 'hr', 'img', 'input', 'link', 'meta', 'source', 'track', 'wbr'}
BLOCK = {'address', 'article', 'aside', 'blockquote', 'center', 'div', 'dl', 'dt', 'dd', 'fieldset', 'footer', 'form',
         'h1', 'h2', 'h3', 'h4', 'h5', 'h6', 'header', 'hr', 'li', 'main', 'nav', 'ol', 'p', 'pre', 'section', 'table', 'tr', 'ul'}
SPACED = {'p', 'h1', 'h2', 'h3', 'h4', 'h5', 'h6', 'blockquote', 'ul', 'ol', 'table'}
SILENT = {'script', 'style', 'title', 'noscript', 'template', 'svg', 'math', 'object', 'select', 'textarea'}
HIDDEN = re.compile(r'display\s*:\s*none|visibility\s*:\s*hidden|font-size\s*:\s*0(?:px|pt|em)?\s*(?:;|!|$)', re.I)
INVISIBLE = re.compile('[\u00ad\u034f\u061c\u115f\u1160\u17b4\u17b5\u180e\u200b-\u200f\u202a-\u202e\u2060-\u206f\ufeff]')
ADDRESS = re.compile(r'<?\s*([A-Z0-9._%+\'-]+@[A-Z0-9.-]+\.[A-Z]{2,})\s*>?', re.I)
# Google's own copies only, and no path that climbs out of them.
REMOTE = re.compile(r'https://(?:ci|lh)[3-6]\.googleusercontent\.com/(?:meips|proxy|mail-sig)/(?!.*\.\.)(?!.*%2e)[A-Za-z0-9_=.,~%&?/+-]{16,4000}\Z', re.I)


def flat(text):
    return re.sub(r'\s+', ' ', INVISIBLE.sub('', text)).strip()


class Letter:
    """Collects text the way a reader would see it."""

    def __init__(self):
        self.out, self.size, self.pending, self.space = [], 0, 0, False

    def line(self, count):
        self.pending, self.space = max(self.pending, count), False

    def add(self, text, keep=False):
        text = INVISIBLE.sub('', text).replace('\r', '')
        if keep:
            if text:
                self.put(text)
            return
        for index, word in enumerate(re.split(r'[ \t\n\f\u00a0]+', text)):
            if index:
                self.space = True
            if word:
                self.put(word)

    def put(self, text):
        if self.out:
            if self.pending:
                text = '\n' * self.pending + text
            elif self.space:
                text = ' ' + text
        self.pending, self.space = 0, False
        self.out.append(text)
        self.size += len(text)

    def text(self):
        return re.sub(r'\n{3,}', '\n\n', ''.join(self.out)).strip()


class Page(HTMLParser):
    def __init__(self):
        super().__init__(convert_charrefs=True)
        self.stack, self.open, self.silent, self.pre = [], {}, 0, 0
        # Depth of the element that holds what the sender wrote; 0 outside it.
        self.letter = 0
        self.tables, self.message, self.level, self.zone = 0, None, 0, ''
        self.intro, self.messages, self.files_level = '', [], 0
        self.file = None

    # -- structure
    def handle_starttag(self, tag, attrs):
        attrs = {key: value or '' for key, value in attrs}
        names = attrs.get('class', '').split()
        if tag not in VOID:
            quiet = tag in SILENT or bool(self.message and self.zone == 'body' and HIDDEN.search(attrs.get('style', '')))
            self.stack.append((tag, quiet, tag == 'pre'))
            self.open[tag] = self.open.get(tag, 0) + 1
            self.silent += quiet
            self.pre += tag == 'pre'
        if tag == 'table':
            self.tables += 1
            if self.message is None and 'message' in names and len(self.messages) < MAX_MESSAGES:
                self.message = dict(sender='', date='', to='', letter=Letter(), images=[], files=[])
                self.level, self.zone = self.tables, 'sender'
                return
        if self.message is None or self.silent:
            return
        if self.tables == self.level:
            # The first cell names the sender, the second gives the date.
            if tag == 'td' and self.zone == 'sender' and self.message['sender'].strip():
                self.zone = 'date'
            elif 'recipient' in names:
                self.zone = 'to'
            return
        if tag == 'table' and self.tables == self.level + 1:
            self.zone = 'body'
            return
        if tag == 'div' and self.zone == 'body' and not self.letter:
            self.letter = len(self.stack)
        # Gmail lists the attachments after the letter, never inside it.
        if tag == 'table' and 'att' in names and not self.files_level and not self.letter:
            self.files_level, self.zone = self.tables, 'files'
        if self.zone == 'files':
            self.attachment(tag, attrs)
        elif self.zone == 'body':
            if tag == 'br':
                letter = self.message['letter']
                letter.pending, letter.space = min(letter.pending + 1, 2), False
            elif tag == 'img':
                self.picture(attrs)
            elif tag in BLOCK:
                self.message['letter'].line(2 if tag in SPACED else 1)
                if tag == 'li':
                    self.message['letter'].put('•')
                    self.message['letter'].space = True
            elif tag in ('td', 'th'):
                self.message['letter'].space = True

    def handle_startendtag(self, tag, attrs):
        self.handle_starttag(tag, attrs)
        if tag not in VOID:
            self.handle_endtag(tag)

    def handle_endtag(self, tag):
        # Gmail leaves table rows and cells open, so close up to the match.
        if tag in VOID or not self.open.get(tag):
            return
        while self.stack:
            name, quiet, pre = self.stack.pop()
            self.silent -= quiet
            self.pre -= pre
            self.open[name] -= 1
            if len(self.stack) < self.letter:
                self.letter = 0
            if name == tag:
                break
        if tag == 'table':
            if self.message is not None and self.tables == self.files_level:
                self.files_level, self.zone, self.file = 0, 'body', None
            elif self.message is not None and self.tables == self.level:
                self.finish()
            self.tables -= 1
        if self.message is not None and self.zone == 'body' and tag in BLOCK and not self.silent:
            self.message['letter'].line(2 if tag in SPACED else 1)

    def handle_data(self, data):
        if self.silent:
            return
        if self.message is None:
            if not self.messages and len(self.intro) < 8192:
                self.intro += data[:8192 - len(self.intro)]
        elif self.zone in ('sender', 'date', 'to'):
            self.message[self.zone] = (self.message[self.zone] + data)[:2048]
        elif self.zone == 'body':
            self.message['letter'].add(data, self.pre > 0)
        elif self.file is not None and data.strip():
            key = 'name' if self.stack and self.stack[-1][0] == 'b' else 'size'
            self.file[key] = flat(self.file[key] + ' ' + data)[:256]

    # -- images and files
    def reference(self, address):
        """A mail.google.com attachment link, reduced to its identifiers."""
        try:
            parts = urlsplit(address)
            query = parse_qs(parts.query)
        except ValueError:
            return None
        if parts.netloc not in ('', 'mail.google.com') or query.get('view') not in (['att'], ['fimg']):
            return None
        ref = {key: query.get(key, [''])[0] for key in ('th', 'attid', 'realattid')}
        if not re.fullmatch(r'[0-9a-f]{12,20}', ref['th']) or not re.fullmatch(r'[0-9]+(?:\.[0-9]+){0,6}', ref['attid']):
            return None
        if not re.fullmatch(r'[A-Za-z0-9_.@+-]{0,256}', ref['realattid']):
            return None
        return ref

    def attachment(self, tag, attrs):
        if tag not in ('a', 'img'):
            return
        ref = self.reference(attrs.get('href') or attrs.get('src') or '')
        if not ref:
            return
        if self.file is None or self.file['ref'] != ref:
            if len(self.message['files']) >= MAX_ITEMS:
                return
            self.file = dict(ref=ref, name='', size='')
            self.message['files'].append(self.file)

    def picture(self, attrs):
        if len(self.message['images']) >= MAX_ITEMS:
            return
        def side(name):
            return int(attrs[name]) if re.fullmatch(r'[0-9]{1,5}', attrs.get(name, '')) else 0
        width, height = side('width'), side('height')
        if (width and width < 24) or (height and height < 24):
            return  # spacers and tracking pixels
        if HIDDEN.search(attrs.get('style', '')):
            return
        source, name = attrs.get('src', ''), flat(attrs.get('alt', ''))[:256]
        ref = self.reference(source)
        if ref:
            item = dict(kind='inline', name=name, **ref)
        else:
            address = source.split('#', 1)[0]
            if not REMOTE.match(address):
                return
            item = dict(kind='remote', name=name, url=address)
        if item not in self.message['images']:
            self.message['images'].append(item)

    def finish(self):
        raw = self.message
        self.message, self.zone, self.files_level, self.file = None, '', 0, None
        sender = flat(raw['sender'])
        address = ADDRESS.search(sender)
        name = flat(ADDRESS.sub('', sender)).strip('"')
        images, files = list(raw['images']), []
        shown = {(item.get('th'), item.get('attid')) for item in images}
        for item in raw['files']:
            entry = dict(name=item['name'] or 'attachment', size=item['size'], **item['ref'])
            if re.search(r'\.(?:png|jpe?g|gif|webp|bmp|avif|jfif)$', entry['name'], re.I):
                if (entry['th'], entry['attid']) not in shown:
                    images.append(dict(kind='attached', **entry))
            else:
                files.append(entry)
        self.messages.append(dict(**{'from': name or (address[1] if address else sender)}, address=address[1] if address else '',
                                  date=flat(raw['date'])[:128], to=flat(raw['to'])[:512], text=raw['letter'].text(),
                                  images=images, files=files))


def parse(raw):
    if len(raw) > MAX_BYTES:
        raise ValueError('too-large')
    page = Page()
    page.feed(raw.decode('utf-8'))
    page.close()
    if page.message is not None:
        page.finish()
    owner = ADDRESS.findall(page.intro)
    if not page.messages or not owner:
        raise ValueError('not-a-conversation')
    return dict(account=owner[0].lower(), messages=page.messages)


if __name__ == '__main__':
    try:
        print(json.dumps(parse(sys.stdin.buffer.read(MAX_BYTES + 1)), ensure_ascii=True))
    except (ValueError, UnicodeError, RecursionError) as error:
        print(error, file=sys.stderr)
        sys.exit(1)
