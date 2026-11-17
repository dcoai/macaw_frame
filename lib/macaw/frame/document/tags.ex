defmodule Macaw.Frame.Document.Tags do
  @moduledoc """
  The frame document's `$` tag table (spec/02 §11.2), a `Macaw.Layers.Tags` table.

  The kernel's `$atom`, `$time`, `$version` and `$url` are live in every table; the
  fragment machinery's `$var`, `$id` and `$use` (macaw_layers 02 §9), the theme's color
  tags (macaw_layers 04 §5) and this type's own are listed here. An unknown tag is
  `{:unknown_tag, tag}` at its object's path, never read as data.

      iex> "$field" in Macaw.Frame.Document.Tags.live()
      true
  """

  @fragment ~w($var $id $use)
  @colors ~w($rgb $color $series $ramp $blend $contrast $shade $steps) ++
            ~w($alpha $darken $intensity $lighten $saturate)
  @own ~w($field $fact $generate $scale $paint $pairs $unit $axis $frame $data $per_px) ++
         ~w($adopted $keys $state $slot $case $ring)

  use Macaw.Layers.Tags, live: @fragment ++ @colors ++ @own
end
