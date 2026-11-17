defmodule Macaw.Frame.Style.Explain do
  @moduledoc false
  # Where an element's look came from (spec/02 §15.3), copied from visualize's
  # `Visualize.Chart.Style.Explain`: a compiled site's contributions lowest first, by the
  # layers of §3.7, each part's resolved value, whether the kind draws it, and its chain.

  alias Macaw.Frame.{Compiled, Style}
  alias Macaw.Frame.Style.{Defaults, Generated, Parts}
  alias Macaw.Layers.Theme

  @drawn_parts [:fill, :stroke, :marker, :font, :text]

  @doc false
  @spec explain(Compiled.t(), keyword()) :: {:ok, map()} | {:error, [Macaw.Layers.Fault.t(), ...]}
  def explain(%Compiled{} = compiled, opts) do
    at = Keyword.get(opts, :at)

    case site(compiled, at) do
      {:ok, path, site} ->
        datum = Keyword.get(opts, :datum)
        state = Keyword.get(opts, :state)
        stack = if state, do: Style.with_state(site.stack, state), else: List.wrap(site.stack)
        styles = Map.get(compiled.design, :styles) || %{}
        theme = compiled.theme

        contributions =
          [%{layer: :theme, container: :theme, node: Defaults.base()}] ++
            containers(site) ++
            entries(stack, state, styles, theme, datum, compiled.options)

        laid =
          Enum.reduce(contributions, %{}, fn %{node: node}, acc ->
            Parts.merge(acc, Parts.normalize(node))
          end)

        drawn = drawn_parts(compiled, path)

        parts =
          Map.new(laid, fn {part, value} ->
            {part,
             %{
               value: value,
               drawn: part not in @drawn_parts or part in drawn,
               chain: chain(contributions, part)
             }}
          end)

        {:ok, %{at: path, kind: site.kind, state: state, parts: parts}}

      :error ->
        {:error, [{[:at], {:unknown, :site, at}}]}
    end
  end

  # The site at a path: the path itself, or the node's `style` site under it.
  defp site(%Compiled{styles: %{sites: sites}}, at) when is_list(at) do
    case Map.fetch(sites, at) do
      {:ok, site} ->
        {:ok, at, site}

      :error ->
        case Map.fetch(sites, at ++ [:style]) do
          {:ok, site} -> {:ok, at ++ [:style], site}
          :error -> :error
        end
    end
  end

  defp site(_compiled, _at), do: :error

  # Layers 2 and 3 of the precedence (§3.7, §3.8): each container's part defaults, then its
  # entry for the site's layer kind, farthest first.
  defp containers(site) do
    Enum.flat_map(site.containers, fn {container, node} ->
      [
        %{layer: :defaults, container: container, node: Defaults.parts(node)},
        %{layer: :kind, container: container, node: Defaults.entry(node, site.kind)}
      ]
    end)
  end

  # The site's stack entries, left to right, each by its layer of §3.7.
  defp entries(stack, state, styles, theme, datum, options) do
    last = length(stack) - 1

    stack
    |> Enum.with_index()
    |> Enum.map(fn {entry, i} ->
      entry(entry, i == last, state, styles, theme, datum, options)
    end)
  end

  defp entry(name, _last?, state, styles, theme, _datum, _options) when is_binary(name) do
    layer =
      cond do
        name == state -> :state
        Map.has_key?(styles, name) -> :style
        true -> :palette
      end

    %{layer: layer, style: name, node: Style.lookup(styles, name, theme)}
  end

  defp entry({:field, field} = via, _last?, _state, styles, theme, datum, _options) do
    reading = read(datum, field)

    node =
      if is_binary(reading) and named?(styles, reading, theme),
        do: Style.lookup(styles, reading, theme),
        else: %{}

    %{layer: :field, via: via, field: field, value: reading, style: reading, node: node}
  end

  defp entry({:generate, name, args} = via, _last?, _state, styles, theme, datum, options) do
    read = fn field -> read(datum, field) end
    registry = Map.get(options, :registry, %{})

    {node, result} =
      with {:ok, result} <-
             Macaw.Draw.Generators.call(registry, via, read, %{theme: theme}),
           {:ok, laid} <- Generated.style(result) do
        {Style.stack(styles, laid, theme), result}
      else
        {:error, [{_path, reason} | _]} -> {%{}, {:fault, reason}}
        {:error, reason} -> {%{}, {:fault, reason}}
      end

    %{
      layer: :generator,
      via: via,
      generators: %{name: name, args: Enum.map(args, &argument(&1, read)), result: result},
      node: node
    }
  end

  defp entry(%{} = node, last?, _state, _styles, _theme, _datum, _options)
       when not is_struct(node),
       do: %{layer: if(last?, do: :local, else: :inline), node: Parts.normalize(node)}

  defp entry(other, _last?, _state, _styles, _theme, _datum, _options),
    do: %{layer: :inline, via: other, node: %{}}

  defp argument({:field, field}, read), do: read.(field)
  defp argument(literal, _read), do: literal

  defp named?(styles, name, theme),
    do: Map.has_key?(styles, name) or name in Theme.style_names(theme)

  defp read(datum, field) when is_map(datum) do
    case Map.fetch(datum, field) do
      {:ok, value} -> value
      :error -> nil
    end
  end

  defp read(_datum, _field), do: nil

  # Every contribution that sets the part, lowest first.
  defp chain(contributions, part) do
    for %{node: node} = contribution <- contributions,
        node = Parts.normalize(node),
        Map.has_key?(node, part) do
      value = Map.fetch!(node, part)

      %{
        layer: contribution.layer,
        container: Map.get(contribution, :container),
        style: Map.get(contribution, :style),
        via: Map.get(contribution, :via),
        field: Map.get(contribution, :field),
        value: value,
        set:
          if(is_map(value) and not is_struct(value),
            do: value |> Map.keys() |> Enum.sort(),
            else: [part]
          ),
        generators: Map.get(contribution, :generators),
        reading: Map.get(contribution, :value)
      }
    end
  end

  # The parts the site's layer kind draws (04 §1.1 `parts/0`): every part without a kind.
  defp drawn_parts(%Compiled{layers: layers}, [:layers, i, :style]) do
    case Enum.at(layers, i) do
      %{module: module} when is_atom(module) and module != nil ->
        if function_exported?(module, :parts, 0), do: module.parts(), else: @drawn_parts

      _none ->
        @drawn_parts
    end
  end

  defp drawn_parts(_compiled, _path), do: @drawn_parts
end
