// The canvas decoder shared by FrameCanvas, FrameBinary and FrameIncremental
// (macaw_frame spec/10 §4.1, §4.2-§4.3, §4.9, §7.9, §7.10), ported from visualize's
// Visualize.Hooks.CanvasBinary.js_decoder/0, Visualize.Output.hatch_js/0 and CanvasChart's run.
//
// executeBinary is the binary stream of §4.2-§4.3 read exactly: every opcode (0x00-0x07,
// 0x10, 0x20, 0x30, 0x31, 0x40, 0x41, 0x50-0x57), every path sub-opcode (0x01-0x0F) and every
// transform kind (0x01, 0x03, 0xFF) a case; an unknown opcode, sub-opcode, kind, clip keep,
// blend mode, cap, join, hatch pattern or paint index, a version above 5, and a record cut
// short each throw an Error naming the byte and its offset. 0x60 and 0x61 are the
// incremental canvas's records and are read by incremental.js, never inside a stream.
// runCommands replays the `:json` canvas commands of §4.1, each {cmd, args}.
//
// DOM contract (the canvas hooks' wrapper, §6, §7.9, §7.10):
//   <div phx-hook="FrameCanvas|FrameBinary|FrameIncremental" data-mw-width="W"
//        data-mw-height="H" data-mw-plot="..." data-mw-token="...">
//     <canvas class="mw-frame-flow"></canvas>
//     <div data-mw-stream data-mw-plot="..." hidden><i data-c="..." data-seq="n"></i>...</div>
//   </div>
// The stream is looked for inside the wrapper, then beside it; one whose data-mw-plot names
// another plot is not this canvas's. A decode failure writes data-mw-error on the wrapper and
// one <p class="mw-frame-fault"> after the canvas.
//
// A binary or incremental canvas holds no stream of its own (§6, macaw_frame#63): its wrapper
// names its segments' prefix in data-mw-segments ("c<i>/"), and the runtime hands the
// drawing over as the macaw:stream DOM event on the instance's element (macaw_live spec/05
// §9.1), detail {instance, token, segments: [{key, bytes}], bytes}, each bytes a Uint8Array:
// carried raw by a binary frame on a live stream, or decoded once by the runtime from the
// base64 its own stream element carries. The hook takes the segments under its prefix and
// executes their bytes with no decode (onStream, streamSegments).

import { Motion } from './motion.js';

// -- base64 ----------------------------------------------------------------------------------

// Padded standard base64 (Base.encode64/1) to bytes.
export function decodeBase64(base64) {
  const binary = atob(base64);
  const bytes = new Uint8Array(binary.length);
  for (let i = 0; i < binary.length; i++) bytes[i] = binary.charCodeAt(i);
  return bytes;
}

// Byte arrays joined end to end: two streams concatenated are one stream (§4.2).
export function concatBytes(pieces) {
  const out = new Uint8Array(pieces.reduce((n, p) => n + p.length, 0));
  let at = 0;
  pieces.forEach((p) => { out.set(p, at); at += p.length; });
  return out;
}

// -- arcs and paints -------------------------------------------------------------------------

// An SVG arc as a canvas ellipse: the endpoint-to-center conversion of the SVG
// specification (implementation notes B.2.4); a zero radius is a line, nothing when the end
// is the current point.
export function drawSvgArc(ctx, x1, y1, rx, ry, phi, fA, fS, x2, y2) {
  if (x1 === x2 && y1 === y2) return;
  if (rx === 0 || ry === 0) {
    ctx.lineTo(x2, y2);
    return;
  }
  rx = Math.abs(rx);
  ry = Math.abs(ry);
  const cosPhi = Math.cos(phi);
  const sinPhi = Math.sin(phi);

  const dx2 = (x1 - x2) / 2;
  const dy2 = (y1 - y2) / 2;
  const x1p = cosPhi * dx2 + sinPhi * dy2;
  const y1p = -sinPhi * dx2 + cosPhi * dy2;

  let rxSq = rx * rx;
  let rySq = ry * ry;
  const x1pSq = x1p * x1p;
  const y1pSq = y1p * y1p;

  // Radii too small to reach are scaled up to fit.
  const lambda = x1pSq / rxSq + y1pSq / rySq;
  if (lambda > 1) {
    const lambdaSqrt = Math.sqrt(lambda);
    rx *= lambdaSqrt;
    ry *= lambdaSqrt;
    rxSq = rx * rx;
    rySq = ry * ry;
  }

  let sq = ((rxSq * rySq) - (rxSq * y1pSq) - (rySq * x1pSq)) / ((rxSq * y1pSq) + (rySq * x1pSq));
  sq = sq < 0 ? 0 : sq;
  const coef = (fA !== fS ? 1 : -1) * Math.sqrt(sq);
  const cxp = coef * ((rx * y1p) / ry);
  const cyp = coef * -((ry * x1p) / rx);

  const cx = cosPhi * cxp - sinPhi * cyp + (x1 + x2) / 2;
  const cy = sinPhi * cxp + cosPhi * cyp + (y1 + y2) / 2;

  const ux = (x1p - cxp) / rx;
  const uy = (y1p - cyp) / ry;
  const vx = (-x1p - cxp) / rx;
  const vy = (-y1p - cyp) / ry;

  let n = Math.sqrt(ux * ux + uy * uy);
  let p = ux;
  const theta1 = (uy < 0 ? -1 : 1) * Math.acos(Math.max(-1, Math.min(1, p / n)));

  n = Math.sqrt((ux * ux + uy * uy) * (vx * vx + vy * vy));
  p = ux * vx + uy * vy;
  let dtheta = (ux * vy - uy * vx < 0 ? -1 : 1) * Math.acos(Math.max(-1, Math.min(1, p / n)));

  if (!fS && dtheta > 0) dtheta -= 2 * Math.PI;
  if (fS && dtheta < 0) dtheta += 2 * Math.PI;

  ctx.ellipse(cx, cy, rx, ry, phi, theta1, theta1 + dtheta, !fS);
}

