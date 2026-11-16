defmodule Macaw.Draw.Interpolate do
  @moduledoc """
  Interpolator factories (spec/07 §17), copied from visualize's `Visualize.Interpolate`:
  each answers `{:ok, fun}`, `fun` a 1-arity function of `t`, or `{:error, faults}` for
  endpoints it cannot interpolate, and has a `!` twin answering the function itself.

      iex> {:ok, half} = Macaw.Draw.Interpolate.number(0, 100)
      iex> half.(0.5)
      50.0

  `t` is not clamped unless stated; callers pass `[0, 1]` for the nominal range. Motion
  between two states, a zoom's smooth path and a color ramp read these.

  **Colors are `Macaw.Layers.Color` terms.** `rgb/2`, `hsl/2` and `hsl_long/2` take two
  literal colors (`%Macaw.Layers.Color{}`) and nothing else, an endpoint that is none
  `{[i], {:type, :color}}`; they answer an opaque 8-bit literal, as visualize's factories
  have since #1006. The HSL arithmetic is `Macaw.Layers.Color`'s (`to_hsl/1`, `hsl/4`), and
  an endpoint's opacity is not blended.

  The other refusals: `discrete/1` of `[]` is `{[], {:type, :non_empty}}`, `array/2` of
  unequal lengths `{[], {:lengths, la, lb}}`, `basis/1` of fewer than two values
  `{[], {:type, :values}}`, and `zoom/2` of a view whose width is not positive
  `{[i, 2], {:not_positive, w}}`.
  """

  alias Macaw.Draw.Scale.Check
  alias Macaw.Layers.Color

  @typedoc "An interpolator: a function of `t`."
  @type interpolator(value) :: (number() -> value)
  @typedoc "A refusal: faults with their paths."
  @type error :: {:error, [Macaw.Layers.Fault.t()]}

  # A number embedded in a string (§17): found by a scan, compiled with the module.
  @number ~r/-?\d+\.?\d*/

  @doc "`a + (b − a)·t`."
  @spec number(number(), number()) :: {:ok, interpolator(number())} | error
  def number(a, b) when is_number(a) and is_number(b) do
    delta = b - a
    {:ok, fn t -> a + delta * t end}
  end

  def number(a, b), do: Check.numbers([a, b])

  @doc "`round(a + (b − a)·t)`, an integer."
  @spec round(number(), number()) :: {:ok, interpolator(integer())} | error
  def round(a, b) when is_number(a) and is_number(b) do
    delta = b - a
    {:ok, fn t -> Kernel.round(a + delta * t) end}
  end

  def round(a, b), do: Check.numbers([a, b])

  @doc "One of `n` values: `values[clamp(⌊t·n⌋, 0, n − 1)]`."
  @spec discrete([term()]) :: {:ok, interpolator(term())} | error
  def discrete([_ | _] = values) do
    n = length(values)
    indexed = List.to_tuple(values)
    {:ok, fn t -> elem(indexed, trunc(max(0, min(n - 1, Float.floor(t * n * 1.0))))) end}
  end

  def discrete([]), do: {:error, [{[], {:type, :non_empty}}]}
  def discrete(_values), do: Check.bad(:list)

  @doc "Each channel linear, rounded and clamped: an opaque 8-bit literal color."
  @spec rgb(Color.t(), Color.t()) :: {:ok, interpolator(Color.t())} | error
  def rgb(a, b) do
    with :ok <- colors(a, b) do
      {r0, g0, b0} = Color.to_rgb(a)
      {r1, g1, b1} = Color.to_rgb(b)

      {:ok,
       fn t ->
         Color.rgb(
           channel(r0 + (r1 - r0) * t),
           channel(g0 + (g1 - g0) * t),
           channel(b0 + (b1 - b0) * t)
         )
       end}
    end
  end

  @doc "HSL with the shorter hue arc: an opaque 8-bit literal color."
  @spec hsl(Color.t(), Color.t()) :: {:ok, interpolator(Color.t())} | error
  def hsl(a, b), do: hsl_arc(a, b, :short)

  @doc "HSL with the longer hue arc: an opaque 8-bit literal color."
  @spec hsl_long(Color.t(), Color.t()) :: {:ok, interpolator(Color.t())} | error
  def hsl_long(a, b), do: hsl_arc(a, b, :long)

  defp hsl_arc(a, b, arc) do
    with :ok <- colors(a, b) do
      # The endpoints as their 8-bit channels, as visualize read them.
      %{h: h0, s: s0, l: l0} = a |> opaque() |> Color.to_hsl()
      %{h: h1, s: s1, l: l1} = b |> opaque() |> Color.to_hsl()
      dh = hue_step(h1 - h0, arc)

      {:ok,
       fn t ->
         h = h0 + dh * t

         h =
           cond do
             h < 0 -> h + 360
             h >= 360 -> h - 360
             true -> h
           end

         {r, g, b} = Color.to_rgb(Color.hsl(h, s0 + (s1 - s0) * t, l0 + (l1 - l0) * t))
         Color.rgb(r, g, b)
       end}
    end
  end

  defp hue_step(dh, :short) when dh > 180, do: dh - 360
  defp hue_step(dh, :short) when dh < -180, do: dh + 360
  defp hue_step(dh, :short), do: dh
  defp hue_step(dh, :long) when dh > 0 and dh < 180, do: dh - 360
  defp hue_step(dh, :long) when dh < 0 and dh > -180, do: dh + 360
  defp hue_step(dh, :long), do: dh

  defp opaque(color) do
    {r, g, b} = Color.to_rgb(color)
    Color.rgb(r, g, b)
  end

  defp channel(v), do: v |> Kernel.round() |> max(0) |> min(255)

  defp colors(a, b) do
    case for({c, i} <- [{a, 0}, {b, 1}], not Color.literal?(c), do: {[i], {:type, :color}}) do
      [] -> :ok
      faults -> {:error, faults}
    end
  end

  @doc "Element-wise `number/2` over two equal-length lists of numbers: a list."
  @spec array([number()], [number()]) :: {:ok, interpolator([number()])} | error
  def array(a, b) when is_list(a) and is_list(b) do
    faults = number_faults(a, 0) ++ number_faults(b, 1)

    cond do
      faults != [] ->
        {:error, faults}

      length(a) != length(b) ->
        {:error, [{[], {:lengths, length(a), length(b)}}]}

      true ->
        pairs = Enum.zip(a, b)
        {:ok, fn t -> Enum.map(pairs, fn {v0, v1} -> v0 + (v1 - v0) * t end) end}
    end
  end

  def array(a, b), do: Check.types([{a, :list}, {b, :list}])

  defp number_faults(values, i) do
    for {v, j} <- Enum.with_index(values), not is_number(v), do: {[i, j], {:type, :number}}
  end

  @doc "The blend of two `DateTime`s at millisecond precision, rounded."
  @spec datetime(DateTime.t(), DateTime.t()) :: {:ok, interpolator(DateTime.t())} | error
  def datetime(%DateTime{} = a, %DateTime{} = b) do
    a_ms = DateTime.to_unix(a, :millisecond)
    delta = DateTime.to_unix(b, :millisecond) - a_ms
    {:ok, fn t -> DateTime.from_unix!(Kernel.round(a_ms + delta * t), :millisecond) end}
  end

  def datetime(a, b),
    do: Check.types([{a, {:struct, DateTime, :datetime}}, {b, {:struct, DateTime, :datetime}}])

  @doc "The blend of two `Date`s at day precision, rounded."
  @spec date(Date.t(), Date.t()) :: {:ok, interpolator(Date.t())} | error
  def date(%Date{} = a, %Date{} = b) do
    a_days = Date.diff(a, ~D[1970-01-01])
    delta = Date.diff(b, ~D[1970-01-01]) - a_days
    {:ok, fn t -> Date.add(~D[1970-01-01], Kernel.round(a_days + delta * t)) end}
  end

  def date(a, b), do: Check.types([{a, {:struct, Date, :date}}, {b, {:struct, Date, :date}}])

  @doc """
  The numbers embedded in `b` blended pairwise with those in `a`, the rest of the text
  `b`'s: a missing number of `a` starts from 0 and extras in `a` are ignored; a whole
  result prints as an integer, else a float rounded to 4 decimals.

      iex> {:ok, fun} = Macaw.Draw.Interpolate.string("10px", "20px")
      iex> fun.(0.5)
      "15px"
  """
  @spec string(String.t(), String.t()) :: {:ok, interpolator(String.t())} | error
  def string(a, b) when is_binary(a) and is_binary(b) do
    a_numbers = @number |> Regex.scan(a) |> List.flatten() |> Enum.map(&parse_number/1)
    b_numbers = @number |> Regex.scan(b) |> List.flatten() |> Enum.map(&parse_number/1)
    parts = Regex.split(@number, b, include_captures: true)
    padded = a_numbers ++ List.duplicate(0, max(0, length(b_numbers) - length(a_numbers)))
    pairs = Enum.zip(padded, b_numbers)

    {:ok,
     fn t ->
       {result, _rest} =
         Enum.reduce(parts, {"", pairs}, fn part, {acc, pairs} ->
           case {Regex.match?(@number, part), pairs} do
             {true, [{v0, v1} | rest]} -> {acc <> format_num(v0 + (v1 - v0) * t), rest}
             _text -> {acc <> part, pairs}
           end
         end)

       result
     end}
  end

  def string(a, b), do: Check.types([{a, :string}, {b, :string}])

  @doc """
  Two SVG transform strings blended: the first `translate(x[, y])`, `scale(s[, sy])` and
  `rotate(a)` of each, a component in one string only held constant, one in neither the
  identity; written `translate(x, y) scale(sx, sy) rotate(r)` without the identity
  components, or `""`.
  """
  @spec transform(String.t(), String.t()) :: {:ok, interpolator(String.t())} | error
  def transform(a, b) when is_binary(a) and is_binary(b) do
    from = parse_transform(a)
    to = parse_transform(b)
    translate = component(from.translate, to.translate, [0, 0])
    scale = component(from.scale, to.scale, [1, 1])
    rotate = component(from.rotate, to.rotate, [0])

    {:ok,
     fn t ->
       [tx, ty] = translate.(t)
       [sx, sy] = scale.(t)
       [r] = rotate.(t)

       [
         if(tx != 0 or ty != 0, do: "translate(#{format_num(tx)}, #{format_num(ty)})"),
         if(sx != 1 or sy != 1, do: "scale(#{format_num(sx)}, #{format_num(sy)})"),
         if(r != 0, do: "rotate(#{format_num(r)})")
       ]
       |> Enum.reject(&is_nil/1)
       |> Enum.join(" ")
     end}
  end

  def transform(a, b), do: Check.types([{a, :string}, {b, :string}])

  @doc """
  A uniform cubic B-spline through at least two numbers, its ends clamped: `t` is clamped
  to `[0, 1]`, and `t = 0` and `1` are exactly the first and last values.
  """
  @spec basis([number()]) :: {:ok, interpolator(float())} | error
  def basis([_, _ | _] = values) do
    case number_faults(values, 0) do
      [] ->
        n = length(values)
        at = List.to_tuple(values)
        {:ok, &basis_at(at, n, &1)}

      faults ->
        {:error, Enum.map(faults, fn {[0, j], reason} -> {[j], reason} end)}
    end
  end

  def basis(values) when is_list(values), do: {:error, [{[], {:type, :values}}]}
  def basis(_values), do: Check.bad(:list)

  defp basis_at(at, n, t) do
    t = max(0, min(1, t))

    cond do
      t == 0 ->
        elem(at, 0) + 0.0

      t == 1 ->
        elem(at, n - 1) + 0.0

      true ->
        i = t * (n - 1)
        segment = trunc(i)
        local = i - segment
        t2 = local * local
        t3 = t2 * local
        p0 = elem(at, max(0, segment - 1))
        p1 = elem(at, segment)
        p2 = elem(at, min(n - 1, segment + 1))
        p3 = elem(at, min(n - 1, segment + 2))

        ((-t3 + 3 * t2 - 3 * local + 1) * p0 + (3 * t3 - 6 * t2 + 4) * p1 +
           (-3 * t3 + 3 * t2 + 3 * local + 1) * p2 + t3 * p3) / 6
    end
  end

  @doc """
  van Wijk and Nuij's smooth zoom between two views `[cx, cy, w]`, `ρ = 1.4`: a view.
  When the centers coincide (distance below `1.0e-6`) only `w` changes, exponentially.
  """
  @spec zoom([number()], [number()]) :: {:ok, interpolator([float()])} | error
  def zoom([cx0, cy0, w0] = a, [cx1, cy1, w1] = b) do
    case view_faults(a, 0) ++ view_faults(b, 1) do
      [] -> {:ok, zoom_path(cx0, cy0, w0, cx1, cy1, w1)}
      faults -> {:error, faults}
    end
  end

  def zoom(a, b) do
    {:error, for({v, i} <- [{a, 0}, {b, 1}], not match?([_, _, _], v), do: {[i], {:type, :view}})}
  end

  defp view_faults([cx, cy, w], i) do
    for({v, j} <- [{cx, 0}, {cy, 1}, {w, 2}], not is_number(v), do: {[i, j], {:type, :number}}) ++
      if(is_number(w) and w <= 0, do: [{[i, 2], {:not_positive, w}}], else: [])
  end

  @rho 1.4

  defp zoom_path(cx0, cy0, w0, cx1, cy1, w1) do
    dx = cx1 - cx0
    dy = cy1 - cy0
    d = :math.sqrt(dx * dx + dy * dy)

    if d < 1.0e-6 do
      s = :math.log(w1 / w0) / @rho
      fn t -> [cx0, cy0, w0 * :math.exp(@rho * t * s)] end
    else
      rho2 = @rho * @rho
      b0 = (w1 * w1 - w0 * w0 + rho2 * rho2 * d * d) / (2 * w0 * rho2 * d)
      b1 = (w1 * w1 - w0 * w0 - rho2 * rho2 * d * d) / (2 * w1 * rho2 * d)
      r0 = :math.log(:math.sqrt(b0 * b0 + 1) - b0)
      r1 = :math.log(:math.sqrt(b1 * b1 + 1) - b1)
      s = (r1 - r0) / @rho

      fn t ->
        ts = t * s
        u = w0 / (rho2 * d) * (cosh(r0) * tanh(@rho * ts + r0) - sinh(r0))
        w = w0 * cosh(r0) / cosh(@rho * ts + r0)
        [cx0 + u * dx, cy0 + u * dy, w]
      end
    end
  end

  defp cosh(x), do: (:math.exp(x) + :math.exp(-x)) / 2
  defp sinh(x), do: (:math.exp(x) - :math.exp(-x)) / 2
  defp tanh(x), do: sinh(x) / cosh(x)

  # -- the ! twins --------------------------------------------------------------------

  @doc "As `number/2`, the value itself, raising `Macaw.Draw.Error` with its faults."
  @spec number!(term(), term()) :: term()
  def number!(a1, a2) do
    case number(a1, a2) do
      {:ok, value} -> value
      {:error, faults} -> raise Macaw.Draw.Error, reason: faults
    end
  end

  @doc "As `round/2`, the value itself, raising `Macaw.Draw.Error` with its faults."
  @spec round!(term(), term()) :: term()
  def round!(a1, a2) do
    case round(a1, a2) do
      {:ok, value} -> value
      {:error, faults} -> raise Macaw.Draw.Error, reason: faults
    end
  end

  @doc "As `discrete/1`, the value itself, raising `Macaw.Draw.Error` with its faults."
  @spec discrete!(term()) :: term()
  def discrete!(a1) do
    case discrete(a1) do
      {:ok, value} -> value
      {:error, faults} -> raise Macaw.Draw.Error, reason: faults
    end
  end

  @doc "As `rgb/2`, the value itself, raising `Macaw.Draw.Error` with its faults."
  @spec rgb!(term(), term()) :: term()
  def rgb!(a1, a2) do
    case rgb(a1, a2) do
      {:ok, value} -> value
      {:error, faults} -> raise Macaw.Draw.Error, reason: faults
    end
  end

  @doc "As `hsl/2`, the value itself, raising `Macaw.Draw.Error` with its faults."
  @spec hsl!(term(), term()) :: term()
  def hsl!(a1, a2) do
    case hsl(a1, a2) do
      {:ok, value} -> value
      {:error, faults} -> raise Macaw.Draw.Error, reason: faults
    end
  end

  @doc "As `hsl_long/2`, the value itself, raising `Macaw.Draw.Error` with its faults."
  @spec hsl_long!(term(), term()) :: term()
  def hsl_long!(a1, a2) do
    case hsl_long(a1, a2) do
      {:ok, value} -> value
      {:error, faults} -> raise Macaw.Draw.Error, reason: faults
    end
  end

  @doc "As `array/2`, the value itself, raising `Macaw.Draw.Error` with its faults."
  @spec array!(term(), term()) :: term()
  def array!(a1, a2) do
    case array(a1, a2) do
      {:ok, value} -> value
      {:error, faults} -> raise Macaw.Draw.Error, reason: faults
    end
  end

  @doc "As `datetime/2`, the value itself, raising `Macaw.Draw.Error` with its faults."
  @spec datetime!(term(), term()) :: term()
  def datetime!(a1, a2) do
    case datetime(a1, a2) do
      {:ok, value} -> value
      {:error, faults} -> raise Macaw.Draw.Error, reason: faults
    end
  end

  @doc "As `date/2`, the value itself, raising `Macaw.Draw.Error` with its faults."
  @spec date!(term(), term()) :: term()
  def date!(a1, a2) do
    case date(a1, a2) do
      {:ok, value} -> value
      {:error, faults} -> raise Macaw.Draw.Error, reason: faults
    end
  end

  @doc "As `string/2`, the value itself, raising `Macaw.Draw.Error` with its faults."
  @spec string!(term(), term()) :: term()
  def string!(a1, a2) do
    case string(a1, a2) do
      {:ok, value} -> value
      {:error, faults} -> raise Macaw.Draw.Error, reason: faults
    end
  end

  @doc "As `transform/2`, the value itself, raising `Macaw.Draw.Error` with its faults."
  @spec transform!(term(), term()) :: term()
  def transform!(a1, a2) do
    case transform(a1, a2) do
      {:ok, value} -> value
      {:error, faults} -> raise Macaw.Draw.Error, reason: faults
    end
  end

  @doc "As `basis/1`, the value itself, raising `Macaw.Draw.Error` with its faults."
  @spec basis!(term()) :: term()
  def basis!(a1) do
    case basis(a1) do
      {:ok, value} -> value
      {:error, faults} -> raise Macaw.Draw.Error, reason: faults
    end
  end

  @doc "As `zoom/2`, the value itself, raising `Macaw.Draw.Error` with its faults."
  @spec zoom!(term(), term()) :: term()
  def zoom!(a1, a2) do
    case zoom(a1, a2) do
      {:ok, value} -> value
      {:error, faults} -> raise Macaw.Draw.Error, reason: faults
    end
  end

  # -- reading -------------------------------------------------------------------------

  defp parse_number(text) do
    case Float.parse(text) do
      {n, ""} ->
        n

      _other ->
        case Integer.parse(text) do
          {n, ""} -> n
          _none -> 0
        end
    end
  end

  defp parse_transform(text) do
    %{
      translate:
        case Regex.run(~r/translate\s*\(\s*([^,\)]+)(?:\s*,\s*([^\)]+))?\s*\)/, text) do
          [_, x] -> [parse_number(x), 0]
          [_, x, y] -> [parse_number(x), parse_number(y)]
          _none -> nil
        end,
      scale:
        case Regex.run(~r/scale\s*\(\s*([^,\)]+)(?:\s*,\s*([^\)]+))?\s*\)/, text) do
          [_, s] -> [parse_number(s), parse_number(s)]
          [_, sx, sy] -> [parse_number(sx), parse_number(sy)]
          _none -> nil
        end,
      rotate:
        case Regex.run(~r/rotate\s*\(\s*([^\)]+)\s*\)/, text) do
          [_, r] -> [parse_number(r)]
          _none -> nil
        end
    }
  end

  defp component(nil, nil, identity), do: fn _t -> identity end
  defp component(nil, b, _identity), do: blend(b, b)
  defp component(a, nil, _identity), do: blend(a, a)
  defp component(a, b, _identity), do: blend(a, b)

  defp blend(a, b) do
    pairs = Enum.zip(a, b)
    fn t -> Enum.map(pairs, fn {v0, v1} -> v0 + (v1 - v0) * t end) end
  end

  defp format_num(n) when is_float(n) do
    if n == trunc(n), do: Integer.to_string(trunc(n)), else: Float.to_string(Float.round(n, 4))
  end

  defp format_num(n), do: Integer.to_string(n)
end
