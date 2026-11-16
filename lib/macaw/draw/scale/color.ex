defmodule Macaw.Draw.Scale.Color do
  @moduledoc """
  Sequential and diverging color scales, and the d3 schemes (spec/06 §14).

  A scale maps a number to a literal `%Macaw.Layers.Color{}`, never a string (macaw_layers
  spec/04 §1.1): its interpolator is a scheme's stops, a list of literal colors, or a
  1-arity function of `t ∈ [0, 1]` answering one. A sequential scale's domain is
  `[d0, d1]`; a diverging one's `[d0, d1, d2]`, `d1` the pivot at `t = 0.5`. Clamping is
  on by default.

      {:ok, scale} = Macaw.Draw.Scale.Color.sequential("blues")
      scale |> Macaw.Draw.Scale.Color.apply(1) |> Macaw.Layers.Color.to_hex()
      #=> "#084594"

  Stops interpolate per channel to an 8-bit color, opacity included, the answer equal to
  visualize's for the same stops and `t`. A categorical scheme is a stop list like any
  other: to pick its colors discretely, give `scheme/1` as an `Ordinal` scale's range.
  """

  @behaviour Macaw.Draw.Scale.Behaviour

  alias Macaw.Draw.Scale.{Check, Linear}
  alias Macaw.Layers.Color, as: Literal
  alias Macaw.Layers.Vocabulary

  # The d3 schemes (spec/06 §14.4) in its order, written as hex and held as literals.
  @scheme_text [
    # Sequential single-hue
    blues: [
      "#f7fbff",
      "#deebf7",
      "#c6dbef",
      "#9ecae1",
      "#6baed6",
      "#4292c6",
      "#2171b5",
      "#084594"
    ],
    greens: [
      "#f7fcf5",
      "#e5f5e0",
      "#c7e9c0",
      "#a1d99b",
      "#74c476",
      "#41ab5d",
      "#238b45",
      "#005a32"
    ],
    grays: [
      "#ffffff",
      "#f0f0f0",
      "#d9d9d9",
      "#bdbdbd",
      "#969696",
      "#737373",
      "#525252",
      "#252525"
    ],
    oranges: [
      "#fff5eb",
      "#fee6ce",
      "#fdd0a2",
      "#fdae6b",
      "#fd8d3c",
      "#f16913",
      "#d94801",
      "#8c2d04"
    ],
    purples: [
      "#fcfbfd",
      "#efedf5",
      "#dadaeb",
      "#bcbddc",
      "#9e9ac8",
      "#807dba",
      "#6a51a3",
      "#4a1486"
    ],
    reds: ["#fff5f0", "#fee0d2", "#fcbba1", "#fc9272", "#fb6a4a", "#ef3b2c", "#cb181d", "#99000d"],

    # Sequential multi-hue
    viridis: [
      "#440154",
      "#482777",
      "#3f4a8a",
      "#31678e",
      "#26838f",
      "#1f9d8a",
      "#6cce5a",
      "#b6de2b",
      "#fee825"
    ],
    inferno: [
      "#000004",
      "#1b0c41",
      "#4a0c6b",
      "#781c6d",
      "#a52c60",
      "#cf4446",
      "#ed6925",
      "#fb9b06",
      "#f7d13d",
      "#fcffa4"
    ],
    magma: [
      "#000004",
      "#180f3d",
      "#440f76",
      "#721f81",
      "#9e2f7f",
      "#cd4071",
      "#f1605d",
      "#fd9668",
      "#feca8d",
      "#fcfdbf"
    ],
    plasma: [
      "#0d0887",
      "#46039f",
      "#7201a8",
      "#9c179e",
      "#bd3786",
      "#d8576b",
      "#ed7953",
      "#fb9f3a",
      "#fdca26",
      "#f0f921"
    ],

    # Diverging
    brbg: [
      "#8c510a",
      "#bf812d",
      "#dfc27d",
      "#f6e8c3",
      "#f5f5f5",
      "#c7eae5",
      "#80cdc1",
      "#35978f",
      "#01665e"
    ],
    piyg: [
      "#c51b7d",
      "#de77ae",
      "#f1b6da",
      "#fde0ef",
      "#f7f7f7",
      "#e6f5d0",
      "#b8e186",
      "#7fbc41",
      "#4d9221"
    ],
    prgn: [
      "#762a83",
      "#9970ab",
      "#c2a5cf",
      "#e7d4e8",
      "#f7f7f7",
      "#d9f0d3",
      "#a6dba0",
      "#5aae61",
      "#1b7837"
    ],
    rdbu: [
      "#b2182b",
      "#d6604d",
      "#f4a582",
      "#fddbc7",
      "#f7f7f7",
      "#d1e5f0",
      "#92c5de",
      "#4393c3",
      "#2166ac"
    ],
    rdgy: [
      "#b2182b",
      "#d6604d",
      "#f4a582",
      "#fddbc7",
      "#ffffff",
      "#e0e0e0",
      "#bababa",
      "#878787",
      "#4d4d4d"
    ],
    rdylbu: [
      "#d73027",
      "#f46d43",
      "#fdae61",
      "#fee090",
      "#ffffbf",
      "#e0f3f8",
      "#abd9e9",
      "#74add1",
      "#4575b4"
    ],
    rdylgn: [
      "#d73027",
      "#f46d43",
      "#fdae61",
      "#fee08b",
      "#ffffbf",
      "#d9ef8b",
      "#a6d96a",
      "#66bd63",
      "#1a9850"
    ],
    spectral: [
      "#9e0142",
      "#d53e4f",
      "#f46d43",
      "#fdae61",
      "#fee08b",
      "#ffffbf",
      "#e6f598",
      "#abdda4",
      "#66c2a5",
      "#3288bd",
      "#5e4fa2"
    ],

    # Categorical
    category10: [
      "#1f77b4",
      "#ff7f0e",
      "#2ca02c",
      "#d62728",
      "#9467bd",
      "#8c564b",
      "#e377c2",
      "#7f7f7f",
      "#bcbd22",
      "#17becf"
    ],
    accent: [
      "#7fc97f",
      "#beaed4",
      "#fdc086",
      "#ffff99",
      "#386cb0",
      "#f0027f",
      "#bf5b17",
      "#666666"
    ],
    dark2: [
      "#1b9e77",
      "#d95f02",
      "#7570b3",
      "#e7298a",
      "#66a61e",
      "#e6ab02",
      "#a6761d",
      "#666666"
    ],
    paired: [
      "#a6cee3",
      "#1f78b4",
      "#b2df8a",
      "#33a02c",
      "#fb9a99",
      "#e31a1c",
      "#fdbf6f",
      "#ff7f00",
      "#cab2d6",
      "#6a3d9a"
    ],
    set1: [
      "#e41a1c",
      "#377eb8",
      "#4daf4a",
      "#984ea3",
      "#ff7f00",
      "#ffff33",
      "#a65628",
      "#f781bf",
      "#999999"
    ],
    set2: ["#66c2a5", "#fc8d62", "#8da0cb", "#e78ac3", "#a6d854", "#ffd92f", "#e5c494", "#b3b3b3"],
    set3: [
      "#8dd3c7",
      "#ffffb3",
      "#bebada",
      "#fb8072",
      "#80b1d3",
      "#fdb462",
      "#b3de69",
      "#fccde5",
      "#d9d9d9",
      "#bc80bd"
    ]
  ]

  @schemes Map.new(@scheme_text, fn {name, stops} ->
             {name, Enum.map(stops, &Literal.parse/1)}
           end)
  @scheme_names Keyword.keys(@scheme_text)
  @scheme_table Vocabulary.table(@scheme_names)

  defstruct type: :sequential, domain: [0, 1], interpolator: [], clamp?: true

  @typedoc "An interpolator as a scale holds it: literal stops, or a function of `t`."
  @type interpolator :: [Literal.t()] | (number() -> Literal.t())

  @type t :: %__MODULE__{
          type: :sequential | :diverging,
          domain: [number()],
          interpolator: interpolator(),
          clamp?: boolean()
        }
  @typedoc "A refusal: faults with their paths."
  @type error :: {:error, [Macaw.Layers.Fault.t()]}

  @doc """
  A sequential scale over `[0, 1]` from an interpolator: a scheme's name (atom or
  string), a list of literal colors, or a 1-arity function. `{:ok, scale}` or
  `{:error, faults}` (spec/06 §14.2).
  """
  @spec sequential(term()) :: {:ok, t()} | error
  def sequential(interpolator) do
    with {:ok, resolved} <- resolve(interpolator),
         do: {:ok, %__MODULE__{type: :sequential, interpolator: resolved}}
  end

  @doc "`sequential/1`, answering the scale or raising `Macaw.Draw.Error`."
  @spec sequential!(term()) :: t()
  def sequential!(interpolator) do
    case sequential(interpolator) do
      {:ok, scale} -> scale
      {:error, faults} -> raise Macaw.Draw.Error, reason: faults
    end
  end

  @doc "A diverging scale over `[0, 0.5, 1]` from an interpolator, as `sequential/1` takes."
  @spec diverging(term()) :: {:ok, t()} | error
  def diverging(interpolator) do
    with {:ok, resolved} <- resolve(interpolator),
         do: {:ok, %__MODULE__{type: :diverging, domain: [0, 0.5, 1], interpolator: resolved}}
  end

  @doc "`diverging/1`, answering the scale or raising `Macaw.Draw.Error`."
  @spec diverging!(term()) :: t()
  def diverging!(interpolator) do
    case diverging(interpolator) do
      {:ok, scale} -> scale
      {:error, faults} -> raise Macaw.Draw.Error, reason: faults
    end
  end

  @doc """
  Sets the domain, two numbers for a sequential scale and three for a diverging one:
  `{:ok, scale}`, or `{:error, faults}`, another length `{[], {:type, :domain, type}}`.
  """
  @impl true
  @spec domain(t(), term()) :: {:ok, t()} | error
  def domain(%__MODULE__{type: type} = scale, domain) when is_list(domain) do
    cond do
      length(domain) != size(type) -> {:error, [{[], {:type, :domain, type}}]}
      (faults = Check.number_faults(domain, 0)) != [] -> {:error, faults}
      true -> {:ok, %{scale | domain: domain}}
    end
  end

  def domain(%__MODULE__{type: type}, _domain), do: {:error, [{[], {:type, :domain, type}}]}
  def domain(_scale, _domain), do: Check.not_scale()

  @doc "`domain/2`, answering the scale or raising `Macaw.Draw.Error`."
  @spec domain!(t(), term()) :: t()
  def domain!(scale, domain) do
    case domain(scale, domain) do
      {:ok, scale} -> scale
      {:error, faults} -> raise Macaw.Draw.Error, reason: faults
    end
  end

  @doc "Replaces the interpolator, as `sequential/1` takes one: `{:ok, scale}` or `{:error, faults}`."
  @impl true
  @spec range(t(), term()) :: {:ok, t()} | error
  def range(%__MODULE__{} = scale, interpolator) do
    with {:ok, resolved} <- resolve(interpolator), do: {:ok, %{scale | interpolator: resolved}}
  end

  def range(_scale, _interpolator), do: Check.not_scale()

  @doc "`range/2`, answering the scale or raising `Macaw.Draw.Error`."
  @spec range!(t(), term()) :: t()
  def range!(scale, interpolator) do
    case range(scale, interpolator) do
      {:ok, scale} -> scale
      {:error, faults} -> raise Macaw.Draw.Error, reason: faults
    end
  end

  @doc "Sets clamping of `t` to `[0, 1]` (on by default); answers the struct."
  @impl true
  @spec clamp(t(), boolean()) :: t() | error
  def clamp(%__MODULE__{} = scale, clamp?) when is_boolean(clamp?), do: %{scale | clamp?: clamp?}
  def clamp(%__MODULE__{}, _clamp?), do: Check.bad(:boolean)
  def clamp(_scale, _clamp?), do: Check.not_scale()

  @doc """
  The literal color of a number (spec/06 §14.3): sequential `t = normalize(v, d0, d1)`, the
  interpolator's middle in a collapsed domain; diverging by the half the value lies in,
  a value beyond a collapsed half at that half's end; `t` clamped when the scale clamps.
  `nil` for a value that is no number, and for a function interpolator's answer that is
  no literal color.
  """
  @impl true
  @spec apply(t(), term()) :: Literal.t() | nil | error
  def apply(%__MODULE__{} = scale, value) when is_number(value) do
    case position(scale, value) do
      nil -> nil
      t -> scale.interpolator |> interpolate(if scale.clamp?, do: Check.clamp(t, 0, 1), else: t)
    end
  end

  def apply(%__MODULE__{}, _value), do: nil
  def apply(_scale, _value), do: Check.not_scale()

  defp position(%__MODULE__{type: :sequential, domain: [d0, d1]}, v)
       when is_number(d0) and is_number(d1),
       do: Macaw.Draw.Scale.Behaviour.normalize(v, d0, d1)

  defp position(%__MODULE__{type: :diverging, domain: [d0, d1, d2]}, v)
       when is_number(d0) and is_number(d1) and is_number(d2) do
    cond do
      v < d1 and d1 == d0 -> 0.0
      v < d1 -> 0.5 * (v - d0) / (d1 - d0)
      v > d1 and d2 == d1 -> 1.0
      v > d1 -> 0.5 + 0.5 * (v - d1) / (d2 - d1)
      true -> 0.5
    end
  end

  defp position(_scale, _value), do: nil

  @doc "The 25 scheme names, in the order of spec/06 §14.4."
  @spec schemes() :: [atom()]
  def schemes, do: @scheme_names

  @doc """
  A scheme's stops as literal colors, by its name, an atom or its string; `nil` for a
  name no scheme has.
  """
  @spec scheme(term()) :: [Literal.t()] | nil
  def scheme(name) when is_atom(name), do: Map.get(@schemes, name)

  def scheme(name) when is_binary(name) do
    case Vocabulary.fetch(@scheme_table, name) do
      {:ok, atom} -> Map.get(@schemes, atom)
      :error -> nil
    end
  end

  def scheme(_name), do: nil

  @doc "`nil`: a color scale is not invertible."
  @impl true
  @spec invert(t(), term()) :: nil | error
  def invert(%__MODULE__{}, _value), do: nil
  def invert(_scale, _value), do: Check.not_scale()

  @doc "`Macaw.Draw.Scale.Linear.ticks/2` over the domain's extent, `[d0, d1]` or `[d0, d2]`."
  @impl true
  @spec ticks(t(), number()) :: [number()] | error
  def ticks(%__MODULE__{domain: [d0 | _] = domain}, count) when is_number(count),
    do: Linear.ticks(%Linear{domain: [d0, List.last(domain)]}, count)

  def ticks(scale, count), do: Check.types([{scale, {:scale, __MODULE__}}, {count, :number}])

  @doc "Identity."
  @impl true
  @spec nice(t()) :: t() | error
  def nice(%__MODULE__{} = scale), do: scale
  def nice(_scale), do: Check.not_scale()

  @doc "Identity: a color scale has no padding."
  @impl true
  @spec padding(t(), number()) :: t() | error
  def padding(%__MODULE__{} = scale, padding) when is_number(padding), do: scale
  def padding(%__MODULE__{}, _padding), do: Check.bad(:number)
  def padding(_scale, _padding), do: Check.not_scale()

  @doc "`0`: a color scale has no bandwidth."
  @impl true
  @spec bandwidth(t()) :: 0 | error
  def bandwidth(%__MODULE__{}), do: 0
  def bandwidth(_scale), do: Check.not_scale()

  defp size(:sequential), do: 2
  defp size(:diverging), do: 3

  # An interpolator read (spec/06 §14.2): a scheme by spelling, literal stops, or a function.
  defp resolve(name) when is_atom(name) and not is_nil(name) and not is_boolean(name) do
    case Map.fetch(@schemes, name) do
      {:ok, stops} -> {:ok, stops}
      :error -> {:error, [{[], {:unknown, :scheme, Atom.to_string(name)}}]}
    end
  end

  defp resolve(name) when is_binary(name) do
    case scheme(name) do
      nil -> {:error, [{[], {:unknown, :scheme, name}}]}
      stops -> {:ok, stops}
    end
  end

  defp resolve(stops) when is_list(stops) do
    faults =
      for {stop, i} <- Enum.with_index(stops),
          not Literal.literal?(stop),
          do: {[i], {:type, :color}}

    cond do
      faults != [] -> {:error, faults}
      length(stops) < 2 -> {:error, [{[], {:type, :stops}}]}
      true -> {:ok, stops}
    end
  end

  defp resolve(fun) when is_function(fun, 1), do: {:ok, fun}
  defp resolve(_other), do: Check.bad(:interpolator)

  # Stop-list interpolation (spec/06 §14.2): the segment of `t`, each channel and the
  # opacity byte interpolated and rounded, the end segments extrapolating an unclamped `t`.
  defp interpolate([_, _ | _] = stops, t) do
    n = length(stops) - 1
    i = t * n
    i0 = i |> floor() |> max(0) |> min(n - 1)
    i1 = min(i0 + 1, n)
    rgb(Enum.at(stops, i0), Enum.at(stops, i1), i - i0)
  end

  defp interpolate(fun, t) when is_function(fun, 1) do
    color = fun.(t)
    if Literal.literal?(color), do: color
  end

  defp interpolate(_stops, _t), do: nil

  defp rgb(c0, c1, t) do
    {r0, g0, b0, a0} = bytes(c0)
    {r1, g1, b1, a1} = bytes(c1)
    a = channel(a0 + (a1 - a0) * t)

    Literal.rgb(
      channel(r0 + (r1 - r0) * t),
      channel(g0 + (g1 - g0) * t),
      channel(b0 + (b1 - b0) * t),
      if(a == 255, do: 1.0, else: a / 255)
    )
  end

  defp bytes(color) do
    {r, g, b, a} = Literal.to_rgba(color)
    {r, g, b, round(a * 255)}
  end

  # An unclamped `t` extrapolates the stops; the channel still has to be a byte.
  defp channel(value), do: value |> round() |> max(0) |> min(255)
end
