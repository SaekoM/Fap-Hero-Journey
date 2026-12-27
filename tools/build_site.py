"""Builds the project site into site/ from the guides in docs/tutorials/, CHANGELOG.md and tools/site/.

    python tools/build_site.py            # build; fails if a guide link cannot be resolved
    python tools/build_site.py --pictures # also list the guide pictures that are still missing

The guides are the one source: this script never edits them. Their `(LINK)` placeholders are resolved here
(see LinkMap), and a `📷 SCREENSHOT:` / `🎬 VIDEO:` line becomes a figure once a file for it exists in
tools/site/shots/ (the name each one wants is printed by --pictures). Needs Python 3.8+, nothing else.
"""
import html
import io
import json
import os
import re
import shutil
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
GUIDES_DIR = os.path.join(ROOT, 'docs', 'tutorials')
SOURCE_DIR = os.path.join(ROOT, 'tools', 'site')
OUT_DIR = os.path.join(ROOT, 'site')
REPO_URL = 'https://github.com/SaekoM/Fap-Hero-Journey'
DOWNLOAD_URL = REPO_URL + '/releases/latest'
ISSUES_URL = REPO_URL + '/issues'
# The community journey board: the same address the app opens (scripts/support/AppLinks.gd, FORUM_URL).
FORUM_URL = 'https://discuss.eroscripts.com/c/software/journeys/45'
# The Discord invite. While it is empty, links to the Discord are shown as plain words.
DISCORD_URL = 'https://discord.gg/7mm59JGZSp'
SITE_NAME = 'Fap Hero Journey'
# Where the site is published. Pages link to each other by relative paths; only the page-not-found page
# (which is shown at any address) and the link previews need the whole address.
SITE_URL = 'https://saekom.github.io/Fap-Hero-Journey/'
# The picture shown when a link to the site is pasted into Discord or a forum. No file, no picture.
PREVIEW_PICTURE = 'assets/img/preview.png'
PREVIEW_PICTURE_SIZE = (1200, 630)

# The four groups of guides, in the order the site lists them: folder, name, one line about it.
TRACKS = [
    ('player', 'Players', 'Set up the app, connect a device, get journeys and play.'),
    ('randomizer', 'Randomizer', 'Turn your own videos and scripts into instant runs.'),
    ('authoring', 'Learning Track', 'Build a journey, one chapter at a time.'),
    ('reference', 'Reference', 'Every field, by its on-screen name.'),
]
TRACK_NAMES = {folder: name for folder, name, _ in TRACKS}
# Reference pages have no numbers, so their order is kept here (the guide index's order). A page not named
# goes after these, by file name.
REFERENCE_ORDER = [
    'builder-tour', 'journey-settings', 'node-round', 'node-storyboard', 'node-fork', 'node-shop',
    'node-checkpoint', 'node-loop', 'preview-and-cut', 'boss-encounter', 'flags-and-counters', 'effect-catalog',
    'items', 'minigames', 'media-and-transcoding', 'troubleshooting',
]
# The reference page a Learning Track chapter leans on most, for the "Look it up" link beside its title.
CHAPTER_REFERENCE = {
    0: 'builder-tour', 1: 'node-round', 2: 'node-storyboard', 3: 'node-fork', 4: 'node-shop', 5: 'effect-catalog',
    6: 'flags-and-counters', 7: 'node-loop', 8: 'boss-encounter', 9: 'items', 10: 'journey-settings',
    13: 'minigames',
}
# A page's name in the chapter list, where the rule in Page.short picks the wrong half of its title.
SHORT_NAMES = {'player/07-in-game-controls': 'In-Game Controls'}
INDEX_KEY = 'index'
NOT_SITE_PAGES = {'MAINTAINING.md'}
MEDIA_MARKS = ('📷', '🎬')
PICTURE_KINDS = ('.png', '.jpg', '.jpeg', '.webp', '.gif', '.mp4', '.webm')
VIDEO_KINDS = ('.mp4', '.webm')


def read(path):
    return io.open(path, encoding='utf-8').read().replace('\r\n', '\n')


def write(path, text):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    io.open(path, 'w', encoding='utf-8', newline='\n').write(text)


def slug(text):
    """A heading's anchor, made the way GitHub makes one, so the guides' own #links keep working."""
    text = re.sub(r'[`*_]', '', text.strip().lower())
    text = re.sub(r'[^\w\- ]', '', text)
    return text.replace(' ', '-')


def plain_text(markdown_line):
    """A line of Markdown as the words a reader sees."""
    text = re.sub(r'\[([^\]]+)\]\([^)]*\)', r'\1', markdown_line)
    return re.sub(r'[`*]', '', text).strip()


# ── Pages ────────────────────────────────────────────────────────────────────


