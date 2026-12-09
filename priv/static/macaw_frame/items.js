// The drawing's items as the hooks read them (macaw_frame spec/10 §7.1, §7.3), ported from
// visualize's VisualizeItems (Visualize.Hooks.Tooltip.js_items/0): the item under a pointer
// on an SVG (its keyed element) or on a canvas (the hit index), its key, its declared
// identity and its declared fields, and the drawing's geometry.
//
// DOM contract:
//   On an SVG drawing, each element drawn from a row: data-mw-item (its key in the drawing,
//   "<frame>.<layer>.<row>", the hooks' own, never sent), data-mw-value (the declared fields,
//   a JSON list of [field, value] pairs), data-mw-identity (the declared identity as JSON,
//   absent where none is declared); on it or an ancestor up to the hook element, the nearest
//   winning: data-mw-event and data-mw-context-event (the layer's declared names).
//   On a canvas drawing, on the hook element or its first descendant carrying it:
//   data-mw-items, the hit index, a JSON array, one entry per layer with an event,
//   {"event", "context", "frame", "items"}, each item [item, identity, value, "r", x, y, w, h],
//   [item, identity, value, "c", cx, cy, r] or [item, identity, value, "p", x, y, w, h, d,
//   [a, b, c, d, e, f], filled, width], in the chart's user units, the last drawn on top.
//   data-mw-size "width,height": the drawing's size in user units, on the hook element, an
//   ancestor or a descendant; else the drawing's viewBox, else its canvas size.
//
// An item read is {item, event, context, identity, value, element}: identity undefined where
// none is declared, value [] where none is written.

import { emitDeclared } from './sync.js';

export function parseJSON(text) {
  return text === null || text === undefined || text === '' ? undefined : JSON.parse(text);
}

// The nearest attribute on an element or an ancestor, searched no further than root.
export function nearestAttr(root, el, attribute) {
  for (let node = el; node; node = node.parentElement) {
    if (node.hasAttribute(attribute)) return node.getAttribute(attribute);
    if (node === root) return null;
  }
  return null;
}

// The drawing: the hook element when it is an <svg> or a <canvas>, else its first one.
export function drawingOf(el) {
  const tag = el.tagName ? el.tagName.toLowerCase() : '';
  if (tag === 'svg' || tag === 'canvas') return el;
  return el.querySelector('svg, canvas') || el;
}

// The drawing's size in user units: data-mw-size near the hook element, else the drawing's
// viewBox, else a canvas's size, else its box.
export function sizeOf(el, drawing) {
  const holder = el.closest('[data-mw-size]') || el.querySelector('[data-mw-size]');
  if (holder) {
    const size = holder.getAttribute('data-mw-size').split(',').map(parseFloat);
    if (size.length === 2 && size[0] > 0 && size[1] > 0) return size;
  }
  const d = drawing || drawingOf(el);
  const box = d.getAttribute && d.getAttribute('viewBox');
  if (box) {
    const v = box.split(/[\s,]+/).map(parseFloat);
    if (v.length === 4 && v[2] > 0 && v[3] > 0) return [v[2], v[3]];
  }
  if (d.tagName && d.tagName.toLowerCase() === 'canvas' && d.width > 0 && d.height > 0) return [d.width, d.height];
  const rect = d.getBoundingClientRect();
  return [rect.width, rect.height];
}

// A client point in the drawing's user units, through its box and size; null outside it.
export function chartPoint(el, clientX, clientY) {
  if (typeof clientX !== 'number' || typeof clientY !== 'number') return null;
  const drawing = drawingOf(el);
  const rect = drawing.getBoundingClientRect();
  if (!(rect.width > 0) || !(rect.height > 0)) return null;
  const size = sizeOf(el, drawing);
  const x = (clientX - rect.left) * size[0] / rect.width;
  const y = (clientY - rect.top) * size[1] / rect.height;
  if (x < 0 || y < 0 || x > size[0] || y > size[1]) return null;
  return { x, y };
}

