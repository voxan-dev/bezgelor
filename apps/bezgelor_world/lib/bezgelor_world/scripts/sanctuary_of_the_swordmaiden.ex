defmodule BezgelorWorld.Scripts.SanctuaryOfTheSwordmaiden do
  @moduledoc """
  The Sanctuary of the Swordmaiden (world 1271, a dungeon): what the bosses'
  encounter scripts (`sanctuary-of-the-swordmaiden.json`, `Script.Encounter`) do
  not do by themselves. Runs once per instance. Research and the label of every
  value: `docs/research/2026-10-12-sanctuary.md`,
  `docs/dungeons/sanctuary-of-the-swordmaiden.md`.

    * starts public event 166 "The Sanctuary Defiled" (medals by points) and runs it as retail did after free-to-play:
      Shallaos, **one of two wings** (the Moldwood Corruption with Skash or the Temple of the Life-Speaker with Rayna,
      drawn when the instance is made), the Lifeweaver Terrace with Ondu, the three relics, the Spiritual Revival,
      Selene's escort, Selene. The wing that was not drawn is empty. The objectives of an area open when the group gets
      there (`stage/3`): its miniboss, one of its gather or kill objectives, drawn too. A GM picks the wing with
      `!script signal wing_moldwood` or `wing_temple` before Shallaos dies, and the Moldwood's drawn
      objective with `goal_spores` (497) or `goal_corruptors` (641) at any time;
    * the **relics**: a boss that falls leaves its Torine Spirit-Relic (Shallaos
      Blood, Ondu Body, Skash Spirit, Rayna Mind); activating one is objective 481
      (a run has three), the holder in the hub takes them (482);
      a teleporter pad (71112..71114) appears where a wing boss fell and takes
      the player out of the room, to the wing's side of the vine door into the middle (its own activation spell);
    * the **Spiritual Revival** (event 202): placing the relics starts it; speaking
      to Selene's Echo begins four waves of the Revival (holdout creatures),
      each as the one before it is down; a wave still standing after 50 s
      hurts the Echo (she cannot die) and the next comes all the same; each cleared wave gives the
      group a buff; with all four totems charged and the last wave down the
      ritual is done and objective 655 completes;
    * the **escort** (662): the freed Selene walks from the hub through the door of her room, which opens for her; there she
      tries to cleanse the Sanctuary with the Blademother's sword, and 26 s later she is the corrupted one (event phase 1);
    * the **walls** of the four boss rooms stand open and shut while their boss fights; the **vine doors** on the ways
      between the areas open with the stage that sends the group along them (the ways of the other wing stay shut,
      on normal those into the hub too until Ondu is down);
    * a **pack** of the instance data pulls together, and on some places a Battlemaiden or a Lifesinger stands by lot;
    * Skash's **prisoner** (objective 1504) stands from the moment the group reaches the Moldwood until Skash is down;
    * the **Soul Spores** (objective 497): who takes one up is rooted for 30 s and throws it (a bar of its own,
      30 m) at a Moldwood Gorger, which it destroys, or to an ally within 5 m of where it comes down, who holds it next
      (its thrower cannot for 10 s); one that nobody catches lies in its place again;
    * the **challenges**: a death fails 1506, Resonance
      stacks over 24 fail 2383, a Molten Wave that hits fails 2384, the first pulse of
      Plague Splatter 2385, a Corruption Heartseeker hit 2386, a Totem of Flame's
      Righteous Fire that hits before Rayna is down 1503, a "Lights Out!" with no
      Darkness Effigy interrupted or killed 2387, the Echo being hurt 2212; each loss
      is an `encounter.mechanic` game event. A boss's own challenge opens when he is pulled and is won when he falls,
      on veteran only, as 1506; a challenge that is not open cannot be lost;
    * a tester who starts at a boss (`!instance boss <n> 1271`, `boss_start/1`, the signal `"goto"`) gets that boss's
      wing and the stage of the run the boss belongs to;
    * **Selene's death** completes her objective, earns the timer bonus 3204 when
      within 60 minutes of the zone loading and completes the event;
      `instance.completed` is emitted per player when the event ends (medal by
      points, `Definitions`: event 166).
  """
  # "Help Spiritmother Selene's Echo" (QuestObjective), the step before "Defeat Spiritmother Selene the
  # Corrupted": "[Dungeon] Scour the Sanctuary" (9742 Exile, 9743 Dominion, brought by the Echo's own call at
  # the dungeon's door) and the daily "Dungeon: Prime Sanctuary of the Swordmaiden" (9849, 9850). The rows name
  # no unit, group or place (`data` 0, or 1, a test creature), so no event of the zone did them, and Selene's
  # defeat waits for them. "Scour the Sanctuary" tells what its step is: "You helped Spiritmother Selene's Echo to
  # cleanse the Sanctuary of the Swordmaiden and, in the process, returned her to her original physical form", which
  # is the Spiritual Revival. The dailies' own text does not tell of the ritual; their step has the same words, and
  # is read as the same step. Designed (docs/design/designed-values.md, Quests).
  @echo_steps %{9742 => 18_653, 9743 => 18_655, 9849 => 18_829, 9850 => 18_841}

  # QuestState Accepted
  @accepted 1

  use BezgelorWorld.Script, map: 1271, objectives: Map.values(@echo_steps)

  alias BezgelorWorld.Instances.BossStart
  alias BezgelorWorld.Script.{Context, Encounter}
  alias BezgelorWorld.Scripts.Expedition

  require Logger

  @world 1271
  @event 166
  @ritual 202
  @timer_bonus 3204
  @bonus_minutes 60
  @selene_objective 492

  # The wing a run has: its boss, its entry objective, the phase of its spawns in the instance data, what opens before
  # its entry (with the wing) and what opens at the entry; `one_of` of them, drawn (the recorded runs, reference).
  @wings %{
    moldwood: %{boss: "skash", boss_objective: 483, enter: 614, phase: 2, start: [], way: [493, 505], inside: [639], one_of: [641, 497], terrace: [494]},
    temple: %{boss: "rayna", boss_objective: 486, enter: 615, phase: 3, start: [495], way: [1366], inside: [504], one_of: [499, 503], terrace: [500]}
  }
  @terrace %{boss_objective: 480, enter: 613, inside: [629], one_of: [501, 630, 496]}
  # Every encounter's objective, and the wing it belongs to (nil: every run has it).
  @objectives %{
    "shallaos" => 479,
    "skash" => 483,
    "rayna" => 486,
    "ondu" => 480,
    "selene" => 492,
    "torian" => 493,
    "ravager" => 639,
    "khalee" => 494,
    "moldjaw" => 1366,
    "demon" => 504,
    "dareia" => 500,
    "guardian" => 629
  }
  @wing_of %{
    "skash" => :moldwood,
    "torian" => :moldwood,
    "ravager" => :moldwood,
    "khalee" => :moldwood,
    "rayna" => :temple,
    "moldjaw" => :temple,
    "demon" => :temple,
    "dareia" => :temple
  }
  @wing_names %{moldwood: "Moldwood Corruption", temple: "Temple of the Life-Speaker"}

  @relics_objective 481
  @place_objective 482
  @ritual_objective 655
  @escort_objective 662

  # Gold on veteran, which offers four more challenges than normal (the event definition has normal's thresholds).
  @veteran_thresholds [3800, 5000, 7100]

  @deathless 1506
  @full_health 2212
  @resonance 2383
  @molten 2384
  @splatter 2385
  @heartseeker 2386
  @blink 2387
  @prisoner_objective 1504
  @spores_objective 497
  @no_burn 1503
  # A boss's own challenge: opened by his pull, won by his fall (veteran). Ondu's was never on a recorded tracker (guess).
  @boss_challenges %{"shallaos" => @resonance, "skash" => @heartseeker, "rayna" => @molten, "ondu" => @splatter, "selene" => @blink}
  @challenges [1503, 1504, 1506, 2212, 2383, 2384, 2385, 2386, 2387]

  @resonance_limit 25

  # A pack pulls together: how often it is looked whether one of it fights (as in the Ruins of Kel Voreth).
  @link_poll_ms 500
  # Who falls between the platforms dies on the way down: in a retail run (https://youtu.be/0FZhfBwTlug?t=833 and ?t=872)
  # about 2 s after the step off a platform, some 50 m under it. The lowest floor of the dungeon anybody walks on is at
  # -841 (the approach); the ground under the platforms lies at -1157 and nothing leads out of it.
  @fallen_below -870.0
  # The air orbs over the hub's gaps go with the third relic: whoever is still on the way falls and wakes beside the holders
  # (https://youtu.be/0FZhfBwTlug?t=867: "both of you jump off again and wait for rez"; `routes.holocrypts` of the data).
  @air_orb 43_514
  @either_phase 4

  # Selene's escort: "Spirit-Mother Selene" (Creature2 29479) goes along the client's two Spline2 ways from the hub to the
  # middle of her room, 8761 and 8762 (derived; all her sightings of the Jabbithole archive lie on them). At 6 m/s that
  # takes 36 s: she thanks the group at https://youtu.be/GraHN30eqZ8?t=2016 and stands at the sword by t=2054; a
  # community tester remembers her twice as fast as 3 m/s, too. `{spline, its length in ms}`
  @spirit 29_479
  @spirit_start {4179.32, -786.68, -3444.25}
  @walk [{8761, 11_050}, {8762, 24_450}]
  @walk_speed 6.0
  @whole_again 256_166
  # At the sword: "e492 - Selene - Intro - Purify" (25 s cast) and "Intro Knockdown" as it fails (derived), her lines
  # at t=2056, 2064 and 2069, the dark burst at t=2075 of the same recording. `{ms after she gets there, text}`
  @purify 64_816
  @purify_ms 25_000
  @knockdown 64_823
  @sword_lines [{5_000, 545_694}, {13_000, 545_687}, {18_500, 545_695}]
  @door_tag :sanctum_door
  # "[TS] e166 - Torine Route Door" (derived; that it is the unit of all of them is a guess).
  @door_unit 39_856

  # The boss rooms' walls and the vine doors on the ways: map props (TorineDungeon's area files: ids and places derived)
  # that the client keeps shut until a door unit bound to them opens them.
  # PRP_Walls_Generic_BossIndicator_Hexagon_001: open until the pull and after the fight (as Drokk's in the Ruins of Kel
  # Voreth; that these are the same is a guess).
  @boss_walls %{
    "shallaos" => [{2_695_909, {4200.7, -799.1, -3865.3}}, {2_695_905, {4258.4, -795.6, -3804.1}}, {2_695_910, {4313.0, -794.3, -3868.3}}],
    "skash" => [{2_696_034, {3557.7, -705.8, -3578.6}}, {2_695_987, {3516.1, -705.8, -3522.4}}, {2_695_989, {3514.9, -705.8, -3455.4}}],
    "rayna" => [
      {2_695_975, {5012.3, -740.9, -3368.5}},
      {2_695_961, {4995.9, -740.9, -3319.7}},
      {2_695_968, {5013.8, -740.9, -3272.2}},
      {7_050_329, {5070.1, -747.6, -3390.5}},
      {7_050_330, {5072.6, -747.6, -3252.2}}
    ],
    "ondu" => [{2_692_636, {4092.4, -752.6, -2575.7}}, {2_692_637, {4058.7, -752.6, -2630.3}}, {2_692_640, {4091.6, -752.6, -2512.3}}]
  }
  # PRP_Natural_Vine_VineDoor_000: each of the four areas has one to the hub and one to the way to each neighbour. Which
  # opens when is a guess after the recorded flow: a way opens with the stage that sends the group along it, the ways of
  # the wing that was not drawn stay shut.
  @vine_doors %{
    approach_hub: [{2_368_637, {4250.1, -810.2, -3693.1}}],
    moldwood_hub: [{2_368_641, {3905.1, -810.2, -3322.3}}],
    temple_hub: [{2_368_645, {4622.4, -813.7, -3318.1}}],
    terrace_hub: [{2_368_642, {4250.3, -814.2, -2957.3}}],
    approach_moldwood: [{2_368_444, {4065.8, -805.1, -3748.4}}, {2_368_434, {3835.8, -802.8, -3492.7}}],
    approach_temple: [{2_368_456, {4441.9, -804.8, -3744.7}}, {2_368_457, {4682.8, -807.2, -3470.0}}],
    moldwood_terrace: [{2_368_471, {3845.5, -804.8, -3145.3}}, {2_368_469, {4047.4, -804.7, -2904.1}}],
    temple_terrace: [{2_368_644, {4689.4, -805.9, -3141.6}}, {2_368_468, {4400.0, -802.4, -2871.4}}]
  }
  # The ways a stage opens. The hub is open to the wing from the way on: a teleporter pad brings the group before its door.
  @ways %{
    moldwood: %{way: [:approach_hub, :approach_moldwood, :moldwood_hub], terrace: [:moldwood_terrace, :terrace_hub]},
    temple: %{way: [:approach_hub, :approach_temple, :temple_hub], terrace: [:temple_terrace, :terrace_hub]}
  }

  # The ways into the middle of the map open with the others on veteran, on normal once Ondu is down (a community tester,
  # retail; which of the four is not known: all but the other wing's).
  @hub_ways [:approach_hub, :moldwood_hub, :temple_hub, :terrace_hub]

  @relics %{"shallaos" => 28_652, "ondu" => 28_638, "skash" => 28_643, "rayna" => 28_644}
  @relic_items Map.values(@relics)
  # WorldLocation2 22116, 22113, 22114 and 22115: one unnamed anchor beside each boss (derived; that they are the relics' is
  # the archive's: it saw the relics there).
  @relic_at %{
    "shallaos" => {4250.17, -800.76, -3903.15},
    "ondu" => {4022.12, -773.05, -2523.4},
    "skash" => {3581.77, -727.21, -3552.24},
    "rayna" => {5042.46, -758.09, -3286.36}
  }
  # The relics' own model shows nothing (the "InvisibleMan" of the client): what is seen is the statue
  # `PRP_Relic_Statue_Torine_000` that the map has at each place, once a unit stands for it (derived).
  @relic_props %{
    "shallaos" => 2_578_484,
    "ondu" => 2_578_481,
    "skash" => 2_578_480,
    "rayna" => 2_578_482
  }
  # Teleportation Pads: Creature2 71112..71114 "Wing 02..04" (derived). Each one's activation spell (81569..81571) teleports the
  # player to WorldLocation2 34429, 34430 and 34431, which lie before the vine doors from the Moldwood, the terrace and the
  # Temple into the middle: that is which wing each is (derived), and nobody needs a door opened to go on from there.
  @pads %{"skash" => 71_112, "ondu" => 71_113, "rayna" => 71_114}
  @pad_ids Map.values(@pads)
  # WorldLocation2 23360, 23361 and 23362, the other unnamed anchor beside each wing boss (derived; that they are the pads' is a guess).
  @pad_at %{"ondu" => {4033.42, -772.88, -2521.22}, "skash" => {3590.63, -727.37, -3545.5}, "rayna" => {5037.46, -757.99, -3282.43}}

  @prisoner 52_539
  @prison {3584.0, -728.6, -3458.7}
  @gazes [40_402, 40_404]
  @spore 70_947
  @gorgers [43_138, 43_139]
  # Its holder's aura (30 s, derived), and what follows: the place comes back a little after it, a throw lands after 1.5 s
  # (80476's signal, derived).
  @holding_spore 80_449
  # What roots them: "NPC Permanent Root Hidden Buff". The aura's text says "You are rooted" (685889, derived), but its own
  # row names Snare (21), and the client takes up a crowd control only when the state sent is the one of the effect's row
  # (0x45d440: the row's dataBits00), so a Root must come from a spell whose row is a Root.
  @hidden_root 25_781
  @spore_held_ms 30_000
  @spore_flight_ms 1_500
  # Thrown at no Gorger it goes 30 m (80476, derived) or to an ally up to 40 m away (its ForcedMove's longest, derived),
  # 10 m a second, and for 10 s whoever is within 5 m of it catches it (Pickup Aura 80473, derived).
  @spore_throw 30.0
  @spore_reach 40.0
  @spore_ms_per_m 100
  @spore_catch 5.0
  @spore_catch_ms 10_000
  # Its thrower cannot take one up for 10 s: "The Residual Essence of the Soul Spore ..." (text 687220, derived).
  @residual_essence 80_472
  @residual_essence_ms 10_000
  # The Spore in the air, "Spirit Bomb 1 - Passing Unit", 7.5 m up an arc (80476's ForcedMove, derived).
  @flying_spore 70_958
  @spore_arc 7.5

  @echo 29_562
  @hostile 978
  @neutral 219
  @wave_points [
    {4252.5, -784.5, -3453.0},
    {4253.4, -784.8, -3461.7},
    {4252.8, -786.0, -3470.0},
    {4250.9, -789.0, -3479.5}
  ]
  # The longest a totem takes to charge (guess): a wave that is down charges it at once, as in retail
  # (https://youtu.be/GraHN30eqZ8?t=1941: the next wave is on its way the second the last one of a wave falls).
  @charge_ms 50_000
  # The waves come over from their places, some 80 m, in about 6 s (the red dots of the minimap, same recording at
  # 31:59 to 32:05): faster than their models run (guess, to about 2 m/s).
  @wave_speed 12.0
  # Their places are 80 to 95 m from the holders, so they follow farther than the usual 40 m (their encounters'
  # `leash_range` says the same).
  @wave_leash 150.0
  # "e489 - Selene - Holdout Channel" (derived): the Echo kneels (its caster visual 17162 is the kneel, model
  # sequence 1628) and heals for 45 s; taken up again until the ritual is over (guess).
  @holdout_channel 33_857
  @channel_ms 46_000
  @echo_hurt_pct 0.08
  # {holdout creature normal, veteran, count}: what a veteran group meets, by the nameplates and the bodies left
  # (https://youtu.be/GraHN30eqZ8?t=1922, 1945, 1975 and 1996); the same on normal (guess).
  @waves %{
    1 => [{72_983, 72_995, 2}, {72_987, 72_993, 1}],
    2 => [{72_986, 72_996, 3}, {72_984, 72_997, 1}],
    3 => [{72_990, 72_994, 2}, {72_985, 72_998, 1}],
    4 => [{72_988, 72_999, 1}, {72_989, 73_000, 1}]
  }
  # Blademother's Prowess, Blademother's Luck, Vitara's Benevolence, Selene's Tenacity: 81636..81639 on
  # normal (the smaller rows of the same names, guess), 54578/54579/54581/54583 on veteran.
  @buffs %{
    normal: [81_636, 81_637, 81_638, 81_639],
    veteran: [54_578, 54_579, 54_581, 54_583]
  }

  @plague_splatter [42_424, 63_324]
  @heartseeker_hits [42_149, 42_151]
  # The Torine Totems of Flame (43173) in Rayna's wing: Righteous Fire, their flamethrower (its own
  # Damage row; creature_abilities.json, Jabbithole).
  @totem_fire [43_610]
  @molten_waves [54_394, 54_397, 54_401, 54_402, 54_403, 54_404, 54_407]
  @effigies [41_238, 56_936]

  @doc "The dungeon's public event."
  def public_event, do: @event

  @doc "The Spiritual Revival's waves: `%{wave => [{normal id, veteran id, count}]}`."
  def waves, do: @waves

  @doc "The two wings a run may have."
  def wings, do: Map.keys(@wings)

  @doc """
  Where a tester who starts at boss `n` stands: at the boss's spawn, as `BossStart.place/3` puts it. That this is
  exported tells `BezgelorWorld.Instances.BossStart` that the script moves its own run there (the signal `"goto"`):
  half of the bosses stand only in a run that has their wing.
  """
  @spec boss_start(term()) :: BossStart.place() | nil
  def boss_start(n) do
    case is_integer(n) and n > 0 and Enum.at(BossStart.encounters(@world), n - 1) do
      %{} = encounter -> BossStart.place(BezgelorData.Instances.for_world(@world), encounter)
      _ -> nil
    end
  end

  @impl true
  def on_load(ctx) do
    instance = Context.instance(ctx)
    difficulty = (instance && instance[:difficulty]) || 0
    wing = Enum.random(Map.keys(@wings))

    state = %{
      difficulty: difficulty,
      started_at: Context.now(ctx),
      wing: wing,
      stage: :start,
      picks: Map.new(Map.put(@wings, :terrace, @terrace), fn {area, %{one_of: ids}} -> {area, Enum.random(ids)} end),
      open: MapSet.new(),
      lost: MapSet.new(),
      deaths: 0,
      complete: false,
      resonance: 0,
      downed: MapSet.new(),
      relics: MapSet.new(),
      ritual: :idle,
      charged: 0,
      cleared: MapSet.new(),
      lights_out: nil,
      echo_hurt: false,
      links: nil,
      # who holds a Soul Spore, and where it lay; those thrown, by number; until when a thrower takes up none
      spores: %{},
      thrown: %{},
      essence: %{}
    }

    {challenge, state} = if veteran?(state), do: open(state, @deathless), else: {[], state}
    thresholds = if veteran?(state), do: [{:public_event, :thresholds, @event, @veteran_thresholds}], else: []

    {[
       {:public_event, :start, @event},
       {:log, :info,
        "Sanctuary of the Swordmaiden started (difficulty #{difficulty}, #{@wing_names[wing]}, #{inspect(instance && instance.owner)})"}
     ] ++ thresholds ++ challenge ++ door() ++ walls_and_vines() ++ either(state) ++ enter_wing(state) ++ [{:timer, :links, @link_poll_ms}], state}
  end

  # The unit of the door to Selene's room, shut until her escort.
  defp door do
    for %{"active_prop_id" => prop, "creature_id" => id, "position" => [x, y, z]} <- BezgelorData.Instances.for_world(@world)["doors"] || [] do
      {:spawn, id, {x / 1, y / 1, z / 1}, door: true, tag: @door_tag, active_prop_id: prop, far_view: true}
    end
  end

  # The boss rooms' walls stand open, the vine doors shut.
  defp walls_and_vines do
    for {tag, props} <- prop_doors(), {prop, at} <- props do
      {:spawn, @door_unit, at, door: true, tag: tag, active_prop_id: prop, far_view: true}
    end ++ Enum.map(Map.keys(@boss_walls), &walls(&1, :open))
  end

  @doc "The map's boss walls and vine doors, by the tag of their door units: `[{prop, position}]`."
  def prop_doors do
    Map.new(@boss_walls, fn {boss, props} -> {{:walls, boss}, props} end)
    |> Map.merge(Map.new(@vine_doors, fn {way, props} -> {{:way, way}, props} end))
  end

  defp walls(boss, state) when is_map_key(@boss_walls, boss), do: {:door, {:spawned, {:walls, boss}}, state}

  defp open_ways(state, stage) do
    ways = @ways[state.wing][stage] || []
    for way <- if(veteran?(state), do: ways, else: ways -- @hub_ways), do: {:door, {:spawned, {:way, way}}, :open}
  end


  defp open_middle(state) do
    ways = @ways[state.wing] |> Map.values() |> List.flatten() |> Enum.filter(&(&1 in @hub_ways))
    for way <- ways, do: {:door, {:spawned, {:way, way}}, :open}
  end

  # The places on which a Battlemaiden or a Lifesinger stands (a community tester, retail): the instance data's phase 4
  # has both on each, one of them comes.
  defp either(state) do
    Expedition.phase_actions(@world, @either_phase, if(veteran?(state), do: :veteran, else: :normal))
    |> Enum.group_by(fn {:spawn, _id, at, _opts} -> at end)
    |> Enum.map(fn {_at, spawns} -> Enum.random(spawns) end)
  end

  # The packs of the instance data (`pack`), as the guids that stand in this run: two or more.
  defp pack_groups(ctx, state) do
    for {_pack, members} <- Enum.group_by(Enum.filter(BezgelorData.Instances.for_world(@world)["spawns"], & &1["pack"]), & &1["pack"]),
        guids = Enum.flat_map(members, &pack_member(ctx, state, &1)),
        length(guids) > 1,
        do: guids
  end

  defp pack_member(ctx, state, %{"creature_id" => ids, "position" => [x, y, z]}) do
    ctx
    |> Context.creatures(ids[if(veteran?(state), do: "veteran", else: "normal")])
    |> Enum.filter(&(Context.distance(&1.spawn_position || &1.position, {x / 1, y / 1, z / 1}) <= 1.0))
    |> Enum.map(& &1.guid)
    |> Enum.take(1)
  end

  # -- the wing ------------------------------------------------------------------------------------

  # The run's wing comes in: its creatures (the instance data's spawns of its phase) and what it opens from the start.
  defp enter_wing(state) do
    %{phase: phase, start: start} = @wings[state.wing]
    Expedition.phase_actions(@world, phase, if(veteran?(state), do: :veteran, else: :normal)) ++ activate(start)
  end

  defp leave_wing(state) do
    %{phase: phase, start: start} = @wings[state.wing]
    [{:despawn, {:spawned, :"phase_#{phase}"}} | Enum.map(start, &{:public_event, :deactivate, @event, &1})]
  end

  # A GM picks the wing: only while nothing of a wing is open.
  defp force_wing(%{stage: :start, wing: wing} = state, wing), do: {[], state}

  defp force_wing(%{stage: :start} = state, wing) do
    Logger.info("[Dungeon] Sanctuary of the Swordmaiden: the wing will be the #{@wing_names[wing]} (GM)", zone_id: @world)
    swapped = %{state | wing: wing, links: nil}
    {leave_wing(state) ++ enter_wing(swapped), swapped}
  end

  defp force_wing(state, _wing), do: {[{:log, :info, "The wing of this run is open: its wing stays the #{@wing_names[state.wing]}"}], state}

  # A GM picks the objective the Moldwood's run has drawn; one that is open already gives way to it.
  defp force_goal(%{picks: %{moldwood: goal}} = state, goal), do: {[], state}

  defp force_goal(%{picks: %{moldwood: drawn}} = state, goal) do
    Logger.info("[Dungeon] Sanctuary of the Swordmaiden: the Moldwood's objective is #{goal} (GM)", zone_id: @world)
    open? = state.wing == :moldwood and index(state.stage) >= index(:wing)
    actions = if open?, do: [{:public_event, :deactivate, @event, drawn} | activate([goal])], else: []
    {actions, put_in(state.picks.moldwood, goal)}
  end

  # -- the stages of a run ---------------------------------------------------------------------------

  # What a stage opens. The shared steps (Shallaos, the relics, their placing, the ritual, the escort, Selene) are the
  # event definition's `sequence`; these stand beside it.
  #   :way     Shallaos is down: the way to the run's wing
  #   :wing    the group is in the wing
  #   :terrace the wing's boss is down: the way to the Lifeweaver Terrace
  #   :ondu    the group is on the terrace
  @stages [:start, :way, :wing, :terrace, :ondu]

  defp stage(state, stage, ctx) do
    if index(stage) == index(state.stage) + 1 do
      Logger.info("[Dungeon] Sanctuary of the Swordmaiden: #{stage} (#{@wing_names[state.wing]})", zone_id: @world)
      {actions, state} = opens(%{state | stage: stage}, stage)
      # A boss who fell before the group was where the event wants it (a tester, an odd route): his step is passed.
      {next, state} = catch_up(state, stage, ctx)
      {open_ways(state, stage) ++ actions ++ next, state}
    else
      {[], state}
    end
  end

  defp index(stage), do: Enum.find_index(@stages, &(&1 == stage))

  defp opens(state, :way) do
    wing = @wings[state.wing]
    {activate([wing.enter | wing.way]), state}
  end

  defp opens(%{wing: :moldwood} = state, :wing) do
    wing = @wings.moldwood
    Logger.info("[Dungeon] Sanctuary of the Swordmaiden: the Moldwood's drawn objective is #{state.picks.moldwood}", zone_id: @world)
    {challenge, state} = open(state, @prisoner_objective)

    prisoner = [
      {:spawn, @prisoner, @prison, tag: :prisoner, faction: @neutral, level: level(state)},
      {:set_flags, {:spawned, :prisoner}, %{passive: true, stationary: true}},
      {:auto_attack, {:spawned, :prisoner}, false}
    ]

    {activate([wing.boss_objective, state.picks.moldwood | wing.inside]) ++ challenge ++ prisoner, state}
  end

  defp opens(state, :wing) do
    wing = @wings.temple
    {challenge, state} = open(state, @no_burn)
    {activate([wing.boss_objective, state.picks.temple | wing.inside]) ++ challenge, state}
  end

  defp opens(state, :terrace), do: {activate([@terrace.enter | @wings[state.wing].terrace]), state}
  defp opens(state, :ondu), do: {activate([@terrace.boss_objective, state.picks.terrace | @terrace.inside]), state}

  defp catch_up(state, :way, ctx), do: passed(state, @wings[state.wing].boss, @wings[state.wing].enter, :wing, ctx)
  defp catch_up(state, :wing, ctx), do: passed(state, @wings[state.wing].boss, nil, :terrace, ctx)
  defp catch_up(state, :terrace, ctx), do: passed(state, "ondu", @terrace.enter, :ondu, ctx)
  defp catch_up(state, _stage, _ctx), do: {[], state}

  defp passed(state, boss, enter, next, ctx) do
    if boss in state.downed do
      done = if enter, do: succeed(enter), else: succeed(@objectives[boss])
      {actions, state} = stage(state, next, ctx)
      {done ++ actions ++ if(boss == "ondu", do: succeed(@objectives["ondu"]), else: []), state}
    else
      {[], state}
    end
  end

  defp activate(objectives), do: Enum.map(objectives, &{:public_event, :activate, @event, &1})
  # (activated first: the client hears of an objective before its success)
  defp succeed(objective), do: activate([objective]) ++ [{:public_event, :succeed, @event, objective}]

  defp veteran?(state), do: state.difficulty == 1

  # A challenge opens: only an open one can be lost.
  defp open(state, objective) do
    if objective in state.open,
      do: {[], state},
      else: {activate([objective]), %{state | open: MapSet.put(state.open, objective)}}
  end

  # An open challenge that was not lost is won.
  defp win(state, objective) do
    if objective in state.open and objective not in state.lost, do: [{:public_event, :succeed, @event, objective}], else: []
  end

  # -- signals from the encounters, the event scripts and the sub-scripts ----------------------

  @impl true
  def on_signal(name, data, ctx), do: signal(to_string(name), data, state(ctx), ctx)

  defp boss(%{"boss" => boss}), do: boss
  defp boss(%{boss: boss}), do: to_string(boss)
  defp boss(_), do: nil

  defp signal("wing_moldwood", _data, state, _ctx), do: force_wing(state, :moldwood)
  defp signal("wing_temple", _data, state, _ctx), do: force_wing(state, :temple)
  defp signal("goal_spores", _data, state, _ctx), do: force_goal(state, @spores_objective)
  defp signal("goal_corruptors", _data, state, _ctx), do: force_goal(state, hd(@wings.moldwood.one_of -- [@spores_objective]))

  # The event script: the group is at a wing's entry.
  defp signal("entered", objective, state, ctx) do
    cond do
      objective == @wings[state.wing].enter -> stage(state, :wing, ctx)
      objective == @terrace.enter -> stage(state, :ondu, ctx)
      true -> :ok
    end
  end

  defp signal("boss_engaged", data, state, _ctx) do
    boss = boss(data)
    shut = if is_map_key(@boss_walls, boss), do: [walls(boss, :close)], else: []
    challenge = if veteran?(state), do: @boss_challenges[boss]
    {opened, state} = if challenge, do: open(state, challenge), else: {[], state}
    {shut ++ opened, state}
  end

  defp signal("boss_reset", data, state, _ctx) do
    case boss(data) do
      "skash" -> {[walls("skash", :open) | gone(@gazes)], state}
      "selene" -> {gone(@effigies), %{state | lights_out: nil}}
      boss when is_map_key(@boss_walls, boss) -> {[walls(boss, :open)], state}
      _ -> :ok
    end
  end

  defp signal("boss_down", data, state, ctx) do
    boss = boss(data)
    state = %{state | downed: MapSet.put(state.downed, boss)}
    won = if challenge = @boss_challenges[boss], do: win(state, challenge), else: []

    case boss do
      "selene" ->
        {actions, state} = finish(state, ctx)
        {won ++ actions, state}

      b when b in ["shallaos", "ondu", "skash", "rayna"] ->
        mechanic(ctx, "relic", b, "dropped")
        won = if b == "rayna", do: won ++ win(state, @no_burn), else: won
        {next, state} = stage_after(b, state, ctx)
        {[walls(b, :open)] ++ done(b) ++ won ++ relic_actions(b, state) ++ cleanup(b) ++ if(b == "ondu", do: open_middle(state), else: []) ++ next, state}

      b when is_map_key(@objectives, b) ->
        {done(b), state}

      _ ->
        :ok
    end
  end

  # A tester starts at boss `n` (`!instance boss <n>`): the run gets his wing and is moved to where he stands in it.
  # The bosses before him in the instance data's list are not spawned, so they count as down.
  defp signal("goto", data, %{stage: :start} = state, ctx) do
    list = Enum.map(BossStart.encounters(@world), & &1["id"])

    case Integer.parse(to_string(boss(data) || "")) do
      {n, ""} when n >= 1 and n <= length(list) ->
        boss = Enum.at(list, n - 1)
        {wing, state} = force_wing(state, @wing_of[boss] || state.wing)
        before = list |> Enum.take(n - 1) |> Enum.filter(&((@wing_of[&1] || state.wing) == state.wing))
        {passed, state} = go_to(boss, before, state, ctx)
        Logger.info("[Dungeon] Sanctuary of the Swordmaiden: a tester starts at #{boss} (boss #{n})", zone_id: @world)
        {wing ++ passed, state}

      _ ->
        {[{:log, :info, "Usage: !script signal goto <1-#{length(list)}>"}], state}
    end
  end

  defp signal("resonance", _data, state, ctx) do
    state = %{state | resonance: state.resonance + 1}

    if state.resonance >= @resonance_limit,
      do: fail(state, @resonance, "#{state.resonance} stacks of Resonance", ctx),
      else: {[], state}
  end

  defp signal("lights_out", _data, state, _ctx), do: {[], %{state | lights_out: :pending}}
  defp signal("effigy_down", _data, %{lights_out: :pending} = state, _ctx), do: {[], %{state | lights_out: :answered}}
  defp signal("effigy_down", _data, _state, _ctx), do: :ok

  defp signal("lights_out_end", _data, %{lights_out: :pending} = state, ctx),
    do: fail(%{state | lights_out: nil}, @blink, "no Darkness Effigy was interrupted or killed during Lights Out!", ctx)

  defp signal("lights_out_end", _data, state, _ctx), do: {[], %{state | lights_out: nil}}

  # Event 166 objective 482 done (three relics placed): the ritual can begin.
  defp signal("relics_placed", _data, %{ritual: :idle} = state, ctx) do
    mechanic(ctx, "revival", "selene", "ready")
    {challenge, state} = open(state, @full_health)
    {[{:public_event, :start, @ritual}, {:despawn, {:creature_id, @air_orb}}] ++ challenge, %{state | ritual: :ready}}
  end

  defp signal("echo_spoken", _data, %{ritual: :ready} = state, ctx) do
    mechanic(ctx, "revival", "selene", "started")

    {[{:public_event, :activate, @ritual, 677}, {:timer, {:wave, 1}, 500}, {:timer, :holdout_channel, 0}], %{state | ritual: :running}}
  end

  defp signal("spore_thrown", %{player: player, hit: hit}, state, ctx), do: thrown(player, hit, state, ctx)
  defp signal(_name, _data, _state, _ctx), do: :ok

  # The step of a boss: his objective, whether it was open or not (the kill's own credit may have come first).
  defp done(boss), do: succeed(@objectives[boss])

  defp stage_after("shallaos", state, ctx), do: stage(state, :way, ctx)

  defp stage_after("ondu", %{stage: :terrace} = state, ctx) do
    {actions, state} = stage(state, :ondu, ctx)
    {succeed(@terrace.enter) ++ actions, state}
  end

  defp stage_after("ondu", state, _ctx), do: {[], state}

  # (killed on the way in, before the entry objective: the wing's stage opens and is passed)
  defp stage_after(_wing_boss, %{stage: :way} = state, ctx) do
    {actions, state} = stage(state, :wing, ctx)
    {succeed(@wings[state.wing].enter) ++ actions, state}
  end

  defp stage_after(_wing_boss, state, ctx), do: stage(state, :terrace, ctx)

  # The stage a tester's boss stands in, everything before it passed: `{actions, state}`.
  defp go_to("shallaos", _before, state, _ctx), do: {[], state}

  defp go_to(boss, before, state, ctx) do
    wing = @wings[state.wing]

    stages =
      case boss do
        b when b in ["torian", "moldjaw"] -> [:way]
        b when b in ["skash", "ravager", "rayna", "demon"] -> [:way, :wing]
        b when b in ["khalee", "dareia"] -> [:way, :wing, :terrace]
        _ -> [:way, :wing, :terrace, :ondu]
      end

    # (the wing's boss counts as down wherever the terrace is open, also where the list has him later than Ondu)
    downed = MapSet.new(before) |> MapSet.delete("selene") |> MapSet.union(MapSet.new(if :terrace in stages, do: [wing.boss], else: []))
    state = %{state | downed: downed}
    relics = Enum.count(downed, &is_map_key(@relics, &1))

    {actions, state} =
      Enum.reduce(stages, {[], state}, fn stage, {actions, state} ->
        step =
          case stage do
            :way -> done("shallaos")
            :wing -> succeed(wing.enter)
            :terrace -> done(wing.boss)
            :ondu -> succeed(@terrace.enter)
          end

        {more, state} = stage(state, stage, ctx)
        {actions ++ step ++ more, state}
      end)

    carried = if relics >= 3, do: succeed(@relics_objective), else: [{:public_event, :advance, @event, @relics_objective, relics}]
    actions = actions ++ Enum.flat_map(downed, &done/1) ++ carried
    if boss == "selene", do: to_selene(actions, state), else: {actions, state}
  end

  defp to_selene(actions, state) do
    skipped = Enum.flat_map([@place_objective, @ritual_objective, @escort_objective], &succeed/1)
    {actions ++ done("ondu") ++ open_middle(state) ++ skipped ++ [{:despawn, {:creature_id, @air_orb}}, {:door, {:spawned, @door_tag}, :open}, {:public_event, :phase, @event, 1}], %{state | ritual: :done}}
  end

  defp level(%{difficulty: 1}), do: 50
  defp level(_), do: 40

  # `{:creature_id, id}` names one kind of creature.
  defp gone(ids), do: Enum.map(ids, &{:despawn, {:creature_id, &1}})

  # What stands because of a boss that is down (Skash's prisoner and gazes).
  defp cleanup("skash"), do: [{:despawn, {:spawned, :prisoner}} | gone(@gazes)]
  defp cleanup(_), do: []

  defp relic_actions(boss, state) do
    item = @relics[boss]
    {x, y, z} = @relic_at[boss]

    relic = [
      {:spawn, item, {x, y, z},
       tag: {:relic, item},
       faction: @neutral,
       level: level(state),
       active_prop_id: @relic_props[boss]},
      {:set_flags, {:spawned, {:relic, item}}, %{passive: true, stationary: true}},
      {:auto_attack, {:spawned, {:relic, item}}, false}
    ]

    pad =
      case @pads[boss] do
        nil ->
          []

        id ->
          [
            {:spawn, id, @pad_at[boss], tag: {:pad, id}, faction: @neutral, level: level(state)},
            {:set_flags, {:spawned, {:pad, id}}, %{passive: true, stationary: true}},
            {:auto_attack, {:spawned, {:pad, id}}, false}
          ]
      end

    relic ++ pad
  end

  # -- timers: the waves of the Spiritual Revival --------------------------------------------------

  @impl true
  def on_timer({:wave, n}, _data, ctx) do
    state = state(ctx)
    difficulty = if state.difficulty == 1, do: :veteran, else: :normal

    if state.ritual == :running do
      creatures =
        for {{normal, veteran, count}, i} <- Enum.with_index(@waves[n]), _ <- 1..count do
          {i, if(difficulty == :veteran, do: veteran, else: normal)}
        end

      spawns =
        creatures
        |> Enum.with_index()
        |> Enum.map(fn {{_i, id}, k} ->
          {:spawn, id, Enum.at(@wave_points, rem(k, length(@wave_points))), tag: {:wave, n}, aggro: true, faction: @hostile, level: level(state)}
        end)

      mechanic(ctx, "wave_#{n}", "selene", "spawned")
      Logger.info("[Dungeon] Sanctuary: Spiritual Revival wave #{n} (#{length(creatures)} creatures)", zone_id: elem(Context.zone(ctx), 0))
      wave = {:spawned, {:wave, n}}
      spawns ++ [{:set_leash, wave, @wave_leash}, {:set_run_speed, wave, @wave_speed}, {:timer, {:charge, n}, @charge_ms}]
    end
  end

  def on_timer(:holdout_channel, _data, ctx) do
    if state(ctx).ritual == :running,
      do: [
        {:cast, {:creature_id, @echo}, @holdout_channel, :self},
        {:timer, :holdout_channel, @channel_ms}
      ]
  end

  # Totem n has charged, by the clock: a wave still standing hurts the Echo, and the next one comes all the same.
  # Nothing if its wave went down first and charged it (`wave_cleared/3`).
  def on_timer({:charge, n}, _data, ctx) do
    state = state(ctx)

    if state.ritual == :running and state.charged < n do
      standing = standing(ctx, n)
      {hurt, state} = echo_damage(state, standing, ctx)
      {charged, state} = charge(state, n)

      {lost, state} =
        if standing > 0, do: fail(state, @full_health, "the Echo was hurt (#{standing} enemies standing)", ctx), else: {[], state}

      {done, state} = done_check(state, ctx)
      {charged ++ hurt ++ lost ++ done, state}
    end
  end

  # The escort: Selene is at a point of her walk and goes on to the next; at the last she is the corrupted one.
  # When one of a pack fights, the others take on the same target.
  def on_timer(:links, _data, ctx) do
    state = state(ctx)
    links = state.links || pack_groups(ctx, state)

    engage =
      for group <- links,
          members = for(g <- group, c = Context.creature(ctx, g), c != nil and c.alive?, do: c),
          fighting = Enum.find(members, &(&1.in_combat? and is_integer(&1.target))),
          fighting != nil,
          target = Context.tank(ctx, fighting.guid),
          idle <- members,
          not idle.in_combat?,
          do: {:engage, idle.guid, target}

    {fallen(ctx) ++ engage ++ [{:timer, :links, @link_poll_ms}], %{state | links: links}}
  end

  def on_timer({:walk, n}, _data, _ctx) do
    case Enum.at(@walk, n) do
      nil ->
        [{:cast, {:spawned, :spirit}, @purify, :self}] ++
          for({ms, text} <- @sword_lines, do: {:timer, {:spirit_says, text}, ms}) ++
          [{:timer, :sword_fails, @purify_ms}, {:timer, :corrupted, @purify_ms + 1_200}]

      {spline, ms} ->
        [{:follow_spline, {:spawned, :spirit}, spline, @walk_speed}, {:timer, {:walk, n + 1}, ms}]
    end
  end

  def on_timer({:spirit_says, text}, _data, _ctx), do: [{:say, {:spawned, :spirit}, {:line, text}}]
  def on_timer(:sword_fails, _data, _ctx), do: [{:cast, {:spawned, :spirit}, @knockdown, :self}]

  # The sword was not enough: she is the corrupted one.
  def on_timer(:corrupted, _data, ctx) do
    mechanic(ctx, "escort", "selene", "completed")
    succeed(@escort_objective) ++ [{:despawn, {:spawned, :spirit}}, {:public_event, :phase, @event, 1}]
  end

  # Held too long: the Soul Spore lies in its place again.
  def on_timer({:spore_spent, player}, _data, ctx) do
    state = state(ctx)

    case Map.pop(state.spores, player) do
      {nil, _spores} -> :ok
      {place, spores} -> {let_go(player) ++ [spore_at(place)], %{state | spores: spores}}
    end
  end

  # Down (or lying there): a Gorger within reach is destroyed, else a player catches it, else it waits for one.
  def on_timer({:spore_down, n}, _data, ctx) do
    state = state(ctx)
    gone = {:despawn, {:spawned, {:flying_spore, n}}}

    case Map.pop(state.thrown, n) do
      {nil, _thrown} ->
        :ok

      {%{place: place, at: at, until: until}, thrown} ->
        gorger = ctx |> gorgers() |> near(at) |> Enum.find(&(&1.alive? and Context.distance(&1.position, at) <= @spore_catch))
        catcher = ctx |> Context.players_in_range(at, @spore_catch) |> near(at) |> Enum.find(&catches?(&1.guid, state, ctx))

        cond do
          gorger ->
            mechanic(ctx, "soul_spore", "player", "hit")
            # (a run whose Moldwood objective is another one has spores all the same: they do not open this one)
            counted = if state.picks.moldwood == @spores_objective, do: [{:public_event, :advance, @event, @spores_objective, 1}], else: []
            {[gone, {:kill, gorger.guid} | counted], %{state | thrown: thrown}}

          catcher ->
            mechanic(ctx, "soul_spore", catcher.name || "player", "caught")
            {held, state} = hold(catcher.guid, place, %{state | thrown: thrown})
            {[gone | held], state}

          Context.now(ctx) >= until ->
            mechanic(ctx, "soul_spore", "player", "missed")
            {[gone, spore_at(place)], %{state | thrown: thrown}}

          true ->
            [{:timer, {:spore_down, n}, 250}]
        end
    end
  end

  def on_timer(_name, _data, _ctx), do: :ok

  # Totem n is charged: the objective advances and the next wave comes.
  defp charge(%{charged: charged} = state, n) when charged >= n, do: {[], state}

  defp charge(state, n) do
    next = if n < 4, do: [{:timer, {:wave, n + 1}, 500}], else: []
    {[{:public_event, :advance, @ritual, 677, 1}] ++ next, %{state | charged: n}}
  end

  defp standing(ctx, n) do
    ctx
    |> Context.spawned({:wave, n})
    |> Enum.count(fn guid ->
      case Context.creature(ctx, guid) do
        %{alive?: true} -> true
        _ -> false
      end
    end)
  end

  defp echo_damage(state, 0, _ctx), do: {[], state}

  defp echo_damage(state, standing, ctx) do
    case Context.creatures(ctx, @echo) do
      [%{guid: guid, health: health, max_health: max} | _] when is_integer(health) and is_integer(max) ->
        amount = min(trunc(max * @echo_hurt_pct * standing), max(health - 1, 0))
        {[{:hurt, guid, amount, nil}], %{state | echo_hurt: true}}

      _ ->
        {[], state}
    end
  end

  # Falling between the platforms is death ("without anyone falling to their death", objective 2211), whatever threw the player.
  defp fallen(ctx) do
    for %{alive?: true, arriving?: false, position: {_, y, _}} = p when y < @fallen_below <- Context.players(ctx),
        do: {:hurt, p.guid, max(p.health || p.max_health || 1, 1), nil, unpreventable: true}
  end

  # -- unit deaths: the waves, the players -------------------------------------------------------------

  @impl true
  def on_unit_death(%{type: :player, guid: guid}, _killer, ctx) do
    state = %{state(ctx) | deaths: state(ctx).deaths + 1}
    # (a holder who dies drops the Spore: the Root lasts until it is taken off)
    dropped = if Map.has_key?(state.spores, guid), do: [{:timer, {:spore_spent, guid}, 0}], else: []

    {actions, state} = fail(state, @deathless, "a player died", ctx)
    {actions ++ dropped, state}
  end

  def on_unit_death(%{type: :creature, guid: guid}, killer, ctx) do
    state = state(ctx)
    if state.ritual == :running, do: wave_cleared(state, guid, ctx), else: avenged(state, guid, killer, ctx)
  end

  def on_unit_death(_unit, _killer, _ctx), do: :ok

  # One of a pack that dies before the next look at the packs (a single blow) brings the others all the same.
  defp avenged(state, dying, killer, ctx) when is_integer(killer) do
    links = state.links || pack_groups(ctx, state)

    engage =
      for group <- links, dying in group, guid <- group, guid != dying, c = Context.creature(ctx, guid), c != nil and c.alive? and not c.in_combat?, do: {:engage, guid, killer}

    {engage, %{state | links: links}}
  end

  defp avenged(_state, _dying, _killer, _ctx), do: :ok

  defp wave_cleared(state, dying, ctx) do
    found = Enum.find(1..4, fn n -> dying in Context.spawned(ctx, {:wave, n}) end)

    with n when is_integer(n) <- found,
         false <- MapSet.member?(state.cleared, n),
         true <- all_down?(ctx, n, dying) do
      buffs = @buffs[if(state.difficulty == 1, do: :veteran, else: :normal)]
      buff = Enum.at(buffs, n - 1)
      mechanic(ctx, "wave_#{n}", "selene", "cleared")
      {charged, state} = charge(%{state | cleared: MapSet.put(state.cleared, n)}, n)
      {done, state} = done_check(state, ctx)

      {for(p <- Context.players(ctx), p.alive?, do: {:apply_aura, p.guid, buff}) ++ charged ++ done, state}
    else
      _ -> :ok
    end
  end

  defp all_down?(ctx, n, dying) do
    ctx
    |> Context.spawned({:wave, n})
    |> Enum.all?(fn guid ->
      guid == dying or
        case Context.creature(ctx, guid) do
          %{alive?: true} -> false
          _ -> true
        end
    end)
  end

  # All four totems charged and every wave cleared: the ritual is done, her door opens and Selene walks in.
  defp done_check(state, ctx) do
    if state.charged >= 4 and MapSet.size(state.cleared) >= 4 and state.ritual == :running do
      mechanic(ctx, "revival", "selene", "completed")

      helped = Enum.flat_map(Context.players(ctx), &helped_echo(&1.guid))

      {[
         {:public_event, :complete, @ritual, :success},
         {:public_event, :advance, @event, @ritual_objective, 1},
         # the Echo is Selene in the flesh from here on (guess: she is not seen beside her)
         {:despawn, {:creature_id, @echo}}
       ] ++ win(state, @full_health) ++ escort(state) ++ helped, %{state | ritual: :done}}
    else
      {[], state}
    end
  end

  defp escort(state) do
    [
      {:door, {:spawned, @door_tag}, :open},
      {:spawn, @spirit, @spirit_start, tag: :spirit, faction: @neutral, level: level(state)},
      {:set_flags, {:spawned, :spirit}, %{passive: true, invulnerable: true}},
      {:auto_attack, {:spawned, :spirit}, false},
      {:say, {:spawned, :spirit}, {:line, @whole_again}},
      {:timer, {:walk, 0}, 2_000}
    ]
  end

  # The Echo's step of each quest about the dungeon (only a quest the player holds moves).
  defp helped_echo(guid),
    do: for({_quest, step} <- @echo_steps, do: {:advance_objective, guid, step, 1})

  # Who was not there when the ritual ended (a replacement, a lost connection), or takes the quest after it, still
  # has Selene to defeat: her step waits for the Echo's, and the ritual is not done twice in a run.
  @impl true
  def on_add_to_map(%{type: :player, guid: guid}, ctx) do
    if ritual_done?(ctx), do: helped_echo(guid), else: :ok
  end

  def on_add_to_map(_entity, _ctx), do: :ok

  @impl true
  def on_quest_state_change(%{guid: guid}, quest_id, @accepted, _old, ctx)
      when is_map_key(@echo_steps, quest_id) do
    if ritual_done?(ctx), do: [{:advance_objective, guid, @echo_steps[quest_id], 1}], else: :ok
  end

  def on_quest_state_change(_player, _quest_id, _new, _old, _ctx), do: :ok

  defp ritual_done?(ctx), do: match?(%{ritual: :done}, state(ctx))

  # -- challenges from the spells creatures cast -------------------------------------------------------

  @impl true
  def on_creature_spell(_caster, spell4_id, hit, ctx) do
    state = state(ctx)
    players = Enum.filter(hit, &(Context.player(ctx, &1) != nil))

    cond do
      players == [] -> :ok
      spell4_id in @molten_waves -> fail(state, @molten, "hit by a Molten Wave", ctx)
      spell4_id in @plague_splatter -> fail(state, @splatter, "hit by the first pulse of Plague Splatter", ctx)
      spell4_id in @heartseeker_hits -> fail(state, @heartseeker, "hit by Corruption Heartseeker", ctx)
      spell4_id in @totem_fire and not MapSet.member?(state.downed, "rayna") -> fail(state, @no_burn, "burned by a Totem of Flame", ctx)
      true -> :ok
    end
  end

  # -- activations: relics, pads, spores ---------------------------------------------------------------

  @impl true
  def on_activate(player, unit, kind, ctx) when kind in [:activate, :plain, :interact] do
    state = state(ctx)

    cond do
      unit.creature_id in @relic_items ->
        # (before Shallaos is down nobody asks for relics: a relic taken then would be lost to the run)
        if "shallaos" in state.downed do
          mechanic(ctx, "relic", to_string(unit.creature_id), "collected")
          {[{:despawn, unit.guid}], %{state | relics: MapSet.put(state.relics, unit.creature_id)}}
        else
          :ok
        end

      unit.creature_id in @pad_ids ->
        # (its own activation spell takes the player there, `@pads`)
        :ok

      unit.creature_id == @spore ->
        pick_up(player, unit, state, ctx)

      true ->
        :ok
    end
  end

  def on_activate(_player, _unit, _kind, _ctx), do: :ok

  # A player takes up a Soul Spore (Picking Up 80451, the unit's own 2 s activation). A second one waits until the first is
  # gone, and none can be had under the Residual Essence of the last throw.
  defp pick_up(player, unit, state, ctx) do
    if catches?(player.guid, state, ctx) do
      mechanic(ctx, "soul_spore", player.name || "player", "picked_up")
      {actions, state} = hold(player.guid, unit.position, state)
      {[{:despawn, unit.guid} | actions], state}
    else
      :ok
    end
  end

  # For 30 s they are rooted and their client shows the bar with Throw Soul Spore (80449: ActionBarSet 1640, derived).
  defp hold(player, place, state) do
    {[{:apply_aura, player, @holding_spore}, {:apply_aura, player, @hidden_root}, {:timer, {:spore_spent, player}, @spore_held_ms}],
     %{state | spores: Map.put(state.spores, player, place)}}
  end

  defp let_go(player), do: [{:remove_aura, player, @holding_spore}, {:remove_aura, player, @hidden_root}]

  defp catches?(player, state, ctx),
    do: not Map.has_key?(state.spores, player) and Context.now(ctx) >= Map.get(state.essence, player, Context.now(ctx))

  # Thrown (80450): at the Gorger its line hits or passes within reach of, else to an ally, else as far as it goes.
  defp thrown(player, hit, state, ctx) do
    with {place, spores} when place != nil <- Map.pop(state.spores, player),
         %{position: from} = thrower <- Context.player(ctx, player) do
      now = Context.now(ctx)
      state = %{state | spores: spores, essence: Map.put(state.essence, player, now + @residual_essence_ms)}
      {at, ms} = aim(thrower, hit, state, ctx)
      n = "#{player}-#{now}"

      {[
         {:cancel_timer, {:spore_spent, player}},
         {:apply_aura, player, @residual_essence} | let_go(player) ++ flight(from, at, ms, n)
       ], %{state | thrown: Map.put(state.thrown, n, %{place: place, at: at, until: now + ms + @spore_catch_ms})}}
    else
      {nil, _spores} -> :ok
      nil -> [{:cancel_timer, {:spore_spent, player}}, {:timer, {:spore_spent, player}, 0}]
    end
  end

  defp aim(%{position: {x, y, z} = from} = thrower, hit, state, ctx) do
    standing = gorgers(ctx)
    struck = Enum.find(standing, &(&1.guid in hit)) || ahead(standing, thrower, @spore_throw)

    allies = Enum.filter(Context.players(ctx), &(&1.alive? and &1.guid != thrower.guid and catches?(&1.guid, state, ctx)))
    chosen = Enum.find(allies, &(&1.guid == thrower.target and Context.distance(from, &1.position) <= @spore_reach))
    ally = chosen || ahead(allies, thrower, @spore_reach)

    cond do
      struck ->
        {struck.position, @spore_flight_ms}

      ally ->
        {ally.position, max(@spore_flight_ms, round(Context.distance(from, ally.position) * @spore_ms_per_m))}

      true ->
        {dx, dz} = facing(thrower)
        {tx, tz} = {x + dx * @spore_throw, z + dz * @spore_throw}
        ground = BezgelorData.Terrain.height_at(ctx.world_id, tx, tz)
        # (a rock or a stair that is no terrain: there the thrower's own height is the better guess)
        ty = if is_number(ground) and abs(ground - y) <= @spore_arc, do: ground, else: y
        {{tx, ty, tz}, round(@spore_throw * @spore_ms_per_m)}
    end
  end

  # The nearest of `units` the throw passes within the Pickup Aura's reach of.
  defp ahead(units, %{position: {x, _, z}} = thrower, range) do
    {dx, dz} = facing(thrower)

    units
    |> near(thrower.position)
    |> Enum.find(fn %{position: {ux, _, uz} = at} ->
      along = (ux - x) * dx + (uz - z) * dz
      along > 0 and Context.distance(thrower.position, at) <= range and abs((ux - x) * dz - (uz - z) * dx) <= @spore_catch
    end)
  end

  defp facing(%{rotation: {yaw, _, _}}) when is_number(yaw), do: {-:math.sin(yaw), -:math.cos(yaw)}
  defp facing(_unit), do: {0.0, -1.0}

  defp gorgers(ctx), do: Enum.flat_map(@gorgers, &Context.creatures(ctx, &1))
  defp near(units, at), do: units |> Enum.filter(&(Context.distance(&1.position, at) <= @spore_reach)) |> Enum.sort_by(&Context.distance(&1.position, at))

  # The Spore flies, not the player (80476 is its flight; spell_effect_overrides.json keeps it off the thrower).
  defp flight({x, y, z}, {gx, gy, gz} = at, ms, n) do
    spore = {:spawned, {:flying_spore, n}}

    samples =
      for i <- 0..6 do
        t = i / 6
        {round(t * ms), {x + (gx - x) * t, y + 1.5 + (gy - y) * t + 4 * @spore_arc * t * (1 - t), z + (gz - z) * t}, at}
      end

    [
      {:spawn, @flying_spore, {x, y + 1.5, z}, tag: {:flying_spore, n}, keep_height: true, credit: false},
      {:set_flags, spore, %{passive: true, stationary: true, invulnerable: true}},
      {:pose, spore, samples, :off_ground},
      {:timer, {:spore_down, n}, ms}
    ]
  end

  defp spore_at(place), do: {:spawn, @spore, place, tag: :"phase_#{@wings.moldwood.phase}"}

  # -- the end: Selene down ---------------------------------------------------------------------------

  defp finish(state, ctx) do
    elapsed = Context.now(ctx) - state.started_at
    in_time? = elapsed <= @bonus_minutes * 60_000

    Logger.info(
      "[Dungeon] Sanctuary of the Swordmaiden cleared in #{div(elapsed, 1000)} s (timer bonus #{in_time?}, #{state.deaths} deaths)",
      zone_id: elem(Context.zone(ctx), 0)
    )

    actions =
      succeed(@selene_objective) ++
        if(in_time?, do: [{:public_event, :advance, @event, @timer_bonus, 1}], else: []) ++
        [{:public_event, :complete, @event, :success}, {:cancel_timers}]

    {actions, %{state | complete: true}}
  end

  @impl true
  def on_public_event_finish(@event, result, ctx) do
    s = state(ctx)
    {world, _} = Context.zone(ctx)
    event = BezgelorWorld.Zone.PublicEvents.get(ctx.z).events[@event]
    points = if event, do: BezgelorWorld.PublicEvent.medal_points(event), else: 0
    medal = if event && result == :success, do: BezgelorWorld.PublicEvent.medal_tier(event, 0), else: 0
    won = if event, do: Enum.count(@challenges, &match?(%{status: :succeeded}, event.objectives[&1])), else: 0

    for p <- Context.players(ctx) do
      Bezgelor.Events.emit(:instance_completed, %{
        character_id: p.character_id,
        world_id: world,
        difficulty: Encounter.difficulty(ctx),
        duration_s: div(Context.now(ctx) - s.started_at, 1000),
        medal: medal,
        medal_points: points,
        deaths: s.deaths,
        challenges: won,
        outcome: to_string(result)
      })
    end

    Logger.info("[Dungeon] Sanctuary of the Swordmaiden event finished: #{result}, medal #{medal} (#{points} points), #{s.deaths} deaths", zone_id: world)

    # A run that came in by the group finder is over: MatchFinished to the members (a no-op for a run by command).
    [{:match, :finish, if(result == :success, do: :success, else: :failure)}, {:cancel_timers}]
  end

  def on_public_event_finish(_event, _result, _ctx), do: :ok

  # An open medal objective lost (once): the event fails the objective, the stream hears of it.
  defp fail(state, objective, reason, ctx) do
    if objective not in state.open or objective in state.lost or state.complete do
      {[], state}
    else
      {world, _} = Context.zone(ctx)
      Logger.info("[Dungeon] Sanctuary of the Swordmaiden: challenge #{objective} lost: #{reason}", zone_id: world)

      Bezgelor.Events.emit(:encounter_mechanic, %{
        character_id: nil,
        name: "Sanctuary of the Swordmaiden",
        mechanic: "challenge #{objective}",
        outcome: "failed"
      })

      {[{:public_event, :fail, @event, objective}], %{state | lost: MapSet.put(state.lost, objective)}}
    end
  end

  defp mechanic(ctx, mechanic, boss, outcome) do
    Bezgelor.Events.emit(:encounter_mechanic, %{character_id: nil, name: boss, mechanic: mechanic, outcome: outcome})
    ctx
  end
end

defmodule BezgelorWorld.Scripts.SanctuaryOfTheSwordmaiden.ThrowSoulSpore do
  @moduledoc "Throw Soul Spore (80450), the button of the bar its holder has: the map script hears whom it hit."
  use BezgelorWorld.Script, spell: 80_450

  @impl true
  def on_cast(player, _spell4_id, hit, _ctx), do: [{:signal, :map, "spore_thrown", %{player: player, hit: hit}}]
end
