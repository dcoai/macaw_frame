defmodule Macaw.Draw.Scale.Time do
  @moduledoc """
  A continuous scale over instants, with calendar ticks and a display zone (spec/06 §8).

  **Values.** A domain bound or an `apply/2` argument is a `DateTime`, a `NaiveDateTime`
  (read as UTC), a `Date` (midnight UTC) or an integer, microseconds since the Unix epoch,
  which is what a packed time column holds. Each reduces to Unix microseconds and no
  precision is discarded: two readings 400 ms apart map to distinct positions. Any other
  value applies to `nil`. `apply_instants/2` maps a column of integer instants in one call,
  the domain's ends reduced once.

  **Ticks** follow d3-time: an interval (seconds, minutes, hours, days, weeks, months,
  years or a multiple of years, `interval/2`) is chosen so that about `count` ticks fit the
  domain, and every tick sits on a boundary of that interval inside the domain.

  **The display zone** (`zone/2`) is an IANA name, looked up in the host's
  `Calendar.TimeZoneDatabase`. It changes where ticks fall and how values show, never where
  a value is drawn: boundaries are read in the zone's local calendar, and `ticks/2`,
  `nice/1` and `invert/2` answer `DateTime` values in the zone, UTC without one. An unknown
  zone is refused as a value, never a fallback to UTC.
  """

  @behaviour Macaw.Draw.Scale.Behaviour

  alias Macaw.Draw.Scale.Check

  defstruct domain: nil, range: [0, 1], clamp?: false, zone: nil

  @typedoc "A time value the scale reads (spec/06 §8.2)."
  @type value :: DateTime.t() | NaiveDateTime.t() | Date.t() | integer()

  @type t :: %__MODULE__{
          domain: [value()] | nil,
          range: [number()],
          clamp?: boolean(),
          zone: Calendar.time_zone() | nil
        }

  @typedoc "A refusal: faults with their paths."
  @type error :: {:error, [Macaw.Layers.Fault.t()]}

  @typedoc "Why the host's time zone database cannot show a zone."
  @type zone_error :: :time_zone_not_found | :utc_only_time_zone_database

  @typedoc "A tick interval: a unit and how many of it make one step."
  @type interval ::
          {:second | :minute | :hour | :day | :week | :month | :year, pos_integer()}

  # The candidate intervals in ascending order, with the seconds one step spans (calendar
  # units at their nominal length: 30-day months, 365-day years). Beyond the last row a
  # multi-year interval is the tick rule's step over years.
  @intervals [
    {{:second, 1}, 1},
    {{:second, 5}, 5},
    {{:second, 15}, 15},
    {{:second, 30}, 30},
    {{:minute, 1}, 60},
    {{:minute, 5}, 300},
    {{:minute, 15}, 900},
    {{:minute, 30}, 1800},
    {{:hour, 1}, 3600},
    {{:hour, 3}, 10_800},
    {{:hour, 6}, 21_600},
    {{:hour, 12}, 43_200},
    {{:day, 1}, 86_400},
    {{:day, 2}, 172_800},
    {{:week, 1}, 604_800},
    {{:month, 1}, 2_592_000},
    {{:month, 3}, 7_776_000},
    {{:year, 1}, 31_536_000}
  ]

  @year_seconds 31_536_000
  @us 1_000_000
  @day_us 86_400 * @us

  # The instants a `DateTime` holds, 0000-01-01 to 9999-12-31, in Unix microseconds.
  @min_us -62_167_219_200 * @us
  @max_us 253_402_300_799 * @us + 999_999

  @doc "A time scale with no domain and no zone."
  @spec new() :: t()
  def new, do: %__MODULE__{}

  @doc """
  Sets the domain, two time values (spec/06 §8.2): `{:ok, scale}`, or `{:error, faults}`
  with `{[i], {:type, :time}}` for an element of another kind.
  """
  @impl true
  @spec domain(t(), term()) :: {:ok, t()} | error
  def domain(%__MODULE__{} = scale, [d0, d1]) do
    case for {d, i} <- [{d0, 0}, {d1, 1}], not time?(d), do: {[i], {:type, :time}} do
      [] -> {:ok, %{scale | domain: [d0, d1]}}
      faults -> {:error, faults}
    end
  end

  def domain(%__MODULE__{}, _domain), do: Check.bad(:pair)
  def domain(_scale, _domain), do: Check.not_scale()

  @doc "`domain/2`, answering the scale or raising `Macaw.Draw.Error`."
  @spec domain!(t(), term()) :: t()
  def domain!(scale, domain) do
    case domain(scale, domain) do
      {:ok, scale} -> scale
      {:error, faults} -> raise Macaw.Draw.Error, reason: faults
    end
  end

  @doc "Sets the range, two numbers: `{:ok, scale}` or `{:error, faults}`."
  @impl true
  @spec range(t(), term()) :: {:ok, t()} | error
  def range(%__MODULE__{} = scale, range) do
    with {:ok, pair} <- Check.pair(range), do: {:ok, %{scale | range: pair}}
  end

  def range(_scale, _range), do: Check.not_scale()

  @doc "`range/2`, answering the scale or raising `Macaw.Draw.Error`."
  @spec range!(t(), term()) :: t()
  def range!(scale, range) do
    case range(scale, range) do
      {:ok, scale} -> scale
      {:error, faults} -> raise Macaw.Draw.Error, reason: faults
    end
  end

  @doc "Sets clamping; answers the struct."
  @impl true
  @spec clamp(t(), boolean()) :: t() | error
  def clamp(%__MODULE__{} = scale, clamp?) when is_boolean(clamp?), do: %{scale | clamp?: clamp?}
  def clamp(%__MODULE__{}, _clamp?), do: Check.bad(:boolean)
  def clamp(_scale, _clamp?), do: Check.not_scale()

  @doc """
  Sets the display zone: an IANA name such as `"America/New_York"`, or `nil` for UTC
  (spec/06 §8.4). `{:ok, scale}`, or `{:error, [{[], {:zone, name, reason}}]}` when the
  host's `Calendar.TimeZoneDatabase` does not know the name or the host has none: never a
  silent fallback to UTC.
  """
  @spec zone(t(), term()) :: {:ok, t()} | error
  def zone(%__MODULE__{} = scale, nil), do: {:ok, %{scale | zone: nil}}

  def zone(%__MODULE__{} = scale, zone) when is_binary(zone) do
    case check_zone(zone) do
      :ok -> {:ok, %{scale | zone: zone}}
      {:error, reason} -> {:error, [{[], {:zone, zone, reason}}]}
    end
  end

  def zone(%__MODULE__{}, _zone), do: Check.bad(:string)
  def zone(_scale, _zone), do: Check.not_scale()

  @doc "`zone/2`, answering the scale or raising `Macaw.Draw.Error`."
  @spec zone!(t(), term()) :: t()
  def zone!(scale, zone) do
    case zone(scale, zone) do
      {:ok, scale} -> scale
      {:error, faults} -> raise Macaw.Draw.Error, reason: faults
    end
  end

  @doc """
  Whether the host's time zone database can show `zone`: `:ok`, or
  `{:error, :time_zone_not_found}` or `{:error, :utc_only_time_zone_database}` (a host
  with no database configured). A name that is no string is not found.
  """
  @spec check_zone(term()) :: :ok | {:error, zone_error()}
  def check_zone(zone) when is_binary(zone) do
    case DateTime.shift_zone(~U[2000-01-01 00:00:00Z], zone) do
      {:ok, _shifted} -> :ok
      {:error, reason} -> {:error, reason}
    end
  end

  def check_zone(_zone), do: {:error, :time_zone_not_found}

  @doc """
  A value as the scale shows it: a time value reduced as `apply/2` reduces it and shifted
  to the scale's zone, or the value itself when the scale has none or it is no time value.
  """
  @spec local(t(), term()) :: term() | error
  def local(%__MODULE__{zone: nil}, value), do: value

  def local(%__MODULE__{zone: zone}, value) do
    case {zone_ok(zone), micros(value)} do
      {{:error, reason}, _us} -> {:error, [{[], {:zone, zone, reason}}]}
      {:ok, nil} -> value
      {:ok, us} -> value |> as_datetime(us) |> shift(zone)
    end
  end

  def local(_scale, _value), do: Check.not_scale()

  # A time value as a UTC `DateTime` of its own precision: a `DateTime` as it is, a
  # `NaiveDateTime` read as UTC, a `Date` at midnight, an integer at microseconds.
  defp as_datetime(%DateTime{} = dt, _us), do: dt
  defp as_datetime(%NaiveDateTime{microsecond: {_, p}}, us), do: to_datetime(us, p)
  defp as_datetime(%Date{}, us), do: to_datetime(us, 0)
  defp as_datetime(_us_value, us), do: to_datetime(us, 6)

  @doc """
  The position of a time value: linear interpolation over Unix microseconds, clamping `t`
  when the scale clamps; `nil` for a value that is no time value or a scale with no
  domain. An integer is microseconds since the epoch, and builds no struct.
  """
  @impl true
  @spec apply(t(), term()) :: float() | nil | error
  def apply(%__MODULE__{domain: [d0, d1], range: [r0, r1], clamp?: clamp?}, value)
      when is_number(r0) and is_number(r1) do
    with v when is_integer(v) <- micros(value),
         t0 when is_integer(t0) <- micros(d0),
         t1 when is_integer(t1) <- micros(d1) do
      position(v, t0, t1, r0, r1, clamp?)
    end
  end

  def apply(%__MODULE__{}, _value), do: nil
  def apply(_scale, _value), do: Check.not_scale()

  @doc """
  A column of integer microseconds mapped in one call, `nil` where a reading is missing:
  each element exactly `apply/2` of it, the domain's ends reduced once for the list
  (spec/06 §8.2).
  """
  @spec apply_instants(t(), [integer() | nil]) :: [float() | nil] | error
  def apply_instants(%__MODULE__{domain: [d0, d1], range: [r0, r1], clamp?: clamp?} = scale, list)
      when is_list(list) and is_number(r0) and is_number(r1) do
    case {micros(d0), micros(d1)} do
      {t0, t1} when is_integer(t0) and is_integer(t1) and t0 != t1 ->
        instants(list, scale, t0, t1 - t0, r0, r1 - r0, clamp?)

      _ ->
        Enum.map(list, &__MODULE__.apply(scale, &1))
    end
  end

  def apply_instants(%__MODULE__{} = scale, list) when is_list(list),
    do: Enum.map(list, &__MODULE__.apply(scale, &1))

  def apply_instants(scale, list), do: Check.types([{scale, {:scale, __MODULE__}}, {list, :list}])

  @doc false
  # The domain's ends in integer microseconds, `nil` for a domain with no instant at an end:
  # what a packed column maps against (`Macaw.Draw.Scale.apply_column/2`).
  @spec domain_us(t()) :: {integer(), integer()} | nil
  def domain_us(%__MODULE__{domain: [d0, d1]}) do
    case {micros(d0), micros(d1)} do
      {t0, t1} when is_integer(t0) and is_integer(t1) -> {t0, t1}
      _ -> nil
    end
  end

  def domain_us(_scale), do: nil

  @doc false
  # The microseconds a `DateTime` holds, least and greatest: an integer instant outside
  # them is placed nowhere (§8.2).
  @spec us_bounds() :: {integer(), integer()}
  def us_bounds, do: {@min_us, @max_us}

  # The column's loop: the arithmetic of `position/6` with the ends' differences taken once,
  # which are the same doubles `position/6` computes.
  defp instants([], _scale, _t0, _span, _r0, _width, _clamp?), do: []

  defp instants([us | rest], scale, t0, span, r0, width, false) when is_integer(us),
    do: [r0 + (us - t0) / span * width | instants(rest, scale, t0, span, r0, width, false)]

  defp instants([us | rest], scale, t0, span, r0, width, true) when is_integer(us),
    do: [
      r0 + Check.clamp((us - t0) / span, 0, 1) * width
      | instants(rest, scale, t0, span, r0, width, true)
    ]

  defp instants([value | rest], scale, t0, span, r0, width, clamp?),
    do: [__MODULE__.apply(scale, value) | instants(rest, scale, t0, span, r0, width, clamp?)]

  defp position(_v, t0, t1, r0, r1, _clamp?) when t0 == t1, do: r0 + 0.5 * (r1 - r0)
  defp position(v, t0, t1, r0, r1, false), do: r0 + (v - t0) / (t1 - t0) * (r1 - r0)

  defp position(v, t0, t1, r0, r1, true),
    do: r0 + Check.clamp((v - t0) / (t1 - t0), 0, 1) * (r1 - r0)

  @doc """
  The instant of a range value, a `DateTime` in the scale's zone (UTC without one) at
  microsecond precision; never clamps. `nil` for a value that is no number, a scale with
  no domain, or an instant past the years a `DateTime` holds.
  """
  @impl true
  @spec invert(t(), term()) :: DateTime.t() | nil | error
  def invert(%__MODULE__{domain: [d0, d1], range: [r0, r1], zone: zone}, value)
      when is_number(value) and is_number(r0) and is_number(r1) do
    with t0 when is_integer(t0) <- micros(d0),
         t1 when is_integer(t1) <- micros(d1),
         :ok <- zone_ok(zone) do
      us = round(t0 + Macaw.Draw.Scale.Behaviour.normalize(value, r0, r1) * (t1 - t0))

      if us >= @min_us and us <= @max_us,
        do: instant(us, zone)
    else
      _ -> nil
    end
  end

  def invert(%__MODULE__{}, _value), do: nil
  def invert(_scale, _value), do: Check.not_scale()

  @doc """
  The boundaries of the chosen interval inside the domain, as `DateTime` values in the
  scale's zone (UTC without one), read in that zone's local calendar (spec/06 §8.3, §8.4).
  A descending domain gives them descending; a scale with no domain has none. A zone the
  host's database no longer shows is its fault.
  """
  @impl true
  @spec ticks(t(), number()) :: [DateTime.t()] | error
  def ticks(%__MODULE__{domain: nil}, count) when is_number(count), do: []

  def ticks(%__MODULE__{domain: [d0, d1], zone: zone}, count) when is_number(count) do
    with t0 when is_integer(t0) <- micros(d0),
         t1 when is_integer(t1) <- micros(d1),
         :ok <- zone_ok(zone) do
      count = Check.count(count)

      if t0 > t1,
        do: boundaries(t1, t0, count, zone) |> Enum.reverse(),
        else: boundaries(t0, t1, count, zone)
    else
      {:error, reason} -> {:error, [{[], {:zone, zone, reason}}]}
      _ -> Check.not_scale()
    end
  end

  def ticks(scale, count), do: Check.types([{scale, {:scale, __MODULE__}}, {count, :number}])

  @doc """
  The domain extended outward to the boundaries of the interval ten ticks would use, in
  its own orientation, as `DateTime` values in the scale's zone. A domain already on
  boundaries is unchanged; a scale with no domain is answered as it is.
  """
  @impl true
  @spec nice(t()) :: t() | error
  def nice(%__MODULE__{domain: nil} = scale), do: scale

  def nice(%__MODULE__{domain: [d0, d1], zone: zone} = scale) do
    with t0 when is_integer(t0) <- micros(d0),
         t1 when is_integer(t1) <- micros(d1),
         :ok <- zone_ok(zone) do
      interval = choose_interval(abs(t1 - t0) / @us, 10)
      a = to_datetime(t0)
      b = to_datetime(t1)

      if t0 > t1,
        do: %{scale | domain: [ceil_to(a, interval, zone), floor_to(b, interval, zone)]},
        else: %{scale | domain: [floor_to(a, interval, zone), ceil_to(b, interval, zone)]}
    else
      {:error, reason} -> {:error, [{[], {:zone, zone, reason}}]}
      _ -> Check.not_scale()
    end
  end

  def nice(_scale), do: Check.not_scale()

  @doc "Identity: a time scale has no padding."
  @impl true
  @spec padding(t(), number()) :: t() | error
  def padding(%__MODULE__{} = scale, padding) when is_number(padding), do: scale

  def padding(%__MODULE__{}, _padding), do: Check.bad(:number)
  def padding(_scale, _padding), do: Check.not_scale()

  @doc "`0`: a time scale has no bandwidth."
  @impl true
  @spec bandwidth(t()) :: 0 | error
  def bandwidth(%__MODULE__{}), do: 0
  def bandwidth(_scale), do: Check.not_scale()

  @doc """
  The interval about `count` ticks use over a span of `span_seconds` (spec/06 §8.3.1): of
  the two table rows that bracket `span_seconds / count`, the one closer in ratio;
  `{:second, 1}` below a second; above a year, `{:year, k}` with `k` the tick rule's step
  over years, `Macaw.Draw.Ticks.step(0, span_years, count)`. Not part of the protocol: for
  a caller that formats ticks by their interval.

      iex> Macaw.Draw.Scale.Time.interval(24 * 31_536_000, 10)
      {:year, 2}
  """
  @spec interval(number(), number()) :: interval() | error
  def interval(span_seconds, count) when is_number(span_seconds) and is_number(count),
    do: choose_interval(abs(span_seconds), Check.count(count))

  def interval(span_seconds, count), do: Check.numbers([span_seconds, count])

  # -- ticks -------------------------------------------------------------------------------

  defp boundaries(t0, t1, count, zone) do
    interval = choose_interval((t1 - t0) / @us, count)
    stop = to_datetime(t1)
    collect(ceil_to(to_datetime(t0), interval, zone), stop, interval, zone, [])
  end

  defp collect(current, stop, interval, zone, acc) do
    case DateTime.compare(current, stop) do
      :gt -> Enum.reverse(acc)
      _ -> collect(step(current, interval, zone), stop, interval, zone, [current | acc])
    end
  end

  # d3's `tickInterval`: of the two table rows around `target`, the one closer in ratio;
  # past the table, whole years from the tick rule's step.
  defp choose_interval(span_seconds, count) do
    target = span_seconds / max(count, 1)

    case Enum.split_while(@intervals, fn {_interval, secs} -> secs < target end) do
      {_, []} ->
        {:year, year_step(span_seconds / @year_seconds, count)}

      {[], [{first, _} | _]} ->
        first

      {below, [{above, above_secs} | _]} ->
        {below_interval, below_secs} = List.last(below)
        if target / below_secs < above_secs / target, do: below_interval, else: above
    end
  end

  # The tick rule's step over years (spec/06 §16): 10^k times 1, 2 or 5, never below one.
  defp year_step(years, count),
    do: max(1, round(Macaw.Draw.Ticks.step(0, years, max(count, 1))))

  # -- snapping ----------------------------------------------------------------------------

  # Every function here takes the scale's zone. `nil` is UTC (spec/06 §8.3.2); a zone reads
  # the same boundaries in its local calendar (§8.4): calendar units on local dates at
  # local midnight, sub-day units at the real instants whose local time is aligned. The
  # zone was checked before any of them is called.

  defp floor_to(dt, {unit, n}, nil) when unit in [:second, :minute, :hour] do
    secs = n * unit_seconds(unit)
    from_seconds(Integer.floor_div(seconds(dt), secs) * secs, nil)
  end

  defp floor_to(dt, {unit, n}, zone) when unit in [:second, :minute, :hour] do
    dt |> seconds() |> local_floor(n * unit_seconds(unit), zone) |> from_seconds(zone)
  end

  defp floor_to(dt, {:day, n}, zone) do
    date = local_date(dt, zone)
    midnight(%{date | day: div(date.day - 1, n) * n + 1}, zone)
  end

  defp floor_to(dt, {:week, 1}, zone) do
    dt |> local_date(zone) |> Date.beginning_of_week(:monday) |> midnight(zone)
  end

  defp floor_to(dt, {:month, n}, zone) do
    date = local_date(dt, zone)
    midnight(%{date | month: div(date.month - 1, n) * n + 1, day: 1}, zone)
  end

  defp floor_to(dt, {:year, n}, zone) do
    date = local_date(dt, zone)
    midnight(%{date | year: Integer.floor_div(date.year, n) * n, month: 1, day: 1}, zone)
  end

  # The boundary at or after `dt`: the floor when `dt` already sits on one, else one step on.
  defp ceil_to(dt, interval, zone) do
    floored = floor_to(dt, interval, zone)
    if DateTime.compare(floored, dt) == :eq, do: floored, else: step(floored, interval, zone)
  end

  # The next boundary after an aligned `dt`.
  defp step(dt, {unit, n}, nil) when unit in [:second, :minute, :hour],
    do: from_seconds(seconds(dt) + n * unit_seconds(unit), nil)

  defp step(dt, {unit, n}, zone) when unit in [:second, :minute, :hour] do
    dt
    |> seconds()
    |> Kernel.+(1)
    |> local_ceil(n * unit_seconds(unit), zone)
    |> from_seconds(zone)
  end

  defp step(dt, {:day, n}, zone) do
    date = local_date(dt, zone)
    day = date.day + n

    if day <= Date.days_in_month(date),
      do: midnight(%{date | day: day}, zone),
      else: midnight(%{shift_months(date, 1) | day: 1}, zone)
  end

  defp step(dt, {:week, 1}, nil), do: from_seconds(seconds(dt) + 7 * 86_400, nil)

  # A local week is seven local days, which across a transition is not 604,800 seconds.
  defp step(dt, {:week, 1}, zone), do: dt |> local_date(zone) |> Date.add(7) |> midnight(zone)

  defp step(dt, {:month, n}, zone),
    do: dt |> local_date(zone) |> shift_months(n) |> midnight(zone)

  defp step(dt, {:year, n}, zone) do
    date = local_date(dt, zone)
    midnight(%{date | year: date.year + n}, zone)
  end

  # Calendar month arithmetic with the day clamped to the target month's length, so
  # 31 January + 1 month is the last day of February.
  defp shift_months(%Date{} = date, months) do
    index = date.year * 12 + (date.month - 1) + months
    target = %{date | year: Integer.floor_div(index, 12), month: Integer.mod(index, 12) + 1}
    %{target | day: min(date.day, Date.days_in_month(%{target | day: 1}))}
  end

  # The date a boundary is counted on: the UTC date without a zone, the local date with one.
  defp local_date(dt, nil), do: DateTime.to_date(dt)
  defp local_date(dt, zone), do: dt |> shift(zone) |> DateTime.to_date()

  # The first instant of a local day: its midnight, or, when a transition skips midnight,
  # the instant the day resumes; a repeated midnight is the earlier of the two.
  defp midnight(%Date{} = date, nil) do
    {:ok, dt} = DateTime.new(date, ~T[00:00:00])
    dt
  end

  defp midnight(%Date{} = date, zone) do
    case DateTime.new(date, ~T[00:00:00], zone) do
      {:ok, dt} -> dt
      {:ambiguous, first, _second} -> first
      {:gap, _before, resumed} -> resumed
    end
  end

  # -- instants ----------------------------------------------------------------------------

  # A whole Unix second as a `DateTime` of second precision, in the zone.
  defp from_seconds(s, zone), do: (s * @us) |> to_datetime(0) |> in_zone(zone)

  # Unix microseconds as a `DateTime` in the zone, at microsecond precision.
  defp instant(us, zone), do: us |> to_datetime(6) |> in_zone(zone)

  defp to_datetime(us, precision \\ 6) do
    {:ok, dt} = DateTime.from_unix(us, :microsecond)
    %{dt | microsecond: {elem(dt.microsecond, 0), precision}}
  end

  defp in_zone(dt, nil), do: dt
  defp in_zone(dt, zone), do: shift(dt, zone)

  defp shift(dt, zone) do
    {:ok, shifted} = DateTime.shift_zone(dt, zone)
    shifted
  end

  defp seconds(dt), do: DateTime.to_unix(dt)

  defp zone_ok(nil), do: :ok
  defp zone_ok(zone), do: check_zone(zone)

  # -- sub-day boundaries in a zone ---------------------------------------------------------

  # A sub-day boundary of `secs` in a zone is an instant `t` whose local time
  # `t + offset(t)` is a multiple of `secs` (every sub-day step divides a day, so the
  # multiple is aligned to local midnight). Within one offset the boundaries are evenly
  # spaced; where the offset changes the search restarts at the change, so a repeated
  # local hour is found twice and a skipped one never. The database reports the offset at
  # an instant, not where it changes, so a change is found by bisection.

  # The first boundary at or after `t`.
  defp local_ceil(t, secs, zone) do
    offset = offset(t, zone)
    candidate = t + Integer.mod(-(t + offset), secs)

    if offset(candidate, zone) == offset,
      do: candidate,
      else: local_ceil(change(t, candidate, offset, zone), secs, zone)
  end

  # The last boundary at or before `t`.
  defp local_floor(t, secs, zone) do
    offset = offset(t, zone)
    candidate = t - Integer.mod(t + offset, secs)
    before = offset(candidate, zone)

    if before == offset,
      do: candidate,
      else: local_floor(change(candidate, t, before, zone) - 1, secs, zone)
  end

  # The first instant in `(a, b]` whose offset is not `offset`, the offset at `a`; the
  # offset at `b` differs, so there is one.
  defp change(a, b, _offset, _zone) when b - a <= 1, do: b

  defp change(a, b, offset, zone) do
    mid = Integer.floor_div(a + b, 2)

    if offset(mid, zone) == offset,
      do: change(mid, b, offset, zone),
      else: change(a, mid, offset, zone)
  end

  defp offset(unix, zone) do
    local = from_seconds(unix, zone)
    local.utc_offset + local.std_offset
  end

  defp unit_seconds(:second), do: 1
  defp unit_seconds(:minute), do: 60
  defp unit_seconds(:hour), do: 3600

  # -- values ------------------------------------------------------------------------------

  defp time?(value), do: micros(value) != nil

  # A time value as Unix microseconds (spec/06 §8.2), or nil for any other term. An
  # integer is microseconds as it is, held to the instants a `DateTime` holds.
  defp micros(us) when is_integer(us) and us >= @min_us and us <= @max_us, do: us
  defp micros(%DateTime{} = dt), do: DateTime.to_unix(dt, :microsecond)

  defp micros(%NaiveDateTime{} = ndt),
    do: NaiveDateTime.diff(ndt, ~N[1970-01-01 00:00:00], :microsecond)

  defp micros(%Date{} = d), do: Date.diff(d, ~D[1970-01-01]) * @day_us
  defp micros(_value), do: nil
end
