defmodule BezgelorWorld.Scripts.ProtogamesAcademy.SuperInvulnotron do
  @moduledoc """
  Super-Invulnotron (objective 4499; Creature2 68096 / 71209): the encounter block in
  `protogames-academy.json` (Smash and Pound, Blast, Kinetic Lance on veteran) plus the Super ProtoShield.
  Research: `docs/dungeons/protogames-academy.md`, `docs/research/2026-10-12-protogames-academy.md`.

  No walkthrough covers him; the client's spells name a shield (77001 Super ProtoShield, immune), three waves of
  "3 Bots" (79077 / 77136 / 77137), a tower signal (78985) and a pillar explosion (77139) that gives him a Moment
  of Opportunity (77002). How they fit together is ours (guess):

    * he is shielded (untouchable) from the pull; with the shield comes a wave of three Botherbots
      (68101) and an Energized Generator (68062) in the arena;
    * destroying the generator shatters the shield: the pillar's explosion gives him the Moment of
      Opportunity (10 s Vulnerability); 14 s later the shield and the next wave return.

  `Scripts.ProtogamesAcademy.Generator` tells him when the generator dies. Signals to the map script:
  `boss_engaged` / `boss_reset` / `boss_down` (the JSON's) and `shield_broken`.

  The safety net (designed, `docs/design/designed-values.md`): only the generator's death or its Pillar Explosion on
  him lifts the shield, so a generator that leaves any other way (a DespawnUnit, a spawn that never came) would leave
  him shielded until a wipe. While shielded he looks every `shield_watch_ms` (2 s) whether a generator of his wave
  still stands; once none does and the shield has been up `shield_safety_ms` (10 s), it breaks as if the generator
  had died. While a generator stands the shield holds, so waiting never ends it.
  """
  use BezgelorWorld.Script.Encounter

  require Logger

  alias BezgelorWorld.Script.{Context, Encounter}

  @moo 77_002
  @generators [68_062]
  @watch_ms 2_000
  @safety_ms 10_000

  @impl true
  def on_load(ctx), do: Encounter.chain(super(ctx), ctx, fn ctx -> {[], Map.merge(state(ctx), %{shield: false, wave: 0})} end)

  @impl true
  def on_enter_combat(target, ctx) do
    Encounter.chain(super(target, ctx), ctx, fn ctx ->
      {[{:timer, :wave, args(ctx).extra["first_ms"] || 3_000}], state(ctx)}
    end)
  end

  @impl true
  def on_timer(:wave, _data, ctx) do
    s = state(ctx)
    extra = args(ctx).extra

    cond do
      s.phase == nil or s.shield ->
        :ok

      true ->
        level = (Context.owner(ctx) || %{})[:level]
        opts = fn base -> base ++ if(level, do: [level: level], else: []) end

        {[
           {:set_flags, :self, %{invulnerable: true}},
           {:spawn, hd(@generators), {:around, :self, extra["generator_radius"] || 14.0}, opts.(tag: "generators", count: 1, faction: 1230)},
           {:spawn, bot(ctx), {:around, :self, 14.0}, opts.(tag: "bots", count: 3, faction: 1322, aggro: true)},
           {:timer, :shield_watch, watch_ms(ctx)}
         ], s |> Map.merge(%{shield: true, wave: s.wave + 1}) |> Map.put(:shielded_at, Context.now(ctx))}
    end
  end

  # The safety net: shielded, and no generator of his wave has stood for `shield_safety_ms`: the shield breaks.
  def on_timer(:shield_watch, _data, ctx) do
    s = state(ctx)
    up_ms = Context.now(ctx) - Map.get(s, :shielded_at, Context.now(ctx))

    cond do
      s.phase == nil or not s.shield ->
        :ok

      generator_standing?(ctx) or up_ms < (args(ctx).extra["shield_safety_ms"] || @safety_ms) ->
        [{:timer, :shield_watch, watch_ms(ctx)}]

      true ->
        Logger.warning("[Script] #{args(ctx).name}: no generator stands (wave #{s.wave}, shielded #{up_ms} ms): the safety net breaks the shield", zone_id: ctx.world_id)
        break_shield(s, ctx, "no generator")
    end
  end

  def on_timer(name, data, ctx), do: super(name, data, ctx)

  # The generator was destroyed: the shield shatters.
  @impl true
  def on_signal(:generator_down, _data, ctx) do
    s = state(ctx)

    if s.shield and s.phase != nil, do: break_shield(s, ctx, "generator down"), else: :ok
  end

  def on_signal(name, data, ctx), do: super(name, data, ctx)

  @impl true
  def on_evade(ctx), do: Encounter.chain(super(ctx), ctx, fn ctx -> {[{:despawn, {:spawned, "generators"}}, {:despawn, {:spawned, "bots"}}], %{state(ctx) | shield: false, wave: 0}} end)

  @impl true
  def on_death(killer, ctx), do: Encounter.chain(super(killer, ctx), ctx, fn ctx -> {[], %{state(ctx) | shield: false}} end)

  defp break_shield(s, ctx, cause) do
    Logger.info("[Script] #{args(ctx).name}: the shield breaks (#{cause}, wave #{s.wave})", zone_id: ctx.world_id)
    Bezgelor.Events.emit(:encounter_mechanic, %{character_id: nil, name: args(ctx).name, mechanic: "shield", outcome: "broken"})

    {[
       {:cancel_timer, :shield_watch},
       {:set_flags, :self, %{invulnerable: false}},
       {:cast, :self, @moo, :self},
       {:signal, :map, "shield_broken", %{"boss" => "super_invulnotron"}},
       {:timer, :wave, args(ctx).extra["cycle_ms"] || 14_000}
     ], %{s | shield: false}}
  end

  # A living generator of his wave (`spawned` keeps a unit's id until it despawns; a dead one does not count).
  defp generator_standing?(ctx) do
    Enum.any?(Context.spawned(ctx, "generators"), fn guid ->
      match?(%{alive?: true, creature_id: id} when id in @generators, Context.creature(ctx, guid))
    end)
  end

  defp watch_ms(ctx), do: args(ctx).extra["shield_watch_ms"] || @watch_ms

  defp bot(ctx), do: if(Encounter.difficulty(ctx) == "veteran", do: 71_213, else: 68_101)
