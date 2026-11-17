// FrameBinary (macaw_frame spec/10 §7.9, §7.10, §4.2-§4.3, §6), ported from visualize's
// CanvasBinaryChart (Visualize.Hooks.CanvasBinary.js_hook/0): the binary stream's segments
// concatenated (the head, its version and paint records, first) and replayed with
// executeBinary(ctx, bytes, 0, bytes.length, motion). The segments come two ways
// (macaw_frame#63): raw, as the runtime's macaw:stream hands them over (their bytes from the
// ArrayBuffer of a binary frame on a live stream, executed with no decode), or as base64 in
// a stream element of the markup, decoded here as before. It skips a drawing whose
// token it last drew, sizes the canvas to data-mw-width x data-mw-height before every draw
// (redrawing after a size change), resets the transform, clears with clearRect (no
// background); motion spans run in motion.js's frame loop, reduced motion read at every
// replay. A version above 5, an unknown opcode, sub-opcode or kind, or a truncated record
// throws: data-mw-error and one <p class="mw-frame-fault"> are left, and the error rethrown;
// a good replay clears both.
//
// DOM contract (decoder.js):
//   <div phx-hook="FrameBinary" data-mw-width="W" data-mw-height="H" data-mw-plot="p"
//        data-mw-token="t" data-mw-segments="c0/">
//     <canvas class="mw-frame-flow"></canvas>
//   </div>
// and either macaw:stream on the instance's element, its segments keyed "c0/<key>", or in
// markup <div data-mw-stream hidden><i data-c="<base64 piece>"></i>...</div>.

import { decodeBase64, concatBytes, executeBinary, canvasOf, sizeCanvas, streamOf, segmentsOf, tokenOf, reportFault, clearFault, onStream, streamSegments } from './decoder.js';
import { Motion, frameLoop } from './motion.js';

const FrameBinary = {
  mounted() {
    this.canvas = canvasOf(this.el);
    this.ctx = this.canvas.getContext('2d');
    this.lastKey = null;
    this.bytes = null;
    this.motion = Motion.create();
    this.loop = frameLoop(() => this.draw());
    this.unlisten = onStream(this.el, (detail) => this.received(detail));
    this.render();
  },

  updated() {
    this.canvas = canvasOf(this.el);
    this.ctx = this.canvas.getContext('2d');
    this.render();
  },

  // A drawing the runtime handed over: its own segments' bytes concatenated as they came,
  // with no decode, unless it is the token last drawn.
  received(detail) {
    const own = streamSegments(this.el, detail);
    const key = 'stream:' + detail.token;
    if (key === this.lastKey) return;
    this.lastKey = key;
    this.guard(() => {
      this.bytes = own.length === detail.segments.length ? detail.bytes : concatBytes(own.map((s) => s.bytes));
      this.replay();
    });
  },

  // A canvas fed by the runtime (data-mw-segments) redraws the bytes it holds after a size
  // change; any other reads its drawing from its segments in markup, unless it is the one
  // last drawn and the size held.
  render() {
    const resized = sizeCanvas(this.el, this.canvas);
    if (this.el.hasAttribute('data-mw-segments')) {
      if (resized && this.bytes) this.draw();
      return;
    }
    if (resized) this.lastKey = null;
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
    this.unlisten();
  }
};

export default FrameBinary;
