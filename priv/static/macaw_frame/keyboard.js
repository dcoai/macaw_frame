// FrameKeyboard (macaw_frame spec/11 §5.6, §6; spec/10 §7.12, §7.1, §7.2), ported from
// visualize's KeyboardHook (Visualize.Hooks.Keyboard.js_hook/0): the frame is one tab stop in
// which the arrow keys move between points (ArrowRight/Left within a series, ArrowDown/Up
// across series at the same index, by column and row in a grid), Home and End to the series'
// ends, Escape forgets the point, Enter picks it (or clicks a keyed one), the Menu key or
// Shift+F10 emits a keyed point's context event. The page's one announcer reads it:
// announce(el, {name: "point", text, politeness: "polite"}), the counts on focus and each
// answered move's readout; a following answer announces nothing.
//
// Two ways to answer:
//   - With the request transition (data-mw-requests lists "key"): the hook sends
//     request(this, "key", {from, moves, seq}), at most one in flight, keys pressed meanwhile
//     joined to the next; answers arrive through onAnswer(this, "key"), and the render's
//     following answer as data-mw-point. "arm" on focus and "disarm" on blur where declared.
//   - Without it: the Frame writes every point as data-mw-points and the hook answers on the
//     client from them, sending no request.
//
// Mounted on the frame's tab stop. DOM contract (on the hook element):
//   data-mw-name      the frame's name, read in the counts' sentence
//   data-mw-focused   JSON object of SVG presentation attributes over the marker's defaults
//   data-mw-size      "width,height" of the drawing (else its viewBox, items.js)
//   data-mw-point     the following answer, JSON {seq, at, point, series, points}
//   data-mw-points    (without the request transition) JSON array of series, each
//                     {"name": s, "grid": bool, "points": [[x, y, text, key, cell], ...]}:
//                     x, y the point's position in the drawing's pixels (null for none),
//                     text its readout, key null or {event, context, frame, layer, item},
//                     cell null or [column, row]
//   data-mw-graph     (a diagram, spec/11 §5.7) JSON {walk, intro, out, in, stops}: the
//                     arrows follow a stop's outgoing edges, Shift+arrows its incoming ones,
//                     PageDown/PageUp move in order and Home/End to the ends, all answered
//                     here from the walk, with no request; focus reads its intro
//   data-mw-selection the text of the selection the drawing shows; a change is announced
//                     under "selection"
//   data-mw-observes, data-mw-group (key "<group>.item"), data-mw-items (items.js)
// An answer's point is {series, index, text, x, y, layer, key, cell}; a key's item is the
// drawn element's data-mw-item, whose data-mw-value and data-mw-identity an event carries.
// Classes: mw-frame-overlay mw-frame-focus (the marker's <svg>), mw-frame-focus-marker.

import { announce, onAnswer } from '/macaw_component/client.js';
import { relink, unlink, publish, declaresRequest, requestDeclared } from './sync.js';
import { findItem, itemAt, emitItem, emitNothing, sizeOf, drawingOf } from './items.js';

const SVG_NS = 'http://www.w3.org/2000/svg';

function svgNode(tag, className) {
  const node = document.createElementNS(SVG_NS, tag);
  node.setAttribute('class', className);
  return node;
}

// -- the client's answers, from the written points (spec/11 §5.4's moves) ------------------------

function clampAt(series, at) {
  if (!at || series.length === 0) return null;
  const s = Math.min(Math.max(at.series, 0), series.length - 1);
  const n = series[s].points.length;
  if (n === 0) return null;
  return { series: s, index: Math.min(Math.max(at.index, 0), n - 1) };
}

function nearestPoint(series, x, y) {
  let best = null;
  series.forEach((one, s) => one.points.forEach((p, i) => {
    if (p[0] === null || p[1] === null || p[0] === undefined || p[1] === undefined) return;
    const dx = Math.abs(p[0] - x);
    const dy = Math.abs(p[1] - y);
    if (best === null || dx < best.dx - 0.5 || (Math.abs(dx - best.dx) <= 0.5 && dy < best.dy)) {
      best = { series: s, index: i, dx, dy };
    }
  }));
  return best ? { series: best.series, index: best.index } : null;
}

function keyedPoint(series, item) {
  for (let s = 0; s < series.length; s++) {
    const i = series[s].points.findIndex((p) => p[3] && p[3].item === item);
    if (i >= 0) return { series: s, index: i };
  }
  return null;
}

