defmodule Macaw.Draw.Render do
  @moduledoc """
  The dispatch over targets (spec/10 §2), copied from visualize's `Visualize.Render` and
  `Visualize.Backend`.

  `render/3` sends a node, a path or a list of nodes to the target's `render_node/2`,
  `render_path/2` or `render_scene/2` (`Macaw.Draw.Render.Target`), every option passing
  through to it; `to_string/3` is `render/3` as a binary. There is **no configured default
  target** and no per-process override (visualize D-2): the caller names the target, by
  its name in `targets/0` or as a module implementing `Macaw.Draw.Render.Target`, and
  nothing is read from the application environment (spec/06 §1.1). The registered targets
  are `:svg` (`Macaw.Draw.Render.SVG`), `:canvas` (`Macaw.Draw.Render.Canvas`) and `:binary` (`Macaw.Draw.Render.Binary`).

  Every target is a pure function of its scene and options (§2.4): equal inputs write
  equal bytes, and a definition id is a content hash. A renderer never raises on a scene
  (§2.5): it answers `{:error, faults}`, each fault `{path, reason}` with the path the
  child indexes from the root, every fault at once; `format_fault/1` words one.

  `to_string/2` is the axis's form (spec/06 §17.6): the target named by its `:backend`
  option, `:svg` when there is none, the rest passing through.
  """

  alias Macaw.Draw.IR.{Element, Path}
  alias Macaw.Draw.Scale.Check

  @typedoc "What a target writes: a node, a path or a list of nodes."
  @type scene :: Element.t() | Path.t() | [Element.t()]

  @typedoc "A target: a registered name or a module implementing `Macaw.Draw.Render.Target`."
  @type target :: atom() | module()

  @typedoc "A refusal: faults with their paths."
  @type error :: {:error, [Macaw.Layers.Fault.t()]}

  @targets %{
    svg: Macaw.Draw.Render.SVG,
    canvas: Macaw.Draw.Render.Canvas,
    binary: Macaw.Draw.Render.Binary
  }
  @spellings Map.new(@targets, fn {name, _module} -> {Atom.to_string(name), name} end)

  @doc "The registered targets, by name."
  @spec targets() :: %{atom() => module()}
  def targets, do: @targets

  @doc "The theme resolution a target draws in: `:literal` for a canvas, `:css` for SVG."
  @spec mode(term()) :: :css | :literal
  def mode(target) when target in [:canvas, :binary, :incremental, :png], do: :literal
  def mode(target) when target in ["canvas", "binary", "incremental", "png"], do: :literal
  def mode(_target), do: :css

  @doc """
  The scene written by `target`: a `Macaw.Draw.IR.Path` to `render_path/2`, a node to
  `render_node/2`, a list of nodes to `render_scene/2`, with `opts`. `{:ok, output}` or
  `{:error, faults}`; a target that names none is `{[], {:bad_option, :target, target}}`.

      iex> {:ok, svg} = Macaw.Draw.Render.render(Macaw.Draw.IR.Element.circle(1, 2, 3), :svg, [])
      iex> IO.iodata_to_binary(svg)
      ~s(<circle cx="1" cy="2" r="3"/>)
  """
  @spec render(scene(), target(), keyword()) :: {:ok, iodata() | [term()]} | error
  def render(scene, target, opts \\ [])

  def render(scene, target, opts) when is_list(opts) do
    with {:ok, module} <- target(target) do
      case scene do
        %Path{} = path -> module.render_path(path, opts)
        %Element{} = node -> module.render_node(node, opts)
        nodes when is_list(nodes) -> module.render_scene(nodes, opts)
        _other -> {:error, [{[], {:type, :scene}}]}
      end
    end
  end

  def render(_scene, _target, _opts), do: {:error, [{[2], {:type, :list}}]}

  @doc "`render/3` as a binary: `{:ok, string}` or `{:error, faults}`."
  @spec to_string(scene(), target(), keyword()) :: {:ok, String.t()} | error
  def to_string(scene, target, opts) do
    case render(scene, target, opts) do
      {:ok, output} when is_list(output) or is_binary(output) ->
        {:ok, IO.iodata_to_binary(output)}

      other ->
        other
    end
  end

  @doc """
  With a list, the axis's form: `to_string/3` to the target its `:backend` option names,
  `:svg` when there is none. With a target, `to_string(scene, target, [])`.
  """
  @spec to_string(scene(), keyword() | target()) :: {:ok, String.t()} | error
  def to_string(scene, opts \\ [])

  def to_string(scene, opts) when is_list(opts) do
    {target, opts} = Keyword.pop(opts, :backend, :svg)
    to_string(scene, target, opts)
  end

  def to_string(scene, target), do: to_string(scene, target, [])

  @doc """
  A path's data for a target: the SVG `d` string for `:svg`. A target without a path form
  is `{[], {:bad_option, :target, target}}`.

      iex> Macaw.Draw.Render.path_data(Macaw.Draw.IR.Path.from_commands([{:M, 0, 0}, {:L, 1, 2}]), :svg)
      "M0,0L1,2"
  """
  @spec path_data(Path.t(), :svg | :canvas) :: String.t() | [term()] | error
  def path_data(%Path{} = path, target) when target in [:svg, "svg"] do
    case Path.bad_commands(List.wrap(path.commands)) do
      [] -> Path.to_string(path)
      faults -> {:error, faults}
    end
  end

  def path_data(%Path{}, target), do: {:error, [{[], {:bad_option, :target, target}}]}
  def path_data(_path, _target), do: Check.bad(:path)

  @doc """
  A fault worded as one line: its path, then its reason.

      iex> Macaw.Draw.Render.format_fault({[2, 0], {:missing_attr, :r}})
      "at [2, 0]: the attribute r is missing"
  """
  @spec format_fault(Macaw.Layers.Fault.t()) :: String.t()
  def format_fault({path, reason}) when is_list(path),
    do: "at #{inspect(path)}: #{reason(reason)}"

  def format_fault(other), do: "a fault of no known shape: #{inspect(other)}"

  defp reason({:unknown_type, type}), do: "#{inspect(type)} is no node type"
  defp reason({:missing_attr, name}), do: "the attribute #{name(name)} is missing"
  defp reason({:not_a_number, name}), do: "the attribute #{name(name)} is not a number"
  defp reason({:bad_command, command}), do: "#{inspect(command)} is no path command"
  defp reason({:bad_transform, op}), do: "#{inspect(op)} is no transform operation"

  defp reason({:bad_option, key, value}),
    do: "the option #{name(key)} does not take #{inspect(value)}"

  defp reason({:type, expected}), do: "a #{name(expected)} was expected"
  defp reason(other), do: inspect(other)

  defp name(name) when is_atom(name), do: Atom.to_string(name)
  defp name(name) when is_binary(name), do: name
  defp name(name), do: inspect(name)

  defp target(name) when is_map_key(@targets, name), do: {:ok, Map.fetch!(@targets, name)}

  defp target(name) when is_binary(name) do
    case Map.fetch(@spellings, name) do
      {:ok, name} -> target(name)
      :error -> {:error, [{[], {:bad_option, :target, name}}]}
    end
  end

  defp target(module) when is_atom(module) do
    if Code.ensure_loaded?(module) and function_exported?(module, :render_node, 2) and
         function_exported?(module, :render_path, 2) and
         function_exported?(module, :render_scene, 2),
       do: {:ok, module},
       else: {:error, [{[], {:bad_option, :target, module}}]}
  end

  defp target(other), do: {:error, [{[], {:bad_option, :target, other}}]}
end
