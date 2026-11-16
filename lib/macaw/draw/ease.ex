defmodule Macaw.Draw.Ease do
  @moduledoc """
  The 25 easing curves (spec/07 §18), copied from visualize's `Visualize.Ease`: functions
  from `t` in `[0, 1]` to a float, nominally in `[0, 1]` (the `elastic_*` and `back_*`
  families overshoot).

      iex> Macaw.Draw.Ease.quad_in(0.5)
      0.25
      iex> {:ok, ease} = Macaw.Draw.Ease.by_name("cubic_in_out")
      iex> ease.(0.5)
      0.5

  The exact-endpoint clauses match the **integer** literals `0` and `1` only; the floats
  `0.0` and `1.0` take the formula (`exp_in(0.0)` is `2^−10`). `by_name/1` reads a name by
  spelling and refuses an unknown one as `{[], {:unknown, :ease, spelling}}`, where
  visualize raised; `frames/2` samples a curve at evenly spaced `t`.

  Every easing answers a value for any number: a `t` that is no number is
  `{[], {:type, :number}}`, and one outside `[0, 1]` where the curve is undefined or past a
  float's range (a circle's square root of a negative, an exponential's overflow) is
  `{[], {:domain, t}}`.
  """

  alias Macaw.Draw.Scale.Check

  @typedoc "A refusal: faults with their paths."
  @type error :: {:error, [Macaw.Layers.Fault.t()]}

  @tau 2 * :math.pi()
  @c1 1.70158
  @c2 @c1 * 1.525
  @c4 @tau / 3
  @c5 @tau / 4.5
  @n1 7.5625
  @d1 2.75

  @names [
    :linear,
    :quad_in,
    :quad_out,
    :quad_in_out,
    :cubic_in,
    :cubic_out,
    :cubic_in_out,
    :sin_in,
    :sin_out,
    :sin_in_out,
    :exp_in,
    :exp_out,
    :exp_in_out,
    :circle_in,
    :circle_out,
    :circle_in_out,
    :elastic_in,
    :elastic_out,
    :elastic_in_out,
    :back_in,
    :back_out,
    :back_in_out,
    :bounce_in,
    :bounce_out,
    :bounce_in_out
  ]
  @spellings Map.new(@names, &{Atom.to_string(&1), &1})

  # Where each curve is computed: polynomials and sines up to where a cube stays a float,
  # the exponentials while a power of 2 does, the circles where their square roots are real.
  @domains %{
    exp_in: {-100, 100},
    exp_out: {-100, 100},
    exp_in_out: {-100, 100},
    elastic_in: {-100, 100},
    elastic_out: {-100, 100},
    elastic_in_out: {-100, 100},
    circle_in: {-1, 1},
    circle_out: {0, 2},
    circle_in_out: {-0.5, 1.5}
  }
  @wide {-1.0e100, 1.0e100}

  @doc "The 25 names, in spec/07 §18's order."
  @spec names() :: [atom()]
  def names, do: @names

  for name <- @names do
    {lo, hi} = Map.get(@domains, name, @wide)

    @doc "The `#{name}` easing of `t` (spec/07 §18)."
    @spec unquote(name)(number()) :: float() | error
    def unquote(name)(t) when is_number(t) and t >= unquote(lo) and t <= unquote(hi),
      do: unquote(:"do_#{name}")(t)

    def unquote(name)(t) when is_number(t), do: {:error, [{[], {:domain, t}}]}
    def unquote(name)(_t), do: Check.bad(:number)
  end

  defp do_linear(t), do: t + 0.0
  defp do_quad_in(t), do: t * t * 1.0
  defp do_quad_out(t), do: t * (2 - t) * 1.0
  defp do_quad_in_out(t) when t < 0.5, do: 2 * t * t * 1.0
  defp do_quad_in_out(t), do: -1 + (4 - 2 * t) * t * 1.0
  defp do_cubic_in(t), do: t * t * t * 1.0

  defp do_cubic_out(t) do
    t1 = t - 1
    t1 * t1 * t1 + 1.0
  end

  defp do_cubic_in_out(t) when t < 0.5, do: 4 * t * t * t * 1.0

  defp do_cubic_in_out(t) do
    t1 = 2 * t - 2
    0.5 * t1 * t1 * t1 + 1
  end

  defp do_sin_in(t), do: 1 - :math.cos(t * :math.pi() / 2)
  defp do_sin_out(t), do: :math.sin(t * :math.pi() / 2)
  defp do_sin_in_out(t), do: -(:math.cos(:math.pi() * t) - 1) / 2

  defp do_exp_in(0), do: 0.0
  defp do_exp_in(t), do: :math.pow(2, 10 * (t - 1))
  defp do_exp_out(1), do: 1.0
  defp do_exp_out(t), do: 1 - :math.pow(2, -10 * t)
  defp do_exp_in_out(0), do: 0.0
  defp do_exp_in_out(1), do: 1.0
  defp do_exp_in_out(t) when t < 0.5, do: :math.pow(2, 20 * t - 10) / 2
  defp do_exp_in_out(t), do: (2 - :math.pow(2, -20 * t + 10)) / 2

  defp do_circle_in(t), do: 1 - :math.sqrt(1 - t * t)

  defp do_circle_out(t) do
    t1 = t - 1
    :math.sqrt(1 - t1 * t1)
  end

  defp do_circle_in_out(t) when t < 0.5, do: (1 - :math.sqrt(1 - 4 * t * t)) / 2

  defp do_circle_in_out(t) do
    t1 = -2 * t + 2
    (:math.sqrt(1 - t1 * t1) + 1) / 2
  end

  defp do_elastic_in(0), do: 0.0
  defp do_elastic_in(1), do: 1.0
  defp do_elastic_in(t), do: -:math.pow(2, 10 * t - 10) * :math.sin((t * 10 - 10.75) * @c4)
  defp do_elastic_out(0), do: 0.0
  defp do_elastic_out(1), do: 1.0
  defp do_elastic_out(t), do: :math.pow(2, -10 * t) * :math.sin((t * 10 - 0.75) * @c4) + 1
  defp do_elastic_in_out(0), do: 0.0
  defp do_elastic_in_out(1), do: 1.0

  defp do_elastic_in_out(t) when t < 0.5,
    do: -:math.pow(2, 20 * t - 10) * :math.sin((20 * t - 11.125) * @c5) / 2

  defp do_elastic_in_out(t),
    do: :math.pow(2, -20 * t + 10) * :math.sin((20 * t - 11.125) * @c5) / 2 + 1

  defp do_back_in(t), do: back_in_with(t, @c1)
  defp do_back_out(t), do: back_out_with(t, @c1)

  defp do_back_in_out(t) when t < 0.5, do: :math.pow(2 * t, 2) * ((@c2 + 1) * 2 * t - @c2) / 2

  defp do_back_in_out(t) do
    t1 = 2 * t - 2
    (:math.pow(t1, 2) * ((@c2 + 1) * t1 + @c2) + 2) / 2
  end

  defp do_bounce_in(t), do: 1 - do_bounce_out(1 - t)

  defp do_bounce_out(t) when t < 1 / @d1, do: @n1 * t * t

  defp do_bounce_out(t) when t < 2 / @d1 do
    t1 = t - 1.5 / @d1
    @n1 * t1 * t1 + 0.75
  end

  defp do_bounce_out(t) when t < 2.5 / @d1 do
    t1 = t - 2.25 / @d1
    @n1 * t1 * t1 + 0.9375
  end

  defp do_bounce_out(t) do
    t1 = t - 2.625 / @d1
    @n1 * t1 * t1 + 0.984375
  end

  defp do_bounce_in_out(t) when t < 0.5, do: (1 - do_bounce_out(1 - 2 * t)) / 2
  defp do_bounce_in_out(t), do: (1 + do_bounce_out(2 * t - 1)) / 2

  defp back_in_with(t, s), do: (s + 1) * t * t * t - s * t * t

  defp back_out_with(t, s) do
    t1 = t - 1
    1 + (s + 1) * t1 * t1 * t1 + s * t1 * t1
  end

  @doc "`t^e`, exponent 3 by default."
  @spec poly_in(number(), number()) :: float() | error
  def poly_in(t, exponent \\ 3)
  def poly_in(t, e) when is_number(t) and is_number(e), do: pow(t, e, t)
  def poly_in(t, e), do: Check.numbers([t, e])

  @doc "`1 − (1 − t)^e`, exponent 3 by default."
  @spec poly_out(number(), number()) :: float() | error
  def poly_out(t, exponent \\ 3)

  def poly_out(t, e) when is_number(t) and is_number(e) do
    with v when is_float(v) <- pow(1 - t, e, t), do: 1 - v
  end

  def poly_out(t, e), do: Check.numbers([t, e])

  @doc "`2^(e−1)·t^e` below one half, else `1 − (−2t + 2)^e / 2`; exponent 3 by default."
  @spec poly_in_out(number(), number()) :: float() | error
  def poly_in_out(t, exponent \\ 3)

  def poly_in_out(t, e) when is_number(t) and is_number(e) and t < 0.5 do
    with v when is_float(v) <- pow(t, e, t),
         k when is_float(k) <- pow(2, e - 1, t),
         do: product(k, v, t)
  end

  def poly_in_out(t, e) when is_number(t) and is_number(e) do
    with v when is_float(v) <- pow(-2 * t + 2, e, t), do: 1 - v / 2
  end

  def poly_in_out(t, e), do: Check.numbers([t, e])

  @doc "`back_in` with the overshoot `s` in place of `1.70158`."
  @spec back_in(number(), number()) :: float() | error
  def back_in(t, s)
      when is_number(t) and is_number(s) and abs(t) <= 1.0e100 and abs(s) <= 1.0e100,
      do: back_in_with(t, s) * 1.0

  def back_in(t, s) when is_number(t) and is_number(s), do: {:error, [{[], {:domain, t}}]}
  def back_in(t, s), do: Check.numbers([t, s])

  @doc "`back_out` with the overshoot `s` in place of `1.70158`."
  @spec back_out(number(), number()) :: float() | error
  def back_out(t, s)
      when is_number(t) and is_number(s) and abs(t) <= 1.0e100 and abs(s) <= 1.0e100,
      do: back_out_with(t, s) * 1.0

  def back_out(t, s) when is_number(t) and is_number(s), do: {:error, [{[], {:domain, t}}]}
  def back_out(t, s), do: Check.numbers([t, s])

  # `b^e` as a float, or the domain fault of `t` where it is no real number or overflows.
  defp pow(b, e, t) do
    cond do
      b < 0 and e != Float.round(e * 1.0) -> {:error, [{[], {:domain, t}}]}
      b == 0 and e < 0 -> {:error, [{[], {:domain, t}}]}
      b != 0 and e * :math.log2(abs(b)) > 1000 -> {:error, [{[], {:domain, t}}]}
      true -> :math.pow(b, e)
    end
  end

  defp product(k, v, t) do
    if abs(k) > 1.0 and abs(v) > 1.0e300 / abs(k), do: {:error, [{[], {:domain, t}}]}, else: k * v
  end

  @doc """
  The easing of a name, an atom or its string read by spelling: `{:ok, fun}`, or
  `{:error, [{[], {:unknown, :ease, spelling}}]}`.
  """
  @spec by_name(term()) :: {:ok, (number() -> term())} | error
  def by_name(name) when name in @names, do: {:ok, Function.capture(__MODULE__, name, 1)}

  def by_name(name) when is_binary(name) do
    case Map.fetch(@spellings, name) do
      {:ok, name} -> by_name(name)
      :error -> {:error, [{[], {:unknown, :ease, name}}]}
    end
  end

  def by_name(name) when is_atom(name),
    do: {:error, [{[], {:unknown, :ease, Atom.to_string(name)}}]}

  def by_name(name), do: {:error, [{[], {:unknown, :ease, inspect(name)}}]}

  @doc """
  `count` values of an easing, named or a 1-arity function, at `t = i / (count − 1)` for
  `i` in `0..count − 1` when `count > 1`, and `[1.0]` for a count of 1 or less;
  `{:error, faults}` for an unknown name.
  """
  @spec frames(term(), integer()) :: [term()] | error
  def frames(ease, count) when is_function(ease, 1) and is_integer(count) do
    if count > 1,
      do: for(i <- 0..(count - 1), do: ease.(i / (count - 1))),
      else: [1.0]
  end

  def frames(ease, count) when is_integer(count) do
    with {:ok, fun} <- by_name(ease), do: frames(fun, count)
  end

  def frames(_ease, _count), do: {:error, [{[1], {:type, :integer}}]}
end