// A gradient as ctx[target + 'Style']: a linear one from [x0, y0, x1, y1], a radial one
// [cx, cy, r] about its focus at its center, with one addColorStop per [at, color].
export function gradient(ctx, target, kind, g, stops) {
  const paint = kind === 'linear' ?
    ctx.createLinearGradient(g[0], g[1], g[2], g[3]) :
    ctx.createRadialGradient(g[0], g[1], 0, g[0], g[1], g[2]);
  stops.forEach(([at, color]) => paint.addColorStop(at, color));
  ctx[target + 'Style'] = paint;
}

// A hatch's CanvasPattern as ctx[target + 'Style']: a tile of `spacing` user units holding a
// line, a crosshatch or a dot of `width` in `color` over `background` (none when null),
// turned by `angle` degrees and laid from the origin.
export function pattern(ctx, target, kind, angle, spacing, width, color, background) {
  const n = Math.max(1, Math.ceil(4 * spacing));
  const tile = document.createElement('canvas');
  tile.width = n;
  tile.height = n;
  const t = tile.getContext('2d');
  t.scale(n / spacing, n / spacing);
  if (background) {
    t.fillStyle = background;
    t.fillRect(0, 0, spacing, spacing);
  }
  t.strokeStyle = color;
  t.fillStyle = color;
  t.lineWidth = width;
  t.beginPath();
  if (kind === 'dots') {
    t.arc(spacing / 2, spacing / 2, width, 0, 2 * Math.PI);
    t.fill();
  } else {
    t.moveTo(0, spacing / 2);
    t.lineTo(spacing, spacing / 2);
    if (kind === 'crosshatch') {
      t.moveTo(spacing / 2, 0);
      t.lineTo(spacing / 2, spacing);
    }
    t.stroke();
  }
  const paint = ctx.createPattern(tile, 'repeat');
  const a = angle * Math.PI / 180;
  const k = spacing / n;
  if (paint && typeof paint.setTransform === 'function') {
    paint.setTransform({ a: Math.cos(a) * k, b: Math.sin(a) * k, c: -Math.sin(a) * k, d: Math.cos(a) * k, e: 0, f: 0 });
  }
  ctx[target + 'Style'] = paint;
}

// The current path's fill or stroke (op) drawn with a paint in box units over a box
// [x, y, w, h], as §4.1.1 maps it: a linear gradient exactly into user units, a radial fill
// under the box transform, a radial stroke the circle of the same area; nothing on a box
// without area; a hatch laid from the origin, whatever the box. Inside save/restore, so the
// paint is never state.
export function drawPaint(ctx, op, paint, box) {
  if (paint.kind === 'hatch') {
    ctx.save();
    pattern(ctx, op, ...paint.args);
    ctx[op]();
    ctx.restore();
    return;
  }
  if (!box) return;
  const [x, y, w, h] = box;
  if (!(w > 0 && h > 0)) return;
  const g = paint.geometry;
  ctx.save();
  if (paint.kind === 'linear') {
    const dx = g[2] - g[0];
    const dy = g[3] - g[1];
    const dd = dx * dx + dy * dy;
    const gx = dx / w / dd;
    const gy = dy / h / dd;
    const gg = gx * gx + gy * gy;
    const x0 = x + g[0] * w;
    const y0 = y + g[1] * h;
    gradient(ctx, op, 'linear', [x0, y0, x0 + gx / gg, y0 + gy / gg], paint.stops);
  } else if (op === 'fill') {
    ctx.transform(w, 0, 0, h, x, y);
    gradient(ctx, op, 'radial', g, paint.stops);
  } else {
    gradient(ctx, op, 'radial', [x + g[0] * w, y + g[1] * h, g[2] * Math.sqrt(w * h)], paint.stops);
  }
  ctx[op]();
  ctx.restore();
}