// In a grid: the nearest cell holding a point in the direction, the same row for next and
// previous, the same column for the series moves; the point stays at an edge.
function gridStep(points, at, move) {
  const here = points[at.index][4];
  if (!here) return at;
  let best = null;
  points.forEach((p, i) => {
    const cell = p[4];
    if (!cell) return;
    const across = move === 'next' || move === 'previous';
    if (across ? cell[1] !== here[1] : cell[0] !== here[0]) return;
    const d = across ? cell[0] - here[0] : cell[1] - here[1];
    const forward = move === 'next' || move === 'next_series';
    if (forward ? d <= 0 : d >= 0) return;
    if (best === null || Math.abs(d) < best.d) best = { index: i, d: Math.abs(d) };
  });
  return best ? { series: at.series, index: best.index } : at;
}

function step(series, at, move) {
  if (move && typeof move === 'object') {
    if (Array.isArray(move.at)) return nearestPoint(series, move.at[0], move.at[1]) || at;
    if (typeof move.key === 'string') return keyedPoint(series, move.key) || at;
    return at;
  }
  if (at === null) {
    if (move === 'last') return clampAt(series, { series: 0, index: Infinity });
    return clampAt(series, { series: 0, index: 0 });
  }
  const one = series[at.series];
  const n = one.points.length;
  switch (move) {
    case 'first': return { series: at.series, index: 0 };
    case 'last': return { series: at.series, index: n - 1 };
    default: break;
  }
  if (one.grid) return gridStep(one.points, at, move);
  switch (move) {
    case 'next': return { series: at.series, index: Math.min(at.index + 1, n - 1) };
    case 'previous': return { series: at.series, index: Math.max(at.index - 1, 0) };
    case 'next_series': return clampAt(series, { series: Math.min(at.series + 1, series.length - 1), index: at.index }) || at;
    case 'previous_series': return clampAt(series, { series: Math.max(at.series - 1, 0), index: at.index }) || at;
    default: return at;
  }
}

// An answer as the server writes one (Macaw.Frame.Keyboard.payload/1).
function localAnswer(series, from, moves, seq) {
  const total = series.reduce((n, one) => n + one.points.length, 0);
  if (total === 0) return { seq, at: null, point: null, series: series.length, points: 0 };
  let at = clampAt(series, from);
  moves.forEach((move) => { at = step(series, at, move); });
  const p = at ? series[at.series].points[at.index] : null;
  const point = p ? {
    series: at.series, index: at.index, text: p[2], x: p[0] === undefined ? null : p[0],
    y: p[1] === undefined ? null : p[1], layer: p[3] ? p[3].layer : null, key: p[3] || null, cell: p[4] || null
  } : null;
  return { seq, at: point ? [at.series, at.index] : null, point, series: series.length, points: total };
}

// -- along a diagram's edges (spec/11 §5.7), from the written walk ------------------------------
//
// data-mw-graph: {walk, intro, out, in, stops}, each stop [item, x, y, name, text, out, in],
// each edge [stop, direction, label, edge] (Macaw.Frame.Keyboard.Graph). The state is
// {stop, via}: the stop stood on (null for none) and the edge the last move traveled,
// {edge, way}. Macaw.Frame.Test.EdgeWalk is this section's model, run over the same JSON.

// Each arrow's direction in the drawing, degrees clockwise from the right.
const ARROWS = { ArrowRight: 0, ArrowDown: 90, ArrowLeft: 180, ArrowUp: -90 };
const ORDER = { PageDown: 'next', PageUp: 'previous', Home: 'first', End: 'last' };

// How far a bearing turns from an arrow's direction, 0 to 180, to a tenth.
function turn(bearing, angle) {
  return Math.round(Math.abs(((((bearing - angle) % 360) + 540) % 360) - 180) * 10) / 10;
}

// The edge an arrow takes of a stop's edges: of those within 90° of its direction the
// nearest, ties in edge order; with none within 90°, every edge in edge order. `again` is
// the edge a Shift+arrow just came back along: the arrow takes the edge after it.
function chooseEdge(edges, angle, again) {
  let candidates = edges
    .map((e, i) => ({ e, i, d: e[1] === null ? null : turn(e[1], angle) }))
    .filter((c) => c.d !== null && c.d < 90)
    .sort((a, b) => (a.d - b.d) || (a.i - b.i));
  if (candidates.length === 0) candidates = edges.map((e, i) => ({ e, i }));
  const k = again === null ? -1 : candidates.findIndex((c) => c.e[3] === again);
  return candidates[k < 0 ? 0 : (k + 1) % candidates.length].e;
}