end

defmodule BezgelorWorld.Scripts.ProtogamesAcademy.Generator do
  @moduledoc """
  An Energized Generator (68062), Super-Invulnotron's pillar: its destruction shatters his shield
  (`Scripts.ProtogamesAcademy.SuperInvulnotron`).

  So does its Pillar Explosion (76981): the Electrical Field (78985) proxies it only onto Super-Invulnotron
  (target prerequisite 36882, `Spell.Prerequisite`), and it removes his Super ProtoShield aura and despawns the
  pillar. The shield here is a script flag, so the explosion tells him too; without it the pillar would go and
  the shield stay until a wipe.

  The pillar is the players' (its faction 1230 is Beloved towards theirs and Reviled towards his, client
  Faction2Relationship 2404 / 2408): they cannot hurt it, so the way to break the shield is to bring him to it. Its
  field therefore pulses from the moment it stands, every 8 s from 2 s (the encounter data's cadence), whether it
  fights or not. The encounter data's own Electrical Field ran only in combat, and only his cleaves ever engaged it,
  for one tick each (production 3173/4, 2026-12-08: 73 engage/reset pairs, no field): designed.
  """
  use BezgelorWorld.Script, creature: 68_062

  @boss [68_096, 71_209]
  @pillar_explosion 76_981
  @electrical_field 78_985
  @first_pulse_ms 2_000
  @pulse_ms 8_000

  @impl true
  def on_load(_ctx), do: [{:timer, :pulse, @first_pulse_ms}]

  @impl true
  def on_timer(:pulse, _data, ctx) do
    case BezgelorWorld.Script.Context.owner(ctx) do
      %{alive?: true} -> [{:cast, :self, @electrical_field, :self}, {:timer, :pulse, @pulse_ms}]
      _ -> :ok
    end
  end

  def on_timer(_name, _data, _ctx), do: :ok

  @impl true
  def on_death(_killer, _ctx), do: generator_down()

  @impl true
  def on_spell_hit(@pillar_explosion, _hit, _ctx), do: generator_down()
  def on_spell_hit(_spell4_id, _hit, _ctx), do: :ok

  defp generator_down, do: for(id <- @boss, do: {:signal, {:creature_id, id}, :generator_down, nil})
end