// -- the binary stream (§4.2-§4.3) -------------------------------------------------------------

const hex = (byte) => '0x' + (byte < 16 ? '0' : '') + byte.toString(16).toUpperCase();

function refused(what, byte, offset) {
  return new Error('Unknown canvas binary ' + what + ' ' + hex(byte) + ' at offset ' + offset);
}

function truncated(opcode, offset) {
  return new Error('Truncated canvas binary record ' + hex(opcode) + ' at offset ' + offset);
}

// The blend record's words by their byte, from 0x01 (§4.3.19).
const BLENDS = ['multiply', 'screen', 'overlay', 'darken', 'lighten', 'color-dodge', 'color-burn',
  'hard-light', 'soft-light', 'difference', 'exclusion', 'hue', 'saturation', 'color', 'luminosity'];
const CAPS = ['butt', 'round', 'square'];
const JOINS = ['miter', 'round', 'bevel'];
const HATCHES = ['lines', 'crosshatch', 'dots'];

// The highest stream version this decoder reads (§4.2).
export const VERSION = 5;

const rgba = (bytes, o) => `rgba(${bytes[o]},${bytes[o + 1]},${bytes[o + 2]},${bytes[o + 3] / 255})`;

// One coordinate of a path record: 8 bytes (f64) or 4 (f32), little-endian.
function readCoord(view, offset, width) {
  return width === 4 ? view.getFloat32(offset, true) : view.getFloat64(offset, true);
}

// `path` (f64) and `path32` (f32): moveTo the first point, lineTo the rest, left open.
function drawPolyline(ctx, view, offset, count, width) {
  ctx.beginPath();
  for (let i = 0; i < count; i++) {
    const x = readCoord(view, offset, width);
    const y = readCoord(view, offset + width, width);
    offset += 2 * width;
    if (i === 0) ctx.moveTo(x, y);
    else ctx.lineTo(x, y);
  }
  return offset;
}

// The byte count of a path sub-opcode's arguments at a coordinate width; -1 for none.
function commandBytes(sub, w) {
  switch (sub) {
    case 0x01: case 0x02: case 0x0C: case 0x0D: return 2 * w;
    case 0x03: case 0x0E: return 6 * w;
    case 0x04: case 0x0F: return 4 * w;
    case 0x05: return 0;
    case 0x06: case 0x07: return 5 * w + 8;
    case 0x08: case 0x09: case 0x0A: case 0x0B: return w;
    default: return -1;
  }
}

