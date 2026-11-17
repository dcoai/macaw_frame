// FrameCanvas (macaw_frame spec/10 §7.9, §7.10, §4.1, §6), ported from visualize's
// CanvasChart (Visualize.Hooks.Canvas.js_hook/0), with no script form: the `:json` canvas
// commands replayed from the drawing's keyed segments. It skips a drawing whose token it last
// drew, sizes the canvas to data-mw-width x data-mw-height before every draw (redrawing after
// a size change), resets the transform, clears with clearRect (no background), and runs each
// {cmd, args} through decoder.js's runCommands; motion spans run in motion.js's frame loop,
// reduced motion read at every replay. A replay that throws leaves data-mw-error and one
// <p class="mw-frame-fault"> and rethrows; a good one clears both.
//
// DOM contract (decoder.js):
//   <div phx-hook="FrameCanvas" data-mw-width="W" data-mw-height="H" data-mw-plot="p"
//        data-mw-token="t">
//     <canvas class="mw-frame-flow"></canvas>
//     <div data-mw-stream hidden><i data-c="<JSON commands, no brackets>"></i>...</div>
//   </div>
// The segments' data-c joined with commas and bracketed are one JSON array of {cmd, args}.

import { runCommands, canvasOf, sizeCanvas, streamOf, segmentsOf, tokenOf, reportFault, clearFault } from './decoder.js';
import { Motion, frameLoop } from './motion.js';

const FrameCanvas = {
  mounted() {
    this.canvas = canvasOf(this.el);
    this.ctx = this.canvas.getContext('2d');
    this.lastKey = null;
    this.commands = null;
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
    const key = tokenOf(this.el, stream) || pieces.join(',');
    if (key === this.lastKey) return;
    this.lastKey = key;
    this.guard(() => {
      this.commands = JSON.parse('[' + pieces.filter((p) => p !== '').join(',') + ']');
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

  // One replay of the drawing; while a motion runs, one per animation frame.
  replay() {
    const ctx = this.ctx;
    ctx.setTransform(1, 0, 0, 1, 0, 0);
    ctx.clearRect(0, 0, this.canvas.width, this.canvas.height);
    if (!this.commands) return;
    Motion.begin(this.motion, performance.now());
    runCommands(ctx, this.commands, 0, this.commands.length, this.motion);
    if (Motion.end(this.motion, ctx)) this.loop.request();
  },

  draw() {
    this.guard(() => this.replay());
  },

  destroyed() {
    this.loop.cancel();
  }
};

export default FrameCanvas;
