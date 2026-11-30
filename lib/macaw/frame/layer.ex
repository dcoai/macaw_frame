defmodule Macaw.Frame.Layer do
  @moduledoc """
  The layer-kind behavior (spec/04 §1.1) and the checked layer every callback is given
  (§1.6).

  A frame composes **layers**. A layer is visualize's *mark*: it binds fields of its data
  to the frame's scales and draws them with `Macaw.Draw`'s generators in the frame's
  coordinate model. **A layer is never a component**: it has no region, no budget of its
  own on the page, no state and no failure isolation. What a layer can be is a **layer
  kind**, a registered module implementing this behavior (`Macaw.Frame.Layers`).
  visualize held its sixteen mark types in one schema module (`Visualize.Chart.Schema
  .Mark`); here each kind declares its own channels, options, scales, legend and summary
  contributions, budget, validation and drawing, and every kind passes the layer kit
  (`Macaw.Frame.LayerKit`).

  **Every callback is pure** (no process, clock, randomness or ETS) and none raises on any
  input. A refusal is a list of `Macaw.Base.Fault`s, each at its path in the frame
  document.

  ## The checked layer (§1.6)

  Every callback after validation is given a **checked layer** (`checked/2`): a map with
  string keys, `"kind"` the kind's module and `"name"` its name, `"channels"` each in its
  checked form (`{:field, f}`, a number, `{:scale, :min | :max | :boundary}`), `"options"`
  every option present with its default, `"style"` the resolved element style,
  `"label"` and `"tooltip"` their checked nodes (`"label"` with its resolved style under
  `"style"`), `"scales"` its renames, `"offset"`, `"render"`, `"transition"`, `"id"`,
  `"frame"`, `"data"`, its position among its frame's layers (`"index"`) and its path
  among the document's (`"path"`). Beside them, `"context"` holds what the delivery and
  the Frame give the drawing: `theme`, `mode`, `schema` (the slot's), `served` (the
  delivery's served facts), `resolution` (device pixels per pixel), `position` (the
  one-based position among the document's layers) and `styles` (the design's named
  styles). A kind never reads the unchecked document.

  ## `use Macaw.Frame.Layer`

  `use Macaw.Frame.Layer` declares the behavior and writes the callbacks most kinds share,
  each overridable: `scales/2` by the model's channel table and the layer's renames,
  `validate/2` answering `[]`, `legend/2` its series field with its paint's swatch,
  `closed?/0` `false`, `bend?/0` `true`, `order/0` `:normal`, `targets/0` every renderer,
  `parts/0` from `paint/0`, `assets/1` none, and `budget/2` `w`.
  """

  alias Macaw.Data.Operations.Option
  alias Macaw.Draw.IR.Element
  alias Macaw.Frame.Coordinates.Model
  alias Macaw.Frame.Layer.{Channel, Summary}
  alias Macaw.Frame.Style
  alias Macaw.Frame.Style.{Defaults, Inherited}
  alias Macaw.Base.Fault
  alias Macaw.Layers.Theme

  @typedoc "A checked layer (§1.6)."
  @type t :: %{String.t() => term()}
  @typedoc "A style part a kind draws (§1.7.3)."
  @type part :: :fill | :stroke | :marker | :font | :text | :curve

  @doc "The kind's name, unique in the registry; a document spells it as a string."
  @callback name() :: atom()

  @doc "Every channel the kind reads, in order (§1.2)."
  @callback channels() :: [Channel.t()]

  @doc "The kind's geometry scalars, each declared as a `macaw_data` option with its default."
  @callback options() :: [{String.t(), Option.t()}]

  @doc "The coordinate models the kind draws in, or `:any`."
  @callback models() :: [atom()] | :any

  @doc "The scale each of the layer's channels reads, by the model's table and the renames."
  @callback scales(t(), Model.t()) :: %{String.t() => String.t() | :pixels}

  @doc "The style parts the kind draws (§1.7.3)."
  @callback parts() :: [part()]

  @doc "Which key its series color and default color reach."
  @callback paint() :: :fill | :stroke | nil

  @doc "Whether its elements are closed shapes, for stroke placement (§1.7.4)."
  @callback closed?() :: boolean()

  @doc "Whether a polar frame bends it."
  @callback bend?() :: boolean()

  @doc "`:beneath` draws before every `:normal` layer of its frame (the tiles)."
  @callback order() :: :beneath | :normal

  @doc "The renderers it can draw on."
  @callback targets() :: [:svg | :canvas | :binary]

  @doc "Its own checks of a layer node beyond the generic ones (§1.5)."
  @callback validate(map(), map()) :: [Fault.t()]

  @doc "Its budget hint: rows it needs at a plot width in pixels, `nil` for no rows (§1.10)."
  @callback budget(t() | map(), non_neg_integer()) :: pos_integer() | nil

  @doc "Its legend contribution: the fields it shows by a scale and how its swatch reads."
  @callback legend(t(), String.t()) :: %{fields: [String.t()], swatch: :fill | :stroke}

  @doc "Its text-summary contribution (§1.11)."
  @callback summary(t(), Macaw.Data.Table.t(), Model.t()) :: Summary.t()

  @doc "Its draw into the scene: one group in the plot's coordinates, every element keyed."
  @callback draw(t(), Macaw.Data.Table.t(), Model.t()) ::
              {:ok, Element.t()} | {:error, [Fault.t()]}

  @doc "The inline label's anchor point of one drawn element (§1.8)."
  @callback anchor(map()) :: {number(), number()} | {number(), number(), tuple()} | nil

  @doc "The width a label fits into on an element at the label's point (§1.8.2)."
  @callback extent(map(), term()) :: number() | :none

  @doc "Media and hooks the kind needs, folded into the Frame's declarations."
  @callback assets(t() | map()) :: %{proxy_routes: [map()], hooks: [String.t()]}

  @optional_callbacks anchor: 1, extent: 2, assets: 1

  @callbacks [
    name: 0,
    channels: 0,
    options: 0,
    models: 0,
    scales: 2,
    parts: 0,
    paint: 0,
    closed?: 0,
    bend?: 0,
    order: 0,
    targets: 0,
    validate: 2,
    budget: 2,
    legend: 2,
    summary: 3,
    draw: 3
  ]

  @doc "The behavior's required callbacks, `[{name, arity}]`."
  @spec callbacks() :: keyword(non_neg_integer())
  def callbacks, do: @callbacks

  @doc """
  Whether a module implements every required callback of the behavior.

      iex> Macaw.Frame.Layer.kind?(Enum)
      false
  """
  @spec kind?(term()) :: boolean()
  def kind?(module) when is_atom(module) and module not in [nil, true, false] do
    Code.ensure_loaded?(module) and
      Enum.all?(@callbacks, fn {fun, arity} -> function_exported?(module, fun, arity) end)
  end

  def kind?(_module), do: false

  @doc false
  defmacro __using__(_opts) do
    quote do
      @behaviour Macaw.Frame.Layer

      @impl true
      def scales(layer, model), do: Macaw.Frame.Layer.model_scales(__MODULE__, layer, model)

      @impl true
      def validate(_layer, _context), do: []

      @impl true
      def legend(layer, _scale), do: Macaw.Frame.Layer.series_legend(__MODULE__, layer)

      @impl true
      def closed?, do: false

      @impl true
      def bend?, do: true

      @impl true
      def order, do: :normal

      @impl true
      def targets, do: [:svg, :canvas, :binary]

      @impl true
      def parts, do: Macaw.Frame.Layer.default_parts(paint())

      @impl true
      def budget(_layer, width), do: Macaw.Frame.Layer.Budget.hint(:row, width)

      defoverridable scales: 2,
                     validate: 2,
                     legend: 2,
                     closed?: 0,
                     bend?: 0,
                     order: 0,
                     targets: 0,
                     parts: 0,
                     budget: 2
    end
  end

  @doc false
  # `scales/2` by the model's channel table (spec/03 §2.2) and the layer's renames: the
  # family a channel reads, renamed where the layer's `scales` names another scale.
  @spec model_scales(module(), map(), term()) :: %{String.t() => String.t() | :pixels}
  def model_scales(kind, layer, %Model{module: model, node: node})
      when is_map(layer) and is_atom(model) and model != nil do
    renames = Map.get(layer, "scales") || %{}
    name = Atom.to_string(kind.name())

    given = Map.get(layer, "channels") || %{}

    for %Channel{name: channel} <- kind.channels(), into: %{} do
      read_as =
        if channel in ["lo", "hi", "dimension"],
          do: Channel.read_as(name, channel, given),
          else: channel

      case model.channel_scale(read_as, name, node) do
        :pixels -> {channel, :pixels}
        family -> {channel, Map.get(renames, family, family)}
      end
    end
  end

  def model_scales(kind, _layer, _model),
    do: Map.new(kind.channels(), &{&1.name, :pixels})

  @doc false
  # The default legend contribution: the series channel's field, swatched by the paint.
  @spec series_legend(module(), map()) :: %{fields: [String.t()], swatch: :fill | :stroke}
  def series_legend(kind, layer) when is_map(layer) do
    fields =
      case layer |> Map.get("channels", %{}) |> Map.get("series") do
        {:field, f} -> [f]
        _none -> []
      end

    %{fields: fields, swatch: kind.paint() || :fill}
  end

  def series_legend(kind, _layer), do: %{fields: [], swatch: kind.paint() || :fill}

  @doc false
  @spec default_parts(atom()) :: [part()]
  def default_parts(:stroke), do: [:stroke, :curve]
  def default_parts(:fill), do: [:fill, :stroke]
  def default_parts(_paint), do: []

  # -- the checked layer (§1.6) ------------------------------------------------------------

  @doc """
  The checked layer of a layer node (§1.6): `{:ok, layer}`, or the faults of what cannot
  be checked. The node is the frame document's (atom or string keys); options:

    * `kind:` the kind's module (required);
    * `index:` its position among its frame's layers (`0`), `path:` its path in the
      document (`[:layers, index]`), `position:` its one-based position among the
      document's layers (from `path`);
    * `theme:` (`Macaw.Layers.Theme.default()`), `mode:` (`:css`), `styles:` the design's
      named styles, `defaults:` the containers' defaults farthest first, or `style:` the
      already resolved element style, as compilation holds it (spec/02 §12.2);
    * `schema:`, `served:` and `resolution:` from the delivery.

  The layer's style stack is laid over its containers' defaults for its kind and resolved
  in the theme; its label's over the `label` style and the containers' part defaults,
  never the layer's style (§1.7.1).
  """
  @spec checked(term(), keyword()) :: {:ok, t()} | {:error, [Fault.t(), ...]}
  def checked(node, opts) when is_map(node) and not is_struct(node) and is_list(opts) do
    kind = Keyword.get(opts, :kind)
    theme = Keyword.get(opts, :theme) || Theme.default()

    cond do
      not kind?(kind) ->
        {:error, [{[:kind], {:type, :layer_kind}}]}

      not is_struct(theme, Theme) ->
        {:error, [{[:theme], {:type, :theme}}]}

      true ->
        {:ok, build(node, kind, theme, opts)}
    end
  end

  def checked(_node, opts) when is_list(opts), do: {:error, [{[:layer], {:type, :map}}]}
  def checked(_node, _opts), do: {:error, [{[:opts], {:type, :keyword}}]}

  defp build(node, kind, theme, opts) do
    index = Keyword.get(opts, :index, 0)
    path = Keyword.get(opts, :path, [:layers, index])
    mode = Keyword.get(opts, :mode, :css)
    styles = Keyword.get(opts, :styles) || %{}
    defaults = Keyword.get(opts, :defaults, [])
    name = Atom.to_string(kind.name())

    position =
      Keyword.get_lazy(opts, :position, fn ->
        case path do
          [:layers, i | _] when is_integer(i) -> i + 1
          _other -> index + 1
        end
      end)

    style =
      Keyword.get_lazy(opts, :style, fn ->
        styles
        |> laid(get(node, :style), name, [theme.defaults | defaults], theme)
        |> resolve(theme, mode)
      end)

    label =
      case get(node, :label) do
        %{} = label ->
          label = label(label)
          laid = laid(styles, label["stack"], nil, [theme.defaults | defaults], theme)

          Map.merge(label, %{
            "node" => laid,
            "style" => Keyword.get_lazy(opts, :label_style, fn -> resolve(laid, theme, mode) end)
          })

        _none ->
          nil
      end

    %{
      "kind" => kind,
      "name" => name,
      "channels" => node |> get(:channels) |> map_or_empty() |> channels(),
      "options" => node |> get(:options) |> map_or_empty() |> options(kind),
      "style" => style,
      "stack" => get(node, :style),
      "label" => label,
      "tooltip" => node |> get(:tooltip) |> tooltip(),
      "scales" => node |> get(:scales) |> map_or_empty() |> strings(),
      "offset" => node |> get(:offset) |> map_or_empty() |> strings(),
      "render" => get(node, :render) || :auto,
      "transition" => get(node, :transition),
      "id" => get(node, :id),
      "frame" => get(node, :frame),
      "data" => get(node, :data),
      "index" => index,
      "path" => path,
      "own" => own(node),
      "context" => %{
        theme: theme,
        mode: mode,
        schema: Keyword.get(opts, :schema),
        served: Keyword.get(opts, :served) || %{},
        resolution: Keyword.get(opts, :resolution, 1),
        position: position,
        styles: styles
      }
    }
  end

  # A kind's own keys of the node (the choose's `on`, `cases`, `else`; the tiles' `tiles`),
  # by their spelling.
  defp own(node) do
    common =
      ~w(kind data channels scales offset options style label tooltip render transition id frame defaults)

    for {key, value} <- node, spell(key) not in common, into: %{}, do: {spell(key), value}
  end

  # A site's stack laid over its containers' defaults for its kind (spec/02 §3.6–§3.8).
  defp laid(styles, stack, kind, containers, theme) do
    inherited = %Inherited{
      style: Defaults.layer(Enum.filter(containers, &is_map/1), kind),
      theme: theme
    }

    Style.stack(styles, stack, inherited, generators: %{})
  end

  # A laid node resolved, a key that does not resolve left out rather than the whole.
  defp resolve(node, theme, mode) do
    case Style.resolve(node, theme, mode) do
      {:ok, style} ->
        style

      {:error, faults} ->
        parts = for {[key | _], _reason} <- faults, uniq: true, do: part_of(key)

        case Style.resolve(Map.drop(node, parts), theme, mode) do
          {:ok, style} -> style
          {:error, _faults} -> %{}
        end
    end
  end

  defp part_of(key) when key in [:fill, :fill_opacity], do: :fill

  defp part_of(key) when key in [:stroke, :stroke_width, :stroke_dasharray, :stroke_opacity],
    do: :stroke

  defp part_of(key) when key in [:font_family, :font_size], do: :font
  defp part_of(:effect_color), do: :effect
  defp part_of(key), do: key

  @doc """
  A channel's reading in its checked form (§1.3): a field's name (a string or an atom,
  read by spelling) is `{:field, name}`; a number, `{:field, f}` and a scale end stand.
  """
  @spec reading(term()) :: term()
  def reading(name) when is_binary(name), do: {:field, name}
  def reading({:field, name}) when is_atom(name) and name != nil, do: {:field, spell(name)}
  def reading({:field, name}) when is_binary(name), do: {:field, name}
  def reading(n) when is_number(n), do: n
  def reading({:scale, at}) when at in [:min, :max, :boundary], do: {:scale, at}
  def reading({:scale, at}) when at in ["min", "max", "boundary"], do: {:scale, scale_end(at)}

  def reading(name) when is_atom(name) and name not in [nil, true, false],
    do: {:field, Atom.to_string(name)}

  def reading(other), do: other

  defp scale_end("min"), do: :min
  defp scale_end("max"), do: :max
  defp scale_end("boundary"), do: :boundary

  defp channels(given), do: Map.new(given, fn {name, value} -> {spell(name), reading(value)} end)

  defp options(given, kind) do
    given = Map.new(given, fn {key, value} -> {spell(key), value} end)

    for {key, %Option{default: default}} <- kind.options(), into: %{} do
      {key, Map.get(given, key, default)}
    end
  end

  @label_defaults %{
    "anchor" => nil,
    "dx" => 0,
    "dy" => 0,
    "dr" => 0,
    "rotate" => nil,
    "fit" => :none
  }

  defp label(node) do
    given = Map.new(node, fn {key, value} -> {spell(key), value} end)

    @label_defaults
    |> Map.merge(Map.take(given, ["text", "anchor", "dx", "dy", "dr", "rotate", "fit"]))
    |> Map.put("stack", Map.get(given, "style", "label"))
  end

  defp tooltip(%{} = node) do
    given = Map.new(node, fn {key, value} -> {spell(key), value} end)

    %{
      "fields" => given |> Map.get("fields", []) |> List.wrap() |> Enum.map(&spell/1),
      "template" => Map.get(given, "template"),
      "event" => Map.get(given, "event"),
      "context_event" => Map.get(given, "context_event"),
      "show" => Map.get(given, "show", true) != false
    }
  end

  defp tooltip(_none), do: nil

  defp strings(map), do: Map.new(map, fn {k, v} -> {spell(k), spell(v)} end)

  defp map_or_empty(%{} = map) when not is_struct(map), do: map
  defp map_or_empty(_other), do: %{}

  defp get(node, key) do
    case Map.fetch(node, key) do
      {:ok, value} -> value
      :error -> Map.get(node, Atom.to_string(key))
    end
  end

  defp spell(key) when is_atom(key) and key not in [nil, true, false], do: Atom.to_string(key)
  defp spell(key), do: key
end