// `path_cubic` (f64) and `path_cubic32` (f32): one sub-opcode per command against a tracked
// current point and subpath start; the arc flags are u32 at either width.
function drawPathCommands(ctx, view, bytes, offset, count, width, end, opcode, start) {
  const f = (o) => readCoord(view, o, width);
  const w = width;
  ctx.beginPath();
  let curX = 0, curY = 0, startX = 0, startY = 0;
  // A path opens at the origin the walk starts from: a first command that draws and is no
  // move would otherwise open the canvas's subpath where it ends, and a Z would return
  // there while the walk returns to the origin (macaw_frame#85). A Z before any is a no-op.
  let first = offset;
  while (first < end && first - offset < count && bytes[first] === 0x05) first++;
  if (first < end && first - offset < count && bytes[first] !== 0x01 && bytes[first] !== 0x0C) {
    ctx.moveTo(0, 0);
  }
  for (let i = 0; i < count; i++) {
    if (offset + 1 > end) throw truncated(opcode, start);
    const sub = bytes[offset++];
    const size = commandBytes(sub, w);
    if (size < 0) throw refused('path sub-opcode', sub, offset - 1);
    if (offset + size > end) throw truncated(opcode, start);
    switch (sub) {
      case 0x01: { // M
        curX = f(offset); curY = f(offset + w);
        startX = curX; startY = curY;
        ctx.moveTo(curX, curY);
        break;
      }
      case 0x02: { // L
        curX = f(offset); curY = f(offset + w);
        ctx.lineTo(curX, curY);
        break;
      }
      case 0x03: { // C
        const x1 = f(offset), y1 = f(offset + w), x2 = f(offset + 2 * w), y2 = f(offset + 3 * w);
        curX = f(offset + 4 * w); curY = f(offset + 5 * w);
        ctx.bezierCurveTo(x1, y1, x2, y2, curX, curY);
        break;
      }
      case 0x04: { // Q
        const qx = f(offset), qy = f(offset + w);
        curX = f(offset + 2 * w); curY = f(offset + 3 * w);
        ctx.quadraticCurveTo(qx, qy, curX, curY);
        break;
      }
      case 0x05: { // Z
        ctx.closePath();
        curX = startX; curY = startY;
        break;
      }
      case 0x06: // A, an absolute end point
      case 0x07: { // a, an end point relative to the current point
        const rx = f(offset), ry = f(offset + w);
        const rotation = f(offset + 2 * w) * Math.PI / 180;
        const large = view.getUint32(offset + 3 * w, true);
        const sweep = view.getUint32(offset + 3 * w + 4, true);
        let x = f(offset + 3 * w + 8), y = f(offset + 4 * w + 8);
        if (sub === 0x07) { x += curX; y += curY; }
        drawSvgArc(ctx, curX, curY, rx, ry, rotation, large ? 1 : 0, sweep ? 1 : 0, x, y);
        curX = x; curY = y;
        break;
      }
      case 0x08: { // H
        curX = f(offset);
        ctx.lineTo(curX, curY);
        break;
      }
      case 0x09: { // V
        curY = f(offset);
        ctx.lineTo(curX, curY);
        break;
      }
      case 0x0A: { // h
        curX += f(offset);
        ctx.lineTo(curX, curY);
        break;
      }
      case 0x0B: { // v
        curY += f(offset);
        ctx.lineTo(curX, curY);
        break;
      }
      case 0x0C: { // m
        curX += f(offset); curY += f(offset + w);
        startX = curX; startY = curY;
        ctx.moveTo(curX, curY);
        break;
      }
      case 0x0D: { // l
        curX += f(offset); curY += f(offset + w);
        ctx.lineTo(curX, curY);
        break;
      }
      case 0x0E: { // c
        const dx1 = f(offset), dy1 = f(offset + w), dx2 = f(offset + 2 * w), dy2 = f(offset + 3 * w);
        const dx = f(offset + 4 * w), dy = f(offset + 5 * w);
        ctx.bezierCurveTo(curX + dx1, curY + dy1, curX + dx2, curY + dy2, curX + dx, curY + dy);
        curX += dx; curY += dy;
        break;
      }
      case 0x0F: { // q
        const dx1 = f(offset), dy1 = f(offset + w);
        const dx = f(offset + 2 * w), dy = f(offset + 3 * w);
        ctx.quadraticCurveTo(curX + dx1, curY + dy1, curX + dx, curY + dy);
        curX += dx; curY += dy;
        break;
      }
      default:
        throw refused('path sub-opcode', sub, offset - 1);
    }
    offset += size;
  }
  return offset;
}

// `cubic_run` (§4.3.10): the start point, then six f32 per curve with no sub-opcode.
function drawCubicRun(ctx, view, offset, count) {
  ctx.beginPath();
  ctx.moveTo(view.getFloat32(offset, true), view.getFloat32(offset + 4, true));
  offset += 8;
  for (let i = 0; i < count; i++) {
    ctx.bezierCurveTo(
      view.getFloat32(offset, true), view.getFloat32(offset + 4, true),
      view.getFloat32(offset + 8, true), view.getFloat32(offset + 12, true),
      view.getFloat32(offset + 16, true), view.getFloat32(offset + 20, true)
    );
    offset += 24;
  }
  return offset;
}

