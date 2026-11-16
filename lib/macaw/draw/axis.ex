defmodule Macaw.Draw.Axis do
  @moduledoc """
  A reference axis as scene elements: its domain line, tick marks and labels (spec/06
  §17), d3-axis's geometry (visualize `Visualize.Axis`, D-23, D-55, D-56).

      {:ok, scale} = Macaw.Draw.Scale.new(:linear, domain: [0, 100], range: [0, 200])
      {:ok, axis} = Macaw.Draw.Axis.bottom(scale)
      {:ok, svg} = axis |> Macaw.Draw.Axis.ticks(5) |> Macaw.Draw.Axis.render()

  An axis takes only a position scale: a continuous one, a `Band`, or an `Ordinal` whose
  range is all numbers; any other is `{:not_positional, kind}`. Its colors and font are the
  theme's slots `"axis"`, `"text"`, `"font_size"` and `"font_family"`, written as CSS
  references (`var(--mw-axis, #666666)`) or, with `resolve: :literal`, as plain values;
  nothing is `currentColor`, and the group is `aria-hidden`. An axis built by hand is d3's:
  ten ticks and the default label. Every setter answers the struct, and an argument of the
  wrong type its fault.
  """

  alias Macaw.Data.Format, as: DataFormat
  alias Macaw.Draw.{Format, Scale, Ticks}
  alias Macaw.Draw.IR.{Element, Path, Transform}
  alias Macaw.Draw.Scale.{Band, Check, Linear, Log, Ordinal, Power, Radial, Symlog, Time}
  alias Macaw.Layers.Theme

  defstruct scale: nil,
            orient: :bottom,
            ticks: nil,
            tick_values: nil,
            tick_format: nil,
            tick_size_inner: 6,
            tick_size_outer: 6,
            tick_padding: 3,
            offset: 0,
            theme: nil

  @typedoc "An axis's side."
  @type orient :: :top | :right | :bottom | :left

  @typedoc "How a tick value becomes its label."
  @type tick_format ::
          Format.t()
          | DataFormat.t()
          | DataFormat.Time.t()
          | DataFormat.Measure.t()
          | (term() -> String.t())
          | nil

  @type t :: %__MODULE__{
          scale: struct() | nil,
          orient: orient(),
          ticks: number() | nil,
          tick_values: [term()] | nil,
          tick_format: tick_format(),
          tick_size_inner: number(),
          tick_size_outer: number(),
          tick_padding: number(),
          offset: number(),
          theme: Theme.t() | nil
        }
  @typedoc "A refusal: faults with their paths."
  @type error :: {:error, [Macaw.Layers.Fault.t()]}

  @continuous [Linear, Log, Power, Symlog, Time, Radial, Band]

  @doc "An axis above the plot: `new(scale, :top)`."
  @spec top(struct()) :: {:ok, t()} | error
  def top(scale), do: new(scale, :top)

  @doc "An axis right of the plot: `new(scale, :right)`."
  @spec right(struct()) :: {:ok, t()} | error
  def right(scale), do: new(scale, :right)

  @doc "An axis below the plot: `new(scale, :bottom)`."
  @spec bottom(struct()) :: {:ok, t()} | error
  def bottom(scale), do: new(scale, :bottom)

  @doc "An axis left of the plot: `new(scale, :left)`."
  @spec left(struct()) :: {:ok, t()} | error
  def left(scale), do: new(scale, :left)

  @doc """
  An axis of a position scale on a side, the orientation an atom or its string:
  `{:ok, axis}`, or `{:error, [{[], {:not_positional, kind}}]}` for a scale that maps to
  range elements rather than positions.
  """
  @spec new(struct(), orient() | String.t()) :: {:ok, t()} | error
  def new(scale, orient) do
    case {positional(scale), Ticks.orientation(orient)} do
      {:ok, {:ok, o}} -> {:ok, %__MODULE__{scale: scale, orient: o}}
      {scale_fault, orient_fault} -> {:error, faults(scale_fault) ++ orient_faults(orient_fault)}
    end
  end

  defp faults(:ok), do: []
  defp faults({:error, faults}), do: faults
  defp orient_faults({:ok, _}), do: []
  defp orient_faults({:error, reason}), do: [{[1], reason}]

  defp positional(%module{}) when module in @continuous, do: :ok

  defp positional(%Ordinal{range: range} = scale) do
    if is_list(range) and Enum.all?(range, &is_number/1),
      do: :ok,
      else: {:error, [{[], {:not_positional, Scale.kind(scale)}}]}
  end

  defp positional(scale) do
    case Scale.kind(scale) do
      kind when is_atom(kind) -> {:error, [{[], {:not_positional, kind}}]}
      error -> error
    end
  end

  @doc "`top/1`, answering the axis or raising `Macaw.Draw.Error`."
  @spec top!(term()) :: t()
  def top!(scale) do
    case top(scale) do
      {:ok, axis} -> axis
      {:error, faults} -> raise Macaw.Draw.Error, reason: faults
    end
  end

  @doc "`right/1`, answering the axis or raising `Macaw.Draw.Error`."
  @spec right!(term()) :: t()
  def right!(scale) do
    case right(scale) do
      {:ok, axis} -> axis
      {:error, faults} -> raise Macaw.Draw.Error, reason: faults
    end
  end

  @doc "`bottom/1`, answering the axis or raising `Macaw.Draw.Error`."
  @spec bottom!(term()) :: t()
  def bottom!(scale) do
    case bottom(scale) do
      {:ok, axis} -> axis
      {:error, faults} -> raise Macaw.Draw.Error, reason: faults
    end
  end

  @doc "`left/1`, answering the axis or raising `Macaw.Draw.Error`."
  @spec left!(term()) :: t()
  def left!(scale) do
    case left(scale) do
      {:ok, axis} -> axis
      {:error, faults} -> raise Macaw.Draw.Error, reason: faults
    end
  end

  @doc "`new/2`, answering the axis or raising `Macaw.Draw.Error`."
  @spec new!(term(), term()) :: t()
  def new!(scale, orient) do
    case new(scale, orient) do
      {:ok, axis} -> axis
      {:error, faults} -> raise Macaw.Draw.Error, reason: faults
    end
  end

  @doc "The tick count hint given to the scale's `ticks/2`; ignored when `tick_values` is set."
  @spec ticks(t(), number()) :: t() | error
  def ticks(%__MODULE__{} = axis, n) when is_number(n), do: %{axis | ticks: n}
  def ticks(axis, n), do: setter(axis, n, :number)

  @doc "Explicit tick values, bypassing the scale's ticks, or `nil`."
  @spec tick_values(t(), [term()] | nil) :: t() | error
  def tick_values(%__MODULE__{} = axis, v) when is_list(v) or is_nil(v),
    do: %{axis | tick_values: v}

  def tick_values(axis, v), do: setter(axis, v, :list)

  @doc """
  How a tick value becomes its label: a `Macaw.Draw.Format`, a `Macaw.Data.Format`, a
  `Macaw.Data.Format.Time`, a `Macaw.Data.Format.Measure`, a 1-arity function, or `nil`
  for the default label.
  """
  @spec tick_format(t(), tick_format()) :: t() | error
  def tick_format(%__MODULE__{} = axis, f)
      when is_nil(f) or is_function(f, 1) or is_struct(f, Format) or is_struct(f, DataFormat) or
             is_struct(f, DataFormat.Time) or is_struct(f, DataFormat.Measure),
      do: %{axis | tick_format: f}

  def tick_format(axis, f), do: setter(axis, f, :format)

  @doc "The length of each tick line."
  @spec tick_size_inner(t(), number()) :: t() | error
  def tick_size_inner(%__MODULE__{} = axis, n) when is_number(n), do: %{axis | tick_size_inner: n}
  def tick_size_inner(axis, n), do: setter(axis, n, :number)

  @doc "The length of the domain line's end caps."
  @spec tick_size_outer(t(), number()) :: t() | error
  def tick_size_outer(%__MODULE__{} = axis, n) when is_number(n), do: %{axis | tick_size_outer: n}
  def tick_size_outer(axis, n), do: setter(axis, n, :number)

  @doc "The inner and outer tick sizes together."
  @spec tick_size(t(), number()) :: t() | error
  def tick_size(%__MODULE__{} = axis, n) when is_number(n),
    do: %{axis | tick_size_inner: n, tick_size_outer: n}

  def tick_size(axis, n), do: setter(axis, n, :number)

  @doc "The gap between a tick line's end and its label."
  @spec tick_padding(t(), number()) :: t() | error
  def tick_padding(%__MODULE__{} = axis, n) when is_number(n), do: %{axis | tick_padding: n}
  def tick_padding(axis, n), do: setter(axis, n, :number)

  @doc "An offset added to every tick position (crisp half-pixel alignment)."
  @spec offset(t(), number()) :: t() | error
  def offset(%__MODULE__{} = axis, n) when is_number(n), do: %{axis | offset: n}
  def offset(axis, n), do: setter(axis, n, :number)

  @doc "The theme the colors, font and size resolve from, or `nil` for the default theme."
  @spec theme(t(), Theme.t() | nil) :: t() | error
  def theme(%__MODULE__{} = axis, t) when is_nil(t) or is_struct(t, Theme), do: %{axis | theme: t}
  def theme(axis, t), do: setter(axis, t, :theme)

  defp setter(%__MODULE__{}, _value, type), do: Check.bad(type)
  defp setter(_axis, _value, _type), do: Check.bad(:axis)

  @doc "`generate(axis, resolve: :css)`."
  @spec generate(t()) :: {:ok, Element.t()} | error
  def generate(axis), do: generate(axis, resolve: :css)

  @doc """
  The axis as a scene group (spec/06 §17.4): `{:ok, group}`, or the faults of resolving its
  theme's slots at `[:theme, slot]`. `:resolve` is `:css` (the default) or `:literal`.
  """
  @spec generate(t(), keyword()) :: {:ok, Element.t()} | error
  def generate(%__MODULE__{} = axis, opts) when is_list(opts) do
    mode = Keyword.get(opts, :resolve, :css)
    theme = axis.theme || Theme.default()

    with {:ok, slots} <- slots(theme, mode) do
      {:ok, build(axis, slots)}
    end
  end

  def generate(axis, opts), do: Check.types([{axis, {:struct, __MODULE__, :axis}}, {opts, :list}])

  @doc "`generate/2`, answering the group or raising `Macaw.Draw.Error`."
  @spec generate!(t(), keyword()) :: Element.t()
  def generate!(axis, opts \\ [resolve: :css]) do
    case generate(axis, opts) do
      {:ok, group} -> group
      {:error, faults} -> raise Macaw.Draw.Error, reason: faults
    end
  end

  defp slots(theme, mode) do
    results =
      for slot <- ~w(axis text font_size font_family) do
        case Theme.resolve(theme, slot, mode) do
          {:ok, value} -> {:ok, slot, value}
          {:error, faults} -> {:error, Enum.map(faults, fn {p, r} -> {[:theme, slot | p], r} end)}
        end
      end

    case for({:error, f} <- results, do: f) |> List.flatten() do
      [] -> {:ok, Map.new(for {:ok, slot, value} <- results, do: {slot, value})}
      faults -> {:error, faults}
    end
  end

  defp build(axis, slots) do
    k = if axis.orient in [:top, :left], do: -1, else: 1

    ticks =
      for value <- tick_values_of(axis),
          pos = tick_position(axis, value),
          is_number(pos),
          do: tick(axis, value, pos, k, slots)

    Element.group([domain_line(axis, k, slots["axis"]) | ticks],
      style: %{
        fill: :none,
        font_size: slots["font_size"],
        font_family: slots["font_family"],
        text_anchor: anchor(axis.orient)
      },
      attrs: %{aria_hidden: "true"}
    )
  end

  defp anchor(:left), do: :end
  defp anchor(:right), do: :start
  defp anchor(_orient), do: :middle

  defp tick_values_of(%__MODULE__{tick_values: values}) when is_list(values), do: values

  defp tick_values_of(%__MODULE__{scale: scale, ticks: count}) do
    case Scale.ticks(scale, count || 10) do
      values when is_list(values) -> values
      _error -> []
    end
  end

  defp domain_line(%__MODULE__{orient: orient, tick_size_outer: o} = axis, k, stroke) do
    [r0, r1] = range(axis.scale)

    path =
      if orient in [:top, :bottom] do
        Path.new()
        |> Path.move_to(r0, k * o)
        |> Path.vertical_to(0)
        |> Path.horizontal_to(r1)
        |> Path.vertical_to(k * o)
      else
        Path.new()
        |> Path.move_to(k * o, r0)
        |> Path.horizontal_to(0)
        |> Path.vertical_to(r1)
        |> Path.horizontal_to(k * o)
      end

    Element.path(path, %{stroke: stroke})
  end

  defp range(%{range: [r0, r1]}) when is_number(r0) and is_number(r1), do: [r0, r1]

  defp range(%{range: range}) when is_list(range) and range != [] do
    numbers = Enum.filter(range, &is_number/1)
    if numbers == [], do: [0, 1], else: [Enum.min(numbers), Enum.max(numbers)]
  end

  defp range(_scale), do: [0, 1]

  defp tick(axis, value, pos, k, slots) do
    inner = axis.tick_size_inner
    pad = axis.tick_padding

    {transform, line, text} =
      case axis.orient do
        :top ->
          {Transform.translate(pos, 0), Element.line(0, 0, 0, k * inner),
           [y: k * (inner + pad), dy: "0em"]}

        :bottom ->
          {Transform.translate(pos, 0), Element.line(0, 0, 0, k * inner),
           [y: k * inner + pad, dy: "0.71em"]}

        :left ->
          {Transform.translate(0, pos), Element.line(0, 0, k * inner, 0),
           [x: k * inner - pad, dy: "0.32em"]}

        :right ->
          {Transform.translate(0, pos), Element.line(0, 0, k * inner, 0),
           [x: k * inner + pad, dy: "0.32em"]}
      end

    Element.group(
      [
        %{line | style: %{stroke: slots["axis"]}},
        Element.text(label(axis, value), text ++ [style: %{fill: slots["text"]}])
      ],
      style: %{class: "tick"},
      transform: transform
    )
  end

  defp label(%__MODULE__{tick_format: nil}, value), do: default_label(value)
  defp label(%__MODULE__{tick_format: %Format{} = f}, value), do: Format.write(f, value)

  defp label(%__MODULE__{tick_format: %DataFormat{} = f}, value) when is_number(value),
    do: DataFormat.number(f, value)

  defp label(%__MODULE__{tick_format: %DataFormat.Time{} = f}, value) do
    case value do
      %DateTime{} -> DataFormat.time(f, value)
      _ -> default_label(value)
    end
  end

  defp label(%__MODULE__{tick_format: %DataFormat.Measure{} = f}, value) when is_number(value),
    do: DataFormat.measure(f, value)

  defp label(%__MODULE__{tick_format: f}, value) when is_function(f, 1) do
    case f.(value) do
      text when is_binary(text) -> text
      _other -> default_label(value)
    end
  end

  defp label(_axis, value), do: default_label(value)

  @doc "`render(axis, [])`."
  @spec render(t()) :: {:ok, String.t()} | error
  def render(axis), do: render(axis, [])

  @doc """
  The axis written by a target (spec/06 §17.6): `generate/2` then
  `Macaw.Draw.Render.to_string/2` with the same options, `:resolve` defaulting to the
  target's theme mode. `{:ok, string}` or the faults of either.
  """
  @spec render(t(), keyword()) :: {:ok, String.t()} | error
  def render(%__MODULE__{} = axis, opts) when is_list(opts) do
    {mode, opts} =
      Keyword.pop_lazy(opts, :resolve, fn -> Macaw.Draw.Render.mode(opts[:backend]) end)

    with {:ok, group} <- generate(axis, resolve: mode),
         do: Macaw.Draw.Render.to_string(group, opts)
  end

  def render(axis, opts), do: Check.types([{axis, {:struct, __MODULE__, :axis}}, {opts, :list}])

  @doc "`render/2`, answering the string or raising `Macaw.Draw.Error`."
  @spec render!(t(), keyword()) :: String.t()
  def render!(axis, opts \\ []) do
    case render(axis, opts) do
      {:ok, svg} -> svg
      {:error, faults} -> raise Macaw.Draw.Error, reason: faults
    end
  end

  @doc """
  The position of a tick value (spec/06 §17.3): `Scale.apply/2` plus the offset and d3's
  band centering, `max(0, bandwidth − 2·offset) / 2`, rounded when the band scale rounds;
  `nil` for a value the scale places nowhere. A frame's grid lines are drawn here too.
  """
  @spec tick_position(t(), term()) :: number() | nil | error
  def tick_position(%__MODULE__{scale: scale, offset: offset}, value) do
    case Scale.apply(scale, value) do
      pos when is_number(pos) -> pos + offset + center(scale, offset)
      _ -> nil
    end
  end

  def tick_position(_axis, _value), do: Check.bad(:axis)

  defp center(scale, offset) do
    bandwidth = Scale.bandwidth(scale)
    c = if is_number(bandwidth), do: max(0, bandwidth - 2 * offset) / 2, else: 0
    if match?(%Band{round?: true}, scale), do: round(c), else: c
  end

  @doc """
  The default label (spec/06 §17.5): a float rounded to six decimals in plain notation,
  trailing zeros and point removed, never an exponent and never `-0`; any other value
  `to_string/1`, or inspected where it has none.

      iex> Enum.map([2.0, 0.1 + 0.2, 1000.0, 0.00001, -0.0], &Macaw.Draw.Axis.default_label/1)
      ["2", "0.3", "1000", "0.00001", "0"]
  """
  @spec default_label(term()) :: String.t()
  def default_label(value) when is_float(value) do
    (Float.round(value, 6) + 0.0)
    |> :erlang.float_to_binary(decimals: 6)
    |> String.trim_trailing("0")
    |> String.trim_trailing(".")
    |> case do
      "-0" -> "0"
      label -> label
    end
  end

  def default_label(value), do: Format.plain(value)
end
