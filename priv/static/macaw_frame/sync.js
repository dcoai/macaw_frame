// The Frame's bus adapter (macaw_frame spec/10 §7.1; spec/01 §5.2), the client side of
// Macaw.Frame.Local, ported from visualize's VisualizeSync (Visualize.Hooks.Sync.js_bus/0).
// visualize dispatched vis:sync:<group> events on document; here a sync group is the
// :local keys "<group>", "<group>.brush", "<group>.item" and "<group>.view" on the page's
// one bus (bus() of /macaw_component/client.js). Values are domain values, never pixels.
//
// DOM contract:
//   data-mw-group  on the hook element or its nearest ancestor: the cell's sync group; none,
//                  and the hook publishes and subscribes nothing.
//   data-mw-local  (Macaw.Component.Client.attributes/2) the JSON list of declared keys; a
//                  key it does not list is never published or subscribed.
//   data-mw-events, data-mw-requests  the JSON lists of declared events and requests; a
//                  hook emits or requests only a declared name.
//   data-mw-x      "d0,d1,x0,x1,width" on the hook element, an ancestor or its first
//                  descendant carrying it: the x domain, its two ends' pixels, the drawing's
//                  viewBox width.
//   data-mw-x-kind "time" beside data-mw-x when the domain is epoch milliseconds, so an
//                  emitted window carries Dates (ISO 8601 UTC on the wire); else numbers.
//
// toDomain(chartX) = d0 + (chartX - x0)/(x1 - x0)*(d1 - d0); toChart(x) = x0 + (x - d0)/
// (d1 - d0)*(x1 - x0), the midpoint for a collapsed domain, null outside [min, max];
// toChartExtent([lo, hi]) clipped to the domain, null when disjoint.

import { bus, emit, request, names } from '/macaw_component/client.js';

// The names an element's component declares under an attribute: the JSON list on the
// nearest element carrying it; [] where none does.
export function declaredNames(el, attribute) {
  const holder = el && el.closest ? el.closest('[' + attribute + ']') : null;
  if (holder === null) return [];
  const list = JSON.parse(holder.getAttribute(attribute));
  return Array.isArray(list) ? list : [];
}

export function declaresEvent(el, name) {
  return typeof name === 'string' && declaredNames(el, names.eventsAttribute).includes(name);
}

export function declaresRequest(el, name) {
  return typeof name === 'string' && declaredNames(el, names.requestsAttribute).includes(name);
}

// emit(hook, name, {value, identity}) when the component declares the name; whether it was.
export function emitDeclared(hook, name, payload) {
  if (!declaresEvent(hook.el, name)) return false;
  emit(hook, name, payload);
  return true;
}

// request(hook, name, payload) when the component declares the name; whether it was.
export function requestDeclared(hook, name, payload) {
  if (!declaresRequest(hook.el, name)) return false;
  request(hook, name, payload);
  return true;
}

// The sync group of an element: data-mw-group on it or its nearest ancestor; null for none.
export function groupOf(el) {
  const holder = el.closest('[data-mw-group]');
  const group = holder ? holder.getAttribute('data-mw-group') : null;
  return group ? group : null;
}

// The x mapping {d0, d1, x0, x1, width, time}, from the element or an ancestor carrying
// data-mw-x, else its first descendant that does; null for none, or for a value that is not
// five numbers.
export function readMapping(el) {
  const node = el.closest('[data-mw-x]') || el.querySelector('[data-mw-x]');
  if (!node) return null;
  return parseMapping(node.getAttribute('data-mw-x'), node.getAttribute('data-mw-x-kind') === 'time');
}

export function parseMapping(text, time) {
  const x = (text || '').split(',').map(parseFloat);
  if (x.length !== 5 || x.some((n) => Number.isNaN(n))) return null;
  return { d0: x[0], d1: x[1], x0: x[2], x1: x[3], width: x[4], time: !!time };
}

// The domain value at a chart x: the inverse of the linear or time scale.
export function toDomain(m, chartX) {
  if (m.x1 === m.x0) return m.d0;
  return m.d0 + (chartX - m.x0) / (m.x1 - m.x0) * (m.d1 - m.d0);
}

// The chart x of a domain value; null for a clear or a value outside the domain, the middle
// of the range for a collapsed domain.
export function toChart(m, x) {
  if (x === null || x === undefined || typeof x !== 'number') return null;
  if (x < Math.min(m.d0, m.d1) || x > Math.max(m.d0, m.d1)) return null;
  if (m.d1 === m.d0) return (m.x0 + m.x1) / 2;
  return m.x0 + (x - m.d0) / (m.d1 - m.d0) * (m.x1 - m.x0);
}

// The chart pair [c0, c1], c0 <= c1, of a window [lo, hi] clipped to the domain; null for a
// clear or a window disjoint from it.
export function toChartExtent(m, extent) {
  if (!Array.isArray(extent) || extent.length !== 2) return null;
  const lo = Math.max(extent[0], Math.min(m.d0, m.d1));
  const hi = Math.min(extent[1], Math.max(m.d0, m.d1));
  if (!(lo <= hi)) return null;
  const a = toChart(m, lo);
  const b = toChart(m, hi);
  if (a === null || b === null) return null;
  return [Math.min(a, b), Math.max(a, b)];
}

// A domain value as an event carries it: a Date on a time scale, the number otherwise.
export function eventValue(m, v) {
  return m && m.time ? new Date(v) : v;
}

// A window [lo, hi], lo <= hi, of two chart xs.
export function domainWindow(m, c0, c1) {
  const a = toDomain(m, c0);
  const b = toDomain(m, c1);
  return [Math.min(a, b), Math.max(a, b)];
}

// A message from the element itself, an ancestor or a descendant is its own echo.
export function own(el, source) {
  return !!source && (source === el || el.contains(source) || (source.contains && source.contains(el)));
}

// The bus key of a channel ('', '.brush', '.item' or '.view') for the hook's element:
// "<group><channel>" when it has a group and declares that key in data-mw-local; else null.
export function keyFor(el, channel) {
  const group = groupOf(el);
  if (group === null) return null;
  const key = group + channel;
  return declaredNames(el, names.localAttribute).includes(key) ? key : null;
}

// Joins the hook to a channel: `callback(value)` for every other member's value, never its
// own echo. Called again after a patch, it follows a changed group. The links are kept on
// hook.syncLinks; unlink(hook) drops them all.
export function link(hook, channel, callback) {
  if (!hook.syncLinks) hook.syncLinks = new Map();
  const held = hook.syncLinks.get(channel);
  const key = keyFor(hook.el, channel);
  if (held && held.key === key) return;
  if (held && held.off) held.off();
  let off = null;
  if (key !== null) {
    off = bus().subscribe(hook.el, key, (value, source) => {
      if (own(hook.el, source)) return;
      callback(value);
    });
  }
  hook.syncLinks.set(channel, { key, off, callback });
}

// Every link of the hook joined again to its present group.
export function relink(hook) {
  if (!hook.syncLinks) return;
  for (const [channel, held] of [...hook.syncLinks]) link(hook, channel, held.callback);
}

export function unlink(hook) {
  if (!hook.syncLinks) return;
  for (const held of hook.syncLinks.values()) if (held.off) held.off();
  hook.syncLinks = null;
}

// Publishes a value on a channel the hook has a key for; whether it did.
export function publish(hook, channel, value) {
  const key = keyFor(hook.el, channel);
  if (key === null) return false;
  bus().publish(hook.el, key, value);
  return true;
}