// Replays one binary stream on ctx from startOffset up to endOffset (the end of bytes by
// default) and answers the offset reached. `motion`, a Motion state, runs the stream's
// motion spans; without it a span is skipped and every element drawn at its target.
export function executeBinary(ctx, bytes, startOffset, endOffset, motion) {
  const view = new DataView(bytes.buffer, bytes.byteOffset, bytes.byteLength);
  let offset = startOffset || 0;
  const end = endOffset === undefined ? bytes.length : endOffset;
  if (end > bytes.length) throw truncated(bytes[offset] === undefined ? 0 : bytes[offset], offset);
  // Version 2: the stream's paints, the fill and stroke paint as state save and restore
  // scope, and the box the next draw's paint is built over. Version 3: each paint's own
  // alpha, state save and restore scope too, 1 at the stream's start.
  const paints = [];
  const scopes = [];
  let fillPaint = null, strokePaint = null, box = null;
  let fillAlpha = 1, strokeAlpha = 1;
  // Where the open motion span's records begin.
  let opened = 0;

  while (offset < end) {
    const at = offset;
    const op = bytes[offset++];
    const need = (n) => { if (offset + n > end) throw truncated(op, at); };

    switch (op) {
      case 0x00: { // version (§4.3.11)
        need(1);
        const version = bytes[offset++];
        if (version > VERSION) throw new Error('Unknown canvas binary stream version ' + version + ' at offset ' + at);
        break;
      }

      case 0x01: // path: one open polyline, f64
      case 0x05: { // path32: one open polyline, f32
        need(4);
        const count = view.getUint32(offset, true);
        const width = op === 0x01 ? 8 : 4;
        offset += 4;
        need(2 * width * count);
        offset = drawPolyline(ctx, view, offset, count, width);
        break;
      }

      case 0x02: // path_cubic: the command stream, f64
      case 0x06: { // path_cubic32: the command stream, f32
        need(4);
        const count = view.getUint32(offset, true);
        offset = drawPathCommands(ctx, view, bytes, offset + 4, count, op === 0x02 ? 8 : 4, end, op, at);
        break;
      }

      case 0x07: { // cubic_run: a start point and a run of cubics, f32
        need(4);
        const count = view.getUint32(offset, true);
        offset += 4;
        need(8 + 24 * count);
        offset = drawCubicRun(ctx, view, offset, count);
        break;
      }

      case 0x03: { // circles: one path holding every circle
        need(4);
        const count = view.getUint32(offset, true);
        offset += 4;
        need(24 * count);
        ctx.beginPath();
        for (let i = 0; i < count; i++) {
          const cx = view.getFloat64(offset, true);
          const cy = view.getFloat64(offset + 8, true);
          const r = view.getFloat64(offset + 16, true);
          offset += 24;
          ctx.moveTo(cx + r, cy);
          ctx.arc(cx, cy, r, 0, Math.PI * 2);
        }
        break;
      }

      case 0x04: { // rects: one path holding every rectangle
        need(4);
        const count = view.getUint32(offset, true);
        offset += 4;
        need(32 * count);
        ctx.beginPath();
        for (let i = 0; i < count; i++) {
          ctx.rect(view.getFloat64(offset, true), view.getFloat64(offset + 8, true),
            view.getFloat64(offset + 16, true), view.getFloat64(offset + 24, true));
          offset += 32;
        }
        break;
      }

      case 0x10: { // style (§4.3.5)
        need(1);
        const flags = bytes[offset++];
        need(((flags & 0x01) ? 4 : 0) + ((flags & 0x02) ? 4 : 0) + ((flags & 0x04) ? 4 : 0) +
          ((flags & 0x08) ? 4 : 0) + ((flags & 0x20) ? 2 : 0) + ((flags & 0x40) ? 2 : 0));
        if (flags & 0x01) { // fill color
          fillPaint = null;
          ctx.fillStyle = rgba(bytes, offset);
          offset += 4;
        }
        if (flags & 0x02) { // stroke color
          strokePaint = null;
          ctx.strokeStyle = rgba(bytes, offset);
          offset += 4;
        }
        if (flags & 0x04) { // stroke width, divided by the scale when it does not scale
          const w = view.getFloat32(offset, true);
          if (flags & 0x10) {
            const t = ctx.getTransform();
            ctx.lineWidth = w / Math.sqrt(Math.abs(t.a * t.d - t.b * t.c));
          } else {
            ctx.lineWidth = w;
          }
          offset += 4;
        }
        if (flags & 0x08) { // global alpha
          ctx.globalAlpha = view.getFloat32(offset, true);
          offset += 4;
        }
        if (flags & 0x20) { // version 2: the fill is a paint
          const index = view.getUint16(offset, true);
          if (paints[index] === undefined) throw refused('paint index', index, offset);
          fillPaint = paints[index];
          offset += 2;
        }
        if (flags & 0x40) { // version 2: the stroke is a paint
          const index = view.getUint16(offset, true);
          if (paints[index] === undefined) throw refused('paint index', index, offset);
          strokePaint = paints[index];
          offset += 2;
        }
        break;
      }

      case 0x20: { // transform (§4.3.6), composed onto the current one
        need(1);
        const kind = bytes[offset++];
        switch (kind) {
          case 0x01: // translate
            need(16);
            ctx.translate(view.getFloat64(offset, true), view.getFloat64(offset + 8, true));
            offset += 16;
            break;
          case 0x03: // translate then scale
            need(32);
            ctx.translate(view.getFloat64(offset, true), view.getFloat64(offset + 8, true));
            ctx.scale(view.getFloat64(offset + 16, true), view.getFloat64(offset + 24, true));
            offset += 32;
            break;
          case 0xFF: // a full matrix
            need(48);
            ctx.transform(
              view.getFloat64(offset, true), view.getFloat64(offset + 8, true),
              view.getFloat64(offset + 16, true), view.getFloat64(offset + 24, true),
              view.getFloat64(offset + 32, true), view.getFloat64(offset + 40, true)
            );
            offset += 48;
            break;
          default:
            throw refused('transform kind', kind, offset - 1);
        }
        break;
      }

      case 0x30: // save
        ctx.save();
        scopes.push([fillPaint, strokePaint, fillAlpha, strokeAlpha]);
        break;

      case 0x31: // restore
        ctx.restore();
        [fillPaint, strokePaint, fillAlpha, strokeAlpha] = scopes.pop() || [null, null, 1, 1];
        break;

      case 0x40: { // fill, with the fill paint over the box when there is one
        const alpha = ctx.globalAlpha;
        if (fillAlpha !== 1) ctx.globalAlpha = alpha * fillAlpha;
        if (fillPaint) drawPaint(ctx, 'fill', fillPaint, box);
        else Motion.draw(motion, ctx, 'fill', () => ctx.fill());
        if (fillAlpha !== 1) ctx.globalAlpha = alpha;
        break;
      }

      case 0x41: { // stroke
        const alpha = ctx.globalAlpha;
        if (strokeAlpha !== 1) ctx.globalAlpha = alpha * strokeAlpha;
        if (strokePaint) drawPaint(ctx, 'stroke', strokePaint, box);
        else Motion.draw(motion, ctx, 'stroke', () => ctx.stroke());
        if (strokeAlpha !== 1) ctx.globalAlpha = alpha;
        break;
      }

      case 0x50: { // paint (§4.3.12): a gradient in box units or a hatch, for the stream
        need(3);
        const index = view.getUint16(offset, true);
        const kind = bytes[offset + 2];
        offset += 3;
        if (kind === 0x03) { // hatch: pattern, angle, spacing, width, color, background
          need(21);
          const hatch = HATCHES[bytes[offset] - 1];
          if (!hatch) throw refused('hatch pattern', bytes[offset], offset);
          const f = (i) => view.getFloat32(offset + 1 + 4 * i, true);
          const background = bytes[offset + 20] === 0 ? null : rgba(bytes, offset + 17);
          paints[index] = { kind: 'hatch', args: [hatch, f(0), f(1), f(2), rgba(bytes, offset + 13), background] };
          offset += 21;
          break;
        }
        if (kind !== 0x01 && kind !== 0x02) throw refused('paint kind', kind, offset - 1);
        const n = kind === 0x01 ? 4 : 3;
        need(4 * n + 1);
        const geometry = [];
        for (let i = 0; i < n; i++, offset += 4) geometry.push(view.getFloat32(offset, true));
        const count = bytes[offset++];
        need(8 * count);
        const stops = [];
        for (let i = 0; i < count; i++, offset += 8) {
          stops.push([view.getFloat32(offset, true), rgba(bytes, offset + 4)]);
        }
        paints[index] = { kind: kind === 0x01 ? 'linear' : 'radial', geometry, stops };
        break;
      }

      case 0x51: // box (§4.3.13): what the next draw's paint is built over
        need(16);
        box = [view.getFloat32(offset, true), view.getFloat32(offset + 4, true),
               view.getFloat32(offset + 8, true), view.getFloat32(offset + 12, true)];
        offset += 16;
        break;

      case 0x52: { // effect (§4.3.14): a shadow or a blur, context state
        need(5);
        const kind = bytes[offset];
        const radius = view.getFloat32(offset + 1, true);
        if (kind === 0x01) {
          need(17);
          ctx.shadowColor = rgba(bytes, offset + 13);
          ctx.shadowBlur = radius;
          ctx.shadowOffsetX = view.getFloat32(offset + 5, true);
          ctx.shadowOffsetY = view.getFloat32(offset + 9, true);
          offset += 17;
        } else if (kind === 0x02) {
          ctx.filter = `blur(${radius}px)`;
          offset += 5;
        } else {
          throw refused('effect kind', kind, offset);
        }
        break;
      }

      case 0x53: { // motion (§4.3.15): a span begins, its arguments as JSON
        need(2);
        const length = view.getUint16(offset, true);
        need(2 + length);
        if (motion) {
          const text = new TextDecoder().decode(bytes.subarray(offset + 2, offset + 2 + length));
          Motion.open(motion, ctx, Motion.parseSpan(text));
        }
        offset += 2 + length;
        opened = offset;
        break;
      }

      case 0x54: { // motion_end (§4.3.16): a span with an exit keeps its bytes
        const s = opened;
        const e = at;
        if (motion) Motion.close(motion, ctx, () => (c, m) => executeBinary(c, bytes, s, e, m));
        break;
      }

      case 0x55: { // paint_state (§4.3.17): alphas, cap, join, dash; version 5 its offset
        need(1);
        const flags = bytes[offset++];
        if (flags & 0x01) { need(4); fillAlpha = view.getFloat32(offset, true); offset += 4; }
        if (flags & 0x02) { need(4); strokeAlpha = view.getFloat32(offset, true); offset += 4; }
        if (flags & 0x04) {
          need(1);
          const cap = CAPS[bytes[offset]];
          if (!cap) throw refused('line cap', bytes[offset], offset);
          ctx.lineCap = cap;
          offset += 1;
        }
        if (flags & 0x08) {
          need(1);
          const join = JOINS[bytes[offset]];
          if (!join) throw refused('line join', bytes[offset], offset);
          ctx.lineJoin = join;
          offset += 1;
        }
        if (flags & 0x10) {
          need(1);
          const count = bytes[offset++];
          need(4 * count);
          const dash = [];
          for (let i = 0; i < count; i++) dash.push(view.getFloat32(offset + 4 * i, true));
          offset += 4 * count;
          ctx.setLineDash(dash);
        }
        if (flags & 0x20) { need(4); ctx.lineDashOffset = view.getFloat32(offset, true); offset += 4; }
        break;
      }

      case 0x56: { // clip (§4.3.18): the current path, kept inside or outside
        need(1);
        const keep = bytes[offset++];
        if (keep === 0x01) {
          ctx.clip();
        } else if (keep === 0x02) {
          ctx.rect(-100000, -100000, 200000, 200000);
          ctx.clip('evenodd');
        } else {
          throw refused('clip keep', keep, offset - 1);
        }
        break;
      }

      case 0x57: { // blend (§4.3.19): the compositing operation, context state
        need(1);
        const mode = bytes[offset++];
        const word = BLENDS[mode - 1];
        if (!word) throw refused('blend mode', mode, offset - 1);
        ctx.globalCompositeOperation = word;
        break;
      }

      default:
        throw refused('opcode', op, at);
    }
  }

  return offset;
}

