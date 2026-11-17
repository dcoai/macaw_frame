defmodule Macaw.Frame.TestSupportTest do
  # The test infrastructure holds what the suites rely on (spec/12 §1, spec/14 §2, §9).
  use ExUnit.Case, async: true

  # The counted run's own tests are Macaw.Frame.Test.WorkTest's (spec/12 §1.1).
  alias Macaw.Frame.Test.{Golden, Total}

  test "totality is observed without a try: a value, or the raise it ended with" do
    assert Total.answer(&Kernel.+/2, [1, 2]) == {:value, 3}
    assert {:raised, %ArithmeticError{}} = Total.answer(&Kernel.+/2, [1, :a])
    assert Total.assert_error({:error, [:fault]}) == {:error, [:fault]}
  end

  test "a golden mismatch names the first differing line" do
    message = Golden.difference("x.txt", "a\nb\nc", "a\nB\nc")
    assert message =~ "line 2"
    assert message =~ ~s("b")
    assert message =~ ~s("B")
  end
end
