defmodule Macaw.Frame.Output do
  @moduledoc """
  The Frame's output targets (spec/10 §10.2), copied from visualize's
  `Visualize.Render.to_document/2`, `Visualize.Stylesheet` (`rules/1`, `classes/1`,
  `embed/1`), `Visualize.Render.to_png/2` and `Visualize.Chart.render/2` (`root: true`):
  a Frame's value as a standalone document, which no page CSP governs.

  - **The output target decides; there is no setting** (visualize #1103, D-296). Page
    markup writes classes and never their rules; a self-contained document carries its
    own `<style data-mw-sheet="">` holding the static stylesheet's rules its classes
    select, the first child of its first `<svg>` (`embed/1`).
  - **`svg/3`** renders the Frame as one `<svg>` root in `:literal` resolution (the
    theme's colors as literals), `xmlns` set, every layer SVG as in every mode outside
    live (§2.7), embedded, tile hrefs left at the proxy route (§8), the summary as its
    `<desc>`; no motion class (a file draws the end state). It renders at the context's
    `now`, size and theme, reading no clock.
  - **`png/3`** is `svg/3`'s document rasterized by `Macaw.Draw.Render.Raster` (§9), with
    `:scale`, `:background`, `:fonts`, `:resvg` and `:timeout` passed through, the Frame
    realized at `resolution: scale` (visualize D-269); its warnings are the SVG's and the
    raster's together.
  """

  alias Macaw.Component.Context
  alias Macaw.Draw.IR.Path
  alias Macaw.Frame.{Summary, Value}

  @svg_ns "http://www.w3.org/2000/svg"
  @raster [:scale, :background, :fonts, :resvg, :timeout, :font_family]

  @doc """
  The Frame of `value` as a standalone SVG document in `context` (its `now`, size and
  theme): `{:ok, svg, warnings}`, or `{:error, faults}` for a value that draws nothing.
  Options: `title:` and `description:` (spec/11 §3).
  """
  @spec svg(Value.t(), Context.t(), keyword()) ::
          {:ok, String.t(), [term()]} | {:error, [Macaw.Layers.Fault.t()]}
  def svg(%Value{} = value, %Context{} = context, opts) when is_list(opts) do
    drawn =
      Value.Draw.draw(%{value | context: %{context | mode: :print}, drawing: nil},
        resolve: :literal
      )

    case drawn do
      %Value{drawing: %{svg: svg, size: {w, h}}} = drawn ->
        summary = Summary.new(drawn)
        name = Keyword.get(opts, :title) || summary.name
        description = Keyword.get(opts, :description) || Summary.text(summary)

        document =
          IO.iodata_to_binary([
            ~s(<svg xmlns="#{@svg_ns}" role="img" aria-label="),
            escape(name),
            ~s(" viewBox="0 0 #{number(w)} #{number(h)}" width="#{number(w)}" height="#{number(h)}"><desc>),
            escape(description),
            "</desc>",
            svg,
            "</svg>"
          ])

        {:ok, embed(document), warnings(drawn)}

      %Value{faults: [_ | _] = faults} ->
        {:error, faults}

      _nothing ->
        {:error, [{[:drawing], :none}]}
    end
  end

  def svg(value, context, opts) do
    {:error,
     for(
       {false, at, type} <- [
         {is_struct(value, Value), [], :value},
         {is_struct(context, Context), [1], :context},
         {is_list(opts), [2], :list}
       ],
       do: {at, {:type, type}}
     )}
  end

  @doc """
  `svg/3`'s document rasterized (§9): `{:ok, png, warnings}`, or the raster's
  `{:error, reason}`; the Frame realized at `resolution: scale`.
  """
  @spec png(Value.t(), Context.t(), keyword()) :: {:ok, binary(), [term()]} | {:error, term()}
  def png(%Value{} = value, %Context{} = context, opts) when is_list(opts) do
    scale = Keyword.get(opts, :scale, 1)
    ratio = if is_number(scale) and scale > 0, do: scale, else: 1
    {raster, own} = Keyword.split(opts, @raster)

    with {:ok, svg, warnings} <- svg(value, %{context | ratio: ratio}, own),
         {:ok, png, more} <- Macaw.Draw.Render.Raster.to_png(svg, raster) do
      {:ok, png, warnings ++ more}
    end
  end

  def png(value, context, opts), do: svg(value, context, opts)

  @doc """
  Markup made self-contained: a `<style data-mw-sheet="">` holding the static
  stylesheet's rules (`Macaw.Frame.Render.stylesheet/0`) that select any class the
  markup's `class` attributes hold, in the sheet's order, inserted as the first child of
  its first `<svg>`. Markup with no rule to embed, with no `<svg>`, or already embedded is
  returned as it is, so embedding twice is embedding once.

      iex> Macaw.Frame.Output.embed(~s(<svg class="none-of-ours"></svg>))
      ~s(<svg class="none-of-ours"></svg>)
  """
  @spec embed(String.t()) :: String.t() | {:error, [Macaw.Layers.Fault.t()]}
  def embed(markup) when is_binary(markup) do
    with false <- String.contains?(markup, ~s(data-mw-sheet="")),
         rules when rules != "" <- rules(classes(markup)),
         [{at, length}] <- Regex.run(~r/<svg\b[^>]*>/, markup, return: :index) do
      {head, tail} = String.split_at(markup, at + length)
      head <> ~s(<style data-mw-sheet="">) <> escape_css(rules) <> "</style>" <> tail
    else
      _unchanged -> markup
    end
  end

  def embed(_markup), do: {:error, [{[], {:type, :string}}]}

  @doc """
  The class names the markup's `class` attributes hold, each once, in order of first
  appearance.

      iex> Macaw.Frame.Output.classes(~s(<svg class="a b"><g class="b c"/></svg>))
      ["a", "b", "c"]
  """
  @spec classes(String.t()) :: [String.t()]
  def classes(markup) when is_binary(markup) do
    ~r/\bclass="([^"]*)"/
    |> Regex.scan(markup, capture: :all_but_first)
    |> Enum.flat_map(fn [value] -> String.split(value) end)
    |> Enum.uniq()
  end

  def classes(_markup), do: []

  @doc """
  The rules of the static stylesheet that select any of `classes`, in the sheet's order,
  each followed by a new line.
  """
  @spec rules([String.t()]) :: String.t()
  def rules(classes) when is_list(classes) do
    wanted = MapSet.new(classes)

    sheet()
    |> Enum.filter(fn {selected, _rule} -> Enum.any?(selected, &MapSet.member?(wanted, &1)) end)
    |> Enum.map_join(&(elem(&1, 1) <> "\n"))
  end

  def rules(_classes), do: ""

  # The static sheet's rules, each with the classes its selector names, comments left out.
  @external_resource Elixir.Path.join([
                       __DIR__,
                       "..",
                       "..",
                       "..",
                       "priv/static/macaw_frame/frame.css"
                     ])
  @css File.read!(
         Elixir.Path.join([__DIR__, "..", "..", "..", "priv/static/macaw_frame/frame.css"])
       )
  @parsed (
            text = Regex.replace(~r{/\*.*?\*/}s, @css, "")

            ~r/[^{}]+\{(?:[^{}]|\{[^{}]*\})*\}/s
            |> Regex.scan(text)
            |> Enum.map(fn [rule] ->
              rule = String.trim(rule)
              selected = ~r/\.([A-Za-z0-9_-]+)/ |> Regex.scan(rule) |> Enum.map(&List.last/1)
              {Enum.uniq(selected), rule}
            end)
          )

  defp sheet, do: @parsed

  defp warnings(%Value{faults: faults}), do: faults

  defp escape(text) when is_binary(text) do
    {:safe, iodata} = Phoenix.HTML.html_escape(text)
    iodata
  end

  defp escape(_other), do: ""

  # A rule's text inside an SVG `<style>`: only `&` and `<` mean anything to an XML reader.
  defp escape_css(css), do: css |> String.replace("&", "&amp;") |> String.replace("<", "&lt;")

  defp number(n), do: Path.format_number(n)
end
