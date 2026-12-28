// Marks a bookmark's highlights on a live page, and tells the app what is selected and where the marks are. Runs in its own content world, so the page can't see or call it.
// The page's text is never changed: marks are drawn with the CSS Custom Highlight API, and the dots that stand for notes are
// in one element of our own.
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

  /** How much of the text saved from either side of a quote is still there, at one of its places. */
  function agreement(item, place, page) {
    const compared = (text) => normalise(text, false).low
    const [before, after] = [compared(item.prefix ?? ''), compared(item.suffix ?? '')]
    const here = [compared(page.text.slice(Math.max(0, place.start - 200), place.start)),
      compared(page.text.slice(place.end, place.end + 200))]
    let score = 0
    for (let i = 1; i <= before.length && before.at(-i) === here[0].at(-i); i++) score++
    for (let i = 0; i < after.length && after[i] === here[1][i]; i++) score++
    return score
  }

  const nearest = (places, expected) => places.reduce((best, next) =>
    Math.abs(next.start - expected) < Math.abs(best.start - expected) ? next : best)

  /** Places every item it can: id → [start, end). */
  function place(items, page) {
    const found = new Map()
    const repeated = []
    const anchors = []
    for (const item of items) {
      let places = candidates(item.text, page)
      if (places.length > 1 && (item.prefix || item.suffix)) {
        const scores = places.map((place) => agreement(item, place, page))
        const best = Math.max(...scores)
        places = places.filter((_, i) => scores[i] === best)
      }
      // Made here just now: it was at this very place.
      if (places.length > 1 && item.at >= 0) places = [nearest(places, item.at)]
      if (places.length === 1) {
        found.set(item.id, places[0])
        if (item.end > item.start) anchors.push({ saved: item.start, shift: places[0].start - item.start })
      } else if (places.length) {
        repeated.push({ item, places })
      }
    }
    for (const { item, places } of repeated) {
      let shift = null
      let closest = Infinity
      for (const anchor of anchors) {
        const distance = Math.abs(anchor.saved - item.start)
        if (distance < closest) { closest = distance; shift = anchor.shift }
      }
      const expected = item.start + (shift ?? articleStart(page))
      found.set(item.id, nearest(places, expected))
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
  /** Not one of the marks, so that painting them again leaves it. */
  const FLASH = 'karakeepflash'
  let sheet = null

  function buildSheet(style) {
    const rules = []
    for (const [colour, value] of Object.entries(style.marks)) {
      for (const shade of ['light', 'dark']) {
        rules.push(`::highlight(${NAME}${colour}-${shade}) { background-color: ${value[shade]} }`)
      }
    }
    for (const shade of ['light', 'dark']) {
      // Not saved yet: dashes above and below, and no colour.
      rules.push(`::highlight(${NAME}pending-${shade}) { text-decoration: underline overline dashed ${style.note[shade]} 1.5px;
        text-underline-offset: 3px }`)
    }
    for (const shade of ['light', 'dark']) {
      rules.push(`::highlight(${FLASH}-${shade}) { background-color: color-mix(in srgb, ${style.ink[shade]} 16%, transparent) }`)
    }
    sheet = new CSSStyleSheet()
    sheet.replaceSync(rules.join('\n'))
    buildDotSheet(style)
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
        add(`${item.pending ? 'pending' : item.color}-${shade}`, range)
      }
    }
    erase()
    for (const [name, highlight] of groups) {
      CSS.highlights.set(NAME + name, highlight)
    }
  }

  // ── Watching for late text ──

  const WATCH = 30_000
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
    bring()
    reportNow()
    job.cost = performance.now() - began
  }

  function clear() {
    if (job) for (const timer of [job.timer, job.end]) clearTimeout(timer)
    job = null
    observer.disconnect()
    erase()
    reportNow()
  }

  /** Marks `items` ({id, text, start, end, prefix, suffix, at, color, note, pending}) in place of any before; `token` comes back in every message. */
  function apply(token, items, style, open) {
    if (job) for (const timer of [job.timer, job.end]) clearTimeout(timer)
    buildSheet(style)
    job = { token, items, open, marks: [], passes: 0, cost: 0, until: 0 }
    erase()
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

  /** The mark at a point. The shortest wins where marks overlap. */
  function markAt(x, y, target) {
    let best = null
    for (const { item, ranges } of job?.marks ?? []) {
      if (best && best.length <= item.text.length) continue
      for (const range of ranges) {
        // Something lying over the text was clicked, not the text.
        if (target && !target.contains(range.startContainer)) continue
        if ([...range.getClientRects()].some((r) => x >= r.left && x <= r.right && y >= r.top && y <= r.bottom)) {
          best = { id: item.id, length: item.text.length }
          break
        }
      }
    }
    return best?.id ?? null
  }

  const CONTROLS = 'a[href], button, input, select, textarea, label, summary, [contenteditable]'

  window.addEventListener('click', (event) => {
    if (!event.isTrusted) return
    // The tap has been answered already.
    if (performance.now() - tappedAt < 700) return
    // A click may open a fold, or fetch more text.
    watch(10_000)
    schedule()
    // A dot answers for itself.
    if (event.button !== 0 || !job || event.target === holder) return
    // The target of a click in a component is inside it.
    const target = event.composedPath()[0]
    const plain = target instanceof Element && !target.closest(CONTROLS) && getSelection().isCollapsed
    // Null is a click elsewhere, which puts an open note away.
    post({ type: 'click', token: job.token, id: plain ? markAt(event.clientX, event.clientY, target) : null })
  }, { capture: true })

  // On a touch screen WebKit makes a click only of a tap on something that looks clickable, which marked words don't.
  let touch = null
  let tappedAt = -Infinity
  const FINGER = 22

  /** What a tap is for: the nearest dot within a finger's reach, the mark under it, or null for elsewhere. */
  function tapAt(x, y, target) {
    if (!(target instanceof Element)) return null
    if (target !== holder && target.closest(CONTROLS)) return null
    let near = null
    for (const [id, dot] of dots) {
      if (dot.hidden) continue
      const box = dot.getBoundingClientRect()
      const away = Math.hypot(box.x + box.width / 2 - x, box.y + box.height / 2 - y)
      if (away <= FINGER && away < (near?.away ?? Infinity)) near = { id, away }
    }
    return near?.id ?? markAt(x, y, target)
  }

  window.addEventListener('pointerdown', (event) => {
    if (event.pointerType === 'mouse') return
    touch = event.isPrimary ? { x: event.clientX, y: event.clientY, at: performance.now(), hadSelection: !getSelection().isCollapsed } : null
  }, { capture: true, passive: true })
  window.addEventListener('pointercancel', () => { touch = null }, { capture: true, passive: true })
  window.addEventListener('pointerup', (event) => {
    const began = touch
    touch = null
    if (!began || !event.isTrusted || !job || performance.now() - began.at > 350) return
    if (Math.hypot(event.clientX - began.x, event.clientY - began.y) > 10) return
    tappedAt = performance.now()
    watch(10_000)
    schedule()
    // A tap that drops a selection does nothing else.
    const id = began.hadSelection ? null : tapAt(event.clientX, event.clientY, event.composedPath()[0])
    post({ type: 'click', token: job.token, id })
  }, { capture: true, passive: true })

  // ── Where the marks are ──

  let reporting = false
  let reported = ''
  let pointed = null

  /** The lines of a mark as they lie on screen: the ranges of one line are one box. */
  function linesOf(ranges) {
    const lines = []
    for (const range of ranges) {
      for (const { x, y, width, height } of range.getClientRects()) {
        if (width < 1 || height < 1) continue
        const last = lines.at(-1)
        // Bold or a link within a line sits a little higher or lower.
        if (last && Math.abs(last[1] + last[3] - y - height) < height / 2 && x >= last[0]) {
          const bottom = Math.max(last[1] + last[3], y + height)
          last[1] = Math.min(last[1], y)
          last[2] = Math.max(last[0] + last[2], x + width) - last[0]
          last[3] = bottom - last[1]
        } else if (lines.length < 200) lines.push([x, y, width, height])
      }
    }
    return lines
  }

  /** At the next frame, puts the dots where the marks are now, and says where the one whose note shows is, if it moved. */
  function report() {
    if (reporting) return
    reporting = true
    requestAnimationFrame(() => { reporting = false; reportNow() })
  }

  function reportNow() {
    placeDots()
    const spots = []
    for (const { item, ranges } of job?.marks ?? []) {
      if (item.id !== job.open) continue
      const lines = linesOf(ranges)
      if (lines.length) spots.push({ id: item.id, lines })
    }
    const message = { type: 'layout', token: job?.token ?? 0, spots, scroll: spots.length ? [scrollX, scrollY] : [0, 0] }
    const now = JSON.stringify(message)
    if (now === reported) return
    reported = now
    post(message)
  }

  /** The app is showing this mark's note, or is about to, and must know where the mark is. */
  function follow(id) {
    if (!job) return
    job.open = id
    reportNow()
  }

  // ── Going to a mark ──

  /** The mark to bring into view. Kept there for a few seconds, as what loads above it pushes it away, or until the reader does something. */
  let sought = null

  function seek(id) {
    clearTimeout(sought?.timer)
    sought = { id, until: Infinity, timer: null }
    giveUpLater()
    bring()
  }

  function giveUpLater() {
    const mine = sought
    mine.timer = setTimeout(() => {
      if (sought !== mine || mine.until !== Infinity) return
      if (document.readyState !== 'complete') giveUpLater()
      // It may still come, and is then gone to.
      else post({ type: 'sought', id: mine.id, found: false })
    }, 6_000)
  }

  function bring() {
    if (!sought) return
    if (performance.now() > sought.until) { sought = null; return }
    const ranges = job?.marks.find((mark) => mark.item.id === sought.id)?.ranges
    const element = ranges?.[0].startContainer.parentElement
    if (!element || innerHeight < 50) return
    /** How far its first line is from where the eye goes first, a little above the middle. */
    const away = () => {
      const box = [...ranges[0].getClientRects()].find((r) => r.width >= 1 && r.height >= 1)
      return box ? box.top + box.height / 2 - innerHeight * 0.4 : 0
    }
    if (Math.abs(away()) > 40) {
      // This also scrolls any box it is in.
      element.scrollIntoView({ block: 'center', inline: 'nearest', behavior: 'instant' })
      scrollBy({ top: away(), behavior: 'instant' })
    }
    if (sought.until !== Infinity) return
    sought.until = performance.now() + 5_000
    post({ type: 'sought', id: sought.id, found: true })
    const name = `${FLASH}-${hasLightText(element) ? 'dark' : 'light'}`
    const flash = new Highlight(...ranges)
    flash.priority = 1
    CSS.highlights.set(name, flash)
    setTimeout(() => { if (CSS.highlights.get(name) === flash) CSS.highlights.delete(name) }, 900)
  }

  for (const kind of ['wheel', 'pointerdown', 'keydown']) {
    window.addEventListener(kind, (event) => { if (event.isTrusted) sought = null }, { capture: true, passive: true })
  }

  // ── The dots ──

  // One element beside the page's body holds them all, so no text is split or moved, and the page's own scripts find
  // everything as they left it. Being part of the document, the dots scroll with the words. The page can't look inside.
  const holder = document.createElement('karakeep-notes')
  const inside = holder.attachShadow({ mode: 'closed' })
  /** Mark id → its dot. */
  const dots = new Map()
  const DOT = 12
  const REACH = 24

  function buildDotSheet(style) {
    const sheet = new CSSStyleSheet()
    sheet.replaceSync(`
      :host { all: initial !important; position: absolute !important; top: 0 !important; left: 0 !important; width: 0 !important;
        height: 0 !important; z-index: 2147483647 !important; pointer-events: none !important }
      button { all: initial; position: absolute; width: ${REACH}px; height: ${REACH}px; cursor: pointer; pointer-events: auto;
        -webkit-user-select: none }
      button[hidden] { display: none }
      button::before { content: ''; position: absolute; inset: ${(REACH - DOT) / 2}px; box-sizing: border-box; border-radius: 50%;
        border: 3px solid var(--ring); background: var(--ink); transition: transform 0.12s ease-out }
      button:hover::before, button:focus-visible::before, button.open::before { transform: scale(1.35) }
      button:focus-visible::before { outline: 2px solid var(--ink); outline-offset: 1px }
      @media (prefers-reduced-motion: reduce) { button::before { transition: none } }
      @media print { button { display: none } }`)
    inside.adoptedStyleSheets = [sheet]
    dotColours = style
  }
  let dotColours = null

  function makeDot(id) {
    const dot = document.createElement('button')
    dot.setAttribute('aria-label', 'Note')
    dot.addEventListener('click', (event) => {
      if (event.isTrusted && job) post({ type: 'click', token: job.token, id })
    })
    inside.append(dot)
    dots.set(id, dot)
    return dot
  }

  /** Whether the end of a mark can be seen: not under a fixed header, nor scrolled out of a box of its own. */
  function isInSight(element, x, y) {
    for (let e = element; e && e !== document.body; e = e.parentElement) {
      if (getComputedStyle(e).overflow === 'visible') continue
      const box = e.getBoundingClientRect()
      if (x < box.left || x > box.right || y < box.top || y > box.bottom) return false
    }
    if (x < 0 || y < 0 || x >= innerWidth || y >= innerHeight) return true
    const top = document.elementsFromPoint(x, y).find((e) => e !== holder)
    if (top && !top.contains(element) && !element.contains(top)) return false
    return true
  }

  /** Puts a dot at the upper corner where each noted mark ends, above the words rather than on them. */
  function placeDots() {
    const wanted = new Map()
    for (const { item, ranges } of job?.marks ?? []) {
      if (!item.note) continue
      const range = ranges.at(-1)
      const box = [...range.getClientRects()].findLast((r) => r.width >= 1 && r.height >= 1)
      const element = range.startContainer.parentElement
      if (box && element) wanted.set(item.id, { item, box, element })
    }
    for (const [id, dot] of dots) if (!wanted.has(id)) { dot.remove(); dots.delete(id) }
    if (!wanted.size) { holder.remove(); return }
    if (!holder.isConnected) document.documentElement.append(holder)
    const origin = holder.getBoundingClientRect()
    const width = document.documentElement.clientWidth
    const taken = []
    // Measured first and moved after, so the page is laid out once.
    const moves = [...wanted].map(([id, { item, box, element }]) => {
      const shown = isInSight(element, box.right - 1, box.top + box.height / 2)
      let x = Math.min(box.right + 2, width - REACH / 2)
      const y = Math.max(box.top - 1, DOT / 2 - scrollY)
      // Marks that end together have their dots side by side.
      while (shown && taken.some((t) => Math.abs(t.x - x) < DOT && Math.abs(t.y - y) < DOT)) {
        // At the edge there is no more room that way.
        if (x + DOT + REACH / 2 > width) break
        x += DOT
      }
      if (shown) taken.push({ x, y })
      return { id, item, shown, x: x - origin.left - REACH / 2, y: y - origin.top - REACH / 2 }
    })
    for (const { id, item, shown, x, y } of moves) {
      const dot = dots.get(id) ?? makeDot(id)
      dot.hidden = !shown
      dot.className = id === job.open ? 'open' : ''
      dot.style.left = `${x}px`
      dot.style.top = `${y}px`
      // The dark theme's marks are see-through, which is too faint for so small a thing.
      dot.style.setProperty('--ring', dotColours.marks[item.color].light)
      dot.style.setProperty('--ink', dotColours.ink.light)
    }
  }

  /** The dot at a point, which may reach a little over the words of another mark. */
  function dotAt(x, y) {
    for (const [id, dot] of dots) {
      const box = dot.getBoundingClientRect()
      if (box.width && x >= box.left && x <= box.right && y >= box.top && y <= box.bottom) return id
    }
    return null
  }

  window.addEventListener('resize', moved)
  window.addEventListener('scroll', moved, { capture: true, passive: true })

  /** The note goes with the page at once; the toolbar hides until it is still again. */
  function moved() {
    report()
    if (!offered) return
    if (boxed) post({ type: 'selection', x: 0, y: 0, width: 0, height: 0 })
    boxed = false
    settle(200)
  }
  document.addEventListener('DOMContentLoaded', () => {
    // Pictures arriving push the text down without changing the DOM.
    const sizes = new ResizeObserver(() => { bring(); report() })
    sizes.observe(document.documentElement)
    sizes.observe(document.body)
  })

  window.addEventListener('pointermove', (event) => {
    if (!job?.marks.length || event.buttons) return
    const { clientX: x, clientY: y, target } = event
    point(target === holder ? dotAt(x, y) : target instanceof Element ? markAt(x, y, target) : null)
  }, { capture: true, passive: true })
  document.addEventListener('pointerleave', () => point(null))

  function point(id) {
    if (id === pointed || !job) return
    pointed = id
    post({ type: 'pointed', token: job.token, id })
  }

  // ── The selection ──

  let settling = null
  let pressed = false
  /** The app has been told that there is one. */
  let offered = false
  /** And where. */
  let boxed = false

  /** The selected text as [start, end) in the page's text, without the blanks at its ends. Null if there is none. */
  function selected(page) {
    const selection = getSelection()
    if (!selection?.rangeCount || selection.isCollapsed) return null
    const range = selection.getRangeAt(0)
    const holder = range.commonAncestorContainer
    const element = holder instanceof Element ? holder : holder.parentElement
    if (!element || element.isContentEditable || element.closest('input, textarea')) return null
    let start = -1
    let end = -1
    for (const { node, start: at } of page.nodes) {
      if (!range.intersectsNode(node)) continue
      const from = at + (node === range.startContainer ? range.startOffset : 0)
      const to = at + (node === range.endContainer ? range.endOffset : node.data.length)
      if (from >= to) continue
      if (start < 0) start = from
      end = to
    }
    if (start < 0) return null
    const text = page.text.slice(start, end)
    const trimmed = text.trim()
    if (!trimmed) return null
    start += text.length - text.trimStart().length
    return { start, end: start + trimmed.length }
  }

  const nothing = () => {
    if (!offered) return
    offered = false
    post({ type: 'selection' })
  }

  /** Says where the selection is, or that there is none. */
  function offer() {
    const selection = getSelection()
    if (!selection?.rangeCount || selection.isCollapsed || !selection.toString().trim()) return nothing()
    if (!offered && (!document.body || !selected(readPage()))) return
    let box = null
    for (const { left, top, right, bottom } of selection.getRangeAt(0).getClientRects()) {
      if (right - left < 1 || bottom <= 0 || top >= innerHeight) continue
      box = box ? [Math.min(box[0], left), Math.min(box[1], top), Math.max(box[2], right), Math.max(box[3], bottom)]
        : [left, top, right, bottom]
    }
    offered = true
    boxed = !!box
    // Scrolled out of sight it is still there to act on.
    post({ type: 'selection', x: box?.[0] ?? 0, y: box?.[1] ?? 0,
      width: box ? box[2] - box[0] : 0, height: box ? box[3] - box[1] : 0 })
  }

  function settle(delay) {
    clearTimeout(settling)
    settling = setTimeout(() => { if (!pressed) offer() }, delay)
  }

  /** What to save of the selection, which is then dropped. `at` is its place on this page, for as long as it is open. */
  function take() {
    if (!document.body) return null
    const page = readPage()
    const found = selected(page)
    getSelection()?.removeAllRanges()
    nothing()
    if (!found) return null
    const { start, end } = found
    const top = articleStart(page)
    const offset = start >= top ? start - top : start
    return { text: page.text.slice(start, end), start: offset, end: offset + end - start, at: start,
      prefix: page.text.slice(Math.max(0, start - 32), start), suffix: page.text.slice(end, end + 32) }
  }

  document.addEventListener('selectionchange', () => settle(200))
  window.addEventListener('pointerdown', (event) => {
    if (event.button !== 0) return
    pressed = true
    nothing()
  }, { capture: true, passive: true })
  for (const kind of ['pointerup', 'pointercancel', 'dragend']) {
    window.addEventListener(kind, () => { pressed = false; settle(50) }, { capture: true, passive: true })
  }
  // The menu is about to ask.
  window.addEventListener('contextmenu', () => { pressed = false; offer() }, { capture: true })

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

  window.karakeepMarks = { apply, clear, follow, seek, take, markAt, tapAt: (x, y) => tapAt(x, y, document.elementFromPoint(x, y)), dots: () => [...dots].map(([id, dot]) => ({ id, hidden: dot.hidden, box: dot.getBoundingClientRect().toJSON() })), found: () => job?.marks.length ?? 0,
    passes: () => job?.passes ?? 0 }
  post({ type: 'ready' })
  // Until then the web view would only show white.
  new PerformanceObserver((list, observer) => {
    if (!list.getEntriesByName('first-contentful-paint').length) return
    observer.disconnect()
    post({ type: 'painted' })
  }).observe({ type: 'paint', buffered: true })
})()
