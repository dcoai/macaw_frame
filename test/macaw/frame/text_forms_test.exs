defmodule Macaw.Frame.TextFormsTest do
  # The second cut's diagram text forms (spec/02 §11.3, spec/13 §7.3): each reads its
  # notation into a design whose slots hold static rows and which draws as a Frame; every
  # syntax fault is answered at once at its line and column; print and parse round-trip;
  # no text raises or makes an atom.
  # Synchronous: the no-atom check reads the atom table, which an async test could grow.
  use ExUnit.Case, async: false
  use ExUnitProperties

  alias Macaw.Frame.{TextForm, TextForms}
  alias Macaw.Frame.Test.{DiagramHost, Total}

  @examples %{
    TextForms.Flowchart =>
      {"""
       flowchart LR
         A([Start]) --> B{Ready?}
         B -->|yes| C[Ship]
         B -.->|no| D[(Backlog)]
         subgraph ops [Operations]
           C --> E((Done)) --o F
         end
       """, ~w(edge node)},
    TextForms.State =>
      {"""
       stateDiagram
         [*] --> Idle
         Idle --> Running : start
         state "Waiting for work" as Waiting
         Running --> Waiting
         state Running {
           [*] --> Busy
           Busy --> [*]
         }
         Waiting --> [*]
       """, ~w(edge node)},
    TextForms.Class =>
      {"""
       classDiagram
         class Animal {
           +String name
           +move(int) void
         }
         Animal <|-- Duck : is a
         Duck : +swim()
         Pond *-- Duck
         Pond o.. Frog
       """, ~w(edge node)},
    TextForms.Er =>
      {"""
       erDiagram
         CUSTOMER ||--o{ ORDER : places
         ORDER ||--|{ LINE_ITEM : contains
         CUSTOMER {
           string name PK
           string email UK
         }
       """, ~w(edge node)},
    TextForms.Sequence =>
      {"""
       sequenceDiagram
         participant C as Client
         actor U
         C->>+API: GET /orders
         API-->>-C: 200
         C-)U: notify
         Note over C,API: cached
       """, ~w(lane node edge)},
    TextForms.Gantt =>
      {"""
       gantt
         title Release
         dateFormat YYYY-MM-DD
         section Plan
           Design :done, a1, 2026-01-05, 4d
           Review :a2, after a1, 2d
         section Build
           Build :crit, b1, after a2, 2026-01-20
           Ship :milestone, m1, after b1, 0d
       """, ~w(grid lane edge node)},
    TextForms.PageFlow =>
      {"""
       pageFlow LR
         source services
           slot rows -> cell health.load
           input 1 -> derived busy
             -> cell notes.busy
         state health.filter
           export -> export health.service
             input 0 -> derived busy
       """, ~w(edge node)},
    TextForms.Timeline =>
      {"""
       timeline
         title Releases
         section Early
           2024 : Prototype : First user
           2025-06 : Beta
         section Now
           2026-03-14 : Launch
                      : Press
       """, ~w(grid lane symbol text)}
  }

  defp registry do
    {:ok, registry} = Macaw.Frame.Layers.document([])
    Map.put(registry, :step_context, %{frame: %{width: 480, height: 360, center: [240, 180]}})
  end

  # document-forms-text
  @tag verifies: ["spec/02-document.md#document-forms-text"]
  test "each diagram text form reads its notation into a design of a layout frame whose slots hold static rows, judged as any design, and the Frame draws it with the diagram kinds" do
    {:ok, forms} = TextForms.registry()
    assert Map.values(forms) |> Enum.sort() == Enum.sort(TextForms.all())

    for {form, {text, kinds}} <- @examples do
      assert {:ok, design, map} = form.parse(text, [])
      assert design.frames == %{"main" => %{kind: "layout"}}
      assert {1, 1, _length} = map[[:frames, "main"]]

      for {name, slot} <- design.slots do
        assert is_list(slot.rows), "#{form} #{name}"
        for row <- slot.rows, do: assert(Map.keys(row) |> Enum.sort() == Enum.sort(slot.fields))
      end

      assert {:ok, _checked} = TextForm.read(text, forms, registry: registry()), inspect(form)
      assert form.vocabulary().keywords |> Enum.member?(form.name())

      value = DiagramHost.value(design)
      assert value.faults == [], inspect({form, value.faults})
      svg = IO.iodata_to_binary(value.drawing.svg)

      for kind <- kinds,
          do: assert(svg =~ ~s(class="mw-layer mw-layer-#{kind}"), "#{inspect(form)} #{kind}")
    end

    # The rows each form reads: a flowchart's nodes in order of first appearance with
    # their shapes and groups, its links' ends and lines.
    {text, _kinds} = @examples[TextForms.Flowchart]
    {:ok, flow, map} = TextForms.Flowchart.parse(text, [])
    nodes = flow.slots["nodes"].rows

    assert Enum.map(nodes, &{&1["id"], &1["shape"], &1["group"]}) == [
             {"A", "stadium", nil},
             {"B", "diamond", nil},
             {"C", "rect", nil},
             {"D", "cylinder", nil},
             {"E", "circle", "ops"},
             {"F", "rect", "ops"}
           ]

    assert Enum.map(flow.slots["edges"].rows, &{&1["label"], &1["head"], &1["line"]}) == [
             {nil, "arrow", "solid"},
             {"yes", "arrow", "solid"},
             {"no", "arrow", "dotted"},
             {nil, "arrow", "solid"},
             {nil, "circle", "solid"}
           ]

    assert flow.slots["groups"].rows == [
             %{"id" => "ops", "label" => "Operations", "parent" => nil}
           ]

    assert map[[:slots, "nodes", :rows, 4]] == {6, 11, 1}

    # A sequence's events in order, a Gantt chart's tasks with their dates and waits, a
    # timeline's events at their times.
    {text, _} = @examples[TextForms.Sequence]
    {:ok, seq, _map} = TextForms.Sequence.parse(text, [])

    assert Enum.map(seq.slots["messages"].rows, &{&1["kind"], &1["activate"], &1["deactivate"]}) ==
             [
               {"sync", "target", nil},
               {"reply", nil, "source"},
               {"async", nil, nil},
               {"note", nil, nil}
             ]

    {text, _} = @examples[TextForms.Gantt]
    {:ok, gantt, _map} = TextForms.Gantt.parse(text, [])
    assert gantt.meta == %{name: "Release"}

    assert hd(gantt.slots["tasks"].rows) == %{
             "id" => "a1",
             "label" => "Design",
             "section" => "Plan",
             "from" => ~D[2026-01-05],
             "to" => nil,
             "duration" => "4d",
             "after" => nil,
             "state" => "done"
           }

    {text, _} = @examples[TextForms.Timeline]
    {:ok, timeline, _map} = TextForms.Timeline.parse(text, [])

    assert Enum.map(timeline.slots["events"].rows, &{&1["t"], &1["label"], &1["period"]}) == [
             {~D[2024-01-01], "Prototype", "Early"},
             {~D[2024-01-01], "First user", "Early"},
             {~D[2025-06-01], "Beta", "Early"},
             {~D[2026-03-14], "Launch", "Now"},
             {~D[2026-03-14], "Press", "Now"}
           ]

    # An ER diagram's crow's feet and its entities compartmented over their attributes.
    {text, _} = @examples[TextForms.Er]
    {:ok, er, _map} = TextForms.Er.parse(text, [])

    assert Enum.map(er.slots["edges"].rows, &{&1["tail"], &1["head"]}) == [
             {"one", "zero_or_many"},
             {"one", "one_or_many"}
           ]

    assert hd(er.slots["nodes"].rows)["label"] == "CUSTOMER\nstring name PK\nstring email UK"
  end

  # -- properties --------------------------------------------------------------------------

  defp word,
    do: StreamData.string(Enum.concat([?a..?z, ?A..?Z, ?0..?9]), min_length: 1, max_length: 6)

  defp words do
    gen(all(list <- StreamData.list_of(word(), min_length: 1, max_length: 3)),
      do: Enum.join(list, " ")
    )
  end

  defp lines(generators), do: StreamData.list_of(StreamData.one_of(generators), max_length: 6)

  defp flowchart do
    id = StreamData.member_of(~w(A B C D E N1 n_2))

    shapes = [
      {"[", "]"},
      {"(", ")"},
      {"([", "])"},
      {"((", "))"},
      {"{", "}"},
      {"{{", "}}"},
      {"[/", "/]"},
      {"[(", ")]"},
      {">", "]"}
    ]

    node =
      StreamData.one_of([
        id,
        gen(all(i <- id, {o, c} <- StreamData.member_of(shapes), l <- words()),
          do: i <> o <> l <> c
        )
      ])

    link = StreamData.member_of(~w(--> --- -.-> -.- ==> === <--> --o --x o--o x--x))

    label =
      StreamData.one_of([StreamData.constant(""), gen(all(w <- words()), do: "|" <> w <> "|")])

    chain =
      gen all(
            first <- node,
            rest <- StreamData.list_of(StreamData.tuple({link, label, node}), max_length: 2)
          ) do
        Enum.join([first | for({l, t, n} <- rest, do: "#{l}#{t} #{n}")], " ")
      end

    gen all(
          direction <- StreamData.member_of(~w(TB TD BT LR RL)),
          body <- StreamData.list_of(chain, max_length: 5),
          group <- StreamData.member_of([[], ["subgraph sg [Ops]", "  S1[in] --> A", "end"]])
        ) do
      Enum.join(["flowchart " <> direction | body ++ group], "\n")
    end
  end

  defp state do
    id = StreamData.member_of(~w(Idle Run Wait Done))
    ref = StreamData.one_of([id, StreamData.constant("[*]")])

    statement =
      StreamData.one_of([
        gen(all(a <- ref, b <- ref, l <- StreamData.one_of([StreamData.constant(""), words()])),
          do: if(l == "", do: "#{a} --> #{b}", else: "#{a} --> #{b} : #{l}")
        ),
        gen(all(i <- id, l <- words()), do: ~s(state "#{l}" as #{i})),
        gen(all(i <- id, l <- words()), do: "#{i} : #{l}"),
        id
      ])

    gen all(
          body <- lines([statement]),
          composite <-
            StreamData.member_of([[], ["state Comp {", "  [*] --> C1", "  C1 --> [*]", "}"]])
        ) do
      Enum.join(["stateDiagram" | body ++ composite], "\n")
    end
  end

  defp class do
    id = StreamData.member_of(~w(Animal Duck Pond Frog))

    member =
      gen(
        all(
          v <- StreamData.member_of(["", "+", "-", "#", "~"]),
          w <- word(),
          m <- StreamData.member_of(["", "()"])
        ),
        do: v <> w <> m
      )

    statement =
      StreamData.one_of([
        gen(all(i <- id), do: "class " <> i),
        gen(all(i <- id, ms <- StreamData.list_of(member, min_length: 1, max_length: 2)),
          do: Enum.join(["class #{i} {" | Enum.map(ms, &("  " <> &1))] ++ ["}"], "\n")
        ),
        gen(all(i <- id, m <- member), do: "#{i} : #{m}"),
        gen all(
              a <- id,
              b <- id,
              left <- StreamData.member_of(["", "<|", "*", "o", "<"]),
              line <- StreamData.member_of(["--", ".."]),
              right <- StreamData.member_of(["", "|>", "*", "o", ">"]),
              l <- StreamData.one_of([StreamData.constant(""), words()])
            ) do
          text = "#{a} #{left}#{line}#{right} #{b}"
          if l == "", do: text, else: text <> " : " <> l
        end
      ])

    gen(all(body <- lines([statement])), do: Enum.join(["classDiagram" | body], "\n"))
  end

  defp er do
    id = StreamData.member_of(~w(CUSTOMER ORDER ITEM))
    ends = StreamData.member_of(~w(|| |o o| }| |{ }o o{))

    attribute =
      gen(all(t <- word(), n <- word(), k <- StreamData.member_of(["", " PK", " FK", " PK,FK"])),
        do: "  #{t} #{n}#{k}"
      )

    statement =
      StreamData.one_of([
        id,
        gen(all(i <- id, as <- StreamData.list_of(attribute, min_length: 1, max_length: 2)),
          do: Enum.join(["#{i} {" | as] ++ ["}"], "\n")
        ),
        gen(
          all(
            a <- id,
            b <- id,
            l <- ends,
            line <- StreamData.member_of(["--", ".."]),
            r <- ends,
            t <- words()
          ),
          do: "#{a} #{l}#{line}#{r} #{b} : #{t}"
        )
      ])

    gen(all(body <- lines([statement])), do: Enum.join(["erDiagram" | body], "\n"))
  end

  defp sequence do
    id = StreamData.member_of(~w(A B C))

    statement =
      StreamData.one_of([
        gen(
          all(
            w <- StreamData.member_of(~w(participant actor)),
            i <- id,
            l <- StreamData.one_of([StreamData.constant(""), words()])
          ),
          do: if(l == "", do: "#{w} #{i}", else: "#{w} #{i} as #{l}")
        ),
        gen(
          all(
            a <- id,
            b <- id,
            arrow <- StreamData.member_of(~w(->> -->> -\))),
            s <- StreamData.member_of(["", "+", "-"]),
            l <- words()
          ),
          do: "#{a}#{arrow}#{s}#{b}: #{l}"
        ),
        gen(
          all(p <- StreamData.member_of(["left of", "right of", "over"]), a <- id, l <- words()),
          do: "Note #{p} #{a}: #{l}"
        ),
        gen(all(a <- id, b <- id, l <- words()), do: "Note over #{a},#{b}: #{l}")
      ])

    gen(all(body <- lines([statement])), do: Enum.join(["sequenceDiagram" | body], "\n"))
  end

  defp iso_date do
    gen(
      all(
        y <- StreamData.integer(2020..2030),
        m <- StreamData.integer(1..12),
        d <- StreamData.integer(1..28)
      ),
      do: Date.to_iso8601(Date.new!(y, m, d))
    )
  end

  defp gantt do
    task =
      gen all(
            l <- words(),
            states <- StreamData.member_of([[], ["done"], ["crit", "active"], ["milestone"]]),
            id <- StreamData.member_of([nil, "a1", "b2"]),
            start <-
              StreamData.one_of([
                StreamData.constant(nil),
                iso_date(),
                StreamData.constant("after a1"),
                StreamData.constant("after a1 b2")
              ]),
            finish <- StreamData.one_of([iso_date(), StreamData.member_of(~w(1d 2w 3h 30m 0d))])
          ) do
        items = states ++ Enum.reject([id, start, finish], &is_nil/1)
        "  #{l} :#{Enum.join(items, ", ")}"
      end

    section = gen(all(w <- words()), do: "section " <> w)

    gen all(
          title <-
            StreamData.one_of([
              StreamData.constant([]),
              gen(all(w <- words()), do: ["title " <> w])
            ]),
          body <- lines([task, section])
        ) do
      Enum.join(["gantt" | title] ++ ["dateFormat YYYY-MM-DD" | body], "\n")
    end
  end

  defp timeline do
    time =
      StreamData.one_of([
        gen(all(y <- StreamData.integer(2000..2030)), do: "#{y}"),
        gen(all(y <- StreamData.integer(2000..2030), m <- StreamData.integer(1..12)),
          do: "#{y}-#{String.pad_leading("#{m}", 2, "0")}"
        ),
        iso_date()
      ])

    entry =
      gen(all(t <- time, events <- StreamData.list_of(words(), min_length: 1, max_length: 2)),
        do: "  #{t} : " <> Enum.join(events, " : ")
      )

    section = gen(all(w <- words()), do: "section " <> w)

    gen all(
          title <-
            StreamData.one_of([
              StreamData.constant([]),
              gen(all(w <- words()), do: ["title " <> w])
            ]),
          first <- entry,
          body <- lines([entry, section, gen(all(w <- words()), do: "    : " <> w)])
        ) do
      Enum.join(["timeline" | title] ++ [first | body], "\n")
    end
  end

  defp texts do
    [
      {TextForms.Flowchart, flowchart()},
      {TextForms.State, state()},
      {TextForms.Class, class()},
      {TextForms.Er, er()},
      {TextForms.Sequence, sequence()},
      {TextForms.Gantt, gantt()},
      {TextForms.Timeline, timeline()}
    ]
  end

  # document-forms-text
  @tag verifies: ["spec/02-document.md#document-forms-text"]
  property "over generated diagrams of each form, the design read from a text prints back canonically and the printed text reads back the same design" do
    for {form, texts} <- texts() do
      check all(text <- texts, max_runs: 60) do
        assert {:ok, design, _map} = form.parse(text, []), "#{inspect(form)}: #{text}"
        assert {:ok, printed} = form.print(design), "#{inspect(form)} printed none of: #{text}"
        assert {:ok, ^design, _map} = form.parse(printed, [])
        assert form.print(design) == {:ok, printed}
      end
    end
  end

  # document-forms-text
  @tag verifies: ["spec/02-document.md#document-forms-text"]
  property "a syntax fault is answered at its line and column, every one of a text at once, and the design's own faults at the lines that wrote them" do
    for {form, texts} <- texts() do
      check all(
              text <- texts,
              first <- StreamData.integer(0..4),
              last <- StreamData.integer(0..4),
              max_runs: 40
            ) do
        [header | body] = String.split(text, "\n")
        bad = fn k -> String.duplicate(" ", k) <> "§bad" end
        lines = [header, bad.(first) | body] ++ [bad.(last)]
        n = length(lines)

        assert {:error, faults} = form.parse(Enum.join(lines, "\n"), [])
        at = first + 1
        assert {[:text, 2, ^at], {:parse, _}} = hd(faults)
        assert {[:text, ^n, column], {:parse, _}} = List.last(faults)
        assert column == last + 1
        assert faults == Enum.sort_by(faults, fn {[:text, l, c], _} -> {l, c} end)
      end
    end

    # A fault of the design read: a flowchart whose header names no direction is answered
    # at the header beside its statements' faults.
    assert {:error,
            [{[:text, 1, 11], {:parse, {:direction, "XY"}}}, {[:text, 2, 3], {:parse, _}}]} =
             TextForms.Flowchart.parse("flowchart XY\n  -->", [])

    # A static row naming a field its slot lacks is the validator's fault, at the row the
    # source map places at the line that wrote it.
    {:ok, design, map} = TextForms.Flowchart.parse("flowchart\n  A --> B", [])
    assert map[[:slots, "edges", :rows, 0]] == {2, 3, 7}

    stray =
      update_in(design, [:slots, "edges", :rows], fn [row] -> [Map.put(row, "weight", 2)] end)

    assert {:error, [{[:slots, "edges", :rows, 0, "weight"], {:undeclared, :field, "weight"}}]} =
             Macaw.Frame.Document.check(stray, registry: registry())
  end

  # document-forms-text
  @tag verifies: ["spec/02-document.md#document-forms-text"]
  property "over generated texts every form answers a design or its faults and never raises, and reading makes no atom" do
    {:ok, forms} = TextForms.registry()

    for form <- TextForms.all() do
      check all(body <- StreamData.string(:printable, max_length: 80), max_runs: 60) do
        read = Total.assert_total(&TextForm.read/3, [form.name() <> "\n" <> body, forms, []])
        assert match?({:ok, _}, read) or match?({:error, [_ | _]}, read)
        parsed = Total.assert_total(&form.parse/2, [form.name() <> "\n" <> body, []])
        assert match?({:ok, _, _}, parsed) or match?({:error, [_ | _]}, parsed)
      end

      assert {:error, [_ | _]} = form.parse(:not_text, [])
      assert form.print(:not_a_design) == :error
    end

    fresh = "neveranatom#{System.unique_integer([:positive])}"

    for text <- [
          "flowchart\n  #{fresh}[#{fresh}x] --> #{fresh}y",
          "sequenceDiagram\n  #{fresh}->>#{fresh}z: #{fresh}w",
          "erDiagram\n  #{fresh} ||--o{ #{fresh}q : #{fresh}r"
        ],
        do: TextForm.read(text, forms, registry: registry())

    for word <- [
          fresh,
          "#{fresh}x",
          "#{fresh}y",
          "#{fresh}z",
          "#{fresh}w",
          "#{fresh}q",
          "#{fresh}r"
        ],
        do: assert_raise(ArgumentError, fn -> String.to_existing_atom(word) end)
  end
end