class Page:
    def __init__(self, key, track, number, title, source):
        self.key = key  # 'authoring/03-forks', or INDEX_KEY
        self.track = track  # a TRACKS folder, or '' for the index
        self.number = number  # 3, or None for a reference page
        self.title = title  # '3. Forks: Letting the Player Choose'
        self.source = source  # its Markdown
        self.url = 'guides/' + key + '.html'
        self.anchors = set()
        self.sections = []  # (anchor, heading) of its second-level headings
        self.html = ''
        self.search = []  # (anchor, heading, text)

    @property
    def short(self):
        """Its name in a list: no number, and nothing after a colon."""
        if self.key in SHORT_NAMES:
            return SHORT_NAMES[self.key]
        name = re.sub(r'^\d+[a-z]?\.\s*', '', self.title)
        return name.split(':')[0].split(' (')[0].strip()


def clean_title(raw, track):
    title = raw.strip()
    title = re.sub(r'^Authoring (\d+)\.', r'\1.', title)
    if track == 'reference':
        title = re.sub(r'^Reference:\s*', '', title)
    return title


def load_pages():
    pages = {}
    for folder, _, _ in TRACKS:
        names = sorted(n for n in os.listdir(os.path.join(GUIDES_DIR, folder)) if n.endswith('.md'))
        if folder == 'reference':
            order = {name: i for i, name in enumerate(REFERENCE_ORDER)}
            names.sort(key=lambda n: (order.get(n[:-3], len(order)), n))
        for name in names:
            source = read(os.path.join(GUIDES_DIR, folder, name))
            first_heading = re.search(r'^# (.+)$', source, re.M)
            numbered = re.match(r'(\d+)-', name)
            number = int(numbered.group(1)) if numbered and folder != 'reference' else None
            title = clean_title(first_heading.group(1) if first_heading else name[:-3], folder)
            if folder == 'randomizer' and number is not None:
                title = '%d. %s' % (number, title)
            key = folder + '/' + name[:-3]
            pages[key] = Page(key, folder, number, title, source)
    index_source = read(os.path.join(GUIDES_DIR, '00-index.md'))
    pages[INDEX_KEY] = Page(INDEX_KEY, '', None, 'Guides', index_source)
    pages[INDEX_KEY].url = 'guides/index.html'
    return pages


def pages_of(pages, track):
    return [p for p in pages.values() if p.track == track]


# ── Links ────────────────────────────────────────────────────────────────────