// One key over the walk: {state, said}, said the text announced or null.
function diagramStep(graph, state, key, shift) {
  const stops = graph.stops;
  const n = stops.length;
  if (n === 0) return { state, said: null };
  const at = state.stop;
  const readout = (i) => `${stops[i][4]}, ${i + 1} of ${n}`;
  if (ORDER[key]) {
    const move = ORDER[key];
    let i;
    if (move === 'first') i = 0;
    else if (move === 'last') i = n - 1;
    else if (at === null) i = 0;
    else i = move === 'next' ? Math.min(at + 1, n - 1) : Math.max(at - 1, 0);
    return { state: { stop: i, via: null }, said: readout(i) };
  }
  if (ARROWS[key] === undefined) return { state, said: null };
  if (at === null) return { state: { stop: 0, via: null }, said: readout(0) };
  const way = shift ? 'in' : 'out';
  const edges = stops[at][way === 'out' ? 5 : 6];
  if (edges.length === 0) return { state, said: `${stops[at][4]}: ${graph[way]}` };
  const again = way === 'out' && state.via && state.via.way === 'in' ? state.via.edge : null;
  const edge = chooseEdge(edges, ARROWS[key], again);
  const label = edge[2] === null || edge[2] === '' ? '' : `${edge[2]}, `;
  const said = `${label}${way === 'out' ? 'to' : 'from'} ${stops[edge[0]][3]}`;
  return { state: { stop: edge[0], via: { edge: edge[3], way } }, said };
}

// A stop as the hook's point: its position, readout and item.
function stopPoint(graph, i) {
  const s = graph.stops[i];
  return { series: 0, index: i, text: s[4], x: s[1], y: s[2], layer: null, key: { item: s[0] }, cell: null };
}

// The stop a click lands on: the one whose item it is, else the nearest placed.
function stopAt(graph, item, x, y) {
  if (typeof item === 'string') {
    const i = graph.stops.findIndex((s) => s[0] === item);
    if (i >= 0) return i;
  }
  if (x === null) return null;
  let best = null;
  graph.stops.forEach((s, i) => {
    if (s[1] === null || s[2] === null) return;
    const d = Math.hypot(s[1] - x, s[2] - y);
    if (best === null || d < best.d) best = { i, d };
  });
  return best ? best.i : null;
}

// -- the hook --------------------------------------------------------------------------------------

