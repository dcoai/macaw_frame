// FrameResize (macaw_frame spec/10 §7.11), ported from visualize's ResizeHook
// (Visualize.Hooks.Resize.js_hook/0): the frame's container observed with a ResizeObserver;
// once its content box has held for the debounce period, {width, height, ratio} is reported
// with reportSize (the bubbling macaw:size event) unless size and ratio equal the last
// report. The width is the measurement; the height is the frame's aspect unless the
// placement fixes one, so a frame never observes its own height. The display's pixel ratio
// is watched through matchMedia('(resolution: <r>dppx)'): a change restarts the settle timer
// over the last size observed. Without ResizeObserver nothing is reported. A size is not an
// event.
//
// Mounted on the frame's container. DOM contract (on the hook element):
//   data-mw-debounce       milliseconds the box must hold, default 150
//   data-mw-aspect         width / height: a number ("1.6") or "w:h" / "w/h" ("16:10")
//   data-mw-fixed-height   the placement's fixed height in CSS pixels; when present it is the
//                          height, else the height is round(width / aspect), else the box's

import { reportSize, pixelRatio } from '/macaw_component/client.js';

function aspectOf(text) {
  if (!text) return null;
  const parts = text.split(/[:\/]/).map(parseFloat);
  const value = parts.length === 2 ? parts[0] / parts[1] : parts[0];
  return Number.isFinite(value) && value > 0 ? value : null;
}

const FrameResize = {
  mounted() {
    this.pending = null;
    this.timer = null;
    this.last = null;
    this.observer = null;
    this.resolution = null;
    this.watchRatio();
    if (typeof ResizeObserver === 'undefined') return;
    this.observer = new ResizeObserver((entries) => this.observed(entries));
    this.observer.observe(this.el);
  },

  debounce() {
    const ms = parseInt(this.el.getAttribute('data-mw-debounce'), 10);
    return ms >= 0 ? ms : 150;
  },

  // Every observation records the content box and restarts the settle timer, so many
  // observations report once, when they stop.
  observed(entries) {
    const rect = entries[entries.length - 1].contentRect;
    this.pending = { width: rect.width, height: rect.height };
    this.restart();
  },

  restart() {
    if (this.timer !== null) clearTimeout(this.timer);
    this.timer = setTimeout(() => this.settled(), this.debounce());
  },

  // The size to report: the width measured, the height fixed or from the aspect.
  size(box) {
    const width = Math.round(box.width);
    const fixed = parseFloat(this.el.getAttribute('data-mw-fixed-height'));
    const aspect = aspectOf(this.el.getAttribute('data-mw-aspect'));
    let height;
    if (fixed > 0) height = Math.round(fixed);
    else if (aspect !== null) height = Math.round(width / aspect);
    else height = Math.round(box.height);
    return { width, height };
  },

  settled() {
    this.timer = null;
    if (!this.pending) return;
    const { width, height } = this.size(this.pending);
    if (!(width > 0 && height > 0)) return;
    const ratio = pixelRatio();
    const last = this.last;
    if (last && last.width === width && last.height === height && last.ratio === ratio) return;
    this.last = { width, height, ratio };
    reportSize(this.el, this.last);
  },

  // The ratio watched by the media query that holds at it: when it stops holding the next is
  // watched and the settle timer restarted over the last size observed.
  watchRatio() {
    if (typeof window === 'undefined' || typeof window.matchMedia !== 'function') return;
    const query = window.matchMedia('(resolution: ' + pixelRatio() + 'dppx)');
    const onChange = () => {
      query.removeEventListener('change', onChange);
      this.resolution = null;
      this.watchRatio();
      if (this.pending) this.restart();
    };
    query.addEventListener('change', onChange);
    this.resolution = { query, onChange };
  },

  destroyed() {
    if (this.resolution) this.resolution.query.removeEventListener('change', this.resolution.onChange);
    this.resolution = null;
    if (this.observer) this.observer.disconnect();
    this.observer = null;
    if (this.timer !== null) clearTimeout(this.timer);
    this.timer = null;
  }
};

export default FrameResize;
