defmodule BezgelorWorld.E2E.NpeUnseenAttackerSessionTest do
  @moduledoc """
  "Something invisible is hitting me. I walked past the turrets" (owner report 51; 36, 37), over
  the wire (`BezgelorWorld.TestClient`): a Dominion Novice wakes in its own New Player Experience
  instance (world 3460) and walks the Dominion lane of The Face of the Enemy as the reporters
  did: past a Sim-Turret (74862), 20 m from it, which opens fire, then to the reports' own
  positions among the Virtual Defense Daguns (73465): report 37's (69 m from the turret),
  36's (116 m), 51's (115 m, where it filed "invisible") and 29's.

  Every hit the client is told of on its player (CombatLogDamage, deflect or immune, with the
  player as the target) must come from a unit the client was sent a ServerEntityCreate for and
  not a ServerEntityDestroy since: the attacker is visible, or it does not hit. And once the
  player is out of the turret's reach and sight, the turret has let go of it.
  """
  use ExUnit.Case, async: false

  alias BezgelorDb.{Accounts, Characters, Realms, Repo}
  alias BezgelorProtocol.{PacketReader, PacketWriter, TcpListener}
  alias BezgelorWorld.TestClient
  alias BezgelorWorld.Zone.Instance

  @moduletag :database
  @moduletag timeout: 300_000

  # CharacterCreation 487: Dominion Cassian (Human) Warrior, Novice.
  @novice_dominion_warrior 487
  @turret 74_862
  @turret_spot {80.83, -864.21, 426.11}
  @passing {100.83, -864.21, 426.11}
  @report_37 {64.6, -872.1, 359.3}
  @report_36 {52.0, -873.2, 313.7}
  @report_51 {53.6, -873.3, 314.6}
  @report_29 {63.0, -874.5, 303.0}

  # ServerCombatLog entry types with cast data, and the bits before it (ServerCombatLog).
  @log_damage 3
  @log_deflect 17
  @log_immune 18

  setup_all do
    {:ok, _} =
      TcpListener.start_link(
        port: 0,
        handler: BezgelorProtocol.Connection,
        handler_opts: [connection_type: :world],
        name: :e2e_npe_unseen_listener
      )

    on_exit(fn -> TcpListener.stop(:e2e_npe_unseen_listener) end)
    {:ok, port: TcpListener.get_port(:e2e_npe_unseen_listener)}
  end

  setup do
    :ok = Ecto.Adapters.SQL.Sandbox.checkout(Repo)
    Ecto.Adapters.SQL.Sandbox.mode(Repo, {:shared, self()})

    email = "npeunseen#{System.unique_integer([:positive])}@test.com"
    {:ok, account} = Accounts.create_account(email, "password123")
    session_key = :crypto.strong_rand_bytes(16)
    {:ok, account} = Accounts.update_session_key(account, Base.encode16(session_key))

    realm =
      List.first(Realms.list_realms()) ||
        elem(
          Realms.create_realm(%{name: "E2E", address: "127.0.0.1", port: 24000, type: :pve}),
          1
        )

    Application.put_env(:bezgelor_realm, :realm_id, realm.id)
    {:ok, account: account, email: email, session_key: session_key}
  end

  test "walking past the Sim-Turrets to the reports' spots, every hit on the player comes from a unit it was sent",
       ctx do
    {client, zone, guid} = wake(ctx)

    {client, known} = walk(client, zone, guid, @passing, MapSet.new(), 0)
    Process.put(:hits, 0)
    turret = unit(zone, @turret, @turret_spot)

    assert eventually(fn ->
             match?(%{ai: %{state: :combat}}, Instance.get_creature(zone, turret))
           end),
           "the turret did not open fire on the player passing it"

    {client, known} = walk(client, zone, guid, @passing, known, 3_000)
    assert MapSet.member?(known, turret), "the client was never sent the turret that fired at it"

    {client, _known} =
      Enum.reduce(
        [{@report_37, 4_000}, {@report_36, 4_000}, {@report_51, 11_000}, {@report_29, 4_000}],
        {client, known},
        fn
          {spot, ms}, {client, known} ->
            {client, known} = walk(client, zone, guid, spot, known, ms)
            require Logger
            Logger.warning("[DIAG] at #{inspect(spot)} hits #{Process.get(:hits)}; player #{inspect((case Instance.get_entity(zone, guid) do {:ok, e} -> {e.health, e.position}; o -> o end))}; near #{inspect(Instance.creatures_in_range(zone, spot, 40.0, true) |> Enum.map(&{&1.entity.creature_id, &1.ai.state, Map.get(&1.entity, :faction)}) |> Enum.frequencies())}")

            refute match?(
                     %{ai: %{state: :combat, threat_table: %{^guid => _}}},
                     Instance.get_creature(zone, turret)
                   ),
                   "the turret still fights the player at #{inspect(spot)}"

            {client, known}
        end
      )

    # The Daguns at report 29's spot did attack: the rule was put to the test.
    assert Process.get(:hits) > 0, "no hit on the player at all"
    TestClient.close(client)
  end

  # -- the walk ------------------------------------------------------------------------

  # Move to `spot`, stay `ms` (the player kept standing), and check every packet that came in:
  # creates and destroys keep `known`, and every hit on the player is from a known unit.
  defp walk(client, zone, guid, spot, known, ms) do
    :ok = Instance.update_entity(zone, guid, &%{&1 | health: 100_000, max_health: 100_000})
    client = move(client, spot)
    {client, packets} = TestClient.collect(client, max(ms, 300))
    require Logger
    logs = for {:server_combat_log, data} <- packets, do: (case PacketReader.read_bits(PacketReader.new(data), 6) do {:ok, type, _} -> {type, hit(data)}; _ -> :bad end)
    Logger.warning("[DIAG] walk to #{inspect(spot)}: #{length(packets)} packets, combat logs #{inspect(Enum.frequencies(logs))}")
    client = TestClient.clear(client)

    known =
      Enum.reduce(packets, known, fn
        {:server_entity_create, data}, known ->
          MapSet.put(known, first_uint32(data))

        {:server_entity_destroy, data}, known ->
          MapSet.delete(known, first_uint32(data))

        {:server_combat_log, data}, known ->
          case hit(data) do
            {caster, ^guid} ->
              Process.put(:hits, (Process.get(:hits) || 0) + 1)

              assert caster == guid or MapSet.member?(known, caster),
                     "at #{inspect(spot)} the player was hit by unit #{caster}, which its client was never shown " <>
                       "(#{inspect(Instance.get_creature(zone, caster) && Instance.get_creature(zone, caster).entity)})"

            _ ->
              :ok
          end

          known

        _, known ->
          known
      end)

    {client, known}
  end

  defp first_uint32(<<guid::little-32, _::bits>>), do: guid

  # {caster, target} of a combat log entry that is a hit (damage, deflect, immune), else nil.
  defp hit(data) do
    {:ok, type, r} = PacketReader.read_bits(PacketReader.new(data), 6)

    skip =
      case type do
        # Six uint32 amounts, three flags, the damage type (3) and the effect type (8).
        @log_damage -> 6 * 32 + 3 + 3 + 8
        # The multi-hit flag.
        @log_deflect -> 1
        @log_immune -> 0
        _ -> nil
      end

    if skip do
      {:ok, _, r} = if skip > 0, do: PacketReader.read_bits(r, skip), else: {:ok, 0, r}
      {:ok, caster, r} = PacketReader.read_uint32(r)
      {:ok, target, _r} = PacketReader.read_uint32(r)
      {caster, target}
    end
  end

  # -- the session ---------------------------------------------------------------------

  # Connect, create a Dominion Novice and enter its tutorial instance (as NpeSessionTest).
  defp wake(ctx) do
    client =
      ctx.port
      |> TestClient.connect()
      |> TestClient.hello_realm(ctx.account.id, ctx.session_key, ctx.email)
      |> TestClient.send_packet(:client_character_list, <<>>)
      |> TestClient.expect(:server_character_list)
      |> elem(0)
      |> TestClient.skip_oracle([:server_entity_create, :server_entity_command])

    {client, character_id} = create_character(client, "Unseendom", @novice_dominion_warrior)
    assert Characters.get_character(ctx.account.id, character_id).level == 1

    select =
      PacketWriter.new() |> PacketWriter.write_uint64(character_id) |> PacketWriter.to_binary()

    client = TestClient.send_packet(client, :client_character_select, select)
    {client, _} = TestClient.expect(client, :server_player_create, 30_000)
    {client, _} = TestClient.expect(client, :server_change_world, 30_000)
    client = TestClient.send_packet(client, :client_entered_world, <<6009::little-16>>)
    {client, _} = TestClient.expect(client, :server_player_entered_world, 120_000)

    zone =
      Enum.find_value(BezgelorWorld.Instances.list(), fn
        %{world_id: 3460, owner: {:solo, ^character_id}, key: key} -> key
        _ -> nil
      end)

    assert zone, "no tutorial instance"
    {TestClient.clear(client), zone, BezgelorCore.EntityId.player(character_id)}
  end

  defp create_character(client, name, creation) do
    payload =
      PacketWriter.new()
      |> PacketWriter.write_uint32_bits(creation)
      |> PacketWriter.write_wide_string(name)
      |> PacketWriter.write_bits(0, 3)
      |> PacketWriter.write_uint32_bits(0)
      |> PacketWriter.write_uint32_bits(0)
      |> PacketWriter.flush_bits()
      |> PacketWriter.to_binary()

    client = TestClient.send_packet(client, :client_character_create, payload)
    {client, reply} = TestClient.expect(client, :server_character_create)
    {:ok, id, r} = PacketReader.read_uint64(PacketReader.new(reply))
    {:ok, 3460, r} = PacketReader.read_uint32(r)
    {:ok, 3, _} = PacketReader.read_bits(r, 6)
    {client, id}
  end

  # ClientEntityCommand: SetPosition.
  defp move(client, {x, y, z}) do
    payload =
      PacketWriter.new()
      |> PacketWriter.write_uint32(1000)
      |> PacketWriter.write_uint32(1)
      |> PacketWriter.write_bits(2, 5)
      |> PacketWriter.write_vector3({x, y, z})
      |> PacketWriter.write_bits(0, 1)
      |> PacketWriter.to_binary()

    TestClient.send_packet(client, :client_entity_command, payload)
  end

  defp unit(zone, creature_id, near) do
    case Instance.creatures_in_range(zone, near, 3.0, true)
         |> Enum.filter(&(&1.entity.creature_id == creature_id)) do
      [c | _] -> c.entity.guid
      [] -> flunk("no creature #{creature_id} near #{inspect(near)}")
    end
  end

  defp eventually(fun, n \\ 100) do
    cond do
      fun.() -> true
      n == 0 -> false
      true -> Process.sleep(50) && eventually(fun, n - 1)
    end
  end
end
