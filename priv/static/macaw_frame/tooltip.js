// FrameTooltip (macaw_frame spec/10 §7.3, §7.1, §7.2), ported from visualize's TooltipHook
// (Visualize.Hooks.Tooltip.js_hook/0): a datum's fields under the pointer with no round trip,
// the item outlined, a click turned into the item's event on Macaw's wire, a hover shared on
// the group's :local keys.
//
// Mounted on the drawing (the SVG or the canvas container). DOM contract:
//   data-mw-datum "a b"            on a datum element: its field names, in order
//   data-mw-datum-<field>          each field's value, `_` written `-`
//   data-mw-named-<field>          a value's display name, shown in place of the value
//   data-mw-tooltip                the text with {field} placeholders (a missing field "")
//   data-mw-tooltip-show="false"   nothing follows the pointer, no tooltip and no outline
//   data-mw-event, data-mw-context-event, data-mw-item, data-mw-value, data-mw-identity
//                                  (items.js), each on the element or an ancestor up to the
//                                  hook element, the nearest winning
//   data-mw-items, data-mw-size    the hit index of a canvas drawing (items.js)
//   data-mw-hover                  on the hook element: a JSON object of SVG presentation
//                                  attributes laid over the outline's defaults (§7.2)
//   data-mw-group, data-mw-x       the sync group and the x mapping (sync.js); keys "<group>"
//                                  and "<group>.item"
//   data-mw-observes               the JSON list of observations the host enabled
//   data-mw-token                  the drawing's token, named in an observation report
//   data-mw-locate                 on the hook element: the geographic frame whose clicks
//                                  also emit "locate" (spec/01 §5.3): the click's chart point
//                                  goes in the declared "locate" request, and the answer's
//                                  [lon, lat] is emitted with the hit item's identity
// Classes: mw-frame-tooltip (the tooltip), mw-frame-overlay mw-frame-outline (the outline).

import { emitItem, emitNothing, itemAt, underBrush, findIdentity, nearestAttr, chartPoint, pageBox, shapeBox, sameIdentity } from './items.js';
import { link, relink, unlink, publish, readMapping, toDomain, toChart, requestDeclared, declaresRequest, emitDeclared } from './sync.js';
import { onAnswer } from '/macaw_component/client.js';

const SVG_NS = 'http://www.w3.org/2000/svg';

