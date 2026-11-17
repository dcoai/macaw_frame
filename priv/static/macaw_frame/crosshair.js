// FrameCrosshair (macaw_frame spec/10 §7.4, §7, §7.1, §7.2), ported from visualize's
// CrosshairHook (Visualize.Hooks.Crosshair.js_hook/0): a rule and a marker per series snapped
// to the nearest x of arrays the server wrote, so it serves SVG and canvas alike. It sends no
// event; its only requests are arm and disarm, and only where they are declared.
//
// Mounted on the plot's container. DOM contract (on the hook element):
//   data-mw-xs     JSON array of the distinct x pixels, ascending, in plot coordinates
//   data-mw-ys     JSON array, one array per series parallel to xs, null where none
//   data-mw-plot   "left,top,width,height" of the plot inside the drawing
//   data-mw-size   "width,height" of the drawing (else its viewBox, items.js)
//   data-mw-hover  JSON object of SVG presentation attributes laid over each marker
//   data-mw-x      "d0,d1,x0,x1,width" for the bus (sync.js); key "<group>"
//   data-mw-requests (nearest) lists "arm"/"disarm" once the request transition lands:
//                  then arm is sent when the pointer enters or a touch starts, disarm when it
//                  leaves or ends; until then the arrays are always written and nothing is sent.
// The drawing measured is the container's first <svg> or <canvas>, never the container.
// Classes: mw-frame-overlay mw-frame-crosshair, mw-frame-crosshair-rule,
// mw-frame-crosshair-marker.

import { link, relink, unlink, publish, readMapping, toDomain, toChart, requestDeclared } from './sync.js';
import { sizeOf, drawingOf } from './items.js';

const SVG_NS = 'http://www.w3.org/2000/svg';

function svgNode(tag, className) {
  const node = document.createElementNS(SVG_NS, tag);
  node.setAttribute('class', className);
  return node;
}

