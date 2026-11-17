// FrameMotion (macaw_frame spec/10 §7.8, §5; spec/11 §7), ported from visualize's MotionHook
// (Visualize.Hooks.Motion.js_hook/0): exits played and enters restarted on an SVG drawing that
// names identities. Before a patch it records each [data-mw-exit] element as a deep copy
// inside shallow copies of its ancestors up to the <svg>; after the patch each recorded
// identity no element carries plays in an overlay <svg> over the drawing (its keyframes,
// :explode's sixteen pieces, or a host's keyframes as a CSSOM animation) and is removed at
// its end; an element whose data-mw-id changed has its mw-enter- wrapper's class removed and
// restored, so its enter runs again. Under reduced motion it records and plays nothing.
//
// Mounted on an SVG drawing (or its container). DOM contract:
//   data-mw-id     an element's identity
//   data-mw-exit   JSON [name, duration, samples, box, keyframes] (keyframes null for
//                  :explode and a host's)
//   mw-enter-<h>, mw-animation-<h>  the generated sheet's wrapper classes
// Classes: mw-frame-overlay mw-frame-motion (the overlay <svg>).

import { Motion, reducedMotion, frameLoop } from './motion.js';

const SVG_NS = 'http://www.w3.org/2000/svg';

function svgNode(tag) {
  return document.createElementNS(SVG_NS, tag);
}

