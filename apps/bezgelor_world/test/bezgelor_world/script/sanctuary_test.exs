defmodule BezgelorWorld.Script.SanctuaryTest.Spawner do
  @moduledoc false
  use BezgelorWorld.Script

  @impl true
  def on_signal(:spawn, {creature_id, position, level}, _ctx),
    do: [{:spawn, creature_id, position, tag: :boss, level: level, faction: 978}]

  def on_signal(:holder, {position, entry}, _ctx),
    do: [{:spawn, 28_459, position, tag: :holder, quest_checklist_idx: entry}]

  def on_signal(:hurt, {amount, source}, _ctx), do: [{:hurt, :players, amount, source}]
  def on_signal(_name, _data, _ctx), do: :ok
end

defmodule BezgelorWorld.Script.SanctuaryTest do
  @moduledoc """
  The Sanctuary of the Swordmaiden to Level 2: the data (every boss, miniboss, trash kit,
  objective and medal rule), the encounter scripts run in a real zone with the client oracle on
  every packet (`BezgelorWorld.ScriptCase`), the dungeon's map script (relics, the Spiritual
  Revival, challenges, timer bonus) and the public event's medal rule. The data's timers are
  shortened where a test would wait for them; spells, targets, phases and thresholds are the
  JSON's.
  """
  use BezgelorWorld.ScriptCase, async: false

  alias BezgelorData.Instances
  alias BezgelorProtocol.PacketWriter
  alias BezgelorWorld.PublicEvent
  alias BezgelorWorld.PublicEvent.Definitions
  alias BezgelorWorld.Quest.{MemoryStore, QuestLog, Relations, UnservedDailies}
  alias BezgelorWorld.Script.{Encounter, HeldHazards, Registry}
  alias BezgelorWorld.Script.SanctuaryTest.Spawner
  alias BezgelorWorld.Scripts.SanctuaryOfTheSwordmaiden, as: Dungeon
  alias BezgelorWorld.Zone.{Creatures, Scripts}

  @shallaos 28_600
  @shallaos_vet 28_599
  @ondu 28_721
  @ondu_vet 28_720
  @skash 28_727
  @rayna 28_733
  @rayna_vet 28_732
  @selene 28_735
  @selene_vet 28_736
  @sturdy 100_000_000
  # The character who holds a quest about the dungeon.
  @holder 7_704

  defp doc, do: Instances.for_world(1271)
  defp script_of(e), do: get_in(e, ["script", "encounter"])
  defp labelled?(label), do: label in ["derived", "reference", "guess"]

  # -- the data ------------------------------------------------------------------------------------

  describe "the data" do
    test "the five bosses, seven minibosses and every trash kit have a labelled encounter script, bound to both difficulties" do
      ids = Enum.map(doc()["encounters"], & &1["id"])
      assert ids == ~w(shallaos ondu skash rayna selene torian khalee dareia moldjaw guardian demon ravager)

      for e <- doc()["encounters"] ++ doc()["trash"] do
        assert labelled?(e["script"]["provenance"]), "#{e["id"]} label"
        assert is_binary(e["script"]["basis"]) and e["script"]["basis"] != ""
        assert is_map(script_of(e)), "#{e["id"]} has no script"

        for id <- Map.values(e["creature_id"]) do
          assert [{module, %{creature_id: ^id}}] = Registry.lookup(:creature, id), "creature #{id} unbound"
          assert module == (e["script"]["module"] && Module.concat(BezgelorWorld.Scripts, e["script"]["module"])) || module == Encounter
        end
      end
    end

    test "every phase and ability carries a label and a basis; phase and ability names agree" do
      for e <- doc()["encounters"] ++ doc()["trash"], enc = script_of(e) do
        ids = Enum.map(enc["phases"], & &1["id"])

        for p <- enc["phases"], do: assert(labelled?(p["provenance"]) and is_binary(p["basis"]), "#{e["id"]} phase #{p["id"]}")

        for a <- enc["abilities"] do
          assert labelled?(a["provenance"]) and is_binary(a["basis"]), "#{e["id"]} ability #{a["name"]}"
          for t <- List.wrap(if is_map(a["target"]), do: Map.values(a["target"]), else: a["target"]),
              do: assert(t in ["target", "self", "random_player", "random_other", "nearest", "farthest", "all_players"])
          for ph <- a["phases"] || [], do: assert(ph in ids, "#{e["id"]} #{a["name"]} names phase #{inspect(ph)}")
        end
      end
    end

    test "the spells the scripts cast exist and belong to the encounter" do
      belong = %{
        "shallaos" => ~r/Shallaos/,
        "ondu" => ~r/e480 - /,
        "skash" => ~r/e483 - /,
        "rayna" => ~r/e486 - /,
        "selene" => ~r/e492 - /
      }

      for e <- Enum.take(doc()["encounters"], 5), a <- script_of(e)["abilities"], spell <- spells_of(a["spell4_id"]), spell != nil do
        assert {:ok, row} = BezgelorData.Store.get(:spells, spell), "spell #{spell}"
        assert row.description =~ belong[e["id"]], "#{e["id"]} #{a["name"]}: #{row.description}"
      end

      for e <- Enum.drop(doc()["encounters"], 5) ++ doc()["trash"], a <- script_of(e)["abilities"], spell <- spells_of(a["spell4_id"]) do
        assert {:ok, row} = BezgelorData.Store.get(:spells, spell), "spell #{spell}"
        assert row.description =~ ~r/Trash|Miniboss|e483|e492/, "#{e["id"]} #{a["name"]}: #{row.description}"
      end

      for spell <- [34_235, 34_236, 42_008, 42_051, 42_063, 42_064, 42_378, 42_379, 80_195, 80_196, 43_486, 70_253, 43_327] do
        assert {:ok, _} = BezgelorData.Store.get(:spells, spell), "auto-attack #{spell}"
      end
    end

    test "hazard creatures, spawned creatures, adds and every spawn exist in the client data" do
      for e <- doc()["encounters"] ++ doc()["trash"], enc = script_of(e) do
        for a <- enc["abilities"], hz = a["hazard"], id <- Map.values(creature_map(hz["creature"])), do: assert({:ok, _} = BezgelorData.Store.get_creature_full(id))

        for id <- spawned_ids(enc) do
          assert {:ok, _} = BezgelorData.Store.get_creature_full(id), "#{e["id"]} spawns #{id}"
        end
      end

      for s <- doc()["spawns"], id <- Map.values(creature_map(s["creature_id"])), id != nil do
        assert {:ok, _} = BezgelorData.Store.get_creature_full(id), "spawn #{s["id"]} creature #{id}"
        assert is_binary(s["basis"]) and s["provenance"] in ["derived", "reference", "guess"], "spawn #{s["id"]}"
      end
    end

    test "difficulty maps resolve per creature: tuning, interrupt armor, the Ondu and Selene veteran extras" do
      assert spec_for(@shallaos).interrupt_armor == 3 and spec_for(@shallaos_vet).interrupt_armor == 3
      assert spec_for(@selene).interrupt_armor == 2 and spec_for(@selene_vet).interrupt_armor == 3
      assert spec_for(@selene).moo_spell == 42_494

      assert Enum.find(spec_for(@ondu).abilities, &(&1.name == "Plague Smash")).spell4_id == 42_420
      assert Enum.find(spec_for(@ondu_vet).abilities, &(&1.name == "Plague Smash")).spell4_id == 63_384
      assert Enum.find(spec_for(@ondu_vet).abilities, &(&1.name == "Plague Splatter")).hazard.creature == 56_862
      assert spec_for(@ondu).interrupt_armor == 2 and spec_for(@ondu_vet).interrupt_armor == 3
      assert "Life Weave" in names(spec_for(@ondu_vet)) and "Life Weave" not in names(spec_for(@ondu))

      # Selene: normal has one Effigy fewer
      {:spawn, 41_238, points, _} = effigy_spawn(spec_for(@selene))
      {:spawn, 56_936, vet_points, _} = effigy_spawn(spec_for(@selene_vet))
      assert length(points) == 2 and length(vet_points) == 3
      assert Enum.find(spec_for(@selene).abilities, &(&1.name == "Nightmare Ripple")).every_ms == 26_000
      assert Enum.find(spec_for(@selene_vet).abilities, &(&1.name == "Nightmare Ripple")).every_ms == 20_000

      assert spec_for(@shallaos).enrage.after_ms == 900_000 and spec_for(@shallaos_vet).enrage.after_ms == 600_000
      enraged = 1.5 * held()
      assert [{:set_damage_scale, :self, ^enraged}] = Enum.filter(spec_for(@shallaos).enrage.actions, &match?({:set_damage_scale, _, _}, &1))
      assert [{:set_damage_scale, :self, 1.5}] = Enum.filter(spec_for(@shallaos_vet).enrage.actions, &match?({:set_damage_scale, _, _}, &1))
    end

    test "tuning: health from the creature formula (final build), the retail damage scale (#169), lower while the place is held" do
      scale = held()

      for {normal, veteran, n_health, vet_health} <- [{@shallaos, @shallaos_vet, 527_747, 771_519}, {@ondu, @ondu_vet, 1_097_747, 2_776_409},
                                                      {@rayna, @rayna_vet, 536_907, 1_516_409}, {@selene, @selene_vet, 468_037, 999_659},
                                                      {29_198, 29_199, 407_113, 1_043_204}] do
        assert %{"normal" => %{health: nil, damage_scale: ^scale}} = spec_for(normal).tuning
        assert spec_for(veteran).tuning == spec_for(normal).tuning
        assert BezgelorWorld.CreatureProperties.max_health(normal, 40) == n_health
        assert BezgelorWorld.CreatureProperties.max_health(veteran, 50) == vet_health
      end

      # trash: no health override, the same retail damage scale
      assert %{"normal" => %{health: nil, damage_scale: ^scale}} = spec_for(29_266).tuning
    end

    test "every optional objective of the event can reach its count with the creatures the instance spawns" do
      spawns = Instances.spawns(doc(), :normal)
      credit = Definitions.get(166).credit
      objectives = BezgelorData.PublicEvents.template(166).objectives |> Map.new(&{&1.id, &1})

      count = fn ids -> Enum.count(spawns, &(&1.creature_id in ids)) end

      for id <- [493, 494, 495, 496, 499, 500, 501, 503, 504, 505, 629, 630, 639, 641, 1366] do
        o = objectives[id]
        kill = get_in(credit, [id, :kill]) || []
        tg = if o.object_id && o.object_id > 0, do: BezgelorData.Paths.target_group_creatures(o.object_id), else: []
        ids = Enum.uniq(kill ++ tg)
        assert count.(ids) >= o.count, "objective #{id} needs #{o.count}, the instance spawns #{count.(ids)} of #{inspect(ids)}"
      end

      # objective 497 (Soul Spores on Gorgers) is a script count of 3
      assert count.([70_947]) == 3 and count.([43_138]) == 3
      # the relics come from the four relic-carrying bosses (481 needs 3), the four holders stand in the hub (482 needs 3)
      assert count.([28_459]) == 4
      # the air orbs over the hub's gaps
      assert count.([43_514]) == 28
    end

    test "Level 1: entrance portal, exit portal, start, no lockout, bosses in group-boss loot tier, Selene arrives with the ritual" do
      kinds = Enum.map(doc()["entrances"], & &1["kind"])
      assert "start" in kinds and "open_world_portal" in kinds and "exit_portal" in kinds
      assert doc()["lockout"]["period"] == "none"
      assert {:ok, %{direction: :enter, world_id: 1271}} = BezgelorWorld.Instances.portal(52_411)
      assert {:ok, %{direction: :exit}} = BezgelorWorld.Instances.portal(41_148)

      for id <- [28_600, 28_721, 28_727, 28_733, 28_735] do
        profile = BezgelorWorld.Loot.Profile.for_creature(id, 40)
        assert %{tier: :group_boss} = profile, "creature #{id}"
        # (their Creature2 rows name no model: a ranked creature is a humanoid for loot, designed)
        assert BezgelorWorld.Loot.Profile.lootable?(profile), "creature #{id} drops nothing"
      end

      assert BezgelorWorld.Loot.Profile.lootable?(BezgelorWorld.Loot.Profile.for_creature(29_266, 40))
      refute BezgelorWorld.Loot.Profile.lootable?(BezgelorWorld.Loot.Profile.for_creature(28_459, 40)), "an object drops nothing"

      assert Enum.find(doc()["spawns"], &(&1["id"] == "ssm-selene"))["phase"] == 1
      assert Instances.phase_spawns(doc(), :normal, 1) |> Enum.map(& &1.creature_id) == [@selene]
      assert Instances.phase_spawns(doc(), :veteran, 1) |> Enum.map(& &1.creature_id) == [@selene_vet]
    end

    test "each wing is a phase of its own: its boss, its three minibosses and its trash; the rest stands in every run" do
      encounters = fn phase -> Instances.phase_spawns(doc(), :normal, phase) |> Enum.map(& &1.encounter) |> Enum.reject(&is_nil/1) |> Enum.sort() end
      assert encounters.(0) == ~w(guardian ondu shallaos)
      assert encounters.(2) == ~w(khalee ravager skash torian)
      assert encounters.(3) == ~w(dareia demon moldjaw rayna)

      # the wings lie on the two sides of the hub
      assert Enum.all?(Instances.phase_spawns(doc(), :normal, 2), &(elem(&1.position, 0) < 4050.0))
      assert Enum.all?(Instances.phase_spawns(doc(), :normal, 3), &(elem(&1.position, 0) > 4400.0))
    end

    test "the Temple's groups are those of the recordings after free-to-play: each with its leader, nobody on the short way past the Demon" do
      temple = Enum.filter(doc()["spawns"], &String.starts_with?(&1["id"], "ssm-temple-"))
      packs = temple |> Enum.filter(& &1["pack"]) |> Enum.group_by(& &1["pack"], &String.replace(&1["name"], "Corrupted ", ""))

      for id <- [1, 10, 22], do: assert(Enum.sort(packs["ssm-temple-#{id}"]) == ["Deathbringer", "Predator", "Predator"])

      for id <- [3, 4, 16, 17, 19, 20, 21, 26] do
        assert Enum.sort(packs["ssm-temple-#{id}"]) == ["Deathsting Hive Defender" | List.duplicate("Deathsting Swarmer", 3)]
      end

      # where only the archive's sightings from before it have creatures
      for {x, z} <- [{4840, -3209}, {4905, -3197}, {4951, -3186}, {4818, -3322}], %{"position" => [sx, _, sz]} <- temple do
        assert :math.sqrt((sx - x) ** 2 + (sz - z) ** 2) > 30.0
      end
    end

    test "the group starts at the south end of the Approach, an exit portal behind it, and looks north to Shallaos" do
      start = Instances.start(doc())
      assert start.position == {4259.66, -840.48, -4245.1}
      # a unit's forward is (-sin yaw, -cos yaw)
      assert -:math.cos(start.yaw) > 0.9
      assert {:ok, %{direction: :exit}} = BezgelorWorld.Instances.portal(52_412)
      portal = Enum.find(Instances.spawns(doc(), :normal), &(&1.creature_id == 52_412))
      assert BezgelorWorld.Script.Context.distance(portal.position, start.position) < 30.0
    end
  end

  defp spells_of(%{} = by), do: Map.values(by)
  defp spells_of(nil), do: []
  defp spells_of(id), do: [id]

  defp creature_map(%{} = ids), do: ids
  defp creature_map(id), do: %{"normal" => id}

  defp walk(enc) do
    (enc["on_aggro"] || []) ++
      (enc["on_death"] || []) ++ (enc["on_reset"] || []) ++ Enum.flat_map(enc["phases"], &(&1["on_enter"] || []))
  end

  # every creature id a block spawns, anywhere in it (also under difficulty maps)
  defp spawned_ids(%{} = map) do
    own =
      case map["spawn"] do
        id when is_integer(id) -> [id]
        %{} = ids -> ids |> Map.values() |> Enum.filter(&is_integer/1)
        _ -> []
      end

    own ++ Enum.flat_map(Map.values(map), &spawned_ids/1)
  end

  defp spawned_ids(list) when is_list(list), do: Enum.flat_map(list, &spawned_ids/1)
  defp spawned_ids(_), do: []

  defp names(spec), do: Enum.map(spec.abilities, & &1.name)

  # What the place is held at, 1.0 once it is off the list (`Script.HeldHazards`).
  defp held, do: HeldHazards.place(1271, "normal")

  defp spec_for(creature_id) do
    [{_module, spec}] = Registry.lookup(:creature, creature_id)
    spec
  end

  defp effigy_spawn(spec) do
    spec.phases
    |> Enum.find(&(&1.id == "e1"))
    |> Map.fetch!(:on_enter)
    |> Enum.find(&match?({:spawn, _, _, _}, &1))
  end

  # -- the medals --------------------------------------------------------------------------------

  describe "the event's medals (points, like the other dungeons)" do
    defp event(statuses) do
      {e, _} = PublicEvent.new(BezgelorData.PublicEvents.template(166), Definitions.get(166), 0)

      objectives =
        Enum.reduce(statuses, e.objectives, fn {id, status}, acc -> Map.update!(acc, id, &%{&1 | status: status}) end)

      %{e | objectives: objectives}
    end

    # what a Moldwood run offers (a temple run is worth the same)
    @bosses [479, 483, 480, 492]
    @optional [493, 505, 639, 641, 494, 629, 501]
    @normal [1504, 2212]
    @veteran [1504, 2212, 2383, 2384, 2385, 2387]

    defp done(ids), do: for(id <- ids, do: {id, :succeeded})
    defp points(ids), do: PublicEvent.medal_points(event(done(ids)))
    defp medal(ids), do: PublicEvent.medal_tier(event(done(ids)), 0)

    test "a run offers 6500 points on normal, 7700 on veteran; in time is bronze, four optionals silver, nearly everything gold" do
      assert Definitions.get(166).thresholds == [3800, 5000, 6200]
      assert points(@bosses ++ @optional ++ [3204 | @normal]) == 6500
      assert points(@bosses ++ @optional ++ [3204, 1506 | @veteran]) == 7700

      assert medal(@bosses) == 0
      assert medal(@bosses ++ [3204]) == 1
      assert medal(@bosses ++ [3204] ++ Enum.take(@optional, 3)) == 1
      assert medal(@bosses ++ [3204] ++ Enum.take(@optional, 4)) == 2
      assert medal(@bosses ++ [3204] ++ @optional) == 2
      assert medal(@bosses ++ [3204] ++ @optional ++ [2212]) == 3
      # too late for the bonus: everything else is still bronze
      assert medal(@bosses ++ @optional ++ @normal) == 1
    end

    test "the definition: the steps every run has, what no recorded tracker showed is left out, the Revival's own event" do
      d = Definitions.get(166)
      assert d.medal == :points
      assert d.sequence == [[479], [481], [482], [655], [662], [492]]
      assert d.omit == [502, 627, 628, 2211, 5346]
      assert Definitions.get(145).medal == :points and Definitions.get(161).medal == :points
      assert Definitions.get(202).sequence == [[678], [677]]
    end
  end

  # -- the zone: shared helpers --------------------------------------------------------------------

  defp spec(creature_id, opts) do
    spec = spec_for(creature_id)
    first = Keyword.get(opts, :first, 150)
    every = Keyword.get(opts, :every, 1_500)
    keep = Keyword.get(opts, :abilities)

    abilities =
      spec.abilities
      |> Enum.filter(&(keep == nil or &1.name in keep))
      |> Enum.with_index()
      |> Enum.map(fn {a, i} -> %{a | index: i, first_ms: first, every_ms: every, jitter_ms: 0} end)

    %{spec | abilities: abilities, auto_attack: Keyword.get(opts, :auto_attack, false), stationary: Keyword.get(opts, :stationary, true)}
  end

  defp join(zone, opts) do
    guid = enter(zone, connection(), opts)
    health = Keyword.get(opts, :health, @sturdy)
    :ok = Instance.update_entity(zone, guid, &%{&1 | health: health, max_health: health})
    guid
  end

  defp bind(spec, module), do: {:creature, [spec.creature_id], module, spec}

  defp fight(creature_id, spec, boss_at, player_at, opts \\ []) do
    {module, _} = hd(Registry.lookup(:creature, creature_id))
    extra = Keyword.get(opts, :scripts, [])
    instance = %{kind: :dungeon, owner: nil, difficulty: Keyword.get(opts, :difficulty, 0), defeated: []}
    zone = start_zone(scripts: [{:map, :all, Spawner, nil}, bind(spec, module)] ++ extra, instance: instance)
    player = join(zone, position: player_at, health: Keyword.get(opts, :health, @sturdy))
    level = Keyword.get(opts, :level, 40)
    Instance.scripts(zone, {:signal_maps, :spawn, {creature_id, boss_at, level}})

    guid =
      eventually(
        fn ->
          case creatures_of(zone, creature_id, boss_at, 5.0) do
            [c | _] -> c.entity.guid
            _ -> nil
          end
        end,
        3_000
      )

    assert guid, "the boss did not spawn: #{inspect(script_errors(zone), limit: 3)}"
    {zone, player, guid}
  end

  defp pull({zone, player, guid}) do
    {:ok, :damaged, _} = damage(zone, guid, player, 1)
    {zone, player, guid}
  end

  defp health_pct(zone, guid, player, pct) do
    c = Instance.get_creature(zone, guid)
    target = trunc(c.entity.max_health * pct / 100)
    {:ok, _, _} = damage(zone, guid, player, max(c.entity.health - target, 1))
  end

  defp state_of(zone, guid) do
    id = Enum.find(script_list(zone), &(&1.owner == guid and &1.module != Spawner)).id
    {:ok, state} = Instance.scripts(zone, {:state, id})
    state
  end

  defp player_health(zone, player) do
    {:ok, e} = Instance.get_entity(zone, player)
    e.health
  end

  defp armor_of(zone, guid) do
    Instance.get_creature(zone, guid).spawn_def
    |> Map.get(:stat_overrides, [])
    |> Enum.find_value(&if(&1.stat_id == 21, do: &1.value))
  end

  defp casts(zone), do: for({_, {:cast, :self, spell, _}} <- actions(zone), do: spell)

  defp capture_events(types \\ ~w(phase defeated reset enrage mechanic)a) do
    id = "sanctuary-#{System.unique_integer([:positive])}"
    test = self()

    :telemetry.attach_many(
      id,
      for(t <- types, do: [:bezgelor, :encounter, t]),
      fn event, _m, meta, _ -> send(test, {:encounter_event, List.last(event), meta}) end,
      nil
    )

    on_exit(fn -> :telemetry.detach(id) end)
  end

  defp flush do
    receive do
      {:sent, _, _, _} -> flush()
      {:connection_message, _} -> flush()
    after
      30 -> :ok
    end
  end

  defp creature_count(zone, id, at, range \\ 300.0),
    do: zone |> creatures_of(id, at, range) |> Enum.count(&(&1.entity.health > 0))

  @arena {0.0, 0.0, 0.0}
  @room {4240.0, -784.0, -3350.0}

  # -- Deadringer Shallaos -----------------------------------------------------------------------------

  describe "Deadringer Shallaos" do
    test "normal: pulled, five chimes roam, Echo goes through the spell pipeline with its three cones; interrupt armor 3" do
      capture_events()
      spec = spec(@shallaos, abilities: ["Echo"], first: 150, every: 60_000)
      chime = spec_for(40_382)

      {zone, player, guid} =
        fight(@shallaos, spec, @arena, {4.0, 0.0, 0.0}, scripts: [{:creature, [40_382], BezgelorWorld.Scripts.SanctuaryOfTheSwordmaiden.Chime, chime}])
        |> pull()

      assert state_of(zone, guid).phase == "1"
      assert armor_of(zone, guid) == 3
      assert eventually(fn -> creature_count(zone, 40_382, @arena) == 5 end, 3_000), "five chimes"
      assert eventually(fn -> 42_027 in casts(zone) end, 6_000), "Echo: #{inspect(casts(zone))}"
      await_spell_start(42_027)
      assert player_health(zone, player) > 0
    end

    test "a touched chime stacks Resonance on the player and the map script counts it; 25 stacks lose challenge 2383" do
      zone = dungeon_zone(1)
      player = join(zone, position: {500.0, 0.0, 500.0})
      Instance.scripts(zone, {:signal_maps, "boss_engaged", %{"boss" => "shallaos"}})
      assert eventually(fn -> status_of(zone, 2383) == :active end, 3_000)

      # a chime next to the player
      Instance.scripts(zone, {:signal_maps, :spawn, {40_382, {500.5, 0.0, 500.0}, 40}})
      assert eventually(fn -> creature_count(zone, 40_382, {500.0, 0.0, 500.0}, 5.0) == 1 end, 3_000)

      for _ <- 1..24, do: Instance.scripts(zone, {:signal_maps, "resonance", player})
      assert eventually(fn -> script_state(zone, "SanctuaryOfTheSwordmaiden").resonance == 24 end, 3_000)
      refute lost?(zone, 2383)
      Instance.scripts(zone, {:signal_maps, "resonance", player})
      assert eventually(fn -> lost?(zone, 2383) end, 3_000), "2383 lost at 25 stacks"
    end

    test "the chime script: contact applies Resonance (42019) with a cooldown, a detonate signal casts Dissonant Chord (42095)" do
      chime = spec_for(40_382)
      zone = start_zone(scripts: [{:map, :all, Spawner, nil}, {:map, :all, Dungeon, nil}, {:creature, [40_382], BezgelorWorld.Scripts.SanctuaryOfTheSwordmaiden.Chime, chime}])
      # (the chime roams a ring of 16 m around the arena of WL22123: the test puts it and the player there)
      at = {4275.5, -799.45, -3886.19}
      player = join(zone, position: at)
      Instance.scripts(zone, {:signal_maps, :spawn, {40_382, {4275.8, -799.45, -3886.19}, 40}})
      assert eventually(fn -> creature_count(zone, 40_382, at, 5.0) == 1 end, 3_000)

      assert eventually(fn -> Enum.any?(actions(zone), &match?({_, {:apply_aura, ^player, 42_019, _}}, &1)) end, 4_000), "no Resonance"
      assert eventually(fn -> script_state(zone, "SanctuaryOfTheSwordmaiden").resonance >= 1 end, 3_000)
      # the cooldown: no second stack within the same second
      assert Enum.count(actions(zone), &match?({_, {:apply_aura, ^player, 42_019, _}}, &1)) == 1

      trigger(zone, "Chime", :on_signal, ["detonate", nil])
      assert_action(zone, {:cast, :self, 42_095, :self})
    end

    test "75%: the shrine phase: immune, Sonic Barrier, Reverberation units, a finale Echo; not interrupted, the chimes detonate; then phase 2" do
      capture_events(~w(phase mechanic)a)
      spec = spec(@shallaos, abilities: ["Sonic Barrier", "Reverberation", "Echo"], first: 150, every: 60_000)
      # the finale Echo is the third Echo ability of the data (phases r1..r3); shorten the interlude
      spec = %{spec | phases: Enum.map(spec.phases, fn p -> %{p | on_enter: Enum.map(p.on_enter, &shorten/1)} end)}
      chime = spec_for(40_382)

      {zone, player, guid} =
        fight(@shallaos, spec, @arena, {4.0, 0.0, 0.0},
          scripts: [
            {:creature, [40_382], BezgelorWorld.Scripts.SanctuaryOfTheSwordmaiden.Chime, chime},
            {:creature, [40_434], BezgelorWorld.Scripts.SanctuaryOfTheSwordmaiden.ReverberationUnit, nil}
          ]
        )
        |> pull()

      health_pct(zone, guid, player, 74)
      assert state_of(zone, guid).phase == "r1"
      assert {:error, :invulnerable} = damage(zone, guid, player, 5)
      assert_action(zone, {:cast, :self, 42_116, _})
      assert_receive {:encounter_event, :phase, %{phase: "r1", from_phase: "1"}}, 2_000
      assert eventually(fn -> 42_343 in casts(zone) end, 4_000), "Sonic Barrier"
      assert eventually(fn -> creature_count(zone, 40_434, {4250.0, -800.0, -3830.0}, 100.0) >= 1 end, 5_000), "a Reverberation unit"
      assert eventually(fn -> creature_count(zone, 40_382, @arena) == 5 end, 3_000)

      # the finale Echo: the group does not interrupt it, so the chimes detonate and the phase ends
      trigger(zone, "Deadringer Shallaos", :on_signal, ["finale", %{}])
      assert_action(zone, {:signal, {:creature_id, 40_382}, "detonate", nil}, 5_000)
      assert eventually(fn -> state_of(zone, guid).phase == "p2" end, 5_000), "phase 2 after the shrine"
      assert {:ok, :damaged, _} = damage(zone, guid, player, 5)
    end

    test "an Echo that is interrupted does not detonate the chimes" do
      spec = spec(@shallaos, abilities: [], first: 150)
      {zone, _player, guid} = fight(@shallaos, spec, @arena, {4.0, 0.0, 0.0}) |> pull()
      trigger(zone, "Deadringer Shallaos", :on_signal, ["finale", %{}])
      assert state_of(zone, guid).echo_open
      trigger(zone, "Deadringer Shallaos", :on_interrupted, [[42_027]])
      refute state_of(zone, guid).echo_open
      Process.sleep(3_200)
      refute Enum.any?(actions(zone), &match?({_, {:signal, {:creature_id, 40_382}, "detonate", _}}, &1))
    end
  end

  defp shorten({:timer, {:enter_phase, id}, _ms}), do: {:timer, {:enter_phase, id}, 4_500}
  defp shorten(other), do: other

  # -- Ondu Lifeweaver ----------------------------------------------------------------------------------

  describe "Ondu Lifeweaver" do
    @spawn_at {4033.02, -773.21, -2560.41}
    @near {4029.0, -773.21, -2560.41}
    @cast_at {4007.89, -773.21, -2563.09}
    @ondu_bosses BezgelorWorld.Scripts.SanctuaryOfTheSwordmaiden

    # The boss where he stands on the terrace, with the bombs and totems bound as on a live server.
    defp ondu_fight(creature_id, abilities, opts \\ []) do
      spec = spec(creature_id, [abilities: abilities, stationary: false] ++ opts)
      scripts = [{:creature, [41_369, 70_969], Module.concat(@ondu_bosses, BlightBomb), nil}, {:creature, [56_813, 56_814, 56_815], Module.concat(@ondu_bosses, OnduTotem), nil}]
      level = if creature_id == @ondu_vet, do: 50, else: 40
      fight(creature_id, spec, @spawn_at, @near, scripts: scripts, level: level, difficulty: if(creature_id == @ondu_vet, do: 1, else: 0)) |> pull()
    end

    defp fire(zone, timer, data \\ nil), do: trigger(zone, "Ondu Lifeweaver", :on_timer, [timer, data])

    defp distance({x, _, z}, {a, _, b}), do: :math.sqrt((x - a) ** 2 + (z - b) ** 2)

    test "Plague Splatter is put where a player stands by the unit it summons; Plague Smash is his own cast" do
      {zone, player, _guid} = ondu_fight(@ondu, ["Plague Smash", "Plague Splatter"], every: 60_000)
      assert eventually(fn -> 42_420 in casts(zone) end, 5_000), "Plague Smash"
      assert eventually(fn -> creature_count(zone, 43_233, @near, 30.0) >= 1 end, 4_000), "the clover's unit"
      assert eventually(fn -> Enum.any?(actions(zone), &match?({_, {:cast, {:spawned, _}, 42_424, _}}, &1)) end, 4_000)
      assert player_health(zone, player) > 0
    end

    test "Splatter's field burns whoever stays in it, on both difficulties" do
      for id <- [@ondu, @ondu_vet] do
        {zone, player, _guid} = ondu_fight(id, ["Plague Splatter"], first: 150, every: 60_000, auto_attack: false)
        assert eventually(fn -> player_health(zone, player) < @sturdy end, 5_000), "the clover"
        Process.sleep(700)
        health = player_health(zone, player)
        assert eventually(fn -> player_health(zone, player) < health end, 3_000), "the field of #{id}"
      end
    end

    test "Splatter and Smash take turns every 10 s, the Smash 2 s after; both stop for Creeping Blight" do
      for id <- [@ondu, @ondu_vet] do
        by_name = Map.new(spec_for(id).abilities, &{&1.name, &1})
        assert %{first_ms: 3_000, every_ms: 10_000, phases: ["fight", "life"]} = by_name["Plague Splatter"]
        assert %{first_ms: 5_000, every_ms: 10_000, phases: ["fight", "life"]} = by_name["Plague Smash"]
        refute Enum.any?(spec_for(id).abilities, &("blight" in &1.phases))
      end

      assert names(spec_for(@ondu)) == ["Plague Splatter", "Plague Smash"]
    end

    test "at 90% he runs back and casts Creeping Blight: everyone pulled, one radiant, the rest rooted, nobody interrupts him, and he can be hurt" do
      {zone, a, guid} = ondu_fight(@ondu, [])
      b = join(zone, id: 7_702, position: {4029.0, -773.21, -2566.0})
      health_pct(zone, guid, a, 91)
      Process.sleep(300)
      assert state_of(zone, guid).phase == "fight"

      health_pct(zone, guid, a, 89)
      assert eventually(fn -> state_of(zone, guid).phase == "blight" end, 2_000)
      assert eventually(fn -> Enum.any?(actions(zone), &match?({_, {:cast, :self, 43_371, :self, _}}, &1)) end, 6_000), "Creeping Blight"
      assert distance(Instance.get_creature(zone, guid).entity.position, @cast_at) < 1.0
      assert armor_of(zone, guid) == -1

      radiant = eventually(fn -> state_of(zone, guid).radiant end, 3_000)
      assert radiant in [a, b]
      other = if radiant == a, do: b, else: a
      acts = actions(zone)
      assert Enum.any?(acts, &match?({_, {:apply_aura, ^radiant, 42_656, :self, _}}, &1))
      assert eventually(fn -> 42_656 in held(zone, radiant) end, 2_000), "the shield lands"
      assert Enum.any?(acts, &match?({_, {:apply_aura, ^other, 42_436, :self, _}}, &1))
      refute Enum.any?(acts, &match?({_, {:apply_aura, ^radiant, 42_436, :self, _}}, &1))
      for p <- [a, b], do: assert(Enum.any?(acts, &match?({_, {:push, ^p, _, _}}, &1)), "pulled to him")

      assert {:ok, :damaged, _} = damage(zone, guid, a, 5)

      fire(zone, :blight_over)
      assert eventually(fn -> state_of(zone, guid).phase == "fight" end, 2_000)
      assert armor_of(zone, guid) == 2
      assert_action(zone, {:remove_aura, :players, 42_436})
      assert eventually(fn -> creature_count(zone, 41_369, @cast_at, 120.0) == 0 end, 2_000), "no bomb is left"
      assert state_of(zone, guid).totem == nil
      assert script_errors(zone) == []
    end

    test "each of 90, 60 and 30% brings one; two passed at once follow one another" do
      {zone, a, guid} = ondu_fight(@ondu, [])
      health_pct(zone, guid, a, 55)
      assert eventually(fn -> state_of(zone, guid).blights == 1 end, 2_000)
      health_pct(zone, guid, a, 20)
      Process.sleep(300)
      assert state_of(zone, guid).blights == 1

      for n <- [2, 3] do
        assert eventually(fn -> state_of(zone, guid).blight == :cast end, 6_000)
        fire(zone, :blight_over)
        Process.sleep(1_000)
        assert state_of(zone, guid).blights == n - 1, "no sooner than 3 s after the last"
        assert eventually(fn -> state_of(zone, guid).blights == n end, 4_000), "Creeping Blight #{n}"
      end

      assert eventually(fn -> state_of(zone, guid).blight == :cast end, 6_000)
      fire(zone, :blight_over)
      Process.sleep(3_600)
      assert state_of(zone, guid).blights == 3
      assert state_of(zone, guid).phase == "fight"
    end

    test "the bombs come on the seven lanes, one a second, and run for him" do
      {zone, a, guid} = ondu_fight(@ondu, [])
      health_pct(zone, guid, a, 89)
      assert eventually(fn -> creature_count(zone, 41_369, @cast_at, 100.0) >= 3 end, 9_000)

      lanes = [-27.7, -18.1, -9.9, 0.1, 8.4, 16.1, 23.5]

      for {_, {:spawn, 41_369, {x, _, z}, _}} <- actions(zone) do
        degrees = :math.atan2(z + 2563.09, x - 4007.89) * 180 / :math.pi()
        assert Enum.any?(lanes, &(abs(&1 - degrees) < 0.2)), "#{degrees} is no lane"
        assert_in_delta distance({x, 0, z}, @cast_at), 82.0, 0.1
      end
    end

    test "a bomb explodes (Spell4 42442) on the first player within 5 m, and is gone" do
      zone = start_zone(scripts: [{:map, :all, Spawner, nil}, {:creature, [41_369], Module.concat(@ondu_bosses, BlightBomb), nil}])
      _player = join(zone, position: {10.0, 0.0, 10.0})
      Instance.scripts(zone, {:signal_maps, :spawn, {41_369, {14.5, 0.0, 10.0}, 40}})
      assert_action(zone, {:cast, :self, 42_442, :self}, 4_000)
      assert eventually(fn -> creature_count(zone, 41_369, {10.0, 0.0, 10.0}, 10.0) == 0 end, 6_000), "the bomb is gone"
    end

    test "veteran: a bomb takes the life of a rooted player, and the Blight Shield (500,000) takes it for the radiant one" do
      {zone, a, guid} = ondu_fight(@ondu_vet, [])
      b = join(zone, id: 7_702, position: {4029.0, -773.21, -2566.0})
      # (both in the fight: he would go home when the only one he fights dies)
      {:ok, _, _} = damage(zone, guid, b, 1)
      health_pct(zone, guid, a, 89)
      radiant = eventually(fn -> state_of(zone, guid).radiant end, 8_000)
      other = if radiant == a, do: b, else: a
      assert eventually(fn -> Enum.any?(Instance.spell_state(zone, radiant).auras, &(&1[:absorb] == 500_000)) end, 2_000), "the shield"

      health = player_health(zone, radiant)
      {x, y, z} = elem(Instance.get_entity(zone, other), 1).position

      # (more than one: a player deflects a hit now and then)
      assert Enum.any?(1..4, fn _ ->
               Instance.scripts(zone, {:signal_maps, :spawn, {70_969, {x, y, z}, 50}})
               eventually(fn -> player_health(zone, other) == 0 end, 1_500)
             end),
             "the rooted player dies"

      {x, y, z} = elem(Instance.get_entity(zone, radiant), 1).position
      Instance.scripts(zone, {:signal_maps, :spawn, {70_969, {x, y, z}, 50}})
      Process.sleep(1_500)
      assert player_health(zone, radiant) >= health, "the shield takes it"
      assert script_errors(zone) == []
    end

    test "veteran: 5 s after a Creeping Blight a totem rises; each kind has its phase, and the next is another" do
      {zone, a, guid} = ondu_fight(@ondu_vet, [])
      health_pct(zone, guid, a, 89)
      assert eventually(fn -> state_of(zone, guid).blight == :cast end, 6_000)
      fire(zone, :blight_over)
      assert armor_of(zone, guid) == 3
      assert state_of(zone, guid).totem == nil

      {last, seen} =
        Enum.reduce(1..12, {nil, MapSet.new()}, fn n, {last, seen} ->
          if n == 1, do: fire(zone, :totem), else: fire(zone, :totem_over)
          s = state_of(zone, guid)
          assert s.totem in [:life, :fury, :resilience] and s.totem != last
          assert s.phase == Atom.to_string(s.totem)
          assert armor_of(zone, guid) == if(s.totem == :resilience, do: -1, else: 3)
          {id, corner} = %{life: {56_813, {3983.0, -772.6, -2585.0}}, fury: {56_815, {4021.1, -771.5, -2496.4}}, resilience: {56_814, {4070.7, -772.5, -2608.8}}}[s.totem]
          assert eventually(fn -> creature_count(zone, id, corner, 3.0) == 1 end, 2_000), "#{s.totem} in its corner"
          {s.totem, MapSet.put(seen, s.totem)}
        end)

      assert MapSet.size(seen) >= 2 and last

      # killed: what it gave goes with it, and he fights on until the next is due
      trigger(zone, "Ondu Lifeweaver", :on_signal, ["totem_down", %{kind: last}])
      assert %{totem: nil, phase: "fight"} = state_of(zone, guid)
      assert armor_of(zone, guid) == 3
      assert script_errors(zone) == []
    end

    test "veteran: what he does while a totem stands: the heal, the snare and swings, Smash after Smash" do
      in_phase = fn phase -> for a <- spec_for(@ondu_vet).abilities, phase in a.phases, do: a.name end
      assert in_phase.("fight") == ["Plague Splatter", "Plague Smash"]
      assert in_phase.("life") == ["Plague Splatter", "Plague Smash", "Life Weave"]
      assert in_phase.("fury") == ["Ensnaring Rile"]
      assert in_phase.("resilience") == ["Plague Smash (resilient)"]
      assert Enum.map(spec_for(@ondu).phases, & &1.id) == ["fight", "blight"]
    end
  end

  # -- Moldwood Overlord Skash -----------------------------------------------------------------------------

  describe "Moldwood Overlord Skash" do
    test "Tentacle Wrath and the 16 s Heartseeker go through the spell pipeline; the Swarm brings four Swarmlings, the Siphon three eggs" do
      spec = spec(@skash, abilities: ["Tentacle Wrath", "Corruption Heartseeker"], first: 150, every: 60_000)
      {zone, _player, _guid} = fight(@skash, spec, @arena, {4.0, 0.0, 0.0}) |> pull()
      assert eventually(fn -> 42_070 in casts(zone) end, 6_000), "Tentacle Wrath"
      await_spell_start(42_070)
      assert eventually(fn -> 45_010 in casts(zone) end, 8_000), "Heartseeker"

      swarm = spec(@skash, abilities: ["Summon the Swarm"], first: 150, every: 60_000)
      {zone2, _p2, _g2} = fight(@skash, swarm, @arena, {4.0, 0.0, 0.0}) |> pull()
      assert eventually(fn -> creature_count(zone2, 40_393, @arena, 60.0) == 4 end, 6_000), "four Swarmlings"

      siphon = spec(@skash, abilities: ["Corruption Siphon"], first: 150, every: 60_000)
      {zone3, _p3, _g3} = fight(@skash, siphon, @arena, {4.0, 0.0, 0.0}) |> pull()
      assert eventually(fn -> creature_count(zone3, 40_436, @arena, 60.0) == 3 end, 6_000), "three eggs"
    end

    test "an egg that is not killed hatches a Gaze of the Moldwood; the veteran has the Revolver below 30%" do
      zone = start_zone(scripts: [{:map, :all, Spawner, nil}, {:creature, [40_436], BezgelorWorld.Scripts.SanctuaryOfTheSwordmaiden.MoldwoodGrowth, nil}])
      _player = join(zone, position: {4.0, 0.0, 0.0})
      Instance.scripts(zone, {:signal_maps, :spawn, {40_436, {0.0, 0.0, 0.0}, 40}})
      assert eventually(fn -> creature_count(zone, 40_436, @arena, 20.0) == 1 end, 3_000)
      trigger(zone, "MoldwoodGrowth", :on_timer, [:hatch, nil])
      assert eventually(fn -> creature_count(zone, 40_402, @arena, 20.0) == 1 end, 3_000), "a Gaze hatched"
      assert eventually(fn -> creature_count(zone, 40_436, @arena, 20.0) == 0 end, 3_000), "the egg is gone"
      # (he lays eggs as long as the fight lasts: what comes out of them gives no experience)
      assert [%{spawn_def: %{experience: false}}] = creatures_of(zone, 40_402, @arena, 20.0)

      revolver = Enum.find(spec_for(28_728).abilities, &(&1.name == "Corrupting Revolver"))
      assert revolver.spell4_id == 63_472 and revolver.phases == [2]
      assert Enum.find(spec_for(28_728).phases, &(&1.id == 2)).health_below == 30.0
      assert "Corrupting Revolver" not in names(spec_for(@skash))
    end
  end

  # -- Spiritmother Selene -------------------------------------------------------------------------------------

  describe "Spiritmother Selene the Corrupted" do
    test "phase 1: Nightmare Ripple with its cone and strip telegraphs (interruptible), the blade kit; Moment of Opportunity 42494" do
      spec = spec(@selene, abilities: ["Nightmare Ripple", "Hack and Slash"], first: 150, every: 60_000)
      {zone, _player, guid} = fight(@selene, spec, @arena, {4.0, 0.0, 0.0}) |> pull()
      assert armor_of(zone, guid) == 2
      assert Instance.get_creature(zone, guid).script_flags.moo_spell == 42_494
      assert eventually(fn -> 42_534 in casts(zone) and 42_472 in casts(zone) end, 6_000), "Ripple and Hack and Slash"
      await_spell_start([42_534, 42_472])
    end

    test "80%: Shadow Meld, immune, the room is dark: two lights stand, a player outside them is burned, one inside is not; then the Effigies" do
      spec = spec(@selene, abilities: [], first: 150)
      spec = %{spec | phases: Enum.map(spec.phases, fn p -> %{p | on_enter: Enum.map(p.on_enter, &shorten/1)} end)}
      {zone, a, guid} = fight(@selene, spec, @arena, {4.0, 0.0, 0.0}) |> pull()
      # a second player on a light is found below; the first is far from every light
      health_pct(zone, guid, a, 75)
      assert state_of(zone, guid).phase == "m1"
      assert {:error, :invulnerable} = damage(zone, guid, a, 5)
      assert_action(zone, {:cast, :self, 42_791, _})
      assert eventually(fn -> state_of(zone, guid).dark end, 2_000)
      assert eventually(fn -> creature_count(zone, 41_157, @room, 200.0) == 2 end, 3_000), "two lights"
      assert eventually(fn -> player_health(zone, a) < @sturdy end, 5_000), "darkness burns a player outside the light"

      # the Effigies come when the meld ends: two on normal
      assert eventually(fn -> state_of(zone, guid).phase == "e1" end, 8_000), "the Effigy phase"
      assert eventually(fn -> creature_count(zone, 41_238, {4237.0, -784.0, -3330.0}, 100.0) == 2 end, 3_000), "two Effigies"
      assert_action(zone, {:signal, :map, "lights_out", _})
    end

    test "Blackout (42540) in the last phase: one light, the cast is a ring around her" do
      spec = spec(@selene, abilities: ["Blackout"], first: 150, every: 60_000)
      {zone, player, guid} = fight(@selene, spec, @arena, {4.0, 0.0, 0.0}) |> pull()
      health_pct(zone, guid, player, 18)
      assert state_of(zone, guid).phase == "b5"
      assert eventually(fn -> 42_540 in casts(zone) end, 4_000), "Blackout"
      assert eventually(fn -> creature_count(zone, 41_157, @room, 200.0) == 1 end, 3_000), "one light in the Blackout phase"
    end

    test "the Effigy script: killing or interrupting one answers Lights Out!" do
      effigy = spec_for(41_238)
      zone = start_zone(scripts: [{:map, :all, Spawner, nil}, {:creature, [41_238], BezgelorWorld.Scripts.SanctuaryOfTheSwordmaiden.Effigy, effigy}])
      _player = join(zone, position: {4.0, 0.0, 0.0})
      Instance.scripts(zone, {:signal_maps, :spawn, {41_238, {0.0, 0.0, 0.0}, 40}})
      assert eventually(fn -> creature_count(zone, 41_238, @arena, 10.0) == 1 end, 3_000)
      trigger(zone, "Darkness Effigy", :on_interrupted, [[42_675]])
      assert_action(zone, {:signal, :map, "effigy_down", %{by: :interrupt}})
    end
  end

  # How often each player's health fell within `ms` (a hit may be deflected, and health comes back between two).
  defp drops(zone, players, ms) do
    start = Map.new(players, &{&1, {player_health(zone, &1), 0}})

    Enum.reduce(1..div(ms, 40), start, fn _, seen ->
      Process.sleep(40)

      Map.new(seen, fn {player, {before, n}} ->
        health = player_health(zone, player)
        {player, {health, if(health < before, do: n + 1, else: n)}}
      end)
    end)
    |> Map.new(fn {player, {_health, n}} -> {player, n} end)
  end

  defp sent(opcode) do
    {:messages, messages} = Process.info(self(), :messages)
    for {:sent, ^opcode, data, _} <- messages, do: data
  end

  # A packet's bits in the order they are written (the lowest of each byte first), as a string.
  defp lsb_bits(data), do: for(<<byte <- data>>, into: "", do: byte |> Integer.to_string(2) |> String.pad_leading(8, "0") |> String.reverse())

  # The MoveSpeedMultiplier (100) the player's client was last sent alone, or nil. (The value is behind the id's 8 bits and
  # the base.)
  defp speed_sent(player) do
    :server_entity_properties_update
    |> sent()
    |> Enum.flat_map(fn
      <<^player::little-32, 1, rest::binary>> ->
        bits = lsb_bits(rest)
        if String.starts_with?(bits, lsb_bits(<<100>>)), do: [bits |> String.slice(40, 32) |> lsb_float()], else: []

      _ ->
        []
    end)
    |> List.last()
  end

  defp lsb_float(bits) do
    <<value::float-32>> = <<bits |> String.reverse() |> String.to_integer(2)::32>>
    value
  end

  defp trap, do: {:creature, [43_822], BezgelorWorld.Scripts.SanctuaryOfTheSwordmaiden.BrambleTrap, nil}
  defp flamespawn, do: {:creature, [32_199], BezgelorWorld.Scripts.SanctuaryOfTheSwordmaiden.Flamespawn, nil}

  # -- the minibosses and the trash --------------------------------------------------------------------------

  describe "minibosses and trash" do
    test "Khalee summons a Void Elemental at 66% and another at 33%; her adds are her tag" do
      spec = spec(28_992, abilities: ["Immoral Collusion", "Immoral Collusion (second)"], first: 150, every: nil)
      {zone, player, guid} = fight(28_992, spec, @arena, {4.0, 0.0, 0.0}, scripts: [{:creature, [43_372], Encounter, spec_for(43_372)}]) |> pull()
      health_pct(zone, guid, player, 60)
      assert state_of(zone, guid).phase == 2
      assert_action(zone, {:cast, :self, 43_251, _})
      assert eventually(fn -> creature_count(zone, 43_372, @arena, 30.0) == 1 end, 4_000)
      health_pct(zone, guid, player, 30)
      assert eventually(fn -> creature_count(zone, 43_372, @arena, 30.0) == 2 end, 4_000)
    end

    test "Moldjaw leaps" do
      spec = spec(41_219, abilities: ["Mighty Leap"], first: 150, every: 60_000)
      {zone, _p, _g} = fight(41_219, spec, @arena, {4.0, 0.0, 0.0}) |> pull()
      assert eventually(fn -> Enum.count(casts(zone), &(&1 == 43_423)) == 1 end, 4_000), "the leaps (three in one cast)"
    end

    test "the Guardian: Nature's Fury leaves nine Bramble Traps; one holds who touches it, and lets go when it is destroyed" do
      spec = spec(28_774, abilities: ["Nature's Fury"], first: 150, every: 60_000)
      {zone, player, guid} = fight(28_774, spec, @arena, {0.0, 0.0, -9.0}, scripts: [trap()]) |> pull()
      assert spec.interrupt_armor == 2
      assert eventually(fn -> creature_count(zone, 43_822, @arena, 40.0) == 9 end, 5_000), "nine traps"

      traps = creatures_of(zone, 43_822, @arena, 40.0)
      far = for %{entity: %{position: {x, _, z}}} <- traps, do: :math.sqrt(x * x + z * z)
      assert Enum.count(far, &(abs(&1 - 15.0) < 0.5)) == 3 and Enum.count(far, &(&1 > 19.5 and &1 < 30.5)) == 6

      refute 43_539 in held(zone, player)
      [%{entity: trap} | _] = traps
      :ok = Instance.update_entity(zone, player, &%{&1 | position: trap.position})
      assert eventually(fn -> 43_539 in held(zone, player) end, 2_000), "encaged"
      damage(zone, trap.guid, player, trap.max_health)
      assert eventually(fn -> 43_539 not in held(zone, player) end, 1_500), "free"

      damage(zone, guid, player, @sturdy)
      assert eventually(fn -> creature_count(zone, 43_822, @arena, 40.0) == 0 end, 2_000), "the traps go with it"
    end

    test "the Guardian: Taste of Death hits everyone within 35 m every half second and heals it by a part of it" do
      spec = spec(28_774, abilities: ["Taste of Death"], first: 150, every: 60_000)
      {zone, near, guid} = fight(28_774, spec, @arena, {4.0, 0.0, 0.0}) |> pull()
      inside = join(zone, id: 9_102, position: {0.0, 0.0, 30.0})
      outside = join(zone, id: 9_103, position: {0.0, 0.0, 45.0})
      health_pct(zone, guid, near, 50)
      low = Instance.get_creature(zone, guid).entity.health

      hits = drops(zone, [near, inside, outside], 5_000)
      assert hits[near] >= 3 and hits[inside] >= 3 and hits[outside] == 0
      assert Instance.get_creature(zone, guid).entity.health > low
    end

    test "the Guardian: Withering Shout cannot be interrupted" do
      spec = spec(28_774, abilities: ["Withering Shout"], first: 800, every: 60_000)
      {zone, _player, guid} = fight(28_774, spec, @arena, {4.0, 0.0, 0.0}) |> pull()
      assert armor_of(zone, guid) == 2
      assert eventually(fn -> armor_of(zone, guid) == -1 end, 3_000), "infinite while it shouts"
      assert eventually(fn -> armor_of(zone, guid) == 2 end, 3_000), "and back"
    end

    test "the Guardian: Withering Shout slows by 70% through the property the client runs at, and lets go when it ends" do
      spec = spec(28_774, abilities: ["Withering Shout"], first: 150, every: 60_000)
      {zone, player, _guid} = fight(28_774, spec, @arena, {4.0, 0.0, 0.0}) |> pull()
      assert eventually(fn -> 43_485 in held(zone, player) end, 4_000)
      assert eventually(fn -> speed_sent(player) != nil end, 1_000)
      assert_in_delta speed_sent(player), 0.3, 0.001
      assert eventually(fn -> 43_485 not in held(zone, player) end, 23_000)
      assert eventually(fn -> speed_sent(player) == 1.0 end, 1_000)
    end

    test "the Demon: infinite interrupt armor; Consuming Flames burns his target every 2 s until the fight ends" do
      spec = spec(29_254, abilities: ["Consuming Flames"], first: 150, every: 60_000)
      assert spec.interrupt_armor == -1
      {zone, tank, guid} = fight(29_254, spec, @arena, {4.0, 0.0, 0.0}) |> pull()
      other = join(zone, id: 9_102, position: {0.0, 0.0, 10.0})
      assert eventually(fn -> 63_486 in held(zone, tank) end, 3_000)

      hits = drops(zone, [tank, other], 8_500)
      assert hits[tank] in 2..5 and hits[other] == 0

      damage(zone, guid, tank, @sturdy)
      assert eventually(fn -> 63_486 not in held(zone, tank) end, 2_000), "it ends with him"
    end

    test "the Demon: Conjure Flames calls five Flamespawns, which run at the group and explode" do
      spec = spec(29_254, abilities: ["Conjure Flames"], first: 150, every: 60_000)
      {zone, player, _g} = fight(29_254, spec, @arena, {4.0, 0.0, 0.0}, scripts: [flamespawn()]) |> pull()
      assert eventually(fn -> creature_count(zone, 32_199, @arena, 40.0) == 5 end, 5_000), "five Flamespawns"
      # 30% of maximum health each
      assert eventually(fn -> player_health(zone, player) <= 0.75 * @sturdy end, 12_000), "an explosion"
      assert eventually(fn -> creature_count(zone, 32_199, @arena, 40.0) == 0 end, 8_000), "each burns out as it explodes"
    end

    test "the Demon on veteran: an Eruption calls five Flamespawns round who stands 25 m or more from him, none for who is near" do
      spec = spec(29_255, abilities: ["Eruption"], first: 150, every: 60_000)
      {zone, _near, _g} = fight(29_255, spec, @arena, {4.0, 0.0, 0.0}, level: 50, difficulty: 1) |> pull()
      assert eventually(fn -> 43_493 in casts(zone) end, 3_000)
      Process.sleep(4_000)
      assert creature_count(zone, 32_199, @arena, 90.0) == 0

      {zone2, _p, _g} = fight(29_255, spec, @arena, {0.0, 0.0, 35.0}, level: 50, difficulty: 1) |> pull()
      assert eventually(fn -> creature_count(zone2, 32_199, {0.0, 0.0, 35.0}, 30.0) == 5 end, 6_000)
    end

    test "the Ravager: Call of Darkness brings a Peep with each of its ten pulses" do
      spec = spec(29_198, abilities: ["Call of Darkness"], first: 150, every: 60_000)
      {zone, _p, _g} = fight(29_198, spec, @arena, {4.0, 0.0, 0.0}) |> pull()
      assert eventually(fn -> creature_count(zone, 43_493, @arena, 60.0) in 1..4 end, 5_000), "not all at once"
      assert eventually(fn -> creature_count(zone, 43_493, @arena, 60.0) == 10 end, 7_000), "ten Peeps"
    end

    test "the Ravager: the thorns of Strain Overgrowth stand where the player stood, not at him" do
      spec = spec(29_198, abilities: ["Strain Overgrowth"], first: 150, every: 60_000)
      {_zone, player, _g} = fight(29_198, spec, @arena, {4.0, 0.0, 0.0}) |> pull()

      # ServerSpellStart's and ServerSpellGo's InitialPosition of the primary target (0x2).
      aimed =
        PacketWriter.new()
        |> PacketWriter.write_uint32(player)
        |> PacketWriter.write_bits(2, 8)
        |> PacketWriter.write_float32(4.0)
        |> PacketWriter.to_binary()
        |> lsb_bits()

      for opcode <- [:server_spell_start, :server_spell_go] do
        assert eventually(fn -> Enum.any?(sent(opcode), &String.contains?(lsb_bits(&1), aimed)) end, 9_000), "#{opcode}"
      end
    end

    test "the Ravager: Strain Overgrowth on veteran falls on everyone near and stays; Ravage cannot be interrupted, the rest can" do
      spec = spec(29_199, abilities: ["Strain Overgrowth"], first: 1_000, every: 60_000)
      {zone, one, _g} = fight(29_199, spec, @arena, {4.0, 0.0, 0.0}, level: 50, difficulty: 1) |> pull()
      two = join(zone, id: 9_102, position: {0.0, 0.0, 20.0})
      three = join(zone, id: 9_103, position: {-20.0, 0.0, 0.0})
      assert Enum.all?(drops(zone, [one, two, three], 12_000), fn {_player, n} -> n >= 2 end)

      ravage = spec(29_199, abilities: ["Ravage"], first: 800, every: 60_000)
      {zone2, player, guid} = fight(29_199, ravage, @arena, {0.0, 0.0, -5.0}, level: 50, difficulty: 1) |> pull()
      assert armor_of(zone2, guid) == 3
      assert eventually(fn -> armor_of(zone2, guid) == -1 end, 3_000), "infinite while it ravages"
      assert eventually(fn -> 63_422 in held(zone2, player) end, 6_000), "the last blow holds"
      assert eventually(fn -> armor_of(zone2, guid) == 3 end, 3_000), "and back"
    end

    test "trash kits: a Battlemaiden casts Sonic Slash, a Terrorantula bursts into spiderlings" do
      spec = spec(28_580, abilities: ["Sonic Slash"], first: 150, every: 60_000)
      {zone, _p, _g} = fight(28_580, spec, @arena, {4.0, 0.0, 0.0}) |> pull()
      assert eventually(fn -> 42_929 in casts(zone) end, 4_000)

      spider = spec(28_801, abilities: ["Burst"], first: 150, every: 60_000)
      {zone2, _p2, _g2} = fight(28_801, spider, @arena, {4.0, 0.0, 0.0}) |> pull()
      assert eventually(fn -> creature_count(zone2, 43_946, @arena, 30.0) == 3 end, 4_000)
    end
  end

  # -- the dungeon's map script -------------------------------------------------------------------------

  defp status_of(zone, event \\ 166, objective) do
    case public_events(zone)[event] do
      %{objective_states: states} -> Enum.find_value(states, &if(&1.id == objective, do: &1.status))
      _ -> nil
    end
  end

  defp lost?(zone, objective) do
    case public_events(zone)[166] do
      %{objective_states: states} -> Enum.any?(states, &(&1.id == objective and &1.status == :failed))
      _ -> false
    end
  end

  # (the wing is drawn when the zone starts: the test picks it as a GM does)
  # Open or shut, each door unit the map script spawned under the tag.
  defp door_states(zone, tag) do
    for {_prop, at} <- Map.fetch!(Dungeon.prop_doors(), tag), door <- creatures_of(zone, 39_856, at, 1.0) do
      if door[:door_open], do: :open, else: :closed
    end
  end

  defp dungeon_zone(difficulty \\ 0, wing \\ :moldwood) do
    zone =
      start_zone(
        scripts: [
          {:map, :all, Spawner, nil},
          {:map, :all, Dungeon, nil},
          {:spell, [80_450], BezgelorWorld.Scripts.SanctuaryOfTheSwordmaiden.ThrowSoulSpore, nil},
          {:public_event, [166], BezgelorWorld.Scripts.SanctuaryOfTheSwordmaiden.Event, nil},
          {:public_event, [202], BezgelorWorld.Scripts.SanctuaryOfTheSwordmaiden.RevivalEvent, nil}
        ],
        instance: %{kind: :dungeon, owner: nil, difficulty: difficulty, defeated: []}
      )

    assert eventually(fn -> public_events(zone)[166] end, 3_000), "event 166 did not start: #{inspect(script_errors(zone), limit: 4)}"
    Instance.scripts(zone, {:signal_maps, "wing_#{wing}", nil})
    assert eventually(fn -> dungeon_state(zone).wing == wing end, 3_000)
    zone
  end

  defp held(zone, player), do: for(a <- (Instance.spell_state(zone, player) || %{auras: []}).auras, do: a.spell4_id)
  defp dungeon_state(zone), do: script_state(zone, "SanctuaryOfTheSwordmaiden")
  defp down(zone, boss), do: Instance.scripts(zone, {:signal_maps, "boss_down", %{"boss" => boss}})
  defp all?(zone, ids, status), do: Enum.all?(ids, &(status_of(zone, &1) == status))

  describe "the map script: the flow" do
    @entry %{614 => {3820.9, -808.0, -3322.5}, 615 => {4666.1, -812.0, -3318.4}, 613 => {4229.3, -810.0, -2882.8}}

    test "starts with Shallaos; one of the two wings stands, the other is empty; a GM may swap them until Shallaos dies" do
      zone = dungeon_zone(0, :moldwood)
      assert eventually(fn -> all?(zone, [479, 3204], :active) end, 2_000)
      assert all?(zone, [480, 481, 483, 486, 492, 495, 614, 615, 1506], :inactive)
      assert eventually(fn -> creature_count(zone, @skash, {3607.0, -728.0, -3484.0}, 30.0) == 1 end, 3_000), "Skash"
      assert creature_count(zone, @rayna, {5040.0, -758.0, -3319.0}, 100.0) == 0, "no Rayna"

      Instance.scripts(zone, {:signal_maps, "wing_temple", nil})
      assert eventually(fn -> creature_count(zone, @rayna, {5040.0, -758.0, -3319.0}, 30.0) == 1 end, 3_000), "Rayna"
      assert eventually(fn -> creature_count(zone, @skash, {3607.0, -728.0, -3484.0}, 100.0) == 0 end, 3_000), "no Skash"
      assert status_of(zone, 495) == :active, "the Zealots are the temple run's"

      down(zone, "shallaos")
      assert eventually(fn -> status_of(zone, 615) == :active end, 3_000)
      Instance.scripts(zone, {:signal_maps, "wing_moldwood", nil})
      Process.sleep(200)
      assert dungeon_state(zone).wing == :temple
      assert script_errors(zone) == []
    end

    for {wing, phase, patrol} <- [{:moldwood, 2, "ssm-moldwood-22-1"}, {:temple, 3, "ssm-dareia"}] do
      test "the patrols of the #{wing} follow the client's ways" do
        zone = dungeon_zone(0, unquote(wing))
        spawn = Enum.find(doc()["spawns"], &(&1["id"] == unquote(patrol)))
        assert spawn["phase"] == unquote(phase)
        [x, y, z] = spawn["position"]
        id = spawn["creature_id"]["normal"]
        assert eventually(fn -> creatures_of(zone, id, {x, y, z}, 12.0) != [] end, 3_000)
        guid = hd(creatures_of(zone, id, {x, y, z}, 12.0)).entity.guid
        ai = Instance.get_creature(zone, guid).ai
        assert {ai.patrol_spline.spline_id, ai.patrol_spline.mode, ai.patrol_spline.speed} == {spawn["spline"]["id"], spawn["spline"]["mode"], 3.0}

        join(zone, position: {x, y + 60.0, z})
        moved = fn -> {a, _, b} = Instance.get_creature(zone, guid).entity.position; :math.sqrt((a - x) ** 2 + (b - z) ** 2) > 6.0 end
        assert eventually(moved, 8_000), "it walks"
        assert script_errors(zone) == []
      end
    end

    test "the standing patrols and the Guardian are spawned on the client's ways too" do
      defs = BezgelorWorld.Zone.InstanceHooks.spawn_defs(doc(), :normal)
      assert Enum.count(defs, &(&1[:patrol_mode] in [2, 8])) >= 20
      assert %{patrol_path_id: 12_413, patrol_mode: 8, patrol_speed: 3.0} = Enum.find(defs, &(&1.creature_id == 28_774))
    end

    test "the patrols of the start walk three abreast, a Clawsister between two Predators; those before Shallaos two" do
      defs = BezgelorWorld.Zone.InstanceHooks.spawn_defs(doc(), :normal)
      on = fn spline -> for d <- defs, d[:patrol_path_id] == spline, do: {d.creature_id, d[:patrol_formation]} end
      for spline <- [12_395, 12_398], do: assert(on.(spline) == [{28_612, nil}, {28_660, {-5.0, 0.0, 0.0}}, {28_660, {5.0, 0.0, 0.0}}])
      for spline <- [12_399, 12_400], do: assert([{28_612, nil}, {28_660, _}, {28_660, _}] = on.(spline))
      crawlers = for %{"spline" => %{"id" => 13_321} = way, "creature_id" => %{"normal" => 41_203}} <- doc()["spawns"], do: way["formation"]
      assert crawlers == [nil, [-4.0, 0.0, 0.0], [4.0, 0.0, 0.0]]
      for spline <- [13_318, 13_317], do: assert([{_, {-2.0, 0.0, 0.0}}, {_, {2.0, 0.0, 0.0}}] = on.(spline))
    end

    test "on each of the seven places by lot stands a Battlemaiden or a Lifesinger" do
      for difficulty <- [0, 1] do
        zone = dungeon_zone(difficulty)
        {maiden, singer} = if difficulty == 0, do: {28_580, 28_646}, else: {28_585, 28_647}
        places = for %{"phase" => 4, "position" => [x, y, z]} <- doc()["spawns"], uniq: true, do: {x, y, z}
        assert length(places) == 7

        for at <- places do
          assert eventually(fn -> creatures_of(zone, maiden, at, 1.0) != [] or creatures_of(zone, singer, at, 1.0) != [] end, 3_000)
          assert length(creatures_of(zone, maiden, at, 1.0) ++ creatures_of(zone, singer, at, 1.0)) == 1
        end
      end
    end

    test "the members of a patrol set out from the same point of their way" do
      for {pack, [_, _ | _] = ways} <- Enum.group_by(for(s <- doc()["spawns"], s["spline"], do: s), & &1["pack"], & &1["spline"]), pack != nil do
        assert [[_, _, _]] = Enum.uniq(Enum.map(ways, & &1["from"])), pack
      end

      # in the zone: those of the Moldwood's 12409 stood on either side of the way's first point, and so at both its ends
      zone = dungeon_zone()

      starts =
        for %{"pack" => "ssm-moldwood-14"} = s <- doc()["spawns"] do
          at = List.to_tuple(s["position"])
          walker = fn -> Enum.find(Instance.creatures_in_range(zone, at, 60.0, true), &(&1.ai.spawn_position == at)) end
          ai = eventually(walker, 3_000).ai
          assert ai.state == :patrol
          ai.movement_start_time
        end

      assert length(starts) == 2
      assert Enum.max(starts) - Enum.min(starts) < 500, inspect(starts)
    end

    test "a pack pulls together" do
      zone = dungeon_zone()
      pack = for %{"pack" => "ssm-moldwood-3"} = s <- doc()["spawns"], do: {s["creature_id"]["normal"], List.to_tuple(s["position"])}
      assert length(pack) == 2
      [one, other] = for {id, at} <- pack, do: hd(eventually(fn -> with([] <- creatures_of(zone, id, at, 1.0), do: nil) end, 3_000)).entity.guid
      {x, y, z} = elem(hd(pack), 1)
      player = join(zone, position: {x + 60.0, y, z})
      damage(zone, one, player, 1)
      assert eventually(fn -> Instance.get_creature(zone, other).ai.state == :combat end, 4_000), "the other one comes too"
      assert script_errors(zone) == []
    end

    test "a pack comes for its first one too when a single blow kills it" do
      zone = dungeon_zone()
      pack = for %{"pack" => "ssm-moldwood-26"} = s <- doc()["spawns"], do: {s["creature_id"]["normal"], List.to_tuple(s["position"])}
      [one | others] = for {id, at} <- pack, do: hd(eventually(fn -> with([] <- creatures_of(zone, id, at, 1.0), do: nil) end, 3_000)).entity.guid
      assert length(others) == 2
      # (the map script knows its packs from its first look at them, half a second in)
      assert eventually(fn -> Enum.any?(dungeon_state(zone).links || [], &(one in &1)) end, 3_000)
      {x, y, z} = elem(hd(pack), 1)
      player = join(zone, position: {x + 60.0, y, z})
      damage(zone, one, player, 100_000_000)
      assert eventually(fn -> Enum.all?(others, &(Instance.get_creature(zone, &1).ai.state == :combat)) end, 4_000), "both others come"
      assert script_errors(zone) == []
    end

    test "24 Chimes hang in rows of four; who hits one takes Resonance and Percussion, once in half a second" do
      chimes = for %{"id" => "ssm-chime-" <> _} = s <- doc()["spawns"], do: s
      assert length(chimes) == 24
      assert Enum.all?(chimes, &(&1["creature_id"] == %{"normal" => 52_378, "veteran" => 71_126}))

      # (the test's zone holds only the spawns of the map script's phases: it brings its own chime)
      zone = start_zone(scripts: [{:map, :all, Spawner, nil}, {:creature, [52_378], BezgelorWorld.Scripts.SanctuaryOfTheSwordmaiden.TrashChime, nil}])
      assert [{BezgelorWorld.Scripts.SanctuaryOfTheSwordmaiden.TrashChime, _}] = Registry.lookup(:creature, 71_126)
      at = List.to_tuple(hd(chimes)["position"])
      Instance.scripts(zone, {:signal_maps, :spawn, {52_378, at, 40}})
      chime = hd(eventually(fn -> with([] <- creatures_of(zone, 52_378, at, 1.0), do: nil) end, 3_000)).entity.guid
      {x, y, z} = at
      player = join(zone, position: {x + 4.0, y, z})
      for _ <- 1..3, do: damage(zone, chime, player, 1)
      assert eventually(fn -> Enum.any?(actions(zone), &match?({_, {:apply_aura, ^player, 54_609, ^chime}}, &1)) end, 3_000), "Resonance"
      assert Enum.count(actions(zone), &match?({_, {:cast, :self, 54_613, ^player}}, &1)) == 1
      assert Instance.get_creature(zone, chime).ai.state != :dead
      assert script_errors(zone) == []
    end

    test "a Totem of Flame breathes fire out of any fight, turning once in 10 s; it burns who stands in its cone and ends with it" do
      script = BezgelorWorld.Scripts.SanctuaryOfTheSwordmaiden.FlameTotem
      zone = start_zone(scripts: [{:map, :all, Spawner, nil}, {:creature, [43_173], script, nil}])
      assert [{^script, _}] = Registry.lookup(:creature, 43_173)
      at = {4980.0, -780.5, -3469.0}
      Instance.scripts(zone, {:signal_maps, :spawn, {43_173, at, 50}})
      totem = hd(eventually(fn -> with([] <- creatures_of(zone, 43_173, at, 1.0), do: nil) end, 3_000)).entity.guid
      # one on each side of it, 6 m off, and one past its 15 m
      [north, south, far] =
        for {id, dz} <- [{101, -6.0}, {102, 6.0}, {103, -25.0}],
            do: join(zone, id: id, position: {4980.0, -780.5, -3469.0 + dz}, health: 1_000_000)

      health = fn guid -> Instance.get_entity(zone, guid) |> elem(1) |> Map.get(:health) end

      # (a whole turn is 10 s)
      assert eventually(fn -> health.(north) < 1_000_000 end, 11_000), "the fire comes round"
      assert eventually(fn -> health.(south) < 1_000_000 end, 11_000), "and to the other side"
      assert health.(far) == 1_000_000
      casts = for {_, {:cast, :self, 43_610, _, _}} <- actions(zone), do: 1
      assert length(casts) <= 1, "one cast, held on"
      steps = for {_, {:turn, :self, radians, 500}} <- actions(zone), do: radians
      assert steps != [] and Enum.all?(steps, &(abs(&1 - 2 * :math.pi() / 20) < 0.001))

      damage(zone, totem, north, 100_000_000)
      assert eventually(fn -> with(%{ai: %{state: :dead}} <- Instance.get_creature(zone, totem), do: true, else: (nil -> true; _ -> false)) end, 3_000)
      Process.sleep(600)
      left = {health.(north), health.(south)}
      Process.sleep(10_500)
      assert {health.(north), health.(south)} == left, "it burns nobody any more"
      assert script_errors(zone) == []
    end

    test "in the dungeon a Totem of Flame burns players though it is no foe; one who destroys it puts the fire out" do
      zone =
        start_zone(
          world_id: 1271,
          instance_id: 910_000 + System.unique_integer([:positive]),
          scripts: [
            {:map, :all, Spawner, nil},
            {:map, :all, Dungeon, nil},
            {:public_event, [166], BezgelorWorld.Scripts.SanctuaryOfTheSwordmaiden.Event, nil},
            {:creature, [43_173], BezgelorWorld.Scripts.SanctuaryOfTheSwordmaiden.FlameTotem, nil}
          ],
          instance: %{kind: :dungeon, owner: nil, difficulty: 0, defeated: []}
        )

      assert eventually(fn -> dungeon_state(zone) != nil end, 5_000)
      Instance.scripts(zone, {:signal_maps, "wing_temple", nil})
      down(zone, "shallaos")
      %{"position" => [x, y, z]} = Enum.find(doc()["spawns"], &(&1["id"] == "ssm-totem-3"))
      totem = hd(eventually(fn -> with([] <- creatures_of(zone, 43_173, {x, y, z}, 3.0), do: nil) end, 5_000)).entity.guid
      player = join(zone, position: {x, y, z - 4.0}, health: 1_000_000)
      health = fn -> Instance.get_entity(zone, player) |> elem(1) |> Map.get(:health) end
      assert eventually(fn -> health.() < 1_000_000 end, 12_000), "burnt"
      Instance.activate_unit(zone, player, totem)
      gone? = fn -> with(%{ai: %{state: :dead}} <- Instance.get_creature(zone, totem), do: true, else: (nil -> true; _ -> false)) end
      assert eventually(gone?, 12_000), "destroyed: #{inspect(Instance.get_creature(zone, totem), limit: 60)}"
      left = health.()
      Process.sleep(10_500)
      assert health.() >= left
      assert script_errors(zone) == []
    end

    test "the eleven datacubes and journals are the dungeon's lore" do
      cubes = for %{"id" => "ssm-datacube-" <> _, "creature_id" => %{"normal" => id}} <- doc()["spawns"], do: id
      assert length(cubes) == 11
      for id <- cubes, do: assert(BezgelorData.Lore.creature_datacube(id), "#{id}")
    end

    test "the terrace: three Terrorantulas on their ways, a Soulbinder alone on his, the tester's groups pull together" do
      spawns = doc()["spawns"]
      on = fn way -> for %{"spline" => %{"id" => ^way}} = s <- spawns, do: s["creature_id"]["normal"] end
      for way <- [16_892, 16_914], do: assert(on.(way) == [28_801, 28_801, 28_801])
      assert on.(21_356) == [28_795]
      pack = fn id -> for %{"pack" => ^id} = s <- spawns, do: s["creature_id"]["normal"] end
      assert pack.("ssm-moldwood-31") == [30_208, 30_208]
      assert pack.("ssm-terrace-17") == [28_795, 28_665, 28_665]
      for {id, n} <- [{"ssm-terrace-18", 3}, {"ssm-terrace-19", 2}, {"ssm-terrace-20", 3}, {"ssm-terrace-10", 3}, {"ssm-terrace-21", 3}, {"ssm-terrace-22", 3}], do: assert(pack.(id) == List.duplicate(28_801, n))
    end

    test "every patrol of the data stands on its way" do
      for %{"spline" => %{"id" => id, "mode" => mode, "speed" => 3.0}} = spawn <- doc()["spawns"] do
        assert mode in [2, 8]
        {:ok, %{nodes: nodes}} = BezgelorData.Store.get_spline(id)
        [x, _, z] = spawn["position"]
        near = nodes |> Enum.map(&:math.sqrt((&1.position0 - x) ** 2 + (&1.position2 - z) ** 2)) |> Enum.min()
        assert near < 45.0, "#{spawn["id"]} is #{near} m from the nodes of #{id}"
      end
    end

    test "the walls of a boss room are open, shut in the fight, open after a wipe and after the kill" do
      zone = dungeon_zone()

      for {boss, walls} <- [{"shallaos", 3}, {"skash", 3}, {"rayna", 5}, {"ondu", 3}] do
        data = %{"boss" => boss}
        assert eventually(fn -> door_states(zone, {:walls, boss}) == List.duplicate(:open, walls) end, 3_000), "#{boss}: #{inspect(door_states(zone, {:walls, boss}))}"
        Instance.scripts(zone, {:signal_maps, "boss_engaged", data})
        assert eventually(fn -> door_states(zone, {:walls, boss}) == List.duplicate(:closed, walls) end, 3_000), "#{boss} fights"
        Instance.scripts(zone, {:signal_maps, "boss_reset", data})
        assert eventually(fn -> door_states(zone, {:walls, boss}) == List.duplicate(:open, walls) end, 3_000), "#{boss} reset"
        Instance.scripts(zone, {:signal_maps, "boss_engaged", data})
        Instance.scripts(zone, {:signal_maps, "boss_down", data})
        assert eventually(fn -> door_states(zone, {:walls, boss}) == List.duplicate(:open, walls) end, 3_000), "#{boss} down"
      end
    end

    for {wing, other, boss, area} <- [{:moldwood, :temple, "skash", 614}, {:temple, :moldwood, "rayna", 615}] do
      test "veteran: the vine doors open along the way of a #{wing} run, the other wing's stay shut" do
        wing = unquote(wing)
        zone = dungeon_zone(1, wing)
          open? = fn way -> Enum.all?(door_states(zone, {:way, way}), &(&1 == :open)) end
        ways = fn names -> Enum.map(names, &:"#{&1}") end
        to_wing = ways.(["approach_hub", "approach_#{wing}", "#{wing}_hub"])
        to_terrace = ways.(["#{wing}_terrace", "terrace_hub"])
        others = ways.(["approach_#{unquote(other)}", "#{unquote(other)}_hub", "#{unquote(other)}_terrace"])

        for way <- to_wing ++ to_terrace ++ others, do: assert(eventually(fn -> door_states(zone, {:way, way}) != [] end, 3_000))
        refute Enum.any?(to_wing ++ to_terrace ++ others, open?), "all shut until Shallaos is down"

        down(zone, "shallaos")
        assert eventually(fn -> Enum.all?(to_wing, open?) end, 3_000)
        refute Enum.any?(to_terrace ++ others, open?)

        Instance.scripts(zone, {:signal_maps, "entered", unquote(area)})
        down(zone, unquote(boss))
        assert eventually(fn -> Enum.all?(to_terrace, open?) end, 3_000)
        refute Enum.any?(others, open?)
        assert script_errors(zone) == []
      end
    end

    test "normal: the ways into the middle of the map stay shut until Ondu is down; Skash's pad brings him before them and opens none" do
      zone = dungeon_zone(0, :moldwood)
      open? = fn way -> Enum.all?(door_states(zone, {:way, way}), &(&1 == :open)) end
      hub = [:approach_hub, :moldwood_hub, :temple_hub, :terrace_hub]
      for way <- [:approach_moldwood, :moldwood_terrace | hub], do: assert(eventually(fn -> door_states(zone, {:way, way}) != [] end, 3_000))

      down(zone, "shallaos")
      assert eventually(fn -> open?.(:approach_moldwood) end, 3_000)
      Instance.scripts(zone, {:signal_maps, "entered", 614})
      down(zone, "skash")
      assert eventually(fn -> open?.(:moldwood_terrace) end, 3_000)
      assert eventually(fn -> creature_count(zone, 28_643, {3581.77, -727.21, -3552.24}, 3.0) == 1 end, 3_000), "the relic"
      assert eventually(fn -> creature_count(zone, 71_112, {3590.63, -727.37, -3545.5}, 3.0) == 1 end, 3_000), "Skash's pad"
      refute Enum.any?(hub, open?)
      player = join(zone, position: {3590.0, -727.0, -3545.0})
      pad = hd(creatures_of(zone, 71_112, {3590.63, -727.37, -3545.5}, 3.0)).entity.guid
      trigger(zone, "SanctuaryOfTheSwordmaiden", :on_activate, [%{guid: player, name: "p"}, %{guid: pad, creature_id: 71_112, position: {3590.6, -727.4, -3545.5}}, :activate])
      Process.sleep(300)
      refute Enum.any?(hub, open?)
      down(zone, "ondu")
      assert eventually(fn -> creature_count(zone, 71_113, {4033.42, -772.88, -2521.22}, 3.0) == 1 end, 3_000), "Ondu's pad"
      assert eventually(fn -> Enum.filter(hub, open?) == [:approach_hub, :moldwood_hub, :terrace_hub] end, 3_000), "the middle opens"
      assert script_errors(zone) == []
    end

    test "the scripts of a wing's creatures are attached once, though the wing is drawn as the map script loads" do
      # A Ravager heard each pulse of Call of Darkness twice, and fifty Peeps came for ten.
      bosses = [29_198, 29_254]
      scripts = for id <- bosses, {module, _} <- Enum.take(Registry.lookup(:creature, id), 1), do: bind(spec_for(id), module)

      zone =
        start_zone(
          scripts: [{:map, :all, Dungeon, nil} | scripts],
          instance: %{kind: :dungeon, owner: nil, difficulty: 0, defeated: []}
        )

      {world, instance} = zone
      state = :sys.get_state(Instance.via_tuple(world, instance))
      keys = for c <- Creatures.list(state.zone_creatures), c.entity.creature_id in bosses, do: Scripts.creature_keys(state.scripts, c.entity.guid)
      assert [[_one]] = keys
    end

    test "both wings are drawn" do
      drawn = for _ <- 1..40, do: Enum.random(Dungeon.wings())
      assert Enum.sort(Dungeon.wings()) == [:moldwood, :temple]
      assert length(Enum.uniq(drawn)) == 2
    end

    for {wing, boss, entry, boss_objective, way, inside, one_of, terrace} <- [
          {:moldwood, "skash", 614, 483, [493, 505], [639, 1504], [641, 497], 494},
          {:temple, "rayna", 615, 486, [1366], [504, 1503], [499, 503], 500}
        ] do
      test "a #{wing} run: the objectives open area by area, on to the relics' placing" do
        [wing, boss, entry, boss_objective, way, inside, one_of, terrace] =
          unquote(Macro.escape([wing, boss, entry, boss_objective, way, inside, one_of, terrace]))

        zone = dungeon_zone(0, wing)
        down(zone, "shallaos")
        assert eventually(fn -> all?(zone, [481, entry | way], :active) end, 3_000)
        assert status_of(zone, 479) == :succeeded
        assert all?(zone, [boss_objective, 613, 480, 482 | inside ++ one_of], :inactive), "nothing of the wing before its entry"

        # one member at the entry is enough
        player = join(zone, position: @entry[entry])
        assert eventually(fn -> status_of(zone, entry) == :succeeded end, 4_000), "the entry"
        assert eventually(fn -> all?(zone, [boss_objective | inside], :active) end, 3_000)
        assert Enum.count(one_of, &(status_of(zone, &1) == :active)) == 1, "one of the wing's objectives"
        assert all?(zone, [613, terrace], :inactive)

        down(zone, boss)
        assert eventually(fn -> all?(zone, [613, terrace], :active) end, 3_000)
        assert status_of(zone, boss_objective) == :succeeded
        assert status_of(zone, 480) == :inactive

        Instance.player_moved(zone, player, @entry[613], {0.0, 0.0, 0.0})
        assert eventually(fn -> all?(zone, [480, 629], :active) end, 4_000), "the terrace"
        assert Enum.count([501, 630, 496], &(status_of(zone, &1) == :active)) == 1
        down(zone, "ondu")
        assert eventually(fn -> status_of(zone, 480) == :succeeded end, 3_000)
        assert status_of(zone, 482) == :inactive, "the relics are not collected yet"

        # what no recorded tracker showed is not on ours
        assert Enum.all?([502, 627, 628, 2211, 5346], &(status_of(zone, &1) == nil))
        # normal has no boss challenge
        assert all?(zone, [1506, 2383, 2384, 2385, 2386, 2387], :inactive)
        assert script_errors(zone) == []
      end
    end

    test "bosses killed out of order: the run moves past their steps" do
      zone = dungeon_zone(0, :moldwood)
      down(zone, "ondu")
      down(zone, "skash")
      assert eventually(fn -> MapSet.equal?(dungeon_state(zone).downed, MapSet.new(["ondu", "skash"])) end, 3_000)
      assert dungeon_state(zone).stage == :start
      down(zone, "shallaos")
      assert eventually(fn -> all?(zone, [479, 614, 483, 613, 480], :succeeded) end, 3_000)
      assert dungeon_state(zone).stage == :ondu
      assert status_of(zone, 481) == :active
    end

    test "a tester's start at a boss brings his wing and passes what is before him" do
      zone = dungeon_zone(0, :moldwood)
      # 4 is Rayna in the instance data's list
      Instance.scripts(zone, {:signal_maps, "goto", %{boss: 4}})
      assert eventually(fn -> all?(zone, [479, 615], :succeeded) and all?(zone, [486, 504, 481], :active) end, 3_000)
      assert dungeon_state(zone).wing == :temple
      assert eventually(fn -> creature_count(zone, @rayna, {5040.0, -758.0, -3319.0}, 30.0) == 1 end, 3_000)
      # Ondu is before her in the list and not spawned: his step is passed once she is down, and the relics are complete with hers
      down(zone, "rayna")
      assert eventually(fn -> all?(zone, [486, 613, 480], :succeeded) end, 3_000)

      zone = dungeon_zone(0, :temple)
      Instance.scripts(zone, {:signal_maps, "goto", %{boss: 5}})
      assert eventually(fn -> all?(zone, [479, 486, 480, 481, 482, 655, 662], :succeeded) and status_of(zone, 492) == :active end, 3_000)
      assert eventually(fn -> creature_count(zone, @selene, {4248.0, -785.0, -3312.0}, 30.0) == 1 end, 3_000), "Selene"

      for {n, boss} <- Enum.with_index(doc()["encounters"], 1) |> Enum.map(fn {e, n} -> {n, e["id"]} end) do
        assert {{_, _, _}, yaw} = Dungeon.boss_start(n), boss
        assert is_float(yaw)
      end

      assert Dungeon.boss_start(13) == nil
    end

    test "a boss that falls leaves its relic (Shallaos Blood, Ondu Body, Skash Spirit, Rayna Mind) and the wing bosses a teleporter pad" do
      zone = dungeon_zone()
      Instance.scripts(zone, {:signal_maps, "boss_down", %{"boss" => "shallaos"}})
      assert eventually(fn -> creature_count(zone, 28_652, {4250.17, -800.76, -3903.15}, 3.0) == 1 end, 3_000), "the Blood relic"

      Instance.scripts(zone, {:signal_maps, "boss_down", %{"boss" => "ondu"}})
      assert eventually(fn -> creature_count(zone, 28_638, {4022.12, -773.05, -2523.4}, 3.0) == 1 end, 3_000), "the Body relic"
      assert eventually(fn -> creature_count(zone, 71_113, {4033.42, -772.88, -2521.22}, 3.0) == 1 end, 3_000), "the pad"

      player = join(zone, position: {4033.0, -773.0, -2550.0})
      pad = hd(creatures_of(zone, 71_113, {4039.0, -773.0, -2550.0}, 50.0)).entity.guid
      relic = hd(creatures_of(zone, 28_638, {4033.0, -773.0, -2550.0}, 50.0)).entity.guid
      trigger(zone, "SanctuaryOfTheSwordmaiden", :on_activate, [%{guid: player, name: "p"}, %{guid: pad, creature_id: 71_113, position: {0.0, 0.0, 0.0}}, :activate])
      trigger(zone, "SanctuaryOfTheSwordmaiden", :on_activate, [%{guid: player, name: "p"}, %{guid: relic, creature_id: 28_638, position: {0.0, 0.0, 0.0}}, :activate])
      assert eventually(fn -> creatures_of(zone, 28_638, {4033.0, -773.0, -2550.0}, 50.0) == [] end, 3_000), "the relic is taken"
    end

    test "Skash's prisoner stands at WL32477 with challenge 1504 from the moment the group is in the Moldwood; Skash down takes it away" do
      zone = dungeon_zone()
      down(zone, "shallaos")
      Instance.scripts(zone, {:signal_maps, "entered", 614})
      assert eventually(fn -> creature_count(zone, 52_539, {3584.0, -728.6, -3458.7}, 5.0) == 1 end, 3_000), "the prisoner"
      assert eventually(fn -> status_of(zone, 1504) == :active end, 2_000)
      down(zone, "skash")
      assert eventually(fn -> creature_count(zone, 52_539, {3584.0, -728.6, -3458.7}, 5.0) == 0 end, 3_000)
    end

    test "a Soul Spore is taken up, thrown from its bar at a Gorger and advances objective 497; an ally catches one and throws it on" do
      zone = dungeon_zone()
      Instance.scripts(zone, {:signal_maps, "goal_corruptors", nil})
      down(zone, "shallaos")
      Instance.scripts(zone, {:signal_maps, "entered", 614})
      assert eventually(fn -> status_of(zone, 641) == :active end, 3_000)
      assert status_of(zone, 497) == :inactive

      # a GM changes the drawn objective of a run that is in the Moldwood
      Instance.scripts(zone, {:signal_maps, "goal_spores", nil})
      assert eventually(fn -> status_of(zone, 497) == :active and status_of(zone, 641) == :inactive end, 3_000)
      at = {12.0, 0.0, 10.0}
      gorger_at = {10.0, 0.0, -10.0}
      player = join(zone, position: {10.0, 0.0, 10.0})
      Instance.scripts(zone, {:signal_maps, :spawn, {43_138, gorger_at, 40}})
      Instance.scripts(zone, {:signal_maps, :spawn, {70_947, at, 40}})
      lies? = fn -> creature_count(zone, 70_947, at, 5.0) == 1 end
      count = fn -> Enum.find_value(public_events(zone)[166].objective_states, &(&1.id == 497 and &1.count)) end
      assert eventually(fn -> creature_count(zone, 43_138, gorger_at, 5.0) == 1 and lies?.() end, 3_000)

      take = fn ->
        spore = hd(creatures_of(zone, 70_947, at, 5.0)).entity
        trigger(zone, "SanctuaryOfTheSwordmaiden", :on_activate, [%{guid: player, name: "p"}, %{guid: spore.guid, creature_id: 70_947, position: spore.position}, :activate])
        assert eventually(fn -> not lies?.() and Map.has_key?(dungeon_state(zone).spores, player) end, 3_000), "taken up"
        assert eventually(fn -> 80_449 in held(zone, player) end, 3_000), "its aura"
      end

      assert [{BezgelorWorld.Scripts.SanctuaryOfTheSwordmaiden.ThrowSoulSpore, _}] = Registry.lookup(:spell, 80_450)
      # the aura brings the bar whose first button is the throw
      take.()
      assert {6, 80_450} = BezgelorData.Store.action_bar_shortcut(1640, 0)
      assert creature_count(zone, 43_138, gorger_at, 5.0) == 1, "taking one up destroys nothing"

      state_of = fn -> :sys.get_state(Instance.via_tuple(elem(zone, 0), elem(zone, 1))) end
      rooted? = fn guid -> Enum.any?(state_of.().player_info[guid][:auras] || %{}, fn {_, aura} -> aura[:cc_state] == 2 end) end
      face = fn guid, yaw -> Instance.update_entity(zone, guid, &%{&1 | rotation: {yaw, 0.0, 0.0}}) end
      assert rooted?.(player), "\"You are rooted.\""
      # the client takes up a state only when its own row of the effect names it
      assert [%{effect_id: row}] = for({_, %{cc_state: 2} = aura} <- state_of.().player_info[player].auras, do: aura)
      assert %{dataBits00: 2, effectType: 4} = Enum.find(BezgelorData.Store.get_spell4_effects(25_781), &(&1.id == row))
      refute Enum.any?(BezgelorData.Store.get_spell4_effects(80_449), &(&1.effectType == 4 and &1[:dataBits00] == 2))

      # thrown the other way, to an ally 20 m off, 3 m beside its line: they hold it next, and its thrower cannot take it back
      ally = join(zone, id: 7_705, position: {13.0, 0.0, 30.0})
      face.(player, :math.pi())
      Instance.scripts(zone, {:signal_maps, "spore_thrown", %{player: player, hit: []}})
      assert eventually(fn -> 80_449 not in held(zone, player) and not rooted?.(player) end, 1_000), "free again"
      assert eventually(fn -> 80_472 in held(zone, player) end, 1_000), "the Residual Essence"
      assert eventually(fn -> 80_449 in held(zone, ally) and rooted?.(ally) end, 5_000), "caught"
      refute lies?.()
      assert creature_count(zone, 70_958, {13.0, 0.0, 30.0}, 60.0) == 0
      assert Map.keys(dungeon_state(zone).spores) == [ally]

      # back at its thrower, who is still under the Residual Essence: nobody catches it, and it lies in its place again
      face.(ally, :math.pi())
      Instance.update_entity(zone, player, &%{&1 | position: {13.0, 0.0, 60.0}})
      Instance.scripts(zone, {:signal_maps, "spore_thrown", %{player: ally, hit: []}})
      assert eventually(fn -> 80_449 not in held(zone, ally) end, 1_000)
      assert eventually(fn -> creature_count(zone, 70_958, {13.0, 0.0, 60.0}, 6.0) == 1 end, 5_000), "it waits where it came down"
      assert 80_449 not in held(zone, player)
      Instance.update_entity(zone, player, &%{&1 | position: {10.0, 0.0, 10.0}})
      face.(player, 0.0)
      assert eventually(lies?, 15_000), "it lies there again"

      # a holder who dies drops it and is held no longer
      take.()
      trigger(zone, "SanctuaryOfTheSwordmaiden", :on_unit_death, [%{type: :player, guid: player}, nil])
      assert eventually(fn -> lies?.() and not rooted?.(player) and 80_449 not in held(zone, player) end, 2_000), "dropped"

      # the throw itself, the button's own cast, towards the Gorger
      take.()
      # (without a selected unit the client names the player: the Spore flies, not its thrower)
      assert 80_476 not in for(%{dataBits00: id, effectType: 26} <- BezgelorData.Store.get_spell4_effects(80_450), do: id)
      stood = :sys.get_state(Instance.via_tuple(elem(zone, 0), elem(zone, 1))).entities[player].position
      assert :cast = Instance.bar_button(zone, player, %{index: 0, set: 7, target: player, position: gorger_at, client_cast_id: 1})
      assert eventually(fn -> creature_count(zone, 70_958, {10.0, 4.0, 0.0}, 15.0) == 1 end, 3_000), "it is in the air"
      assert eventually(fn -> creature_count(zone, 43_138, gorger_at, 5.0) == 0 end, 6_000), "the Gorger is destroyed"
      assert eventually(fn -> creature_count(zone, 70_958, gorger_at, 40.0) == 0 end, 3_000), "the flying Spore is gone"
      assert :sys.get_state(Instance.via_tuple(elem(zone, 0), elem(zone, 1))).entities[player].position == stood
      assert eventually(fn -> count.() == 1 end, 3_000), "497 advanced"
      refute lies?.()
      assert script_errors(zone) == []
    end

    test "the boss challenges (veteran) open with the pull, are lost to the spell they name and won by the kill; a miss is no loss" do
      zone = dungeon_zone(1, :temple)
      assert eventually(fn -> status_of(zone, 1506) == :active end, 3_000)
      assert public_events(zone)[166].thresholds == [3800, 5000, 7100]
      player = join(zone, position: {0.0, 0.0, 0.0}, health: 50)
      Instance.scripts(zone, {:signal_maps, :spawn, {56_572, {5.0, 0.0, 0.0}, 40}})
      caster = eventually(fn -> with [c | _] <- creatures_of(zone, 56_572, {5.0, 0.0, 0.0}, 3.0), do: c.entity.guid end, 3_000)
      cast = fn spell, hit -> trigger(zone, "SanctuaryOfTheSwordmaiden", :on_creature_spell, [%{guid: caster}, spell, hit]) end

      # not open yet: nothing to lose
      cast.(54_394, [player])
      Process.sleep(200)
      assert status_of(zone, 2384) == :inactive

      for {boss, challenge, spell} <- [{"rayna", 2384, 54_394}, {"ondu", 2385, 42_424}, {"skash", 2386, 42_151}] do
        Instance.scripts(zone, {:signal_maps, "boss_engaged", %{"boss" => boss}})
        assert eventually(fn -> status_of(zone, challenge) == :active end, 3_000), "#{challenge} opens"
        cast.(spell, [])
        refute lost?(zone, challenge), "a spell that hit nobody"
        cast.(spell, [player])
        assert eventually(fn -> lost?(zone, challenge) end, 3_000), "#{challenge} lost"
      end

      Instance.scripts(zone, {:signal_maps, "boss_engaged", %{"boss" => "shallaos"}})
      assert eventually(fn -> status_of(zone, 2383) == :active end, 3_000)
      down(zone, "shallaos")
      assert eventually(fn -> status_of(zone, 2383) == :succeeded end, 3_000), "won by the kill"

      Instance.scripts(zone, {:signal_maps, "entered", 615})
      assert eventually(fn -> status_of(zone, 1503) == :active end, 3_000)
      cast.(43_610, [player])
      assert eventually(fn -> lost?(zone, 1503) end, 3_000), "burned by a Totem of Flame"

      refute lost?(zone, 1506)
      Instance.scripts(zone, {:signal_maps, :hurt, {5_000, nil}})
      assert eventually(fn -> lost?(zone, 1506) end, 3_000), "1506 lost"
      assert eventually(fn -> dungeon_state(zone).deaths == 1 end, 2_000)
    end

    test "normal has no boss challenge: a pull opens none, a death loses none" do
      zone = dungeon_zone(0, :temple)
      _player = join(zone, position: {0.0, 0.0, 0.0}, health: 50)
      for boss <- ~w(shallaos rayna ondu selene), do: Instance.scripts(zone, {:signal_maps, "boss_engaged", %{"boss" => boss}})
      Instance.scripts(zone, {:signal_maps, :hurt, {5_000, nil}})
      assert eventually(fn -> dungeon_state(zone).deaths == 1 end, 3_000)
      assert all?(zone, [1506, 2383, 2384, 2385, 2387], :inactive)
    end

    test "1503 is won when Rayna falls: a Totem of Flame's Righteous Fire after that does not lose it" do
      zone = dungeon_zone(0, :temple)
      down(zone, "shallaos")
      Instance.scripts(zone, {:signal_maps, "entered", 615})
      assert eventually(fn -> status_of(zone, 1503) == :active end, 3_000)
      player = join(zone, position: {0.0, 0.0, 0.0}, health: 50)
      Instance.scripts(zone, {:signal_maps, :spawn, {56_572, {5.0, 0.0, 0.0}, 40}})
      caster = eventually(fn -> with [c | _] <- creatures_of(zone, 56_572, {5.0, 0.0, 0.0}, 3.0), do: c.entity.guid end, 3_000)

      Instance.scripts(zone, {:signal_maps, "boss_down", %{"boss" => "rayna"}})
      assert eventually(fn -> "rayna" in script_state(zone, "SanctuaryOfTheSwordmaiden").downed end, 3_000)
      trigger(zone, "SanctuaryOfTheSwordmaiden", :on_creature_spell, [%{guid: caster}, 43_610, [player]])
      Process.sleep(300)
      assert status_of(zone, 1503) == :succeeded
    end

    test "Don't Blink (2387) is lost when Lights Out! ends with no Effigy answered, kept when one is" do
      zone = dungeon_zone(1)
      Instance.scripts(zone, {:signal_maps, "boss_engaged", %{"boss" => "selene"}})
      assert eventually(fn -> status_of(zone, 2387) == :active end, 3_000)

      Instance.scripts(zone, {:signal_maps, "lights_out", %{"boss" => "selene"}})
      Instance.scripts(zone, {:signal_maps, "effigy_down", %{by: :kill}})
      Instance.scripts(zone, {:signal_maps, "lights_out_end", %{"boss" => "selene"}})
      Process.sleep(300)
      refute lost?(zone, 2387), "an Effigy was killed"

      Instance.scripts(zone, {:signal_maps, "lights_out", %{"boss" => "selene"}})
      Instance.scripts(zone, {:signal_maps, "lights_out_end", %{"boss" => "selene"}})
      assert eventually(fn -> lost?(zone, 2387) end, 3_000), "2387 lost"
    end
  end

  @wave_sizes %{1 => 3, 2 => 4, 3 => 3, 4 => 2}

  describe "the Spiritual Revival" do
    test "the hub's air orbs throw a player on foot, and the second of a row throws on from the first's flight" do
      row = for %{"id" => "ssm-orb-2-" <> _, "position" => [x, y, z]} <- doc()["spawns"], do: {x, y, z}
      assert [{x1, y1, z1} = first, {x2, y2, z2} = second] = row
      assert %{spell4_id: 43_331, kind: "trampoline"} = BezgelorWorld.Zone.SpeedPads.record(43_514)
      # the throw is the spell's ForcedMove 11, an arc along the player's facing, 25 m far and 10 m high
      assert [%{targetFlags: _, dataBits01: far, dataBits06: high}] =
               for(e <- BezgelorData.Store.get_spell4_effects(43_331), e.effectType == 3, e.dataBits00 == 11, do: e)

      metres = fn bits -> with(<<v::float-32>> <- <<bits::32>>, do: v) end
      assert {metres.(far), metres.(high)} == {25.0, 10.0}
      # the second hangs inside the first's arc, which starts where the player enters the trigger
      assert y2 - y1 < 10.0 + BezgelorWorld.Zone.SpeedPads.radius(43_514) and :math.sqrt((x2 - x1) ** 2 + (z2 - z1) ** 2) < 25.0

      # the dungeon's own zone, with the orbs where the data has them
      zone =
        start_zone(
          world_id: 1271,
          instance_id: 870_000 + System.unique_integer([:positive]),
          instance: %{kind: :dungeon, owner: nil, difficulty: 0, defeated: []}
        )

      assert creature_count(zone, 43_514, first, 20.0) == 2
      player = join(zone, position: {x1, y1, z1 + 9.0})
      collect_packets(300)

      # what each cast hands the client: the units whose ForcedMove 11 it lists
      support = BezgelorWorld.Spell.SupportEffects
      :erlang.trace_pattern({support, :apply, 9}, [{[3 | List.duplicate(:_, 8)], [], [{:return_trace}]}], [])
      :erlang.trace(GenServer.whereis(Instance.via_tuple(elem(zone, 0), elem(zone, 1))), true, [:call])
      on_exit(fn -> :erlang.trace_pattern({support, :apply, 9}, false, []) end)

      for at <- [first, second] do
        Instance.player_moved(zone, player, at, nil)
        await_packet(:server_spell_go, 5_000)
        assert_receive {:trace, _, :return_from, {^support, :apply, 9}, {targets, _, _}}, 5_000
        assert [{^player, [%{entry: %{spellId: 43_331, dataBits00: 11}}]}] = for(t <- targets, do: {t.unit.guid, t.effects})
      end

      assert script_errors(zone) == []
    end

    test "the third relic takes the air orbs away, and from then on the dead wake beside the holders" do
      zone = dungeon_zone()
      join(zone, position: {4243.0, -818.0, -2985.0})
      Instance.scripts(zone, {:signal_maps, :spawn, {43_514, {4243.0, -818.0, -2993.0}, 1}})
      assert eventually(fn -> creature_count(zone, 43_514, {4243.0, -818.0, -2993.0}, 5.0) == 1 end, 3_000)
      down(zone, "shallaos")
      down(zone, "ondu")
      activity(zone, {:advance, 166, 481, 3})
      assert eventually(fn -> status_of(zone, 482) == :active end, 3_000)
      activity(zone, {:advance, 166, 482, 2})
      Process.sleep(300)
      assert creature_count(zone, 43_514, {4243.0, -818.0, -2993.0}, 5.0) == 1
      activity(zone, {:advance, 166, 482, 1})
      assert eventually(fn -> creature_count(zone, 43_514, {4243.0, -818.0, -2993.0}, 5.0) == 0 end, 3_000)

      # where one who falls at the terrace's side of the middle wakes
      wakes = fn done ->
        {:ok, location, _} = BezgelorWorld.HoloCrypt.instance(%{world_id: 1271, position: {4168.0, -880.0, -3105.0}}, &(&1 in done))
        location.position
      end

      assert wakes.([]) == Instances.start(doc()).position
      assert wakes.([479]) == {4259.54, -799.45, -3886.19}
      assert wakes.([479, 483, 480]) == {4230.0, -813.8, -2950.0}
      assert wakes.([479, 483, 480, 482]) == {4190.0, -786.0, -3433.0}
    end

    test "who falls between the platforms dies on the way down, whatever threw them; the lowest floor of the dungeon is safe" do
      zone = dungeon_zone()
      health = fn guid -> elem(Instance.get_entity(zone, guid), 1).health end
      walker = join(zone, position: {4182.5, -841.2, -4151.8})
      faller = join(zone, id: 7_002, position: {4175.0, -818.0, -3105.0})
      Process.sleep(1_200)
      assert health.(faller) > 0
      Instance.player_moved(zone, faller, {4168.0, -880.0, -3105.0}, nil)
      assert eventually(fn -> health.(faller) == 0 end, 3_000), "dead on the way down"
      assert health.(walker) > 0
      assert eventually(fn -> dungeon_state(zone).deaths == 1 end, 2_000)
      assert script_errors(zone) == []
    end

    test "each of the four holders takes one relic: one used twice counts once, three of them start the ritual" do
      zone = dungeon_zone()
      player = join(zone, position: {4162.0, -787.0, -3441.0})
      down(zone, "shallaos")
      down(zone, "ondu")
      activity(zone, {:advance, 166, 481, 3})
      assert eventually(fn -> status_of(zone, 482) == :active end, 3_000)

      for %{"creature_id" => %{"normal" => 28_459}, "position" => [x, y, z], "quest_checklist_idx" => entry} <- doc()["spawns"],
          do: Instance.scripts(zone, {:signal_maps, :holder, {{x, y, z}, entry}})

      holders = creatures_of(zone, 28_459, {4159.0, -787.0, -3441.0}, 30.0)
      assert length(holders) == 4
      [one, two, three, _] = Enum.map(holders, & &1.entity.guid)
      placed = fn -> Enum.find_value(public_events(zone)[166].objective_states, &if(&1.id == 482, do: &1.count)) end

      use = fn unit, cast ->
        Instance.activate_unit(zone, player, unit, :cast, cast)
        Process.sleep(2_800)
      end

      use.(one, 1)
      assert placed.() == 1
      use.(one, 2)
      assert placed.() == 1, "its relic is in it"
      use.(two, 3)
      assert status_of(zone, 482) == :active
      use.(three, 4)
      assert eventually(fn -> status_of(zone, 482) == :succeeded and public_events(zone)[202] != nil end, 3_000)
    end

    test "placing the relics starts the ritual; speaking to the Echo begins four waves, each cleared wave gives a buff, the last ends it and Selene arrives" do
      Bezgelor.Events.TestHelpers.subscribe([:instance_completed])
      zone = dungeon_zone()
      player = join(zone, position: {4170.0, -787.0, -3445.0})
      # the steps before it: Shallaos, the relics taken and placed
      down(zone, "shallaos")
      for id <- [481, 482], do: activity(zone, {:advance, 166, id, 3})
      assert eventually(fn -> all?(zone, [479, 481, 482], :succeeded) end, 3_000)
      Instance.scripts(zone, {:signal_maps, :spawn, {29_562, {4165.5, -786.6, -3427.7}, 40}})
      assert eventually(fn -> creature_count(zone, 29_562, {4165.5, -786.6, -3427.7}, 10.0) == 1 end, 3_000)

      Instance.scripts(zone, {:signal_maps, "relics_placed", nil})
      assert eventually(fn -> public_events(zone)[202] end, 3_000), "the ritual event started"
      Instance.scripts(zone, {:signal_maps, "echo_spoken", nil})
      # the Echo kneels and channels through it
      assert_action(zone, {:cast, {:creature_id, 29_562}, 33_857, :self}, 3_000)
      assert await_spell_start(33_857, 3_000)

      for n <- 1..4 do
        # the wave's creatures are the holdout copies (No XP), at the waves' places
        expected = @wave_sizes[n]
        assert eventually(fn -> length(wave_creatures(zone)) >= expected end, 5_000), "wave #{n}: #{expected} creatures, got #{inspect(wave_creatures(zone) |> Enum.map(& &1.entity.creature_id))}"

        assert length(wave_creatures(zone)) == expected
        for c <- wave_creatures(zone), do: damage(zone, c.entity.guid, player, 1_000_000_000)
        buff = Enum.at([81_636, 81_637, 81_638, 81_639], n - 1)
        assert eventually(fn -> Enum.any?(actions(zone), &match?({_, {:apply_aura, ^player, ^buff}}, &1)) end, 5_000),
               "wave #{n} cleared? #{inspect(script_state(zone, "SanctuaryOfTheSwordmaiden"), limit: 20)} #{inspect(script_errors(zone), limit: 3)}"
      end

      # nobody waited for a totem: each wave came as the one before it was down
      assert eventually(fn -> match?(%{status: :success}, public_events(zone)[202]) end, 3_000), "the ritual is done"
      assert eventually(fn -> status_of(zone, 655) == :succeeded end, 3_000), "objective 655"
      assert status_of(zone, 2212) == :succeeded, "no wave was standing when its totem finished"

      assert eventually(
               fn -> creature_count(zone, 29_562, {4165.5, -786.6, -3427.7}, 10.0) == 0 end,
               3_000
             ),
             "the Echo is Selene now"

      # her escort: the freed Selene starts in the hub, her door opens, and at the end of the walk she is the corrupted one
      assert eventually(fn -> status_of(zone, 662) == :active end, 3_000), "objective 662"
      assert eventually(fn -> creature_count(zone, 29_479, {4179.0, -787.0, -3444.0}, 15.0) == 1 end, 3_000), "the freed Selene"
      assert_action(zone, {:door, {:spawned, :sanctum_door}, :open})
      assert creature_count(zone, @selene, {4248.0, -785.0, -3312.0}, 30.0) == 0
      assert_action(zone, {:follow_spline, {:spawned, :spirit}, 8761, 6.0}, 5_000)
      assert eventually(fn -> creature_count(zone, 29_479, {4195.9, -787.0, -3449.7}, 8.0) == 1 end, 8_000), "she is on her way"
      trigger(zone, "SanctuaryOfTheSwordmaiden", :on_timer, [{:walk, 1}, nil])
      assert_action(zone, {:follow_spline, {:spawned, :spirit}, 8762, 6.0})
      # at the sword: she tries to cleanse the Sanctuary, and fails
      trigger(zone, "SanctuaryOfTheSwordmaiden", :on_timer, [{:walk, 2}, nil])
      await_spell_start(64_816, 3_000)
      assert_action(zone, {:say, {:spawned, :spirit}, {:line, 545_694}}, 7_000)
      assert status_of(zone, 662) == :active
      trigger(zone, "SanctuaryOfTheSwordmaiden", :on_timer, [:sword_fails, nil])
      await_spell_start(64_823, 3_000)
      trigger(zone, "SanctuaryOfTheSwordmaiden", :on_timer, [:corrupted, nil])
      assert eventually(fn -> status_of(zone, 662) == :succeeded and status_of(zone, 492) == :active end, 3_000)
      assert eventually(fn -> creature_count(zone, @selene, {4248.0, -785.0, -3312.0}, 5.0) == 1 end, 4_000), "Selene arrives"
      assert eventually(fn -> creature_count(zone, 29_479, {4240.0, -785.0, -3400.0}, 200.0) == 0 end, 3_000)
    end

    test "a wave comes all the way from its places to the group at the holders" do
      zone = dungeon_zone()
      at = {4170.0, -787.0, -3445.0}
      join(zone, position: at)
      begin_revival(zone)
      assert eventually(fn -> length(wave_creatures(zone)) == 3 end, 5_000)
      wave = for c <- wave_creatures(zone), do: c.entity.guid

      near = fn guid ->
        {x, _, z} = Instance.get_creature(zone, guid).entity.position
        :math.sqrt((x - elem(at, 0)) ** 2 + (z - elem(at, 2)) ** 2) < 12.0
      end

      assert eventually(fn -> Enum.any?(wave, near) end, 12_000),
             "none came: #{inspect(for g <- wave, do: Instance.get_creature(zone, g).entity.position)}"

      assert script_errors(zone) == []
    end

    test "a wave still standing when its totem charges hurts the Echo, who cannot die, and loses 2212" do
      zone = dungeon_zone()
      player = join(zone, position: {4170.0, -787.0, -3445.0})
      Instance.scripts(zone, {:signal_maps, :spawn, {29_562, {4165.5, -786.6, -3427.7}, 40}})
      assert eventually(fn -> creature_count(zone, 29_562, {4165.5, -786.6, -3427.7}, 10.0) == 1 end, 3_000)
      echo = hd(creatures_of(zone, 29_562, {4165.5, -786.6, -3427.7}, 10.0)).entity
      before = Instance.get_creature(zone, echo.guid).entity.health

      Instance.scripts(zone, {:signal_maps, "relics_placed", nil})
      assert eventually(fn -> public_events(zone)[202] end, 3_000)
      Instance.scripts(zone, {:signal_maps, "echo_spoken", nil})
      assert eventually(fn -> length(wave_creatures(zone)) >= 3 end, 5_000)

      trigger(zone, "SanctuaryOfTheSwordmaiden", :on_timer, [{:charge, 1}, nil])
      assert eventually(fn -> lost?(zone, 2212) end, 3_000), "2212 lost"
      assert eventually(fn -> Instance.get_creature(zone, echo.guid).entity.health < before end, 3_000), "the Echo was hurt"
      assert Instance.get_creature(zone, echo.guid).entity.health >= 1
      _ = player
    end
  end

  # "[Dungeon] Scour the Sanctuary" (9742 Exile, 9743 Dominion) and the daily "Dungeon: Prime Sanctuary of the
  # Swordmaiden" (9849, 9850): "Help Spiritmother Selene's Echo cleanse the Sanctuary", then "Defeat Spiritmother
  # Selene the Corrupted". The first step names no unit, group or place, so nothing did it (GitHub #1663).
  describe "the quests about the Sanctuary" do
    setup do
      MemoryStore.reset(@holder)
      on_exit(fn -> MemoryStore.reset(@holder) end)
      :ok
    end

    for {quest, faction, difficulty, name} <- [
          {9742, 167, 0, "Scour the Sanctuary (Exile)"},
          {9743, 166, 0, "Scour the Sanctuary (Dominion)"},
          {9849, 167, 1, "Prime Sanctuary (Exile)"},
          {9850, 166, 1, "Prime Sanctuary (Dominion)"}
        ] do
      test "#{name}: the Spiritual Revival does the Echo's step, Selene's defeat the last one" do
        hold(unquote(quest))
        zone = dungeon_zone(unquote(difficulty))
        player = join_holder(zone, unquote(faction))

        begin_revival(zone)
        for n <- 1..3, do: clear_wave(zone, player, n)
        assert steps(unquote(quest)) == [0, 0], "nothing is done before the ritual's end"

        clear_wave(zone, player, 4)

        assert eventually(fn -> steps(unquote(quest)) == [1, 0] end, 5_000),
               "the ritual's end: #{inspect(steps(unquote(quest)))}"

        defeat_selene(zone, player, if(unquote(difficulty) == 1, do: @selene_vet, else: @selene))

        assert eventually(
                 fn -> match?(%{objectives: [1, 1], state: 2}, held(unquote(quest))) end,
                 5_000
               ),
               "Selene down: #{inspect(held(unquote(quest)))}"

        assert script_errors(zone) == []
      end
    end

    # A replacement, a player whose connection dropped as the ritual ended, one who takes the call after it: the
    # ritual is not done twice in a run, and Selene's step waits for the Echo's.
    test "who comes in after the ritual gets the Echo's step, and Selene still has to be defeated" do
      zone = dungeon_zone()
      group = join(zone, position: {4241.0, -793.9, -3330.0}, character: [level: 50])
      begin_revival(zone)
      for n <- 1..4, do: clear_wave(zone, group, n)
      hold(9742)

      late = join_holder(zone)

      assert eventually(fn -> steps(9742) == [1, 0] end, 5_000),
             "on entry: #{inspect(steps(9742))}"

      defeat_selene(zone, late)

      assert eventually(fn -> match?(%{objectives: [1, 1], state: 2}, held(9742)) end, 5_000),
             "Selene down: #{inspect(held(9742))}"

      assert script_errors(zone) == []
    end

    test "who comes in before the ritual ends does not get the step on entry" do
      zone = dungeon_zone()
      group = join(zone, position: {4241.0, -793.9, -3330.0}, character: [level: 50])
      begin_revival(zone)
      for n <- 1..3, do: clear_wave(zone, group, n)
      hold(9742)

      join_holder(zone)
      clear_wave(zone, group, 4, fn -> assert steps(9742) == [0, 0] end)
      assert eventually(fn -> steps(9742) == [1, 0] end, 5_000)
    end

    test "who takes the quest after the ritual gets the Echo's step with it" do
      zone = dungeon_zone()
      holder = join_holder(zone)
      begin_revival(zone)
      for n <- 1..4, do: clear_wave(zone, holder, n)
      assert held(9742) == nil

      Instance.quest_accept(zone, holder, 9742)

      assert eventually(fn -> steps(9742) == [1, 0] end, 5_000),
             "on accept: #{inspect(held(9742))}"

      assert %{state: 1} = held(9742)
      assert script_errors(zone) == []
    end

    test "the two dailies are handed out" do
      for {quest, faction, race} <- [{9849, 167, 1}, {9850, 166, 1}] do
        refute UnservedDailies.unserved?(quest)

        ctx = %{
          visible_creatures: MapSet.new(Relations.givers(quest)),
          level: 50,
          race: race,
          class: 1,
          faction: faction,
          meets_prerequisite: fn _ -> true end,
          item: nil,
          now: ~U[2026-12-22 12:00:00Z]
        }

        assert {:ok, log, _} = QuestLog.accept(QuestLog.new(), quest, ctx)
        assert QuestLog.quest_state(log, quest) == QuestLog.state(:accepted)
      end
    end
  end

  defp held(quest), do: get_in(MemoryStore.dump(@holder), [:quests, quest])
  defp steps(quest), do: held(quest)[:objectives]

  defp hold(quest),
    do:
      MemoryStore.save_quest(@holder, %{
        id: quest,
        state: 1,
        flags: 0,
        objectives: [0, 0],
        reset: nil
      })

  defp join_holder(zone, faction \\ 167) do
    join(zone,
      id: @holder,
      position: {4241.0, -793.9, -3330.0},
      character: [level: 50, faction_id: faction]
    )
  end

  # Her walk from the hub and the sword (62 s) are not waited for.
  defp defeat_selene(zone, player, creature_id \\ @selene) do
    trigger(zone, "SanctuaryOfTheSwordmaiden", :on_timer, [:corrupted, nil])

    boss =
      eventually(
        fn -> List.first(creatures_of(zone, creature_id, {4241.0, -793.9, -3316.5}, 30.0)) end,
        5_000
      )

    assert boss, "Selene arrives"
    damage(zone, boss.entity.guid, player, 1_000_000_000)
  end

  defp begin_revival(zone) do
    Instance.scripts(zone, {:signal_maps, "relics_placed", nil})
    assert eventually(fn -> public_events(zone)[202] end, 3_000), "the ritual event started"
    Instance.scripts(zone, {:signal_maps, "echo_spoken", nil})
  end

  # Wave `n` comes and is killed, which charges its totem and brings the next.
  defp clear_wave(zone, player, n, before_it_is_down \\ fn -> :ok end) do
    assert eventually(fn -> length(wave_creatures(zone)) >= @wave_sizes[n] end, 5_000),
           "wave #{n}"

    before_it_is_down.()
    wave = for c <- wave_creatures(zone), do: c.entity.guid
    for guid <- wave, do: damage(zone, guid, player, 1_000_000_000)

    assert eventually(
             fn -> not Enum.any?(wave_creatures(zone), &(&1.entity.guid in wave)) end,
             5_000
           ),
           "wave #{n} is down"
  end

  defp wave_creatures(zone) do
    ids =
      for {_, kinds} <- Dungeon.waves(),
          {normal, veteran, _} <- kinds,
          id <- [normal, veteran],
          do: id

    zone
    |> Instance.creatures_in_range({4252.0, -786.0, -3465.0}, 100.0, true)
    |> Enum.filter(&(&1.entity.creature_id in ids and &1.entity.health > 0))
  end

  describe "the end: Selene down" do
    test "the event completes, the timer bonus holds in time, the medal and instance.completed carry the points" do
      Bezgelor.Events.TestHelpers.subscribe([:instance_completed])
      zone = dungeon_zone()
      _player = join(zone, position: {0.0, 0.0, 0.0})
      Instance.scripts(zone, {:signal_maps, "boss_down", %{"boss" => "selene"}})

      assert eventually(fn -> public_events(zone)[166].status == :success end, 5_000), "the event did not complete"
      assert eventually(fn -> status_of(zone, 3204) == :succeeded end, 2_000), "timer bonus"
      assert eventually(fn -> status_of(zone, 492) == :succeeded end, 2_000), "Selene's objective"
      assert_receive {:event, :instance_completed, %{world_id: _, medal: medal, medal_points: points, deaths: 0, outcome: "success"}}, 5_000
      assert points >= 400 + 2200 and medal in 0..3
    end
  end
end
