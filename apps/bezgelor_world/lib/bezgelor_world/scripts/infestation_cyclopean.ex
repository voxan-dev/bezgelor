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
      cannot be hurt and casts nothing until all three Spawnlings are dead (a community tester on retail); all
      timed from the cast's start, since the cast-completed hook came seconds late in a client test. The
      spell's own burrowed state (Spell4Effects type 60, 10 s) is all the client has to show it, so while they
      live the boss casts the spell again, unseen telegraphs, 8 s after each time (guess: the client keeps him
      down 10 s per cast).
    * **Splattering Slime** (Spell4 57008, cast 5.25 s): the slam (TelegraphDamage 8275, 10 m round the boss),
      then two jumps of 15 m (two ForcedMove rows, 900 ms each: derived) and at each landing Splattering Slime
      57129 (TelegraphDamage 8276, 8 m): three circles in a line (retail screenshot). On retail (a community tester) it all
      happens within the cast: a spin, a step a little less than the circle's radius towards its target, a spin,
      another step, a last spin. The steps go where the boss looks in the client, at its target (the server's own
      rotation stays the one it was given). The spell's Proxy row is the script's (`scripted_proxies`): the boss
      steps 7 m at 2.0 and 3.6 s, and an invisible unit casts 57129 at each landing at 3.5 and 5.25 s from the
      cast's start (designed). The encounter's leash is 200 m (designed): the jumps carried it past 70 m.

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
  # A community tester's account of retail: spin, a little less than a telegraph's radius forward, spin, forward
  # again, spin, all within the cast. The step (7 m, under the 8 m of TelegraphDamage 8276) and the times are designed
  # from that account: the slam's circle lasts 2 s (TelegraphDamage 8275, 0-2000 ms), each step takes the ForcedMove
  # rows' 900 ms, the second spin ends with the cast.
  @jump 7.0
  @jump_ms 900
  @first_step_ms 2_000
  @second_step_ms 3_600
  @landing_ms [3_500, 5_250]
  # Splattering Slime's cast and Divide and Conquer's (derived: Spell4 castTime).
  @divide_cast_ms 2_000
  @leash 200.0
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

  @doc "Splattering Slime's two landings: one and two steps (7 m) along `yaw` from where the boss stood."
  def slime_landings(position, yaw), do: for(k <- 1..2, do: forward(position, yaw, @jump * k))

  # Where the boss looks in the client: at its target (the client turns it, SetRotationFaceUnit, while the server's
  # own rotation stays the one it was last given); without one, that rotation.
  defp facing(ctx, %{position: p, rotation: {yaw, _, _}} = owner) do
    target = Map.get(owner, :target)
    seen = is_integer(target) && (Context.player(ctx, target) || Context.creature(ctx, target))

    case seen do
      %{position: at} when at != p -> BezgelorCore.Telegraph.angle_to(p, at)
      _ -> yaw / 1
    end
  end

  # (Spell.SupportEffects' forward: yaw 0 looks towards -z)
  defp forward({x, y, z}, yaw, distance), do: {x - :math.sin(yaw) * distance, y, z - :math.cos(yaw) * distance}

  @impl true
  def on_load(ctx) do
    Encounter.chain(super(ctx), ctx, fn ctx ->
      {[{:set_flags, :self, %{scripted_proxies: [@slime_landing]}}], Map.merge(state(ctx), %{divided: false, burrowed: false, slime_from: nil})}
    end)
  end

  # Splattering Slime moves the boss 30 m each time, and a run of them took it past the encounter's leash (70 m
  # from where the fight began): it reset, health and all (a client test). The room is the leash.
  @impl true
  def on_enter_combat(target, ctx) do
    Encounter.chain(super(target, ctx), ctx, fn _ctx -> [{:set_leash, :self, @leash}] end)
  end

  # -- Divide and Conquer at 25 % ---------------------------------------------------------------------------------

  @impl true
  def on_damaged(attacker, amount, ctx) do
    Encounter.chain(super(attacker, amount, ctx), ctx, fn ctx ->
      s = state(ctx)

      case Context.owner(ctx) do
        %{health_pct: pct, alive?: true} when pct <= @divide_at_pct ->
          if Map.get(s, :divided, false),
            do: :ok,
            else: {[{:cast, :self, @divide, :self}, {:timer, :burrow, @divide_cast_ms}], Map.put(s, :divided, true)}

        _ ->
          :ok
      end
    end)
  end

  # -- the rotation: nothing while it is in the ground; Splattering Slime remembers where it began --------------

  @impl true
  def on_timer({:ability, _index} = name, data, ctx) do
    s = state(ctx)

    if s.burrowed do
      [{:timer, name, @busy_retry_ms}]
    else
      actions = actions_of(super(name, data, ctx))

      if Enum.any?(actions, &match?({:cast, :self, @slime, _}, &1)) do
        case Context.owner(ctx) do
          %{position: p} = owner ->
            yaw = facing(ctx, owner)
            [l1, l2] = slime_landings(p, yaw)

            {actions ++
               [
                 {:timer, {:step, 1}, @first_step_ms, l1},
                 {:timer, {:step, 2}, @second_step_ms, l2},
                 {:timer, {:landing, 1}, Enum.at(@landing_ms, 0), l1},
                 {:timer, {:landing, 2}, Enum.at(@landing_ms, 1), l2}
               ],
             %{s | slime_from: {p, yaw}}}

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
           {:set_flags, :self, %{invulnerable: false, untargetable: false, stationary: false}},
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

  # A step forward between two spins: the boss goes to the next landing in the rows' 900 ms.
  def on_timer({:step, _k}, at, ctx) do
    case {state(ctx).burrowed, Context.owner(ctx)} do
      {false, %{position: p}} -> [{:move_to, :self, at, max(Context.distance(p, at) / (@jump_ms / 1000), 1.0)}]
      _ -> :ok
    end
  end

  def on_timer({:landing, k}, at, _ctx) do
    tag = {:slime_landing, k}

    [
      {:spawn, @invisible, at, %{tag: tag, count: 1, level: @level, faction: @hazard_faction}},
      {:set_flags, {:spawned, tag}, %{passive: true, stationary: true, invulnerable: true}},
      {:auto_attack, {:spawned, tag}, false},
      {:cast, {:spawned, tag}, @slime_landing, {:spawned, tag}},
      {:timer, {:landing_gone, k}, @landing_linger_ms}
    ]
  end

  def on_timer({:landing_gone, k}, _data, _ctx), do: [{:despawn, {:spawned, {:slime_landing, k}}}]


  # Divide and Conquer's cast is done (timed from its start: the cast-completed hook came seconds late in a client test).
  def on_timer(:burrow, _data, ctx) do
    s = state(ctx)

    if s.burrowed do
      :ok
    else
      Logger.info("[Script] Cyclopean Parasite: Divide and Conquer, three Spawnlings", zone_id: ctx.world_id)
      mechanic(ctx, "divide_and_conquer", "burrowed")

      spawns = for {{_off, ms}, k} <- Enum.with_index(@spawnling_offsets), do: {:timer, {:spawnling, k}, ms}

      # (not passive: a passive boss drops its threat and resets, health and all)
      {[
         {:despawn, {:spawned, :spawnlings}},
         {:set_flags, :self, %{invulnerable: true, untargetable: true, stationary: true}},
         {:auto_attack, :self, false}
       ] ++ spawns ++ [{:timer, :spawnlings_check, 2_000}, {:timer, :reburrow, @reburrow_ms}], %{s | burrowed: true}}
    end
  end

  def on_timer(name, data, ctx), do: super(name, data, ctx)

  # An interrupted cast lands nothing: Splattering Slime's landings are called off; Divide and Conquer comes again
  # with the next blow.
  @impl true
  def on_interrupted(spell4_ids, ctx) do
    s = state(ctx)

    cond do
      @slime in spell4_ids ->
        {[{:cancel_timer, {:landing, 1}}, {:cancel_timer, {:landing, 2}}, {:cancel_timer, {:step, 1}}, {:cancel_timer, {:step, 2}}],
         %{s | slime_from: nil}}

      @divide in spell4_ids and not s.burrowed ->
        {[{:cancel_timer, :burrow}], %{s | divided: false}}

      true ->
        :ok
    end
  end

  # -- the end of the fight ---------------------------------------------------------------------------------------

  @impl true
  def on_evade(ctx) do
    Encounter.chain(super(ctx), ctx, fn ctx ->
      {gone() ++ [{:set_flags, :self, %{invulnerable: false, untargetable: false, stationary: false}}, {:auto_attack, :self, true}],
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