const FrameMotion = {
  mounted() {
    this.before = null;
    this.exits = [];
    this.overlay = null;
    this.defs = null;
    this.seq = 0;
    this.loop = frameLoop(() => this.tick());
  },

  chart() {
    return this.el.tagName.toLowerCase() === 'svg' ? this.el : this.el.querySelector('svg');
  },

  // Before a patch: who each element is, and a copy of each that may leave.
  beforeUpdate() {
    const svg = this.chart();
    if (!svg || reducedMotion()) {
      this.before = null;
      return;
    }
    const nodes = new Map();
    const exits = new Map();
    svg.querySelectorAll('[data-mw-id]').forEach((node) => {
      const id = node.getAttribute('data-mw-id');
      nodes.set(node, id);
      const exit = node.getAttribute('data-mw-exit');
      if (exit) exits.set(id, { exit: JSON.parse(exit), copy: this.lift(node, svg) });
    });
    this.before = { nodes, exits, rect: svg.getBoundingClientRect(), viewBox: svg.getAttribute('viewBox') };
  },

  // The element copied deeply and each ancestor up to the <svg> shallowly, so its transforms
  // and inherited paint come with it; no wrapper's motion class.
  lift(node, svg) {
    const shells = [];
    for (let p = node.parentNode; p && p !== svg; p = p.parentNode) {
      const shell = p.cloneNode(false);
      const cls = (shell.getAttribute('class') || '').split(/\s+/)
        .filter((c) => c && !c.startsWith('mw-enter-') && !c.startsWith('mw-animation-'));
      if (cls.length > 0) shell.setAttribute('class', cls.join(' '));
      else shell.removeAttribute('class');
      shell.removeAttribute('id');
      shells.push(shell);
    }
    const leaf = node.cloneNode(true);
    leaf.removeAttribute('id');
    return { leaf, shells };
  },

  // After a patch: each gone identity's exit played, each changed hand's enter restarted.
  updated() {
    const before = this.before;
    this.before = null;
    const svg = this.chart();
    if (!before || !svg || reducedMotion()) return;
    const now = new Map();
    svg.querySelectorAll('[data-mw-id]').forEach((n) => now.set(n.getAttribute('data-mw-id'), n));
    for (const [id, gone] of before.exits) if (!now.has(id)) this.play(gone, before);
    for (const [id, node] of now) {
      const was = before.nodes.get(node);
      if (was !== undefined && was !== id) this.restart(node, svg);
    }
    if (this.exits.length > 0) this.loop.request();
  },

  // An enter runs again: its wrapper's class off and on around a layout read.
  restart(node, svg) {
    for (let p = node.parentNode; p && p !== svg; p = p.parentNode) {
      const cls = [...p.classList].find((c) => c.startsWith('mw-enter-'));
      if (!cls) continue;
      p.classList.remove(cls);
      p.getBoundingClientRect();
      p.classList.add(cls);
      return;
    }
  },

  // The overlay over the drawing, of its viewBox, outside the patched subtree.
  place(before) {
    if (!this.overlay) {
      this.overlay = svgNode('svg');
      this.overlay.setAttribute('class', 'mw-frame-overlay mw-frame-motion');
      this.overlay.setAttribute('aria-hidden', 'true');
      this.defs = svgNode('defs');
      this.overlay.appendChild(this.defs);
      document.body.appendChild(this.overlay);
    }
    const r = before.rect;
    this.overlay.setAttribute('viewBox', before.viewBox || `0 0 ${r.width} ${r.height}`);
    this.overlay.style.left = (r.left + window.scrollX) + 'px';
    this.overlay.style.top = (r.top + window.scrollY) + 'px';
    this.overlay.style.width = r.width + 'px';
    this.overlay.style.height = r.height + 'px';
    this.overlay.style.display = 'block';
  },

  // A gone element's copy under a wrapper inside its ancestors' copies; an explosion's
  // pieces each a moving group over a clipped copy.
  play(gone, before) {
    this.place(before);
    const [name, duration, samples, box, frames] = gone.exit;
    const wrap = svgNode('g');
    const pieces = [];
    const clips = [];
    if (name === 'explode') {
      Motion.pieces(box, 0).forEach((piece, i) => {
        const id = `mw-explode-${this.el.getAttribute('id') || 'frame'}-${++this.seq}-${i}`;
        const clip = svgNode('clipPath');
        clip.setAttribute('id', id);
        clip.setAttribute('clipPathUnits', 'userSpaceOnUse');
        const rect = svgNode('rect');
        ['x', 'y', 'width', 'height'].forEach((k, j) => rect.setAttribute(k, piece.cell[j]));
        clip.appendChild(rect);
        this.defs.appendChild(clip);
        clips.push(clip);
        const moving = svgNode('g');
        const clipped = svgNode('g');
        clipped.setAttribute('clip-path', `url(#${id})`);
        clipped.appendChild(gone.copy.leaf.cloneNode(true));
        moving.appendChild(clipped);
        wrap.appendChild(moving);
        pieces.push(moving);
      });
    } else {
      wrap.appendChild(gone.copy.leaf);
      // A host's keyframes run as a CSSOM animation on the wrapper.
      if (!frames && !Motion.registered.has(name)) {
        const easing = Array.isArray(samples) && samples.length > 1 ? `linear(${samples.join(', ')})` : 'linear';
        wrap.style.animation = `${name} ${duration}ms ${easing} forwards`;
      }
    }
    let top = wrap;
    for (const shell of gone.copy.shells) {
      shell.appendChild(top);
      top = shell;
    }
    this.overlay.appendChild(top);
    const exit = {
      name, duration, samples, box, frames: frames || Motion.registered.get(name) || null,
      wrap, top, pieces, clips, start: performance.now()
    };
    this.exits.push(exit);
    this.step(exit, exit.start);
  },

  // One frame of an exit at `now`; false once it has ended and is removed.
  step(exit, now) {
    const p = (now - exit.start) / exit.duration;
    if (!(exit.duration > 0) || p >= 1) {
      exit.top.remove();
      exit.clips.forEach((clip) => clip.remove());
      return false;
    }
    const t = Math.max(0, p);
    if (exit.name === 'explode') {
      Motion.pieces(exit.box, Motion.ease(exit.samples, t)).forEach((piece, i) => {
        const g = exit.pieces[i];
        g.setAttribute('transform', `translate(${piece.dx},${piece.dy}) rotate(${piece.rotate},${piece.cx},${piece.cy})`);
        g.setAttribute('opacity', piece.alpha);
      });
    } else if (exit.frames) {
      const v = Motion.keyframed(exit.frames, t, exit.samples);
      const [x, y, w, h] = exit.box || [0, 0, 0, 0];
      const cx = x + w / 2;
      const cy = y + h / 2;
      exit.wrap.setAttribute('opacity', v.opacity);
      exit.wrap.setAttribute('transform',
        `translate(${v.x},${v.y}) translate(${cx},${cy}) rotate(${v.rotate}) scale(${v.scale}) translate(${-cx},${-cy})`);
    }
    return true;
  },

  tick() {
    const now = performance.now();
    this.exits = this.exits.filter((exit) => this.step(exit, now));
    if (this.exits.length > 0) this.loop.request();
    else if (this.overlay) this.overlay.style.display = 'none';
  },

  destroyed() {
    this.loop.cancel();
    this.exits = [];
    if (this.overlay && this.overlay.parentNode) this.overlay.parentNode.removeChild(this.overlay);
    this.overlay = null;
  }
};

export default FrameMotion;
