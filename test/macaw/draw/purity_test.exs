defmodule Macaw.Draw.PurityTest do
  # Macaw.Draw is a library of pure functions that depends on macaw_base, macaw_layers,
  # macaw_units and macaw_format alone (spec/06 §1.1), read from the compiled modules' own
  # import tables: every remote call a module can make is there.
  use ExUnit.Case, async: true

  @allowed_prefixes ~w(Macaw.Draw Macaw.Base Macaw.Layers Macaw.Units Macaw.Format)

  # The calls that read state or the clock, whatever module they are in.
  @impure [
    {Process, :get},
    {Process, :put},
    {Process, :delete},
    {:erlang, :get},
    {:erlang, :put},
    {:erlang, :erase},
    {:rand, :uniform},
    {:rand, :uniform_real},
    {:rand, :normal},
    {:rand, :seed},
    {:ets, nil},
    {:persistent_term, nil},
    {Application, nil},
    {:application, nil},
    {System, :os_time},
    {System, :system_time},
    {System, :monotonic_time},
    {DateTime, :utc_now},
    {NaiveDateTime, :utc_now},
    {Date, :utc_today},
    {:os, :timestamp},
    {:os, :system_time},
    {:erlang, :system_time},
    {:erlang, :monotonic_time},
    {:erlang, :timestamp},
    {Regex, :compile},
    {Regex, :compile!}
  ]

  # Port and System.find_executable are the raster target's alone (spec/10 §9).
  @raster_only [{Port, nil}, {:erlang, :open_port}, {System, :find_executable}]
  @raster Macaw.Draw.Render.Raster

  defp draw_modules do
    {:ok, modules} = :application.get_key(:macaw_frame, :modules)
    Enum.filter(modules, &String.starts_with?(inspect(&1), "Macaw.Draw"))
  end

  defp imports(module) do
    {:ok, {^module, [imports: imports]}} = :beam_lib.chunks(:code.which(module), [:imports])
    imports
  end

  # Erlang's libraries, and Elixir's beside them wherever Elixir is installed.
  defp roots,
    do: [List.to_string(:code.lib_dir()), Path.dirname(List.to_string(:code.lib_dir(:elixir)))]

  defp standard?(module) do
    case :code.which(module) do
      :preloaded ->
        true

      path when is_list(path) ->
        Enum.any?(roots(), &String.starts_with?(List.to_string(path), &1))

      _ ->
        false
    end
  end

  # Elixir's protocols, consolidated into the build rather than read from its library.
  @protocols [String.Chars, List.Chars, Enumerable, Collectable, Inspect]

  defp allowed?(module) when module in @protocols, do: true

  defp allowed?(module) do
    name = inspect(module)

    Enum.any?(@allowed_prefixes, &(name == &1 or String.starts_with?(name, &1 <> "."))) or
      standard?(module)
  end

  defp matches?({m, f, _a}, list),
    do: Enum.any?(list, fn {lm, lf} -> lm == m and lf in [nil, f] end)

  # scales-draw-pure
  @tag verifies: ["spec/06-draw-scales.md#scales-draw-pure"]
  test "a scan of every Macaw.Draw module's remote calls finds none outside Macaw.Draw, Macaw.Base, Macaw.Layers, Macaw.Units, Macaw.Format, Elixir's standard library and Erlang's, and none to the process dictionary, :rand's implicit state, ETS, :persistent_term, Application or the system clock; Port and System.find_executable appear in Macaw.Draw.Render.Raster alone",
    do: scales_draw_pure()

  defp scales_draw_pure do
    found =
      for module <- draw_modules(),
          {m, _f, _a} = call <- imports(module),
          not allowed?(m) or matches?(call, @impure) or
            (module != @raster and matches?(call, @raster_only)),
          do: {module, call}

    assert found == []
    assert draw_modules() != []
  end
end
