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
      timed from the cast's start, since the cast-completed hook came seconds late in a client test. It is cast
      once: casting it again to keep the boss down showed its telegraphs again (a client test).
    * **Splattering Slime** (Spell4 57008, cast 5.25 s): the slam (TelegraphDamage 8275, 10 m round the boss,
      its damage row in phases 1-9), and Splattering Slime 57129 (TelegraphDamage 8276, 8 m) three times: three
      circles in a line (retail screenshot). On retail (a community tester) it all happens within the cast: a spin,
      a step towards the target a little shorter than the circle's radius, a spin, another step, a last spin. The
      spell is multiphase (SpellPhase: phases at 2000 ms, then 375 ms apart, the last 250 ms; the spin's visual
      27350 and the Proxy row are in phases 1, 4 and 7: derived). Its own ForcedMove rows (kind 5 in phases 1 and
      7, kind 4 in phase 4) took the boss 15 m back on the server, so the circles came behind it (a client test):
      they move nothing on the server now (`scripted_moves`; the kind 5 rows are still listed for the client). The
      script turns the boss to its target as the cast begins, lets an invisible unit cast 57129 where the boss
      stands in phases 1, 4 and 7, and after the first two steps it 7 m towards the target in the rows' 900 ms
      (designed from that account). The encounter's leash is 200 m (designed): the jumps carried it past 70 m.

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
  @check_ms 1_000
  @busy_retry_ms 1_000
  @divide_at_pct 25.0

  @slime 57_008
  @slime_landing 57_129
  # The spins are the spell's phases 1, 4 and 7 (SpellPhase of 57008: 2000, 3125 and 4250 ms; the spin's visual 27350
  # and the Proxy row are in those phases: derived). The slime lands where the boss stands then; after the first two
  # it steps 7 m (under the 8 m of TelegraphDamage 8276, so the circles overlap: a community tester on retail) in
  # the ForcedMove rows' 900 ms (dataBits03: derived).
  @step 7.0
  @step_ms 900
  @landing_ms [2_000, 3_125, 4_250]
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

  @doc "Splattering Slime's three landings: where the boss stands, one and two steps (7 m) along `yaw`."
  def slime_landings(position, yaw), do: for(k <- 0..2, do: forward(position, yaw, @step * k))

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
      {[{:set_flags, :self, %{scripted_proxies: [@slime_landing], scripted_moves: [@slime]}}], Map.merge(state(ctx), %{divided: false, burrowed: false, slime_from: nil})}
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
            landings = slime_landings(p, yaw)

            timers =
              for {{at, ms}, k} <- Enum.with_index(Enum.zip(landings, @landing_ms), 1),
                  do: {:timer, {:landing, k}, ms, {at, Enum.at(landings, k)}}

            {[{:face, :self, Enum.at(landings, 1)} | actions] ++ timers, %{s | slime_from: {p, yaw}}}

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
           {:set_flags, :self, %{invulnerable: false, untargetable: false, stationary: false}},
           {:auto_attack, :self, true}
         ], %{s | burrowed: false}}

      true ->
        [{:timer, :spawnlings_check, @check_ms}]
    end
  end

  # -- Splattering Slime ------------------------------------------------------------------------------------------

  # A spin of phases 1, 4 and 7: the slime lands at the boss's planned place, height from where it stands; then it
  # steps to the next one (none after the last).
  def on_timer({:landing, k}, {{x, _y, z}, next}, ctx) do
    tag = {:slime_landing, k}

    case Context.owner(ctx) do
      %{position: {_, y, _}, alive?: true} ->
        [
          {:spawn, @invisible, {x, y, z}, %{tag: tag, count: 1, level: @level, faction: @hazard_faction}},
          {:set_flags, {:spawned, tag}, %{passive: true, stationary: true, invulnerable: true}},
          {:auto_attack, {:spawned, tag}, false},
          {:cast, {:spawned, tag}, @slime_landing, {:spawned, tag}},
          {:timer, {:landing_gone, k}, @landing_linger_ms}
        ] ++ step(next, y)

      _ ->
        :ok
    end
  end

  def on_timer({:landing_gone, k}, _data, _ctx), do: [{:despawn, {:spawned, {:slime_landing, k}}}]

  defp step(nil, _y), do: []
  defp step({x, _, z}, y), do: [{:move_to, :self, {x, y, z}, @step / (@step_ms / 1000)}]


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
       ] ++ spawns ++ [{:timer, :spawnlings_check, 2_000}], %{s | burrowed: true}}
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
        {[{:cancel_timer, {:landing, 1}}, {:cancel_timer, {:landing, 2}}, {:cancel_timer, {:landing, 3}}],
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

  defp gone, do: [{:despawn, {:spawned, :spawnlings}}, {:despawn, {:spawned, {:slime_landing, 1}}}, {:despawn, {:spawned, {:slime_landing, 2}}}, {:despawn, {:spawned, {:slime_landing, 3}}}]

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
