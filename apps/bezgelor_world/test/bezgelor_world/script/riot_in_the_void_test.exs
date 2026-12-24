defmodule BezgelorWorld.Script.RiotInTheVoidTest do
  @moduledoc """
  Riot in the Void (world 1437): the branches (`Scripts.RiotInTheVoid.Run`), and the director in a real zone: the intro, the
  votes, every stage played to its end by its own objectives, the sieges, the elevator and the finale.
  """
  use BezgelorWorld.ScriptCase, async: false

  alias BezgelorProtocol.Packets.World.ServerEntityCreate
  alias BezgelorWorld.Scripts.RiotInTheVoid, as: Adventure
  alias BezgelorWorld.Scripts.RiotInTheVoid.Run

  @pad {-133.3, -518.3, -477.9}
  @dominion 166
  @sturdy 1_000_000_000
  @stages Enum.to_list(403..417)

  defp adventure_zone do
    zone =
      start_zone(
        scripts: [{:map, :all, Adventure, nil}],
        instance: %{kind: :adventure, owner: nil, difficulty: 0, defeated: []}
      )

    assert eventually(fn -> running?(zone, 178) end, 3_000),
           "the intro did not start: #{inspect(script_errors(zone), limit: 3)}"

    zone
  end

  defp join(zone, id \\ 7_701) do
    guid =
      enter(zone, connection(),
        id: id,
        position: @pad,
        character: %{level: 15, faction_id: @dominion}
      )

    :ok = Instance.update_entity(zone, guid, &%{&1 | health: @sturdy, max_health: @sturdy})
    guid
  end

  defp started(event) do
    zone = adventure_zone()
    player = join(zone)
    signal(zone, "stage_#{event}")

    assert eventually(fn -> running?(zone, event) end, 3_000),
           "stage #{event}: #{inspect(script_errors(zone), limit: 3)}"

    {zone, player}
  end

  defp signal(zone, name), do: Instance.scripts(zone, {:signal_maps, name, %{}})
  defp state_of(zone), do: script_state(zone, "RiotInTheVoid")
  defp running?(zone, id), do: match?(%{status: :active}, public_events(zone)[id])
  defp vote(zone), do: get_in(public_events(zone), [179, Access.key(:vote)])

  defp choose(zone, player, vote, choice),
    do:
      Instance.activity(
        zone,
        player,
        {:vote, %{event_id: 179, vote_id: vote, team: 1, choice: choice}}
      )

  defp timer(zone, name), do: trigger(zone, "RiotInTheVoid", :on_timer, [name, nil])

  defp go_to(zone, guid, position),
    do: Instance.update_entity(zone, guid, &%{&1 | position: position})

  defp flags(zone, id), do: zone |> live(id) |> Enum.map(&Map.get(&1, :script_flags, %{}))

  defp live(zone, id),
    do: zone |> creatures_of(id, @pad, 5_000.0) |> Enum.filter(&(&1.ai.state != :dead))

  defp objective(zone, event, id) do
    case public_events(zone)[event] do
      %{objective_states: states} -> Enum.find(states, &(&1.id == id))
      _ -> nil
    end
  end

  defp status(zone, event, id), do: (objective(zone, event, id) || %{})[:status]

  defp active!(zone, event, id),
    do:
      assert(
        eventually(fn -> status(zone, event, id) == :active end, 4_000),
        "#{event}/#{id} is #{inspect(status(zone, event, id))}: #{inspect(script_errors(zone), limit: 3)}"
      )

  # Kills every live unit of a group of the stage.
  defp kill_group(zone, player, event, name) do
    ids = Run.group(event, name)["units"] |> Enum.map(& &1["id"]) |> Enum.uniq()

    assert eventually(fn -> Enum.all?(ids, &(live(zone, &1) != [])) end, 4_000),
           "#{event}: #{name} is not there"

    for id <- ids, c <- live(zone, id), do: damage(zone, c.entity.guid, player, @sturdy)
  end

  defp use_all(zone, player, id) do
    assert eventually(fn -> live(zone, id) != [] end, 3_000)

    for c <- live(zone, id) do
      go_to(zone, player, c.entity.position)
      Instance.activate_unit(zone, player, c.entity.guid, :cast, 1)
      Process.sleep(60)
    end
  end

  describe "the branches" do
    test "the retail videos: the boss, the vote that follows and the finale" do
      for {first, second, boss, vote, fourth, finale} <- [
            {403, 408, 410, 50, 412, 417},
            {405, 413, 409, 44, 404, 417},
            {403, 413, 411, 51, 412, 416},
            # both stages of one plot
            {403, 406, 411, 51, 404, 415},
            {407, 413, 411, 51, 404, 415},
            {405, 408, 409, 44, 414, 416}
          ] do
        assert Run.next([first, second]) == {:stage, boss}
        assert Run.next([first, second, boss]) == {:vote, vote}
        assert fourth in Run.vote_options(vote)
        assert Run.next([first, second, boss, fourth]) == {:stage, finale}
        assert Run.next([first, second, boss, fourth, finale]) == :finished
      end
    end

    test "every pair of choices leads through a boss of an unchosen plot and a vote to a finale" do
      for first <- Run.vote_options(42),
          second <- Run.vote_options(43) do
        {:stage, boss} = Run.next([first, second])
        {plot, 3} = Run.place(boss)
        refute plot in [elem(Run.place(first), 0), elem(Run.place(second), 0)]
        {:vote, vote} = Run.next([first, second, boss])

        for fourth <- Run.vote_options(vote) do
          {:stage, finale} = Run.next([first, second, boss, fourth])

          assert Enum.sort(Enum.map([boss, fourth, finale], &elem(Run.place(&1), 0))) ==
                   ~w(goldbough jarak vadim)
        end
      end
    end

    test "a stage started out of order has a path that leads to it" do
      for event <- @stages do
        path = Run.path_to(event)
        {_plot, stage} = Run.place(event)
        assert length(path) == stage - 1

        case Run.next(path) do
          {:vote, vote} -> assert event in Run.vote_options(vote)
          {:stage, next} -> assert next == event
        end
      end
    end
  end

  describe "the run" do
    test "the intro opens step by step and its end starts the adventure and the first vote" do
      zone = adventure_zone()
      join(zone)
      assert status(zone, 178, 2073) == :active
      assert length(live(zone, 29_527)) + length(live(zone, 29_528)) == 7
      activity(zone, {:advance, 178, 2073, 1})
      active!(zone, 178, 610)
      activity(zone, {:advance, 178, 610, 1})
      active!(zone, 178, 2074)
      activity(zone, {:advance, 178, 2074, 1})
      active!(zone, 178, 652)
      refute running?(zone, 179)

      activity(zone, {:stop, 178, :success})
      assert eventually(fn -> running?(zone, 179) end, 4_000)

      assert eventually(fn -> match?(%{id: 42}, vote(zone)) end, 6_000),
             "the first vote did not open: #{inspect(script_errors(zone), limit: 3)}"

      assert live(zone, 27_535) == []
    end

    # A tester (2026-12-22): "one intel collected, the others give none any more". The client keeps a checklist objective as one
    # bit for each index, so seven prisoners without an index of their own were all done after the first.
    test "each of the seven prisoners of the intro tells his own part" do
      zone = adventure_zone()
      player = join(zone)

      for step <- [2073, 610, 2074] do
        active!(zone, 178, step)
        activity(zone, {:advance, 178, step, 1})
      end

      active!(zone, 178, 652)
      jokers = live(zone, 29_527) ++ live(zone, 29_528)

      assert Enum.sort(
               Enum.map(jokers, &ServerEntityCreate.from_creature(&1).quest_checklist_idx)
             ) ==
               Enum.to_list(0..6)

      for {joker, told} <- Enum.with_index(jokers, 1) do
        go_to(zone, player, joker.entity.position)
        Instance.entity_interact(zone, player, joker.entity.guid)

        if told < 7 do
          assert eventually(fn -> objective(zone, 178, 652).count == told end, 2_000),
                 "prisoner #{told} told nothing: #{inspect(objective(zone, 178, 652))}"
        end
      end

      assert eventually(fn -> status(zone, 178, 652) == :succeeded end, 3_000)
    end

    test "a whole run by its votes: Arms Race, Yard Time, Goldbough, Demented Demolition, Jarak" do
      zone = adventure_zone()
      player = join(zone)
      activity(zone, {:stop, 178, :success})

      # the vote's stage starts, is won, and the group meets the Warden before what follows
      play = fn event ->
        assert eventually(fn -> running?(zone, event) end, 6_000),
               "#{event} did not start: #{inspect(script_errors(zone), limit: 3)}"

        activity(zone, {:stop, event, :success})

        if report = Run.report(event) do
          assert eventually(fn -> running?(zone, report) end, 4_000), "no report after #{event}"
          [warden] = Run.report_data(report)["units"]
          go_to(zone, player, Run.position(warden["at"]))

          assert eventually(fn -> not running?(zone, report) end, 5_000),
                 "report #{report} does not end"
        end
      end

      choose = fn vote, event ->
        assert eventually(fn -> match?(%{id: ^vote}, vote(zone)) end, 8_000),
               "vote #{vote} did not open: #{inspect(script_errors(zone), limit: 3)}"

        choose(zone, player, vote, Enum.find_index(Run.vote_options(vote), &(&1 == event)))
        play.(event)
      end

      choose.(42, 403)
      choose.(43, 408)
      play.(410)
      choose.(50, 412)
      play.(417)

      assert state_of(zone).path == [403, 408, 410, 412, 417]
      assert eventually(fn -> not running?(zone, 179) end, 4_000), "the adventure did not end"
      assert eventually(fn -> length(live(zone, 36_869)) >= 1 end, 3_000), "no exit"
      assert script_errors(zone) == []
    end

    test "a stage that fails starts again" do
      {zone, _player} = started(404)
      activity(zone, {:stop, 404, :failure})
      assert eventually(fn -> not running?(zone, 404) and live(zone, 48_275) == [] end, 3_000)
      assert state_of(zone).event == nil
      timer(zone, {:start, 404})
      assert eventually(fn -> running?(zone, 404) end, 3_000)
      assert eventually(fn -> length(live(zone, 48_275)) == 4 end, 3_000)
      assert length(state_of(zone).path) == 3
    end

    test "the script signal starts any stage, also the one that runs" do
      {zone, _player} = started(403)

      for event <- @stages ++ [417] do
        signal(zone, "stage_#{event}")

        assert eventually(
                 fn -> state_of(zone).event == event and running?(zone, event) end,
                 3_000
               ),
               "stage #{event}: #{inspect(script_errors(zone), limit: 3)}"

        Process.sleep(50)
        assert state_of(zone).event == event
      end

      signal(zone, "stage_999")
      assert state_of(zone).event == 417
      assert script_errors(zone) == []
    end
  end

  describe "the stages end by their own objectives" do
    test "Arms Race: eight caches are set off, then eight armed prisoners come" do
      {zone, player} = started(403)
      assert eventually(fn -> length(live(zone, 27_409)) == 8 end, 3_000)
      use_all(zone, player, 27_409)
      active!(zone, 403, 1738)
      assert status(zone, 403, 602) == :succeeded
      kill_group(zone, player, 403, "armed")

      assert eventually(
               fn -> not running?(zone, 403) and state_of(zone).path == [403] end,
               4_000
             ),
             inspect(objective(zone, 403, 1738))

      assert eventually(fn -> live(zone, 27_409) == [] end, 5_000)
    end

    test "Cold Storage: the elevator goes to Maximum Security, three waves of inmates come, and it goes back" do
      {zone, player} = started(405)

      elevator =
        &trigger(zone, "RiotInTheVoid", :on_activate, [
          %{guid: player},
          %{creature_id: &1, guid: 1},
          :activate
        ])

      height = fn ->
        zone |> Instance.get_entity(player) |> then(fn {:ok, e} -> elem(e.position, 1) end)
      end

      elevator.(27_501)
      assert eventually(fn -> height.() < -940 end, 3_000), "the player was not carried down"
      active!(zone, 405, 1863)

      for n <- 1..3 do
        kill_group(zone, player, 405, "inmates_#{n}")
        Process.sleep(200)
      end

      assert eventually(fn -> not running?(zone, 405) end, 4_000),
             inspect(objective(zone, 405, 1863))

      elevator.(27_525)
      assert eventually(fn -> height.() > -510 end, 3_000), "the player was not carried back"
    end

    test "Shooting Gallery: the prisoners die, the guns fall silent and four consoles are reprogrammed" do
      {zone, player} = started(406)
      kill_group(zone, player, 406, "guards")
      active!(zone, 406, 1766)

      assert eventually(
               fn -> zone |> live(28_150) |> Enum.all?(& &1.script_flags.passive) end,
               3_000
             )

      use_all(zone, player, 28_482)

      assert eventually(fn -> not running?(zone, 406) end, 4_000),
             inspect(objective(zone, 406, 1766))
    end

    test "Felony Geology: six pieces of equipment are secured" do
      {zone, player} = started(407)
      use_all(zone, player, 28_059)

      assert eventually(fn -> not running?(zone, 407) end, 4_000),
             inspect(objective(zone, 407, 605))
    end

    test "Yard Time: the prisoners swing at the guards, who take no harm from it" do
      {zone, _player} = started(408)
      {x, y, z} = Run.position(hd(Run.group(408, "guard_1")["units"])["at"])

      guard = fn ->
        zone |> creatures_of(28_135, {x, y, z}, 2.0) |> Enum.find(&(&1.ai.state != :dead))
      end

      assert eventually(fn -> guard.() != nil end, 3_000)
      %{entity: %{health: health}} = guard.()

      blows = for id <- [27_253, 27_255, 27_256, 27_260], b <- Run.blows(id), do: b

      attackers =
        for id <- [27_253, 27_255], c <- creatures_of(zone, id, {x, y, z}, 4.0), do: c.entity.guid

      assert length(attackers) == 2

      # (a player's connection counts as a viewer of the units it was sent)
      conn = connection()
      for guid <- attackers, do: BezgelorWorld.CreatureViewers.add(guid, conn)

      starts =
        for {:server_spell_start, p} <- collect_packets_for(5_000), do: spell_and_caster(p)

      for guid <- attackers,
          do:
            assert(
              Enum.any?(starts, fn {spell, caster} -> caster == guid and spell in blows end),
              inspect(starts, limit: 20)
            )

      assert guard.().entity.health == health
    end

    test "Yard Time: a guard is saved when both prisoners at him are dead" do
      {zone, player} = started(408)

      assert eventually(
               fn -> length(live(zone, 28_135)) + length(live(zone, 28_136)) == 9 end,
               3_000
             )

      {x, y, z} = Run.position(hd(Run.group(408, "guard_1")["units"])["at"])

      near = fn ->
        for id <- [27_253, 27_255, 27_256, 27_260],
            c <- creatures_of(zone, id, {x, y, z}, 6.0),
            c.ai.state != :dead,
            do: c.entity.guid
      end

      [one, two] = near.()

      damage(zone, one, player, @sturdy)
      Process.sleep(200)
      assert objective(zone, 408, 601).count == 0
      damage(zone, two, player, @sturdy)
      assert eventually(fn -> objective(zone, 408, 601).count == 1 end, 3_000)

      for id <- [27_253, 27_255, 27_256, 27_260],
          c <- live(zone, id),
          do: damage(zone, c.entity.guid, player, @sturdy)

      assert eventually(fn -> not running?(zone, 408) end, 4_000)
    end

    test "Breaking Beakers: twenty pieces of equipment, then the Guardbots that teleport in" do
      {zone, player} = started(413)
      kill_group(zone, player, 413, "bots")
      kill_group(zone, player, 413, "equipment")
      active!(zone, 413, 2188)
      kill_group(zone, player, 413, "teleported")

      assert eventually(fn -> not running?(zone, 413) end, 4_000),
             inspect(objective(zone, 413, 2188))
    end

    test "the three bosses of the Sigma Block; Professor Goldbough fights when she has been spoken to" do
      for {event, id} <- [{409, 27_446}, {411, 27_445}] do
        {zone, player} = started(event)
        kill_group(zone, player, event, "boss")
        assert eventually(fn -> not running?(zone, event) end, 4_000), "#{event}"
        assert live(zone, id) == []
      end

      {zone, player} = started(410)

      assert eventually(
               fn -> match?([%{invulnerable: true, passive: true}], flags(zone, 48_517)) end,
               3_000
             )

      activity(zone, {:advance, 410, 1717, 1})
      active!(zone, 410, 1825)

      assert eventually(
               fn -> match?([%{invulnerable: false, passive: false}], flags(zone, 48_517)) end,
               3_000
             )

      kill_group(zone, player, 410, "boss")
      assert eventually(fn -> not running?(zone, 410) end, 4_000)
    end

    test "The Sky Is Falling: the prisoners and the four generators, in any order" do
      {zone, player} = started(404)
      # (the reboot is a cast of four seconds: four players do one each)
      assert eventually(fn -> length(live(zone, 48_275)) == 4 end, 3_000)

      for {c, who} <-
            Enum.zip(live(zone, 48_275), [
              player,
              join(zone, 7_702),
              join(zone, 7_703),
              join(zone, 7_704)
            ]) do
        go_to(zone, who, c.entity.position)
        Instance.activate_unit(zone, who, c.entity.guid, :cast, 1)
      end

      assert eventually(fn -> status(zone, 404, 1739) == :succeeded end, 8_000),
             inspect(objective(zone, 404, 1739))

      assert running?(zone, 404)
      kill_group(zone, player, 404, "guards")

      assert eventually(fn -> not running?(zone, 404) end, 4_000),
             inspect(objective(zone, 404, 603))
    end

    test "Catching a Ride: Vadim cannot be hurt until his Espers are dead" do
      {zone, player} = started(415)
      assert eventually(fn -> match?([%{invulnerable: true}], flags(zone, 50_752)) end, 3_000)
      kill_group(zone, player, 415, "channelers")
      active!(zone, 415, 1897)

      assert eventually(
               fn -> match?([%{invulnerable: false, passive: false}], flags(zone, 50_752)) end,
               3_000
             )

      kill_group(zone, player, 415, "vadim")
      assert eventually(fn -> not running?(zone, 415) and state_of(zone).complete? end, 4_000)
    end

    test "Final Exam: the group finds Goldbough, then she and six bots fall; the tethers run beside it" do
      {zone, player} = started(416)
      go_to(zone, player, Run.position(hd(Run.group(416, "goldbough")["units"])["at"]))
      active!(zone, 416, 1867)
      active!(zone, 416, 2107)
      for name <- ~w(anchors bots goldbough), do: kill_group(zone, player, 416, name)

      assert eventually(fn -> not running?(zone, 416) and state_of(zone).complete? end, 4_000),
             inspect(objective(zone, 416, 1867))
    end

    test "This Guy's a Riot!: Jarak, then the mercenaries of the drop pods" do
      {zone, player} = started(417)
      kill_group(zone, player, 417, "jarak")
      active!(zone, 417, 1891)
      kill_group(zone, player, 417, "mercenaries")

      assert eventually(fn -> not running?(zone, 417) and state_of(zone).complete? end, 4_000),
             inspect(objective(zone, 417, 1891))
    end
  end

  describe "the sieges" do
    test "waves come while the controls are held, and prisoners who reach them unopposed break them" do
      for {event, gather, place, objective, controls} <- [
            {412, 600, {-156.6, -524.7, -287.5}, 1838, 49_719},
            {414, 1719, {-232.1, -597.9, 119.4}, 1987, 49_691}
          ] do
        {zone, player} = started(event)
        assert status(zone, event, gather) == :active
        go_to(zone, player, place)
        active!(zone, event, objective)
        go_to(zone, player, @pad)
        assert objective(zone, event, objective).count == 100
        timer(zone, {:stage, event, "wave_1"})
        at = Run.position(hd(Run.group(event, "controls")["units"])["at"])

        prisoners = fn ->
          for id <- [27_253, 27_255, 27_256, 27_260], c <- live(zone, id), do: c
        end

        assert eventually(fn -> length(prisoners.()) == 4 end, 3_000)

        # each on its own way round the walls, which ends at the controls
        for c <- prisoners.() do
          assert %{from: from, points: [_ | points]} = c.move
          assert points == Run.way(event, from)
          assert length(points) >= 3
          assert BezgelorWorld.Script.Context.distance(List.last(points), at) < 8.0
        end

        timer(zone, :siege)
        # (a second message, so that the first has been worked off)
        assert %{siege: %{left: 100}} = state_of(zone)
        assert objective(zone, event, objective).count == 100, "nobody is at the controls yet"

        # (the way there is the creatures' own; they are put at its end)
        for c <- prisoners.(), do: put_creature(zone, c.entity.guid, at)
        timer(zone, :siege)

        assert eventually(fn -> objective(zone, event, objective).count == 96 end, 3_000),
               inspect(objective(zone, event, objective))

        assert [%{ai: %{state: _}}] = live(zone, controls)

        for _ <- 1..24, do: timer(zone, :siege)

        assert eventually(fn -> not running?(zone, event) end, 4_000),
               "the controls are broken and the stage goes on"

        assert state_of(zone).event == nil and length(state_of(zone).path) == 3
      end
    end
  end

  describe "the map" do
    # The document's own spawns come with the real world's instance.
    defp real_zone do
      start_zone(
        world_id: 1437,
        instance_id: 893_000 + System.unique_integer([:positive]),
        instance: %{kind: :adventure, owner: {:solo, 1}, difficulty: 0, defeated: []},
        scripts: [{:map, :all, Adventure, nil}]
      )
    end

    defp door(zone, creature, {x, y, z}) do
      [door] = creatures_of(zone, creature, {x, y, z}, 1.0)
      ServerEntityCreate.from_creature(door)
    end

    defp open?(door), do: {12, 2, 4} in door.stats

    test "the gate at the start opens once the group has heard the hologram; the doors on the way stand open" do
      zone = real_zone()
      join(zone)
      gate = fn -> door(zone, 28_242, {-156.56, -525.2, -299.14}) end

      assert %{active_prop_id: 3_551_653, entity_type: 4} = gate.()
      refute open?(gate.())

      for {creature, at} <- [
            {27_494, {-252.72, -495.75, 75.02}},
            {50_233, {-205.76, -498.43, -19.8}},
            {28_242, {-367.74, -465.52, -200.87}},
            {49_378, {-274.28, -955.45, 967.15}}
          ],
          do: assert(open?(door(zone, creature, at)), "#{creature} at #{inspect(at)} is shut")

      # in Maximum Security, a plug, the prop is one of the layout the plug's own map places
      in_the_wing = door(zone, 49_378, {-274.28, -955.45, 967.15})
      assert in_the_wing.active_prop_id == Bitwise.bsl(3169, 32) + 1_181_232
      assert in_the_wing.socket_id == 1749
      assert gate.().socket_id == 0

      for step <- [2073, 610, 2074] do
        active!(zone, 178, step)
        activity(zone, {:advance, 178, step, 1})
      end

      assert eventually(fn -> open?(gate.()) end, 3_000)
    end

    test "the gate is open too when a game master starts a stage" do
      zone = real_zone()
      join(zone)
      signal(zone, "stage_403")
      assert eventually(fn -> open?(door(zone, 28_242, {-156.56, -525.2, -299.14})) end, 3_000)
    end

    test "Maximum Security, which the map does not have, is sent as a plug with the map entry" do
      assert [%ServerEntityCreate{entity_type: 15, socket_id: 1749, plug_id: 1442} = plug] =
               BezgelorWorld.WorldPlugs.packets(1437)

      assert %{residence: [{:server_entity_create, payload}]} =
               BezgelorWorld.Housing.Login.packets(%{id: 7_703, name: "Riot"}, %{
                 world_id: 1437,
                 instance_id: 5
               })

      assert {:server_entity_create, payload} == BezgelorWorld.Housing.encode(plug)
      assert BezgelorWorld.WorldPlugs.packets(1149) == []
    end

    test "every device of a checklist objective has its own index" do
      for {event, group, count} <- [
            {178, "jokers", 7},
            {404, "generators", 4},
            {406, "consoles", 4},
            {407, "equipment", 6}
          ] do
        assert Enum.map(Run.group(event, group)["units"], & &1["checklist"]) ==
                 Enum.to_list(0..(count - 1))
      end
    end
  end

  # Puts a creature at the end of its way.
  # ServerSpellStart: {spell4 id, caster}.
  defp spell_and_caster(payload) do
    alias BezgelorProtocol.PacketReader
    {:ok, _cast, r} = PacketReader.read_uint32(PacketReader.new(payload))
    {:ok, spell, r} = PacketReader.read_bits(r, 18)
    {:ok, _root, r} = PacketReader.read_bits(r, 18)
    {:ok, _parent, r} = PacketReader.read_bits(r, 18)
    {:ok, caster, _} = PacketReader.read_uint32(r)
    {spell, caster}
  end

  defp put_creature({zone_id, instance_id}, guid, position) do
    :sys.replace_state(Instance.via_tuple(zone_id, instance_id), fn state ->
      update_in(state, [Access.key(:zone_creatures), Access.key(:creatures), guid], fn c ->
        c
        |> Map.drop([:script_move, :script_move_until])
        |> Map.put(:move, nil)
        |> put_in([:entity, Access.key(:position)], position)
      end)
    end)
  end
end