class LinkMap:
    """Finds the page a `[words](LINK)` placeholder means, from its words.

    Most are found by rule: "chapter 6", "guide 2c", or a page's own title. Words that could mean two pages,
    or that name a section, are listed in ALIASES and BY_PLACE. A link nothing matches stops the build, so a
    new guide link is either found by rule or added here.
    """

    # Words → 'page key' or 'page key#anchor'. Compared without case and without a leading "3. ".
    ALIASES = {
        'authoring: before you start': 'authoring/00-before-you-start',
        'settings and journey music': 'authoring/10-settings-music-and-journey-options',
        'sharing': 'authoring/12-sharing-your-journey#sequels-a-journey-that-continues-another',
        'splitting a journey into a sequel': 'authoring/12-sharing-your-journey#splitting-a-journey-into-a-sequel',
        'boss rounds': 'authoring/08-boss-rounds',
        'boss fight': 'reference/boss-encounter',
        'device setup': 'player/03-device-setup',
        'stash': 'randomizer/02-stash',
        'round': 'reference/node-round',
        'rounds': 'reference/node-round',
        'storyboard': 'reference/node-storyboard',
        'fork': 'reference/node-fork',
        'fork reference': 'reference/node-fork',
        'shop': 'reference/node-shop',
        'shop reference': 'reference/node-shop',
        'checkpoint': 'reference/node-checkpoint',
        'loop start / loop end': 'reference/node-loop',
        'preview & cut': 'reference/preview-and-cut',
        'preview & cut: the segment editor': 'reference/preview-and-cut',
        'builder screen tour & shortcuts': 'reference/builder-tour',
        'journey settings': 'reference/journey-settings',
        'settings': 'reference/journey-settings#settings',
        'journey style': 'reference/minigames#journey-style',
        'flags & counters': 'reference/flags-and-counters',
        'catalog': 'reference/effect-catalog',
        'effect catalog': 'reference/effect-catalog',
        'the effect catalog': 'reference/effect-catalog',
        'effect catalog reference': 'reference/effect-catalog',
        'items': 'reference/items',
        'mini-games': 'reference/minigames',
        'mini-games reference': 'reference/minigames',
        'mini-game': 'reference/minigames#quick-time-event',
        'stop the bar, hold & release': 'reference/minigames#stop-the-bar',
        'shell game': 'reference/minigames#shell-game',
        'echo': 'reference/minigames#echo',
        'memory pairs': 'reference/minigames#memory-pairs',
        'slide puzzle': 'reference/minigames#slide-puzzle',
        'push your luck': 'reference/minigames#push-your-luck',
        'media & transcoding': 'reference/media-and-transcoding',
    }
    # The same words meaning another page in one place: (page the link is on, words, which one on that page).
    BY_PLACE = {
        (INDEX_KEY, 'mini-games', 1): 'authoring/13-mini-games',
        ('authoring/01-your-first-journey', 'reference', 1): 'reference/preview-and-cut',
        ('authoring/12-sharing-your-journey', 'reference', 1): INDEX_KEY,
    }
    # Links that leave the site, by their words. One with no address yet is shown as plain words.
    OUTSIDE = {
        'the journeys board': FORUM_URL,
        'the discord': DISCORD_URL,
        'open an issue on github': ISSUES_URL,
    }

    def __init__(self, pages):
        self.pages = pages
        self.by_title = {}
        for page in pages.values():
            if page.key == INDEX_KEY:
                continue
            for words in self._titles(page):
                self.by_title.setdefault(words, page.key)
        self.seen = {}
        self.unresolved = []
        self.not_yet = []

    @staticmethod
    def _titles(page):
        title = page.title.lower()
        unnumbered = re.sub(r'^\d+\.\s*', '', title)
        return {title, unnumbered, unnumbered.split(':')[0].strip(), unnumbered.split(' (')[0].strip()}

    def find(self, words, on_page):
        """'page key#anchor' or an outside address for these link words, '' for a link with no address yet,
        None when nothing matches."""
        wanted = re.sub(r'\s+', ' ', words.strip().lower())
        count = self.seen.get((on_page, wanted), 0) + 1
        self.seen[(on_page, wanted)] = count
        if (on_page, wanted, count) in self.BY_PLACE:
            return self.BY_PLACE[(on_page, wanted, count)]
        if wanted in self.OUTSIDE:
            if not self.OUTSIDE[wanted]:
                self.not_yet.append((on_page, words))
            return self.OUTSIDE[wanted]
        by_number = self._by_number(wanted)
        if by_number:
            return by_number
        unnumbered = re.sub(r'^\d+[a-z]?\.\s*', '', wanted)
        for candidate in (wanted, unnumbered):
            if candidate in self.ALIASES:
                return self.ALIASES[candidate]
            if candidate in self.by_title:
                return self.by_title[candidate]
        section = self._player_section(unnumbered)
        if section:
            return section
        self.unresolved.append((on_page, words))
        return None

    def _by_number(self, wanted):
        chapter = re.match(r'(?:chapter|learning track) (\d+)$', wanted)
        if chapter:
            return self.numbered('authoring', int(chapter.group(1)))
        guide = re.match(r'(?:guide )?(\d+)([a-z])?$', wanted)
        if guide and (wanted.startswith('guide') or guide.group(2)):
            key = self.numbered('player', int(guide.group(1)))
            return key + ('#' + guide.group(1) + guide.group(2) if key and guide.group(2) else '') if key else None
        return None

    def numbered(self, track, number):
        for page in pages_of(self.pages, track):
            if page.number == number:
                return page.key
        return None

    def _player_section(self, wanted):
        """A part of a player guide named by its title, as "The Handy over WiFi" (guide 2b) is."""
        for page in pages_of(self.pages, 'player'):
            for part in re.finditer(r'^# (\d+[a-z])\.\s*(.+)$', page.source, re.M):
                if part.group(2).strip().lower() == wanted:
                    return page.key + '#' + part.group(1)
        return None


# ── Markdown ─────────────────────────────────────────────────────────────────


