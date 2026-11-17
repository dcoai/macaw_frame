defmodule Macaw.Draw.Render.Binary do
  @moduledoc """
  The binary canvas encoder (spec/10 §4.2–§4.6), copied from visualize's
  `Visualize.Backend.CanvasBinary`, `.Opcodes` and `.PathEncoder`: a scene packed into a
  compact little-endian stream of records the `FrameBinary` hook replays (spec/10 §7.9).

  **The stream** is a concatenation of records, each beginning with a one-byte opcode
  that fixes its layout, so a stream is self-delimiting and two streams concatenated are
  one stream. Multi-byte integers are little-endian unsigned; coordinates little-endian
  IEEE-754, f64 unless a record says f32; color components single bytes.

  | Opcode | Byte | Version | Record |
  |---|---|---|---|
  | `version` | `0x00` | 2 | the version of the records after it |
  | `path` | `0x01` | 1 | polyline, f64 |
  | `path_cubic` | `0x02` | 1 | command stream, f64 |
  | `circles` | `0x03` | 1 | circle list |
  | `rects` | `0x04` | 1 | rectangle list |
  | `path32` | `0x05` | 1 | polyline, f32 |
  | `path_cubic32` | `0x06` | 1 | command stream, f32 |
  | `cubic_run` | `0x07` | 1 | a start point and a run of cubics, f32 |
  | `style` | `0x10` | 1 | fill, stroke, width, alpha |
  | `transform` | `0x20` | 1 | a transform |
  | `save` | `0x30` | 1 | `ctx.save()` |
  | `restore` | `0x31` | 1 | `ctx.restore()` |
  | `fill` | `0x40` | 1 | fill the current path |
  | `stroke` | `0x41` | 1 | stroke the current path |
  | `paint` | `0x50` | 2 | a paint defined for the stream |
  | `box` | `0x51` | 2 | the box the next draw's paint is built over |
  | `effect` | `0x52` | 2 | a shadow or a blur |
  | `motion` | `0x53` | 2 | a motion span begins |
  | `motion_end` | `0x54` | 2 | the span ends |
  | `paint_state` | `0x55` | 3; 5 for the dash offset | a paint's own alpha, cap, join, dash and the dash's offset |
  | `clip` | `0x56` | 4 | the current path becomes the clip |
  | `blend` | `0x57` | 4 | the compositing operation |
  | `incremental` | `0x60` | — | the incremental record, enclosing streams |
  | `clearing` | `0x61` | — | the clearing incremental record |

  `opcodes/0` answers this table. **Versions** (visualize D-175, D-180, D-208, D-325): a
  stream of version 1 records alone has no `version` record; one using any later record
  begins with `0x00 v`, `v` the highest it uses: `5` for a dash offset, else `4` for a
  clip or a blend, else `3` for a paint state, else `2` for a paint, an effect or a
  motion span. Each distinct paint is written once after the `version` record, indexed
  from `0` in first-use order.

  **Encoding the scene** (§4.4): a `:path`, `:circle` or `:rect` writes its transform, its
  style, its geometry record and its draws (`fill` where it `fills?/2`, `stroke` where it
  `strokes?/2`), scoped by `save`/`restore` when it writes a transform or a style
  (visualize D-179); a `:line` the path `M L` and only a stroke; `:polyline`, `:polygon`
  the path of their points; `:ellipse` four cubic quarter-arcs with κ = 0.5522847; a
  `:group` `save`, transform, style, children, `restore`; the root its children; a
  clipped node `save`, its transform, the shape's geometry, `clip`, its records without
  its transform, `restore`. **Text, images, titles, descriptions and definitions write
  nothing** (§4.6): a binary layer's text is the Frame's text layer, its tiles the
  backdrop. A node's alpha is its composed opacity (§2.3, D-304). A color term is written
  from its channels; text is parsed by `Macaw.Layers.Color.parse/1`, one it cannot read
  and `:current_color` opaque black.

  **Path forms and precision** (§4.5): after `expand_smooth/1`, one `M` then `L`s is
  `path32` (`:f32`) or `path` (`:f64`); one `M` then `C`s `cubic_run` (`:f32`) or
  `path_cubic` (`:f64`); anything else `path_cubic32` or `path_cubic`. `precision:` is
  `:f32` by default, since the coordinates are pixels, and governs path records alone.
  **No tensor library**: every record is written by the binary constructor; a value beyond f32's
  range is written at its bound, which `:f64` holds exactly. The SVG builder's elements
  are `Macaw.Draw.Render.Binary.SVG`'s (§4.7); the reference decoder is
  `Macaw.Draw.Render.Binary.Decoder` (§4.8).

  | Function | Option | Default | Meaning |
  |---|---|---|---|
  | every encoder | `:precision` | `:f32` | the path records' coordinate width |
  | the target's callbacks | `:style` | `%{}` | the style a path alone is drawn in |
  """

  @behaviour Macaw.Draw.Render.Target

  import Bitwise

  alias Macaw.Draw.IR.{Element, Motion, Path, Transform}
  alias Macaw.Draw.IR.Paint, as: IRPaint
  alias Macaw.Draw.Render.{Canvas, Paint, SVG}
  alias Macaw.Draw.Scale.Check

  @typedoc "The coordinate width of the path records."
  @type precision :: :f32 | :f64

  @typedoc "A refusal: faults with their paths."
  @type error :: {:error, [Macaw.Layers.Fault.t()]}

  @opcodes [
    %{name: :version, byte: 0x00, version: 2, record: "the version of the records after it"},
    %{name: :path, byte: 0x01, version: 1, record: "polyline, f64"},
    %{name: :path_cubic, byte: 0x02, version: 1, record: "command stream, f64"},
    %{name: :circles, byte: 0x03, version: 1, record: "circle list"},
    %{name: :rects, byte: 0x04, version: 1, record: "rectangle list"},
    %{name: :path32, byte: 0x05, version: 1, record: "polyline, f32"},
    %{name: :path_cubic32, byte: 0x06, version: 1, record: "command stream, f32"},
    %{name: :cubic_run, byte: 0x07, version: 1, record: "a start point and a run of cubics, f32"},
    %{name: :style, byte: 0x10, version: 1, record: "fill, stroke, width, alpha"},
    %{name: :transform, byte: 0x20, version: 1, record: "a transform"},
    %{name: :save, byte: 0x30, version: 1, record: "ctx.save()"},
    %{name: :restore, byte: 0x31, version: 1, record: "ctx.restore()"},
    %{name: :fill, byte: 0x40, version: 1, record: "fill the current path"},
    %{name: :stroke, byte: 0x41, version: 1, record: "stroke the current path"},
    %{name: :paint, byte: 0x50, version: 2, record: "a paint defined for the stream"},
    %{name: :box, byte: 0x51, version: 2, record: "the box the next draw's paint is built over"},
    %{name: :effect, byte: 0x52, version: 2, record: "a shadow or a blur"},
    %{name: :motion, byte: 0x53, version: 2, record: "a motion span begins"},
    %{name: :motion_end, byte: 0x54, version: 2, record: "the span ends"},
    %{
      name: :paint_state,
      byte: 0x55,
      version: 3,
      record: "a paint's own alpha, cap, join, dash and the dash's offset"
    },
    %{name: :clip, byte: 0x56, version: 4, record: "the current path becomes the clip"},
    %{name: :blend, byte: 0x57, version: 4, record: "the compositing operation"},
    %{
      name: :incremental,
      byte: 0x60,
      version: nil,
      record: "the incremental record, enclosing streams"
    },
    %{name: :clearing, byte: 0x61, version: nil, record: "the clearing incremental record"}
  ]

  @op Map.new(@opcodes, &{&1.name, &1.byte})

  @blends %{
    multiply: 0x01,
    screen: 0x02,
    overlay: 0x03,
    darken: 0x04,
    lighten: 0x05,
    color_dodge: 0x06,
    color_burn: 0x07,
    hard_light: 0x08,
    soft_light: 0x09,
    difference: 0x0A,
    exclusion: 0x0B,
    hue: 0x0C,
    saturation: 0x0D,
    color: 0x0E,
    luminosity: 0x0F
  }

  @blend_words Map.new(@blends, fn {blend, mode} -> {Paint.blend_word(blend), mode} end)

  @caps %{butt: 0, round: 1, square: 2}
  @joins %{miter: 0, round: 1, bevel: 2}
  @kappa 0.5522847
  @f32_max 3.4028234663852886e38

  @doc """
  The opcode table of §4.2: each record's `name`, its `byte`, the `version` it needs
  (`nil` for the incremental records, which enclose streams) and what it is.

      iex> Enum.find(Macaw.Draw.Render.Binary.opcodes(), &(&1.name == :clip)).byte
      0x56
  """
  @spec opcodes() :: [
          %{name: atom(), byte: byte(), version: pos_integer() | nil, record: String.t()}
        ]
  def opcodes, do: @opcodes

  @doc false
  # An opcode's byte by its name.
  @spec op(atom()) :: byte()
  def op(name), do: Map.fetch!(@op, name)

  # -- the target --------------------------------------------------------------------------

  @doc "A path alone, drawn in the `:style` option's style: `{:ok, binary}` or its faults."
  @impl true
  @spec render_path(Path.t(), keyword()) :: {:ok, binary()} | error
  def render_path(%Path{} = path, opts) when is_list(opts) do
    style = Keyword.get(opts, :style, %{})

    if is_map(style),
      do: encode(%Element{type: :path, path: path, style: style}, Keyword.delete(opts, :style)),
      else: {:error, [{[], {:bad_option, :style, style}}]}
  end

  def render_path(path, opts),
    do: Check.types([{path, {:struct, Path, :path}}, {opts, :list}])

  @doc "A node and everything under it: `encode/2`."
  @impl true
  @spec render_node(Element.t(), keyword()) :: {:ok, binary()} | error
  def render_node(%Element{} = node, opts) when is_list(opts), do: encode(node, opts)

  def render_node(node, opts),
    do: Check.types([{node, {:struct, Element, :element}}, {opts, :list}])

  @doc "A list of nodes, one stream: the nodes as the children of one root."
  @impl true
  @spec render_scene([Element.t()], keyword()) :: {:ok, binary()} | error
  def render_scene(nodes, opts) when is_list(nodes) and is_list(opts) do
    faults =
      option_faults(opts) ++
        (nodes |> Enum.with_index() |> Enum.flat_map(fn {node, i} -> SVG.faults(node, [i]) end))

    case faults do
      [] -> {:ok, tree(%Element{type: :root, children: nodes}, precision(opts))}
      faults -> {:error, faults}
    end
  end

  def render_scene(nodes, opts), do: Check.types([{nodes, :list}, {opts, :list}])

  # -- encoding -----------------------------------------------------------------------------

  @doc """
  A scene's stream (§4.4), or a tree of the SVG builder's elements
  (`Macaw.Draw.Render.Binary.SVG`, §4.7). A scene is checked as the SVG renderer checks
  it, every fault at once; an option it does not take is `{:bad_option, key, value}`.

      iex> Macaw.Draw.Render.Binary.encode(Macaw.Draw.IR.Element.rect(0, 0, 1, 1), [])
      {:ok, <<0x04, 1::little-32, 0.0::little-float-64, 0.0::little-float-64, 1.0::little-float-64, 1.0::little-float-64>>}
  """
  @spec encode(Element.t() | Macaw.Draw.SVG.Element.t(), keyword()) :: {:ok, binary()} | error
  def encode(%Element{} = node, opts) when is_list(opts) do
    case option_faults(opts) ++ SVG.faults(node) do
      [] -> {:ok, tree(node, precision(opts))}
      faults -> {:error, faults}
    end
  end

  def encode(%Macaw.Draw.SVG.Element{} = element, opts) when is_list(opts) do
    case option_faults(opts) do
      [] -> {:ok, Macaw.Draw.Render.Binary.SVG.encode_tree(element, precision(opts))}
      faults -> {:error, faults}
    end
  end

  def encode(node, opts),
    do: Check.types([{node, {:struct, Element, :element}}, {opts, :list}])

  @doc """
  A path's record (§4.5) under the `:precision` option.

      iex> path = Macaw.Draw.IR.Path.from_commands([{:M, 0, 0}, {:L, 1, 2}])
      iex> Macaw.Draw.Render.Binary.encode_path(path, [])
      {:ok, <<0x05, 2::little-32, 0.0::little-float-32, 0.0::little-float-32, 1.0::little-float-32, 2.0::little-float-32>>}
  """
  @spec encode_path(Path.t(), keyword()) :: {:ok, binary()} | error
  def encode_path(%Path{commands: commands}, opts) when is_list(opts) do
    faults =
      option_faults(opts) ++
        if(is_list(commands),
          do: Path.bad_commands(commands),
          else: [{[], {:missing_attr, :commands}}]
        )

    case faults do
      [] -> {:ok, path_record(commands, precision(opts))}
      faults -> {:error, faults}
    end
  end

  def encode_path(path, opts),
    do: Check.types([{path, {:struct, Path, :path}}, {opts, :list}])

  @doc """
  A stream as padded standard Base64, the one place a stream is written as text
  (spec/10 §6): keyed segments and the incremental chain carry it in markup.

      iex> Macaw.Draw.Render.Binary.to_base64(<<0x30, 0x31>>)
      "MDE="
  """
  @spec to_base64(binary()) :: String.t() | error
  def to_base64(binary) when is_binary(binary), do: Base.encode64(binary)
  def to_base64(_binary), do: Check.bad(:binary)

  defp option_faults(opts) do
    for item <- opts, fault = option_fault(item), do: fault
  end

  defp option_fault({:precision, p}) when p in [:f32, :f64], do: nil
  defp option_fault({key, _value}) when key in [:style, :resolve, :format], do: nil
  defp option_fault({key, value}), do: {[], {:bad_option, key, value}}
  defp option_fault(other), do: {[], {:bad_option, :option, other}}

  defp precision(opts), do: Keyword.get(opts, :precision, :f32)

  # -- the tree -----------------------------------------------------------------------------

  @doc false
  # A checked tree's stream: its head, the version and paint records, then its body.
  @spec tree(Element.t(), precision()) :: binary()
  def tree(%Element{} = node, precision) do
    {head, ctx} = head(node, precision)
    IO.iodata_to_binary([head, node(node, ctx, %{})])
  end

  @doc false
  # A stream's head and the context its body is written in: the version record and one
  # paint record per distinct paint, empty for a version 1 stream.
  @spec head(Element.t(), precision()) :: {binary(), map()}
  def head(%Element{} = node, precision) do
    paints = node |> paints([]) |> Enum.reverse() |> Enum.uniq() |> Enum.with_index()

    head =
      case version(node, paints) do
        1 ->
          <<>>

        version ->
          IO.iodata_to_binary([<<op(:version), version>>, Enum.map(paints, &paint_record/1)])
      end

    {head, %{precision: precision, paints: Map.new(paints)}}
  end

  @doc false
  # One step of keyed segments (§6), as `Macaw.Draw.Render.Canvas.segment/2` cuts the
  # commands: the parts concatenate to the node's body.
  @spec segment(Element.t(), map(), map()) ::
          {:leaf, binary()} | {:node, binary(), binary(), [Element.t()], map()}
  def segment(%Element{attrs: %{"data-mw-id" => _}} = node, ctx, inherited),
    do: {:leaf, IO.iodata_to_binary(node(node, ctx, inherited))}

  def segment(%Element{clip: %{}} = node, ctx, inherited),
    do: {:leaf, IO.iodata_to_binary(node(node, ctx, inherited))}

  def segment(%Element{type: :group, children: children, style: style} = group, ctx, inherited) do
    open = IO.iodata_to_binary([<<op(:save)>>, transform(group.transform), style(style, ctx)])
    passed = Map.merge(inherited, style)
    {:node, open, <<op(:restore)>>, Canvas.composed(children, passed), passed}
  end

  def segment(%Element{type: :root, children: children}, _ctx, inherited),
    do: {:node, <<>>, <<>>, children, inherited}

  def segment(%Element{} = node, ctx, inherited),
    do: {:leaf, IO.iodata_to_binary(node(node, ctx, inherited))}

  defp node(%Element{attrs: %{"data-mw-id" => id} = attrs} = node, ctx, inherited) do
    bare = node(%{node | attrs: Map.delete(attrs, "data-mw-id")}, ctx, inherited)
    [motion(id, node, inherited), bare, <<op(:motion_end)>>]
  end

  defp node(%Element{clip: %{shape: shape, keep: keep}} = node, ctx, inherited) do
    [
      <<op(:save)>>,
      transform(node.transform),
      geometry(shape, ctx.precision),
      <<op(:clip), Map.fetch!(%{inside: 0x01, outside: 0x02}, keep)>>,
      node(%{node | clip: nil, transform: nil}, ctx, inherited),
      <<op(:restore)>>
    ]
  end

  defp node(%Element{type: :path, path: path} = node, ctx, inherited),
    do: leaf(node, path_record(path.commands, ctx.precision), ctx, inherited)

  defp node(%Element{type: :circle} = node, ctx, inherited),
    do: leaf(node, circle_record(node), ctx, inherited)

  defp node(%Element{type: :rect} = node, ctx, inherited),
    do: leaf(node, rect_record(node), ctx, inherited)

  defp node(%Element{type: type} = node, ctx, inherited)
       when type in [:line, :polyline, :polygon, :ellipse],
       do: leaf(node, path_record(as_path(node).commands, ctx.precision), ctx, inherited)

  defp node(%Element{type: :group, children: children, style: style} = group, ctx, inherited) do
    passed = Map.merge(inherited, style)

    [
      <<op(:save)>>,
      transform(group.transform),
      style(style, ctx),
      Enum.map(Canvas.composed(children, passed), &node(&1, ctx, passed)),
      <<op(:restore)>>
    ]
  end

  defp node(%Element{type: :root, children: children}, ctx, inherited),
    do: Enum.map(children, &node(&1, ctx, inherited))

  defp node(%Element{}, _ctx, _inherited), do: []

  defp leaf(%Element{style: style} = node, geometry, ctx, inherited) do
    setup = [transform(node.transform), style(style, ctx)]
    body = [geometry | draws(node, inherited)]

    case IO.iodata_length(setup) do
      0 -> body
      _n -> [<<op(:save)>>, setup, body, <<op(:restore)>>]
    end
  end

  # A span's arguments as JSON (§4.3.15): a node whose motion style does not read moves
  # nothing, its span written anyway.
  defp motion(id, node, inherited) do
    span =
      case Motion.span(id, node, Map.merge(inherited, node.style)) do
        [_ | _] = span -> span
        {:error, _faults} -> [id, box(node), []]
      end

    json = Motion.json(span)

    json =
      if byte_size(json) > 0xFFFF,
        do: Motion.json([binary_part(id, 0, 1024), nil, []]),
        else: json

    [<<op(:motion), byte_size(json)::little-16>>, json]
  end

  defp box(node) do
    case IRPaint.bounds(node) do
      {x, y, w, h} -> [x, y, w, h]
      _none -> nil
    end
  end

  # The draws of a leaf under its effective style (D-320): a `box` where a drawn paint
  # needs one, `fill` where it fills, `stroke` where it strokes.
  defp draws(node, inherited) do
    style = Map.merge(inherited, node.style)
    fill = Element.fills?(node, inherited)
    stroke = Element.strokes?(node, inherited)

    box =
      if (fill and is_struct(style[:fill], IRPaint)) or
           (stroke and is_struct(style[:stroke], IRPaint)),
         do: [box_record(IRPaint.bounds(node))],
         else: []

    box ++ if(fill, do: [<<op(:fill)>>], else: []) ++ if(stroke, do: [<<op(:stroke)>>], else: [])
  end

  @doc false
  # The `box` record (§4.3.13) of a node's tight box, a box of none for a node without one.
  @spec box_record(term()) :: binary()
  def box_record({x, y, w, h}), do: <<op(:box)>> <> f32s([x, y, w, h])
  def box_record(_none), do: box_record({0, 0, 0, 0})

  # -- geometry -----------------------------------------------------------------------------

  @doc false
  # The path record of absolute or relative commands (§4.5).
  @spec path_record([Path.command()], precision()) :: binary()
  def path_record(commands, precision) do
    if polyline?(commands) do
      points =
        for {_, x, y} <- commands,
            into: <<>>,
            do: <<x * 1.0::little-float-64, y * 1.0::little-float-64>>

      points_record(points, precision)
    else
      %Path{commands: expanded} = Path.expand_smooth(%Path{commands: commands})

      if precision == :f32 and cubic_run?(expanded),
        do: cubic_run(hd(expanded), tl(expanded)),
        else: cubic_path(expanded, precision)
    end
  end

  @doc false
  # A polyline record from a binary of interleaved little-endian f64 points, `x y x y …`,
  # as a column of pixel positions holds them: the points never become terms. An odd
  # trailing value is left out.
  @spec points_record(binary(), precision()) :: binary()
  def points_record(points, :f64) when is_binary(points) do
    count = div(byte_size(points), 16)
    <<op(:path), count::little-32, binary_part(points, 0, count * 16)::binary>>
  end

  def points_record(points, :f32) when is_binary(points) do
    count = div(byte_size(points), 16)

    coords =
      for <<v::little-float-64 <- binary_part(points, 0, count * 16)>>, into: <<>>, do: f32(v)

    <<op(:path32), count::little-32, coords::binary>>
  end

  defp polyline?([{:M, _, _} | rest]), do: Enum.all?(rest, &match?({:L, _, _}, &1))
  defp polyline?(_commands), do: false

  defp cubic_run?([{:M, _, _}, _ | _] = run),
    do: Enum.all?(tl(run), &match?({:C, _, _, _, _, _, _}, &1))

  defp cubic_run?(_commands), do: false

  defp cubic_run({:M, x0, y0}, curves) do
    data = for {:C, x1, y1, x2, y2, x, y} <- curves, into: <<>>, do: f32s([x1, y1, x2, y2, x, y])
    <<op(:cubic_run), length(curves)::little-32>> <> f32s([x0, y0]) <> data
  end

  defp cubic_path(commands, precision) do
    data = for command <- commands, into: <<>>, do: sub(command, precision)
    opcode = if precision == :f32, do: op(:path_cubic32), else: op(:path_cubic)
    <<opcode, length(commands)::little-32, data::binary>>
  end

  @subs %{M: 0x01, L: 0x02, C: 0x03, Q: 0x04, A: 0x06, a: 0x07, H: 0x08, V: 0x09}
        |> Map.merge(%{h: 0x0A, v: 0x0B, m: 0x0C, l: 0x0D, c: 0x0E, q: 0x0F})

  defp sub(:Z, _precision), do: <<0x05>>
  defp sub(:z, _precision), do: <<0x05>>

  defp sub({arc, rx, ry, rot, large, sweep, x, y}, p) when arc in [:A, :a],
    do:
      <<Map.fetch!(@subs, arc)>> <>
        num([rx, ry, rot], p) <>
        <<flag(large)::little-32, flag(sweep)::little-32>> <> num([x, y], p)

  defp sub(command, p) when is_tuple(command) do
    [name | args] = Tuple.to_list(command)
    <<Map.fetch!(@subs, name)>> <> num(args, p)
  end

  defp flag(n) when n in [0, 1], do: n
  defp flag(true), do: 1
  defp flag(_other), do: 0

  defp num(values, :f32), do: f32s(values)
  defp num(values, :f64), do: for(v <- values, into: <<>>, do: <<v * 1.0::little-float-64>>)

  @doc false
  # Numbers as f32s, each the nearest f32, one beyond f32's range at its bound.
  @spec f32s([number()]) :: binary()
  def f32s(values), do: for(v <- values, into: <<>>, do: f32(v))

  defp f32(v) when v > @f32_max, do: <<@f32_max::little-float-32>>
  defp f32(v) when v < -@f32_max, do: <<-@f32_max::little-float-32>>
  defp f32(v), do: <<v * 1.0::little-float-32>>

  defp circle_record(%Element{attrs: %{cx: cx, cy: cy, r: r}}),
    do:
      <<op(:circles), 1::little-32, cx * 1.0::little-float-64, cy * 1.0::little-float-64,
        r * 1.0::little-float-64>>

  defp rect_record(%Element{attrs: %{x: x, y: y, width: w, height: h}}),
    do:
      <<op(:rects), 1::little-32, x * 1.0::little-float-64, y * 1.0::little-float-64,
        w * 1.0::little-float-64, h * 1.0::little-float-64>>

  defp geometry(%Element{type: :path, path: path}, precision),
    do: path_record(path.commands, precision)

  defp geometry(%Element{type: :rect} = shape, _precision), do: rect_record(shape)
  defp geometry(%Element{type: :circle} = shape, _precision), do: circle_record(shape)

  defp geometry(%Element{} = shape, precision),
    do: path_record(as_path(shape).commands, precision)

  defp as_path(%Element{type: :line, attrs: %{x1: x1, y1: y1, x2: x2, y2: y2}}),
    do: Path.from_commands([{:M, x1, y1}, {:L, x2, y2}])

  defp as_path(%Element{type: :polyline, attrs: %{points: points}}), do: polyline(points, [])
  defp as_path(%Element{type: :polygon, attrs: %{points: points}}), do: polyline(points, [:Z])

  defp as_path(%Element{type: :ellipse, attrs: %{cx: cx, cy: cy, rx: rx, ry: ry}}),
    do: ellipse_path(cx, cy, rx, ry)

  defp as_path(_node), do: Path.from_commands([])

  @doc false
  # An ellipse as four cubic quarter-arcs with κ = 0.5522847, closed (§4.4).
  @spec ellipse_path(number(), number(), number(), number()) :: Path.t()
  def ellipse_path(cx, cy, rx, ry) do
    {kx, ky} = {rx * @kappa, ry * @kappa}

    Path.from_commands([
      {:M, cx + rx, cy},
      {:C, cx + rx, cy + ky, cx + kx, cy + ry, cx, cy + ry},
      {:C, cx - kx, cy + ry, cx - rx, cy + ky, cx - rx, cy},
      {:C, cx - rx, cy - ky, cx - kx, cy - ry, cx, cy - ry},
      {:C, cx + kx, cy - ry, cx + rx, cy - ky, cx + rx, cy},
      :Z
    ])
  end

  defp polyline([{x, y} | rest], close),
    do: Path.from_commands([{:M, x, y} | for({px, py} <- rest, do: {:L, px, py})] ++ close)

  defp polyline(text, close) when is_binary(text) do
    numbers = text |> String.split(~r/[\s,]+/, trim: true) |> Enum.map(&Float.parse/1)

    if Enum.all?(numbers, &match?({_n, ""}, &1)),
      do:
        numbers
        |> Enum.map(&elem(&1, 0))
        |> Enum.chunk_every(2, 2, :discard)
        |> Enum.map(&List.to_tuple/1)
        |> polyline(close),
      else: Path.from_commands([])
  end

  defp polyline(_none, _close), do: Path.from_commands([])

  # -- transforms and style -----------------------------------------------------------------

  @doc false
  # A transform record (§4.3.6), nothing for none.
  @spec transform(Transform.t() | nil) :: binary()
  def transform(nil), do: <<>>
  def transform(%Transform{operations: []}), do: <<>>

  def transform(%Transform{operations: [{:translate, x, y}]}),
    do: <<op(:transform), 0x01, x * 1.0::little-float-64, y * 1.0::little-float-64>>

  def transform(%Transform{operations: [{:translate, x, y}, {:scale, sx, sy}]}),
    do:
      <<op(:transform), 0x03, x * 1.0::little-float-64, y * 1.0::little-float-64,
        sx * 1.0::little-float-64, sy * 1.0::little-float-64>>

  def transform(%Transform{} = transform) do
    {a, b, c, d, e, f} = Transform.to_matrix(transform)

    <<op(:transform), 0xFF>> <>
      for(v <- [a, b, c, d, e, f], into: <<>>, do: <<v * 1.0::little-float-64>>)
  end

  @doc false
  # A style's records: the style record, then its effect, paint state and blend, each
  # where the style sets it; nothing for an empty style.
  @spec style(map(), map()) :: binary()
  def style(style, _ctx) when map_size(style) == 0, do: <<>>

  def style(style, ctx) do
    fields = [
      {0x01, color(style[:fill])},
      {0x02, color(style[:stroke])},
      {width_bit(style), if(is_number(style[:stroke_width]), do: f32(style[:stroke_width]))},
      {0x08, if(is_number(style[:opacity]), do: f32(style[:opacity]))},
      {0x20, paint_index(style[:fill], ctx)},
      {0x40, paint_index(style[:stroke], ctx)}
    ]

    set = for {bit, bytes} <- fields, is_binary(bytes), do: {bit, bytes}
    flags = Enum.reduce(set, 0, fn {bit, _}, acc -> acc ||| bit end)

    IO.iodata_to_binary([
      <<op(:style), flags>>,
      Enum.map(set, &elem(&1, 1)),
      effect(style),
      paint_state(style),
      blend(style[:blend])
    ])
  end

  defp width_bit(%{vector_effect: :non_scaling_stroke}), do: 0x14
  defp width_bit(_style), do: 0x04

  defp color(nil), do: nil
  defp color(:none), do: nil
  defp color(%IRPaint{}), do: nil

  defp color(color) do
    {r, g, b, a} = Paint.rgba(color)
    <<r, g, b, a>>
  end

  defp paint_index(%IRPaint{} = paint, %{paints: paints}),
    do: <<Map.fetch!(paints, paint)::little-16>>

  defp paint_index(_color, _ctx), do: nil

  defp effect(%{effect: :shadow} = style) do
    r = style[:effect_radius] || 3

    [dx, dy] =
      case style[:effect_offset] do
        [dx, dy] when is_number(dx) and is_number(dy) -> [dx, dy]
        _none -> [r / 2, r / 2]
      end

    {cr, cg, cb, ca} = if c = style[:effect_color], do: Paint.rgba(c), else: {0, 0, 0, 89}
    <<op(:effect), 0x01>> <> f32s([r, dx, dy]) <> <<cr, cg, cb, ca>>
  end

  defp effect(%{effect: :blur} = style),
    do: <<op(:effect), 0x02>> <> f32s([style[:effect_radius] || 3])

  defp effect(_style), do: <<>>

  defp blend(blend) do
    case blend_mode(blend) do
      nil -> <<>>
      mode -> <<op(:blend), mode>>
    end
  end

  @doc false
  # A blend's mode byte (§4.3.19), by its atom or its CSS word; `nil` for `:normal` and
  # anything else.
  @spec blend_mode(term()) :: 1..15 | nil
  def blend_mode(blend) when is_atom(blend), do: Map.get(@blends, blend)

  def blend_mode(word) when is_binary(word),
    do: Map.get(@blend_words, String.downcase(String.trim(word)))

  def blend_mode(_other), do: nil

  @doc false
  # The `paint_state` record (§4.3.17) of a style, empty when it sets none of the six.
  @spec paint_state(map()) :: binary()
  def paint_state(style) do
    fields = [
      {0x01, if(is_number(style[:fill_opacity]), do: f32(style[:fill_opacity]))},
      {0x02, if(is_number(style[:stroke_opacity]), do: f32(style[:stroke_opacity]))},
      {0x04,
       with(c when is_integer(c) <- Map.get(@caps, atom(style[:stroke_linecap])), do: <<c>>)},
      {0x08,
       with(j when is_integer(j) <- Map.get(@joins, atom(style[:stroke_linejoin])), do: <<j>>)},
      {0x10, dash(Paint.dash(style[:stroke_dasharray]))},
      {0x20,
       with(o when is_number(o) <- Paint.dash_offset(style[:stroke_dashoffset]), do: f32(o))}
    ]

    case for {bit, bytes} <- fields, is_binary(bytes), do: {bit, bytes} do
      [] ->
        <<>>

      set ->
        flags = Enum.reduce(set, 0, fn {bit, _}, acc -> acc ||| bit end)
        IO.iodata_to_binary([<<op(:paint_state), flags>> | Enum.map(set, &elem(&1, 1))])
    end
  end

  @spellings Map.new(Map.keys(@caps) ++ Map.keys(@joins), &{Atom.to_string(&1), &1})

  defp atom(name) when is_atom(name), do: name
  defp atom(name) when is_binary(name), do: Map.get(@spellings, name)
  defp atom(_other), do: nil

  defp dash(pattern) when is_list(pattern) and length(pattern) < 256,
    do: <<length(pattern)>> <> f32s(pattern)

  defp dash(_absent), do: nil

  # -- versions and paints ------------------------------------------------------------------

  defp version(node, paints) do
    {dash_offset, clip_blend, state, other} = scan(node, {false, false, false, false})

    cond do
      dash_offset -> 5
      clip_blend -> 4
      state -> 3
      paints != [] or other -> 2
      true -> 1
    end
  end

  defp scan(%Element{style: style, children: children, clip: clip, attrs: attrs}, {o, c, s, e}) do
    acc = {
      o or Paint.dash_offset(style[:stroke_dashoffset]) != nil,
      c or clip != nil or blend_mode(style[:blend]) != nil,
      s or paint_state(style) != <<>>,
      e or style[:effect] in [:shadow, :blur] or
        (is_map(attrs) and Map.has_key?(attrs, "data-mw-id"))
    }

    Enum.reduce(children, acc, &scan/2)
  end

  defp scan(_other, acc), do: acc

  defp paints(%Element{style: style, children: children}, acc) do
    own = Enum.filter([style[:fill], style[:stroke]], &is_struct(&1, IRPaint))
    Enum.reduce(children, Enum.reverse(own) ++ acc, &paints/2)
  end

  defp paints(_other, acc), do: acc

  @doc false
  # A paint's record (§4.3.12): a gradient's geometry in box units and its stops, a hatch's
  # pattern, angle, spacing, width, color and background.
  @spec paint_record({IRPaint.t(), non_neg_integer()}) :: binary()
  def paint_record({%IRPaint{type: :hatch, geometry: g} = paint, index}) do
    pattern = Map.get(%{lines: 0x01, crosshatch: 0x02, dots: 0x03}, atom_pattern(g.pattern), 0x01)
    {r, gr, b, a} = Paint.rgba(paint.color)
    {br, bg, bb, ba} = if paint.background, do: Paint.rgba(paint.background), else: {0, 0, 0, 0}

    <<op(:paint), index::little-16, 0x03, pattern>> <>
      f32s([g.angle, g.spacing, g.width]) <> <<r, gr, b, a, br, bg, bb, ba>>
  end

  def paint_record({%IRPaint{type: type, geometry: g} = paint, index}) do
    {kind, geometry} =
      case type do
        :linear -> {0x01, [g.x1, g.y1, g.x2, g.y2]}
        :radial -> {0x02, [g.cx, g.cy, g.r]}
      end

    stops = Enum.take(paint.stops, 255)

    IO.iodata_to_binary([
      <<op(:paint), index::little-16, kind>>,
      f32s(geometry),
      <<length(stops)>>,
      for {at, color, opacity} <- stops do
        {r, gr, b, a} = Paint.rgba(color, opacity)
        f32(at) <> <<r, gr, b, a>>
      end
    ])
  end

  defp atom_pattern(p) when is_atom(p), do: p
  defp atom_pattern("crosshatch"), do: :crosshatch
  defp atom_pattern("dots"), do: :dots
  defp atom_pattern(_other), do: :lines
end