const FrameKeyboard = {
  mounted() {
    // What the server left unset is the hook's to set, again after every patch.
    this.own = ['tabindex', 'role', 'aria-label'].filter((name) => !this.el.hasAttribute(name));
    this.overlay = svgNode('svg', 'mw-frame-overlay mw-frame-focus');
    this.overlay.setAttribute('aria-hidden', 'true');
    this.overlay.style.display = 'none';
    this.marker = svgNode('circle', 'mw-frame-focus-marker');
    this.marker.setAttribute('r', 6);
    this.overlay.appendChild(this.marker);
    document.body.appendChild(this.overlay);
    this.styled = [];
    // The point stood on, as the last answer gave it.
    this.at = null;
    this.point = null;
    this.counts = null;
    // Requests: numbered, one in flight, the keys pressed meanwhile joined.
    this.seq = 0;
    this.answered = 0;
    this.flight = null;
    this.pending = null;
    this.focused = false;
    this.armed = false;
    this.down = null;
    this.offAnswer = null;
    this.following = null;
    this.selection = this.el.getAttribute('data-mw-selection');
    this.publishedItem = false;
    // A diagram's walk (data-mw-graph) and where on it the keyboard stands.
    this.graph = null;
    this.walk = { stop: null, via: null };

    // Each handler bound once and kept, so destroyed() removes the same references.
    this.onKeyDown = this.handleKeyDown.bind(this);
    this.onFocus = this.handleFocus.bind(this);
    this.onBlur = this.handleBlur.bind(this);
    this.onMouseDown = this.handleMouseDown.bind(this);
    this.onClick = this.handleClick.bind(this);
    this.el.addEventListener('keydown', this.onKeyDown);
    this.el.addEventListener('focus', this.onFocus);
    this.el.addEventListener('blur', this.onBlur);
    this.el.addEventListener('mousedown', this.onMouseDown);
    this.el.addEventListener('click', this.onClick);

    this.read();
  },

  // Whether the server answers: the Frame declares the key request.
  remote() {
    return declaresRequest(this.el, 'key');
  },

  // The name, the marker's look, the answer path and the following answer, read on mount and
  // after every patch.
  read() {
    this.name = this.el.getAttribute('data-mw-name') || 'Chart';
    const own = { tabindex: '0', role: 'group', 'aria-label': this.name + ', chart: arrow keys move between points' };
    this.own.forEach((name) => this.el.setAttribute(name, own[name]));
    const raw = this.el.getAttribute('data-mw-focused');
    const style = Object.assign({ fill: 'none', stroke: 'currentColor', 'stroke-width': '2' }, raw ? JSON.parse(raw) : {});
    this.styled.forEach((name) => this.marker.removeAttribute(name));
    this.styled = Object.keys(style);
    this.styled.forEach((name) => this.marker.setAttribute(name, style[name]));
    if (this.remote() && this.offAnswer === null) {
      this.offAnswer = onAnswer(this, 'key', (answer) => this.answer(answer));
    } else if (!this.remote() && this.offAnswer !== null) {
      this.offAnswer();
      this.offAnswer = null;
    }
    const graphRaw = this.el.getAttribute('data-mw-graph');
    if (graphRaw !== this.graphRaw) {
      this.graphRaw = graphRaw;
      const parsed = graphRaw ? JSON.parse(graphRaw) : null;
      const graph = parsed && Array.isArray(parsed.stops) && parsed.stops.length > 0 ? parsed : null;
      // The stop stood on is found again by its item in a newer walk.
      const item = this.graph && this.walk.stop !== null ? this.graph.stops[this.walk.stop][0] : null;
      const found = graph && item !== null ? graph.stops.findIndex((s) => s[0] === item) : -1;
      this.walk = { stop: found >= 0 ? found : null, via: null };
      this.graph = graph;
      if (graph && this.walk.stop !== null) this.point = stopPoint(graph, this.walk.stop);
    }
    const pointsRaw = this.el.getAttribute('data-mw-points');
    if (pointsRaw !== this.pointsRaw) {
      this.pointsRaw = pointsRaw;
      const parsed = pointsRaw ? JSON.parse(pointsRaw) : [];
      this.series = Array.isArray(parsed) ? parsed.map((s) => ({
        name: s.name, grid: !!s.grid, points: Array.isArray(s.points) ? s.points : []
      })) : [];
    }
  },

  // A request for `moves` from the point stood on, `then` what to do with its answer: 'read'
  // it, 'intro' the frame, 'pick' its point, or 'quiet'. While one is in flight the moves
  // wait, joined in order, and go as one request when it is answered.
  ask(moves, then) {
    if (this.flight) {
      if (this.pending) {
        this.pending.moves = this.pending.moves.concat(moves);
        if (then !== 'quiet') this.pending.then = then;
      } else {
        this.pending = { moves: moves.slice(), then };
      }
      return;
    }
    this.seq += 1;
    this.flight = { seq: this.seq, then };
    const from = this.at ? [this.at.series, this.at.index] : null;
    if (this.remote()) {
      requestDeclared(this, 'key', { from, moves, seq: this.seq });
    } else {
      const at = this.at ? { series: this.at.series, index: this.at.index } : null;
      this.answer(localAnswer(this.series, at, moves, this.seq));
    }
  },

  // An answer: one older than the last request is dropped; one numbered as the last applied
  // is the server following the point into a newer drawing, marked and not read.
  answer(a) {
    if (!a || typeof a !== 'object') return;
    if (a.error !== undefined) {
      if (this.flight) this.next();
      return;
    }
    if (a.seq < this.seq) return;
    const follow = !this.flight || a.seq !== this.flight.seq;
    if (follow && a.seq !== this.answered) return;
    const before = this.at;
    this.at = Array.isArray(a.at) ? { series: a.at[0], index: a.at[1] } : null;
    this.point = a.point || null;
    this.counts = { series: a.series, points: a.points };
    if (this.at && this.focused) this.mark(); else this.hide();
    if (follow) return;
    const then = this.flight.then;
    this.answered = a.seq;
    const moved = this.at && (!before || before.series !== this.at.series || before.index !== this.at.index);
    if (then === 'intro') {
      this.say(`${this.name}: ${a.series} series, ${a.points} points.`);
    } else if (then === 'read' && this.point) {
      this.say(this.point.text);
    } else if (then === 'pick') {
      this.pick(null);
    }
    if (moved) this.reached();
    this.next();
  },

  // The flight ended: the keys pressed meanwhile go as one request.
  next() {
    this.flight = null;
    if (this.pending) {
      const pending = this.pending;
      this.pending = null;
      this.ask(pending.moves, pending.then);
    }
  },

  // A point reached: its identity on "<group>.item", and the focus_item observation's
  // bookkeeping.
  reached() {
    const item = this.item();
    const identity = item && item.identity !== undefined ? item.identity : null;
    if (identity !== null) {
      if (publish(this, '.item', identity)) this.publishedItem = true;
    } else if (this.publishedItem) {
      publish(this, '.item', null);
      this.publishedItem = false;
    }
    this.report('focus_item', item);
  },

  // An observation (spec/11 §5.6): built only under a name the host enabled, and kept, since
  // observation's transport does not exist yet; nothing is sent.
  report(observation, item) {
    const raw = this.el.getAttribute('data-mw-observes');
    const observes = raw ? JSON.parse(raw) : [];
    if (!observes.includes(observation)) return;
    this.lastReport = {
      observation, phase: 'enter', item: item ? item.item : null,
      identity: item && item.identity !== undefined ? item.identity : null,
      token: this.el.getAttribute('data-mw-token')
    };
  },

  // The drawn item of the point stood on: its element or hit-index entry by its key's item.
  item() {
    const key = this.point && this.point.key;
    if (!key || typeof key.item !== 'string') return null;
    return findItem(this.el, this, key.item);
  },

  // A key over a diagram's walk, answered here: the move announced, the point marked.
  diagramKey(key, shift) {
    const { state, said } = diagramStep(this.graph, this.walk, key, shift);
    const before = this.walk.stop;
    this.walk = state;
    this.land(state.stop !== before);
    this.say(said);
  },

  // The stop stood on as the hook's point, marked; a new one reached.
  land(moved) {
    const i = this.walk.stop;
    this.at = i === null ? null : { series: 0, index: i };
    this.point = i === null ? null : stopPoint(this.graph, i);
    if (this.at && this.focused) this.mark(); else this.hide();
    if (moved && this.at) this.reached();
  },

  handleFocus() {
    this.focused = true;
    if (this.graph) {
      this.say(this.graph.intro);
      if (this.at) this.mark();
      return;
    }
    if (!this.armed) this.armed = requestDeclared(this, 'arm', { hook: 'keyboard' });
    this.ask([], 'intro');
  },

  handleBlur() {
    this.focused = false;
    this.hide();
    if (this.armed) {
      this.armed = false;
      requestDeclared(this, 'disarm', { hook: 'keyboard' });
    }
  },

  handleKeyDown(e) {
    if (this.graph && (ARROWS[e.key] !== undefined || ORDER[e.key])) {
      e.preventDefault();
      this.diagramKey(e.key, e.shiftKey);
      return;
    }
    let move = null;
    switch (e.key) {
      case 'ArrowRight': move = 'next'; break;
      case 'ArrowLeft': move = 'previous'; break;
      case 'ArrowDown': move = 'next_series'; break;
      case 'ArrowUp': move = 'previous_series'; break;
      case 'Home': move = 'first'; break;
      case 'End': move = 'last'; break;
      case 'Escape': this.escape(); return;
      case 'Enter': this.pick(e); return;
      case 'ContextMenu': this.context(e); return;
      case 'F10': if (e.shiftKey) this.context(e); return;
      default: return;
    }
    e.preventDefault();
    this.ask([move], 'read');
  },

  // Enter at a reached point: a keyed point emits its layer's event with the identity and
  // declared fields a click on it sends; nothing before a point is reached.
  pick(e) {
    if (!this.at || !this.point) return;
    const item = this.item();
    if (!item) return;
    if (e && e.preventDefault) e.preventDefault();
    if (this.point.key && this.point.key.event) item.event = this.point.key.event;
    emitItem(this, item, 'click');
    this.report('activate', item);
  },

  // The Menu key or Shift+F10 at a point whose key carries a context event: that event.
  context(e) {
    if (!this.at || !this.point || !this.point.key || !this.point.key.context) return;
    const item = this.item();
    if (!item) return;
    e.preventDefault();
    item.context = this.point.key.context;
    emitItem(this, item, 'context');
  },

  // Escape hides the marker and forgets the point, a pick of nothing where the Frame picks.
  escape() {
    this.walk = { stop: null, via: null };
    this.at = null;
    this.point = null;
    this.hide();
    if (this.publishedItem) publish(this, '.item', null);
    this.publishedItem = false;
    emitNothing(this);
  },

  handleMouseDown(e) {
    this.down = { x: e.clientX, y: e.clientY };
  },

  // A click moves the reached point to what it lands on: the keyed item under it, else the
  // nearest point. The click's event is FrameTooltip's, one click one event; a click that
  // ends a drag is a brush.
  handleClick(e) {
    const down = this.down;
    this.down = null;
    if (down && Math.hypot(e.clientX - down.x, e.clientY - down.y) > 3) return;
    const item = itemAt(this.el, this, e);
    if (this.graph) {
      this.diagramClick(e, item && typeof item.item === 'string' ? item.item : null);
      return;
    }
    if (item && typeof item.item === 'string') {
      this.ask([{ key: item.item }], 'quiet');
      return;
    }
    const drawing = drawingOf(this.el);
    const rect = drawing.getBoundingClientRect();
    if (!(rect.width > 0) || e.clientX < rect.left || e.clientX > rect.left + rect.width ||
        e.clientY < rect.top || e.clientY > rect.top + rect.height) return;
    const [width, height] = sizeOf(this.el, drawing);
    this.ask([{ at: [(e.clientX - rect.left) * width / rect.width, (e.clientY - rect.top) * height / rect.height] }], 'quiet');
  },

  // A click on a diagram stands on the stop it lands on, quietly.
  diagramClick(e, item) {
    const drawing = drawingOf(this.el);
    const rect = drawing.getBoundingClientRect();
    const [width, height] = sizeOf(this.el, drawing);
    const inside = rect.width > 0 && e.clientX >= rect.left && e.clientX <= rect.left + rect.width &&
      e.clientY >= rect.top && e.clientY <= rect.top + rect.height;
    const x = inside ? (e.clientX - rect.left) * width / rect.width : null;
    const y = inside ? (e.clientY - rect.top) * height / rect.height : null;
    const i = stopAt(this.graph, item, x, y);
    if (i === null) return;
    const moved = i !== this.walk.stop;
    this.walk = { stop: i, via: null };
    this.land(moved);
  },

  say(text) {
    if (typeof text === 'string' && text.trim() !== '') announce(this.el, { name: 'point', text, politeness: 'polite' });
  },

  // The marker over the drawing at the point's position; hidden for a point with none.
  mark() {
    const point = this.point;
    if (!point || point.x === null || point.y === null || point.x === undefined || point.y === undefined) {
      this.hide();
      return;
    }
    const drawing = drawingOf(this.el);
    const rect = drawing.getBoundingClientRect();
    const [width, height] = sizeOf(this.el, drawing);
    this.overlay.setAttribute('viewBox', `0 0 ${width} ${height}`);
    this.overlay.style.left = (rect.left + window.scrollX) + 'px';
    this.overlay.style.top = (rect.top + window.scrollY) + 'px';
    this.overlay.style.width = rect.width + 'px';
    this.overlay.style.height = rect.height + 'px';
    this.marker.setAttribute('cx', point.x);
    this.marker.setAttribute('cy', point.y);
    this.overlay.style.display = 'block';
  },

  hide() {
    this.overlay.style.display = 'none';
  },

  updated() {
    relink(this);
    this.read();
    const following = this.el.getAttribute('data-mw-point');
    if (this.remote() && following && following !== this.following) {
      this.following = following;
      this.answer(JSON.parse(following));
    }
    const selection = this.el.getAttribute('data-mw-selection');
    if (selection !== this.selection) {
      this.selection = selection;
      if (selection) announce(this.el, { name: 'selection', text: selection, politeness: 'polite' });
    }
    if (this.focused && this.at) this.mark();
  },

  destroyed() {
    this.el.removeEventListener('keydown', this.onKeyDown);
    this.el.removeEventListener('focus', this.onFocus);
    this.el.removeEventListener('blur', this.onBlur);
    this.el.removeEventListener('mousedown', this.onMouseDown);
    this.el.removeEventListener('click', this.onClick);
    if (this.offAnswer !== null) this.offAnswer();
    this.offAnswer = null;
    unlink(this);
    if (this.overlay.parentNode) this.overlay.parentNode.removeChild(this.overlay);
  }
};

export default FrameKeyboard;
