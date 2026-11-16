# The raises macaw_frame keeps, read by ci/raises.exs (dco-tek/macaw/macaw#243,
# spec/00 §4). Each entry names one function that raises, its class and why:
#
#   %{at: {Module, :fun, arity}, class: :bang | :compile | :mix_task | :invariant, reason: "..."}
#
# A raise outside the list fails the check, and so does an entry that matches no raise.
# Prefer answering a value.
[]
