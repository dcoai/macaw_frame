defmodule Macaw.Frame.Catalog.Build do
  @moduledoc false
  # What every catalog fragment is written with (spec/13 §1.1, §3): `use
  # Macaw.Frame.Catalog.Build, id: ..., kind: ..., doc: ...` defines the callbacks a
  # module's options decide, and the helpers write the conventions every chart shares —
  # the parameters of §3 and where they reach, its parameters as declared variables, its
  # slots as slot nodes, and a legend placed by the `legend` parameter.

  alias Macaw.Frame.Catalog.Use
  alias Macaw.Frame.Document

  @cartesian_margin %{top: 20, right: 20, bottom: 30, left: 40}
  @zero_margin %{top: 0, right: 0, bottom: 0, left: 0}

  @doc false
  defmacro __using__(opts) do
    id = Keyword.fetch!(opts, :id)
    [namespace, _name] = String.split(id, ".", parts: 2)
    namespace = String.to_atom(namespace)
    kind = Keyword.get(opts, :kind, :design)
    doc = Keyword.fetch!(opts, :doc)

    quote location: :keep do
      @behaviour Macaw.Frame.Catalog

      import Macaw.Frame.Catalog.Build

      @doc "The fragment's id in the catalog store."
      @impl Macaw.Frame.Catalog
      @spec id() :: String.t()
      def id, do: unquote(id)

      @doc "Its namespace (spec/13 §2)."
      @impl Macaw.Frame.Catalog
      @spec namespace() :: :charts | :maps | :diagrams
      def namespace, do: unquote(namespace)

      @doc "What the fragment is: a whole design, or layers placed in one."
      @impl Macaw.Frame.Catalog
      @spec kind() :: :design | :layers
      def kind, do: unquote(kind)

      @doc "What it draws, for a person and a builder's library."
      @impl Macaw.Frame.Catalog
      @spec doc() :: String.t()
      def doc, do: unquote(doc)
    end
  end

  # -- terms ----------------------------------------------------------------------------------

  @doc false
  def var(name), do: Document.var(name)

  @doc false
  def choose(name, cases), do: Document.choose(name, cases)

  @doc false
  # A channel map whose readings an enumerated parameter swaps between `x` and `y`: each
  # key a choice of its own, since a document's channels are a map of readings and a choice
  # stands for a reading, never for a whole map (spec/02 §2.4). `cases` maps a parameter's
  # value to its channel map, `:else` the rest; every map names the same channels.
  def choose_channels(name, %{:else => default} = cases) do
    Map.new(default, fn {channel, _} ->
      {channel,
       choose(name, Map.new(cases, fn {value, map} -> {value, Map.fetch!(map, channel)} end))}
    end)
  end

  # -- parameters -----------------------------------------------------------------------------

  @doc false
  # A parameter `{name, %{type, default, doc}}`; `default: :required` leaves it required.
  def param(name, type, default, doc) do
    base = %{type: type, doc: doc}
    {name, if(default == :required, do: base, else: Map.put(base, :default, default))}
  end

  @doc false
  # §3's parameters every chart takes, its own after them: `title` defaulting to the
  # chart's kind word, `description`, `show_title`, `legend` and `margin` at the
  # fragment's own.
  def conventions(kind_word, margin, own) do
    [
      param("title", :text, kind_word, "the accessible name, and the title label when shown"),
      param("description", :text, "", "the accessible description, before the summary"),
      param("show_title", :boolean, false, "draw the title as a label at the title anchor"),
      param(
        "legend",
        {:enum, ["auto", "top", "bottom", "left", "right", "none"]},
        "auto",
        "where the legend sits outside the plot: auto is the chart's own choice, none draws none"
      ),
      param("margin", :margin, margin, "the frame's margin")
    ] ++ own
  end

  @doc false
  def cartesian_margin, do: @cartesian_margin

  @doc false
  def zero_margin, do: @zero_margin

  @doc false
  # The parameters declared as the design's variables (spec/02 §2.4).
  def vars(parameters), do: Map.new(parameters, fn {name, p} -> {name, Use.declaration(p)} end)

  # -- the design ---------------------------------------------------------------------------

  @doc false
  # The meta every chart writes: its accessible name and description (§3).
  def meta, do: %{name: var("title"), description: var("description")}

  @doc false
  # The title label, drawn when `show_title` is.
  def title_label, do: %{anchor: :title, text: var("title"), show: var("show_title")}

  @doc false
  # An axis title from an optional text parameter: drawn only when it is given.
  def axis_label(scale, name) do
    %{
      anchor: {:axis, scale},
      text: choose(name, %{nil => "", :else => var(name)}),
      show: choose(name, %{nil => false, :else => true})
    }
  end

  @doc false
  # A legend over `scale` placed by the `legend` parameter (§3): `auto` at the fragment's
  # own position, `none` drawing none, always outside the plot.
  def legend(scale, auto, extra \\ %{}) do
    Map.merge(
      %{
        scale: scale,
        position:
          choose("legend", %{
            "auto" => auto,
            "top" => :top,
            "bottom" => :bottom,
            "left" => :left,
            "right" => :right,
            :else => auto
          }),
        inside: false,
        show: choose("legend", %{"none" => false, :else => true})
      },
      extra
    )
  end

  # -- slots ----------------------------------------------------------------------------------

  @doc false
  # A role's requirement (macaw_component 01 §1.3): its types, and `window`, `identity`,
  # `optional` and `many` when given.
  def role(types, flags \\ []) do
    Map.merge(
      %{
        type: List.wrap(types),
        window: false,
        identity: false,
        quantity: nil,
        many: false,
        optional: false,
        doc: nil
      },
      Map.new(flags)
    )
  end

  @doc false
  # The slot node a design declares for a slot of `slots/0` (spec/02 §2.3): its roles as
  # fields, its optional and many roles, its identity and window roles required.
  def slot_node(%{requires: roles} = slot) do
    roles = Enum.sort(roles)

    node = %{
      fields: Enum.map(roles, &elem(&1, 0)),
      optional: for({role, %{optional: true}} <- roles, do: role),
      many: for({role, %{many: true}} <- roles, do: role)
    }

    requires =
      for {role, req} <- roles,
          keys = for({flag, key} <- [identity: :identity, window: :window], req[flag], do: key),
          keys != [],
          into: %{},
          do: {role, keys}

    node
    |> then(&if(requires == %{}, do: &1, else: Map.put(&1, :requires, requires)))
    |> then(&if(&1.optional == [], do: Map.delete(&1, :optional), else: &1))
    |> then(&if(&1.many == [], do: Map.delete(&1, :many), else: &1))
    |> then(&if(is_binary(Map.get(slot, :doc)), do: Map.put(&1, :doc, slot.doc), else: &1))
  end

  @doc false
  def slot_nodes(slots), do: Map.new(slots, fn {name, slot} -> {name, slot_node(slot)} end)

  # -- fixtures -------------------------------------------------------------------------------

  @doc false
  # A fixture (spec/14 §1): its name, the parameters it binds, each slot's schema fields
  # and rows, and each slot's binding of its roles to the rows' fields (each role the field
  # of its own name when not given).
  def fixture(name, opts) do
    %{
      name: name,
      bind: Keyword.get(opts, :bind, %{}),
      slots: Keyword.get(opts, :slots, %{}),
      bindings: Keyword.get(opts, :bindings, %{}),
      cost: Keyword.get(opts, :cost, :light),
      site: Keyword.get(opts, :site)
    }
  end

  @doc false
  def t0, do: ~U[2026-01-01 00:00:00Z]
end
