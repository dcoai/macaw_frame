defmodule Macaw.Draw.Shape.Runs do
  @moduledoc false
  # The defined runs of spec/07 §1.2, shared by `Line`, `Area` and `PercentileBand`: the
  # data split where `defined` answers a falsy value or a coordinate is no number, each
  # run's points in data order, runs of one point dropped (they draw nothing). One pass
  # over the data, the runs collected in reverse and turned once.

  # `point` answers a datum's point, or `nil` when a coordinate is undefined.
  @spec split([term()], (term() -> term()) | nil, (term() -> term() | nil)) :: [[term()]]
  def split(data, defined, point) do
    {runs, run} =
      Enum.reduce(data, {[], []}, fn d, {runs, run} ->
        case read(d, defined, point) do
          nil -> {close(runs, run), []}
          p -> {runs, [p | run]}
        end
      end)

    runs |> close(run) |> Enum.reverse()
  end

  defp read(d, nil, point), do: point.(d)

  defp read(d, defined, point) do
    if defined.(d) in [nil, false], do: nil, else: point.(d)
  end

  defp close(runs, []), do: runs
  defp close(runs, [_one]), do: runs
  defp close(runs, run), do: [Enum.reverse(run) | runs]

  # Whether every datum is a pair of numbers: then, read by the default accessors with no
  # predicate, the data are one run as they are, and nothing is rebuilt (spec/07 §26).
  @spec points?([term()]) :: boolean()
  def points?([{x, y} | rest]) when is_number(x) and is_number(y), do: points?(rest)
  def points?([]), do: true
  def points?(_data), do: false

  # Whether runs handed to `runs_path/2` are lists of points `valid?` accepts: `:ok`, or
  # the first bad one's fault at `[1, run, point]`.
  @spec check(term(), (term() -> boolean())) :: :ok | {:error, [Macaw.Layers.Fault.t()]}
  def check(runs, valid?) when is_list(runs), do: check(runs, valid?, 0)
  def check(_runs, _valid?), do: {:error, [{[1], {:type, :list}}]}

  defp check([], _valid?, _i), do: :ok

  defp check([run | rest], valid?, i) when is_list(run) do
    case Enum.find_index(run, &(not valid?.(&1))) do
      nil -> check(rest, valid?, i + 1)
      j -> {:error, [{[1, i, j], {:type, :point}}]}
    end
  end

  defp check([_run | _rest], _valid?, i), do: {:error, [{[1, i], {:type, :list}}]}

  @doc false
  @spec point?(term()) :: boolean()
  def point?({x, y}) when is_number(x) and is_number(y), do: true
  def point?(_p), do: false

  @doc false
  @spec pair?(term()) :: boolean()
  def pair?({top, bottom}), do: point?(top) and point?(bottom)
  def pair?(_p), do: false
end
