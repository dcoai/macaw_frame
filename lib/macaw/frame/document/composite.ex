defmodule Macaw.Frame.Document.Composite do
  @moduledoc """
  The frame document's part of composition (spec/02 §8.4, §16.4): where a composite's
  site lands, how its `defaults` reach what it places, how a whole saved design is placed
  under a key, how ids left at reference sites resolve, and how a whole design cuts into
  inline sites. The machinery (use sites, the stack, flattening) is
  `Macaw.Layers.Composite`'s; `Macaw.Frame.Document` answers its hooks from here.

      iex> design = %{frames: %{"main" => %{kind: "polar"}}, layers: [%{kind: "arc", id: "needle"}]}
      iex> Macaw.Frame.Document.Composite.place_whole(design, "gauge")
      {:ok, %{frames: %{"gauge" => %{kind: "polar"}}, layers: [%{kind: "arc", id: "gauge_needle", frame: "gauge"}]}}
  """

  alias Macaw.Frame.Style.Parts
  alias Macaw.Layers.{Use, Var}

  @defaulted [:layer, :label, :axis]

  # -- scope (§8.4, D-174) --------------------------------------------------------------------

  @doc """
  A site's contribution with its composite's `defaults` written under what it places: each
  layer, label and axis, and each whole frame, takes the composite's defaults farther and
  its own nearer. A composite with no defaults leaves the contribution as it is.
  """
  @spec scope(term(), term(), term()) :: term()
  def scope(%{defaults: %{} = defaults}, contribution, _key)
      when is_map(contribution) and not is_struct(contribution) and map_size(defaults) > 0 do
    Map.new(contribution, fn
      {kind, %{} = node} when kind in @defaulted and not is_struct(node) ->
        {kind, under(node, defaults)}

      {list, nodes} when list in [:layers, :labels] and is_list(nodes) ->
        {list, Enum.map(nodes, &under(&1, defaults))}

      {:frames, %{} = frames} when not is_struct(frames) ->
        {:frames, frames(frames, defaults)}

      other ->
        other
    end)
  end

  def scope(_composite, contribution, _key), do: contribution

  defp frames(frames, defaults) do
    Map.new(frames, fn
      {name, %{kind: _} = frame} when not is_struct(frame) ->
        {name, under(frame, defaults)}

      {name, %{axes: axes} = frame} when is_list(axes) ->
        {name, %{frame | axes: Enum.map(axes, &under(&1, defaults))}}

      other ->
        other
    end)
  end

  # A node's defaults with the composite's under its own: farther first, nearer last.
  defp under(%{} = node, defaults) when not is_struct(node) do
    case Map.get(node, :defaults) do
      %{} = own when not is_struct(own) -> %{node | defaults: merge_defaults(defaults, own)}
      %Var{} -> node
      _none -> Map.put(node, :defaults, defaults)
    end
  end

  defp under(node, _defaults), do: node

  @doc """
  Two defaults nodes laid by the style merge rule (§3.5, §3.8): `over` nearer, each kind
  entry merged as its own node.
  """
  @spec merge_defaults(map(), map()) :: map()
  def merge_defaults(lower, higher) do
    {kinds_lower, parts_lower} = Map.split_with(lower, fn {k, _v} -> is_binary(k) end)
    {kinds_higher, parts_higher} = Map.split_with(higher, fn {k, _v} -> is_binary(k) end)

    kinds =
      Map.merge(kinds_lower, kinds_higher, fn _kind, a, b -> Parts.merge(a, b) end)

    Map.merge(Parts.merge(parts_lower, parts_higher), kinds)
  end

  # -- a whole design under a key (§16.4, visualize #384) ---------------------------------------

  @doc """
  A keyed whole-design contribution placed under its key: a design of one frame lands as
  `frames[key]`, of several as `frames["<key>_<name>"]`; its layers and labels retargeted
  to the renamed frames, its adoptions following the rename, and its layers' and labels'
  ids prefixed by the key, so two copies of one saved design never merge.
  """
  @spec place_whole(term(), term()) :: {:ok, map()}
  def place_whole(%{frames: %{} = frames} = design, key)
      when is_binary(key) and not is_struct(frames) and map_size(frames) > 0 do
    renames = renames(frames, key)
    one = if map_size(frames) == 1, do: renames |> Map.values() |> hd()

    placed =
      design
      |> Map.put(
        :frames,
        Map.new(frames, fn {name, frame} ->
          {Map.fetch!(renames, name), adopted(frame, renames)}
        end)
      )
      |> retarget(:layers, renames, one, key)
      |> retarget(:labels, renames, one, key)

    {:ok, placed}
  end

  def place_whole(design, _key), do: {:ok, design}

  defp renames(frames, key) when map_size(frames) == 1,
    do: Map.new(frames, fn {name, _} -> {name, key} end)

  defp renames(frames, key), do: Map.new(frames, fn {name, _} -> {name, "#{key}_#{name}"} end)

  defp adopted(%{scales: %{} = scales} = frame, renames) when not is_struct(scales) do
    %{
      frame
      | scales:
          Map.new(scales, fn
            {name, {:frame, owner, scale}} ->
              {name, {:frame, Map.get(renames, owner, owner), scale}}

            other ->
              other
          end)
    }
  end

  defp adopted(frame, _renames), do: frame

  defp retarget(design, list, renames, one, key) do
    case Map.get(design, list) do
      nodes when is_list(nodes) ->
        Map.put(design, list, Enum.map(nodes, &retarget_node(&1, renames, one, key)))

      _none ->
        design
    end
  end

  defp retarget_node(%{} = node, renames, one, key) when not is_struct(node) do
    node =
      case Map.get(node, :frame) do
        name when is_binary(name) -> %{node | frame: Map.get(renames, name, name)}
        _none when is_binary(one) -> Map.put(node, :frame, one)
        _none -> node
      end

    case Map.get(node, :id) do
      id when is_binary(id) -> %{node | id: "#{key}_#{id}"}
      _none -> node
    end
  end

  defp retarget_node(node, _renames, _one, _key), do: node

  # -- ids at reference sites (§8.4, §16.2, D-103) ----------------------------------------------

  @doc """
  The ids left at reference sites of a flattened design resolved through `fetch`: a style
  id inlined where it stands, a scale id declared under its frame's `scales` and a slot or
  paint id under `slots` or `defs`, each under a synthesized key (`"scale:4"`); an id the
  fetch does not hold masks its site and is reported as `{id, path}`.
  """
  @spec inline(map(), (term() -> {:ok, map()} | :error)) :: {map(), [{term(), list()}]}
  def inline(design, fetch) when is_map(design) and is_function(fetch, 1) do
    {design, missing} = walk(design, [], fetch, %{design: design, missing: []})
    {declare(design, missing), Enum.reverse(missing.missing)}
  end

  def inline(design, _fetch), do: {design, []}

  defp walk({kind, n} = id, path, fetch, acc)
       when kind in [:style, :scale, :slot, :paint] and is_integer(n) and n > 0 do
    case fetch.(id) do
      {:ok, body} -> {resolved(kind, n, body), record(acc, kind, n, body)}
      :error -> {:masked, %{acc | missing: [{id, path} | acc.missing]}}
    end
  end

  defp walk(%_{} = struct, _path, _fetch, acc), do: {struct, acc}

  defp walk(map, path, fetch, acc) when is_map(map) do
    Enum.reduce(map, {%{}, acc}, fn {k, v}, {out, acc} ->
      case walk(v, path ++ [k], fetch, acc) do
        {:masked, acc} -> {out, acc}
        {v, acc} -> {Map.put(out, k, v), acc}
      end
    end)
  end

  defp walk(list, path, fetch, acc) when is_list(list) do
    {items, acc} =
      list
      |> Enum.with_index()
      |> Enum.reduce({[], acc}, fn {v, i}, {out, acc} ->
        case walk(v, path ++ [i], fetch, acc) do
          {:masked, acc} -> {out, acc}
          {v, acc} -> {[v | out], acc}
        end
      end)

    {Enum.reverse(items), acc}
  end

  defp walk(other, _path, _fetch, acc), do: {other, acc}

  # A style is inlined; a scale, a slot or a paint is named by its synthesized key.
  defp resolved(:style, _n, body), do: body(:style, body)
  defp resolved(kind, n, _body), do: "#{kind}:#{n}"

  defp record(acc, :style, _n, _body), do: acc

  defp record(acc, kind, n, body),
    do:
      Map.update(
        acc,
        :declared,
        [{kind, n, body(kind, body)}],
        &[{kind, n, body(kind, body)} | &1]
      )

  defp body(kind, %{} = body) do
    case Map.to_list(body) do
      [{^kind, inner}] -> inner
      _whole -> body
    end
  end

  defp declare(design, acc) do
    Enum.reduce(Map.get(acc, :declared, []), design, fn
      {:scale, n, body}, design ->
        update_frames(
          design,
          &Map.update(&1, :scales, %{"scale:#{n}" => body}, fn s ->
            Map.put(s, "scale:#{n}", body)
          end)
        )

      {:slot, n, body}, design ->
        Map.update(design, :slots, %{"slot:#{n}" => body}, &Map.put(&1, "slot:#{n}", body))

      {:paint, n, body}, design ->
        Map.update(design, :defs, %{"paint:#{n}" => body}, &Map.put(&1, "paint:#{n}", body))
    end)
  end

  defp update_frames(%{frames: %{} = frames} = design, fun) when not is_struct(frames),
    do: %{
      design
      | frames:
          Map.new(frames, fn {name, frame} ->
            {name, if(is_map(frame) and not is_struct(frame), do: fun.(frame), else: frame)}
          end)
    }

  defp update_frames(design, _fun), do: design

  # -- decomposition (§8.4; 14 §4) ---------------------------------------------------------------

  # Every design key and where it decomposes: a site of its own wrapper, keyed by name for
  # a name map, one site per element of a list, or the frames' own rule.
  @sites %{
    meta: :whole,
    theme: :whole,
    interaction: :whole,
    defaults: :whole,
    budget: :whole,
    layout: :whole,
    slots: {:keyed, :slot},
    vars: {:keyed, :var},
    styles: {:keyed, :style},
    defs: {:keyed, :paint},
    layers: {:each, :layer},
    labels: {:each, :label},
    frames: :frames
  }

  design_keys = Enum.map(Macaw.Frame.Document.Schema.describe(:design), & &1.key)

  if Enum.sort(Map.keys(@sites)) != Enum.sort(design_keys) do
    raise CompileError,
      description:
        "every key of the frame document has a place in decomposition (spec/14 §4): " <>
          "#{inspect(design_keys -- Map.keys(@sites))} have none"
  end

  @doc """
  A whole design as inline sites, one kind each, keyed where the design keys them, in a
  stable order: flattening them is the design again (spec/14 §4). One frame is its own
  site with a site per scale and per axis; several are a site per whole frame.
  """
  @spec decompose(term()) :: [Use.t()]
  def decompose(design) when is_map(design) and not is_struct(design) do
    design
    |> Enum.sort_by(fn {key, _value} -> order(key) end)
    |> Enum.flat_map(fn {key, value} -> sites(Map.get(@sites, key), key, value) end)
    |> Enum.with_index(1)
    |> Enum.map(fn {{local, key}, i} -> %Use{id: {:use, i}, local: local, key: key} end)
  end

  def decompose(_design), do: []

  @order [
    :meta,
    :theme,
    :slots,
    :vars,
    :styles,
    :defs,
    :defaults,
    :interaction,
    :budget,
    :layout,
    :frames,
    :layers,
    :labels
  ]
  defp order(key), do: Enum.find_index(@order, &(&1 == key)) || length(@order)

  defp sites(:whole, key, value), do: [{%{key => value}, nil}]

  defp sites({:keyed, wrapper}, _key, %{} = map) when not is_struct(map) do
    for {name, entry} <- Enum.sort_by(map, &elem(&1, 0)), do: {%{wrapper => entry}, name}
  end

  defp sites({:each, wrapper}, _key, list) when is_list(list) do
    for node <- list, do: {%{wrapper => node}, nil}
  end

  defp sites(:frames, :frames, %{} = frames)
       when not is_struct(frames) and map_size(frames) == 1 do
    [{name, frame}] = Map.to_list(frames)

    case frame do
      %{} when not is_struct(frame) ->
        whole = Map.drop(frame, [:scales, :axes])
        scales = Map.get(frame, :scales, %{})
        axes = Map.get(frame, :axes, [])

        [{%{frames: %{name => whole}}, nil}] ++
          frame_parts(name, scales, axes)

      _var ->
        [{%{frames: frames}, nil}]
    end
  end

  defp sites(:frames, :frames, %{} = frames) when not is_struct(frames) do
    for {name, frame} <- Enum.sort_by(frames, &elem(&1, 0)),
        do: {%{frames: %{name => frame}}, nil}
  end

  defp sites(_rule, key, value), do: [{%{key => value}, nil}]

  # A scale and an axis of the one frame, each a site of its own placed back into it.
  defp frame_parts(name, %{} = scales, axes) when not is_struct(scales) and is_list(axes) do
    for(
      {scale, node} <- Enum.sort_by(scales, &elem(&1, 0)),
      do: {%{frames: %{name => %{scales: %{scale => node}}}}, nil}
    ) ++
      for(axis <- axes, do: {%{frames: %{name => %{axes: [axis]}}}, nil})
  end

  defp frame_parts(name, scales, axes),
    do: [{%{frames: %{name => %{scales: scales, axes: axes}}}, nil}]
end
