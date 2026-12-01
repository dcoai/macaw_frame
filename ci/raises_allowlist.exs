# The raises macaw_frame keeps, read by ci/raises.exs (dco-tek/macaw/macaw#243,
# spec/00 §4). Each entry names one function that raises, its class and why:
#
#   %{at: {Module, :fun, arity}, class: :bang | :compile | :mix_task | :invariant, reason: "..."}
#
# A raise outside the list fails the check, and so does an entry that matches no raise.
# Prefer answering a value.
[
  %{
    reason:
      "use Macaw.Frame.Component refuses an unknown option, and a package list that builds no registry with every fault named, while the Frame module compiles (spec/01 §2.3)",
    at: {Macaw.Frame.Component, :__using__, 1},
    class: :compile
  },
  %{
    reason:
      "the schema's tables are built at compile time: a kind without a table or a key without a facet fails the build (spec/02 §1.2, §1.3)",
    at: {Macaw.Frame.Document.Schema, nil, nil},
    class: :compile
  },
  %{
    reason:
      "every key of the frame document has a place in decomposition, checked when the package compiles (spec/14 §4)",
    at: {Macaw.Frame.Document.Composite, nil, nil},
    class: :compile
  },
  %{
    reason: "every fact key states its shape, checked when the module compiles (spec/02 §7.3)",
    at: {Macaw.Frame.Fact, nil, nil},
    class: :compile
  }
]
