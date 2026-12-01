defmodule Macaw.Frame.GuardsTest do
  # The package's shape, checked from its sources: what it depends on, what it may
  # reference, what it never carries over from visualize, and that it is pure Elixir
  # (spec/00 §1.1, §6; spec/14 §6). That Macaw.Draw names no component, Frame or data
  # module is macaw_draw's to hold, by its dependencies (macaw_draw spec/00 §2).
  use ExUnit.Case, async: true

  @lib Path.wildcard("lib/**/*.ex")

  # Every module a source file names, by alias or remote call: [Macaw.Data.Table, ...].
  defp modules(file) do
    {:ok, ast} = file |> File.read!() |> Code.string_to_quoted()

    {_, found} =
      Macro.prewalk(ast, MapSet.new(), fn
        {:__aliases__, _, parts} = node, acc when is_list(parts) ->
          if Enum.all?(parts, &is_atom/1),
            do: {node, MapSet.put(acc, Module.concat(parts))},
            else: {node, acc}

        {{:., _, [mod, _fun]}, _, _} = node, acc when is_atom(mod) ->
          {node, MapSet.put(acc, mod)}

        node, acc ->
          {node, acc}
      end)

    found
  end

  defp under?(mod, prefix) do
    name = inspect(mod)
    name == prefix or String.starts_with?(name, prefix <> ".")
  end

  defp offending(files, prefixes) do
    for file <- files,
        mod <- modules(file),
        Enum.any?(prefixes, &under?(mod, &1)),
        do: {file, mod}
  end

  test "the family dependencies are macaw_base, macaw_layers, macaw_units, macaw_format, macaw_draw, macaw_data and macaw_component only" do
    family =
      Mix.Project.config()[:deps]
      |> Enum.map(&elem(&1, 0))
      |> Enum.filter(&String.starts_with?(Atom.to_string(&1), "macaw"))

    allowed = [
      :macaw_base,
      :macaw_layers,
      :macaw_units,
      :macaw_format,
      :macaw_draw,
      :macaw_data,
      :macaw_component
    ]

    assert family -- allowed == []
    assert :macaw_draw in family

    assert offending(@lib, ~w(Macaw.Live Macaw.Surface Macaw.State Macaw.Page Visualize)) == []

    # Macaw.Draw is a dependency now: no module is defined under it here.
    refute Enum.any?(@lib, &String.starts_with?(&1, "lib/macaw/draw"))
  end

  test "no module under lib/ carries over a board-era mechanism by name" do
    names = ~w(Board Feed VirtualSource Interaction TileProxy Snapshot SyncGroup)

    hits =
      for file <- @lib,
          mod <- modules(file),
          # An Erlang module (:math) has no Elixir parts to name a mechanism.
          String.starts_with?(Atom.to_string(mod), "Elixir."),
          part <- Module.split(mod),
          part in names,
          do: {file, mod}

    assert hits == []
  end

  test "pure Elixir: no native toolchain in the lock, no NIF loaded, no native switch" do
    lock = Mix.Dep.Lock.read()

    for native <- ~w(rustler zigler nx exla)a do
      refute Map.has_key?(lock, native), "mix.lock names #{native}"
    end

    # The one native toolchain in the lock is the component kit's HTML reader, lazy_html,
    # a test-only dependency (spec/14 §9's consumer compile cannot load it): nothing else
    # reaches elixir_make or cc_precompiler.
    toolchain = [:elixir_make, :cc_precompiler]

    reaching =
      for {name, entry} <- lock,
          name not in toolchain,
          deps = if(is_tuple(entry) and tuple_size(entry) >= 6, do: elem(entry, 5), else: []),
          Enum.any?(deps, fn dep -> elem(dep, 0) in toolchain end),
          do: name

    assert reaching in [[], [:lazy_html]]

    assert {:lazy_html, "~> 0.1", only: :test} in Mix.Project.config()[:deps]

    for file <- @lib do
      source = File.read!(file)
      refute source =~ "load_nif", "#{file} loads a NIF"
      refute source =~ "@on_load", "#{file} has an on_load hook"
    end

    refute File.exists?("mix.native.lock")
    refute File.read!("mix.exs") =~ "MACAW_FRAME_NATIVE"
  end

  test "no file under lib/ uses try, catch or rescue" do
    for file <- @lib do
      {:ok, ast} = file |> File.read!() |> Code.string_to_quoted()

      {_, found} =
        Macro.prewalk(ast, [], fn
          {:try, _, _} = node, acc -> {node, [:try | acc]}
          {key, _} = node, acc when key in [:rescue, :catch] -> {node, [key | acc]}
          node, acc -> {node, acc}
        end)

      assert found == [], "#{file} uses try, catch or rescue"
    end
  end
end
