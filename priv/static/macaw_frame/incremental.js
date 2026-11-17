// FrameIncremental (macaw_frame spec/10 §7.9, §7.10, §4.9), ported from visualize's
// CanvasIncrementalChart (Visualize.Hooks.CanvasIncremental.js_hook/0): the incremental
// canvas's chain replayed from the drawing's keyed list. The list comes two ways
// (macaw_frame#63): raw, as the runtime's macaw:stream hands it over, each segment keyed
// "<prefix><seq>" and its bytes, from a binary frame's ArrayBuffer on a live stream,
// executed with no decode; or in markup, each <i data-c data-seq> a record in base64,
// decoded here as before. Each entry is one whole record:
// the first a full redraw (0x60, mode 0x00), then a scroll record (0x60, modes 0x01-0x03) or
// a clearing record (0x61, mode 0x00 in place or 0x01-0x03) per tick. The hook replays the
// entries whose seq it has not drawn, in order, and replays from the first (full) record when
// the first entry's seq changed or a resize cleared the canvas, so a reconnect or a missed
// patch resynchronizes from the markup alone. A scroll or in-place record is never drawn on a
// canvas a resize cleared. The incremental canvas draws end states: no motion.
//
// Records (§4.9): 0x60|0x61 mode:u8 dx:f32 dy:f32 vx:f32 vy:f32 vw:f32 vh:f32 count:u8, then
// a full redraw's stream to the end, or count × (x y w h:f32 length:u32 stream). A scroll
// copies the viewport's own pixels shifted by (-round(dx), -round(dy)), clipped to the
// viewport and clearing it first; each region is replayed clipped to its bounds, a clearing
// record's region cleared first, inside its clip with the transform reset.
//
// DOM contract (decoder.js):
//   <div phx-hook="FrameIncremental" data-mw-width="W" data-mw-height="H" data-mw-plot="p"
//        data-mw-token="t">
//        data-mw-segments="c1/">
//     <canvas class="mw-frame-flow"></canvas>
//   </div>
// and either macaw:stream on the instance's element, its records keyed "c1/<seq>", or in
// markup <div data-mw-stream hidden><i data-c="<base64 record>" data-seq="n"></i>...</div>.

import { decodeBase64, executeBinary, canvasOf, sizeCanvas, streamOf, segmentsOf, reportFault, clearFault, onStream, streamSegments } from './decoder.js';

const HEADER = 27;

