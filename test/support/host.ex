defmodule Macaw.Frame.Test.Host do
  @moduledoc """
  A test's host of a Frame (spec/01 §3): what `macaw_live`'s contained cell does around
  `Macaw.Frame.Value`, done in the test's process. It builds a fixture's context, settings
  and declarations, drives the value through `init/2` and each delivery, and renders it in
  a mode, so a test reads the Frame as a page would.
  """

  alias Macaw.Component
  alias Macaw.Component.{Assigns, Context}

  @now ~U[2026-01-01 00:00:00Z]

  @doc "A fixture of `Macaw.Frame.Fixtures` by name: the Frame's set, else the catalog's."
  def fixture(name) do
    {:ok, fixture} =
      with :error <- Macaw.Frame.Fixtures.fixture(name), do: Macaw.Frame.Fixtures.get(name)

    fixture
  end

  @doc "A fixture's context: `mode:` (`:live`), `size:` (`{400, 240}`), `instance:`, and any context field."
  def context(fixture, opts \\ []) do
    {:ok, context} =
      Context.new(
        Keyword.merge(
          [
            mode: :live,
            instance: "f1",
            size: {400, 240},
            now: @now,
            bindings: fixture.bindings,
            schemas: fixture.schemas,
            # The page's colors for a field's values, as the kit hands a fixture's (#127).
            colors: Map.get(fixture, :colors, %{})
          ],
          opts
        )
      )

    context
  end

  @doc "A fixture's validated settings."
  def settings(fixture, module \\ Macaw.Frame) do
    {:ok, settings} = Component.settings(module, fixture.settings)
    settings
  end

  @doc "The value of a fixture after `init/2` and every delivery, in `context`."
  def value(fixture, opts \\ []) do
    module = Keyword.get(opts, :module, Macaw.Frame)

    context =
      Keyword.get_lazy(opts, :context, fn -> context(fixture, opts[:context_opts] || []) end)

    value = module.init(settings(fixture, module), context)

    Enum.reduce(Enum.sort(fixture.deliveries), value, fn {slot, delivery}, value ->
      module.delivery(value, slot, delivery)
    end)
  end

  @doc """
  What a host holds for a fixture's placement between renders, `%{settings,
  declarations}`: validated and derived when the settings change, never per render
  (spec/01 §2), so a count of a render passes them as `prepared:`.
  """
  def prepared(fixture, module \\ Macaw.Frame) do
    {:ok, declarations} = Component.declarations(module, fixture.settings)
    %{settings: settings(fixture, module), declarations: declarations}
  end

  @doc """
  The markup of `value` rendered as `module` under `drawn`, in the value's context's mode
  or `mode`; `prepared:` the host's settings and declarations (`prepared/2`), else derived
  here.
  """
  def render(value, fixture, opts \\ []) do
    module = Keyword.get(opts, :module, Macaw.Frame)
    context = %{value.context | mode: Keyword.get(opts, :mode, value.context.mode)}

    %{settings: settings, declarations: declarations} =
      Keyword.get_lazy(opts, :prepared, fn -> prepared(fixture, module) end)

    {:ok, assigns} =
      Assigns.new(
        context: context,
        settings: settings,
        declarations: declarations,
        drawn: Keyword.get(opts, :drawn, :live),
        deliveries: %{},
        value: value
      )

    assigns
    |> then(&module.render(:content, &1))
    |> Phoenix.HTML.Safe.to_iodata()
    |> IO.iodata_to_binary()
  end

  @doc "A delivery of row maps."
  def delivery(rows, opts \\ []) do
    {:ok, delivery} = Macaw.Data.Delivery.new(rows, opts)
    delivery
  end
end
