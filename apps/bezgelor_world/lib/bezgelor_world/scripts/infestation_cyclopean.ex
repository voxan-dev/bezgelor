defmodule BezgelorWorld.Scripts.InfestationCyclopean do
  @moduledoc """
  The Cyclopean Parasite (Creature2 26833, veteran 69019), Infestation's last boss: the encounter block in
  `infestation.json` (its abilities on the generic runner) plus the two spells that the runner cannot do alone.

    * **Divide and Conquer** (Spell4 57345, cast 2 s), once, when the boss's health reaches 25 % (a community
      tester on retail; the archived page lists no such spell, so it is not in the rotation): the boss goes into the ground and three Spawnlings
      (Creature2 53325) come out of the spell's three telegraphs (TelegraphDamage 8362-8364: 6 m ahead, 6 m to
      either side; they end 2.8, 3.05 and 3.3 s after the cast begins, so the Spawnlings come 0.8, 1.05 and
      1.3 s after it is done: derived). The spell's SummonCreature rows are the engine's, but a creature with a
      script of its own leaves its summons to that script, so they never came. The boss stays in the ground,
      cannot be hurt and casts nothing until all three Spawnlings are dead (a community tester on retail). The
      spell's own burrowed state (Spell4Effects type 60, 10 s) is all the client has to show it, so while they
      live the boss casts the spell again, unseen telegraphs, 8 s after each time (guess: the client keeps him
      down 10 s per cast).
    * **Splattering Slime** (Spell4 57008, cast 5.25 s): the slam (TelegraphDamage 8275, 10 m round the boss),
      then two jumps of 15 m (two ForcedMove rows, 900 ms each: derived) and at each landing Splattering Slime
      57129 (TelegraphDamage 8276, 8 m). Retail draws three circles in a line (retail screenshot); the jumps go
      backwards from the way the boss faces (the screenshot; the server reads ForcedMove kind 4 that way). The
      spell's Proxy row would cast 57129 once, where the jumps begin, and a player in the slam's circle took the
      landings' hits there (a community tester): the row is the script's (`scripted_proxies`), and an invisible
      unit casts 57129 at each landing, 0.9 and 1.8 s after the slam (derived from the rows' 900 ms). After the
      second landing the boss is put there.

  Script state: `divided` (Divide and Conquer was cast this fight), `burrowed` (the Spawnlings live), `slime_from`
  (where the boss stood and faced when it began Splattering Slime).
  """
  use BezgelorWorld.Script.Encounter

  require Logger

  alias BezgelorWorld.Script.{Context, Encounter}

  @divide 57_345
  @spawnling 53_325
  # TelegraphDamage 8362-8364: {x offset, z offset} (z ahead of the caster) and the end of each telegraph after the
  # cast begins (derived), less the 2 s cast.
  @spawnling_offsets [{{0.0, 6.0}, 800}, {{6.0, 0.0}, 1_050}, {{-6.0, 0.0}, 1_300}]
  @reburrow_ms 8_000
  @check_ms 1_000
  @busy_retry_ms 1_000
  @divide_at_pct 25.0

  @slime 57_008
  @slime_landing 57_129
  @jump 15.0
  @jump_ms 900
  # The invisible unit that lands 57129, as the boss's Burrowing Assault does (Creature2 56572).
  @invisible 56_572
  @hazard_faction 691
  @level 21
  @landing_linger_ms 3_500

  @doc """
  Where the Spawnlings come out: the telegraphs' offsets from the boss's position and yaw, as the client places
  them (`BezgelorCore.Telegraph`: a z offset is ahead of the caster, an x offset to its side).
  """
  def spawnling_places(position, yaw) do
    for {{x_off, z_off}, _ms} <- @spawnling_offsets do
      td = %{xPositionOffset: x_off, yPositionOffset: 0.0, zPositionOffset: z_off}
      BezgelorCore.Telegraph.new(td, position, yaw).position
    end
  end

  @doc "Splattering Slime's two landings: 15 and 30 m behind where the boss stood, the way it faced."
  def slime_landings(position, yaw), do: for(k <- 1..2, do: forward(position, yaw, -@jump * k))

  # (Spell.SupportEffects' forward: yaw 0 looks towards -z)
  defp forward({x, y, z}, yaw, distance), do: {x - :math.sin(yaw) * distance, y, z - :math.cos(yaw) * distance}

  @impl true
  def on_load(ctx) do
    Encounter.chain(super(ctx), ctx, fn ctx ->
      {[{:set_flags, :self, %{scripted_proxies: [@slime_landing]}}], Map.merge(state(ctx), %{divided: false, burrowed: false, slime_from: nil})}
    end)
  end

  # -- Divide and Conquer at 25 % ---------------------------------------------------------------------------------

  @impl true
  def on_damaged(attacker, amount, ctx) do
    Encounter.chain(super(attacker, amount, ctx), ctx, fn ctx ->
      s = state(ctx)

      case Context.owner(ctx) do
        %{health_pct: pct, alive?: true} when pct <= @divide_at_pct ->
          if Map.get(s, :divided, false), do: :ok, else: {[{:cast, :self, @divide, :self}], Map.put(s, :divided, true)}

        _ ->
          :ok
      end
    end)
  end

  # -- the rotation: nothing while it is in the ground; Splattering Slime remembers where it began --------------

  @impl true
  def on_timer({:ability, index} = name, data, ctx) do
    s = state(ctx)

    if s.burrowed do
      [{:timer, name, @busy_retry_ms}]
    else
      actions = actions_of(super(name, data, ctx))

      if Enum.any?(actions, &match?({:cast, :self, @slime, _}, &1)) do
        case Context.owner(ctx) do
          %{position: p, rotation: {yaw, _, _}} -> {actions, %{s | slime_from: {p, yaw}}}
          _ -> actions
        end
      else
        actions
      end
    end
  end

  # -- Divide and Conquer -----------------------------------------------------------------------------------------

  def on_timer({:spawnling, k}, _data, ctx) do
    s = state(ctx)

    case {s.burrowed, Context.owner(ctx)} do
      {true, %{position: p, rotation: {yaw, _, _}}} ->
        at = Enum.at(spawnling_places(p, yaw), k)
        [{:spawn, @spawnling, at, %{tag: :spawnlings, level: @level, aggro: true}}]

      _ ->
        :ok
    end
  end

  def on_timer(:spawnlings_check, _data, ctx) do
    s = state(ctx)

    cond do
      not s.burrowed ->
        :ok

      spawnlings_alive(ctx) == 0 and Context.spawned(ctx, :spawnlings) != [] ->
        Logger.info("[Script] Cyclopean Parasite: the Spawnlings are dead, it comes up", zone_id: ctx.world_id)
        mechanic(ctx, "divide_and_conquer", "spawnlings_dead")

        {[
           {:cancel_timer, :reburrow},
           {:set_flags, :self, %{invulnerable: false, untargetable: false, passive: false, stationary: false}},
           {:auto_attack, :self, true}
         ], %{s | burrowed: false}}

      true ->
        [{:timer, :spawnlings_check, @check_ms}]
    end
  end

  # Still Spawnlings: the boss stays in the ground (the client shows the burrowed state 10 s a cast).
  def on_timer(:reburrow, _data, ctx) do
    if state(ctx).burrowed,
      do: [{:cast, :self, @divide, :self, draw_telegraphs: false}, {:timer, :reburrow, @reburrow_ms + 2_000}],
      else: :ok
  end

  # -- Splattering Slime ------------------------------------------------------------------------------------------

  def on_timer({:landing, k}, at, ctx) do
    tag = {:slime_landing, k}

    [
      {:spawn, @invisible, at, %{tag: tag, count: 1, level: @level, faction: @hazard_faction}},
      {:set_flags, {:spawned, tag}, %{passive: true, stationary: true, invulnerable: true}},
      {:auto_attack, {:spawned, tag}, false},
      {:cast, {:spawned, tag}, @slime_landing, {:spawned, tag}},
      {:timer, {:landing_gone, k}, @landing_linger_ms}
    ] ++ if(k == 2 and state(ctx).burrowed == false, do: [{:move_to, :self, at, 90.0}], else: [])
  end

  def on_timer({:landing_gone, k}, _data, _ctx), do: [{:despawn, {:spawned, {:slime_landing, k}}}]

  def on_timer(name, data, ctx), do: super(name, data, ctx)

  @impl true
  def on_cast_completed(@divide, _hit, ctx) do
    s = state(ctx)

    if s.burrowed do
      # (the boss keeping itself in the ground)
      :ok
    else
      Logger.info("[Script] Cyclopean Parasite: Divide and Conquer, three Spawnlings", zone_id: ctx.world_id)
      mechanic(ctx, "divide_and_conquer", "burrowed")

      spawns = for {{_off, ms}, k} <- Enum.with_index(@spawnling_offsets), do: {:timer, {:spawnling, k}, ms}

      {[
         {:despawn, {:spawned, :spawnlings}},
         {:set_flags, :self, %{invulnerable: true, untargetable: true, passive: true, stationary: true}},
         {:auto_attack, :self, false}
       ] ++ spawns ++ [{:timer, :spawnlings_check, 2_000}, {:timer, :reburrow, @reburrow_ms}], %{s | burrowed: true}}
    end
  end

  def on_cast_completed(@slime, _hit, ctx) do
    s = state(ctx)

    from =
      s.slime_from ||
        case Context.owner(ctx) do
          %{position: p, rotation: {yaw, _, _}} -> {p, yaw}
          _ -> nil
        end

    case from do
      {p, yaw} ->
        [l1, l2] = slime_landings(p, yaw)
        {[{:timer, {:landing, 1}, @jump_ms, l1}, {:timer, {:landing, 2}, 2 * @jump_ms, l2}], %{s | slime_from: nil}}

      nil ->
        :ok
    end
  end

  def on_cast_completed(_spell, _hit, _ctx), do: :ok

  # -- the end of the fight ---------------------------------------------------------------------------------------

  @impl true
  def on_evade(ctx) do
    Encounter.chain(super(ctx), ctx, fn ctx ->
      {gone() ++ [{:set_flags, :self, %{invulnerable: false, untargetable: false, passive: false, stationary: false}}, {:auto_attack, :self, true}],
       Map.merge(state(ctx), %{divided: false, burrowed: false, slime_from: nil})}
    end)
  end

  @impl true
  def on_death(killer, ctx) do
    Encounter.chain(super(killer, ctx), ctx, fn ctx -> {gone(), Map.merge(state(ctx), %{burrowed: false, slime_from: nil})} end)
  end

  defp gone, do: [{:despawn, {:spawned, :spawnlings}}, {:despawn, {:spawned, {:slime_landing, 1}}}, {:despawn, {:spawned, {:slime_landing, 2}}}]

  defp spawnlings_alive(ctx), do: Context.spawned(ctx, :spawnlings) |> Enum.count(&match?(%{alive?: true}, Context.creature(ctx, &1)))

  defp actions_of({actions, _state}) when is_list(actions), do: actions
  defp actions_of(actions) when is_list(actions), do: actions
  defp actions_of(_), do: []

  defp mechanic(ctx, mechanic, outcome) do
    {_, instance_id} = Context.zone(ctx)

    Bezgelor.Events.emit(:encounter_mechanic, %{
      character_id: nil,
      name: "Cyclopean Parasite",
      mechanic: mechanic,
      outcome: outcome,
      world_id: ctx.world_id,
      instance_id: instance_id
    })
  end
end