const FrameTooltip = {
  mounted() {
    // A click's position, answered by the server (the client holds no inverse): emitted as
    // "locate" with the identity of the item the click hit, kept until the answer.
    this.located = [];
    this.stopLocate = declaresRequest(this.el, 'locate') ?
      onAnswer(this, 'locate', (answer) => this.locateAnswered(answer)) : null;
    this.tip = document.createElement('div');
    this.tip.className = 'mw-frame-tooltip';
    this.tip.style.display = 'none';
    document.body.appendChild(this.tip);
    this.outline = null;
    this.outlineRect = null;
    this.outlined = [];
    this.readHover();
    // Observation's bookkeeping (§7.3): the item under the pointer and whether half the
    // drawing is on screen. Nothing is reported until a transport exists.
    this.hovered = null;
    this.viewed = false;
    this.watcher = null;
    this.readObserves();
    // What this drawing last published, so a leave clears each once.
    this.publishedX = false;
    this.publishedItem = null;
    this.press = null;
    this.pressedAt = null;
    this.down = null;

    // Each handler bound once and kept, so destroyed() removes the same references.
    this.onMouseMove = this.handleMouseMove.bind(this);
    this.onMouseLeave = this.leave.bind(this);
    this.onMouseDown = this.handleMouseDown.bind(this);
    this.onTouchMove = this.handleTouchMove.bind(this);
    this.onTouchEnd = this.handleTouchEnd.bind(this);
    this.onTouchStart = this.handleTouchStart.bind(this);
    this.onTouchCancel = this.cancelPress.bind(this);
    this.onContextMenu = this.handleContextMenu.bind(this);
    this.onClick = this.handleClick.bind(this);

    this.el.addEventListener('mousemove', this.onMouseMove);
    this.el.addEventListener('mouseleave', this.onMouseLeave);
    this.el.addEventListener('mousedown', this.onMouseDown);
    this.el.addEventListener('touchmove', this.onTouchMove, { passive: true });
    this.el.addEventListener('touchend', this.onTouchEnd);
    this.el.addEventListener('touchstart', this.onTouchStart, { passive: true });
    this.el.addEventListener('touchcancel', this.onTouchCancel);
    this.el.addEventListener('contextmenu', this.onContextMenu);
    this.el.addEventListener('click', this.onClick);

    link(this, '', (value) => this.receiveX(value));
    link(this, '.item', (identity) => this.receiveItem(identity));
  },

  // The group, the hover's style and the observations are read again after every patch.
  updated() {
    relink(this);
    this.readHover();
    this.readObserves();
  },

  // data-mw-observes: the names this drawing may observe; view and dwell watched with an
  // IntersectionObserver at 0.5 while either is named.
  readObserves() {
    const raw = this.el.getAttribute('data-mw-observes');
    this.observes = raw ? JSON.parse(raw) : [];
    const watch = this.observes.includes('view') || this.observes.includes('dwell');
    if (watch && !this.watcher && typeof IntersectionObserver === 'function') {
      this.watcher = new IntersectionObserver((entries) => this.seen(entries), { threshold: 0.5 });
      this.watcher.observe(this.el);
    } else if (!watch && this.watcher) {
      this.watcher.disconnect();
      this.watcher = null;
    }
    if (!this.observes.includes('hover_item')) this.hovered = null;
  },

  // view when half the drawing comes on screen, dwell when it falls below half after one.
  seen(entries) {
    const entry = entries[entries.length - 1];
    const visible = entry.isIntersecting && entry.intersectionRatio >= 0.5;
    if (visible === this.viewed) return;
    this.viewed = visible;
    this.report(visible ? 'view' : 'dwell', 'enter', null);
  },

  // The item under the pointer, reported only when it changes: leave for the item held,
  // then enter for the new one.
  hoverItem(item) {
    if (!this.observes.includes('hover_item')) return;
    const held = this.hovered;
    if (held && item && held.item === item.item) return;
    this.hovered = item;
    if (held) this.report('hover_item', 'leave', held);
    if (item) this.report('hover_item', 'enter', item);
  },

  // One observation, {observation, phase, item, identity, token}, for the runtime's
  // observation path. That path does not exist yet (macaw#167), so nothing is sent: the
  // report is built, under a name the host enabled, and kept as the last one.
  report(observation, phase, item) {
    if (!this.observes.includes(observation)) return;
    this.lastReport = {
      observation, phase,
      item: item ? item.item : null,
      identity: item && item.identity !== undefined ? item.identity : null,
      token: this.el.getAttribute('data-mw-token')
    };
  },

  // The hover style (§7.2): its keys over the outline's defaults, re-read after a patch;
  // without it nothing is outlined.
  readHover() {
    const raw = this.el.getAttribute('data-mw-hover');
    this.hover = raw ? JSON.parse(raw) : null;
    if (!this.hover) {
      if (this.outline) this.outline.style.display = 'none';
      return;
    }
    if (!this.outline) {
      this.outline = document.createElementNS(SVG_NS, 'svg');
      this.outline.setAttribute('class', 'mw-frame-overlay mw-frame-outline');
      this.outline.style.display = 'none';
      this.outlineRect = document.createElementNS(SVG_NS, 'rect');
      this.outline.appendChild(this.outlineRect);
      document.body.appendChild(this.outline);
    }
    const style = Object.assign({ fill: 'none', stroke: 'currentColor', 'stroke-width': '2' }, this.hover);
    this.outlined.forEach((name) => this.outlineRect.removeAttribute(name));
    this.outlined = Object.keys(style);
    this.outlined.forEach((name) => this.outlineRect.setAttribute(name, style[name]));
  },

  // The outline around a page box, padded by its stroke width and 2 pixels.
  outlineBox(box) {
    if (!this.hover || !this.outline) return;
    const pad = 2 + (parseFloat(this.outlineRect.getAttribute('stroke-width')) || 0);
    this.outline.style.left = (box.left - pad) + 'px';
    this.outline.style.top = (box.top - pad) + 'px';
    this.outline.style.width = (box.width + 2 * pad) + 'px';
    this.outline.style.height = (box.height + 2 * pad) + 'px';
    this.outline.style.display = 'block';
    this.outlineRect.setAttribute('x', pad);
    this.outlineRect.setAttribute('y', pad);
    this.outlineRect.setAttribute('width', box.width);
    this.outlineRect.setAttribute('height', box.height);
  },

  // An item outlined: its element's box on an SVG, its shape's box on a canvas.
  outlineItem(item) {
    if (item.element) {
      const r = item.element.getBoundingClientRect();
      this.outlineBox({ left: r.left + window.scrollX, top: r.top + window.scrollY, width: r.width, height: r.height });
    } else if (item.shape) {
      const [x, y, w, h] = shapeBox(item.shape);
      this.outlineBox(pageBox(this.el, x, y, w, h));
    }
  },

  // The datum element under a target, inside the hook element.
  datumElement(target) {
    if (!target || !target.closest) return null;
    const el = target.closest('[data-mw-datum]');
    return el && this.el.contains(el) ? el : null;
  },

  shown(el) {
    return nearestAttr(this.el, el, 'data-mw-tooltip-show') !== 'false';
  },

  // The field names in order and each one's shown value: its named value, else its value,
  // '' where neither is written.
  fields(el) {
    const names = (el.getAttribute('data-mw-datum') || '').split(' ').filter((n) => n !== '');
    const values = {};
    names.forEach((name) => {
      const attribute = name.replace(/_/g, '-');
      const named = el.getAttribute('data-mw-named-' + attribute);
      const value = named !== null ? named : el.getAttribute('data-mw-datum-' + attribute);
      values[name] = value === null ? '' : value;
    });
    return { names, values };
  },

  text(el) {
    const { names, values } = this.fields(el);
    const template = nearestAttr(this.el, el, 'data-mw-tooltip');
    if (template !== null) {
      return template.replace(/\{([^}]+)\}/g, (_, name) => (Object.prototype.hasOwnProperty.call(values, name) ? values[name] : ''));
    }
    return names.map((name) => name + ': ' + values[name]).join('\n');
  },

  // A move over the brush's overlay reads the mark under it (underBrush, items.js).
  handleMouseMove(e) {
    this.show(underBrush(e.target, e.clientX, e.clientY), e.pageX, e.pageY, e);
    this.move(e);
  },

  handleMouseDown(e) {
    this.down = { x: e.clientX, y: e.clientY };
  },

  // A touch's target is where it began: the element under the finger is looked up.
  handleTouchMove(e) {
    if (this.press && (e.touches.length !== 1 ||
        Math.hypot(e.touches[0].clientX - this.press.x, e.touches[0].clientY - this.press.y) > 10)) {
      this.cancelPress();
    }
    if (e.touches.length !== 1) return;
    const touch = e.touches[0];
    const target = typeof document.elementFromPoint === 'function' ?
      underBrush(document.elementFromPoint(touch.clientX, touch.clientY), touch.clientX, touch.clientY) : null;
    this.show(target, touch.pageX, touch.pageY, { target, clientX: touch.clientX, clientY: touch.clientY });
    this.move({ target, clientX: touch.clientX, clientY: touch.clientY });
  },

  // A pointer's move on the bus: its x in domain units on "<group>", and the item under it
  // on "<group>.item" when that changes.
  move(e) {
    const item = itemAt(this.el, this, e);
    this.hoverItem(item);
    const m = readMapping(this.el);
    const at = chartPoint(this.el, e.clientX, e.clientY);
    if (m && at && publish(this, '', toDomain(m, at.x))) this.publishedX = true;
    const identity = item && item.identity !== undefined ? item.identity : null;
    const held = this.publishedItem;
    if (identity !== null && !sameIdentity(identity, held)) {
      if (publish(this, '.item', identity)) this.publishedItem = identity;
    } else if (identity === null && held !== null) {
      publish(this, '.item', null);
      this.publishedItem = null;
    }
  },

  // The pointer left: hidden, and each key this drawing published cleared once.
  leave() {
    this.hide();
    this.hoverItem(null);
    if (this.publishedX) publish(this, '', null);
    if (this.publishedItem !== null) publish(this, '.item', null);
    this.publishedX = false;
    this.publishedItem = null;
  },

  // Another member's x: the datum element whose box's horizontal center is nearest it here,
  // shown as a pointer there; hidden for a clear or a value outside the domain.
  receiveX(value) {
    const m = readMapping(this.el);
    const chartX = m ? toChart(m, value) : null;
    if (chartX === null) {
      this.hide();
      return;
    }
    const drawing = this.el.querySelector('svg, canvas') || this.el;
    const rect = drawing.getBoundingClientRect();
    const clientX = rect.left + chartX * rect.width / m.width;
    let best = null;
    let bestDistance = Infinity;
    let bestBox = null;
    this.el.querySelectorAll('[data-mw-datum]').forEach((el) => {
      if (!this.shown(el)) return;
      const box = el.getBoundingClientRect();
      const distance = Math.abs(box.left + box.width / 2 - clientX);
      if (distance < bestDistance) {
        best = el;
        bestDistance = distance;
        bestBox = box;
      }
    });
    if (!best) {
      this.hide();
      return;
    }
    this.place(best, bestBox.left + bestBox.width / 2 + window.scrollX, bestBox.top + window.scrollY);
  },

  // Another member's item: the item carrying the identity outlined, with no text.
  receiveItem(identity) {
    this.tip.style.display = 'none';
    const item = identity === null || identity === undefined ? null : findIdentity(this.el, this, identity);
    if (!item) {
      if (this.outline) this.outline.style.display = 'none';
      return;
    }
    this.outlineItem(item);
  },

  // The datum element under the target, else (a canvas, where no element carries a datum)
  // the hit index's item under the pointer and its text (macaw_frame#157).
  show(target, pageX, pageY, e) {
    const el = this.datumElement(target);
    if (el && this.shown(el)) {
      this.place(el, pageX, pageY);
      return;
    }
    const item = !el && e ? itemAt(this.el, this, e) : null;
    if (item && item.tip) {
      this.placeText(item.tip, pageX, pageY);
      this.outlineItem(item);
      return;
    }
    this.hide();
  },

  // The tooltip with the element's text, 12 px right of and below a page position, flipped
  // at the viewport's edges, and the element outlined.
  place(el, pageX, pageY) {
    this.placeText(this.text(el), pageX, pageY);
    const r = el.getBoundingClientRect();
    this.outlineBox({ left: r.left + window.scrollX, top: r.top + window.scrollY, width: r.width, height: r.height });
  },

  placeText(text, pageX, pageY) {
    this.tip.textContent = text;
    this.tip.style.display = 'block';
    const width = this.tip.offsetWidth;
    const height = this.tip.offsetHeight;
    const right = window.scrollX + document.documentElement.clientWidth;
    const bottom = window.scrollY + document.documentElement.clientHeight;
    const x = pageX + 12 + width > right ? pageX - 12 - width : pageX + 12;
    const y = pageY + 12 + height > bottom ? pageY - 12 - height : pageY + 12;
    this.tip.style.left = x + 'px';
    this.tip.style.top = y + 'px';
  },

  hide() {
    this.tip.style.display = 'none';
    if (this.outline) this.outline.style.display = 'none';
  },

  // A click on an item emits its layer's event, else "pick"; a click on no item a pick of
  // nothing. A click that ends a drag (a brush, a pan) is not a pick.
  handleClick(e) {
    if (this.swallowed(e)) return;
    const down = this.down;
    this.down = null;
    if (down && Math.hypot(e.clientX - down.x, e.clientY - down.y) > 3) return;
    const item = itemAt(this.el, this, e);
    if (item) emitItem(this, item, 'click');
    else emitNothing(this);
    this.locate(e, item);
  },

  // A click on a frame that locates asks the server for its [lon, lat].
  locate(e, item) {
    const frame = this.el.getAttribute('data-mw-locate');
    const at = frame ? chartPoint(this.el, e.clientX, e.clientY) : null;
    if (!at) return;
    if (requestDeclared(this, 'locate', { frame, x: at.x, y: at.y })) {
      this.located.push(item && item.identity !== undefined ? item.identity : null);
    }
  },

  // Answers come in request order; one with no position (off the sphere) emits nothing.
  locateAnswered(answer) {
    const identity = this.located.length > 0 ? this.located.shift() : null;
    if (!answer || !Array.isArray(answer.at)) return;
    const value = [['lon', answer.at[0]], ['lat', answer.at[1]]];
    emitDeclared(this, 'locate', identity === null ? { value } : { value, identity });
  },

  // A right-click over an item whose layer declares a context event: that event, and no
  // browser menu; over anything else the menu is the browser's.
  handleContextMenu(e) {
    if (this.swallowed(e)) return;
    const item = itemAt(this.el, this, e);
    if (!item || !item.context) return;
    e.preventDefault();
    emitItem(this, item, 'context');
  },

  // A long-press: one touch held 500 ms within 10 pixels of where it began.
  handleTouchStart(e) {
    this.cancelPress();
    if (!e.touches || e.touches.length !== 1) return;
    const touch = e.touches[0];
    this.press = { x: touch.clientX, y: touch.clientY, timer: setTimeout(() => this.longPress(), 500) };
  },

  handleTouchEnd() {
    this.cancelPress();
    this.leave();
  },

  cancelPress() {
    if (this.press) clearTimeout(this.press.timer);
    this.press = null;
  },

  longPress() {
    const press = this.press;
    this.press = null;
    if (!press) return;
    const target = typeof document.elementFromPoint === 'function' ? document.elementFromPoint(press.x, press.y) : null;
    const item = itemAt(this.el, this, { target, clientX: press.x, clientY: press.y });
    if (!item || !item.context) return;
    this.pressedAt = performance.now();
    emitItem(this, item, 'context');
  },

  // The click and the menu a browser sends after a long-press are the press's own.
  swallowed(e) {
    if (this.pressedAt === null || performance.now() - this.pressedAt > 800) return false;
    if (e.preventDefault) e.preventDefault();
    return true;
  },

  destroyed() {
    if (this.stopLocate) this.stopLocate();
    this.el.removeEventListener('mousemove', this.onMouseMove);
    this.el.removeEventListener('mouseleave', this.onMouseLeave);
    this.el.removeEventListener('mousedown', this.onMouseDown);
    this.el.removeEventListener('touchmove', this.onTouchMove);
    this.el.removeEventListener('touchend', this.onTouchEnd);
    this.el.removeEventListener('touchstart', this.onTouchStart);
    this.el.removeEventListener('touchcancel', this.onTouchCancel);
    this.el.removeEventListener('contextmenu', this.onContextMenu);
    this.el.removeEventListener('click', this.onClick);
    this.cancelPress();
    if (this.watcher) this.watcher.disconnect();
    this.watcher = null;
    unlink(this);
    if (this.tip.parentNode) this.tip.parentNode.removeChild(this.tip);
    if (this.outline && this.outline.parentNode) this.outline.parentNode.removeChild(this.outline);
  }
};

export default FrameTooltip;
