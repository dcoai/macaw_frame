// FrameBinary (macaw_frame spec/10 §7.9, §7.10, §4.2-§4.3, §6), ported from visualize's
// CanvasBinaryChart (Visualize.Hooks.CanvasBinary.js_hook/0): the binary stream's base64
// segments decoded, concatenated (the head, its version and paint records, first) and
// replayed with executeBinary(ctx, bytes, 0, bytes.length, motion). It skips a drawing whose
// token it last drew, sizes the canvas to data-mw-width x data-mw-height before every draw
// (redrawing after a size change), resets the transform, clears with clearRect (no
// background); motion spans run in motion.js's frame loop, reduced motion read at every
// replay. A version above 5, an unknown opcode, sub-opcode or kind, or a truncated record
// throws: data-mw-error and one <p class="mw-frame-fault"> are left, and the error rethrown;
// a good replay clears both.
//
// DOM contract (decoder.js):
//   <div phx-hook="FrameBinary" data-mw-width="W" data-mw-height="H" data-mw-plot="p"
//        data-mw-token="t">
//     <canvas class="mw-frame-flow"></canvas>
//     <div data-mw-stream hidden><i data-c="<base64 piece>"></i>...</div>
//   </div>

import { decodeBase64, concatBytes, executeBinary, canvasOf, sizeCanvas, streamOf, segmentsOf, tokenOf, reportFault, clearFault } from './decoder.js';
import { Motion, frameLoop } from './motion.js';

const FrameBinary = {
  mounted() {
    this.canvas = canvasOf(this.el);
    this.ctx = this.canvas.getContext('2d');
    this.lastKey = null;
    this.bytes = null;
    this.motion = Motion.create();
    this.loop = frameLoop(() => this.draw());
    this.render();
  },

  updated() {
    this.canvas = canvasOf(this.el);
    this.ctx = this.canvas.getContext('2d');
    this.render();
  },

  // The drawing read from its segments, unless it is the one last drawn and the size held.
  render() {
    if (sizeCanvas(this.el, this.canvas)) this.lastKey = null;
    const stream = streamOf(this.el);
    if (!stream) return;
    const pieces = segmentsOf(stream).map((s) => s.c);
    const key = tokenOf(this.el, stream) || pieces.join('');
    if (key === this.lastKey) return;
    this.lastKey = key;
    this.guard(() => {
      this.bytes = concatBytes(pieces.map(decodeBase64));
      this.replay();
    });
  },

  // A replay inside the guard of §7.10.
  guard(fn) {
    try {
      fn();
    } catch (error) {
      reportFault(this.el, this.canvas, error);
      throw error;
    }
    clearFault(this.el);
  },

  // One replay of the stream; while a motion runs, one per animation frame. A stream
  // without a span draws once and asks for no frame.
  replay() {
    const ctx = this.ctx;
    ctx.setTransform(1, 0, 0, 1, 0, 0);
    ctx.clearRect(0, 0, this.canvas.width, this.canvas.height);
    if (!this.bytes) return;
    Motion.begin(this.motion, performance.now());
    executeBinary(ctx, this.bytes, 0, this.bytes.length, this.motion);
    if (Motion.end(this.motion, ctx)) this.loop.request();
  },

  draw() {
    this.guard(() => this.replay());
  },

  destroyed() {
    this.loop.cancel();
  }
};

export default FrameBinary;
