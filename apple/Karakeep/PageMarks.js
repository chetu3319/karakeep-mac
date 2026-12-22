// Marks a bookmark's highlights on a live page. Runs in its own content world, so the page can't see or call it.
// The page is never changed: marks are drawn with the CSS Custom Highlight API.
(() => {
  if (window.karakeepMarks) return

  const post = (message) => window.webkit?.messageHandlers?.karakeep?.postMessage(message)

  // ── The page's visible text ──

  const SKIP = new Set(['SCRIPT', 'STYLE', 'NOSCRIPT', 'TEMPLATE', 'TEXTAREA', 'SELECT', 'IFRAME', 'SVG', 'CANVAS',
    'VIDEO', 'AUDIO', 'OBJECT'])

  function isShown(element) {
    if (element.checkVisibility({ visibilityProperty: true })) return true
    // `display: contents` has no box of its own, but its text shows.
    return getComputedStyle(element).display === 'contents' && !!element.parentElement && isShown(element.parentElement)
  }

  /** Text nodes in order, each with where it starts in the joined text. */
  function readPage() {
    const nodes = []
    const shown = new Map()
    let text = ''
    const walker = document.createTreeWalker(document.body, NodeFilter.SHOW_ELEMENT | NodeFilter.SHOW_TEXT, (node) => {
      if (node.nodeType === Node.ELEMENT_NODE) {
        return SKIP.has(node.tagName.toUpperCase()) ? NodeFilter.FILTER_REJECT : NodeFilter.FILTER_SKIP
      }
      const parent = node.parentElement
      if (!parent) return NodeFilter.FILTER_REJECT
      if (!shown.has(parent)) shown.set(parent, isShown(parent))
      return shown.get(parent) ? NodeFilter.FILTER_ACCEPT : NodeFilter.FILTER_REJECT
    })
    while (walker.nextNode()) {
      nodes.push({ node: walker.currentNode, start: text.length })
      text += walker.currentNode.data
    }
    return { nodes, text }
  }

  // ── Forgiving comparison ──

  const FOLD = {
    '‘': "'", '’': "'", '‚': "'", '‛': "'", '′': "'", '“': '"', '”': '"', '„': '"', '‟': '"', '″': '"',
    '–': '-', '—': '-', '―': '-', '−': '-', '‐': '-', '‑': '-', '…': '...',
    'ﬀ': 'ff', 'ﬁ': 'fi', 'ﬂ': 'fl', 'ﬃ': 'ffi', 'ﬄ': 'ffl', 'ﬅ': 'st', 'ﬆ': 'st'
  }
  // Zero-width characters and the soft hyphen. (U+FEFF counts as whitespace in \s, so it is tested first.)
  const INVISIBLE = /[\u200b-\u200d\u2060\ufeff\u00ad]/
  const SPACE = /\s/

  /** `flat` keeps case and `low` does not; both line up with `map`, the index each character came from. */
  function normalise(source, keepSpaces) {
    const flat = []
    const low = []
    const map = []
    const emit = (character, at) => {
      flat.push(character)
      const lower = character.toLowerCase()
      low.push(lower.length === 1 ? lower : character)
      map.push(at)
    }
    for (let i = 0; i < source.length; i++) {
      const character = source[i]
      if (character > '~') {
        if (INVISIBLE.test(character)) continue
        const folded = FOLD[character]
        if (folded) {
          for (const part of folded) emit(part, i)
          continue
        }
      }
      if (SPACE.test(character)) {
        if (keepSpaces && flat.length && flat[flat.length - 1] !== ' ') emit(' ', i)
        continue
      }
      emit(character, i)
    }
    if (flat[flat.length - 1] === ' ') { flat.pop(); low.pop(); map.pop() }
    return { flat: flat.join(''), low: low.join(''), map }
  }

  function findAll(text, needle, limit) {
    const hits = []
    for (let at = text.indexOf(needle); at >= 0 && hits.length < limit; at = text.indexOf(needle, at + 1)) hits.push(at)
    return hits
  }

  /** Every place the quote could be, as [start, end) in the page's text, from the strictest comparison that finds any. */
  function candidates(quote, page) {
    const inPage = (form, start, length) => ({ start: form.map[start], end: form.map[start + length - 1] + 1 })

    const spaced = normalise(quote, true)
    if (!spaced.low) return []
    let hits = findAll(page.spaced.low, spaced.low, 500)
    const sameCase = hits.filter((at) => page.spaced.flat.startsWith(spaced.flat, at))
    if (sameCase.length) hits = sameCase
    if (hits.length) return hits.map((at) => inPage(page.spaced, at, spaced.low.length))

    // Neighbouring blocks join without a space, and a saved quote may have had one there (or the reverse).
    page.tight ??= normalise(page.text, false)
    const tight = normalise(quote, false).low
    if (tight.length >= 4) {
      hits = findAll(page.tight.low, tight, 500)
      if (hits.length) return hits.map((at) => inPage(page.tight, at, tight.length))
    }

    // The page was edited since: a long quote's opening will do, marking only as far as the two agree.
    if (tight.length >= 24) {
      const opening = Math.max(20, Math.floor(tight.length * 0.6))
      const agreed = findAll(page.tight.low, tight.slice(0, opening), 50).map((at) => {
        let length = opening
        while (length < tight.length && page.tight.low[at + length] === tight[length]) length++
        return { at, length }
      })
      const longest = Math.max(...agreed.map((a) => a.length))
      return agreed.filter((a) => a.length === longest).map((a) => inPage(page.tight, a.at, a.length))
    }
    return []
  }

  /** Where the article starts: the saved offsets count from there, not from the top of the page. */
  function articleStart(page) {
    const articles = document.querySelectorAll('article')
    const root = articles.length === 1 ? articles[0] : document.querySelector('main, [role=main]')
    return (root && page.nodes.find((entry) => root.contains(entry.node))?.start) || 0
  }

  /** Places every item it can: id → [start, end). */
  function place(items, page) {
    const found = new Map()
    const repeated = []
    const anchors = []
    for (const item of items) {
      const places = candidates(item.text, page)
      if (places.length === 1) {
        found.set(item.id, places[0])
        if (item.end > item.start) anchors.push({ saved: item.start, shift: places[0].start - item.start })
      } else if (places.length) {
        repeated.push({ item, places })
      }
    }
    for (const { item, places } of repeated) {
      let shift = null
      let nearest = Infinity
      for (const anchor of anchors) {
        const distance = Math.abs(anchor.saved - item.start)
        if (distance < nearest) { nearest = distance; shift = anchor.shift }
      }
      const expected = item.start + (shift ?? articleStart(page))
      found.set(item.id, places.reduce((best, next) =>
        Math.abs(next.start - expected) < Math.abs(best.start - expected) ? next : best))
    }
    return found
  }

  /** One range per text node, so nothing but text is painted or clicked. */
  function rangesFor({ start, end }, nodes) {
    let low = 0
    let high = nodes.length
    while (low < high) {
      const middle = (low + high) >> 1
      if (nodes[middle].start + nodes[middle].node.data.length <= start) low = middle + 1
      else high = middle
    }
    const ranges = []
    for (let i = low; i < nodes.length && nodes[i].start < end; i++) {
      const { node, start: nodeStart } = nodes[i]
      const from = Math.max(0, start - nodeStart)
      const to = Math.min(node.data.length, end - nodeStart)
      // The line breaks and indents between blocks are no part of the mark.
      if (from >= to || !node.data.slice(from, to).trim()) continue
      const range = document.createRange()
      range.setStart(node, from)
      range.setEnd(node, to)
      ranges.push(range)
    }
    return ranges
  }

  // ── Colour ──

  const colours = new Map()
  let canvas = null

  /** Any CSS colour as [luminance 0…1, alpha 0…1]. */
  function measure(colour) {
    let result = colours.get(colour)
    if (!result) {
      canvas ??= new OffscreenCanvas(1, 1).getContext('2d', { willReadFrequently: true })
      canvas.clearRect(0, 0, 1, 1)
      canvas.fillStyle = '#000'
      canvas.fillStyle = colour
      canvas.fillRect(0, 0, 1, 1)
      const [red, green, blue, alpha] = canvas.getImageData(0, 0, 1, 1).data
      const linear = (value) => (value / 255 <= 0.04045 ? value / 255 / 12.92 : ((value / 255 + 0.055) / 1.055) ** 2.4)
      result = [0.2126 * linear(red) + 0.7152 * linear(green) + 0.0722 * linear(blue), alpha / 255]
      if (colours.size > 500) colours.clear()
      colours.set(colour, result)
    }
    return result
  }

  function backgroundOf(element) {
    for (let e = element; e; e = e.parentElement) {
      const [luminance, alpha] = measure(getComputedStyle(e).backgroundColor)
      if (alpha > 0.5) return luminance
    }
    const scheme = getComputedStyle(document.documentElement).colorScheme
    const dark = scheme.includes('dark') && (!scheme.includes('light') || matchMedia('(prefers-color-scheme: dark)').matches)
    return dark ? 0 : 1
  }

  /** Light text needs the token made for dark pages, whatever theme the app is in. */
  function hasLightText(element) {
    const style = getComputedStyle(element)
    let [luminance, alpha] = measure(style.webkitTextFillColor || style.color)
    if (alpha < 0.1) [luminance] = measure(style.color)
    return luminance > 0.5 || luminance > backgroundOf(element)
  }

  // ── Painting ──

  const NAME = 'karakeep-'
  let sheet = null

  function buildSheet(style) {
    const rules = []
    for (const [colour, value] of Object.entries(style.marks)) {
      for (const shade of ['light', 'dark']) {
        rules.push(`::highlight(${NAME}${colour}-${shade}) { background-color: ${value[shade]} }`)
      }
    }
    for (const shade of ['light', 'dark']) {
      rules.push(`::highlight(${NAME}note-${shade}) { text-decoration: underline dotted ${style.note[shade]} 2px;
        text-underline-offset: 3px }`)
    }
    sheet = new CSSStyleSheet()
    sheet.replaceSync(rules.join('\n'))
  }

  function erase() {
    for (const name of [...CSS.highlights.keys()]) if (name.startsWith(NAME)) CSS.highlights.delete(name)
  }

  function paint() {
    // The page may have replaced the list of sheets.
    if (!document.adoptedStyleSheets.includes(sheet)) document.adoptedStyleSheets = [...document.adoptedStyleSheets, sheet]
    const groups = new Map()
    const add = (name, range) => {
      if (!groups.has(name)) groups.set(name, new Highlight())
      groups.get(name).add(range)
    }
    for (const { item, ranges } of job.marks) {
      for (const range of ranges) {
        const element = range.startContainer.parentElement
        if (!element) continue
        const shade = hasLightText(element) ? 'dark' : 'light'
        add(`${item.color}-${shade}`, range)
        if (item.note) add(`note-${shade}`, range)
      }
    }
    erase()
    for (const [name, highlight] of groups) {
      highlight.priority = name.startsWith('note') ? 1 : 0
      CSS.highlights.set(NAME + name, highlight)
    }
  }

  // ── Watching for late text ──

  const WATCH = 30_000
  const QUIET = 1_500
  const GIVE_UP = 10_000
  const MOST_PASSES = 200

  let job = null

  const observer = new MutationObserver(() => schedule())

  function watch(duration) {
    if (!job || !document.body || job.passes >= MOST_PASSES) return
    job.until = Math.max(job.until, performance.now() + duration)
    observer.observe(document.documentElement, { childList: true, subtree: true, characterData: true })
    clearTimeout(job.end)
    job.end = setTimeout(() => observer.disconnect(), job.until - performance.now())
  }

  /** The first change starts the wait and later ones don't push it back, so a page that never rests is still read. */
  function schedule() {
    if (!job || job.timer) return
    job.timer = setTimeout(() => { if (job) { job.timer = null; pass() } }, Math.max(300, job.cost * 10))
  }

  function pass() {
    if (!job || !document.body || job.passes >= MOST_PASSES) { observer.disconnect(); return }
    job.passes++
    const began = performance.now()
    const page = readPage()
    page.spaced = normalise(page.text, true)
    const found = place(job.items, page)
    job.marks = job.items.filter((item) => found.has(item.id))
      .map((item) => ({ item, ranges: rangesFor(found.get(item.id), page.nodes) }))
      .filter((mark) => mark.ranges.length)
    paint()
    job.cost = performance.now() - began
    report()
  }

  function report() {
    if (!job) return
    const now = performance.now()
    if (job.marks.length !== job.found) { job.found = job.marks.length; job.quietSince = now }
    if (document.readyState !== 'complete') job.quietSince = now
    job.settled ||= job.found === job.items.length || now - job.quietSince >= QUIET || now - job.began >= GIVE_UP
    const said = `${job.found} ${job.settled}`
    if (said !== job.said) {
      job.said = said
      post({ type: 'status', token: job.token, found: job.found, settled: job.settled })
    }
    clearTimeout(job.settling)
    if (!job.settled) job.settling = setTimeout(report, 500)
  }

  function clear() {
    if (job) for (const timer of [job.timer, job.end, job.settling]) clearTimeout(timer)
    job = null
    observer.disconnect()
    erase()
  }

  /** Marks `items` ({id, text, start, end, color, note}) in place of any before; `token` comes back in every message. */
  function apply(token, items, style) {
    clear()
    buildSheet(style)
    const now = performance.now()
    job = { token, items, marks: [], found: -1, passes: 0, cost: 0, began: now, quietSince: now, until: 0, settled: false }
    if (!document.body) return
    watch(WATCH)
    pass()
  }

  document.addEventListener('DOMContentLoaded', () => { if (job) { watch(WATCH); pass() } })
  // Fonts, images and styles are in: what shows may have changed without the DOM changing.
  window.addEventListener('load', schedule)

  // The page may turn dark or light while it is open.
  const repaint = () => setTimeout(() => { if (job?.marks.length) paint() }, 400)
  matchMedia('(prefers-color-scheme: dark)').addEventListener('change', repaint)
  new MutationObserver(repaint).observe(document.documentElement, { attributes: true })
  document.addEventListener('DOMContentLoaded', () =>
    new MutationObserver(repaint).observe(document.body, { attributes: true, attributeFilter: ['class', 'style', 'data-theme'] }))

  // ── The reader ──

  /** The noted mark at a point, with the box of the line that was hit. The shortest wins where marks overlap. */
  function noteAt(x, y, target) {
    let best = null
    for (const { item, ranges } of job?.marks ?? []) {
      if (!item.note) continue
      const length = ranges.reduce((sum, range) => sum + range.toString().length, 0)
      if (best && best.length <= length) continue
      for (const range of ranges) {
        // Something lying over the text was clicked, not the text.
        if (target && !target.contains(range.startContainer)) continue
        const box = [...range.getClientRects()].find((r) => x >= r.left && x <= r.right && y >= r.top && y <= r.bottom)
        if (box) { best = { id: item.id, length, x: box.x, y: box.y, width: box.width, height: box.height }; break }
      }
    }
    return best
  }

  document.addEventListener('click', (event) => {
    if (!event.isTrusted) return
    // A click may open a fold, or fetch more text.
    watch(10_000)
    schedule()
    if (event.button !== 0 || !(event.target instanceof Element) || !getSelection().isCollapsed) return
    if (event.target.closest('a[href], button, input, select, textarea, label, summary, [contenteditable]')) return
    const hit = noteAt(event.clientX, event.clientY, event.target)
    if (!hit) return
    post({ type: 'note', token: job.token, id: hit.id, x: hit.x, y: hit.y, width: hit.width, height: hit.height })
    window.addEventListener('scroll', () => post({ type: 'scrolled' }), { capture: true, once: true, passive: true })
  }, { capture: true })

  let lastScroll = 0
  window.addEventListener('scroll', () => {
    const now = performance.now()
    if (now - lastScroll < 1_000) return
    lastScroll = now
    watch(10_000)
  }, { capture: true, passive: true })

  // From here on the page may be moving because the reader asked, not because the address redirects.
  let touched = false
  for (const kind of ['pointerdown', 'keydown']) {
    window.addEventListener(kind, (event) => {
      if (touched || !event.isTrusted) return
      touched = true
      post({ type: 'touched' })
    }, { capture: true, passive: true })
  }

  window.karakeepMarks = { apply, clear, noteAt, passes: () => job?.passes ?? 0 }
  post({ type: 'ready' })
})()