// -- the canvas commands (§4.1) -------------------------------------------------------------------

// Replays `commands`, [{cmd, args}], from `from` up to `to` on ctx: a `set_<name>` assigns
// the property, the seven commands that name no method are run here, and every other command
// is the context's method, ctx[cmd].apply(ctx, args); a fill or a stroke inside a motion span
// is drawn at the shown values. A command that is neither throws, naming it and its index.
export function runCommands(ctx, commands, from, to, motion) {
  let opened = from;
  for (let i = from; i < to; i++) {
    const { cmd, args = [] } = commands[i];
    if (typeof cmd !== 'string') throw new Error('Unknown canvas command ' + JSON.stringify(cmd) + ' at index ' + i);
    if (cmd === 'motion') {
      opened = i + 1;
      if (motion) Motion.open(motion, ctx, args);
    } else if (cmd === 'motionEnd') {
      const s = opened;
      const e = i;
      if (motion) Motion.close(motion, ctx, () => (c, m) => runCommands(c, commands, s, e, m));
    } else if (cmd === 'fill' || cmd === 'stroke') {
      Motion.draw(motion, ctx, cmd, () => ctx[cmd].apply(ctx, args));
    } else if (cmd.startsWith('set_')) {
      ctx[cmd.slice(4)] = args[0];
    } else if (cmd === 'nonScalingLineWidth') {
      // A stroke that keeps its width on screen: divided by the scale of the transform.
      const t = ctx.getTransform();
      ctx.lineWidth = args[0] / Math.sqrt(Math.abs(t.a * t.d - t.b * t.c));
    } else if (cmd === 'hatchPattern') {
      // target, pattern, angle, spacing, width, color, background.
      pattern(ctx, ...args);
    } else if (cmd === 'linearGradient' || cmd === 'radialGradient') {
      // target, the geometry in user units, then the stops.
      const [target, ...rest] = args;
      const stops = rest.pop();
      gradient(ctx, target, cmd === 'linearGradient' ? 'linear' : 'radial', rest, stops);
    } else if (cmd === 'rotate_around') {
      // An angle in radians about a point.
      const [angle, cx, cy] = args;
      ctx.translate(cx, cy);
      ctx.rotate(angle);
      ctx.translate(-cx, -cy);
    } else if (typeof ctx[cmd] === 'function') {
      ctx[cmd].apply(ctx, args);
    } else {
      throw new Error('Unknown canvas command ' + JSON.stringify(cmd) + ' at index ' + i);
    }
  }
}

