defmodule Macaw.Draw.Scale do
  @moduledoc """
  The scale facade: constructors, the validating builder `new/2`, and dispatch of the
  common operations to the module the scale struct names (spec/06 §2, §3).

  Scales map values from a data domain to a visual range. The kinds (spec/06 §2.1):

  - **continuous:** `:linear`, `:log`, `:power`, `:sqrt`, `:symlog`, `:time`, `:radial`;
  - **discrete:** `:ordinal`, `:band`;
  - **discretizing:** `:quantile`, `:quantize`, `:threshold`;
  - **color:** `:sequential`, `:diverging`.

  Every operation is total over every scale this module constructs (spec/06 §1.2): a
  refusable one answers `{:ok, scale}` or `{:error, faults}` and has a `!` twin raising
  `Macaw.Draw.Error`; `apply/2` answers `nil` for a value it cannot place; an argument of
  the wrong type is `{:error, faults}`. A kind, and an option's key, is an atom or its
  string, read by spelling and never made into an atom (spec/06 §1.3).

      {:ok, scale} = Macaw.Draw.Scale.new("linear", domain: [0, 100], range: [0, 500])
      Macaw.Draw.Scale.apply(scale, 50)
      #=> 250.0
  """

  alias Macaw.Draw.Scale.{
    Band,
    Check,
    Column,
    Color,
    Linear,
    Log,
    Ordinal,
    Power,
    Quantile,
    Quantize,
    Radial,
    Symlog,
    Threshold,
    Time
  }

  alias Macaw.Layers.Vocabulary

  @modules [
    Linear,
    Log,
    Power,
    Symlog,
    Time,
    Radial,
    Ordinal,
    Band,
    Quantile,
    Quantize,
    Threshold,
    Color
  ]

  @kinds [
    :linear,
    :log,
    :power,
    :sqrt,
    :symlog,
    :time,
    :radial,
    :ordinal,
    :band,
    :quantile,
    :quantize,
    :threshold,
    :sequential,
    :diverging
  ]
  @kind_table Vocabulary.table(@kinds)

  # The options each kind takes in `new/2`, in the order they are applied: what a
  # constructor reads first, then the domain, the range and the flags.
  @options %{
    linear: [:domain, :range, :clamp],
    log: [:base, :domain, :range, :clamp],
    power: [:exponent, :domain, :range, :clamp],
    sqrt: [:domain, :range, :clamp],
    symlog: [:constant, :domain, :range, :clamp],
    time: [:zone, :domain, :range, :clamp],
    radial: [:domain, :range, :clamp],
    ordinal: [:unknown, :domain, :range],
    band: [:domain, :range, :padding, :padding_inner, :padding_outer, :align, :round],
    quantile: [:domain, :range],
    quantize: [:domain, :range],
    threshold: [:domain, :range],
    sequential: [:interpolator, :domain, :clamp],
    diverging: [:interpolator, :domain, :clamp]
  }

  # An option a kind cannot be built without.
  @required %{sequential: [:interpolator], diverging: [:interpolator]}

  @option_table Vocabulary.table(Enum.uniq(Enum.flat_map(Map.values(@options), & &1)))

  @typedoc "A scale struct of any kind."
  @type t :: struct()
  @typedoc "A kind, `kinds/0`'s, or its string."
  @type kind :: atom() | String.t()
  @typedoc "A refusal: faults with their paths."
  @type error :: {:error, [Macaw.Layers.Fault.t()]}

  @doc "A linear scale: domain `[0, 1]`, range `[0, 1]` (spec/06 §4)."
  @spec linear() :: Linear.t()
  def linear, do: Linear.new()

  @doc "A log scale of base 10 (spec/06 §5)."
  @spec log() :: Log.t()
  def log, do: Log.new()

  @doc "A log scale of `base`: `{:ok, scale}` or `{:error, [{[], {:log_base, base}}]}`."
  @spec log(term()) :: {:ok, Log.t()} | error
  def log(base), do: Log.new(base)

  @doc "`log/1`, answering the scale or raising `Macaw.Draw.Error`."
  @spec log!(term()) :: Log.t()
  def log!(base) do
    case log(base) do
      {:ok, scale} -> scale
      {:error, faults} -> raise Macaw.Draw.Error, reason: faults
    end
  end

  @doc "A power scale of exponent 1 (spec/06 §6)."
  @spec power() :: Power.t()
  def power, do: Power.new()

  @doc "A square-root scale, a power scale of exponent 0.5 (spec/06 §6)."
  @spec sqrt() :: Power.t()
  def sqrt, do: Power.sqrt()

  @doc "A symmetric-log scale (spec/06 §7)."
  @spec symlog() :: Symlog.t()
  def symlog, do: Symlog.new()

  @doc "A time scale with no domain (spec/06 §8)."
  @spec time() :: Time.t()
  def time, do: Time.new()

  @doc "A radial scale: domain `[0, 1]`, range `[0, 2π]` (spec/06 §15)."
  @spec radial() :: Radial.t()
  def radial, do: Radial.new()

  @doc "An ordinal scale with no domain and no range (spec/06 §9)."
  @spec ordinal() :: Ordinal.t()
  def ordinal, do: Ordinal.new()

  @doc "A band scale with no categories over `[0, 1]` (spec/06 §10)."
  @spec band() :: Band.t()
  def band, do: Band.new()

  @doc "A quantize scale over `[0, 1]` with no range (spec/06 §12)."
  @spec quantize() :: Quantize.t()
  def quantize, do: Quantize.new()

  @doc "A quantile scale with no samples (spec/06 §11)."
  @spec quantile() :: Quantile.t()
  def quantile, do: Quantile.new()

  @doc "A threshold scale with no thresholds (spec/06 §13)."
  @spec threshold() :: Threshold.t()
  def threshold, do: Threshold.new()

  @doc "A sequential color scale: `Macaw.Draw.Scale.Color.sequential/1` (spec/06 §14)."
  @spec sequential(term()) :: {:ok, Color.t()} | error
  def sequential(interpolator), do: Color.sequential(interpolator)

  @doc "`sequential/1`, answering the scale or raising `Macaw.Draw.Error`."
  @spec sequential!(term()) :: Color.t()
  def sequential!(interpolator) do
    case sequential(interpolator) do
      {:ok, scale} -> scale
      {:error, faults} -> raise Macaw.Draw.Error, reason: faults
    end
  end

  @doc "A diverging color scale: `Macaw.Draw.Scale.Color.diverging/1` (spec/06 §14)."
  @spec diverging(term()) :: {:ok, Color.t()} | error
  def diverging(interpolator), do: Color.diverging(interpolator)

  @doc "`diverging/1`, answering the scale or raising `Macaw.Draw.Error`."
  @spec diverging!(term()) :: Color.t()
  def diverging!(interpolator) do
    case diverging(interpolator) do
      {:ok, scale} -> scale
      {:error, faults} -> raise Macaw.Draw.Error, reason: faults
    end
  end

  @doc "The kinds, in the order of spec/06 §2.1."
  @spec kinds() :: [atom()]
  def kinds, do: @kinds

  @doc """
  The kind of a scale struct, an atom of `kinds/0`: `:sqrt` for a power scale of exponent
  0.5.
  """
  @spec kind(t()) :: atom() | error
  def kind(%Power{exponent: e}) when e == 0.5, do: :sqrt
  def kind(%Power{}), do: :power
  def kind(%Linear{}), do: :linear
  def kind(%Log{}), do: :log
  def kind(%Symlog{}), do: :symlog
  def kind(%Time{}), do: :time
  def kind(%Radial{}), do: :radial
  def kind(%Ordinal{}), do: :ordinal
  def kind(%Band{}), do: :band
  def kind(%Quantile{}), do: :quantile
  def kind(%Quantize{}), do: :quantize
  def kind(%Threshold{}), do: :threshold
  def kind(%Color{type: :diverging}), do: :diverging
  def kind(%Color{}), do: :sequential
  def kind(_scale), do: Check.not_scale()

  @doc """
  A scale of `kind` built from options, every option checked at once (spec/06 §3.2):
  `{:ok, scale}`, or `{:error, faults}` with every fault at its key, ordered by path.

  `kind` is an atom of `kinds/0` or its string; `opts` a keyword list or a map whose keys
  are atoms or strings. An option the kind does not take is `{[key], :unknown_key}`; an
  unknown kind `{[], {:unknown, :kind, spelling}}`; options that are no keyword list or
  map `{[], {:type, :options}}`.
  """
  @spec new(kind(), keyword() | map()) :: {:ok, t()} | error
  def new(kind, opts \\ []) do
    with {:ok, kind} <- read_kind(kind),
         {:ok, opts} <- read_options(opts, kind) do
      build(kind, opts)
    end
  end

  @doc "`new/2`, answering the scale or raising `Macaw.Draw.Error`."
  @spec new!(kind(), keyword() | map()) :: t()
  def new!(kind, opts \\ []) do
    case new(kind, opts) do
      {:ok, scale} -> scale
      {:error, faults} -> raise Macaw.Draw.Error, reason: faults
    end
  end

  defp read_kind(kind) when is_atom(kind) and kind in @kinds, do: {:ok, kind}

  defp read_kind(kind) when is_binary(kind) do
    case Vocabulary.fetch(@kind_table, kind) do
      {:ok, kind} -> {:ok, kind}
      :error -> {:error, [{[], {:unknown, :kind, kind}}]}
    end
  end

  defp read_kind(kind) when is_atom(kind),
    do: {:error, [{[], {:unknown, :kind, Atom.to_string(kind)}}]}

  defp read_kind(_kind), do: Check.bad(:kind)

  # The options as `{key, value}` pairs, each key read by spelling: a key the kind does not
  # take is `unknown_key` at its own spelling.
  defp read_options(opts, kind) when is_list(opts) or (is_map(opts) and not is_struct(opts)) do
    if is_map(opts) or Enum.all?(opts, &match?({_, _}, &1)) do
      taken = @options[kind]

      {known, faults} =
        Enum.reduce(opts, {[], []}, fn {key, value}, {known, faults} ->
          case option_key(key) do
            {:ok, option} when is_atom(option) ->
              if option in taken,
                do: {[{option, value} | known], faults},
                else: {known, [{[option], :unknown_key} | faults]}

            :error ->
              {known, [{[key], :unknown_key} | faults]}
          end
        end)

      if faults == [], do: {:ok, Enum.reverse(known)}, else: {:error, sort(faults)}
    else
      Check.bad(:options)
    end
  end

  defp read_options(_opts, _kind), do: Check.bad(:options)

  defp option_key(key) when is_atom(key) do
    if Map.has_key?(@option_table, Atom.to_string(key)), do: {:ok, key}, else: :error
  end

  defp option_key(key), do: Vocabulary.fetch(@option_table, key)

  # Each option applied in the kind's order by its setter; a refused option leaves the
  # scale as it was and its faults are kept under its key, so every bad option is reported.
  defp build(kind, opts) do
    {scale, faults} =
      Enum.reduce(@options[kind], {constructor(kind), []}, fn option, {scale, faults} ->
        case List.keyfind(opts, option, 0) do
          nil ->
            if option in Map.get(@required, kind, []),
              do: {scale, faults ++ [{[option], :required}]},
              else: {scale, faults}

          {^option, value} ->
            case set(kind, scale, option, value) do
              {:ok, scale} -> {scale, faults}
              {:error, found} -> {scale, faults ++ under(option, found)}
              scale -> {scale, faults}
            end
        end
      end)

    if faults == [], do: {:ok, scale}, else: {:error, sort(faults)}
  end

  defp constructor(:linear), do: Linear.new()
  defp constructor(:log), do: Log.new()
  defp constructor(:power), do: Power.new()
  defp constructor(:sqrt), do: Power.sqrt()
  defp constructor(:symlog), do: Symlog.new()
  defp constructor(:time), do: Time.new()
  defp constructor(:radial), do: Radial.new()
  defp constructor(:ordinal), do: Ordinal.new()
  defp constructor(:band), do: Band.new()
  defp constructor(:quantile), do: Quantile.new()
  defp constructor(:quantize), do: Quantize.new()
  defp constructor(:threshold), do: Threshold.new()
  defp constructor(:sequential), do: %Color{type: :sequential}
  defp constructor(:diverging), do: %Color{type: :diverging, domain: [0, 0.5, 1]}

  defp set(_kind, scale, :domain, value), do: domain(scale, value)
  defp set(_kind, scale, :range, value), do: range(scale, value)
  defp set(_kind, scale, :clamp, value), do: clamp(scale, value)

  defp set(:log, _scale, :base, base), do: Log.new(base)

  defp set(:power, scale, :exponent, e), do: Power.exponent(scale, e)
  defp set(:symlog, scale, :constant, c), do: Symlog.constant(scale, c)
  defp set(:time, scale, :zone, zone), do: Time.zone(scale, zone)
  defp set(:ordinal, scale, :unknown, value), do: Ordinal.unknown(scale, value)
  defp set(:band, scale, :padding, p), do: Band.padding(scale, p)
  defp set(:band, scale, :padding_inner, p), do: Band.padding_inner(scale, p)
  defp set(:band, scale, :padding_outer, p), do: Band.padding_outer(scale, p)
  defp set(:band, scale, :align, a), do: Band.align(scale, a)
  defp set(:band, scale, :round, round?), do: Band.round(scale, round?)
  defp set(_color, scale, :interpolator, i), do: Color.range(scale, i)

  defp under(option, faults),
    do: Enum.map(faults, fn {path, reason} -> {[option | path], reason} end)

  defp sort(faults), do: Macaw.Layers.Fault.sort(faults)

  # -- dispatch ----------------------------------------------------------------------------

  defguardp is_scale(s) when is_struct(s) and :erlang.map_get(:__struct__, s) in @modules

  @doc "Sets the domain: the module's `domain/2`, refusable as the module's is."
  @spec domain(t(), term()) :: {:ok, t()} | error | t()
  def domain(scale, domain) when is_scale(scale), do: scale.__struct__.domain(scale, domain)
  def domain(_scale, _domain), do: Check.not_scale()

  @doc "`domain/2`, answering the scale or raising `Macaw.Draw.Error`."
  @spec domain!(t(), term()) :: t()
  def domain!(scale, domain) do
    case domain(scale, domain) do
      {:ok, scale} -> scale
      {:error, faults} -> raise Macaw.Draw.Error, reason: faults
      scale -> scale
    end
  end

  @doc "Sets the range: the module's `range/2`, refusable as the module's is."
  @spec range(t(), term()) :: {:ok, t()} | error | t()
  def range(scale, range) when is_scale(scale), do: scale.__struct__.range(scale, range)
  def range(_scale, _range), do: Check.not_scale()

  @doc "`range/2`, answering the scale or raising `Macaw.Draw.Error`."
  @spec range!(t(), term()) :: t()
  def range!(scale, range) do
    case range(scale, range) do
      {:ok, scale} -> scale
      {:error, faults} -> raise Macaw.Draw.Error, reason: faults
      scale -> scale
    end
  end

  @doc "Sets band padding: the module's `padding/2`, identity on every scale but a band."
  @spec padding(t(), term()) :: {:ok, t()} | error | t()
  def padding(scale, p) when is_scale(scale), do: scale.__struct__.padding(scale, p)
  def padding(_scale, _p), do: Check.not_scale()

  @doc "`padding/2`, answering the scale or raising `Macaw.Draw.Error`."
  @spec padding!(t(), term()) :: t()
  def padding!(scale, p) do
    case padding(scale, p) do
      {:ok, scale} -> scale
      {:error, faults} -> raise Macaw.Draw.Error, reason: faults
      scale -> scale
    end
  end

  @doc "The range value of a domain value; total, `nil` for a value the scale cannot place."
  @spec apply(t(), term()) :: term() | nil | error
  def apply(scale, value) when is_scale(scale), do: scale.__struct__.apply(scale, value)
  def apply(_scale, _value), do: Check.not_scale()

  @doc """
  A packed column mapped through the scale in one pass, to a **pixel binary** (spec/06
  §3.3): float64 little-endian, one slot for each of the column's, each slot exactly
  `apply/2` of that slot's value as a float, and NaN where `apply/2` answers no number or
  the value is missing. No list is built and no term made a row on a linear or time scale.

  The column is a buffer of macaw_data's encoding table (its spec/01 §1.1.6): `{form,
  data}` with every slot present, `{form, data, validity}` with its bitmap (least
  significant bit first, a set bit present), or a piece `{{form, data, validity}, offset,
  count}` as `Macaw.Data.Table.packed/2` and `window/4` answer, its run the slots `offset`
  to `offset + count - 1`. `form` is `:int64` or `:float64`; a time scale reads int64
  slots as integer microseconds, and places no float. Anything else is `{:error, [{[1],
  {:type, :column}}]}`.

      iex> scale = Macaw.Draw.Scale.new!(:linear, domain: [0, 10], range: [0, 100])
      iex> pixels = Macaw.Draw.Scale.apply_column(scale, {:int64, <<5::signed-little-64, 10::signed-little-64>>})
      iex> for <<x::float-little-64 <- pixels>>, do: x
      [50.0, 100.0]
  """
  @spec apply_column(t(), term()) :: binary() | error
  def apply_column(scale, column) when is_scale(scale), do: Column.map(scale, column)
  def apply_column(_scale, _column), do: Check.not_scale()

  @doc "The domain value of a range value: continuous scales only, `nil` on the rest."
  @spec invert(t(), term()) :: term() | nil | error
  def invert(scale, value) when is_scale(scale), do: scale.__struct__.invert(scale, value)
  def invert(_scale, _value), do: Check.not_scale()

  @doc "`ticks(scale, 10)`."
  @spec ticks(t()) :: [term()] | error
  def ticks(scale), do: ticks(scale, 10)

  @doc "Representative domain values; `count` is a hint (spec/06 §1.4)."
  @spec ticks(t(), number()) :: [term()] | error
  def ticks(scale, count) when is_scale(scale), do: scale.__struct__.ticks(scale, count)
  def ticks(scale, count), do: Check.types([{scale, :scale}, {count, :number}])

  @doc "The domain extended to round values; identity where that does not apply."
  @spec nice(t()) :: t() | error
  def nice(scale) when is_scale(scale), do: scale.__struct__.nice(scale)
  def nice(_scale), do: Check.not_scale()

  @doc "A band's width; `0` on every other scale."
  @spec bandwidth(t()) :: number() | error
  def bandwidth(scale) when is_scale(scale), do: scale.__struct__.bandwidth(scale)
  def bandwidth(_scale), do: Check.not_scale()

  @doc "Sets clamping; identity where it does not apply."
  @spec clamp(t(), boolean()) :: t() | error
  def clamp(scale, clamp?) when is_scale(scale), do: scale.__struct__.clamp(scale, clamp?)
  def clamp(_scale, _clamp?), do: Check.not_scale()

  @doc """
  Sets a time scale's display zone: `Macaw.Draw.Scale.Time.zone/2` (spec/06 §8.4). Not part
  of the protocol: any other scale is `{:error, [{[], {:not_time_scale, kind}}]}`.
  """
  @spec zone(t(), term()) :: {:ok, Time.t()} | error
  def zone(%Time{} = scale, zone), do: Time.zone(scale, zone)

  def zone(scale, _zone) when is_scale(scale),
    do: {:error, [{[], {:not_time_scale, kind(scale)}}]}

  def zone(_scale, _zone), do: Check.not_scale()

  @doc "`zone/2`, answering the scale or raising `Macaw.Draw.Error`."
  @spec zone!(t(), term()) :: Time.t()
  def zone!(scale, zone) do
    case zone(scale, zone) do
      {:ok, scale} -> scale
      {:error, faults} -> raise Macaw.Draw.Error, reason: faults
    end
  end
end
