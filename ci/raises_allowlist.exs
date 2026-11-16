# The raises macaw_frame keeps, read by ci/raises.exs (dco-tek/macaw/macaw#243,
# spec/00 §4). Each entry names one function that raises, its class and why:
#
#   %{at: {Module, :fun, arity}, class: :bang | :compile | :mix_task | :invariant, reason: "..."}
#
# A raise outside the list fails the check, and so does an entry that matches no raise.
# Prefer answering a value.
[
  %{
    at: {Macaw.Draw.Scale, :log!, 1},
    class: :bang,
    reason: "log/1's twin: raises the faults log/1 answers, as Macaw.Draw.Error"
  },
  %{
    at: {Macaw.Draw.Scale, :new!, 2},
    class: :bang,
    reason: "new/2's twin: raises the faults new/2 answers, as Macaw.Draw.Error"
  },
  %{
    at: {Macaw.Draw.Scale, :domain!, 2},
    class: :bang,
    reason: "domain/2's twin: raises the faults domain/2 answers, as Macaw.Draw.Error"
  },
  %{
    at: {Macaw.Draw.Scale, :range!, 2},
    class: :bang,
    reason: "range/2's twin: raises the faults range/2 answers, as Macaw.Draw.Error"
  },
  %{
    at: {Macaw.Draw.Scale, :padding!, 2},
    class: :bang,
    reason: "padding/2's twin: raises the faults padding/2 answers, as Macaw.Draw.Error"
  },
  %{
    at: {Macaw.Draw.Scale, :zone!, 2},
    class: :bang,
    reason: "zone/2's twin: raises the faults zone/2 answers, as Macaw.Draw.Error"
  },
  %{
    at: {Macaw.Draw.Scale.Linear, :domain!, 2},
    class: :bang,
    reason: "domain/2's twin: raises the faults domain/2 answers, as Macaw.Draw.Error"
  },
  %{
    at: {Macaw.Draw.Scale.Linear, :range!, 2},
    class: :bang,
    reason: "range/2's twin: raises the faults range/2 answers, as Macaw.Draw.Error"
  },
  %{
    at: {Macaw.Draw.Scale.Log, :new!, 1},
    class: :bang,
    reason: "new/1's twin: raises the faults new/1 answers, as Macaw.Draw.Error"
  },
  %{
    at: {Macaw.Draw.Scale.Log, :domain!, 2},
    class: :bang,
    reason: "domain/2's twin: raises the faults domain/2 answers, as Macaw.Draw.Error"
  },
  %{
    at: {Macaw.Draw.Scale.Log, :range!, 2},
    class: :bang,
    reason: "range/2's twin: raises the faults range/2 answers, as Macaw.Draw.Error"
  },
  %{
    at: {Macaw.Draw.Scale.Power, :domain!, 2},
    class: :bang,
    reason: "domain/2's twin: raises the faults domain/2 answers, as Macaw.Draw.Error"
  },
  %{
    at: {Macaw.Draw.Scale.Power, :range!, 2},
    class: :bang,
    reason: "range/2's twin: raises the faults range/2 answers, as Macaw.Draw.Error"
  },
  %{
    at: {Macaw.Draw.Scale.Radial, :domain!, 2},
    class: :bang,
    reason: "domain/2's twin: raises the faults domain/2 answers, as Macaw.Draw.Error"
  },
  %{
    at: {Macaw.Draw.Scale.Radial, :range!, 2},
    class: :bang,
    reason: "range/2's twin: raises the faults range/2 answers, as Macaw.Draw.Error"
  },
  %{
    at: {Macaw.Draw.Scale.Symlog, :domain!, 2},
    class: :bang,
    reason: "domain/2's twin: raises the faults domain/2 answers, as Macaw.Draw.Error"
  },
  %{
    at: {Macaw.Draw.Scale.Symlog, :range!, 2},
    class: :bang,
    reason: "range/2's twin: raises the faults range/2 answers, as Macaw.Draw.Error"
  },
  %{
    at: {Macaw.Draw.Scale.Symlog, :constant!, 2},
    class: :bang,
    reason: "constant/2's twin: raises the faults constant/2 answers, as Macaw.Draw.Error"
  },
  %{
    at: {Macaw.Draw.Scale.Time, :domain!, 2},
    class: :bang,
    reason: "domain/2's twin: raises the faults domain/2 answers, as Macaw.Draw.Error"
  },
  %{
    at: {Macaw.Draw.Scale.Time, :range!, 2},
    class: :bang,
    reason: "range/2's twin: raises the faults range/2 answers, as Macaw.Draw.Error"
  },
  %{
    at: {Macaw.Draw.Scale.Time, :zone!, 2},
    class: :bang,
    reason: "zone/2's twin: raises the faults zone/2 answers, as Macaw.Draw.Error"
  }
]
