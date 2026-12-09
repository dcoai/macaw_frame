// FrameBrush (macaw_frame spec/10 §7.5, §7.1; spec/01 §5.3), ported from visualize's
// BrushHook (Visualize.Hooks.Brush.js_hook/0): an extent selected in the drawing's user
// units, shared while it is drawn on "<group>.brush" in domain units, and emitted once on
// release as "brush" with value {from, to} in domain units (a Date on a time x). A smaller
// release, or a received null, clears it and emits nothing; a double-click clears it and
// emits "reset". A received extent is shown clipped to this drawing's domain, never emitted.
//
// Mounted on the drawing. DOM contract, on the hook element or its first descendant
// carrying data-mw-brush:
//   data-mw-brush          "x", "y" or "xy"
//   data-mw-brush-extent   "x0,y0,x1,y1", the plot area in the drawing's user units
//   data-mw-x (+ data-mw-x-kind)  the x mapping (sync.js); without it nothing is emitted
//   data-mw-group          the group; key "<group>.brush" (an "x" or "xy" brush only)
// The overlay is a <g class="mw-frame-brush"> appended to the drawing's <svg> (again after a
// patch that replaced it), holding <rect class="mw-frame-brush-capture"> and
// <rect class="mw-frame-brush-selection">. The band is kept in domain units (`window`) and
// placed again through the present mapping after a patch (macaw_frame#157).

import { link, relink, unlink, publish, readMapping, toChartExtent, domainWindow, eventValue, emitDeclared } from './sync.js';

const SVG_NS = 'http://www.w3.org/2000/svg';

