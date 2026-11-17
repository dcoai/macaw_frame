defmodule Macaw.Draw.Layout.Sequence.Down do
  @moduledoc false
  # The sequence layout over read events (spec/08 §12.3, §12.4): the lanes placed across by
  # their requirements, then the events walked down with a cursor, activations stacked per
  # lane and fragments per nesting level, every unbalanced activation or fragment and every
  # message to a destroyed lane a fault at its event's path.

  alias Macaw.Draw.Layout
  alias Macaw.Draw.Layout.Sequence.Result
  alias Macaw.Layers.Fault

  @doc false
  @spec layout(map(), [map()], [tuple()]) :: {:ok, Result.t()} | Layout.error()
  def layout(o, lanes, events) do
    lanes_t = List.to_tuple(lanes)
    {xs, _trail} = across(o, lanes_t, events)
    top = lanes |> Enum.map(& &1.height) |> Enum.max(fn -> 0 end)

    state = %{
      cursor: o.margin + top + o.message_sep,
      last_y: o.margin + top,
      stacks: %{},
      bars: [],
      destroyed: %{},
      headers: %{},
      frags: [],
      fragments: [],
      messages: [],
      notes: [],
      destroys: [],
      faults: []
    }

    ctx = %{o: o, lanes: lanes_t, xs: xs, top: top}
    state = Enum.reduce(events, state, &step(&1, &2, ctx))

    unclosed = for f <- state.frags, do: {[:events, f.index], :unclosed}

    case state.faults ++ unclosed do
      [] -> {:ok, finish(state, ctx)}
      faults -> {:error, Fault.sort(faults)}
    end
  end

  # -- lanes across (§12.3) -------------------------------------------------------------------

  defp across(_o, {}, _events), do: {{}, 0}

  defp across(o, lanes, events) do
    n = tuple_size(lanes)
    w = fn i -> elem(lanes, i).width end
    gaps = for i <- 0..(n - 2)//1, into: %{}, do: {i, (w.(i) + w.(i + 1)) / 2 + o.participant_sep}

    requirements =
      events
      |> Enum.flat_map(&requirement(&1, o, n))
      |> Enum.sort_by(fn {lo, hi, _need, i} -> {hi - lo, i} end)

    {gaps, lead, trail} =
      Enum.reduce(requirements, {gaps, w.(0) / 2, w.(n - 1) / 2}, fn
        {-1, 0, need, _i}, {gaps, lead, trail} ->
          {gaps, max(lead, need), trail}

        {lo, hi, need, _i}, {gaps, lead, trail} when hi == n and lo == n - 1 ->
          {gaps, lead, max(trail, need)}

        {lo, hi, need, _i}, {gaps, lead, trail} ->
          current = Enum.sum(for g <- lo..(hi - 1)//1, do: gaps[g])

          if need > current,
            do: {Map.update!(gaps, hi - 1, &(&1 + need - current)), lead, trail},
            else: {gaps, lead, trail}
      end)

    {xs, _} =
      Enum.map_reduce(0..(n - 1), o.margin + lead, fn i, x ->
        {x, if(i < n - 1, do: x + gaps[i], else: x)}
      end)

    {List.to_tuple(xs), trail}
  end

  defp requirement({:message, i, m}, o, _n) do
    {lw, _lh} = m.label || {0, 0}

    if m.from == m.to,
      do: [{m.from, m.from + 1, o.self_width + lw + o.label_pad, i}],
      else: [{min(m.from, m.to), max(m.from, m.to), lw + 2 * o.label_pad, i}]
  end

  defp requirement({:note, i, %{placement: :right_of, lanes: [a], size: {nw, _}}}, o, _n),
    do: [{a, a + 1, nw + o.note_pad, i}]

  defp requirement({:note, i, %{placement: :left_of, lanes: [a], size: {nw, _}}}, o, _n),
    do: [{a - 1, a, nw + o.note_pad, i}]

  defp requirement({:note, i, %{placement: :over, lanes: [a, b], size: {nw, _}}}, o, _n)
       when a < b,
       do: [{a, b, nw - 2 * o.note_pad, i}]

  defp requirement(_event, _o, _n), do: []

  # -- events down (§12.4) --------------------------------------------------------------------

  defp x(ctx, lane), do: elem(ctx.xs, lane)

  defp depth(state, lane), do: length(Map.get(state.stacks, lane, []))

  # Where an arrow meets a lane: the edge of its innermost bar facing the other end, or its
  # center with no bar.
  defp meet(state, ctx, lane, right?) do
    case depth(state, lane) do
      0 ->
        x(ctx, lane)

      d ->
        c = x(ctx, lane) + (d - 1) * ctx.o.activation_offset
        if right?, do: c + ctx.o.activation_width / 2, else: c - ctx.o.activation_width / 2
    end
  end

  defp step({:message, i, m}, state, ctx) do
    o = ctx.o

    gone =
      for {field, lane} <- [from: m.from, to: m.to],
          Map.has_key?(state.destroyed, lane),
          do: {[:events, i, field], {:destroyed, elem(ctx.lanes, lane).id}}

    if gone != [] do
      %{state | faults: state.faults ++ gone}
    else
      message(i, m, state, ctx, o)
    end
  end

  defp step({:note, i, n}, state, ctx) do
    o = ctx.o
    {nw, nh} = n.size

    {x0, x1} =
      case {n.placement, n.lanes} do
        {:over, [a]} ->
          {x(ctx, a) - nw / 2, x(ctx, a) + nw / 2}

        {:over, [a, b]} ->
          width = max(nw, x(ctx, b) - x(ctx, a) + 2 * o.note_pad)
          c = (x(ctx, a) + x(ctx, b)) / 2
          {c - width / 2, c + width / 2}

        {:right_of, [a]} ->
          {x(ctx, a) + o.note_pad / 2, x(ctx, a) + o.note_pad / 2 + nw}

        {:left_of, [a]} ->
          {x(ctx, a) - o.note_pad / 2 - nw, x(ctx, a) - o.note_pad / 2}
      end

    y0 = state.cursor
    y1 = y0 + nh

    note = %{
      index: i,
      placement: n.placement,
      lanes: Enum.map(n.lanes, &elem(ctx.lanes, &1).id),
      x0: x0,
      y0: y0,
      x1: x1,
      y1: y1
    }

    %{state | notes: [note | state.notes], cursor: y1 + o.message_sep, last_y: y1}
    |> extend(x0, x1)
  end

  defp step({:destroy, i, lane}, state, ctx) do
    if Map.has_key?(state.destroyed, lane) do
      %{state | faults: state.faults ++ [{[:events, i], {:destroyed, elem(ctx.lanes, lane).id}}]}
    else
      y = state.cursor
      state = close_all(state, ctx, lane, y)
      d = ctx.o.activation_width / 2
      xl = x(ctx, lane)
      destroy = %{index: i, lane: elem(ctx.lanes, lane).id, x: xl, y: y}

      %{
        state
        | destroyed: Map.put(state.destroyed, lane, y),
          destroys: [destroy | state.destroys],
          cursor: y + ctx.o.message_sep,
          last_y: y
      }
      |> extend(xl - d, xl + d)
    end
  end

  defp step({:open, i, f}, state, ctx) do
    {_lw, lh} = f.label || {0, 0}

    frag = %{
      index: i,
      kind: f.kind,
      label: f.label,
      depth: length(state.frags) + 1,
      y0: state.cursor,
      sections: [],
      lo: nil,
      hi: nil
    }

    %{state | frags: [frag | state.frags], cursor: state.cursor + lh + ctx.o.fragment_pad}
  end

  defp step({:section, i, s}, state, ctx) do
    case state.frags do
      [] ->
        %{state | faults: state.faults ++ [{[:events, i], :no_fragment}]}

      [f | rest] ->
        {_lw, lh} = s.label || {0, 0}
        f = %{f | sections: f.sections ++ [state.cursor]}
        %{state | frags: [f | rest], cursor: state.cursor + lh + ctx.o.fragment_pad}
    end
  end

  defp step({:close, i, _}, state, ctx) do
    case state.frags do
      [] ->
        %{state | faults: state.faults ++ [{[:events, i], :no_fragment}]}

      [f | rest] ->
        pad = ctx.o.fragment_pad
        {lw, lh} = f.label || {0, 0}
        y1 = state.cursor + pad
        {lo, hi} = if f.lo, do: {f.lo, f.hi}, else: {x(ctx, 0), x(ctx, 0)}
        x0 = lo - pad
        x1 = max(hi + pad, x0 + lw + 2 * pad)

        fragment = %{
          index: f.index,
          kind: f.kind,
          depth: f.depth,
          x0: x0,
          y0: f.y0,
          x1: x1,
          y1: y1,
          sections: f.sections,
          label: {x0 + pad + lw / 2, f.y0 + lh / 2}
        }

        %{state | frags: rest, fragments: [fragment | state.fragments], cursor: y1, last_y: y1}
        |> extend(x0, x1)
    end
  end

  defp step({:gap, _i, h}, state, _ctx), do: %{state | cursor: state.cursor + h}

  defp message(i, m, state, ctx, o) do
    {lw, lh} = m.label || {0, 0}
    target = elem(ctx.lanes, m.to)

    y =
      if m.create,
        do: state.cursor + max(lh + o.label_pad, target.height / 2),
        else: state.cursor + lh + o.label_pad

    state = activate(state, m, y, i)

    {record, cursor, last_y, state} =
      if m.from == m.to do
        xa = meet(state, ctx, m.from, true)
        label = m.label && {xa + o.label_pad + lw / 2, y - o.label_pad - lh / 2}

        {%{x0: xa, x1: xa, y: y, self: true, label: label, end_angle: :math.pi()},
         y + o.self_height + o.message_sep, y + o.self_height, state}
      else
        right? = x(ctx, m.to) > x(ctx, m.from)
        xa = meet(state, ctx, m.from, right?)

        {xb, state} =
          if m.create do
            xt = x(ctx, m.to)
            hw = target.width / 2
            box = {xt - hw, y - target.height / 2, xt + hw, y + target.height / 2}

            {if(right?, do: xt - hw, else: xt + hw),
             %{state | headers: Map.put(state.headers, m.to, box)}}
          else
            {meet(state, ctx, m.to, not right?), state}
          end

        label = m.label && {(xa + xb) / 2, y - o.label_pad - lh / 2}
        bottom = if m.create, do: y + target.height / 2, else: y

        {%{
           x0: xa,
           x1: xb,
           y: y,
           self: false,
           label: label,
           end_angle: if(right?, do: 0.0, else: :math.pi())
         }, bottom + o.message_sep, y, state}
      end

    state = deactivate(state, ctx, m, y, i)

    record =
      Map.merge(record, %{
        index: i,
        from: elem(ctx.lanes, m.from).id,
        to: elem(ctx.lanes, m.to).id,
        kind: m.kind
      })

    {lo, hi} =
      if record.self,
        do: {record.x0 - o.activation_width / 2, record.x0 + o.self_width},
        else:
          {min(record.x0, record.x1) - o.activation_width / 2,
           max(record.x0, record.x1) + o.activation_width / 2}

    {lo, hi} =
      case record.label do
        {cx, _} -> {min(lo, cx - lw / 2), max(hi, cx + lw / 2)}
        nil -> {lo, hi}
      end

    %{state | messages: [record | state.messages], cursor: cursor, last_y: last_y}
    |> extend(lo, hi)
  end

  defp lane_of(_m, nil), do: nil
  defp lane_of(m, :target), do: m.to
  defp lane_of(m, :source), do: m.from

  defp activate(state, m, y, i) do
    case lane_of(m, m.activate) do
      nil ->
        state

      lane ->
        stack = Map.get(state.stacks, lane, [])
        bar = %{depth: length(stack) + 1, y0: y, row: i}
        %{state | stacks: Map.put(state.stacks, lane, [bar | stack])}
    end
  end

  defp deactivate(state, ctx, m, y, i) do
    case lane_of(m, m.deactivate) do
      nil ->
        state

      lane ->
        case Map.get(state.stacks, lane, []) do
          [] ->
            %{state | faults: state.faults ++ [{[:events, i, :deactivate], :no_activation}]}

          [bar | rest] ->
            %{
              state
              | stacks: Map.put(state.stacks, lane, rest),
                bars: [close(ctx, lane, bar, y) | state.bars]
            }
        end
    end
  end

  defp close(ctx, lane, bar, y) do
    c = x(ctx, lane) + (bar.depth - 1) * ctx.o.activation_offset
    w = ctx.o.activation_width / 2

    %{
      row: bar.row,
      lane: elem(ctx.lanes, lane).id,
      depth: bar.depth,
      x0: c - w,
      x1: c + w,
      y0: bar.y0,
      y1: y
    }
  end

  defp close_all(state, ctx, lane, y) do
    bars = for bar <- Map.get(state.stacks, lane, []), do: close(ctx, lane, bar, y)
    %{state | stacks: Map.delete(state.stacks, lane), bars: bars ++ state.bars}
  end

  # An event's horizontal extent joins the innermost open fragment's.
  defp extend(%{frags: []} = state, _lo, _hi), do: state

  defp extend(%{frags: [f | rest]} = state, lo, hi) do
    f = %{
      f
      | lo: if(f.lo, do: min(f.lo, lo), else: lo),
        hi: if(f.hi, do: max(f.hi, hi), else: hi)
    }

    %{state | frags: [f | rest]}
  end

  # -- the result -----------------------------------------------------------------------------

  defp finish(state, ctx) do
    o = ctx.o
    stop = state.cursor

    open_bars =
      state.stacks
      |> Enum.sort()
      |> Enum.flat_map(fn {lane, bars} -> Enum.map(bars, &close(ctx, lane, &1, state.last_y)) end)

    participants =
      for {p, lane} <- Enum.with_index(Tuple.to_list(ctx.lanes)) do
        xl = x(ctx, lane)
        hw = p.width / 2

        header =
          Map.get(
            state.headers,
            lane,
            {xl - hw, o.margin + ctx.top - p.height, xl + hw, o.margin + ctx.top}
          )

        destroyed = Map.get(state.destroyed, lane)

        footer =
          if o.mirror and destroyed == nil, do: {xl - hw, stop, xl + hw, stop + p.height}

        %{
          id: p.id,
          row: p.row,
          x: xl,
          header: header,
          footer: footer,
          lifeline: {elem(header, 3), destroyed || stop}
        }
      end

    messages = Enum.reverse(state.messages)
    activations = Enum.sort_by(state.bars ++ open_bars, &{&1.row, &1.depth})
    notes = Enum.reverse(state.notes)
    fragments = Enum.sort_by(state.fragments, & &1.index)
    destroys = Enum.reverse(state.destroys)

    xs =
      Enum.flat_map(participants, fn p -> [elem(p.header, 0), elem(p.header, 2)] end) ++
        Enum.flat_map(messages, fn m ->
          [m.x0, m.x1] ++ if(m.self, do: [m.x0 + o.self_width], else: [])
        end) ++
        Enum.flat_map(notes ++ fragments ++ activations, &[&1.x0, &1.x1])

    {lo, hi} = if xs == [], do: {o.margin, o.margin}, else: Enum.min_max(xs)
    dx = max(0, o.margin - lo)
    sx = fn x -> x + dx end
    box = fn {a, b, c, d} -> {sx.(a), b, sx.(c), d} end
    point = fn {a, b} -> {sx.(a), b} end
    span = fn r -> %{r | x0: sx.(r.x0), x1: sx.(r.x1)} end

    messages =
      Enum.map(messages, fn m ->
        m = %{span.(m) | label: m.label && point.(m.label)}
        m |> Map.put(:path, arrow(m, o)) |> Map.delete(:self)
      end)

    destroys =
      Enum.map(destroys, fn d ->
        x = sx.(d.x)
        h = o.activation_width / 2

        path =
          Layout.path([
            {:M, x - h, d.y - h},
            {:L, x + h, d.y + h},
            {:M, x - h, d.y + h},
            {:L, x + h, d.y - h}
          ])

        %{d | x: x} |> Map.put(:path, path)
      end)

    top = if o.mirror, do: ctx.top, else: 0

    %Result{
      participants:
        Enum.map(participants, fn p ->
          %{p | x: sx.(p.x), header: box.(p.header), footer: p.footer && box.(p.footer)}
        end),
      messages: messages,
      activations: Enum.map(activations, span),
      notes: Enum.map(notes, span),
      fragments: Enum.map(fragments, &%{span.(&1) | label: point.(&1.label)}),
      destroys: destroys,
      width: hi + dx + o.margin,
      height: stop + top + o.margin
    }
  end

  defp arrow(%{self: true, x0: x, y: y}, o),
    do: Layout.path([{:M, x, y}, {:H, x + o.self_width}, {:V, y + o.self_height}, {:H, x}])

  defp arrow(%{x0: x0, x1: x1, y: y}, _o), do: Layout.path([{:M, x0, y}, {:L, x1, y}])
end
