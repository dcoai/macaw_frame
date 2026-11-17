defmodule Macaw.Frame.Test.Calls do
  @moduledoc """
  Calls counted: how many times a run of a function calls each of some functions
  (spec/04 §1.3, §1.12: a layer reads packed columns, never rows through `Table.get/2`).

  The run is in a process of its own, traced by a trace session of its own, so it never
  disturbs another tracer and other tests may run beside it.
  """

  @doc "The calls `fun` makes to each `{module, function, arity}`, and its result."
  @spec count((-> result), [mfa()]) :: {%{mfa() => non_neg_integer()}, result}
        when result: term()
  def count(fun, mfas) when is_function(fun, 0) and is_list(mfas) do
    parent = self()
    tag = make_ref()
    session = :trace.session_create(:macaw_frame_calls, parent, [])

    {pid, monitor} =
      spawn_monitor(fn ->
        receive do: (:go -> :ok)
        send(parent, {tag, fun.()})
        receive do: (:stop -> :ok)
      end)

    :trace.process(session, pid, true, [:call])
    for mfa <- mfas, do: :trace.function(session, mfa, true, [:local])
    send(pid, :go)

    result =
      receive do
        {^tag, result} -> result
      end

    ref = :trace.delivered(session, pid)
    receive do: ({:trace_delivered, ^pid, ^ref} -> :ok)
    counts = counted(pid, Map.new(mfas, &{&1, 0}))
    send(pid, :stop)
    receive do: ({:DOWN, ^monitor, :process, ^pid, _} -> :ok)
    :trace.session_destroy(session)
    {counts, result}
  end

  defp counted(pid, counts) do
    receive do
      {:trace, ^pid, :call, {m, f, args}} ->
        counted(pid, Map.update(counts, {m, f, length(args)}, 1, &(&1 + 1)))
    after
      0 -> counts
    end
  end
end
