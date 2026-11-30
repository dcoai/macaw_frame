defmodule Macaw.Frame.Coordinates.Common do
  @moduledoc false
  # What every model's `realize/3` does the same way (spec/03 §1.2, §1.4, §2, §3.3): the
  # frame's pixel box and margins, its plot, its scales through `Macaw.Frame.Scales`, the
  # legend's margin, and the realized model. A model passes what is its own: its default
  # margin, and `prepare`, which answers its projection, layout or panels and the plot its
  # scales range over.

  alias Macaw.Frame.{Coordinates, Scales}
  alias Macaw.Frame.Furniture.Legend
  alias Macaw.Frame.Coordinates.Model
  alias Macaw.Base.Names
  alias Macaw.Layers.Theme

  @systems [:metric, :us, :uk, :as_posted]

  @doc false
  @spec realize(module(), term(), term(), term(), map(), (map() ->
                                                            {:ok, map()} | {:error, list()})) ::
          {:ok, Model.t()} | {:error, list()}
  def realize(module, frame, inputs, opts, default_margin, prepare)
      when is_map(frame) and is_map(inputs) and is_list(opts) do
    name = opts |> Keyword.get(:name) |> spelled()
    path = [:frames, name]
    size = Keyword.get(opts, :size, Coordinates.default_size())

    with {:ok, size} <- size(size),
         {:ok, [fx, fy, fw, fh]} <-
           at(Coordinates.box_of(frame, Keyword.get(opts, :layout), size), path),
         {:ok, margin} <- margin(Map.get(frame, :margin), default_margin, path),
         {:ok, system} <- system(Keyword.get(opts, :units, :as_posted)) do
      {w, h} = size
      box = [fx * w, fy * h, fw * w, fh * h]

      base = %{
        module: module,
        name: name,
        path: path,
        frame: frame,
        inputs: inputs,
        opts: opts,
        size: {fw * w, fh * h},
        box: box,
        component: size,
        system: system,
        prepare: prepare
      }

      legend_opts = legend_opts(opts, inputs)

      with {:ok, model} <- over(base, margin),
           grown = Legend.fit(model, legend_opts),
           {:ok, model} <- if(grown == margin, do: {:ok, model}, else: over(base, grown)) do
        {:ok, %{model | legend_fit: Legend.status(model, legend_opts)}}
      end
    end
  end

  def realize(_module, frame, inputs, opts, _margin, _prepare),
    do: Coordinates.types([{frame, :map, :frame}, {inputs, :map, :inputs}, {opts, :list, :opts}])

  # Each scale whose domain follows the window (`domain: :window`, spec/05 §3.2), given
  # the served window of a slot its layers read, so an axis spans the window asked even
  # where the rows inside it are sparse; one with no served window infers as `:auto`.
  defp windowed(base, inputs) do
    following =
      for {name, %{domain: :window}} <- Map.get(base.frame, :scales) || %{},
          do: Names.name(name)

    with [_ | _] <- following,
         {:ok, nodes} <- Scales.resolved(base.frame, inputs, base.path) do
      layers = inputs |> Map.get(:layers, []) |> List.wrap() |> Enum.filter(&is_map/1)
      slots = inputs |> Map.get(:slots, %{}) |> then(&if(is_map(&1), do: &1, else: %{}))
      reads = Scales.reads(base.module, base.frame, layers, nodes)

      for name <- following,
          window = served_window(reads, name, slots),
          window != nil,
          into: %{},
          do: {name, window}
    else
      _none -> %{}
    end
  end

  defp served_window(reads, name, slots) do
    Enum.find_value(reads, fn {scale, layer, _channel, _reading} ->
      with ^name <- scale,
           %{served: %{window: [from, to]}} when from != nil and to != nil <-
             Map.get(slots, Map.get(layer, :slot)) do
        [from, to]
      else
        _other -> nil
      end
    end)
  end

  # The model over one margin: its plot, what the model prepares, its scales.
  defp over(base, margin) do
    {bw, bh} = base.size

    plot = %{
      width: max(bw - margin.left - margin.right, 0),
      height: max(bh - margin.top - margin.bottom, 0)
    }

    ctx = Map.merge(base, %{margin: margin, plot: plot})

    with {:ok, extras} <- base.prepare.(ctx),
         inputs = Map.get(extras, :inputs, base.inputs),
         scale_plot = Map.get(extras, :scale_plot, plot),
         {:ok, realized} <-
           Scales.realize(base.module, base.frame, inputs, scale_plot,
             path: base.path,
             theme: theme(base.opts),
             domains:
               base.opts
               |> Keyword.get(:domains, %{})
               |> Map.merge(windowed(base, inputs))
               |> Map.merge(Map.get(extras, :domains, %{})),
             reuse: reuse(Keyword.get(base.opts, :reuse)),
             zone: Keyword.get(base.opts, :zone)
           ) do
      layers = inputs |> Map.get(:layers, []) |> List.wrap() |> Enum.filter(&is_map/1)

      model = %Model{
        name: base.module.name(),
        module: base.module,
        frame: base.name,
        size: base.size,
        box: base.box,
        component: base.component,
        margin: margin,
        plot: plot,
        scales: realized.scales,
        domains: realized.domains,
        system: base.system,
        zone: Keyword.get(base.opts, :zone),
        measurer: Keyword.get(base.opts, :measurer),
        node: base.frame,
        scale_nodes: realized.nodes,
        reads:
          Enum.uniq(reads(base.module, base.frame, inputs, layers) ++ Map.get(extras, :reads, [])),
        realized: realized.built,
        layers: Enum.map(layers, &Map.drop(&1, [:table])),
        sync: base.opts |> Keyword.get(:sync) |> spelled(),
        writes_from: writes_from(inputs, layers, base),
        warnings: warnings(base.module, base.frame, inputs, layers, base.path)
      }

      {:ok, struct(model, Map.get(extras, :fields, %{}))}
    end
  end

  defp reuse(%Model{} = model), do: %{scales: model.scales, plot: model.plot, node: model.node}
  defp reuse(_none), do: nil

  # The slots a delivery to which realizes the model again (§1.2): those an inferring
  # scale reads through a layer.
  defp reads(module, frame, inputs, layers) do
    case Scales.resolved(frame, inputs, []) do
      {:ok, nodes} ->
        for {scale, layer, _channel, _reading} <- Scales.reads(module, frame, layers, nodes),
            Scales.infers?(nodes |> Map.fetch!(scale) |> Map.get(:domain, :auto)),
            slot = Map.get(layer, :slot),
            is_binary(slot),
            uniq: true,
            do: slot

      {:error, _faults} ->
        []
    end
  end

  # What the model's writes depend on (§5.1): whether a layer reads a slot with a declared
  # identity, the window field's type of the slots its layers read, the design's
  # interaction when it acts on this frame.
  defp writes_from(inputs, layers, base) do
    slots = inputs |> Map.get(:slots, %{}) |> map() |> Names.keys()

    schemas =
      for layer <- layers,
          {:ok, %{schema: %Macaw.Data.Schema{} = s}} <- [
            Map.fetch(slots, Map.get(layer, :slot) || "")
          ],
          do: s

    # A slot declares an identity by its schema, or, before any schema reaches the frame
    # (declarations, spec/01 §2.2), by the document's own `requires` of `:identity`.
    declared =
      inputs
      |> Map.get(:design, %{})
      |> then(&if(is_map(&1), do: Map.get(&1, :slots) || %{}, else: %{}))
      |> map()

    required? =
      Enum.any?(layers, fn layer ->
        case Map.get(declared, Map.get(layer, :slot) || "") do
          %{requires: %{} = requires} ->
            Enum.any?(requires, fn {_f, r} -> :identity in List.wrap(r) end)

          _other ->
            false
        end
      end)

    %{
      identity: required? or Enum.any?(schemas, &(Macaw.Data.Schema.identity(&1) != [])),
      window: schemas |> Enum.map(&window_type/1) |> Enum.reject(&is_nil/1) |> List.first(),
      interaction: interaction(Map.get(inputs, :design), base.name)
    }
  end

  defp window_type(schema) do
    case Macaw.Data.Schema.window_field(schema) do
      nil -> nil
      field -> schema.fields |> Map.fetch!(field) |> Map.get(:type)
    end
  end

  # The design's interaction when this frame is the one it acts on: the frame it names,
  # else the design's first by name (spec/02 §2.8).
  defp interaction(%{interaction: %{} = node} = design, name) do
    frames =
      design
      |> Map.get(:frames, %{})
      |> map()
      |> Map.keys()
      |> Enum.map(&spelled/1)
      |> Enum.sort()

    acting = spelled(Map.get(node, :frame)) || List.first(frames)
    if acting == name, do: node, else: %{}
  end

  defp interaction(_design, _name), do: %{}

  # A constant on a text layer's position feeds a domain (§2.3, visualize D-124): a
  # warning the model carries.
  defp warnings(module, frame, inputs, layers, _path) do
    case Scales.resolved(frame, inputs, []) do
      {:ok, nodes} ->
        for {scale, %{kind: kind} = layer, channel, n} <-
              Scales.reads(module, frame, layers, nodes),
            kind in ["text", :text],
            is_number(n),
            Scales.infers?(nodes |> Map.fetch!(scale) |> Map.get(:domain, :auto)),
            do: {Scales.layer_path(layer) ++ [:channels, channel], {:feeds_domain, scale, n}}

      {:error, _faults} ->
        []
    end
  end

  @doc false
  # What the legend's layout reads beside the model: the theme, the design's styles and the
  # slots' schemas, for declared names.
  @spec legend_opts(keyword(), map()) :: keyword()
  def legend_opts(opts, inputs) do
    slots = inputs |> Map.get(:slots, %{}) |> map()

    schemas =
      for {name, %{schema: %Macaw.Data.Schema{} = schema}} <- slots,
          into: %{},
          do: {spelled(name), schema}

    styles = inputs |> Map.get(:design, %{}) |> map() |> Map.get(:styles, %{}) |> map()
    [theme: theme(opts), styles: styles, schemas: schemas, mode: :literal]
  end

  @doc false
  # The theme a realization draws with: the option's, else the default.
  @spec theme(keyword()) :: Theme.t()
  def theme(opts) do
    case Keyword.get(opts, :theme) do
      %Theme{} = theme -> theme
      _none -> Theme.default()
    end
  end

  defp size({w, h} = size) when is_number(w) and is_number(h) and w > 0 and h > 0, do: {:ok, size}
  defp size(_size), do: {:error, [{[:size], {:type, :size}}]}

  defp at({:ok, box}, _path), do: {:ok, box}
  defp at({:error, faults}, path), do: {:error, for({p, r} <- faults, do: {path ++ p, r})}

  defp margin(nil, default, _path), do: {:ok, default}

  defp margin(%{} = node, default, path) when not is_struct(node) do
    faults =
      for side <- [:top, :right, :bottom, :left],
          value = Map.get(node, side),
          value != nil and not is_number(value),
          do: {path ++ [:margin, side], {:type, :number}}

    if faults == [],
      do:
        {:ok,
         Map.new(
           [:top, :right, :bottom, :left],
           &{&1, Map.get(node, &1) || Map.fetch!(default, &1)}
         )},
      else: {:error, faults}
  end

  defp margin(_node, _default, path),
    do: {:error, [{path ++ [:margin], {:type, {:node, :margin}}}]}

  defp system(system) when system in @systems, do: {:ok, system}

  defp system(system) when is_binary(system) do
    case Enum.find(@systems, &(Atom.to_string(&1) == system)) do
      nil -> {:error, [{[:units], {:enum, @systems}}]}
      found -> {:ok, found}
    end
  end

  defp system(_system), do: {:error, [{[:units], {:enum, @systems}}]}

  defp map(map) when is_map(map) and not is_struct(map), do: map
  defp map(_other), do: %{}

  defp spelled(nil), do: nil
  defp spelled(name) when is_binary(name), do: name
  defp spelled(name) when is_atom(name), do: Names.name(name)
  defp spelled(other), do: inspect(other)
end