const FrameIncremental = {
  mounted() {
    this.canvas = canvasOf(this.el);
    this.ctx = this.canvas.getContext('2d');
    this.offscreen = document.createElement('canvas');
    this.offscreenCtx = this.offscreen.getContext('2d');
    this.firstSeq = null;
    this.drawnSeq = null;
    this.stale = true;
    this.held = null;
    this.unlisten = onStream(this.el, (detail) => this.received(detail));
    this.render();
  },

  updated() {
    this.canvas = canvasOf(this.el);
    this.ctx = this.canvas.getContext('2d');
    this.render();
  },

  // The canvas and the copy buffer follow data-mw-width x data-mw-height; a size change
  // clears the canvas, which is then stale until a full record is drawn.
  size() {
    if (sizeCanvas(this.el, this.canvas)) this.stale = true;
    if (this.offscreen.width !== this.canvas.width || this.offscreen.height !== this.canvas.height) {
      this.offscreen.width = this.canvas.width;
      this.offscreen.height = this.canvas.height;
    }
  },

  // A chain the runtime handed over: each own segment a record, its seq the key's rest, its
  // bytes as they came.
  received(detail) {
    this.held = streamSegments(this.el, detail).map((s) => ({ seq: parseInt(s.own, 10), bytes: s.bytes }));
    this.size();
    this.replay(this.held);
  },

  // The entries a canvas fed by the runtime holds (data-mw-segments), replayed again after
  // a size change; any other's from its markup, each record decoded from base64.
  render() {
    this.size();
    if (this.el.hasAttribute('data-mw-segments')) {
      if (this.held) this.replay(this.held);
      return;
    }
    const stream = streamOf(this.el);
    if (!stream) return;
    this.replay(segmentsOf(stream).map((s) => ({ seq: s.seq, c: s.c })));
  },

  // The entries not yet drawn, in seq order; from the first when the chain restarted.
  replay(all) {
    const entries = all.filter((s) => Number.isFinite(s.seq)).sort((a, b) => a.seq - b.seq);
    if (entries.length === 0) return;
    const restart = this.stale || entries[0].seq !== this.firstSeq || this.drawnSeq === null;
    const todo = restart ? entries : entries.filter((s) => s.seq > this.drawnSeq);
    if (todo.length === 0) return;
    if (restart) {
      this.firstSeq = entries[0].seq;
      this.drawnSeq = null;
      this.stale = true;
    }
    try {
      todo.forEach((entry) => {
        this.record(entry.bytes || decodeBase64(entry.c));
        this.drawnSeq = entry.seq;
      });
    } catch (error) {
      reportFault(this.el, this.canvas, error);
      throw error;
    }
    clearFault(this.el);
  },

  // One record: a full redraw clears and replays; any other is skipped on a stale canvas.
  record(bytes) {
    if (bytes.length < HEADER) {
      throw new Error('Truncated canvas incremental record ' + (bytes.length ? '0x' + bytes[0].toString(16).toUpperCase() : '') + ' at offset 0');
    }
    const op = bytes[0];
    const mode = bytes[1];
    if (op !== 0x60 && op !== 0x61) {
      throw new Error('Unknown canvas incremental header 0x' + op.toString(16).toUpperCase() + ' at offset 0');
    }
    if (mode > 0x03) {
      throw new Error('Unknown canvas incremental mode 0x' + mode.toString(16).toUpperCase() + ' at offset 1');
    }
    if (op === 0x60 && mode === 0x00) {
      this.full(bytes);
      this.stale = false;
      return;
    }
    if (this.stale) return;
    const view = new DataView(bytes.buffer, bytes.byteOffset, bytes.byteLength);
    const clearing = op === 0x61;
    if (!(clearing && mode === 0x00)) this.copyShifted(view, view.getFloat32(2, true), view.getFloat32(6, true));
    this.regions(view, bytes, clearing);
  },

  // The full redraw: the canvas cleared, the stream from byte 27 to the end replayed.
  full(bytes) {
    const ctx = this.ctx;
    ctx.setTransform(1, 0, 0, 1, 0, 0);
    ctx.clearRect(0, 0, this.canvas.width, this.canvas.height);
    ctx.save();
    executeBinary(ctx, bytes, HEADER, bytes.length);
    ctx.restore();
  },

  // The viewport's own pixels copied back shifted by the record's offset: cleared first, so
  // every exposed region is transparent after, and nothing outside it touched.
  copyShifted(view, dx, dy) {
    const ctx = this.ctx;
    const off = this.offscreenCtx;
    const vx = view.getFloat32(10, true);
    const vy = view.getFloat32(14, true);
    const vw = view.getFloat32(18, true);
    const vh = view.getFloat32(22, true);
    const ix = Math.round(dx);
    const iy = Math.round(dy);
    off.setTransform(1, 0, 0, 1, 0, 0);
    off.clearRect(0, 0, this.offscreen.width, this.offscreen.height);
    off.drawImage(this.canvas, 0, 0);
    ctx.save();
    ctx.setTransform(1, 0, 0, 1, 0, 0);
    ctx.beginPath();
    ctx.rect(vx, vy, vw, vh);
    ctx.clip();
    ctx.clearRect(vx, vy, vw, vh);
    ctx.drawImage(this.offscreen, vx, vy, vw, vh, vx - ix, vy - iy, vw, vh);
    ctx.restore();
  },

  // Each region after the header, replayed with no state from the others, clipped to its
  // bounds; a clearing record's region cleared first.
  regions(view, bytes, clearing) {
    const ctx = this.ctx;
    const count = bytes[26];
    if (count > 3) throw new Error('Unknown canvas incremental region count ' + count + ' at offset 26');
    let offset = HEADER;
    for (let r = 0; r < count; r++) {
      if (offset + 20 > bytes.length) throw new Error('Truncated canvas incremental region ' + r + ' at offset ' + offset);
      const rx = view.getFloat32(offset, true);
      const ry = view.getFloat32(offset + 4, true);
      const rw = view.getFloat32(offset + 8, true);
      const rh = view.getFloat32(offset + 12, true);
      const length = view.getUint32(offset + 16, true);
      offset += 20;
      const end = offset + length;
      if (end > bytes.length) throw new Error('Truncated canvas incremental region ' + r + ' at offset ' + (offset - 20));
      ctx.save();
      ctx.setTransform(1, 0, 0, 1, 0, 0);
      ctx.beginPath();
      ctx.rect(rx, ry, rw, rh);
      ctx.clip();
      if (clearing) ctx.clearRect(rx, ry, rw, rh);
      executeBinary(ctx, bytes, offset, end);
      ctx.restore();
      offset = end;
    }
  },

  destroyed() {
    this.unlisten();
    this.offscreen.width = 0;
    this.offscreen.height = 0;
  }
};

export default FrameIncremental;
