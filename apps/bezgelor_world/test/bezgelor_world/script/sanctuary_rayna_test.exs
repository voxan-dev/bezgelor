defmodule BezgelorWorld.Script.SanctuaryRaynaTest.Spawner do
  @moduledoc false
  use BezgelorWorld.Script

  @impl true
  def on_signal(:spawn, {creature_id, position, level}, _ctx),
    do: [{:spawn, creature_id, position, tag: :boss, level: level, faction: 978}]

  def on_signal(_name, _data, _ctx), do: :ok
end

defmodule BezgelorWorld.Script.SanctuaryRaynaTest do
  @moduledoc """
  Rayna Darkspeaker (28733 / 28732, Sanctuary of the Swordmaiden) in a real zone, her scripts bound as the server binds
  them (`Script.Registry`): a round of Flame Leash, Raging Lava and Smoldering, the Molten Wave with its geysers and its
  six moving walls, and the burndown. The damage is measured on players' health.
  """
  use BezgelorWorld.ScriptCase, async: false

  alias BezgelorCore.Telegraph
  alias BezgelorWorld.Script.{Context, Registry}
  alias BezgelorWorld.Script.SanctuaryRaynaTest.Spawner
  alias BezgelorWorld.Scripts.SanctuaryOfTheSwordmaiden.MoltenWave

  @rayna 28_733
  @rayna_vet 28_732
  @leash 40_458
  @pool 40_943
  @mover 40_769
  @column 37_590
  # Her place in the dungeon.
  @at {5040.48, -758.07, -3319.17}
  @health 40_000

  # -- helpers -------------------------------------------------------------------------------------

  defp spec_for(creature_id) do
    [{_module, spec}] = Registry.lookup(:creature, creature_id)
    spec
  end

  defp zone(boss, difficulty, change \\ & &1) do
    scripts =
      for id <- [boss, @leash, @pool, @mover], {module, spec} <- Registry.lookup(:creature, id) do
        {:creature, [id], module, if(id == boss, do: change.(spec), else: spec)}
      end

    start_zone(
      scripts: [{:map, :all, Spawner, nil} | scripts],
      instance: %{kind: :dungeon, owner: nil, difficulty: difficulty, defeated: []}
    )
  end

  # `offset`: metres from her along x and z.
  defp join(zone, id, {dx, dz}, health \\ @health) do
    {x, y, z} = @at
    guid = enter(zone, connection(), id: id, position: {x + dx, y, z + dz}, luck: false, character: %{level: 50})
    heal(zone, guid, health)
    guid
  end

  defp heal(zone, guid, health \\ @health),
    do: :ok = Instance.update_entity(zone, guid, &(%{&1 | health: health, max_health: health} |> Map.put(:properties, %{33 => 0.0, 101 => 0.0})))

  # The least health each of `players` has had in `ms` (they regain some between two hits).
  defp least(zone, players, ms) do
    stop = System.monotonic_time(:millisecond) + ms

    fn -> Process.sleep(50) && Map.new(players, &{&1, health(zone, &1)}) end
    |> Stream.repeatedly()
    |> Stream.take_while(fn _ -> System.monotonic_time(:millisecond) < stop end)
    |> Enum.reduce(&Map.merge(&1, &2, fn _, a, b -> min(a, b) end))
  end

  defp spawn_unit(zone, creature_id, {dx, dz} \\ {0.0, 0.0}) do
    {x, y, z} = @at
    at = {x + dx, y, z + dz}
    Instance.scripts(zone, {:signal_maps, :spawn, {creature_id, at, 50}})
    guid = eventually(fn -> with [c | _] <- creatures_of(zone, creature_id, at, 3.0), do: c.entity.guid, else: (_ -> nil) end, 3_000)
    assert guid, "#{creature_id} did not spawn: #{inspect(script_errors(zone), limit: 3)}"
    guid
  end

  defp health(zone, player) do
    {:ok, e} = Instance.get_entity(zone, player)
    e.health
  end

  defp place(zone, player) do
    {:ok, e} = Instance.get_entity(zone, player)
    e.position
  end

  defp units(zone, id), do: zone |> creatures_of(id, @at, 150.0) |> Enum.filter(&(&1.entity.health > 0))
  defp held(zone, unit), do: for(a <- (Instance.spell_state(zone, unit) || %{auras: []}).auras, do: a.spell4_id)
  defp casts(zone), do: for({_, action} <- actions(zone), elem(action, 0) == :cast, do: elem(action, 2))
  defp phase(zone), do: script_state(zone, "Rayna Darkspeaker").phase

  defp to_pct(zone, boss, player, pct) do
    c = Instance.get_creature(zone, boss)
    damage(zone, boss, player, c.entity.health - trunc(c.entity.max_health * pct / 100))
  end

  # Only the abilities named, and the waves' 32 s cut to `wave_ms`.
  defp only(spec, names, wave_ms \\ 32_000) do
    phases =
      for p <- spec.phases do
        %{p | on_enter: Enum.map(p.on_enter, &if(match?({:timer, {:enter_phase, _}, _}, &1), do: put_elem(&1, 2, wave_ms), else: &1))}
      end

    abilities =
      for {a, i} <- spec.abilities |> Enum.filter(&(&1.name in names)) |> Enum.with_index(), do: %{a | index: i}

    %{spec | abilities: abilities, phases: phases, auto_attack: false}
  end

  # -- the data ------------------------------------------------------------------------------------

  test "both difficulties: waves at 70% and 40%, the burndown as the second ends; the spells of each difficulty" do
    for id <- [@rayna, @rayna_vet] do
      spec = spec_for(id)
      assert Enum.sort(Enum.map(spec.phases, & &1.id)) == ~w(1 burn m1 m2 p2)
      waves = for p <- spec.phases, p.id in ["m1", "m2"], do: {p.health_below, Enum.find_value(p.on_enter, &with({:cast, _, s, _} <- &1, do: s, else: (_ -> nil)))}
      assert Enum.sort(waves) == [{40.0, 42_236}, {70.0, 42_184}]
      wave = Enum.find(spec.abilities, &(&1.name == "Molten Wave"))
      assert wave.phases == ["burn"] and wave.every_ms == 11_000
      assert wave.spell4_id == if(id == @rayna, do: 42_295, else: 63_350)
    end
  end

  # -- a round ------------------------------------------------------------------------------------

  test "columns of fire burn round her until she is pulled" do
    zone = zone(@rayna, 0, &only(&1, []))
    player = join(zone, 1, {60.0, 0.0})
    boss = spawn_unit(zone, @rayna)
    assert eventually(fn -> length(units(zone, @column)) == 6 end, 3_000)
    assert eventually(fn -> 54_633 in casts(zone) end, 2_000)
    {:ok, :damaged, _} = damage(zone, boss, player, 1)
    assert eventually(fn -> units(zone, @column) == [] end, 3_000)
    assert script_errors(zone) == []
  end

  test "Flame Leash: its unit burns where the player stood and holds them; destroyed, it lets them go" do
    zone = zone(@rayna, 0, &only(&1, ["Flame Leash"]))
    player = join(zone, 1, {20.0, 0.0})
    boss = spawn_unit(zone, @rayna)
    {:ok, :damaged, _} = damage(zone, boss, player, 1)

    assert [leash] = eventually(fn -> with [] <- units(zone, @leash), do: nil end, 9_000)
    {x, _, z} = leash.entity.position
    {px, _, pz} = place(zone, player)
    assert_in_delta x, px, 0.5
    assert_in_delta z, pz, 0.5
    assert eventually(fn -> 42_087 in held(zone, player) end, 2_000), "tied"
    assert eventually(fn -> health(zone, player) < @health end, 3_000), "burned beside it"

    assert {:ok, _, _} = damage(zone, leash.entity.guid, player, 100_000_000)
    assert eventually(fn -> 42_087 not in held(zone, player) end, 2_000), "free"
    assert script_errors(zone) == []
  end

  # A round, begun by hand.
  defp round_begun do
    zone = zone(@rayna_vet, 1, &only(&1, []))
    player = join(zone, 1, {12.0, 0.0}, 100_000_000)
    boss = spawn_unit(zone, @rayna_vet)
    {:ok, :damaged, _} = damage(zone, boss, player, 1)
    trigger(zone, "Rayna Darkspeaker", :on_signal, ["leash", nil])
    begun = System.monotonic_time(:millisecond)
    assert eventually(fn -> 42_059 in casts(zone) end, 3_000), "lava at the leashed player"
    {zone, boss, player, begun}
  end

  defp wave_after(zone, begun) do
    assert eventually(fn -> phase(zone) == "m1" end, 14_000)
    System.monotonic_time(:millisecond) - begun
  end

  defp lavas(zone), do: Enum.count(casts(zone), &(&1 == 42_059))

  test "a wave that falls due in a round waits for its end, 11 s after the leash; the first wave comes first" do
    {zone, boss, player, begun} = round_begun()
    to_pct(zone, boss, player, 35)
    assert_in_delta wave_after(zone, begun), 11_000, 500
    assert lavas(zone) == 5
    assert script_errors(zone) == []
  end

  test "Smoldering that falls due amid the lava comes once the round is over" do
    {zone, _boss, _player, begun} = round_begun()
    trigger(zone, "Rayna Darkspeaker", :on_signal, ["smoldering", nil])
    assert eventually(fn -> 63_319 in casts(zone) end, 14_000)
    assert_in_delta System.monotonic_time(:millisecond) - begun, 11_000, 500
    assert lavas(zone) == 5
    assert script_errors(zone) == []
  end

  test "a leash destroyed ends the lava, and the wave that is due comes" do
    {zone, boss, player, begun} = round_begun()
    to_pct(zone, boss, player, 60)
    [leash] = units(zone, @leash)
    assert {:ok, _, _} = damage(zone, leash.entity.guid, player, 100_000_000)
    assert wave_after(zone, begun) < 5_000
    assert lavas(zone) <= 2
    assert script_errors(zone) == []
  end

  test "a leash every 20 s and Smoldering every 14 s, on both difficulties" do
    for id <- [@rayna, @rayna_vet] do
      every = for a <- spec_for(id).abilities, "1" in a.phases, a.name in ["Flame Leash", "Smoldering"], do: {a.name, a.every_ms}
      assert Enum.sort(every) == [{"Flame Leash", 20_000}, {"Smoldering", 14_000}]
    end
  end

  test "she cannot be interrupted" do
    for id <- [@rayna, @rayna_vet], do: assert(spec_for(id).interrupt_armor == -1)
  end

  test "Smoldering leaves a pool under one player on normal, under three on veteran" do
    for {boss_id, difficulty, spell, pools} <- [{@rayna, 0, 42_322, 1}, {@rayna_vet, 1, 63_319, 3}] do
      zone = zone(boss_id, difficulty, &only(&1, []))
      players = for n <- 1..4, do: join(zone, n, {-30.0 + 15 * n, 15.0}, 1_000_000)
      boss = spawn_unit(zone, boss_id)
      {:ok, :damaged, _} = damage(zone, boss, hd(players), 1)
      trigger(zone, "Rayna Darkspeaker", :on_signal, ["smoldering", nil])
      assert eventually(fn -> Enum.count(players, &(spell in held(zone, &1))) == pools end, 2_000)
      assert units(zone, @pool) == []
      assert eventually(fn -> length(units(zone, @pool)) == pools end, 7_000)
      for p <- players, do: heal(zone, p, 1_000_000)
      assert Enum.count(least(zone, players, 1_500), fn {_, left} -> left < 1_000_000 end) == pools, "the pools burn"
      assert script_errors(zone) == []
    end
  end

  # -- the wave ------------------------------------------------------------------------------------

  test "Molten Wave: she cannot be hurt, the geysers leave everyone about a tenth, then the fight goes on" do
    zone = zone(@rayna_vet, 1, &only(&1, [], 7_000))
    players = for n <- 1..3, do: join(zone, n, {-20.0, 8.0 * n})
    boss = spawn_unit(zone, @rayna_vet)
    to_pct(zone, boss, hd(players), 71)
    assert phase(zone) == "1"
    to_pct(zone, boss, hd(players), 69)
    assert eventually(fn -> phase(zone) == "m1" end, 1_000)
    assert {:error, :invulnerable} = damage(zone, boss, hd(players), 5)

    for {_, left} <- least(zone, players, 5_600), do: assert(left / @health > 0.05 and left / @health < 0.25, "#{left} left")

    assert eventually(fn -> phase(zone) == "p2" end, 4_000)
    for p <- players, do: heal(zone, p, 1_000_000)
    assert {:ok, :damaged, _} = to_pct(zone, boss, hd(players), 39)
    assert eventually(fn -> phase(zone) == "m2" end, 1_000)
    assert eventually(fn -> phase(zone) == "burn" end, 9_000), "the burndown follows the second wave at once"
    assert {:ok, :damaged, _} = damage(zone, boss, hd(players), 5)
    assert script_errors(zone) == []
  end

  test "in a wave she does not give up a player who cannot hurt her and is out of her reach" do
    zone = zone(@rayna_vet, 1, &only(&1, ["Molten Wave"], 20_000))
    player = join(zone, 1, {-20.0, 0.0}, 100_000_000)
    boss = spawn_unit(zone, @rayna_vet)
    to_pct(zone, boss, player, 69)
    assert eventually(fn -> phase(zone) == "m1" end, 1_000)
    {x, y, z} = @at
    Instance.player_moved(zone, player, {x - 125.0, y, z}, {0.0, 0.0, 0.0})
    Process.sleep(12_000)
    assert phase(zone) == "m1"
    assert script_errors(zone) == []
  end

  test "a wave sends six walls, 4 s apart, from the back of the room" do
    zone = zone(@rayna, 0, &only(&1, []))
    player = join(zone, 1, {-20.0, 40.0}, 100_000_000)
    boss = spawn_unit(zone, @rayna)
    to_pct(zone, boss, player, 69)
    start = System.monotonic_time(:millisecond)

    seen =
      Enum.reduce(1..300, %{}, fn _, seen ->
        Process.sleep(100)
        now = System.monotonic_time(:millisecond) - start
        Enum.reduce(units(zone, @mover), seen, &Map.put_new(&2, &1.entity.guid, {now, elem(&1.entity.position, 0)}))
      end)

    times = seen |> Map.values() |> Enum.sort()
    assert length(times) == 6

    for {{at, x}, n} <- Enum.with_index(times) do
      assert_in_delta at, 5_000 + n * 4_000, 500
      assert x > 5080.0
    end
  end

  test "a wall burns everyone it passes but for those in its gap, and the pools outside it" do
    for side <- [0, 2] do
      # (on veteran: on normal, held at 0.08, a player's shield takes a wall's hit and their health does not show it)
      zone = zone(@rayna_vet, 1, &only(&1, []))
      spawn_unit(zone, @rayna_vet)
      {from, to} = MoltenWave.way(side)
      along = fn offset -> if side == 0, do: {0.0, offset}, else: {offset, 0.0} end
      places = [-30.0, -15.0, 0.0, 15.0, 30.0]
      players = for {offset, n} <- Enum.with_index(places, 1), do: {offset, join(zone, n, along.(offset), 1_000_000)}
      for offset <- places, do: spawn_unit(zone, @pool, along.(offset) |> then(fn {a, b} -> if side == 0, do: {a - 20.0, b}, else: {a, b + 20.0} end))
      for {_, p} <- players, do: heal(zone, p, 1_000_000)
      trigger(zone, "Rayna Darkspeaker", :on_timer, [{:wall, 0}, side])
      ms = round(Context.distance(from, to) / MoltenWave.speed() * 1000)
      Process.sleep(1_000)
      [wall] = units(zone, @mover)
      yaw = elem(wall.entity.rotation, 0)
      left = least(zone, Enum.map(players, &elem(&1, 1)), ms - 2_000)

      unhurt = for {offset, p} <- players, left[p] == 1_000_000, do: offset
      assert [gap] = unhurt, "one gap, of those along the wall: #{inspect(for {o, p} <- players, do: {o, left[p]})}"

      # the green strip is drawn over that gap: its area, as it passes them, holds the one it spares
      [strip] = for s <- casts(zone), s in 80_442..80_446, do: s
      [row] = BezgelorData.Store.get_spell4_telegraphs(strip)
      {x, y, z} = @at
      passing = Telegraph.new(row, if(side == 0, do: {x, y, elem(from, 2)}, else: {elem(from, 0), y, z}), yaw)

      for {offset, _} <- players do
        {dx, dz} = along.(offset)
        assert Telegraph.inside?(passing, {x + dx, y, z + dz}, 0.0) == (offset == gap)
      end

      assert [kept] = units(zone, @pool)
      {x, _, z} = kept.entity.position
      {bx, _, bz} = @at
      assert_in_delta if(side == 0, do: z - bz, else: x - bx), gap, 0.5
      assert script_errors(zone) == []
    end
  end

  test "the burndown: a wave every 11 s, one wall as its cast ends" do
    for {boss_id, difficulty, spell} <- [{@rayna, 0, 42_295}, {@rayna_vet, 1, 63_350}] do
      zone = zone(boss_id, difficulty, &only(&1, ["Molten Wave"]))
      player = join(zone, 1, {-20.0, 40.0}, 100_000_000)
      boss = spawn_unit(zone, boss_id)
      {:ok, :damaged, _} = damage(zone, boss, player, 1)
      trigger(zone, "Rayna Darkspeaker", :on_signal, [:phase, "burn"])
      assert eventually(fn -> spell in casts(zone) end, 2_000)
      assert units(zone, @mover) == []
      assert eventually(fn -> length(units(zone, @mover)) == 1 end, 2_500)
      assert script_errors(zone) == []
    end
  end
end
