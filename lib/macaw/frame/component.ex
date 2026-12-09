defmodule Macaw.Frame.Component do
  @moduledoc """
  Building a Frame (spec/01 §2.3): `use Macaw.Frame.Component` defines a module that is the
  Frame in every respect but its name and its registry.

      defmodule MyApp.Frame do
        use Macaw.Frame.Component, name: "my_app.frame", packages: [MyApp.FrameKinds]
      end

  **The registry is fixed by the module** (spec/01 §2.3, macaw spec/00 §4.4 rule 3): it
  holds `Macaw.Frame.Package` and the packages listed, built once when the module compiles
  by `Macaw.Frame.Layers.document/1`, so `declarations/1`, which is handed the settings
  alone, reaches the same layer kinds and coordinate models as every transition. A package
  list the registry refuses (two kinds of one name, a member with no behavior, a module
  that is no package) fails the module's compilation with every fault named. Nothing is
  read from the application environment or a process.

  **The text measurer is the module's too**: `metrics:` names a module implementing
  `Macaw.Layers.Text.Metrics` (macaw_layers#59), which every text the Frame lays out is
  measured with: its legends, its labels' fit, its margins and its diagrams' boxes. It is
  resolved once, with the theme's font, when the Frame compiles (`Macaw.Layers.Text.measurer/1`,
  macaw_layers#63), and every text measures on that resolved measurer. Without it the
  Frame measures by `Macaw.Layers.Text.Estimate`, 0.6 em per grapheme, resolved the same way.

  The module defined is a `:contained` component of kind `:content` (`use
  Macaw.Component`), and its callbacks are the Frame's: `parameters/0` (§2.1),
  `declarations/1` (§2.2), `variables/1` (§5.4), `budget/3` and `budget/4` (spec/05 §2,
  `Macaw.Frame.Budget`), `order/2`, `reducer/3` and `reducer/4` (spec/05 §3,
  `Macaw.Frame.Requests`),
  the contained value's transitions `init/2`, `init/3`, `delivery/3`, `size/2`, `bound/3`,
  `tick_interval/1` and `tick/2` (§3, `Macaw.Frame.Value`), `segments/1` (the drawing's
  binary segments, raw, spec/10 §6), `request/2` (the keyboard's
  `"arm"`, `"disarm"` and `"key"`, spec/11 §5.6, `Macaw.Frame.Keyboard`), and `render/2`
  (§3.7, §4).
  `__registry__/0` answers its registry.

  `Macaw.Frame` is the one built with no package beside macaw_frame's own.
  """

  alias Macaw.Frame.Layers

  @options [:name, :packages, :metrics]

  @doc false
  defmacro __using__(opts) do
    case Keyword.keys(opts) -- @options do
      [] ->
        :ok

      unknown ->
        raise ArgumentError, "use Macaw.Frame.Component: unknown options #{inspect(unknown)}"
    end

    name = Keyword.fetch!(opts, :name)
    metrics = opts |> Keyword.get(:metrics) |> Macro.expand(__CALLER__)

    packages =
      case Keyword.get(opts, :packages, []) do
        list when is_list(list) -> Enum.map(list, &Macro.expand(&1, __CALLER__))
        other -> other
      end

    registry =
      case registry(packages) do
        {:ok, registry} -> registry
        {:error, message} -> raise ArgumentError, message
      end

    quote location: :keep do
      use Macaw.Component,
        name: unquote(name),
        kinds: [:content],
        hooks: Macaw.Frame.Hooks.hooks(),
        assets: Macaw.Frame.Component.assets()

      @macaw_frame_registry unquote(Macro.escape(registry))

      @doc "The registry this Frame resolves its layer kinds and coordinate models through."
      @spec __registry__() :: map()
      def __registry__, do: @macaw_frame_registry

      @impl Macaw.Component
      def parameters, do: Macaw.Frame.Component.parameters()

      @impl Macaw.Component
      def declarations(settings),
        do: Macaw.Frame.Declarations.of(settings, @macaw_frame_registry)

      @impl Macaw.Component
      def variables(settings),
        do: Macaw.Frame.Component.variables(settings, @macaw_frame_registry)

      @impl Macaw.Component
      def budget(slot, settings, size),
        do: Macaw.Frame.Budget.budget(slot, settings, size, @macaw_frame_registry)

      @impl Macaw.Component
      def budget(slot, settings, size, context),
        do: Macaw.Frame.Budget.budget(slot, settings, size, context, @macaw_frame_registry)

      @impl Macaw.Component
      def order(slot, settings),
        do: Macaw.Frame.Requests.order(slot, settings, @macaw_frame_registry)

      @impl Macaw.Component
      def reducer(slot, settings, size),
        do: Macaw.Frame.Requests.reducer(slot, settings, size, @macaw_frame_registry)

      @impl Macaw.Component
      def reducer(slot, settings, size, context),
        do: Macaw.Frame.Requests.reducer(slot, settings, size, context, @macaw_frame_registry)

      @impl Macaw.Component
      def init(settings, context),
        do:
          Macaw.Frame.Value.init(settings, context,
            registry: @macaw_frame_registry,
            component: unquote(name),
            metrics: unquote(metrics)
          )

      @impl Macaw.Component
      def init(settings, context, from),
        do:
          Macaw.Frame.Value.init(settings, context,
            registry: @macaw_frame_registry,
            component: unquote(name),
            metrics: unquote(metrics),
            from: from
          )

      @impl Macaw.Component
      def delivery(value, slot, delivery), do: Macaw.Frame.Value.delivery(value, slot, delivery)

      @impl Macaw.Component
      def size(value, size), do: Macaw.Frame.Value.size(value, size)

      @impl Macaw.Component
      def bound(value, name, new), do: Macaw.Frame.Value.bound(value, name, new)

      @impl Macaw.Component
      def tick_interval(value), do: Macaw.Frame.Value.tick_interval(value)

      @impl Macaw.Component
      def tick(value, ms), do: Macaw.Frame.Value.tick(value, ms)

      @impl Macaw.Component
      def request(%Macaw.Frame.Value{} = value, request),
        do: Macaw.Frame.Value.request(value, request)

      def request(value, _request), do: {%{"error" => "no_value"}, value}

      # The drawing's binary segments for the runtime (spec/10 §6): the contract's optional
      # `segments/1` (macaw_component spec/02 §7.6, macaw_component#71).
      @impl Macaw.Component
      def segments(value), do: Macaw.Frame.Value.segments(value)

      @impl Macaw.Component
      def render(_kind, assigns), do: Macaw.Frame.Render.render(assigns, __MODULE__)
    end
  end

  @doc """
  The registry of `Macaw.Frame.Package` and `packages` (spec/01 §2.3,
  `Macaw.Frame.Layers.document/1`), with the context its spatial steps are validated
  under: `{:ok, registry}`, or `{:error, message}` naming every fault, which a Frame
  module's compilation raises.
  """
  @spec registry(term()) :: {:ok, map()} | {:error, String.t()}
  def registry(packages) do
    # While a Frame module compiles, its packages and their members may still be
    # compiling beside it: each is waited for before the registry judges it.
    if is_list(packages) do
      for package <- [Macaw.Frame.Package | packages],
          is_atom(package),
          match?({:module, _}, Code.ensure_compiled(package)),
          function_exported?(package, :__members__, 0),
          member <- package.__members__(),
          is_atom(member),
          do: Code.ensure_compiled(member)
    end

    case Layers.document(packages) do
      {:ok, registry} ->
        # A Frame draws every layer in a frame, so its spatial steps' needs are met when
        # the document is validated (spec/04 §7.2): a frame, and a projection, which only a
        # geographic frame's realization gives the step when it runs.
        {:ok,
         Map.put(registry, :step_context, %{
           frame: %{width: 600, height: 400, center: [300, 200]},
           projection: nil
         })}

      {:error, faults} ->
        {:error,
         "use Macaw.Frame.Component: the packages build no registry: " <>
           Enum.map_join(faults, "; ", &Macaw.Frame.Document.format/1)}
    end
  end

  @doc """
  The Frame's static assets (spec/01 §1, spec/10 §3.6): its static stylesheet,
  `priv/static/macaw_frame/frame.css`, served from the page's own origin.
  """
  @spec assets() :: [String.t(), ...]
  def assets, do: [Macaw.Frame.Render.stylesheet()]

  @doc """
  The Frame's six parameters (spec/01 §2.1): `design`, the frame document it draws, not
  bindable; `title` and `description`, bindable text; `backend`, `"auto"`, `"svg"` or
  `"canvas"`; `sync`, the group of its `:local` keys; and `view`, a geographic frame's
  moved view, bindable.
  """
  @spec parameters() :: %{String.t() => Macaw.Data.Parameter.t()}
  def parameters do
    %{
      "design" => %{
        type: {:document, Macaw.Frame.Document},
        doc: "the frame document the Frame draws, flattened"
      },
      "title" => %{
        type: :text,
        default: nil,
        bindable: true,
        doc: "the drawing's accessible name, over the document's own"
      },
      "description" => %{
        type: :text,
        default: nil,
        bindable: true,
        doc: "the drawing's accessible description, over the summary's first sentence"
      },
      "backend" => %{
        type: :category,
        values: ["auto", "svg", "canvas"],
        default: "auto",
        doc: "the live render target"
      },
      "sync" => %{
        type: :text,
        default: nil,
        doc: "the group whose :local keys the Frame shares on the client bus"
      },
      "view" => %{
        type: :term,
        default: nil,
        bindable: true,
        doc: "a geographic frame's moved view, a box in degrees; nil shows the fit"
      }
    }
  end

  @doc """
  A design's variables as qualified parameters (spec/01 §5.4): `{:ok, %{"vars.<name>" =>
  parameter}}`, each declared variable with its type, default and values, or the
  document's faults under `["design"]`. Whether each is bindable is
  `Macaw.Component.variables/2`'s rule: a default and a type other than `:term`.
  """
  @spec variables(term(), map()) ::
          {:ok, %{String.t() => map()}} | {:error, [{list(), term()}, ...]}
  def variables(%{"design" => design}, registry) when is_map(design) and not is_struct(design) do
    case Macaw.Frame.Document.check(design, registry: registry) do
      {:ok, canonical} -> {:ok, qualified(canonical)}
      {:error, faults} -> {:error, for({path, reason} <- faults, do: {["design" | path], reason})}
    end
  end

  def variables(%{"design" => _other}, _registry),
    do: {:error, [{["design"], {:type, :document}}]}

  def variables(settings, _registry) when is_map(settings),
    do: {:error, [{["design"], :required}]}

  def variables(_settings, _registry), do: {:error, [{[], {:type, :map}}]}

  defp qualified(design) do
    design
    |> Map.get(:vars, %{})
    |> then(&if(is_map(&1), do: &1, else: %{}))
    |> Map.new(fn {name, declaration} ->
      parameter =
        declaration
        |> Map.take([:type, :default, :values, :doc])
        |> Map.put_new(:type, :term)

      {"vars." <> to_string(name), parameter}
    end)
  end
end
