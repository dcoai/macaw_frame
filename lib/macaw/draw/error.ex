defmodule Macaw.Draw.Error do
  @moduledoc """
  The exception every `Macaw.Draw` `!` twin raises (spec/06 §1.2).

  A twin raises exactly where its value twin answers `{:error, faults}`, and carries those
  faults on `:reason` unchanged, so a test asserts the terms without parsing words. The
  message words each fault with `Macaw.Base.Fault.format/2` and layers' words for layers'
  own reasons (`Macaw.Layers.Words`), its empty path named `argument`:

      iex> error = Macaw.Draw.Error.exception(reason: [{[0], {:not_positive, 0}}])
      iex> {error.reason, Exception.message(error)}
      {[{[0], {:not_positive, 0}}], "[0]: {:not_positive, 0}"}
  """

  defexception [:reason, :message]

  @type t :: %__MODULE__{reason: [Macaw.Base.Fault.t()], message: String.t()}

  @impl true
  def exception(opts) when is_list(opts) do
    reason = Keyword.get(opts, :reason, [])
    %__MODULE__{reason: reason, message: words(reason)}
  end

  defp words(faults) when is_list(faults) do
    Enum.map_join(faults, "; ", fn
      {path, _reason} = fault when is_list(path) ->
        Macaw.Base.Fault.format(fault, root: "argument", words: &Macaw.Layers.Words.words/1)

      other ->
        inspect(other)
    end)
  end

  defp words(other), do: inspect(other)
end
