defmodule Macaw.Frame.Style.Inherited do
  @moduledoc """
  What an element inherits under its style (spec/02 §3.7, §3.8): the defaults its
  containers lay, layers 1 to 3 of the precedence, and the theme the stack resolves in.
  `Macaw.Frame.Style.stack/4` lays a site's stack over it.
  """

  defstruct style: %{}, theme: nil

  @type t :: %__MODULE__{style: map(), theme: Macaw.Layers.Theme.t() | nil}
end