// A rectangle in user units as a page rectangle over the drawing.
export function pageBox(el, x, y, w, h) {
  const drawing = drawingOf(el);
  const rect = drawing.getBoundingClientRect();
  const size = sizeOf(el, drawing);
  const kx = rect.width / size[0];
  const ky = rect.height / size[1];
  return {
    left: rect.left + window.scrollX + x * kx, top: rect.top + window.scrollY + y * ky,
    width: w * kx, height: h * ky
  };
}

// The hit index near the hook element, parsed once per value and kept on `cache`. The
// server writes it as keyed pieces, so a move resends only the piece it changed: the
// <i data-c> children of the [data-mw-items] element, each a JSON object of a layer's
// entry, {layer, event, context, frame, items}, its items one run of the layer's; the
// pieces of one layer are joined back into one entry, in order. An attribute value on the
// holder, when there is one, is the whole index as one JSON array.
export function readIndex(el, cache) {
  const holder = el.hasAttribute('data-mw-items') ? el : el.querySelector('[data-mw-items]');
  if (!holder) return [];
  const own = holder.getAttribute('data-mw-items');
  const pieces = own ? null : Array.from(holder.querySelectorAll('i[data-c]'), (i) => i.getAttribute('data-c'));
  const raw = own || pieces.join('\n');
  if (raw !== cache.itemsRaw) {
    cache.itemsRaw = raw;
    cache.items = own ? JSON.parse(own) : joinPieces(pieces);
  }
  return cache.items;
}

function joinPieces(pieces) {
  const entries = [];
  const byLayer = new Map();
  for (const text of pieces) {
    const piece = JSON.parse(text);
    let entry = byLayer.get(piece.layer);
    if (!entry) {
      entry = { event: piece.event, context: piece.context, frame: piece.frame, items: [], tips: [] };
      byLayer.set(piece.layer, entry);
      entries.push(entry);
    }
    // Each item's tooltip text, aligned with the items (null where it shows none).
    piece.items.forEach((item, i) => {
      entry.items.push(item);
      entry.tips.push(Array.isArray(piece.tips) && typeof piece.tips[i] === 'string' ? piece.tips[i] : null);
    });
  }
  return entries;
}

let probe = null;

// A path's own test where the browser has one, its fill and its stroke through a context of
// its own with the path's matrix; its box where it has none.
function inPath(item, x, y) {
  if (typeof Path2D !== 'function') return true;
  if (!probe) probe = document.createElement('canvas').getContext('2d');
  if (!probe) return true;
  const path = new Path2D(item[8]);
  const m = item[9] || [1, 0, 0, 1, 0, 0];
  probe.setTransform(m[0], m[1], m[2], m[3], m[4], m[5]);
  probe.lineWidth = item[11] || 0;
  const filled = item[10] === true || item[10] === 1;
  const hit = (filled && probe.isPointInPath(path, x, y)) || (item[11] > 0 && probe.isPointInStroke(path, x, y));
  probe.setTransform(1, 0, 0, 1, 0, 0);
  return hit;
}

function holds(item, x, y) {
  switch (item[3]) {
    case 'r': return x >= item[4] && x <= item[4] + item[6] && y >= item[5] && y <= item[5] + item[7];
    case 'c': return (x - item[4]) ** 2 + (y - item[5]) ** 2 <= item[6] ** 2;
    case 'p':
      if (x < item[4] || x > item[4] + item[6] || y < item[5] || y > item[5] + item[7]) return false;
      return inPath(item, x, y);
    default: return false;
  }
}

// An item of the hit index as an item read.
function indexed(entry, item, i) {
  const tips = Array.isArray(entry.tips) ? entry.tips : [];
  return {
    item: item[0], event: entry.event || null, context: entry.context || null,
    identity: item[1] === null ? undefined : item[1], value: Array.isArray(item[2]) ? item[2] : [],
    element: null, shape: item, tip: typeof tips[i] === 'string' ? tips[i] : null
  };
}

// The topmost item of the index under a point in user units; null for none.
export function hit(index, x, y) {
  for (let e = index.length - 1; e >= 0; e--) {
    const entry = index[e];
    const items = entry.items || [];
    for (let i = items.length - 1; i >= 0; i--) {
      if (holds(items[i], x, y)) return indexed(entry, items[i], i);
    }
  }
  return null;
}