class Markdown:
    """Turns the Markdown the guides and the changelog use into HTML. Not a general converter: it knows
    headings, rules, fenced code, tables, quotes, lists two deep, the guides' picture lines, and bold, italic,
    code and links inside a line."""

    def __init__(self, page_key, resolve_link, line_breaks, picture_for):
        self.page_key = page_key
        self.resolve_link = resolve_link  # words, url -> href, or '' for no link
        self.line_breaks = line_breaks  # the guides were written where a new line shows as one
        self.picture_for = picture_for  # description -> (file name, is video) or None
        self.anchors = {}
        self.sections = []
        self.title_seen = False

    # Lines ------------------------------------------------------------------

    def convert(self, source):
        return self._blocks(source.split('\n'))

    def _blocks(self, lines):
        out = []
        at = 0
        while at < len(lines):
            line = lines[at]
            stripped = line.strip()
            if not stripped or stripped.startswith('<!--'):
                at += 1
            elif stripped.startswith('```'):
                at = self._code(lines, at, out)
            elif re.match(r'#{1,6} ', stripped):
                out.append(self._heading(stripped))
                at += 1
            elif re.match(r'(-{3,}|\*{3,})$', stripped):
                out.append('<hr>')
                at += 1
            elif stripped.startswith('|'):
                at = self._table(lines, at, out)
            elif stripped.startswith('>'):
                at = self._quote(lines, at, out)
            elif self._list_start(line):
                at = self._list(lines, at, out)
            elif stripped.startswith(MEDIA_MARKS):
                out.append(self._picture(stripped))
                at += 1
            else:
                at = self._paragraph(lines, at, out)
        return '\n'.join(part for part in out if part)

    @staticmethod
    def _list_start(line):
        return re.match(r'\s*([-*]|\d+\.) ', line)

    def _is_plain(self, line):
        stripped = line.strip()
        if not stripped or stripped.startswith(('```', '|', '>', '<!--') + MEDIA_MARKS):
            return False
        return not (re.match(r'#{1,6} ', stripped) or re.match(r'(-{3,}|\*{3,})$', stripped) or self._list_start(line))

    def _code(self, lines, at, out):
        end = at + 1
        while end < len(lines) and not lines[end].strip().startswith('```'):
            end += 1
        out.append('<pre><code>%s</code></pre>' % html.escape('\n'.join(lines[at + 1:end])))
        return end + 1

    def _heading(self, stripped):
        marks, words = stripped.split(' ', 1)
        level = len(marks)
        part = re.match(r'(\d+[a-z])\.\s', words)
        if level == 1 and not self.title_seen:
            self.title_seen = True
            return ''  # the page's title is drawn by its template
        if level == 1:
            level = 2  # a later top heading is a part of the page (player guide 2a, 2b, …)
        anchor = part.group(1) if part else self._anchor(words)
        if level == 2:
            self.sections.append((anchor, plain_text(words)))
        return '<h%d id="%s">%s<a class="anchor" href="#%s" aria-label="Link to this section">#</a></h%d>' % (
            level, anchor, self._inline(words), anchor, level)

    def _anchor(self, words):
        base = slug(plain_text(words)) or 'section'
        count = self.anchors.get(base, 0)
        self.anchors[base] = count + 1
        return base if count == 0 else '%s-%d' % (base, count)

    def _table(self, lines, at, out):
        rows = []
        while at < len(lines) and lines[at].strip().startswith('|'):
            rows.append(self._cells(lines[at]))
            at += 1
        has_head = len(rows) > 1 and all(re.match(r':?-{2,}:?$', cell) for cell in rows[1])
        parts = ['<div class="table"><table>']
        body = rows
        if has_head:
            parts.append('<thead><tr>%s</tr></thead>' % ''.join('<th>%s</th>' % self._inline(c) for c in rows[0]))
            body = rows[2:]
        parts.append('<tbody>')
        for row in body:
            parts.append('<tr>%s</tr>' % ''.join('<td>%s</td>' % self._inline(c) for c in row))
        parts.append('</tbody></table></div>')
        out.append(''.join(parts))
        return at

    @staticmethod
    def _cells(line):
        """A table row's cells. A bar inside `code` does not split a cell."""
        inner = line.strip().strip('|')
        cells, cell, in_code = [], '', False
        for char in inner:
            if char == '`':
                in_code = not in_code
            if char == '|' and not in_code:
                cells.append(cell.strip())
                cell = ''
            else:
                cell += char
        cells.append(cell.strip())
        return cells

    def _quote(self, lines, at, out):
        inner = []
        while at < len(lines) and lines[at].strip().startswith('>'):
            inner.append(re.sub(r'^\s*> ?', '', lines[at]))
            at += 1
        out.append('<blockquote>%s</blockquote>' % self._blocks(inner))
        return at

    def _paragraph(self, lines, at, out):
        parts = []
        while at < len(lines) and self._is_plain(lines[at]):
            parts.append(self._inline(lines[at].strip()))
            at += 1
        out.append('<p>%s</p>' % ('<br>\n' if self.line_breaks else ' ').join(parts))
        return at

    def _list(self, lines, at, out):
        """A list and the lists inside it. Items are (indent, ordered, number, words); a line set further in
        than its item, with no mark of its own, carries on that item's words."""
        items = []
        while at < len(lines):
            line = lines[at]
            start = self._list_start(line)
            if start:
                indent = len(line) - len(line.lstrip())
                mark = start.group(1)
                ordered = mark[0].isdigit()
                if items and indent <= items[0][0] and ordered != items[0][1]:
                    break  # a numbered list straight after a bulleted one (or the other way) is its own list
                words = line[start.end():]
                items.append([indent, ordered, int(mark[:-1]) if ordered else 0, [words]])
            elif line.strip() and line.startswith(' ') and items and self._is_plain(line):
                items[-1][3].append(line.strip())
            elif not line.strip() and self._list_goes_on(lines, at):
                pass
            else:
                break
            at += 1
        out.append(self._nest(items, 0, len(items)))
        return at

    def _list_goes_on(self, lines, at):
        """A blank line inside a list: the list goes on when the next line with words is another of its items."""
        after = at + 1
        while after < len(lines) and not lines[after].strip():
            after += 1
        return after < len(lines) and bool(self._list_start(lines[after]))

    def _nest(self, items, first, last):
        indent, ordered, number, _ = items[first]
        tag = 'ol' if ordered else 'ul'
        start = ' start="%d"' % number if ordered and number != 1 else ''
        parts = ['<%s%s>' % (tag, start)]
        at = first
        while at < last:
            words = items[at][3]
            child_end = at + 1
            while child_end < last and items[child_end][0] > indent:
                child_end += 1
            joiner = '<br>\n' if self.line_breaks else ' '
            inner = joiner.join(self._inline(part) for part in words)
            if child_end > at + 1:
                inner += self._nest(items, at + 1, child_end)
            parts.append('<li>%s</li>' % inner)
            at = child_end
        parts.append('</%s>' % tag)
        return ''.join(parts)

    def _picture(self, stripped):
        description = stripped.split(':', 1)[1].strip() if ':' in stripped else stripped
        found = self.picture_for(self.page_key, description)
        if not found:
            return ''
        name, is_video = found
        src = '{{root}}assets/shots/' + name
        caption = html.escape(description[0].upper() + description[1:])
        if is_video:
            media = '<video src="%s" controls muted loop playsinline preload="metadata"></video>' % src
        else:
            media = '<a href="%s"><img src="%s" alt="%s" loading="lazy"></a>' % (src, src, caption)
        return '<figure>%s<figcaption>%s</figcaption></figure>' % (media, caption)

    # Inside a line ----------------------------------------------------------

    def _inline(self, text):
        kept = []

        def keep(piece):
            kept.append(piece)
            return '\x00%d\x00' % (len(kept) - 1)

        text = re.sub(r'`([^`]+)`', lambda m: keep('<code>%s</code>' % html.escape(m.group(1))), text)
        text = html.escape(text, quote=False)
        text = re.sub(r'\[([^\]]+)\]\(([^)\s]+)\)', lambda m: keep(self._link(m.group(1), m.group(2))), text)
        text = self._emphasis(text)
        return re.sub(r'\x00(\d+)\x00', lambda m: kept[int(m.group(1))], text)

    @staticmethod
    def _emphasis(text):
        text = re.sub(r'\*\*\*([^*]+)\*\*\*', r'<b><i>\1</i></b>', text)
        text = re.sub(r'\*\*(.+?)\*\*', r'<b>\1</b>', text)
        return re.sub(r'(?<![\w*])\*([^*\s](?:[^*]*[^*\s])?)\*(?![\w*])', r'<i>\1</i>', text)

    def _link(self, words, url):
        shown = self._emphasis(words)
        href = self.resolve_link(html.unescape(words), html.unescape(url))
        if not href:
            return shown
        outside = ' target="_blank" rel="noopener"' if href.startswith('http') else ''
        return '<a href="%s"%s>%s</a>' % (html.escape(href), outside, shown)


