# The raises macaw_frame keeps, read by ci/raises.exs (dco-tek/macaw/macaw#243,
# spec/00 §4). Each entry names one function that raises, its class and why:
#
#   %{at: {Module, :fun, arity}, class: :bang | :compile | :mix_task | :invariant, reason: "..."}
#
# A raise outside the list fails the check, and so does an entry that matches no raise.
# Prefer answering a value.
[
  %{
    at: {Macaw.Frame.Component, :__using__, 1},
    class: :compile,
    reason:
      "use Macaw.Frame.Component refuses an unknown option, and a package list that builds no registry with every fault named, while the Frame module compiles (spec/01 §2.3)"
  },
  %{
    at: {Macaw.Frame.Document.Schema, nil, nil},
    class: :compile,
    reason:
      "the schema's tables are built at compile time: a kind without a table or a key without a facet fails the build (spec/02 §1.2, §1.3)"
  },
  %{
    at: {Macaw.Frame.Document.Composite, nil, nil},
    class: :compile,
    reason:
      "every key of the frame document has a place in decomposition, checked when the package compiles (spec/14 §4)"
  },
  %{
    at: {Macaw.Frame.Fact, nil, nil},
    class: :compile,
    reason: "every fact key states its shape, checked when the module compiles (spec/02 §7.3)"
  },
  %{
    at: {Macaw.Draw.Axis, :top!, 1},
    class: :bang,
    reason: "top/1's twin: raises the faults top/1 answers, as Macaw.Draw.Error"
  },
  %{
    at: {Macaw.Draw.Axis, :right!, 1},
    class: :bang,
    reason: "right/1's twin: raises the faults right/1 answers, as Macaw.Draw.Error"
  },
  %{
    at: {Macaw.Draw.Axis, :bottom!, 1},
    class: :bang,
    reason: "bottom/1's twin: raises the faults bottom/1 answers, as Macaw.Draw.Error"
  },
  %{
    at: {Macaw.Draw.Axis, :left!, 1},
    class: :bang,
    reason: "left/1's twin: raises the faults left/1 answers, as Macaw.Draw.Error"
  },
  %{
    at: {Macaw.Draw.Axis, :new!, 2},
    class: :bang,
    reason: "new/2's twin: raises the faults new/2 answers, as Macaw.Draw.Error"
  },
  %{
    at: {Macaw.Draw.Axis, :generate!, 2},
    class: :bang,
    reason: "generate/2's twin: raises the faults generate/2 answers, as Macaw.Draw.Error"
  },
  %{
    at: {Macaw.Draw.Axis, :render!, 2},
    class: :bang,
    reason: "render/2's twin: raises the faults render/2 answers, as Macaw.Draw.Error"
  },
  %{
    at: {Macaw.Draw.Format, :for_scale!, 2},
    class: :bang,
    reason: "for_scale/2's twin: raises the faults for_scale/2 answers, as Macaw.Draw.Error"
  },
  %{
    at: {Macaw.Draw.Quantity, :display_unit!, 3},
    class: :bang,
    reason: "display_unit/3's twin: raises the faults display_unit/3 answers, as Macaw.Draw.Error"
  },
  %{
    at: {Macaw.Draw.Quantity, :ticks!, 3},
    class: :bang,
    reason: "ticks/3's twin: raises the faults ticks/3 answers, as Macaw.Draw.Error"
  },
  %{
    at: {Macaw.Draw.Quantity, :formatter!, 3},
    class: :bang,
    reason: "formatter/3's twin: raises the faults formatter/3 answers, as Macaw.Draw.Error"
  },
  %{
    at: {Macaw.Draw.Quantity, :suffix!, 1},
    class: :bang,
    reason: "suffix/1's twin: raises the faults suffix/1 answers, as Macaw.Draw.Error"
  },
  %{
    at: {Macaw.Draw.Scale, :log!, 1},
    class: :bang,
    reason: "log/1's twin: raises the faults log/1 answers, as Macaw.Draw.Error"
  },
  %{
    at: {Macaw.Draw.Scale, :sequential!, 1},
    class: :bang,
    reason: "sequential/1's twin: raises the faults sequential/1 answers, as Macaw.Draw.Error"
  },
  %{
    at: {Macaw.Draw.Scale, :diverging!, 1},
    class: :bang,
    reason: "diverging/1's twin: raises the faults diverging/1 answers, as Macaw.Draw.Error"
  },
  %{
    at: {Macaw.Draw.Scale, :new!, 2},
    class: :bang,
    reason: "new/2's twin: raises the faults new/2 answers, as Macaw.Draw.Error"
  },
  %{
    at: {Macaw.Draw.Scale, :domain!, 2},
    class: :bang,
    reason: "domain/2's twin: raises the faults domain/2 answers, as Macaw.Draw.Error"
  },
  %{
    at: {Macaw.Draw.Scale, :range!, 2},
    class: :bang,
    reason: "range/2's twin: raises the faults range/2 answers, as Macaw.Draw.Error"
  },
  %{
    at: {Macaw.Draw.Scale, :padding!, 2},
    class: :bang,
    reason: "padding/2's twin: raises the faults padding/2 answers, as Macaw.Draw.Error"
  },
  %{
    at: {Macaw.Draw.Scale, :zone!, 2},
    class: :bang,
    reason: "zone/2's twin: raises the faults zone/2 answers, as Macaw.Draw.Error"
  },
  %{
    at: {Macaw.Draw.Scale.Band, :range!, 2},
    class: :bang,
    reason: "range/2's twin: raises the faults range/2 answers, as Macaw.Draw.Error"
  },
  %{
    at: {Macaw.Draw.Scale.Band, :padding!, 2},
    class: :bang,
    reason: "padding/2's twin: raises the faults padding/2 answers, as Macaw.Draw.Error"
  },
  %{
    at: {Macaw.Draw.Scale.Band, :padding_inner!, 2},
    class: :bang,
    reason:
      "padding_inner/2's twin: raises the faults padding_inner/2 answers, as Macaw.Draw.Error"
  },
  %{
    at: {Macaw.Draw.Scale.Band, :padding_outer!, 2},
    class: :bang,
    reason:
      "padding_outer/2's twin: raises the faults padding_outer/2 answers, as Macaw.Draw.Error"
  },
  %{
    at: {Macaw.Draw.Scale.Band, :align!, 2},
    class: :bang,
    reason: "align/2's twin: raises the faults align/2 answers, as Macaw.Draw.Error"
  },
  %{
    at: {Macaw.Draw.Scale.Color, :sequential!, 1},
    class: :bang,
    reason: "sequential/1's twin: raises the faults sequential/1 answers, as Macaw.Draw.Error"
  },
  %{
    at: {Macaw.Draw.Scale.Color, :diverging!, 1},
    class: :bang,
    reason: "diverging/1's twin: raises the faults diverging/1 answers, as Macaw.Draw.Error"
  },
  %{
    at: {Macaw.Draw.Scale.Color, :domain!, 2},
    class: :bang,
    reason: "domain/2's twin: raises the faults domain/2 answers, as Macaw.Draw.Error"
  },
  %{
    at: {Macaw.Draw.Scale.Color, :range!, 2},
    class: :bang,
    reason: "range/2's twin: raises the faults range/2 answers, as Macaw.Draw.Error"
  },
  %{
    at: {Macaw.Draw.Scale.Linear, :domain!, 2},
    class: :bang,
    reason: "domain/2's twin: raises the faults domain/2 answers, as Macaw.Draw.Error"
  },
  %{
    at: {Macaw.Draw.Scale.Linear, :range!, 2},
    class: :bang,
    reason: "range/2's twin: raises the faults range/2 answers, as Macaw.Draw.Error"
  },
  %{
    at: {Macaw.Draw.Scale.Log, :new!, 1},
    class: :bang,
    reason: "new/1's twin: raises the faults new/1 answers, as Macaw.Draw.Error"
  },
  %{
    at: {Macaw.Draw.Scale.Log, :domain!, 2},
    class: :bang,
    reason: "domain/2's twin: raises the faults domain/2 answers, as Macaw.Draw.Error"
  },
  %{
    at: {Macaw.Draw.Scale.Log, :range!, 2},
    class: :bang,
    reason: "range/2's twin: raises the faults range/2 answers, as Macaw.Draw.Error"
  },
  %{
    at: {Macaw.Draw.Scale.Power, :domain!, 2},
    class: :bang,
    reason: "domain/2's twin: raises the faults domain/2 answers, as Macaw.Draw.Error"
  },
  %{
    at: {Macaw.Draw.Scale.Power, :range!, 2},
    class: :bang,
    reason: "range/2's twin: raises the faults range/2 answers, as Macaw.Draw.Error"
  },
  %{
    at: {Macaw.Draw.Scale.Quantile, :domain!, 2},
    class: :bang,
    reason: "domain/2's twin: raises the faults domain/2 answers, as Macaw.Draw.Error"
  },
  %{
    at: {Macaw.Draw.Scale.Quantize, :domain!, 2},
    class: :bang,
    reason: "domain/2's twin: raises the faults domain/2 answers, as Macaw.Draw.Error"
  },
  %{
    at: {Macaw.Draw.Scale.Radial, :domain!, 2},
    class: :bang,
    reason: "domain/2's twin: raises the faults domain/2 answers, as Macaw.Draw.Error"
  },
  %{
    at: {Macaw.Draw.Scale.Radial, :range!, 2},
    class: :bang,
    reason: "range/2's twin: raises the faults range/2 answers, as Macaw.Draw.Error"
  },
  %{
    at: {Macaw.Draw.Scale.Symlog, :domain!, 2},
    class: :bang,
    reason: "domain/2's twin: raises the faults domain/2 answers, as Macaw.Draw.Error"
  },
  %{
    at: {Macaw.Draw.Scale.Symlog, :range!, 2},
    class: :bang,
    reason: "range/2's twin: raises the faults range/2 answers, as Macaw.Draw.Error"
  },
  %{
    at: {Macaw.Draw.Scale.Symlog, :constant!, 2},
    class: :bang,
    reason: "constant/2's twin: raises the faults constant/2 answers, as Macaw.Draw.Error"
  },
  %{
    at: {Macaw.Draw.Scale.Threshold, :domain!, 2},
    class: :bang,
    reason: "domain/2's twin: raises the faults domain/2 answers, as Macaw.Draw.Error"
  },
  %{
    at: {Macaw.Draw.Scale.Threshold, :copy_with_domain!, 3},
    class: :bang,
    reason:
      "copy_with_domain/3's twin: raises the faults copy_with_domain/3 answers, as Macaw.Draw.Error"
  },
  %{
    at: {Macaw.Draw.Scale.Time, :domain!, 2},
    class: :bang,
    reason: "domain/2's twin: raises the faults domain/2 answers, as Macaw.Draw.Error"
  },
  %{
    at: {Macaw.Draw.Scale.Time, :range!, 2},
    class: :bang,
    reason: "range/2's twin: raises the faults range/2 answers, as Macaw.Draw.Error"
  },
  %{
    at: {Macaw.Draw.Scale.Time, :zone!, 2},
    class: :bang,
    reason: "zone/2's twin: raises the faults zone/2 answers, as Macaw.Draw.Error"
  },
  %{
    at: {Macaw.Draw.Shape.Line, :curve!, 3},
    class: :bang,
    reason: "curve/3's twin: raises the faults curve/3 answers, as Macaw.Draw.Error"
  },
  %{
    at: {Macaw.Draw.Shape.Area, :curve!, 3},
    class: :bang,
    reason: "curve/3's twin: raises the faults curve/3 answers, as Macaw.Draw.Error"
  },
  %{
    at: {Macaw.Draw.Shape.PercentileBand, :curve!, 3},
    class: :bang,
    reason: "curve/3's twin: raises the faults curve/3 answers, as Macaw.Draw.Error"
  },
  %{
    at: {Macaw.Draw.Shape.Symbol, :type!, 2},
    class: :bang,
    reason: "type/2's twin: raises the faults type/2 answers, as Macaw.Draw.Error"
  },
  %{
    at: {Macaw.Draw.Shape.Needle, :cap!, 2},
    class: :bang,
    reason: "cap/2's twin: raises the faults cap/2 answers, as Macaw.Draw.Error"
  },
  %{
    at: {Macaw.Draw.Interpolate, :number!, 2},
    class: :bang,
    reason: "number/2's twin: raises the faults number/2 answers, as Macaw.Draw.Error"
  },
  %{
    at: {Macaw.Draw.Interpolate, :round!, 2},
    class: :bang,
    reason: "round/2's twin: raises the faults round/2 answers, as Macaw.Draw.Error"
  },
  %{
    at: {Macaw.Draw.Interpolate, :discrete!, 1},
    class: :bang,
    reason: "discrete/1's twin: raises the faults discrete/1 answers, as Macaw.Draw.Error"
  },
  %{
    at: {Macaw.Draw.Interpolate, :rgb!, 2},
    class: :bang,
    reason: "rgb/2's twin: raises the faults rgb/2 answers, as Macaw.Draw.Error"
  },
  %{
    at: {Macaw.Draw.Interpolate, :hsl!, 2},
    class: :bang,
    reason: "hsl/2's twin: raises the faults hsl/2 answers, as Macaw.Draw.Error"
  },
  %{
    at: {Macaw.Draw.Interpolate, :hsl_long!, 2},
    class: :bang,
    reason: "hsl_long/2's twin: raises the faults hsl_long/2 answers, as Macaw.Draw.Error"
  },
  %{
    at: {Macaw.Draw.Interpolate, :array!, 2},
    class: :bang,
    reason: "array/2's twin: raises the faults array/2 answers, as Macaw.Draw.Error"
  },
  %{
    at: {Macaw.Draw.Interpolate, :datetime!, 2},
    class: :bang,
    reason: "datetime/2's twin: raises the faults datetime/2 answers, as Macaw.Draw.Error"
  },
  %{
    at: {Macaw.Draw.Interpolate, :date!, 2},
    class: :bang,
    reason: "date/2's twin: raises the faults date/2 answers, as Macaw.Draw.Error"
  },
  %{
    at: {Macaw.Draw.Interpolate, :string!, 2},
    class: :bang,
    reason: "string/2's twin: raises the faults string/2 answers, as Macaw.Draw.Error"
  },
  %{
    at: {Macaw.Draw.Interpolate, :transform!, 2},
    class: :bang,
    reason: "transform/2's twin: raises the faults transform/2 answers, as Macaw.Draw.Error"
  },
  %{
    at: {Macaw.Draw.Interpolate, :basis!, 1},
    class: :bang,
    reason: "basis/1's twin: raises the faults basis/1 answers, as Macaw.Draw.Error"
  },
  %{
    at: {Macaw.Draw.Interpolate, :zoom!, 2},
    class: :bang,
    reason: "zoom/2's twin: raises the faults zoom/2 answers, as Macaw.Draw.Error"
  },
  %{
    at: {Macaw.Draw.Units, :to_px!, 1},
    class: :bang,
    reason: "to_px/1's twin: raises the faults to_px/1 answers, as Macaw.Draw.Error"
  },
  %{
    at: {Macaw.Draw.Units, :convert!, 3},
    class: :bang,
    reason: "convert/3's twin: raises the faults convert/3 answers, as Macaw.Draw.Error"
  },
  %{
    at: {Macaw.Draw.Units, :resolve!, 2},
    class: :bang,
    reason: "resolve/2's twin: raises the faults resolve/2 answers, as Macaw.Draw.Error"
  },
  %{
    at: {Macaw.Draw.Units, :to_meters!, 2},
    class: :bang,
    reason: "to_meters/2's twin: raises the faults to_meters/2 answers, as Macaw.Draw.Error"
  },
  %{
    at: {Macaw.Draw.Units, :convert_length!, 3},
    class: :bang,
    reason:
      "convert_length/3's twin: raises the faults convert_length/3 answers, as Macaw.Draw.Error"
  },
  %{
    at: {Macaw.Draw.Generators, :defgenerator, 2},
    class: :compile,
    reason:
      "a defgenerator head without the context parameter is the host's bad code, refused while it compiles (spec/07 §25.2)"
  },
  %{
    at: {Macaw.Draw.Render.Raster, :run, 5},
    class: :invariant,
    reason:
      "the render's own process ended with a defect: its exit reaches the caller as a crash, never a hang (spec/10 §9.5)"
  },
  %{
    at: {Macaw.Draw.Render.Raster, :collect, 4},
    class: :invariant,
    reason:
      "the caller died: the render's process, linked and trapping exits, ends with it and its port closes (spec/10 §9.5)"
  }
]
