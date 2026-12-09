// FrameZoom (macaw_frame spec/10 §7.6; spec/03 §5.3), ported from visualize's ZoomHook
// (Visualize.Hooks.Zoom.js_hook/0): a wheel zooms about the pointer and a drag pans, by
// writing the zoom group's transform presentation attribute, `translate(x,y) scale(k)`
// before the group's own transform, k clamped to data-mw-zoom. The transform costs the
// server nothing. When a gesture ends with the view needing more detail (less than half the
// drawn x domain visible, or a pan that exposes domain not drawn), "zoom" is emitted once
// with the visible window {from, to} in domain units. A double-click restores the drawn view
// and emits "reset".
//
// Mounted on the drawing. DOM contract:
//   data-mw-zoom   "min,max" on the hook element, default "0.1,10"
//   data-mw-x (+ data-mw-x-kind)  the drawn x mapping (sync.js); without it nothing is emitted
//   the zoom group: the drawing <svg>'s element of class mw-frame-zoom, else its first <g>
//   data-mw-projection  marks a geographic frame (spec/03 §8.4): zoomed and panned on the
//                  client while the gesture runs; at its end the declared "view" request
//                  {frame, k, x, y} (data-mw-frame, the transform) asks the server for the
//                  moved view's box, which the client can't invert, and the answer's box is
//                  emitted as "view". The server's next render shows the bound view and
//                  resets this transform.
// Classes toggled on the hook element: mw-frame-zoomable, mw-frame-zooming (while dragged).

import { onAnswer } from '/macaw_component/client.js';
import { readMapping, toDomain, eventValue, emitDeclared, requestDeclared, declaresRequest } from './sync.js';

