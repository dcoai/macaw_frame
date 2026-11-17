// FrameLegend (macaw_frame spec/10 §7.7; spec/01 legend), ported from visualize's LegendHook
// (Visualize.Hooks.Legend.js_hook/0): a series hidden and shown from its legend entry with no
// round trip. A click inside .mw-legend-item[data-series] toggles display="none" (a
// presentation attribute) on every .mw-layer [data-series="<value>"] under the hook and
// the entry's class mw-legend-item-hidden (and aria-pressed on an entry that carries it);
// updated() applies the hidden set again after a patch.
//
// Mounted on the legend and its layers. DOM contract:
//   .mw-legend-item[data-series="s"]   an entry
//   .mw-layer [data-series="s"]        every element and label the series draws
//   data-mw-legend-event                  on the hook element: the Frame's declared legend
//                                         event, emitted with value {series, hidden} on each
//                                         toggle when declared in data-mw-events; absent,
//                                         nothing is emitted

import { emitDeclared } from './sync.js';

const FrameLegend = {
  mounted() {
    this.hidden = new Set();
    this.onClick = this.handleClick.bind(this);
    this.el.addEventListener('click', this.onClick);
    this.apply();
  },

  entries() {
    return Array.from(this.el.querySelectorAll('.mw-legend-item[data-series]'));
  },

  handleClick(e) {
    if (!e.target || !e.target.closest) return;
    const entry = e.target.closest('.mw-legend-item[data-series]');
    if (!entry || !this.el.contains(entry)) return;
    const series = entry.getAttribute('data-series');
    const hidden = !this.hidden.has(series);
    if (hidden) this.hidden.add(series); else this.hidden.delete(series);
    this.apply();
    const name = this.el.getAttribute('data-mw-legend-event');
    if (name) emitDeclared(this, name, { value: { series, hidden } });
  },

  // The hidden set onto the DOM: every element of a hidden series display="none", its
  // entry marked; everything else shown.
  apply() {
    this.entries().forEach((entry) => {
      const hidden = this.hidden.has(entry.getAttribute('data-series'));
      entry.classList.toggle('mw-legend-item-hidden', hidden);
      if (entry.hasAttribute('aria-pressed')) entry.setAttribute('aria-pressed', hidden ? 'false' : 'true');
    });
    this.el.querySelectorAll('.mw-layer [data-series]').forEach((node) => {
      if (this.hidden.has(node.getAttribute('data-series'))) node.setAttribute('display', 'none');
      else node.removeAttribute('display');
    });
  },

  // A patch drew the series again without the client's hidden set.
  updated() {
    this.apply();
  },

  destroyed() {
    this.el.removeEventListener('click', this.onClick);
  }
};

export default FrameLegend;