const FrameBrush = {
  mounted() {
    this.selection = null;
    this.window = null;
    this.brushing = false;
    this.published = false;
    this.svg = this.findSvg();

    this.overlay = document.createElementNS(SVG_NS, 'g');
    this.overlay.setAttribute('class', 'mw-frame-brush');
    this.captureRect = document.createElementNS(SVG_NS, 'rect');
    this.captureRect.setAttribute('class', 'mw-frame-brush-capture');
    this.selectionRect = document.createElementNS(SVG_NS, 'rect');
    this.selectionRect.setAttribute('class', 'mw-frame-brush-selection');
    this.selectionRect.setAttribute('visibility', 'hidden');
    this.overlay.appendChild(this.captureRect);
    this.overlay.appendChild(this.selectionRect);
    this.read();
    this.reattach();

    // Each handler bound once and kept: the capture rectangle's and the document's are
    // removed in destroyed() by these references.
    this.onMouseDown = this.handleMouseDown.bind(this);
    this.onMouseMove = this.handleMouseMove.bind(this);
    this.onMouseUp = this.handleMouseUp.bind(this);
    this.onTouchStart = this.handleTouchStart.bind(this);
    this.onTouchMove = this.handleTouchMove.bind(this);
    this.onTouchEnd = this.handleTouchEnd.bind(this);
    this.onDoubleClick = this.handleDoubleClick.bind(this);

    this.captureRect.addEventListener('mousedown', this.onMouseDown);
    this.captureRect.addEventListener('touchstart', this.onTouchStart, { passive: false });
    this.captureRect.addEventListener('dblclick', this.onDoubleClick);
    document.addEventListener('mousemove', this.onMouseMove);
    document.addEventListener('mouseup', this.onMouseUp);
    document.addEventListener('touchmove', this.onTouchMove, { passive: false });
    document.addEventListener('touchend', this.onTouchEnd);

    this.joinGroup();
  },

  findSvg() {
    return this.el.tagName.toLowerCase() === 'svg' ? this.el : this.el.querySelector('svg');
  },

  // The drawing's present <svg>, and the overlay appended to it when a patch dropped it.
  reattach() {
    const svg = this.findSvg();
    if (svg) this.svg = svg;
    if (this.svg && !this.svg.contains(this.overlay)) this.svg.appendChild(this.overlay);
    this.placeCapture();
  },

  // The brush's kind and plot area from the element or its first descendant with
  // data-mw-brush.
  read() {
    const node = this.el.hasAttribute('data-mw-brush') ? this.el : this.el.querySelector('[data-mw-brush]');
    this.type = node ? node.getAttribute('data-mw-brush') : 'x';
    const e = node ? (node.getAttribute('data-mw-brush-extent') || '').split(',').map(parseFloat) : [];
    this.extent = e.length === 4 && !e.some((n) => Number.isNaN(n)) ?
      { x0: Math.min(e[0], e[2]), y0: Math.min(e[1], e[3]), x1: Math.max(e[0], e[2]), y1: Math.max(e[1], e[3]) } : null;
  },

  // The group shares x, so a "y" brush joins none.
  joinGroup() {
    if (this.type === 'y') unlink(this);
    else link(this, '.brush', (extent) => this.receive(extent));
  },

  // The capture area: the extent, else the drawing's box.
  placeCapture() {
    if (!this.svg) return;
    let area = this.extent ?
      { x: this.extent.x0, y: this.extent.y0, width: this.extent.x1 - this.extent.x0, height: this.extent.y1 - this.extent.y0 } :
      null;
    if (!area) {
      const box = typeof this.svg.getBBox === 'function' ? this.svg.getBBox() : this.svg.getBoundingClientRect();
      area = { x: 0, y: 0, width: box.width || this.svg.clientWidth, height: box.height || this.svg.clientHeight };
    }
    this.area = area;
    this.captureRect.setAttribute('x', area.x);
    this.captureRect.setAttribute('y', area.y);
    this.captureRect.setAttribute('width', area.width);
    this.captureRect.setAttribute('height', area.height);
  },

  svgPoint(clientX, clientY) {
    const pt = this.svg.createSVGPoint();
    pt.x = clientX;
    pt.y = clientY;
    const p = pt.matrixTransform(this.svg.getScreenCTM().inverse());
    let x = p.x;
    let y = p.y;
    if (this.extent) {
      x = Math.max(this.extent.x0, Math.min(this.extent.x1, x));
      y = Math.max(this.extent.y0, Math.min(this.extent.y1, y));
    }
    return { x, y };
  },

  handleMouseDown(e) {
    if (e.button !== 0 || !this.svg) return;
    e.preventDefault();
    this.start(this.svgPoint(e.clientX, e.clientY));
  },

  handleMouseMove(e) {
    if (!this.brushing) return;
    e.preventDefault();
    this.update(this.svgPoint(e.clientX, e.clientY));
  },

  handleMouseUp() {
    if (this.brushing) this.finish();
  },

  handleTouchStart(e) {
    if (e.touches.length !== 1 || !this.svg) return;
    e.preventDefault();
    this.start(this.svgPoint(e.touches[0].clientX, e.touches[0].clientY));
  },

  handleTouchMove(e) {
    if (!this.brushing || e.touches.length !== 1) return;
    e.preventDefault();
    this.update(this.svgPoint(e.touches[0].clientX, e.touches[0].clientY));
  },

  handleTouchEnd() {
    if (this.brushing) this.finish();
  },

  start(point) {
    this.brushing = true;
    this.window = null;
    this.selection = { x0: point.x, y0: point.y, x1: point.x, y1: point.y };
    if (this.type === 'x') {
      this.selection.y0 = this.area.y;
      this.selection.y1 = this.area.y + this.area.height;
    } else if (this.type === 'y') {
      this.selection.x0 = this.area.x;
      this.selection.x1 = this.area.x + this.area.width;
    }
    this.selectionRect.setAttribute('visibility', 'visible');
    this.drawSelection();
  },

  // The band follows the pointer; its window travels on the bus, nothing to the server.
  update(point) {
    if (this.type !== 'y') this.selection.x1 = point.x;
    if (this.type !== 'x') this.selection.y1 = point.y;
    this.drawSelection();
    const m = readMapping(this.el);
    if (m && this.type !== 'y' && publish(this, '.brush', domainWindow(m, this.selection.x0, this.selection.x1))) {
      this.published = true;
    }
  },

  // A band wider than five pixels emits "brush" once, with its window in domain units; a
  // smaller one is a click, which clears.
  finish() {
    this.brushing = false;
    const s = this.selection;
    const sel = {
      x0: Math.min(s.x0, s.x1), y0: Math.min(s.y0, s.y1),
      x1: Math.max(s.x0, s.x1), y1: Math.max(s.y0, s.y1)
    };
    const wide = this.type === 'y' ? sel.y1 - sel.y0 > 5 : sel.x1 - sel.x0 > 5;
    if (!wide) {
      this.clear();
      return;
    }
    this.selection = sel;
    const m = readMapping(this.el);
    if (!m || this.type === 'y') return;
    const [lo, hi] = domainWindow(m, sel.x0, sel.x1);
    this.window = [lo, hi];
    if (publish(this, '.brush', [lo, hi])) this.published = true;
    emitDeclared(this, 'brush', { value: { from: eventValue(m, lo), to: eventValue(m, hi) } });
  },

  // Cleared here, and on the group once after a band this drawing published.
  clear() {
    this.selection = null;
    this.window = null;
    this.selectionRect.setAttribute('visibility', 'hidden');
    if (this.published) publish(this, '.brush', null);
    this.published = false;
  },

  // A double-click: cleared, and "reset", the one way back to the whole extent.
  handleDoubleClick() {
    this.clear();
    emitDeclared(this, 'reset', { value: null });
  },

  // Another member's band, clipped to this drawing's domain; hidden for null or disjoint.
  // Never published again, never emitted.
  receive(extent) {
    if (this.brushing) return;
    this.window = Array.isArray(extent) ? extent : null;
    this.place(false);
  },

  // The band from its window in domain units through the drawing's present mapping, so a
  // redraw that moved every pixel (the window applied, the axis narrowed) moves the band
  // with it. Where this drawing's axis now is the window, the band would cover the whole
  // plot: it is hidden here (`whole`), never cleared on the group, so a context chart keeps
  // its band. Hidden for no window or one disjoint from the domain.
  place(whole) {
    const m = readMapping(this.el);
    const span = m && this.window ? toChartExtent(m, this.window) : null;
    const covers = span && this.area &&
      span[0] <= this.area.x + 0.5 && span[1] >= this.area.x + this.area.width - 0.5;
    if (!span || !this.area || (whole && covers)) {
      this.selection = null;
      this.selectionRect.setAttribute('visibility', 'hidden');
      return;
    }
    const s = this.selection;
    const xy = this.type === 'xy' && s;
    this.selection = {
      x0: span[0], x1: span[1],
      y0: xy ? s.y0 : this.area.y, y1: xy ? s.y1 : this.area.y + this.area.height
    };
    this.selectionRect.setAttribute('visibility', 'visible');
    this.drawSelection();
  },

  drawSelection() {
    const s = this.selection;
    this.selectionRect.setAttribute('x', Math.min(s.x0, s.x1));
    this.selectionRect.setAttribute('y', Math.min(s.y0, s.y1));
    this.selectionRect.setAttribute('width', Math.abs(s.x1 - s.x0));
    this.selectionRect.setAttribute('height', Math.abs(s.y1 - s.y0));
  },

  // A patch may have replaced the <svg>, the plot area or the group.
  updated() {
    this.read();
    this.reattach();
    this.joinGroup();
    relink(this);
    if (this.brushing) return;
    if (this.window) this.place(true);
    else if (this.selection) this.drawSelection();
  },

  destroyed() {
    this.captureRect.removeEventListener('mousedown', this.onMouseDown);
    this.captureRect.removeEventListener('touchstart', this.onTouchStart);
    this.captureRect.removeEventListener('dblclick', this.onDoubleClick);
    document.removeEventListener('mousemove', this.onMouseMove);
    document.removeEventListener('mouseup', this.onMouseUp);
    document.removeEventListener('touchmove', this.onTouchMove);
    document.removeEventListener('touchend', this.onTouchEnd);
    unlink(this);
    if (this.overlay.parentNode) this.overlay.parentNode.removeChild(this.overlay);
  }
};

export default FrameBrush;