const FrameZoom = {
  mounted() {
    this.transform = { k: 1, x: 0, y: 0 };
    this.dragging = false;
    this.moved = false;
    this.dragStart = null;
    this.wheelTimer = null;
    this.group = null;
    this.own = null;
    this.read();
    this.el.classList.add('mw-frame-zoomable');

    // A geographic view's box comes back as the "view" request's answer.
    this.stopAnswers = this.geographic && declaresRequest(this.el, 'view') ?
      onAnswer(this, 'view', (answer) => this.answered(answer)) : null;

    // Each handler bound once and kept, so destroyed() removes the same references.
    this.onWheel = this.handleWheel.bind(this);
    this.onMouseDown = this.handleMouseDown.bind(this);
    this.onMouseMove = this.handleMouseMove.bind(this);
    this.onMouseUp = this.handleMouseUp.bind(this);
    this.onTouchStart = this.handleTouchStart.bind(this);
    this.onTouchMove = this.handleTouchMove.bind(this);
    this.onTouchEnd = this.handleMouseUp.bind(this);
    this.onDoubleClick = this.handleDoubleClick.bind(this);

    this.el.addEventListener('wheel', this.onWheel, { passive: false });
    this.el.addEventListener('mousedown', this.onMouseDown);
    this.el.addEventListener('dblclick', this.onDoubleClick);
    this.el.addEventListener('touchstart', this.onTouchStart, { passive: false });
    document.addEventListener('mousemove', this.onMouseMove);
    document.addEventListener('mouseup', this.onMouseUp);
    document.addEventListener('touchmove', this.onTouchMove, { passive: false });
    document.addEventListener('touchend', this.onTouchEnd);

    this.apply();
  },

  // The clamp, and the zoom group with the transform the server gave it.
  read() {
    const z = (this.el.getAttribute('data-mw-zoom') || '').split(',').map(parseFloat);
    this.min = z.length === 2 && z[0] > 0 ? z[0] : 0.1;
    this.max = z.length === 2 && z[1] >= this.min ? z[1] : 10;
    this.svg = this.el.tagName.toLowerCase() === 'svg' ? this.el : this.el.querySelector('svg');
    const group = this.svg ? (this.svg.querySelector('.mw-frame-zoom') || this.svg.querySelector(':scope > g')) : null;
    if (group !== this.group) {
      this.group = group;
      this.own = group ? (group.getAttribute('transform') || '') : null;
    }
    this.geographic = !!(this.el.closest('[data-mw-projection]') || this.el.querySelector('[data-mw-projection]'));
    if (this.projection === undefined) this.projection = this.el.getAttribute('data-mw-projection');
  },

  // A client point in the svg's user units.
  userPoint(clientX, clientY) {
    if (!this.svg || typeof this.svg.getScreenCTM !== 'function' || !this.svg.getScreenCTM()) return null;
    const pt = this.svg.createSVGPoint();
    pt.x = clientX;
    pt.y = clientY;
    const p = pt.matrixTransform(this.svg.getScreenCTM().inverse());
    return { x: p.x, y: p.y };
  },

  handleWheel(e) {
    const p = this.userPoint(e.clientX, e.clientY);
    if (!p || !this.group) return;
    e.preventDefault();
    const k = Math.min(this.max, Math.max(this.min, this.transform.k * (1 - e.deltaY * 0.001)));
    const ratio = k / this.transform.k;
    this.transform.x = p.x - (p.x - this.transform.x) * ratio;
    this.transform.y = p.y - (p.y - this.transform.y) * ratio;
    this.transform.k = k;
    this.apply();
    // A wheel has no end: the gesture ends when it has been still for 250 ms.
    if (this.wheelTimer !== null) clearTimeout(this.wheelTimer);
    this.wheelTimer = setTimeout(() => { this.wheelTimer = null; this.ended(); }, 250);
  },

  begin(clientX, clientY) {
    const p = this.userPoint(clientX, clientY);
    if (!p || !this.group) return;
    this.dragging = true;
    this.moved = false;
    this.dragStart = { x: p.x - this.transform.x, y: p.y - this.transform.y };
    this.el.classList.add('mw-frame-zooming');
  },

  drag(clientX, clientY) {
    const p = this.userPoint(clientX, clientY);
    if (!p) return;
    this.transform.x = p.x - this.dragStart.x;
    this.transform.y = p.y - this.dragStart.y;
    this.moved = true;
    this.apply();
  },

  handleMouseDown(e) {
    if (e.button !== 0) return;
    this.begin(e.clientX, e.clientY);
  },

  handleMouseMove(e) {
    if (this.dragging) this.drag(e.clientX, e.clientY);
  },

  handleTouchStart(e) {
    if (e.touches.length !== 1) return;
    e.preventDefault();
    this.begin(e.touches[0].clientX, e.touches[0].clientY);
  },

  handleTouchMove(e) {
    if (!this.dragging || e.touches.length !== 1) return;
    e.preventDefault();
    this.drag(e.touches[0].clientX, e.touches[0].clientY);
  },

  handleMouseUp() {
    if (!this.dragging) return;
    this.dragging = false;
    this.el.classList.remove('mw-frame-zooming');
    if (this.moved) this.ended();
  },

  // The drawn view again, and "reset".
  handleDoubleClick() {
    this.transform = { k: 1, x: 0, y: 0 };
    this.apply();
    emitDeclared(this, 'reset', { value: null });
  },

  apply() {
    if (!this.group) return;
    const t = this.transform;
    const own = this.own ? ' ' + this.own : '';
    this.group.setAttribute('transform', `translate(${t.x},${t.y}) scale(${t.k})` + own);
  },

  // A gesture ended: "zoom" with the visible window when the view needs more detail.
  ended() {
    if (this.geographic) {
      const frame = this.el.getAttribute('data-mw-frame');
      const t = this.transform;
      if (frame) requestDeclared(this, 'view', { frame, k: t.k, x: t.x, y: t.y });
      return;
    }
    const m = readMapping(this.el);
    if (!m) return;
    const t = this.transform;
    const lo = toDomain(m, (Math.min(m.x0, m.x1) - t.x) / t.k);
    const hi = toDomain(m, (Math.max(m.x0, m.x1) - t.x) / t.k);
    const from = Math.min(lo, hi);
    const to = Math.max(lo, hi);
    const dmin = Math.min(m.d0, m.d1);
    const dmax = Math.max(m.d0, m.d1);
    const narrow = to - from < (dmax - dmin) / 2;
    const exposed = from < dmin || to > dmax;
    if (!narrow && !exposed) return;
    emitDeclared(this, 'zoom', { value: { from: eventValue(m, from), to: eventValue(m, to) } });
  },

  // The server's box for the moved view, emitted once; an answer with no box (a view of
  // empty space, an unknown frame) emits nothing.
  answered(answer) {
    if (answer && answer.box) emitDeclared(this, 'view', { value: { box: answer.box } });
  },

  // A patch may have redrawn the group: its own transform read again and the zoom kept. A
  // geographic frame's patch is the server's moved view, so its transform starts over.
  updated() {
    const projection = this.el.getAttribute('data-mw-projection');
    if (this.geographic && projection !== this.projection) this.transform = { k: 1, x: 0, y: 0 };
    this.projection = projection;
    this.read();
    this.apply();
  },

  destroyed() {
    this.el.removeEventListener('wheel', this.onWheel);
    this.el.removeEventListener('mousedown', this.onMouseDown);
    this.el.removeEventListener('dblclick', this.onDoubleClick);
    this.el.removeEventListener('touchstart', this.onTouchStart);
    document.removeEventListener('mousemove', this.onMouseMove);
    document.removeEventListener('mouseup', this.onMouseUp);
    document.removeEventListener('touchmove', this.onTouchMove);
    document.removeEventListener('touchend', this.onTouchEnd);
    if (this.wheelTimer !== null) clearTimeout(this.wheelTimer);
    if (this.stopAnswers) this.stopAnswers();
    this.el.classList.remove('mw-frame-zoomable', 'mw-frame-zooming');
  }
};

export default FrameZoom;