// An item's box in user units [x, y, w, h], from its shape in the index.
export function shapeBox(shape) {
  if (shape[3] === 'c') return [shape[4] - shape[6], shape[5] - shape[6], 2 * shape[6], 2 * shape[6]];
  return [shape[4], shape[5], shape[6], shape[7]];
}

// The item an element of the SVG drawing is, read from it and its ancestors up to root.
export function elementItem(root, el) {
  return {
    item: el.getAttribute('data-mw-item'),
    event: nearestAttr(root, el, 'data-mw-event'),
    context: nearestAttr(root, el, 'data-mw-context-event'),
    identity: parseJSON(nearestAttr(root, el, 'data-mw-identity')),
    value: parseJSON(nearestAttr(root, el, 'data-mw-value')) || [],
    element: el, shape: null
  };
}

// The item under a pointer event inside root: the keyed element under it on an SVG, else
// the topmost item of the hit index; null over nothing keyed.
export function itemAt(root, cache, e) {
  const target = underBrush(e.target, e.clientX, e.clientY);
  const el = target && target.closest ? target.closest('[data-mw-item]') : null;
  if (el && root.contains(el)) return elementItem(root, el);
  const index = readIndex(root, cache);
  if (index.length === 0) return null;
  const at = chartPoint(root, e.clientX, e.clientY);
  return at ? hit(index, at.x, at.y) : null;
}

// The element under a point, looked through the brush's overlay (macaw_frame#157): the
// brush's capture rectangle lies over the marks, so a target inside .mw-frame-brush is
// replaced by the first element under the point outside it; any other target is kept.
export function underBrush(target, clientX, clientY) {
  if (!target || !target.closest || !target.closest('.mw-frame-brush')) return target;
  if (typeof document.elementsFromPoint !== 'function') return target;
  const below = document.elementsFromPoint(clientX, clientY).find((el) => !el.closest('.mw-frame-brush'));
  return below || target;
}

// The item whose key is `key`: its element on an SVG, else its entry in the hit index.
export function findItem(root, cache, key) {
  if (typeof key !== 'string') return null;
  const el = Array.from(root.querySelectorAll('[data-mw-item]')).find((n) => n.getAttribute('data-mw-item') === key);
  if (el) return elementItem(root, el);
  for (const entry of readIndex(root, cache)) {
    const item = (entry.items || []).find((i) => i[0] === key);
    if (item) return indexed(entry, item);
  }
  return null;
}

// Two identities equal as values: objects field by field, whatever their order.
export function sameIdentity(a, b) {
  if (a === b) return true;
  if (a === null || b === null || typeof a !== 'object' || typeof b !== 'object') return false;
  if (Array.isArray(a) !== Array.isArray(b)) return false;
  const ka = Object.keys(a);
  const kb = Object.keys(b);
  if (ka.length !== kb.length) return false;
  return ka.every((k) => Object.prototype.hasOwnProperty.call(b, k) && sameIdentity(a[k], b[k]));
}

// The item carrying an identity: its element on an SVG, else its entry in the hit index.
export function findIdentity(root, cache, identity) {
  if (identity === null || identity === undefined) return null;
  const el = Array.from(root.querySelectorAll('[data-mw-identity]'))
    .find((n) => sameIdentity(parseJSON(n.getAttribute('data-mw-identity')), identity));
  if (el) return elementItem(root, el.closest('[data-mw-item]') || el);
  for (const entry of readIndex(root, cache)) {
    const item = (entry.items || []).find((i) => sameIdentity(i[1], identity));
    if (item) return indexed(entry, item);
  }
  return null;
}

// The event of an item on the wire (§7.1): its layer's declared event, else "pick" (or
// with kind 'context' its context event, none without one), sent only where declared, with
// the item's declared fields as value and its declared identity; never a datum, an item key
// or an ordinal. Whether it was sent.
export function emitItem(hook, item, kind) {
  const name = kind === 'context' ? item.context : (item.event || 'pick');
  if (!name) return false;
  return emitDeclared(hook, name, { value: item.value, identity: item.identity });
}

// A pick of nothing: identity none, value [].
export function emitNothing(hook) {
  return emitDeclared(hook, 'pick', { value: [] });
}
