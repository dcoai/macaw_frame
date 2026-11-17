defmodule Macaw.Frame.Layers.Tiles do
  @moduledoc """
  The `tiles` kind (spec/04 §4.16), copied from visualize's `Visualize.Chart.Mark.Tiles`:
  a basemap of raster tiles beneath every other layer.

  Channels: none. Rows: none (`data` not required). Models: `[:geographic]`, tile-aligned
  (spec/03). Order: `:beneath`. Targets: `[:svg]`. Key of its own: `tiles`, a node of `url`
  (required: the provider's template with `{z}`, `{x}`, `{y}` and optionally `{s}`),
  `attribution` (required, text), `subdomains` (`["a", "b", "c"]`) and `max_zoom` (`19`).

  **Tiles go through the proxy.** `assets/1` declares a proxy route for the template,
  `%{name: "tiles", url: <url>, types: ["image/png", "image/jpeg", "image/webp"]}`, and an
  image's `href` is the route's same-origin path for the tile (`path/2`, or the Frame's own
  through the layer context's `proxy`), never the provider's URL. Two `tiles` layers with
  different templates declare `"tiles"` and `"tiles-2"`, in document order (the context's
  `route`).

  **Drawing**: from the model's projection, the covering tiles of `Macaw.Draw.Geo.Tiles`,
  one image per tile, row then column, then the attribution in the plot's bottom-right
  corner (`x: width − 4`, `y: height − 4`, `text-anchor` `end`, `class="mw-attribution"`) in
  the layer's style over the `label` style, the whole clipped to the plot. The library never
  fetches a tile. Budget: `nil`. Auxiliary. Legend: none.
  """

  use Macaw.Frame.Layer

  import Macaw.Frame.Document.Schema.Spec, only: [spec: 4]

  alias Macaw.Draw.Geo.{Projection, Tiles}
  alias Macaw.Draw.IR.Element
  alias Macaw.Frame.Coordinates.Model
  alias Macaw.Frame.Hit
  alias Macaw.Frame.Layer.{Draw, Summary}

  @inset 4
  @types ["image/png", "image/jpeg", "image/webp"]

  @impl true
  def name, do: :tiles

  @impl true
  def channels, do: []

  @impl true
  def options, do: []

  @doc "The kind's own key of the layer node: `tiles` (spec/02 §5.3)."
  @spec keys() :: [map()]
  def keys, do: [spec(:tiles, :term, :content, required: true)]

  @impl true
  def models, do: [:geographic]

  @impl true
  def parts, do: [:fill, :font, :text]

  @impl true
  def paint, do: nil

  @impl true
  def order, do: :beneath

  @impl true
  def targets, do: [:svg]

  @impl true
  def bend?, do: false

  @impl true
  def budget(_layer, _width), do: nil

  @impl true
  def legend(_layer, _scale), do: %{fields: [], swatch: :fill}

  @impl true
  def assets(layer) do
    route = layer |> Map.get("context", %{}) |> Map.get(:route, "tiles")

    case template(tiles(layer)) do
      url when is_binary(url) ->
        %{proxy_routes: [%{name: route, url: url, types: @types}], hooks: []}

      _none ->
        %{proxy_routes: [], hooks: []}
    end
  end

  # The tiles node's url and attribution (spec/02 §5.3); the geographic model refuses a
  # projection that is not tile-aligned (spec/03 §8.5).
  @impl true
  def validate(layer, %{path: path}) do
    tiles = tiles(layer)
    path = path ++ [Enum.find(Map.keys(layer), :tiles, &(to_string(&1) == "tiles"))]

    # A variable (a catalog fragment's parameter) is judged once it is resolved.
    url =
      case Map.get(tiles, :url) do
        %Macaw.Layers.Url{} = url -> unfilled(Macaw.Layers.Url.text(url), path ++ [:url])
        %Macaw.Layers.Var{} -> []
        _other -> [{path ++ [:url], {:type, :url}}]
      end

    attribution =
      case Map.get(tiles, :attribution) do
        text when is_binary(text) and text != "" -> []
        %Macaw.Layers.Var{} -> []
        _none -> [{path ++ [:attribution], :required}]
      end

    url ++ attribution
  end

  def validate(_layer, _context), do: []

  # A placeholder the tiles cannot fill (spec/10 §8): anything but `{z}`, `{x}`, `{y}` and
  # `{s}` in an `https:` template; a `data:` template is an image as it is.
  defp unfilled("data:" <> _image, _path), do: []

  defp unfilled(text, path) do
    case for(
           [_, name] <- Regex.scan(~r/\{([^}]*)\}/, text),
           name not in ~w(z x y s),
           uniq: true,
           do: name
         ) do
      [] -> []
      missing -> [{path, {:placeholders, missing}}]
    end
  end

  @impl true
  def summary(_layer, _table, _model), do: %Summary{auxiliary: true}

  @impl true
  def draw(%{} = layer, table, %Model{projection: %Projection{} = projection, plot: plot} = model) do
    ctx = Draw.context(layer, rows(table), model)
    tiles = tiles(layer)
    subdomains = Map.get(tiles, :subdomains, ["a", "b", "c"])
    route = layer |> Map.get("context", %{}) |> Map.get(:route, "tiles")
    proxy = layer |> Map.get("context", %{}) |> Map.get(:proxy, &path/2)

    case Tiles.cover(projection, {plot.width, plot.height},
           max_zoom: Map.get(tiles, :max_zoom, 19)
         ) do
      {:ok, cover} ->
        images =
          for tile <- cover do
            Element.image(
              proxy.(route, Tiles.values(tile, subdomains)),
              tile.left,
              tile.top,
              tile.size,
              tile.size
            )
          end

        group =
          Element.group(images ++ [attribution(ctx, layer, tiles, plot)],
            style: %{class: Draw.class(ctx)}
          )
          |> Element.clip(Element.rect(0, 0, plot.width, plot.height), :inside)

        {:ok, Hit.key_layer(group, to_string(layer["frame"] || "main"), layer["index"] || 0)}

      {:error, reason} ->
        {:error, [{(layer["path"] || []) ++ [:kind], {:invalid_for, "tiles", reason}}]}
    end
  end

  def draw(%{} = layer, _table, _model),
    do: {:error, [{(layer["path"] || []) ++ [:kind], {:invalid_for, "tiles"}}]}

  def draw(_layer, _table, _model), do: {:error, [{[], {:type, :layer}}]}

  @doc """
  A tile's same-origin proxy path for a route (§4.16): `/macaw/proxy/<route>` with the
  tile's address values as its query, in name order. A Frame mounted with macaw_component
  passes its own (`Macaw.Component.Proxy.path/3`) as the layer context's `proxy`.

      iex> Macaw.Frame.Layers.Tiles.path("tiles", %{"z" => "2", "x" => "1", "y" => "3"})
      "/macaw/proxy/tiles?x=1&y=3&z=2"
  """
  @spec path(String.t(), %{String.t() => String.t()}) :: String.t()
  def path(route, values) when is_binary(route) and is_map(values),
    do: "/macaw/proxy/" <> route <> "?" <> URI.encode_query(Enum.sort(values))

  defp attribution(ctx, layer, tiles, plot) do
    label = Map.get(layer["label"] || %{}, "style") || label_style(ctx, layer)

    style =
      Map.merge(
        label,
        Map.take(ctx.static, [:fill, :font_family, :font_size, :font_weight, :opacity])
      )

    Element.new(:text,
      attrs: %{x: plot.width - @inset, y: plot.height - @inset},
      style: Map.merge(style, %{class: "mw-attribution", text_anchor: :end}),
      content: to_string(Map.get(tiles, :attribution, ""))
    )
  end

  # The `label` style, the design's entry over the theme's, resolved in the layer's mode.
  defp label_style(ctx, layer) do
    styles = layer |> Map.get("context", %{}) |> Map.get(:styles) || %{}

    case Macaw.Frame.Style.resolve(
           Macaw.Frame.Style.lookup(styles, "label", ctx.theme),
           ctx.theme,
           ctx.mode
         ) do
      {:ok, style} -> style
      {:error, _faults} -> %{}
    end
  end

  defp rows(%Macaw.Data.Table{} = table), do: table
  defp rows(_none), do: elem(Macaw.Data.Table.new([]), 1)

  defp tiles(layer) when is_map(layer) do
    node =
      Map.get(layer["own"] || %{}, "tiles") || Map.get(layer, :tiles) || Map.get(layer, "tiles") ||
        %{}

    if is_map(node), do: Map.new(node, fn {k, v} -> {key(k), v} end), else: %{}
  end

  defp key(k) when is_atom(k), do: k
  defp key("url"), do: :url
  defp key("attribution"), do: :attribution
  defp key("subdomains"), do: :subdomains
  defp key("max_zoom"), do: :max_zoom
  defp key(other), do: other

  defp template(%{url: %Macaw.Layers.Url{} = url}), do: Macaw.Layers.Url.text(url)
  defp template(%{url: url}) when is_binary(url), do: url
  defp template(_tiles), do: nil
end