// -- the canvas hooks' element (§6, §7.9, §7.10) ----------------------------------------------------

// The wrapper's canvas, made and appended when it holds none.
export function canvasOf(el) {
  let canvas = el.querySelector('canvas');
  if (!canvas) {
    canvas = document.createElement('canvas');
    canvas.className = 'mw-frame-flow';
    el.prepend(canvas);
  }
  return canvas;
}

// The canvas sized to the wrapper's data-mw-width x data-mw-height (#456); whether the size
// changed, which clears the canvas.
export function sizeCanvas(el, canvas) {
  const width = parseInt(el.getAttribute('data-mw-width'), 10);
  const height = parseInt(el.getAttribute('data-mw-height'), 10);
  if (!(width > 0 && height > 0)) return false;
  if (canvas.width === width && canvas.height === height) return false;
  canvas.width = width;
  canvas.height = height;
  return true;
}

// Whether a stream element is this canvas's: a plot named on both that differs is another
// plot's payload (#432).
function plotted(el, stream) {
  const mine = el.getAttribute('data-mw-plot');
  const theirs = stream.getAttribute('data-mw-plot');
  return mine === null || theirs === null || mine === theirs;
}

// The wrapper's stream: its own [data-mw-stream], else one beside it, of its own plot;
// null for none.
export function streamOf(el) {
  const inside = Array.from(el.querySelectorAll('[data-mw-stream]'));
  const beside = el.parentNode ?
    Array.from(el.parentNode.children).filter((n) => n !== el && n.hasAttribute('data-mw-stream')) : [];
  return inside.concat(beside).find((s) => plotted(el, s)) || null;
}

