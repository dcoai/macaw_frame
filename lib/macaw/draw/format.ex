defmodule Macaw.Draw.Format do
  @moduledoc """
  The tick format derived from a realized scale, as data (spec/06 §18).

  A realized scale knows its domain and its tick count, so it knows how its ticks should
  read: `for_scale/2` answers `%Macaw.Draw.Format{kind, format, zone, labels}`, `kind` one
  of `:time`, `:number` and `:quantity`, `format` the `macaw_data` struct that writes a
  value (`Macaw.Data.Format.Time` or `Macaw.Data.Format.Measure`), `zone` a time scale's
  display zone, and `labels` the round-number labels of a quantity's placed ticks
  (`Macaw.Draw.Quantity`, spec/06 §19.3). It holds no function, so two derivations from one
  scale, count and locale are equal, and a compiled frame's axes can be compared.

  `Macaw.Draw` never writes digits itself: every label is `macaw_data`'s
  (`Macaw.Data.Format.time/2` or `measure/2`).

  - **Time:** one strftime pattern for every tick, from the span and the interval
    (`time_pattern/2`).
  - **Numbers:** one notation for the axis from the domain's magnitude (`notation/1`):
    `:plain` below 1,000, `:grouped` below a million, `{:si, e}` from a million, one SI
    prefix for every tick; `Log` and `Symlog` take `:si`, each value its own prefix, once
    the domain reaches a million.
  """

  alias Macaw.Data.Format, as: DataFormat
  alias Macaw.Data.Format.Locale
  alias Macaw.Draw.Scale
  alias Macaw.Draw.Scale.{Check, Linear, Log, Power, Radial, Symlog, Time}

  defstruct [:kind, :format, zone: nil, labels: %{}]

  @type t :: %__MODULE__{
          kind: :time | :number | :quantity,
          format: DataFormat.Time.t() | DataFormat.Measure.t() | nil,
          zone: String.t() | nil,
          labels: %{optional(number()) => String.t()}
        }
  @typedoc "A refusal: faults with their paths."
  @type error :: {:error, [Macaw.Layers.Fault.t()]}

  @day 86_400
  @prefixes [24, 21, 18, 15, 12, 9, 6]

  @doc "`for_scale(scale, [])`."
  @spec for_scale(Scale.t()) :: {:ok, t() | nil} | error
  def for_scale(scale), do: for_scale(scale, [])

  @doc """
  The tick format of a realized scale (spec/06 §18.2): `{:ok, format}` for a time or a
  numeric scale, `{:ok, nil}` for one whose ticks take the default label, or
  `{:error, faults}`. Options: `:count`, the tick count (default 10), and `:locale`, a
  `Macaw.Data.Format.Locale` (English by default).
  """
  @spec for_scale(Scale.t(), keyword()) :: {:ok, t() | nil} | error
  def for_scale(scale, opts) when is_struct(scale) and is_list(opts) do
    with {:ok, locale} <- locale(opts),
         {:ok, count} <- count(opts) do
      derive(scale, count, locale)
    end
  end

  def for_scale(scale, opts), do: Check.types([{scale, :scale}, {opts, :list}])

  @doc "`for_scale/2`, answering the format or raising `Macaw.Draw.Error`."
  @spec for_scale!(Scale.t(), keyword()) :: t() | nil
  def for_scale!(scale, opts \\ []) do
    case for_scale(scale, opts) do
      {:ok, format} -> format
      {:error, faults} -> raise Macaw.Draw.Error, reason: faults
    end
  end

  defp derive(%Time{domain: [d0, d1], zone: zone}, count, locale) do
    with {:ok, pattern} <- time_pattern([d0, d1], count: count),
         {:ok, format} <- DataFormat.parse_time(pattern, locale_opt(locale)) do
      {:ok, %__MODULE__{kind: :time, format: format, zone: zone}}
    end
  end

  defp derive(%Time{}, _count, _locale), do: {:ok, nil}

  defp derive(%module{domain: domain}, _count, locale) when module in [Linear, Power, Radial],
    do: number(notation(domain), locale)

  defp derive(%module{domain: domain}, _count, locale) when module in [Log, Symlog] do
    case notation(domain) do
      {:si, _e} -> number(:si, locale)
      notation -> number(notation, locale)
    end
  end

  defp derive(_scale, _count, _locale), do: {:ok, nil}

  @doc false
  # The measure default with no measure, writing a notation (macaw_data spec/05 §6).
  @spec number(DataFormat.Measure.notation() | {:error, term()}, Locale.t()) :: {:ok, t()} | error
  def number({:error, _} = error, _locale), do: error

  def number(notation, locale) do
    with {:ok, format} <- DataFormat.for_measure(%{}, [notation: notation] ++ locale_opt(locale)),
         do: {:ok, %__MODULE__{kind: :number, format: format}}
  end

  @doc "`time_pattern(domain, [])`."
  @spec time_pattern([term()]) :: {:ok, String.t()} | error
  def time_pattern(domain), do: time_pattern(domain, [])

  @doc """
  The strftime pattern for a time domain `[t0, t1]` (any of a time scale's values, either
  order) by its span and the interval `count:` ticks use over it (spec/06 §18.2):
  `{:ok, pattern}`, or a fault at `[i]` for an element that is no time value.

      iex> Macaw.Draw.Format.time_pattern([~D[2024-01-01], ~D[2024-03-01]])
      {:ok, "%b %d"}
  """
  @spec time_pattern([term()], keyword()) :: {:ok, String.t()} | error
  def time_pattern([t0, t1], opts) when is_list(opts) do
    with {:ok, count} <- count(opts) do
      case {seconds(t0), seconds(t1)} do
        {a, b} when is_number(a) and is_number(b) ->
          span = abs(b - a)
          {unit, _n} = Time.interval(span, count)
          {:ok, pattern(span, unit)}

        {a, b} ->
          {:error, for({s, i} <- [{a, 0}, {b, 1}], not is_number(s), do: {[i], {:type, :time}})}
      end
    end
  end

  def time_pattern(domain, opts), do: Check.types([{domain, :pair}, {opts, :list}])

  defp pattern(span, unit) do
    sub_day? = unit in [:second, :minute, :hour]

    cond do
      span <= @day and unit == :second -> "%H:%M:%S"
      span <= @day -> "%H:%M"
      span <= 7 * @day and sub_day? -> "%a %H:%M"
      span <= 7 * @day -> "%a %d"
      span <= 92 * @day and sub_day? -> "%b %d %H:%M"
      span <= 92 * @day -> "%b %d"
      unit == :year -> "%Y"
      true -> "%b %Y"
    end
  end

  @doc """
  The notation a numeric domain's magnitude, its greatest `|d|`, calls for: `:plain` below
  1,000, `:grouped` below a million, else `{:si, e}`, `e` the exponent of the largest SI
  prefix from `M` to `Y` not above it. Elements that are no number are passed over.

      iex> Macaw.Draw.Format.notation([0, 2_500_000])
      {:si, 6}
  """
  @spec notation([term()]) :: :plain | :grouped | {:si, 6..24} | error
  def notation(domain) when is_list(domain) do
    magnitude = domain |> Enum.filter(&is_number/1) |> Enum.map(&abs/1) |> Enum.max(fn -> 0 end)

    cond do
      magnitude < 1_000 -> :plain
      magnitude < 1_000_000 -> :grouped
      true -> {:si, Enum.find(@prefixes, 6, &(magnitude >= :math.pow(10, &1)))}
    end
  end

  def notation(_domain), do: Check.bad(:list)

  @doc """
  A value written by a derived format: a time by its pattern in the format's zone, a
  number by its notation, a quantity's placed tick by its round number's label. Never
  raises: a value of the wrong kind is written by `to_string/1`, or inspected.
  """
  @spec write(t(), term()) :: String.t()
  def write(%__MODULE__{labels: labels} = format, value) when is_map_key(labels, value),
    do: if(is_binary(labels[value]), do: labels[value], else: written(format, value))

  def write(%__MODULE__{} = format, value), do: written(format, value)
  def write(_format, value), do: plain(value)

  defp written(%__MODULE__{kind: :time, format: %DataFormat.Time{} = f, zone: zone}, value) do
    case shown(value, zone) do
      %DateTime{} = dt -> DataFormat.time(f, dt)
      _ -> plain(value)
    end
  end

  defp written(%__MODULE__{kind: :quantity, format: spec}, value) when is_map(spec),
    do: Macaw.Draw.Quantity.written(spec, value)

  defp written(%__MODULE__{format: %DataFormat.Measure{} = f}, value) when is_number(value),
    do: DataFormat.measure(f, value)

  defp written(_format, value), do: plain(value)

  # A time value as its axis shows it, in the zone (spec/06 §8.4).
  defp shown(value, zone) do
    with %Time{} = scale <- %Time{zone: zone},
         %DateTime{} = dt <- utc(value) do
      case Time.local(scale, dt) do
        %DateTime{} = local -> local
        _ -> dt
      end
    end
  end

  defp utc(%DateTime{} = dt), do: dt
  defp utc(%NaiveDateTime{} = n), do: n |> DateTime.from_naive("Etc/UTC") |> ok()
  defp utc(%Date{} = d), do: d |> DateTime.new(~T[00:00:00]) |> ok()
  defp utc(us) when is_integer(us), do: us |> DateTime.from_unix(:microsecond) |> ok()
  defp utc(_value), do: nil

  defp ok({:ok, v}), do: v
  defp ok(_), do: nil

  @doc false
  # Anything as text, never a raise.
  @spec plain(term()) :: String.t()
  def plain(value) when is_binary(value), do: value

  def plain(value) do
    case String.Chars.impl_for(value) do
      nil -> inspect(value)
      _impl when is_list(value) -> inspect(value)
      _impl -> Kernel.to_string(value)
    end
  end

  defp seconds(%DateTime{} = dt), do: DateTime.to_unix(dt, :microsecond) / 1_000_000

  defp seconds(%NaiveDateTime{} = n),
    do: NaiveDateTime.diff(n, ~N[1970-01-01 00:00:00], :microsecond) / 1_000_000

  defp seconds(%Date{} = d), do: Date.diff(d, ~D[1970-01-01]) * @day
  defp seconds(us) when is_integer(us), do: us / 1_000_000
  defp seconds(_value), do: nil

  @doc false
  @spec locale(keyword()) :: {:ok, Locale.t() | nil} | error
  def locale(opts) do
    case Keyword.get(opts, :locale) do
      nil -> {:ok, nil}
      %Locale{} = locale -> {:ok, locale}
      _other -> {:error, [{[:locale], {:type, :locale}}]}
    end
  end

  defp locale_opt(nil), do: []
  defp locale_opt(locale), do: [locale: locale]

  defp count(opts) do
    case Keyword.get(opts, :count, 10) do
      n when is_number(n) -> {:ok, Check.count(n)}
      _other -> {:error, [{[:count], {:type, :number}}]}
    end
  end
end
