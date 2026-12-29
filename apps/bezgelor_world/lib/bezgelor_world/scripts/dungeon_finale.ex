defmodule BezgelorWorld.Scripts.DungeonFinale do
  @moduledoc """
  Five players kill the last boss of a dungeon: one short scene in each of seven dungeons, for a video. Their equipment gets
  better from one dungeon to the next, from the starter set to the raid set.

  `/c script signal endboss` in one of the dungeons sets it up, and `BezgelorWorld.Cinematic.DungeonFinale` films it for
  everyone there: a Granok warrior, a Human spellslinger, an Aurin esper, a Mordesh medic and a Human stalker fight the
  boss, it falls, they turn to the camera and cheer. `endboss` again starts over, `endboss_off` takes them away.

  | tier | dungeon | world | boss |
  | --- | --- | --- | --- |
  | 1 | Protogames Academy | 3173 | Wrathbone |
  | 2 | Stormtalon's Lair | 382 | Stormtalon |
  | 3 | Ruins of Kel Voreth | 1336 | Forgemaster Trogun |
  | 4 | Skullcano | 1263 | Mordechai Redmoon |
  | 5 | Sanctuary of the Swordmaiden | 1271 | Spiritmother Selene the Corrupted |
  | 6 | Ultimate Protogames | 2980 | Bev-O-Rage |
  | 7 | Coldblood Citadel | 3522 | Harizog Coldblood |

  All of them are creatures of the zone. A fighter is a creature of its class, for the weapon the client puts in its
  hands (Creature2 `itemIdDisplayItemRight`), in the same body each time (`display_info`) and the armour of the tier
  (`outfit_info`, a Creature2OutfitInfo). The boss is another creature with the boss's look, so that neither the boss's
  encounter nor the dungeon's own script hears of it; the real one is out of sight until `endboss_off`. Every spell is cast
  for its visuals alone (`visual_only`), and nobody is hurt until the script kills the boss.

  All of this is designed; nothing like it was on retail.
  """
  use BezgelorWorld.Script, map: [3173, 382, 1336, 1263, 1271, 2980, 3522]

  alias BezgelorWorld.Script.Context

  @typedoc """
  Where and how it is fought:

    * `tier` - the equipment, 1 to 7
    * `center` - the boss's place, on the floor
    * `ahead` - the way the fighters look at the boss, in degrees from +Z towards +X
    * `reach`, `height` - how far the fighters stay from the boss's middle, and how tall it is (m)
    * `floor` - how much higher than at the boss the floor is under each fighter (m)
    * `boss` - `%{creature:, scale:, effects:}`: who plays it, and the boss's own glow (VisualEffect)
    * `strikes` - `[{at, spell, at whom}]` (ms into the film)
    * `real` - the dungeon's own boss (Creature2, normal and veteran)
    * `film` - the cinematic
  """
  @type stage :: map()

  # The floors are the client's (its terrain and the collision of its props).
  @stages %{
    3173 => %{
      tier: 1,
      center: {-15_779.0, -906.2, -29_627.0},
      ahead: 20,
      reach: 8.2,
      height: 17.0,
      floor: [0.19, 0.2, 0.49, 0.48, 0.52],
      # The fire on him (Creature2ActionSet 3776).
      boss: %{creature: 42_699, scale: 1.0, effects: [44_781, 44_780, 44_787]},
      strikes: [{-200, 76_740, :warrior}, {1_300, 76_741, :stalker}, {2_900, 76_740, :warrior}],
      real: [67_944, 71_226],
      film: BezgelorWorld.Cinematic.DungeonFinale.ProtogamesAcademy
    },
    382 => %{
      tier: 2,
      center: {54.0, -11.5, 257.0},
      ahead: 240,
      reach: 8.0,
      height: 15.0,
      floor: [0.0, 0.05, 0.0, 0.11, 0.06],
      boss: %{creature: 42_991, scale: 1.0, effects: []},
      strikes: [{-400, 39_580, :warrior}, {900, 39_596, :medic}, {3_100, 39_579, :stalker}],
      real: [17_163, 33_406],
      film: BezgelorWorld.Cinematic.DungeonFinale.StormtalonsLair
    },
    1336 => %{
      tier: 3,
      center: {-18.0, -737.1, 1_006.0},
      ahead: 320,
      reach: 4.0,
      height: 10.0,
      floor: [0.0, 0.0, 0.0, 0.0, 0.0],
      # The Creature2 is 1.1 of the model.
      boss: %{creature: 53_825, scale: 0.91, effects: []},
      strikes: [{-200, 38_793, :warrior}, {900, 51_970, :warrior}, {3_400, 38_794, :stalker}],
      real: [32_531, 32_533],
      film: BezgelorWorld.Cinematic.DungeonFinale.RuinsOfKelVoreth
    },
    1263 => %{
      tier: 4,
      # On the rim, with the Terraformer behind him.
      center: {-713.0, -692.7, -419.0},
      ahead: 200,
      reach: 2.6,
      height: 6.5,
      floor: [0.0, 0.0, 0.0, 0.0, 0.0],
      # The Creature2 is twice the model.
      boss: %{creature: 51_690, scale: 0.5, effects: []},
      strikes: [{-200, 38_458, :warrior}, {900, 38_461, :spellslinger}, {3_000, 38_458, :esper}],
      real: [24_489, 24_895],
      film: BezgelorWorld.Cinematic.DungeonFinale.Skullcano
    },
    1271 => %{
      tier: 5,
      center: {4_262.0, -786.0, -3_354.0},
      ahead: 20,
      reach: 2.0,
      height: 5.5,
      floor: [0.0, 0.0, 0.0, 0.0, 0.0],
      # Her body, outfit and sword on a Creature2 of 1.6 of the model; hers is 3.0.
      boss: %{creature: 38_218, scale: 1.875, effects: []},
      strikes: [{-200, 42_378, :warrior}, {900, 42_534, :esper}, {3_300, 42_379, :stalker}],
      real: [28_735, 28_736],
      film: BezgelorWorld.Cinematic.DungeonFinale.SanctuaryOfTheSwordmaiden
    },
    2980 => %{
      tier: 6,
      center: {-12_737.0, -797.1, 1_326.0},
      ahead: 40,
      reach: 3.0,
      height: 11.0,
      floor: [0.0, 0.0, 0.0, 0.0, 0.0],
      boss: %{creature: 36_472, scale: 1.5, effects: []},
      strikes: [{-500, 71_196, :warrior}, {800, 71_182, :medic}, {2_900, 71_197, :stalker}],
      real: [61_463],
      film: BezgelorWorld.Cinematic.DungeonFinale.UltimateProtogames
    },
    3522 => %{
      tier: 7,
      # Before the cauldron. The server has nothing else in this world.
      center: {107.0, -357.5, 152.0},
      ahead: 0,
      reach: 5.0,
      height: 13.0,
      floor: [0.0, 0.0, 0.0, 0.0, 0.0],
      boss: %{creature: 75_459, scale: 1.0, effects: []},
      strikes: [{-200, 87_944, :warrior}, {900, 88_198, :warrior}, {3_400, 87_945, :stalker}],
      real: [],
      film: BezgelorWorld.Cinematic.DungeonFinale.ColdbloodCitadel
    }
  }

  # Each fighter: their body (Creature2DisplayInfo, those of the client's own "[CAPTURE] Granok_M_War" and so on), where
  # they stand (`{right, ahead of the reach}` from the boss, m), what they cast when (ms into the film), and by tier the
  # creature with the weapon and the armour. The spells are ones that cost nothing: a creature has no class resource, and a cast it
  # cannot pay for is refused. The weapons go from the client's letter A to G, the last two armours are the
  # raid sets it has.
  @fighters [
    warrior: %{
      body: 32_911,
      at: {-1.6, -1.8},
      # Breaching Strikes, Smackdown, Tremor, Atomic Spear.
      casts: [{-300, 32_353}, {1_100, 57_978}, {2_400, 36_227}, {3_600, 32_129}],
      gear: [
        {22_689, 10_235},
        {17_817, 10_522},
        {21_649, 10_196},
        {56_464, 10_025},
        {60_194, 10_207},
        {34_064, 10_537},
        {47_914, 10_441}
      ]
    },
    stalker: %{
      body: 33_101,
      at: {3.4, 0.2},
      # Decimate, Punish twice, Razor Storm, Punish.
      casts: [{-200, 48_033}, {1_100, 48_584}, {2_000, 48_584}, {2_900, 39_561}, {3_700, 48_584}],
      gear: [
        {22_533, 10_013},
        {17_947, 9_964},
        {23_606, 10_194},
        {63_694, 10_031},
        {54_835, 10_135},
        {60_306, 10_533},
        {67_593, 10_183}
      ]
    },
    medic: %{
      body: 33_281,
      at: {-4.8, -4.2},
      # Discharge, Fissure, Discharge.
      casts: [{-400, 58_832}, {1_200, 41_843}, {2_700, 58_832}],
      gear: [
        {11_730, 10_142},
        {60_308, 10_185},
        {60_329, 10_138},
        {47_527, 10_188},
        {61_835, 10_190},
        {60_227, 10_402},
        {67_586, 10_532}
      ]
    },
    spellslinger: %{
      body: 32_948,
      at: {4.8, -3.8},
      # Flame Burst, Ignite, Quick Draw, Magnum.
      casts: [{-400, 46_690}, {700, 34_756}, {2_100, 43_468}, {3_500, 88_040}],
      gear: [
        {11_950, 9_468},
        {19_327, 10_178},
        {59_793, 10_173},
        {17_170, 10_144},
        {63_297, 10_191},
        {31_823, 8_098},
        {67_590, 10_534}
      ]
    },
    esper: %{
      body: 33_164,
      at: {0.8, -5.0},
      # Telekinetic Strike, Illusionary Blades, Telekinetic Strike twice.
      casts: [{-600, 32_893}, {900, 77_278}, {1_600, 32_893}, {3_000, 32_893}],
      gear: [
        {14_272, 9_222},
        {25_722, 10_158},
        {60_339, 10_157},
        {60_256, 10_150},
        {65_121, 9_945},
        {61_399, 9_917},
        {67_580, 10_535}
      ]
    }
  ]

  @neutral 219
  @cheer 28

  # From the signal until the film starts: the client loads the models.
  @load_ms 5_000
  @kill_at 4_300
  @turn_at 5_900
  @turn_ms 300
  @cheer_at 6_200

  @doc "The stages by world."
  @spec stages() :: %{pos_integer() => stage()}
  def stages, do: @stages

  @doc "The stage in `world`."
  @spec stage(pos_integer()) :: stage()
  def stage(world), do: Map.fetch!(@stages, world)

  @doc "When the boss falls (ms into the film)."
  def kill_at, do: @kill_at

  @doc "From the signal until the film starts (ms)."
  def load_ms, do: @load_ms

  @doc "The five on a stage: `%{class:, creature:, body:, outfit:, place:, casts:}`."
  @spec fighters(stage()) :: [map()]
  def fighters(stage) do
    for {{class, fighter}, floor} <- Enum.zip(@fighters, stage.floor) do
      {creature, outfit} = Enum.at(fighter.gear, stage.tier - 1)
      {right, ahead} = fighter.at

      %{
        class: class,
        creature: creature,
        body: fighter.body,
        outfit: outfit,
        place: place(stage, {right, floor, ahead - stage.reach}),
        casts: fighter.casts
      }
    end
  end

  @doc "The point `{right, up, ahead}` of the boss, as the fighters look at it."
  @spec place(stage(), {number(), number(), number()}) :: {float(), float(), float()}
  def place(stage, from_boss) do
    {x, y, z} = stage.center
    {dx, dy, dz} = turned(stage, from_boss)
    {x + dx, y + dy, z + dz}
  end

  @doc "The direction `{right, up, ahead}` in the world."
  @spec turned(stage(), {number(), number(), number()}) :: {float(), float(), float()}
  def turned(stage, {right, up, ahead}) do
    angle = stage.ahead * :math.pi() / 180
    {sin, cos} = {:math.sin(angle), :math.cos(angle)}
    {-cos * right + sin * ahead, up / 1, sin * right + cos * ahead}
  end

  @impl true
  def on_signal(name, _data, ctx) when name in ["endboss", "endboss_off"] do
    {world, _} = Context.zone(ctx)
    stage = stage(world)
    if name == "endboss", do: start(stage), else: clear(stage) ++ real_boss(stage, false)
  end

  def on_signal(_name, _data, _ctx), do: :ok

  @impl true
  def on_timer(:cinematic, film, _ctx), do: [{:cinematic, :players, film}]

  def on_timer({:cast, who, _}, {spell, target}, _ctx),
    do: [{:cast, tagged(who), spell, tagged(target), visual_only: true}]

  def on_timer(:kill, _data, _ctx),
    do: [
      {:stop_casting, tagged(:boss)},
      {:set_flags, tagged(:boss), %{invulnerable: false}},
      {:kill, tagged(:boss)}
    ]

  def on_timer({:turn, who}, point, _ctx), do: [{:face, tagged(who), point, @turn_ms}]
  def on_timer({:cheer, who}, _data, _ctx), do: [{:emote, tagged(who), @cheer, :silent}]
  def on_timer(_name, _data, _ctx), do: :ok

  defp start(stage) do
    fighters = fighters(stage)
    camera = place(stage, stage.film.last_place())

    clear(stage) ++
      for(id <- stage.real, do: {:hide_from, :players, {:creature_id, id}}) ++
      real_boss(stage, true) ++
      boss(stage) ++
      Enum.flat_map(fighters, &fighter(stage, &1, camera)) ++
      for {at, spell, target} <- stage.strikes do
        {:timer, {:cast, :boss, at}, @load_ms + at, {spell, target}}
      end ++
      [{:timer, :cinematic, @load_ms, stage.film}, {:timer, :kill, @load_ms + @kill_at}]
  end

  defp clear(stage) do
    [{:cancel_timers}] ++
      for(who <- [:boss | Keyword.keys(@fighters)], do: {:despawn, tagged(who)}) ++
      for(id <- stage.real, do: {:show_to, :players, {:creature_id, id}})
  end

  # The dungeon's own boss stands there unseen; it is not to attack the players who watch.
  defp real_boss(stage, passive?),
    do: for(id <- stage.real, do: {:set_flags, {:creature_id, id}, %{passive: passive?}})

  defp boss(%{boss: boss} = stage) do
    [
      {:spawn, boss.creature, stage.center,
       tag: :boss,
       yaw: yaw(stage.center, place(stage, {0.0, 0.0, -10.0})),
       scale: boss.scale,
       faction: @neutral,
       keep_height: true,
       scenery: true},
      {:set_flags, tagged(:boss), %{invulnerable: true, passive: true, stationary: true}}
      | for(effect <- boss.effects, do: {:visual_effect, tagged(:boss), effect})
    ]
  end

  defp fighter(stage, fighter, {x, _, z}) do
    who = fighter.class
    {_, y, _} = fighter.place

    [
      {:spawn, fighter.creature, fighter.place,
       tag: who,
       yaw: yaw(fighter.place, stage.center),
       faction: @neutral,
       display_info: fighter.body,
       outfit_info: fighter.outfit,
       keep_height: true,
       scenery: true},
      {:set_flags, tagged(who), %{invulnerable: true, passive: true, stationary: true}},
      {:timer, {:turn, who}, @load_ms + @turn_at, {x, y, z}},
      {:timer, {:cheer, who}, @load_ms + @cheer_at}
      | for(
          {at, spell} <- fighter.casts,
          do: {:timer, {:cast, who, at}, @load_ms + at, {spell, :boss}}
        )
    ]
  end

  defp tagged(who), do: {:spawned, who}

  defp yaw({x, _, z}, {to_x, _, to_z}), do: :math.atan2(x - to_x, z - to_z)
end
