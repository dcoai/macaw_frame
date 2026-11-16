defmodule Macaw.Draw.Random do
  @moduledoc """
  Random variates over an explicit state (spec/07 §22), copied from visualize's
  `Visualize.Random`, which read and advanced the calling process's `:rand` state.
  `Macaw.Draw` holds no state, so every draw takes a state and answers the value with the
  next state, `{value, state}`.

      iex> alias Macaw.Draw.Random
      iex> {a, state} = Random.uniform(Random.new(42))
      iex> {b, _state} = Random.uniform(state)
      iex> {a == elem(Random.uniform(Random.new(42)), 0), a != b}
      {true, true}

  `new(seed)` is `:rand.seed_s(:exsss, {s, 2s, 3s})`, the state visualize's `seed/1`
  installed in the process, so **a seed draws the same values as visualize's did** for every
  distribution that consumes uniforms in the same order. A parameter of the wrong type is
  `{[name], {:type, :number}}` and one out of range `{[name], {:out_of_range, value}}`, at
  the parameter's name; a state that is no `:rand` state is `{[:state], {:type, :state}}`.
  """

  @typedoc "A `:rand` state, as `:rand.seed_s/2` makes it."
  @type state :: :rand.state()
  @typedoc "A draw: the value and the next state, or the faults of its parameters."
  @type draw(value) :: {value, state()} | {:error, [Macaw.Layers.Fault.t()]}

  defguardp is_state(s)
            when is_tuple(s) and tuple_size(s) == 2 and is_map(elem(s, 0)) and
                   is_map_key(elem(s, 0), :type)

  @doc "The state of an integer seed: `:rand.seed_s(:exsss, {s, 2s, 3s})`."
  @spec new(integer()) :: state() | {:error, [Macaw.Layers.Fault.t()]}
  def new(seed) when is_integer(seed), do: :rand.seed_s(:exsss, {seed, seed * 2, seed * 3})
  def new(_seed), do: {:error, [{[], {:type, :integer}}]}

  @doc "A float in `[min, max)`; `min = 0`, `max = 1`."
  @spec uniform(number(), number(), state()) :: draw(float())
  def uniform(min \\ 0, max \\ 1, state) do
    with :ok <- check(state, min: {min, :any}, max: {max, :any}) do
      {u, state} = :rand.uniform_s(state)
      {min + u * (max - min), state}
    end
  end

  @doc "An integer in `[min, max]`."
  @spec uniform_int(integer(), integer(), state()) :: draw(integer())
  def uniform_int(min, max, _state) when is_integer(min) and is_integer(max) and max < min,
    do: {:error, [{[:max], {:out_of_range, max}}]}

  def uniform_int(min, max, state) when is_integer(min) and is_integer(max) and is_state(state) do
    {k, state} = :rand.uniform_s(max - min + 1, state)
    {min + k - 1, state}
  end

  def uniform_int(min, max, state) do
    {:error,
     integer_faults(min: min, max: max) ++
       if(is_state(state), do: [], else: [{[:state], {:type, :state}}])}
  end

  @doc "A Box–Muller normal variate; `mean = 0`, `stddev = 1`."
  @spec normal(number(), number(), state()) :: draw(float())
  def normal(mean \\ 0, stddev \\ 1, state) do
    with :ok <- check(state, mean: {mean, :any}, stddev: {stddev, :non_negative}) do
      {z, state} = standard_normal(state)
      {mean + z * stddev, state}
    end
  end

  @doc "`exp(normal(mu, sigma))`; `mu = 0`, `sigma = 1`."
  @spec log_normal(number(), number(), state()) :: draw(float())
  def log_normal(mu \\ 0, sigma \\ 1, state) do
    with :ok <- check(state, mu: {mu, :any}, sigma: {sigma, :non_negative}) do
      {z, state} = standard_normal(state)
      x = mu + z * sigma
      if x > 709, do: {:error, [{[:mu], :overflow}]}, else: {:math.exp(x), state}
    end
  end

  @doc "`−ln(1 − u) / lambda`; `lambda = 1`."
  @spec exponential(number(), state()) :: draw(float())
  def exponential(lambda \\ 1, state) do
    with :ok <- check(state, lambda: {lambda, :positive}) do
      {u, state} = :rand.uniform_s(state)
      {-:math.log(1 - u) / lambda, state}
    end
  end

  @doc "`1 / (1 − u)^(1 / alpha)`, at least 1; `alpha = 1`."
  @spec pareto(number(), state()) :: draw(float())
  def pareto(alpha \\ 1, state) do
    with :ok <- check(state, alpha: {alpha, :positive}) do
      {u, state} = :rand.uniform_s(state)

      case power(1 - u, 1 / alpha) do
        p when p > 0 -> {1 / p, state}
        _underflow -> {:error, [{[:alpha], :overflow}]}
      end
    end
  end

  @doc "`1` with probability `p`, else `0`; `p = 0.5`."
  @spec bernoulli(number(), state()) :: draw(0 | 1)
  def bernoulli(p \\ 0.5, state) do
    with :ok <- check(state, p: {p, :unit}), do: flip(p, state)
  end

  defp flip(p, state) do
    {u, state} = :rand.uniform_s(state)
    {if(u < p, do: 1, else: 0), state}
  end

  @doc "The successes in `n` trials of probability `p`; `0` for `n = 0`."
  @spec binomial(non_neg_integer(), number(), state()) :: draw(non_neg_integer())
  def binomial(n, p, state) when is_integer(n) and n >= 0 do
    with :ok <- check(state, p: {p, :unit}) do
      Enum.reduce(1..n//1, {0, state}, fn _i, {k, state} ->
        {hit, state} = flip(p, state)
        {k + hit, state}
      end)
    end
  end

  def binomial(n, p, state) do
    n_faults =
      cond do
        not is_integer(n) -> [{[:n], {:type, :integer}}]
        true -> [{[:n], {:out_of_range, n}}]
      end

    case check(state, p: {p, :unit}) do
      :ok -> {:error, n_faults}
      {:error, faults} -> {:error, n_faults ++ faults}
    end
  end

  @doc "The failures before the first success, `trunc(ln(1 − u) / ln(1 − p))`, `p` in `(0, 1]`."
  @spec geometric(number(), state()) :: draw(non_neg_integer())
  def geometric(p, state) do
    with :ok <- check(state, p: {p, :open_unit}) do
      {u, state} = :rand.uniform_s(state)
      if p == 1, do: {0, state}, else: {trunc(:math.log(1 - u) / :math.log(1 - p)), state}
    end
  end

  @doc "Knuth's multiplication method."
  @spec poisson(number(), state()) :: draw(non_neg_integer())
  def poisson(lambda, state) do
    with :ok <- check(state, lambda: {lambda, :non_negative}),
         do: poisson_loop(:math.exp(-lambda), 1.0, 0, state)
  end

  defp poisson_loop(l, p, k, state) when p > l do
    {u, state} = :rand.uniform_s(state)
    poisson_loop(l, p * u, k + 1, state)
  end

  # Knuth's count is the multiplications less one. visualize answered the multiplications
  # themselves, one too many (its poisson(1) was never 0); the uniforms consumed are the
  # same, and `lambda = 0` consumes none, as visualize's did.
  defp poisson_loop(_l, _p, k, state), do: {max(k - 1, 0), state}

  @doc "Marsaglia–Tsang; a shape below 1 boosted through `shape + 1`; `scale = 1`."
  @spec gamma(number(), number(), state()) :: draw(float())
  def gamma(shape, scale \\ 1, state) do
    with :ok <- check(state, shape: {shape, :positive}, scale: {scale, :positive}) do
      {g, state} = gamma_draw(shape, state)
      {g * scale, state}
    end
  end

  defp gamma_draw(shape, state) when shape < 1 do
    {g, state} = gamma_draw(shape + 1, state)
    {u, state} = :rand.uniform_s(state)
    {g * power(u, 1 / shape), state}
  end

  defp gamma_draw(shape, state) do
    d = shape - 1 / 3
    gamma_loop(d, 1 / :math.sqrt(9 * d), state)
  end

  defp gamma_loop(d, c, state) do
    {x, state} = standard_normal(state)
    v = 1 + c * x

    if v > 0 do
      v = v * v * v
      {u, state} = :rand.uniform_s(state)

      if u < 1 - 0.0331 * x * x * x * x or
           (u > 0 and :math.log(u) < 0.5 * x * x + d * (1 - v + :math.log(v))),
         do: {d * v, state},
         else: gamma_loop(d, c, state)
    else
      gamma_loop(d, c, state)
    end
  end

  @doc "`x / (x + y)`, `x = gamma(alpha)` and `y = gamma(beta)`."
  @spec beta(number(), number(), state()) :: draw(float())
  def beta(alpha, beta, state) do
    with :ok <- check(state, alpha: {alpha, :positive}, beta: {beta, :positive}) do
      {x, state} = gamma_draw(alpha, state)
      {y, state} = gamma_draw(beta, state)
      if x + y > 0, do: {x / (x + y), state}, else: {:error, [{[:alpha], :underflow}]}
    end
  end

  @doc "`scale · (−ln(1 − u))^(1 / shape)`; `scale = 1`."
  @spec weibull(number(), number(), state()) :: draw(float())
  def weibull(shape, scale \\ 1, state) do
    with :ok <- check(state, shape: {shape, :positive}, scale: {scale, :positive}) do
      {u, state} = :rand.uniform_s(state)

      case power(-:math.log(1 - u), 1 / shape) do
        :overflow -> {:error, [{[:shape], :overflow}]}
        p -> {scale * p, state}
      end
    end
  end

  @doc "`location + scale · tan(π (u − 0.5))`; `location = 0`, `scale = 1`."
  @spec cauchy(number(), number(), state()) :: draw(float())
  def cauchy(location \\ 0, scale \\ 1, state) do
    with :ok <- check(state, location: {location, :any}, scale: {scale, :positive}) do
      {u, state} = :rand.uniform_s(state)
      {location + scale * :math.tan(:math.pi() * (u - 0.5)), state}
    end
  end

  @doc "A point uniform over the disc, `r = radius · √u`; `cx = cy = 0`, `radius = 1`."
  @spec in_circle(number(), number(), number(), state()) :: draw({float(), float()})
  def in_circle(cx \\ 0, cy \\ 0, radius \\ 1, state) do
    with :ok <- check(state, cx: {cx, :any}, cy: {cy, :any}, radius: {radius, :non_negative}) do
      {u, state} = :rand.uniform_s(state)
      {v, state} = :rand.uniform_s(state)
      r = radius * :math.sqrt(u)
      theta = 2 * :math.pi() * v
      {{cx + r * :math.cos(theta), cy + r * :math.sin(theta)}, state}
    end
  end

  @doc "A point uniform on the circumference; `cx = cy = 0`, `radius = 1`."
  @spec on_circle(number(), number(), number(), state()) :: draw({float(), float()})
  def on_circle(cx \\ 0, cy \\ 0, radius \\ 1, state) do
    with :ok <- check(state, cx: {cx, :any}, cy: {cy, :any}, radius: {radius, :non_negative}) do
      {u, state} = :rand.uniform_s(state)
      theta = 2 * :math.pi() * u
      {{cx + radius * :math.cos(theta), cy + radius * :math.sin(theta)}, state}
    end
  end

  @doc "A point uniform in the rectangle from `(x0, y0)` to `(x1, y1)`."
  @spec in_rect(number(), number(), number(), number(), state()) :: draw({float(), float()})
  def in_rect(x0, y0, x1, y1, state) do
    with :ok <- check(state, x0: {x0, :any}, y0: {y0, :any}, x1: {x1, :any}, y1: {y1, :any}) do
      {x, state} = uniform(x0, x1, state)
      {y, state} = uniform(y0, y1, state)
      {{x, y}, state}
    end
  end

  @doc """
  `n` calls of `fun`, a 1-arity function of the state answering `{value, state}`, each
  given the state the last answered: `{values, state}`, `[]` for `n ≤ 0`.
  """
  @spec samples((state() -> {term(), state()}), integer(), state()) :: draw([term()])
  def samples(fun, n, state) when is_function(fun, 1) and is_integer(n) and is_state(state) do
    {values, state} =
      Enum.map_reduce(1..max(n, 0)//1, state, fn _i, state ->
        case fun.(state) do
          {value, next} when is_state(next) -> {value, next}
          other -> {other, state}
        end
      end)

    {values, state}
  end

  def samples(fun, n, state) do
    {:error,
     if(is_function(fun, 1), do: [], else: [{[:fun], {:type, :function}}]) ++
       integer_faults(n: n) ++ if(is_state(state), do: [], else: [{[:state], {:type, :state}}])}
  end

  @doc "A Fisher–Yates permutation of a list."
  @spec shuffle([term()], state()) :: draw([term()])
  def shuffle(list, state) when is_list(list) and is_state(state) do
    n = length(list)

    {shuffled, state} =
      Enum.reduce((n - 1)..1//-1, {List.to_tuple(list), state}, fn i, {t, state} ->
        {j, state} = :rand.uniform_s(i + 1, state)
        j = j - 1
        {t |> put_elem(i, elem(t, j)) |> put_elem(j, elem(t, i)), state}
      end)

    {Tuple.to_list(shuffled), state}
  end

  def shuffle(list, state), do: list_faults(list, state)

  @doc "`n` distinct elements of a list (fewer when it is shorter)."
  @spec sample([term()], integer(), state()) :: draw([term()])
  def sample(list, n, state) when is_list(list) and is_integer(n) and is_state(state) do
    {shuffled, state} = shuffle(list, state)
    {Enum.take(shuffled, max(n, 0)), state}
  end

  def sample(list, n, state) do
    {:error,
     if(is_list(list), do: [], else: [{[:list], {:type, :list}}]) ++
       integer_faults(n: n) ++ if(is_state(state), do: [], else: [{[:state], {:type, :state}}])}
  end

  @doc "One element of a list, or `nil` for `[]`."
  @spec pick([term()], state()) :: draw(term())
  def pick([], state) when is_state(state), do: {nil, state}

  def pick(list, state) when is_list(list) and is_state(state) do
    {i, state} = :rand.uniform_s(length(list), state)
    {Enum.at(list, i - 1), state}
  end

  def pick(list, state), do: list_faults(list, state)

  # -- checking ------------------------------------------------------------------------

  defp standard_normal(state) do
    {u1, state} = :rand.uniform_s(state)
    {u2, state} = :rand.uniform_s(state)

    # A zero first uniform has no logarithm; it is drawn again (visualize raised there).
    if u1 == 0.0,
      do: standard_normal(state),
      else: {:math.sqrt(-2 * :math.log(u1)) * :math.cos(2 * :math.pi() * u2), state}
  end

  # `b^e` for `b` in `[0, 1]` or past it, `:overflow` past a float's range.
  defp power(b, e) do
    cond do
      b == 0 -> 0.0
      e * :math.log2(b) > 1000 -> :overflow
      true -> :math.pow(b, e)
    end
  end

  defp check(state, params) do
    faults =
      for({name, {value, range}} <- params, fault <- param(name, value, range), do: fault) ++
        if(is_state(state), do: [], else: [{[:state], {:type, :state}}])

    if faults == [], do: :ok, else: {:error, faults}
  end

  defp param(name, value, _range) when not is_number(value), do: [{[name], {:type, :number}}]

  defp param(name, value, range),
    do: if(in_range?(value, range), do: [], else: [{[name], {:out_of_range, value}}])

  defp in_range?(_v, :any), do: true
  defp in_range?(v, :positive), do: v > 0
  defp in_range?(v, :non_negative), do: v >= 0
  defp in_range?(v, :unit), do: v >= 0 and v <= 1
  defp in_range?(v, :open_unit), do: v > 0 and v <= 1

  defp integer_faults(params),
    do: for({name, v} <- params, not is_integer(v), do: {[name], {:type, :integer}})

  defp list_faults(list, state) do
    {:error,
     if(is_list(list), do: [], else: [{[:list], {:type, :list}}]) ++
       if(is_state(state), do: [], else: [{[:state], {:type, :state}}])}
  end
end