const FrameCrosshair = {
  mounted() {
    this.overlay = svgNode('svg', 'mw-frame-overlay mw-frame-crosshair');
    this.overlay.style.display = 'none';
    this.group = svgNode('g', 'mw-frame-crosshair-plot');
    this.rule = svgNode('line', 'mw-frame-crosshair-rule');
    this.group.appendChild(this.rule);
    this.overlay.appendChild(this.group);
    document.body.appendChild(this.overlay);
    this.markers = [];
    this.hovered = [];
    this.pointer = null;
    this.armed = false;
    this.publishing = false;

    // Each handler bound once and kept, so destroyed() removes the same references.
    this.onMouseMove = this.handleMouseMove.bind(this);
    this.onMouseEnter = this.handleEnter.bind(this);
    this.onMouseLeave = this.handleExit.bind(this);
    this.onTouchStart = this.handleEnter.bind(this);
    this.onTouchMove = this.handleTouchMove.bind(this);
    this.onTouchEnd = this.handleExit.bind(this);
    this.read();

    this.el.addEventListener('mousemove', this.onMouseMove);
    this.el.addEventListener('mouseenter', this.onMouseEnter);
    this.el.addEventListener('mouseleave', this.onMouseLeave);
    this.el.addEventListener('touchstart', this.onTouchStart, { passive: true });
    this.el.addEventListener('touchmove', this.onTouchMove, { passive: true });
    this.el.addEventListener('touchend', this.onTouchEnd);

    link(this, '', (value) => this.receive(value));
  },

  // Interest (§7): arm when a reader arrives, disarm when it goes, each once, only where the
  // Frame declares the requests.
  handleEnter() {
    if (this.armed) return;
    this.armed = requestDeclared(this, 'arm', { hook: 'crosshair' });
  },

  handleExit() {
    this.pointer = null;
    this.leave();
    if (!this.armed) return;
    this.armed = false;
    requestDeclared(this, 'disarm', { hook: 'crosshair' });
  },

  // The arrays, the plot and the hover style, read on mount and after every patch.
  read() {
    const attr = (name, fallback) => {
      const value = this.el.getAttribute(name);
      return value === null || value === '' ? fallback : value;
    };
    this.xs = JSON.parse(attr('data-mw-xs', '[]'));
    this.ys = JSON.parse(attr('data-mw-ys', '[]'));
    const plot = attr('data-mw-plot', '0,0,0,0').split(',').map(parseFloat);
    this.plot = { left: plot[0] || 0, top: plot[1] || 0, width: plot[2] || 0, height: plot[3] || 0 };
    this.hover = JSON.parse(attr('data-mw-hover', '{}')) || {};
    this.build();
  },

  // The rule spans the plot's height; one marker per series, rebuilt when the count changed,
  // each a currentColor disc with the hover style laid over it.
  build() {
    this.group.setAttribute('transform', `translate(${this.plot.left}, ${this.plot.top})`);
    this.rule.setAttribute('y1', 0);
    this.rule.setAttribute('y2', this.plot.height);
    if (this.markers.length !== this.ys.length) {
      this.markers.forEach((marker) => marker.remove());
      this.markers = this.ys.map(() => {
        const marker = svgNode('circle', 'mw-frame-crosshair-marker');
        marker.setAttribute('r', 4);
        this.group.appendChild(marker);
        return marker;
      });
    }
    this.markers.forEach((marker) => {
      this.hovered.forEach((name) => marker.removeAttribute(name));
      marker.setAttribute('fill', 'currentColor');
      Object.keys(this.hover).forEach((name) => marker.setAttribute(name, this.hover[name]));
    });
    this.hovered = Object.keys(this.hover);
  },

  // The overlay sized and placed over the drawing, with the drawing's size as its viewBox.
  place() {
    const drawing = drawingOf(this.el);
    const rect = drawing.getBoundingClientRect();
    const [width, height] = sizeOf(this.el, drawing);
    this.overlay.setAttribute('viewBox', `0 0 ${width} ${height}`);
    this.overlay.style.left = (rect.left + window.scrollX) + 'px';
    this.overlay.style.top = (rect.top + window.scrollY) + 'px';
    this.overlay.style.width = rect.width + 'px';
    this.overlay.style.height = rect.height + 'px';
    return { rect, width, height };
  },

  // The pointer in plot coordinates, through the drawing's box and size.
  plotPoint(clientX, clientY) {
    const { rect, width, height } = this.place();
    if (!(rect.width > 0) || !(rect.height > 0)) return null;
    return {
      x: (clientX - rect.left) * width / rect.width - this.plot.left,
      y: (clientY - rect.top) * height / rect.height - this.plot.top
    };
  },

  // The index of the nearest x by binary search, the lower of two equidistant ones.
  nearest(x) {
    const xs = this.xs;
    let lo = 0;
    let hi = xs.length - 1;
    while (lo < hi) {
      const mid = (lo + hi) >> 1;
      if (xs[mid] < x) lo = mid + 1; else hi = mid;
    }
    if (lo > 0 && x - xs[lo - 1] <= xs[lo] - x) return lo - 1;
    return lo;
  },

  handleMouseMove(e) {
    this.show(e.clientX, e.clientY);
  },

  handleTouchMove(e) {
    if (e.touches.length !== 1) return;
    this.show(e.touches[0].clientX, e.touches[0].clientY);
  },

  // Until the arrays arrive nothing is drawn; the pointer is kept for when they do.
  show(clientX, clientY) {
    this.pointer = { x: clientX, y: clientY };
    if (this.xs.length === 0) return;
    const p = this.plotPoint(clientX, clientY);
    if (!p || p.x < 0 || p.x > this.plot.width || p.y < 0 || p.y > this.plot.height) {
      this.leave();
      return;
    }
    const m = readMapping(this.el);
    if (m && publish(this, '', toDomain(m, p.x + this.plot.left))) this.publishing = true;
    this.draw(p.x);
  },

  // Another member's x, drawn through this drawing's own mapping; hidden for a clear or a
  // value outside the domain. Never published again.
  receive(value) {
    const m = readMapping(this.el);
    const chartX = m ? toChart(m, value) : null;
    if (chartX === null || this.xs.length === 0) {
      this.hide();
      return;
    }
    this.place();
    this.draw(chartX - this.plot.left);
  },

  // The rule and the markers at the nearest x to a plot x.
  draw(plotX) {
    const index = this.nearest(plotX);
    const x = this.xs[index];
    this.rule.setAttribute('x1', x);
    this.rule.setAttribute('x2', x);
    this.markers.forEach((marker, i) => {
      const y = Array.isArray(this.ys[i]) ? this.ys[i][index] : null;
      if (y === null || y === undefined) {
        marker.setAttribute('visibility', 'hidden');
        return;
      }
      marker.removeAttribute('visibility');
      marker.setAttribute('cx', x);
      marker.setAttribute('cy', y);
    });
    this.overlay.style.display = 'block';
  },

  hide() {
    this.overlay.style.display = 'none';
  },

  // Hidden, and the group cleared once after a hover this drawing published.
  leave() {
    this.hide();
    if (this.publishing) publish(this, '', null);
    this.publishing = false;
  },

  // A patch may bring the arrays the pointer waited for: drawn where it last was.
  updated() {
    relink(this);
    this.read();
    if (this.pointer) this.show(this.pointer.x, this.pointer.y);
  },

  destroyed() {
    this.el.removeEventListener('mousemove', this.onMouseMove);
    this.el.removeEventListener('mouseenter', this.onMouseEnter);
    this.el.removeEventListener('mouseleave', this.onMouseLeave);
    this.el.removeEventListener('touchstart', this.onTouchStart);
    this.el.removeEventListener('touchmove', this.onTouchMove);
    this.el.removeEventListener('touchend', this.onTouchEnd);
    unlink(this);
    if (this.overlay.parentNode) this.overlay.parentNode.removeChild(this.overlay);
  }
};

export default FrameCrosshair;