# ── Pictures ─────────────────────────────────────────────────────────────────


class Pictures:
    """The files in tools/site/shots/, each named for the guide line it stands in for."""

    def __init__(self):
        self.folder = os.path.join(SOURCE_DIR, 'shots')
        self.files = {}
        if os.path.isdir(self.folder):
            for name in os.listdir(self.folder):
                stem, kind = os.path.splitext(name)
                if kind.lower() in PICTURE_KINDS:
                    self.files[stem] = name
        self.wanted = []  # (file stem, page key, description, found)
        self.used = set()

    @staticmethod
    def stem_for(page_key, description):
        return '%s__%s' % (page_key.replace('/', '-'), slug(description)[:70].strip('-'))

    def find(self, page_key, description):
        stem = self.stem_for(page_key, description)
        name = self.files.get(stem)
        self.wanted.append((stem, page_key, description, bool(name)))
        if not name:
            return None
        self.used.add(stem)
        return name, name.lower().endswith(VIDEO_KINDS)

    def copy_to(self, folder):
        for stem in self.used:
            os.makedirs(folder, exist_ok=True)
            shutil.copy2(os.path.join(self.folder, self.files[stem]), os.path.join(folder, self.files[stem]))


# ── Site ─────────────────────────────────────────────────────────────────────


def relative(from_url, to_url):
    """The path from one page of the site to another (or to a file), so the site works from any folder."""
    depth = from_url.count('/')
    return '../' * depth + to_url