// The drawing the runtime hands over (macaw_live spec/05 §9.1): handler(detail) for every
// macaw:stream dispatched on an element holding the wrapper, listened for in the capture
// phase on the document, since the event does not bubble and lands on the instance's
// element, an ancestor. Answers the function that stops listening.
export const STREAM_EVENT = 'macaw:stream';

export function onStream(el, handler) {
  const listener = (event) => {
    const target = event.target;
    if (!target || typeof target.contains !== 'function' || !target.contains(el)) return;
    if (!event.detail || !Array.isArray(event.detail.segments)) return;
    handler(event.detail);
  };
  document.addEventListener(STREAM_EVENT, listener, true);
  return () => document.removeEventListener(STREAM_EVENT, listener, true);
}

// The wrapper's own segments of a handed-over drawing, in drawing order: each {key, bytes}
// whose key begins with its data-mw-segments prefix, the key's rest as `own`. The bytes are
// the Uint8Array the runtime handed over, read where they lie: never base64, never copied.
export function streamSegments(el, detail) {
  const prefix = el.getAttribute('data-mw-segments');
  if (prefix === null) return [];
  return detail.segments
    .filter((s) => typeof s.key === 'string' && s.key.startsWith(prefix) && s.bytes instanceof Uint8Array)
    .map((s) => ({ own: s.key.slice(prefix.length), bytes: s.bytes }));
}

// The segments of a stream, in document order: each <i>'s data-c and data-seq.
export function segmentsOf(stream) {
  return Array.from(stream.children)
    .filter((n) => n.hasAttribute('data-c'))
    .map((n) => ({ c: n.getAttribute('data-c'), seq: parseInt(n.getAttribute('data-seq'), 10) }));
}

// The drawing's token: the wrapper's data-mw-token, else the stream's; null for none.
export function tokenOf(el, stream) {
  return el.getAttribute('data-mw-token') || (stream && stream.getAttribute('data-mw-token')) || null;
}

// A decode failure made visible (§7.10): the message as data-mw-error on the wrapper and in
// one <p class="mw-frame-fault"> after the canvas, as text.
export function reportFault(el, canvas, error) {
  const message = error && error.message ? error.message : String(error);
  el.setAttribute('data-mw-error', message);
  let note = el.querySelector('p.mw-frame-fault');
  if (!note) {
    note = document.createElement('p');
    note.className = 'mw-frame-fault';
    if (canvas && canvas.parentNode === el) canvas.after(note);
    else el.appendChild(note);
  }
  note.textContent = message;
}

// A stream that replayed clears both.
export function clearFault(el) {
  el.removeAttribute('data-mw-error');
  const note = el.querySelector('p.mw-frame-fault');
  if (note) note.remove();
}
