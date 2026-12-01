defmodule Macaw.Draw.Quantity do
  @moduledoc """
  Quantity display: a domain shown in the unit that fits it, its ticks on round numbers of
  that unit, and the tick format that labels them (spec/06 §19, visualize D-138, D-156).

  The vocabulary is `macaw_units`' and `macaw_format`'s: a measure
  `%{unit: code | nil, quantity: atom | nil}` completed by `Macaw.Units.Quantity.resolve/1`,
  its family under a unit system by `Macaw.Format.Quantity.family/3`, conversions by
  `Macaw.Units.Unit.convert/3` and symbols by `Macaw.Units.Unit.symbol/2`. This module only
  draws: which member of the family an axis is drawn in (`display_unit/3`), the ticks it
  places (`ticks/3`) and the `Macaw.Draw.Format` that labels them (`formatter/3`). One
  value's label is `macaw_format`'s measure default (`Macaw.Format.for_measure/2`), and a
  title's word `Macaw.Format.Quantity.label/1`.

      {:ok, scale} = Macaw.Draw.Scale.new(:linear, domain: [0, 100])
      Macaw.Draw.Quantity.ticks(scale, %{unit: "s"}, count: 5)
      #=> {:ok, [0.0, 12.0, 24.0, 36.0, 48.0, 60.0, 72.0, 84.0, 96.0]}

  A measure `resolve/1` refuses is `{:error, [{[:measure], reason}]}`, and a system none of
  `Macaw.Format.Quantity.systems/0` is `{[:system], {:unknown_system, system}}`.
  """

  alias Macaw.Format, as: MacawFormat
  alias Macaw.Format.Locale
  alias Macaw.Format.Quantity, as: Presented
  alias Macaw.Units.{Quantity, Unit}
  alias Macaw.Draw.{Format, Scale}
  alias Macaw.Draw.Scale.{Check, Linear, Log, Power, Radial, Symlog}

  @typedoc "A measure: a unit code and a quantity, either or both absent."
  @type measure :: %{optional(:unit) => String.t() | nil, optional(:quantity) => atom() | nil}
  @typedoc "A refusal: faults with their paths."
  @type error :: {:error, [Macaw.Base.Fault.t()]}

  @numeric [Linear, Power, Radial]
  @logarithmic [Log, Symlog]
  @binary ["Ki", "Mi", "Gi", "Ti"]

  # -- the display unit ------------------------------------------------------------------

  @doc "`display_unit(domain, measure, [])`."
  @spec display_unit([term()], measure()) :: {:ok, String.t() | nil} | error
  def display_unit(domain, measure), do: display_unit(domain, measure, [])

  @doc """
  The member of the system's family that fits a domain (spec/06 §19.1): the largest in
  which the domain's magnitude is at least 1, else the smallest. A unit no family holds
  under the system, a measure with no quantity, and a unit with no factor (`Cel`) keep the
  unit; at a zero magnitude a member unit is kept, else the member nearest it by factor is
  taken. A measure with no unit is `nil`. Option `:system`, `:as_posted` by default.
  """
  @spec display_unit([term()], measure(), keyword()) :: {:ok, String.t() | nil} | error
  def display_unit(domain, measure, opts) when is_list(domain) and is_list(opts) do
    with {:ok, resolved} <- resolve(measure),
         {:ok, system} <- system(opts) do
      {:ok, display(domain, resolved, system)}
    end
  end

  def display_unit(domain, measure, opts),
    do: Check.types([{domain, :list}, {measure, :map}, {opts, :list}])

  @doc "`display_unit/3`, answering the unit or raising `Macaw.Draw.Error`."
  @spec display_unit!([term()], measure(), keyword()) :: String.t() | nil
  def display_unit!(domain, measure, opts \\ []) do
    case display_unit(domain, measure, opts) do
      {:ok, unit} -> unit
      {:error, faults} -> raise Macaw.Draw.Error, reason: faults
    end
  end

  defp display(_domain, %{unit: nil}, _system), do: nil
  defp display(_domain, %{unit: unit, quantity: nil}, _system), do: unit

  defp display(domain, %{unit: unit, quantity: quantity}, system),
    do: choose(family(quantity, unit, system), unit, magnitude(domain))

  defp choose([], unit, _magnitude), do: unit
  defp choose([member], _unit, _magnitude), do: member

  defp choose(family, unit, magnitude) do
    cond do
      factor(unit) == nil -> unit
      magnitude != 0 -> fit(family, magnitude, unit)
      in_family?(family, unit) -> unit
      true -> Enum.min_by(family, &nearness(unit, &1))
    end
  end

  defp nearness(unit, member) do
    case convert(1, unit, member) do
      v when is_number(v) and v > 0 -> abs(:math.log10(v))
      _ -> :infinity
    end
  end

  # The largest member the magnitude fills to at least 1, else the smallest.
  defp fit([smallest | _] = family, magnitude, unit) do
    family
    |> Enum.filter(&((convert(magnitude, unit, &1) || 0) >= 1))
    |> List.last(smallest)
  end

  # -- ticks ---------------------------------------------------------------------------

  @doc "`ticks(scale, measure, [])`."
  @spec ticks(struct(), measure()) :: {:ok, [number()] | nil} | error
  def ticks(scale, measure), do: ticks(scale, measure, [])

  @doc """
  The ticks of a realized scale in a measure whose display unit is not its unit (spec/06
  §19.2): `Scale.ticks/2` at `count:` (default 10) over the domain converted into the
  display unit, each converted back to be placed. `{:ok, nil}`, the scale's own ticks, when
  the display unit is the unit, with no unit or quantity, for a currency, and on any scale
  but `Linear`, `Power` and `Radial`.
  """
  @spec ticks(struct(), measure(), keyword()) :: {:ok, [number()] | nil} | error
  def ticks(%module{domain: domain} = scale, measure, opts)
      when module in @numeric and is_list(opts) do
    with {:ok, resolved} <- resolve(measure),
         {:ok, system} <- system(opts),
         {:ok, count} <- count(opts) do
      case resolved do
        %{unit: nil} ->
          {:ok, nil}

        %{quantity: q} when q in [nil, :currency] ->
          {:ok, nil}

        %{unit: unit} ->
          case rounds(scale, unit, display(domain, resolved, system), count) do
            [] -> {:ok, nil}
            pairs -> {:ok, Enum.map(pairs, &elem(&1, 0))}
          end
      end
    end
  end

  def ticks(scale, measure, opts) when is_struct(scale) and is_list(opts) do
    with {:ok, _resolved} <- resolve(measure), {:ok, _system} <- system(opts), do: {:ok, nil}
  end

  def ticks(scale, measure, opts),
    do: Check.types([{scale, :scale}, {measure, :map}, {opts, :list}])

  @doc "`ticks/3`, answering the ticks or raising `Macaw.Draw.Error`."
  @spec ticks!(struct(), measure(), keyword()) :: [number()] | nil
  def ticks!(scale, measure, opts \\ []) do
    case ticks(scale, measure, opts) do
      {:ok, ticks} -> ticks
      {:error, faults} -> raise Macaw.Draw.Error, reason: faults
    end
  end

  # The round ticks of the domain in the display unit, each `{placed, round}`: where it is
  # placed in the data's unit and the display-unit number it labels.
  defp rounds(_scale, unit, unit, _count), do: []

  defp rounds(%{domain: domain} = scale, unit, display, count) do
    converted = for d <- domain, is_number(d), v = convert(d, unit, display), is_number(v), do: v

    with [_, _] <- converted,
         {:ok, inside} <- Scale.domain(scale, converted),
         ticks when is_list(ticks) <- Scale.ticks(inside, count) do
      for round <- ticks,
          placed = convert(round, display, unit),
          is_number(placed),
          do: {placed, round}
    else
      _ -> []
    end
  end

  # -- the tick format ---------------------------------------------------------------------

  @doc "`formatter(scale, measure, [])`."
  @spec formatter(struct(), measure()) :: {:ok, Format.t() | nil} | error
  def formatter(scale, measure), do: formatter(scale, measure, [])

  @doc """
  The tick format of a realized scale in a measure (spec/06 §19.3): every tick in the
  display unit by one notation and the unit's suffix on `Linear`, `Power` and `Radial`;
  each tick in its own unit by per-value SI on `Log` and `Symlog`; money for a currency;
  `Macaw.Draw.Format.for_scale/2` on any other scale. A placed tick of `ticks/3` at the
  same scale, measure, count and system is labeled with its round number. Options
  `:count`, `:locale` and `:system`.
  """
  @spec formatter(struct(), measure(), keyword()) :: {:ok, Format.t() | nil} | error
  def formatter(scale, measure, opts) when is_struct(scale) and is_list(opts) do
    with {:ok, resolved} <- resolve(measure),
         {:ok, system} <- system(opts),
         {:ok, count} <- count(opts),
         {:ok, locale} <- Format.locale(opts) do
      quantity_format(scale, resolved, system, count, locale || Locale.english(), opts)
    end
  end

  def formatter(scale, measure, opts),
    do: Check.types([{scale, :scale}, {measure, :map}, {opts, :list}])

  @doc "`formatter/3`, answering the format or raising `Macaw.Draw.Error`."
  @spec formatter!(struct(), measure(), keyword()) :: Format.t() | nil
  def formatter!(scale, measure, opts \\ []) do
    case formatter(scale, measure, opts) do
      {:ok, format} -> format
      {:error, faults} -> raise Macaw.Draw.Error, reason: faults
    end
  end

  defp quantity_format(%module{domain: domain} = scale, resolved, system, count, locale, opts)
       when module in @numeric do
    case resolved do
      %{unit: nil} ->
        Format.for_scale(scale, opts)

      %{unit: unit, quantity: :currency} ->
        numbers = Enum.filter(domain, &is_number/1)
        money(notation(:count, numbers), unit, locale)

      %{unit: unit, quantity: quantity} ->
        display = display(domain, resolved, system)
        scaled = for d <- domain, is_number(d), v = scale(d, unit, display), is_number(v), do: v

        with {:ok, number} <- measure_format(notation(quantity, scaled), locale) do
          spec = %{
            mode: :unit,
            unit: unit,
            display: display,
            number: number,
            suffix: suffix_of(display)
          }

          labels =
            Map.new(rounds(scale, unit, display, count), fn {placed, round} ->
              {placed, written(%{spec | unit: display}, round)}
            end)

          {:ok, %Format{kind: :quantity, format: spec, labels: labels}}
        end
    end
  end

  defp quantity_format(%module{} = scale, resolved, system, _count, locale, opts)
       when module in @logarithmic do
    case resolved do
      %{unit: nil} ->
        Format.for_scale(scale, opts)

      %{unit: unit, quantity: :currency} ->
        money(:si, unit, locale)

      %{unit: posted, quantity: quantity} = resolved ->
        with {:ok, number} <- measure_format(:si, locale) do
          base = log_unit(scale, resolved, system)

          spec = %{
            mode: :log,
            unit: posted,
            display: base,
            decades: decades(quantity, base),
            number: number
          }

          {:ok, %Format{kind: :quantity, format: spec}}
        end
    end
  end

  defp quantity_format(scale, _resolved, _system, _count, _locale, opts),
    do: Format.for_scale(scale, opts)

  defp measure_format(notation, locale) do
    case MacawFormat.for_measure(%{}, notation: notation, locale: locale) do
      {:ok, format} -> {:ok, format}
      {:error, faults} -> {:error, faults}
    end
  end

  # Money on an axis: the locale's symbol before the number and after its sign, or the
  # code after the number for a code the locale has no symbol for.
  defp money(notation, unit, locale) do
    code = Unit.currency(unit)

    with {:ok, number} <- measure_format(notation, locale) do
      symbol = if is_binary(code), do: Map.get(locale.symbols, code)
      spec = %{mode: :money, code: code, symbol: symbol, number: number}
      {:ok, %Format{kind: :quantity, format: spec}}
    end
  end

  @doc false
  # A value by a quantity format's spec (spec/06 §19.3); `Macaw.Draw.Format.write/2`'s for
  # the `:quantity` kind. A value that is no number is `to_string/1`.
  @spec written(map(), term()) :: String.t()
  def written(%{mode: :unit, unit: unit, display: display, number: n, suffix: s}, v)
      when is_number(v) do
    case scale(v, unit, display) do
      scaled when is_number(scaled) -> MacawFormat.measure(n, scaled) <> s
      _ -> Format.plain(v)
    end
  end

  def written(%{mode: :log, unit: posted, display: base, decades: decades, number: n}, v)
      when is_number(v) do
    in_base = scale(v, posted, base)

    unit =
      if v == 0 or decades == [] or not is_number(in_base),
        do: base,
        else: fit(decades, abs(in_base), base)

    case scale(v, posted, unit) do
      scaled when is_number(scaled) -> MacawFormat.measure(n, scaled) <> suffix_of(unit)
      _ -> Format.plain(v)
    end
  end

  def written(%{mode: :money, code: code, symbol: symbol, number: n}, v) when is_number(v) do
    case {MacawFormat.measure(n, v), symbol} do
      {"-" <> magnitude, symbol} when is_binary(symbol) -> "-" <> symbol <> magnitude
      {label, nil} -> label <> " " <> Format.plain(code)
      {label, symbol} -> symbol <> label
    end
  end

  def written(_spec, v), do: Format.plain(v)

  # -- suffix ----------------------------------------------------------------------------

  @doc """
  What follows a number written in a unit: its symbol after a space, `%`, `°` and a symbol
  beginning with `/` directly, and `""` for `nil` or an empty symbol; `{:error, reason}`
  of `Macaw.Units.Unit.symbol/2` for a code that does not read.

      iex> Macaw.Draw.Quantity.suffix("Cel")
      " °C"
      iex> Macaw.Draw.Quantity.suffix("{request}/s")
      "/s"
  """
  @spec suffix(String.t() | nil) :: String.t() | {:error, term()}
  def suffix(nil), do: ""

  def suffix(code) when is_binary(code) do
    case Unit.symbol(code) do
      {:ok, symbol} -> join(symbol)
      {:error, reason} -> {:error, reason}
    end
  end

  def suffix(_code), do: {:error, [{[], {:type, :unit}}]}

  @doc "`suffix/1`, answering the suffix or raising `Macaw.Draw.Error`."
  @spec suffix!(String.t() | nil) :: String.t()
  def suffix!(code) do
    case suffix(code) do
      {:error, [{_, _} | _] = faults} -> raise Macaw.Draw.Error, reason: faults
      {:error, reason} -> raise Macaw.Draw.Error, reason: [{[], reason}]
      suffix -> suffix
    end
  end

  defp suffix_of(code) do
    case suffix(code) do
      text when is_binary(text) -> text
      _ -> ""
    end
  end

  defp join(""), do: ""
  defp join("%"), do: "%"
  defp join("°"), do: "°"
  defp join("/" <> _ = symbol), do: symbol
  defp join(symbol), do: " " <> symbol

  # -- helpers ---------------------------------------------------------------------------

  defp resolve(measure) when is_map(measure) do
    case Quantity.resolve(measure) do
      {:ok, resolved} -> {:ok, resolved}
      {:error, reason} -> {:error, [{[:measure], reason}]}
    end
  end

  defp resolve(_measure), do: {:error, [{[:measure], {:type, :measure}}]}

  defp system(opts) do
    system = Keyword.get(opts, :system, :as_posted)

    if system in Presented.systems(),
      do: {:ok, system},
      else: {:error, [{[:system], {:unknown_system, system}}]}
  end

  defp count(opts) do
    case Keyword.get(opts, :count, 10) do
      n when is_number(n) -> {:ok, Check.count(n)}
      _ -> {:error, [{[:count], {:type, :number}}]}
    end
  end

  defp family(quantity, unit, system) do
    case Presented.family(quantity, unit, system) do
      {:ok, family} -> family
      _ -> []
    end
  end

  defp factor(unit) do
    case Unit.factor(unit) do
      {:ok, factor} -> factor
      _ -> nil
    end
  end

  defp convert(value, from, to) do
    case Unit.convert(value, from, to) do
      {:ok, v} -> v
      _ -> nil
    end
  end

  defp scale(value, unit, unit), do: value
  defp scale(value, unit, display), do: convert(value, unit, display)

  defp magnitude(domain),
    do: domain |> Enum.filter(&is_number/1) |> Enum.map(&abs/1) |> Enum.max(fn -> 0 end)

  defp in_family?(family, unit), do: Enum.any?(family, &(shape(&1) == shape(unit)))

  # A unit's atoms and exponents, prefixes aside but a binary one kept apart: `kBy` and `By`
  # are one shape, `MiBy` another.
  defp shape(unit) do
    case Unit.parse(unit) do
      {:ok, components} ->
        components
        |> Enum.filter(& &1.atom)
        |> Enum.map(&{&1.atom, &1.exponent, &1.prefix in @binary})
        |> Enum.sort()

      _ ->
        unit
    end
  end

  # The family members a power of ten from the unit, which a log axis's ticks land on as
  # round numbers: `ms` to `s`, never `s` to `min`.
  defp decades(nil, _unit), do: []

  defp decades(quantity, unit) do
    case factor(unit) do
      {n, d} ->
        for member <- family(quantity, unit, :as_posted),
            {mn, md} <- [factor(member)],
            power_of_ten?(mn * d, md * n),
            do: member

      _affine_or_pi ->
        []
    end
  end

  # The unit a log axis's ticks are written from: the data's, unless the system shows the
  # quantity in another family, then the display unit of the domain there.
  defp log_unit(_scale, %{unit: unit}, :as_posted), do: unit
  defp log_unit(_scale, %{quantity: nil, unit: unit}, _system), do: unit

  defp log_unit(%{domain: domain}, %{unit: unit, quantity: quantity} = resolved, system) do
    if in_family?(family(quantity, unit, system), unit),
      do: unit,
      else: display(domain, resolved, system)
  end

  defp power_of_ten?(n, d) when is_integer(n) and is_integer(d) and n > 0 and d > 0 do
    g = Integer.gcd(n, d)
    {n, d} = {div(n, g), div(d, g)}
    (n == 1 and ten?(d)) or (d == 1 and ten?(n))
  end

  defp power_of_ten?(_n, _d), do: false

  defp ten?(1), do: true
  defp ten?(n), do: rem(n, 10) == 0 and ten?(div(n, 10))

  # A count is SI from a thousand, one prefix for the axis; everything else as the
  # magnitude of its scaled domain calls for.
  defp notation(:count, domain) do
    case Format.notation(domain) do
      :grouped -> {:si, 3}
      notation -> notation
    end
  end

  defp notation(_quantity, domain), do: Format.notation(domain)
end