class Site:
    def __init__(self):
        self.pages = load_pages()
        self.links = LinkMap(self.pages)
        self.pictures = Pictures()
        self.version = self._version()
        self.shell = read(os.path.join(SOURCE_DIR, 'page.html'))
        self.anchors_linked_to = []

    @staticmethod
    def _version():
        found = re.search(r'^config/version="([^"]+)"', read(os.path.join(ROOT, 'project.godot')), re.M)
        return found.group(1) if found else ''

    @property
    def release(self):
        """The version as the download button says it: 1.0.0 reads 1.0."""
        return re.sub(r'\.0$', '', self.version)

    # Building ---------------------------------------------------------------

    def build(self):
        if os.path.isdir(OUT_DIR):
            shutil.rmtree(OUT_DIR)
        for page in self.pages.values():
            self._convert(page)
        for page in self.pages.values():
            self._check_anchors(page)
            write(os.path.join(OUT_DIR, page.url), self._guide_page(page))
        write(os.path.join(OUT_DIR, 'changelog.html'), self._changelog_page())
        write(os.path.join(OUT_DIR, 'index.html'), self._home_page())
        write(os.path.join(OUT_DIR, '404.html'), self._not_found_page())
        write(os.path.join(OUT_DIR, 'assets', 'search-index.js'), self._search_index())
        write(os.path.join(OUT_DIR, '.nojekyll'), '')
        write(os.path.join(OUT_DIR, '.gdignore'), '')
        self._copy_assets()

    def _convert(self, page):
        converter = Markdown(page.key, lambda words, url: self._href(page, words, url), True, self.pictures.find)
        page.html = converter.convert(page.source)
        page.sections = converter.sections
        page.anchors = set(re.findall(r' id="([^"]+)"', page.html))
        page.search = self._search_parts(page)

    def _href(self, page, words, url):
        if url == 'LINK':
            target = self.links.find(words, page.key)
            if not target:
                return ''
            if target.startswith('http'):
                return target
            key, _, anchor = target.partition('#')
            return self._to(page, self.pages[key].url, anchor)
        if url.startswith('#') or url.startswith('http'):
            return url
        if url.endswith('.md') or '.md#' in url:
            path, _, anchor = url.partition('#')
            folder = os.path.dirname(page.key)
            key = os.path.normpath(os.path.join(folder, path[:-3])).replace('\\', '/')
            if key in self.pages:
                return self._to(page, self.pages[key].url, anchor)
        self.links.unresolved.append((page.key, '%s -> %s' % (words, url)))
        return ''

    def _to(self, page, url, anchor=''):
        if anchor:
            self.anchors_linked_to.append((page.key, url, anchor))  # checked once every page is converted
        return relative(page.url, url) + ('#' + anchor if anchor else '')

    def _check_anchors(self, page):
        for anchor in re.findall(r'href="#([^"]+)"', page.html):
            if anchor not in page.anchors:
                self.links.unresolved.append((page.key, 'no section #%s on this page' % anchor))

    def missing_anchors(self):
        by_url = {page.url: page for page in self.pages.values()}
        return [(on, url, anchor) for on, url, anchor in self.anchors_linked_to if anchor not in by_url[url].anchors]

    # Pages ------------------------------------------------------------------

    def _fill(self, url, title, description, body_class, body, root=None):
        """The page frame round `body`. `root` is the way from the page to the site's top: worked out from
        `url` unless the page is shown at addresses other than its own."""
        if root is None:
            root = relative(url, '')
        discord = '<a href="%s">Discord</a>' % DISCORD_URL if DISCORD_URL else ''
        page = self.shell
        for name, value in (
            ('title', html.escape(title)), ('description', html.escape(description)), ('class', body_class),
            ('body', body), ('version', self.release), ('repo', REPO_URL), ('download', DOWNLOAD_URL),
            ('forum', FORUM_URL), ('discord_link', discord), ('root', root),
            ('preview', self._link_preview(url, title, description)),
        ):
            page = page.replace('{{%s}}' % name, value)
        return page

    @staticmethod
    def _link_preview(url, title, description):
        """The tags a chat or forum reads to show a card for a pasted link."""
        address = SITE_URL + ('' if url == 'index.html' else url)
        tags = [('og:site_name', SITE_NAME), ('og:type', 'website'), ('og:title', title),
                ('og:description', description), ('og:url', address)]
        if os.path.isfile(os.path.join(SOURCE_DIR, 'img', os.path.basename(PREVIEW_PICTURE))):
            tags += [('og:image', SITE_URL + PREVIEW_PICTURE), ('og:image:width', str(PREVIEW_PICTURE_SIZE[0])),
                     ('og:image:height', str(PREVIEW_PICTURE_SIZE[1])), ('twitter:card', 'summary_large_image')]
        return '\n'.join('<meta %s="%s" content="%s">' % ('name' if name.startswith('twitter') else 'property',
                                                            name, html.escape(value)) for name, value in tags)

    def _guide_page(self, page):
        if page.key == INDEX_KEY:
            return self._guide_index(page)
        siblings = pages_of(self.pages, page.track)
        at = siblings.index(page)
        crumbs = '<a href="%s">Guides</a> › %s › <b>%s</b>' % (
            relative(page.url, 'guides/index.html'), TRACK_NAMES[page.track], html.escape(page.short))
        chip = self._lookup_chip(page)
        previous_next = ''
        if page.track != 'reference':
            before = siblings[at - 1] if at > 0 else None
            after = siblings[at + 1] if at + 1 < len(siblings) else None
            previous_next = '<nav class="prevnext" aria-label="Previous and next guide">%s%s</nav>' % (
                self._step(page, before, '← Previous', ''), self._step(page, after, 'Next →', 'next'))
        body = '''
<div class="crumbbar"><span>%s</span>%s</div>
<div class="cols">
  <button class="navtoggle" aria-expanded="false" aria-controls="tracknav">☰ %s</button>
  <aside id="tracknav">%s</aside>
  <main><article><h1>%s</h1>%s</article>%s</main>
</div>''' % (crumbs, chip, TRACK_NAMES[page.track], self._sidebar(page), html.escape(page.title), page.html,
            previous_next)
        return self._fill(page.url, page.title + ' · ' + SITE_NAME, self._lead(page), 'guide', body)

    def _lookup_chip(self, page):
        if page.track == 'authoring' and page.number in CHAPTER_REFERENCE:
            target = self.pages.get('reference/' + CHAPTER_REFERENCE[page.number])
            if target:
                return '<a class="chip" href="%s">Look it up: %s reference →</a>' % (
                    relative(page.url, target.url), html.escape(target.short))
        if page.track == 'reference':
            for number, name in CHAPTER_REFERENCE.items():
                if page.key == 'reference/' + name:
                    chapter = self.links.numbered('authoring', number)
                    return '<a class="chip" href="%s">Learn it: chapter %d →</a>' % (
                        relative(page.url, self.pages[chapter].url), number)
        return ''

    def _step(self, page, target, label, extra):
        if not target:
            return '<span></span>'
        return '<a class="%s" href="%s"><small>%s</small>%s</a>' % (
            extra, relative(page.url, target.url), label, html.escape(target.title))

    def _sidebar(self, page):
        parts = ['<h2>%s</h2><ol>' % TRACK_NAMES[page.track].upper()]
        for other in pages_of(self.pages, page.track):
            number = '' if other.number is None else '<span class="n">%d</span>' % other.number
            if other is page:
                sections = ''.join('<li><a href="#%s">%s</a></li>' % (anchor, html.escape(heading))
                                   for anchor, heading in page.sections)
                parts.append('<li class="now"><a href="#" aria-current="page">%s%s</a>%s</li>' % (
                    number, html.escape(other.short), '<ul>%s</ul>' % sections if sections else ''))
            else:
                parts.append('<li><a href="%s">%s%s</a></li>' % (
                    relative(page.url, other.url), number, html.escape(other.short)))
        parts.append('</ol><h2>OTHER GUIDES</h2><ul class="tracks">')
        for folder, name, _ in TRACKS:
            if folder != page.track:
                first = pages_of(self.pages, folder)[0]
                parts.append('<li><a href="%s">%s ›</a></li>' % (relative(page.url, first.url), name))
        parts.append('</ul>')
        return ''.join(parts)

    @staticmethod
    def _lead(page):
        """The page's first paragraph, for search engines and link previews."""
        found = re.search(r'<p>(.*?)</p>', page.html, re.S)
        words = re.sub(r'<[^>]+>', '', found.group(1)) if found else page.title
        return html.unescape(re.sub(r'\s+', ' ', words))[:200]

    def _guide_index(self, page):
        """The guide index: the index file's opening words, then each of its sections as a card."""
        pieces = re.split(r'(?=<h2 )', page.html)
        intro, cards = pieces[0], pieces[1:]
        closing = ''
        if cards and '<hr>' in cards[-1]:
            cards[-1], _, closing = cards[-1].partition('<hr>')
        body = '''
<div class="guideindex">
  <div class="intro"><h1>Guides</h1>%s</div>
  <div class="cards">%s</div>
  <div class="closing">%s</div>
</div>''' % (intro.replace('<hr>', ''), ''.join('<section>%s</section>' % card.replace('<hr>', '') for card in cards),
            closing)
        return self._fill(page.url, 'Guides · ' + SITE_NAME, self._lead(page), 'guides', body)

    def _changelog_page(self):
        url = 'changelog.html'
        converter = Markdown('changelog', lambda words, link: link if link.startswith(('http', '#')) else '', False,
                             lambda key, description: None)
        body_html = converter.convert(read(os.path.join(ROOT, 'CHANGELOG.md')))
        versions = ''.join('<li><a href="#%s">%s</a></li>' % (anchor, html.escape(heading))
                           for anchor, heading in converter.sections)
        body = '''
<div class="crumbbar"><span><b>Changelog</b></span><a class="chip" href="%s/releases">All releases on GitHub →</a></div>
<div class="cols">
  <button class="navtoggle" aria-expanded="false" aria-controls="tracknav">☰ Versions</button>
  <aside id="tracknav"><h2>VERSIONS</h2><ul class="versions">%s</ul></aside>
  <main><article class="changelog"><h1>Changelog</h1>%s</article></main>
</div>''' % (REPO_URL, versions, body_html)
        return self._fill(url, 'Changelog · ' + SITE_NAME, 'What changed in each version of Fap Hero Journey.', 'guide',
                          body)

    def _home_page(self):
        body = read(os.path.join(SOURCE_DIR, 'home.html'))
        first = {folder: pages_of(self.pages, folder)[0].url for folder, _, _ in TRACKS}
        counts = {folder: len(pages_of(self.pages, folder)) for folder, _, _ in TRACKS}
        for name, value in (
            ('play', first['player']), ('randomize', first['randomizer']), ('build', first['authoring']),
            ('guides', 'guides/index.html'), ('guide_count', str(sum(counts.values()))),
        ):
            body = body.replace('{{%s}}' % name, value)
        description = 'Play branching, scripted journeys with your device, and build your own.'
        return self._fill('index.html', SITE_NAME, description, 'home', body)

    def _not_found_page(self):
        """GitHub Pages shows 404.html for every address that has no page, whatever folder the address is
        in, so its links are whole addresses."""
        first = {folder: pages_of(self.pages, folder)[0].url for folder, _, _ in TRACKS}
        body = '''
<main class="lost">
  <img src="%(root)sassets/img/gem.png" alt="" width="96" height="96">
  <h1>This road leads nowhere</h1>
  <p>There is no page at this address. It may have moved, or the link may be mistyped.</p>
  <div class="buttons">
    <a class="primary" href="%(root)sindex.html">BACK TO THE START</a>
    <a class="quiet" href="%(root)sguides/index.html">ALL THE GUIDES</a>
  </div>
  <p class="small">Or search the guides in the box at the top, or jump in:
    <a href="%(root)s%(play)s">Play</a> ·
    <a href="%(root)s%(randomize)s">Randomize</a> ·
    <a href="%(root)s%(build)s">Build</a> ·
    <a href="%(root)sguides/reference/troubleshooting.html">Troubleshooting</a></p>
</main>''' % {'root': SITE_URL, 'play': first['player'], 'randomize': first['randomizer'],
              'build': first['authoring']}
        return self._fill('404.html', 'Page not found · ' + SITE_NAME, 'There is no page at this address.', 'guide',
                          body, root=SITE_URL)

    # Search -----------------------------------------------------------------

    @staticmethod
    def _search_parts(page):
        """The page cut at its second-level headings: (anchor, heading, words) for the search box."""
        parts = []
        for piece in re.split(r'(?=<h2 )', page.html):
            heading = re.match(r'<h2 id="([^"]+)">(.*?)<a class="anchor"', piece)
            words = re.sub(r'<[^>]+>', ' ', piece)
            words = html.unescape(re.sub(r'\s+', ' ', words)).replace(' #', ' ').strip()
            if words:
                parts.append((heading.group(1) if heading else '', re.sub(r'<[^>]+>', '', heading.group(2)) if heading else '', words))
        return parts

    def _search_index(self):
        entries = []
        for page in self.pages.values():
            if page.key == INDEX_KEY:
                continue
            for anchor, heading, words in page.search:
                entries.append({'p': page.title, 't': TRACK_NAMES[page.track], 'h': html.unescape(heading),
                                'u': page.url + ('#' + anchor if anchor else ''), 'x': words})
        return 'window.FHJ_SEARCH = %s;\n' % json.dumps(entries, ensure_ascii=False, separators=(',', ':'))

    def _copy_assets(self):
        assets = os.path.join(OUT_DIR, 'assets')
        for name in ('site.css', 'site.js'):
            shutil.copy2(os.path.join(SOURCE_DIR, name), os.path.join(assets, name))
        shutil.copytree(os.path.join(SOURCE_DIR, 'img'), os.path.join(assets, 'img'))
        os.makedirs(os.path.join(assets, 'fonts'), exist_ok=True)
        for name in ('Exo2-Variable.ttf', 'OFL-Exo2.txt'):
            shutil.copy2(os.path.join(ROOT, 'assets', 'fonts', name), os.path.join(assets, 'fonts', name))
        self.pictures.copy_to(os.path.join(assets, 'shots'))


def main():
    site = Site()
    site.build()
    problems = ['%s: [%s]' % found for found in site.links.unresolved]
    problems += ['%s: no section #%s on %s' % (on, anchor, url) for on, url, anchor in site.missing_anchors()]
    wanted = site.pictures.wanted
    found = sum(1 for picture in wanted if picture[3])
    print('built %d guide pages, the changelog and the home page into site/' % (len(site.pages)))
    print('pictures: %d of %d in place' % (found, len(wanted)))
    if site.links.not_yet:
        print('links with no address yet (shown as plain words):')
        for on, words in site.links.not_yet:
            print('  %s: [%s]' % (on, words))
    if '--pictures' in sys.argv:
        print('pictures still missing (put each in tools/site/shots/ under this name, .png .jpg or .mp4):')
        for stem, _, description, is_found in wanted:
            if not is_found:
                print('  %s    <- %s' % (stem, description))
    if problems:
        print('LINKS THAT LEAD NOWHERE (fix the guide, or add the words to LinkMap in this script):')
        for problem in problems:
            print('  ' + problem)
        sys.exit(1)


if __name__ == '__main__':
    main()
