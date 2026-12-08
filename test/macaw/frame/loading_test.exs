defmodule Macaw.Frame.LoadingTest do
  # The suite runs with every module loaded, as a release does, so no test waits on the
  # code server (Macaw.Frame.Test.Loading, #126).
  use ExUnit.Case, async: true

  test "every module the tests call into is loaded before the tests run" do
    assert Macaw.Frame.Test.Loading.missing() == []
  end
end
