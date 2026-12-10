defmodule BezgelorWorld.Zone.DeathHooks do
  @moduledoc """
  What the zone instance does when a player dies and picks how to come back
  (the rules: `BezgelorWorld.Death`; places: `BezgelorWorld.HoloCrypt`). One call
  per event, like `BezgelorWorld.Zone.ServiceHooks`:

    * `died/3`: the player died (its corpse lies where it fell); open its death record, send the
      dialog (ServerResurrectionShow: countdown, Wake Here cost and cooldown,
      auto-release timer, the options), start the auto-release timer and show
      the Death tutorial (Tutorial 289: "You have died! ... revive at a nearby
      holo-crypt or pay a fine to revive here"). The Stuck window's death
      (`:stuck_death` on the player, `BezgelorWorld.Zone.UnstuckHooks`) is a way
      out: its record offers only `Death.way_out_options/1`, so no choice, and
      no other player's resurrection, wakes it where it fell;
    * `resurrect/4`: ClientResurrectAccept. The choice is checked
      (`Death.check/4`) and paid for; a refused choice sends the dialog again,
      because the client closes it as soon as a button is pressed (Death.lua
      `OnResurrectHere`);
    * `info/3`: the auto-release timer fired: the player wakes at the nearest
      Holo-Crypt;
    * `resurrect_other/3`: ClientResurrectRequest: the player casts its class's
      resurrection spell at its dead target (NexusForever
      `ResurrectionManager.Resurrect(uint)`);
    * `rez_request/4`: that spell's Resurrect effect landed: the dead player is
      told (ServerResurrectRequest, ServerResurrectionUpdate) and may accept;
    * `left/2`: the player left the zone.

  Records live in `state.death` (per player guid). The zone's `revive` (health,
  death state, ghost and control) is passed in as a function; the Holo-Crypt
  and Exit Instance moves are the ordinary teleport (the connection's
  `{:teleport_to, ...}` and `Instances.exit_instance/2`), sent after the revive
  so the connection no longer controls a ghost.
  """

  require Logger

  alias BezgelorProtocol.{Connection, PacketWriter}

  alias BezgelorProtocol.Packets.World.{
    ServerResurrectRequest,
    ServerResurrectionShow,
    ServerResurrectionUpdate
  }

  alias BezgelorCore.Entity
  alias BezgelorWorld.{Death, GameModes, HoloCrypt, Stuck}
  alias BezgelorWorld.Ability.Wallet
  alias BezgelorWorld.Zone.PublicEvents

  # The death tutorial (Tutorial 289, TutorialPage 226, LocalizedText 439062).
  @death_tutorial 289

  # The class resurrection spells ("<Class> - Resuscitate / Resurrect / Awaken -
  # Class Res", Spell4; Class: 1 Warrior, 2 Engineer, 3 Esper, 4 Medic,
  # 5 Stalker, 7 Spellslinger). NexusForever's ResurrectionManager.Resurrect(uint)
  # lists the first four and gives the Esper and the Spellslinger the Medic's;
  # the client tables have their own (32935, 39079).
  @rez_spells %{1 => 42_839, 2 => 42_838, 3 => 32_935, 4 => 30_330, 5 => 42_840, 7 => 39_079}
  @rez_spell_default 30_330
  # How far a player may stand from the corpse to resurrect it (the spells'
  # range is checked by the cast; this only stops a request across the map).
  @rez_reach 40.0

  @type revive :: (map(), non_neg_integer(), atom(), float() -> map())

  # -- dying ----------------------------------------------------------------------

  @doc """
  Player `guid` died, to `attacker` (a unit guid, or nil); it controls ghost unit `ghost_guid`,
  0 when it stays its corpse (the default). A death that a game mode says ends the character's
  run (`BezgelorWorld.GameModes.death/1`, a hardcore death) ends it; any other opens the dialog,
  and may cost experience (`BezgelorWorld.GameModes.death_xp_loss/2`).
  """
  @spec died(map(), non_neg_integer(), non_neg_integer(), non_neg_integer() | nil) :: map()
  def died(state, guid, ghost_guid, attacker \\ nil) do
    # A GM's kill (`admin/5` `:kill`) marks the player first; the mark is for this death only.
    gm? = match?(%{gm_death: true}, state.player_info[guid])

    state =
      if gm?,
        do: put_in(state.player_info[guid], Map.delete(state.player_info[guid], :gm_death)),
        else: state

    case state.player_info[guid] do
      %{character: character} = info ->
        way_out? = Map.get(info, :stuck_death) == true
        place = Death.place(state.zone_id)
        killer = killer(state, attacker)
        entity = state.entities[guid]

        death = %{
          character: character,
          name: character_name(info),
          level: (entity && entity.level) || Map.get(character, :level, 1),
          world_id: state.zone_id,
          world_zone_id: (entity && entity.zone_id) || Map.get(character, :world_zone_id),
          place: place,
          way_out?: way_out?,
          gm?: gm?,
          killer_type: killer.type,
          killer_name: killer.name,
          killer_creature_id: killer.creature_id
        }

        case GameModes.death(death) do
          {:end_run, mode, record} ->
            run_ended(state, guid, info, ghost_guid, death, mode, record)

          :normal ->
            state
            |> ordinary_died(guid, info, place, way_out?, ghost_guid)
            |> lose_xp(guid, GameModes.death_xp_loss(character, death))
        end

      _ ->
        state
    end
  end

  defp ordinary_died(state, guid, info, place, way_out?, ghost_guid) do
    character = info.character
    values = Death.values()
    now = now()
    cooldown_left = cooldown_left(character, place)
    countdown = if place == :pvp, do: 0, else: values.countdown_ms
    force_ms = if place == :pvp, do: 0, else: values.force_rez_ms

    cost =
      if place == :open and not way_out?,
        do: Death.wake_here_cost(Map.get(character, :level, 1)),
        else: 0

    token = make_ref()

    if force_ms > 0, do: Process.send_after(self(), {:death, {:force, guid, token}}, force_ms)

    record = %{
      place: place,
      ghost_guid: ghost_guid,
      options:
        if(way_out?,
          do: Death.way_out_options(place),
          else: Death.options(place, cooldown_left, false)
        ),
      way_out: way_out?,
      countdown_until: now + countdown,
      force_at: if(force_ms > 0, do: now + force_ms),
      token: token,
      cost: cost,
      caster_request: nil
    }

    state = put_record(state, guid, record)
    send_show(state, guid, record, cooldown_left)

    if place != :pvp and is_integer(Map.get(character, :id)) do
      cid = character.id

      Task.start(fn ->
        safely(fn -> BezgelorWorld.Tutorials.send_tutorial(cid, @death_tutorial) end)
      end)
    end

    Logger.info(
      "[Death] #{character_name(info)} died in world #{state.zone_id} (#{place}); options 0x#{Integer.to_string(record.options, 16)}, " <>
        "countdown #{countdown} ms, Wake Here #{cost} copper, cooldown #{cooldown_left} ms, auto-release #{force_ms} ms",
      character_id: Map.get(character, :id)
    )

    :telemetry.execute([:bezgelor, :death, :died], %{count: 1}, %{
      world_id: state.zone_id,
      place: place,
      mode: Death.mode()
    })

    state
  end

  # -- experience lost to a death (BezgelorWorld.GameModes) ------------------------------------

  defp lose_xp(state, _guid, fraction) when fraction <= 0, do: state

  defp lose_xp(state, guid, fraction) do
    case state.player_info[guid] do
      %{character: _} = info ->
        {info, lost} = BezgelorWorld.Zone.PlayerQuests.lose_xp(info, fraction)

        if lost > 0 and is_pid(info[:connection]) do
          for {opcode, payload} <-
                BezgelorWorld.PlayerCommands.packets(["You lost #{lost} experience."]),
              do: Connection.send_packet(info.connection, opcode, payload)
        end

        put_in(state.player_info[guid], info)

      _ ->
        state
    end
  end

  # -- a death that ends the run (BezgelorWorld.GameModes, a hardcore death) ---------------------

  # No way back: the record offers nothing (no button, no auto-release, no resurrection from
  # another player). The run ends now in the database, so a disconnect changes nothing; the
  # realm hears of it; after the mode's delay the player returns to character select.
  defp run_ended(state, guid, info, ghost_guid, death, mode, mode_record) do
    character = info.character
    token = make_ref()
    delay = mode.logout_delay_ms
    id = Atom.to_string(mode.id)

    record = %{
      place: death.place,
      ghost_guid: ghost_guid,
      options: 0,
      way_out: false,
      run_ended: mode.id,
      countdown_until: now(),
      force_at: nil,
      token: token,
      cost: 0,
      caster_request: nil
    }

    state = put_record(state, guid, record)

    ended =
      if is_integer(Map.get(character, :id)),
        do: safely(fn -> BezgelorDb.Characters.end_mode_run(character.id, id, mode_record) end)

    state =
      update_character(
        state,
        guid,
        &Map.merge(&1, %{mode_ended_at: ended_at(ended), mode_ended_by: id})
      )

    with %{connection: connection} when is_pid(connection) <- info do
      for {opcode, payload} <- BezgelorWorld.PlayerCommands.packets([GameModes.farewell(mode)]),
          do: Connection.send_packet(connection, opcode, payload)
    end

    Process.send_after(self(), {:death, {:run_ended_logout, guid, token}}, delay)

    if mode.announce do
      text =
        GameModes.announcement(
          mode,
          Map.put(death, :place_name, place_name(state.zone_id, death.world_zone_id))
        )

      Task.start(fn ->
        safely(fn -> BezgelorWorld.Portal.broadcast_system_message(text, :medium) end)
      end)
    end

    Logger.info(
      "[GameModes] #{death.name}'s #{id} run ended at level #{death.level} in world #{state.zone_id} (#{death.place}), " <>
        "killer #{inspect(death.killer_name || death.killer_type)}; stored: #{inspect(ended)}",
      character_id: Map.get(character, :id)
    )

    :telemetry.execute([:bezgelor, :game_mode, :run_ended], %{count: 1}, %{
      mode: mode.id,
      world_id: state.zone_id,
      level: death.level,
      place: death.place
    })

    state
  end

  # A GM revives a character whose run just ended, before it left: the run goes on.
  defp run_restored(state, guid, info) do
    if is_integer(cid(info)),
      do: safely(fn -> BezgelorDb.Characters.restore_mode_run(cid(info)) end)

    Logger.info("[GameModes] GM: #{character_name(info)} revived; the run goes on")
    update_character(state, guid, &Map.merge(&1, %{mode_ended_at: nil, mode_ended_by: nil}))
  end

  defp ended_at({:ok, %DateTime{} = at}), do: at
  defp ended_at(_), do: DateTime.utc_now() |> DateTime.truncate(:second)

  # Who dealt the last blow: its kind, name and creature id (each may be nil).
  # Players are in the zone's entities, creatures in its creature table (`Zone.Creatures`).
  defp killer(state, attacker) when is_integer(attacker) do
    case state.entities[attacker] || creature_entity(state, attacker) do
      %Entity{type: :player, name: name} ->
        %{type: :player, name: name, creature_id: nil}

      %Entity{creature_id: creature_id, name: name} ->
        name =
          if is_binary(name) and name != "",
            do: name,
            else: safely(fn -> BezgelorWorld.BugReport.Context.creature_name(creature_id) end)

        %{type: :creature, name: name, creature_id: creature_id}

      _ ->
        %{type: nil, name: nil, creature_id: nil}
    end
  end

  defp killer(_state, _attacker), do: %{type: nil, name: nil, creature_id: nil}

  defp creature_entity(%{zone_creatures: %{creatures: creatures}}, guid) do
    case creatures[guid] do
      %{entity: %Entity{} = entity} -> entity
      _ -> nil
    end
  end

  defp creature_entity(_state, _guid), do: nil

  defp place_name(world_id, zone_id),
    do: safely(fn -> BezgelorWorld.BugReport.Context.world_name(world_id, zone_id) end)

  # -- choosing ---------------------------------------------------------------------

  @doc """
  ClientResurrectAccept: player `guid` picked ResurrectionType `rez_type`.
  `revive.(state, guid, method, health_fraction)` brings it back where it lies.
  """
  @spec resurrect(map(), non_neg_integer(), non_neg_integer() | atom(), revive()) :: map()
  def resurrect(state, guid, rez_type, revive) do
    case {state.player_info[guid], record(state, guid)} do
      # A character whose run ended has no way back (`run_ended/7`).
      {_, %{run_ended: _}} ->
        state

      {%{ghost: %{}} = info, %{} = record} ->
        option = if is_atom(rez_type), do: rez_type, else: Death.option(rez_type)
        cooldown_left = cooldown_left(info.character, record.place)
        credits = if option == :wake_here, do: credits(info.character), else: 0
        p = %{cooldown_left_ms: cooldown_left, credits: credits, cost: record.cost}

        case Death.check(option, record, now(), p) do
          :ok -> take(state, guid, info, record, option, revive)
          {:error, reason} -> refuse(state, guid, info, record, option, reason, cooldown_left)
        end

      # Dead without a record (its character could not be read when it died): Wake Here as before.
      {%{ghost: %{}}, nil} ->
        revive.(state, guid, :wake_here, Death.values().wake_here_health)

      _ ->
        state
    end
  end

  # A battleground's Wake Here is its respawn: the open world's cooldown does not apply there.
  defp cooldown_left(_character, :pvp), do: 0
  defp cooldown_left(character, _place), do: Death.cooldown_left_ms(Map.get(character, :wake_here_ready_at), DateTime.utc_now())

  defp take(state, guid, info, record, :wake_here, revive) do
    character = info.character

    case charge(character, record.cost) do
      {:ok, packets} when record.place == :pvp ->
        Enum.each(packets, &send_struct(info.connection, &1))
        finish(state, guid, record, :wake_here, revive, Death.values().wake_here_health, %{})

      {:ok, packets} ->
        Enum.each(packets, &send_struct(info.connection, &1))
        tier = tier(character)
        cooldown = Death.values().wake_here_cooldown_ms.(tier)
        ready_at = DateTime.add(DateTime.utc_now(), cooldown, :millisecond)
        persist_cooldown(character, ready_at)
        state = update_character(state, guid, &Map.put(&1, :wake_here_ready_at, ready_at))
        # The connection's copy too: the next zone the player enters reads it.
        send(info.connection, {:run, self(), make_ref(), &session_cooldown(&1, ready_at)})
        finish(state, guid, record, :wake_here, revive, Death.values().wake_here_health, %{cost: record.cost, cooldown_ms: cooldown})

      {:error, reason} ->
        refuse(state, guid, info, record, :wake_here, reason, 0)
    end
  end

  defp take(state, guid, info, record, :wake_here_token, revive) do
    character = info.character
    cost = Death.token_cost()

    case spend_tokens(character, cost) do
      {:ok, packets} ->
        Enum.each(packets, &send_struct(info.connection, &1))
        finish(state, guid, record, :wake_here_token, revive, Death.values().wake_here_health, %{tokens: cost})

      {:error, reason} ->
        cooldown_left = Death.cooldown_left_ms(Map.get(character, :wake_here_ready_at), DateTime.utc_now())
        refuse(state, guid, info, record, :wake_here_token, reason, cooldown_left)
    end
  end

  defp take(state, guid, info, record, :holocrypt, revive), do: holocrypt(state, guid, info, record, revive, :chosen)

  defp take(state, guid, info, record, :exit_instance, revive) do
    state = finish(state, guid, record, :exit_instance, revive, 1.0, %{})
    ref = make_ref()
    send(info.connection, {:run, self(), ref, &BezgelorWorld.Instances.exit_instance(&1, :death)})
    state
  end

  defp take(state, guid, _info, %{caster_request: request} = record, :caster, revive),
    do: finish(state, guid, record, :caster, revive, request.fraction, %{caster: request.caster})

  # Holo-Crypt: back at the nearest one (BezgelorWorld.HoloCrypt), else the
  # /c stuck places (bind point, zone entry).
  defp holocrypt(state, guid, info, record, revive, how) do
    location = holo_destination(state, guid, info)
    state = finish(state, guid, record, :holocrypt, revive, Death.values().holocrypt_health, %{forced: how == :forced, to: location && location.position})

    if location do
      # The full world change, also within the same world: the in-place move
      # (ServerLoadingScreen) right after the wake crashed the real client
      # (docs/research/2026-10-14-death-ghost-and-holocrypt-wake.md).
      send(info.connection, {:teleport_to, Map.merge(location, %{source: :holocrypt, world_change: true})})
    else
      Logger.warning("[Death] #{character_name(info)}: no Holo-Crypt in world #{state.zone_id}; woke where they fell")
    end

    state
  end

  defp holo_destination(state, guid, info) do
    entity = state.entities[guid]
    position = (entity && entity.position) || {0.0, 0.0, 0.0}
    faction = Map.get(info.character, :faction_id)
    ctx = %{world_id: state.zone_id, position: position, faction_id: faction}

    found =
      if BezgelorWorld.Instances.Rules.instanced?(state.zone_id) do
        objectives = PublicEvents.unit_view(state, guid).public_event_objectives
        HoloCrypt.instance(ctx, fn id -> Map.get(objectives, id) == 2 end)
      else
        HoloCrypt.open_world(ctx)
      end

    case found do
      {:ok, location, _label} ->
        location

      nil ->
        case Stuck.destination(Map.put(ctx, :bind, nil)) do
          {:ok, location, _kind, _label} -> Map.delete(location, :source)
          _ -> nil
        end
    end
  rescue
    error ->
      Logger.warning("[Death] Holo-Crypt lookup failed: #{Exception.message(error)}")
      nil
  end

  defp finish(state, guid, record, method, revive, fraction, details) do
    info = state.player_info[guid]
    state = revive.(state, guid, method, fraction)
    state = drop_record(state, guid)

    Logger.info(
      "[Death] #{character_name(info)} woke (#{method}) in world #{state.zone_id} after the #{record.place} dialog #{inspect(details)}",
      character_id: cid(info)
    )

    :telemetry.execute([:bezgelor, :death, :resurrected], %{count: 1}, Map.merge(%{method: method, world_id: state.zone_id, mode: Death.mode()}, details))

    state
  end

  defp refuse(state, guid, info, record, option, reason, cooldown_left) do
    Logger.warning("[Death] #{character_name(info)}: #{inspect(option)} refused (#{inspect(reason)})",
      character_id: cid(info)
    )

    :telemetry.execute([:bezgelor, :death, :refused], %{count: 1}, %{option: option, reason: reason})
    # The client closed its dialog when the button was pressed: open it again.
    send_show(state, guid, record, cooldown_left)
    state
  end

  # -- the auto-release timer ---------------------------------------------------------

  @doc "A `{:death, msg}` zone message (the auto-release timer)."
  @spec info(map(), term(), revive()) :: map()
  def info(state, {:force, guid, token}, revive) do
    with %{token: ^token} = record <- record(state, guid),
         %{ghost: %{}} = info <- state.player_info[guid] do
      Logger.info("[Death] #{character_name(info)}: auto-release to a Holo-Crypt")
      :telemetry.execute([:bezgelor, :death, :auto_release], %{count: 1}, %{world_id: state.zone_id})
      holocrypt(state, guid, info, record, revive, :forced)
    else
      _ -> state
    end
  end

  # The time of a character whose run ended is up: back to character select (the connection's
  # `{:force_logout, reason}`), unless a GM revived it meanwhile (the record is gone).
  def info(state, {:run_ended_logout, guid, token}, _revive) do
    with %{token: ^token, run_ended: mode_id} <- record(state, guid),
         %{connection: connection} = info when is_pid(connection) <- state.player_info[guid] do
      Logger.info("[GameModes] #{character_name(info)}: back to character select")
      send(connection, {:force_logout, {:game_mode, mode_id}})
    end

    state
  end

  def info(state, _msg, _revive), do: state

  # -- another player's resurrection -------------------------------------------------------

  @doc """
  ClientResurrectRequest: player `guid` resurrects its target. `cast.(state,
  guid, request)` starts a cast (the zone's ordinary player cast).
  """
  @spec resurrect_other(map(), non_neg_integer(), (map(), non_neg_integer(), map() -> map())) :: map()
  def resurrect_other(state, guid, cast) do
    with %{ghost: nil, target: target} = info when is_integer(target) <- state.player_info[guid],
         %{ghost: %{}} <- state.player_info[target],
         %Entity{position: from} <- state.entities[guid],
         %Entity{position: to} <- state.entities[target],
         true <- Stuck.distance(from, to) <= @rez_reach || {:error, :too_far} do
      spell = Map.get(@rez_spells, Map.get(info.character, :class), @rez_spell_default)
      Logger.info("[Death] #{character_name(info)} resurrects player #{target} (spell #{spell})")
      cast.(state, guid, %{spell4_id: spell, target_id: target})
    else
      reason ->
        Logger.warning("[Death] player #{guid}: resurrect request refused (#{inspect(reason, limit: 3)})")
        state
    end
  end

  @doc """
  A Resurrect spell effect from `caster` landed on dead player `target`, to
  come back with `fraction` of its health (NexusForever
  `ResurrectionManager.ResurrectRequest`). The first request stands. A death
  that is a way out takes none: it would wake the player where it was caught.
  """
  @spec rez_request(map(), non_neg_integer(), non_neg_integer(), float(), non_neg_integer()) :: map()
  def rez_request(state, target, caster, fraction, spell_id \\ 0) do
    with %{ghost: %{}} = info <- state.player_info[target],
         %{caster_request: nil} = record <- record(state, target),
         false <- Map.get(record, :way_out, false),
         false <- Map.has_key?(record, :run_ended) do
      options = Bitwise.bor(record.options, Death.flag(:caster))
      record = %{record | options: options, caster_request: %{caster: caster, fraction: fraction}}
      state = put_record(state, target, record)
      position = (state.entities[target] && state.entities[target].position) || {0.0, 0.0, 0.0}

      send_struct(info.connection, %ServerResurrectRequest{
        unit_id: caster,
        spell_id: spell_id,
        health_fraction: fraction,
        position: position
      })

      send_struct(info.connection, %ServerResurrectionUpdate{show_rez_flags: options, has_caster_rez_request: true})
      Logger.info("[Death] #{character_name(info)} may accept a resurrection from #{caster}")
      :telemetry.execute([:bezgelor, :death, :rez_offered], %{count: 1}, %{caster: caster, target: target})
      state
    else
      _ -> state
    end
  end

  # -- leaving ------------------------------------------------------------------------

  @doc "Player `guid` left the zone: forget its record (its timer finds nothing)."
  @spec left(map(), non_neg_integer()) :: map()
  def left(state, guid), do: drop_record(state, guid)

  # -- GM tools ----------------------------------------------------------------------------

  @doc """
  `/c death` and the portal: `:status` (the rules, the cooldown, the dialog),
  `:kill` (the player dies at once: to try the dialog), `:revive` (back at
  full health where it lies, no cost) and `:clear_cooldown` (Wake Here ready).
  Returns `{reply, state}`.
  """
  @spec admin(map(), non_neg_integer(), atom(), (map() -> map()), revive()) :: {term(), map()}
  def admin(state, guid, action, kill, revive) do
    case {action, state.player_info[guid]} do
      {_, nil} ->
        {{:error, :not_here}, state}

      {:status, info} ->
        {{:ok, status(state, guid, info)}, state}

      {:kill, %{ghost: nil} = info} ->
        Logger.info("[Death] GM: #{character_name(info_of(state, guid))} killed")
        # A GM's kill never ends a run (`died/4` reads and clears the mark).
        state = put_in(state.player_info[guid], Map.put(info, :gm_death, true))
        {{:ok, :killed}, kill.(state)}

      {:kill, _} ->
        {{:error, :already_dead}, state}

      {:revive, %{ghost: %{}} = info} ->
        record = record(state, guid) || %{place: Death.place(state.zone_id)}

        state =
          if Map.has_key?(record, :run_ended), do: run_restored(state, guid, info), else: state

        {{:ok, :revived}, finish(state, guid, record, :gm, revive, 1.0, %{})}

      {:revive, _} ->
        {{:error, :not_dead}, state}

      {:clear_cooldown, info} ->
        persist_cooldown(info.character, nil)
        send(info.connection, {:run, self(), make_ref(), &session_cooldown(&1, nil)})
        {{:ok, :cleared}, update_character(state, guid, &Map.put(&1, :wake_here_ready_at, nil))}

      _ ->
        {{:error, :unknown_action}, state}
    end
  end

  defp status(state, guid, info) do
    values = Death.values()
    level = Map.get(info.character, :level, 1)

    %{
      mode: Death.mode(),
      dead?: info.ghost != nil,
      place: Death.place(state.zone_id),
      countdown_ms: values.countdown_ms,
      wake_here_cost: Death.wake_here_cost(level),
      wake_here_cooldown_left_ms: Death.cooldown_left_ms(Map.get(info.character, :wake_here_ready_at), DateTime.utc_now()),
      force_rez_ms: values.force_rez_ms,
      record: record(state, guid)
    }
  end

  defp info_of(state, guid), do: state.player_info[guid]

  @doc "The death record of a player (tests, portal), or nil."
  @spec record(map(), non_neg_integer()) :: map() | nil
  def record(state, guid), do: state |> Map.get(:death, %{}) |> Map.get(guid)

  # -- helpers ------------------------------------------------------------------------

  defp put_record(state, guid, record), do: Map.put(state, :death, Map.put(Map.get(state, :death, %{}), guid, record))
  defp drop_record(state, guid), do: Map.put(state, :death, Map.delete(Map.get(state, :death, %{}), guid))

  @doc """
  The player woke: ServerResurrectionShow with `dead` 0 (and no ghost). The client's
  handler (0x1403c1080) then hands movement back to the player's own unit
  (+0x6490 = +0x78), clears the target, and reports `bIsDead` false to the death
  window (`GameLib.GetPlayerDeathState`), which closes it also when the player did
  not press a button (auto-release, a GM revive). NexusForever sends the message only
  with `dead` 1.
  """
  @spec send_alive(map(), non_neg_integer()) :: :ok
  def send_alive(state, guid) do
    with %{connection: connection} <- state.player_info[guid] do
      send_struct(connection, %ServerResurrectionShow{ghost_id: 0, rez_cost: 0, dead: false, show_rez_flags: 0})
    end

    :ok
  end

  defp send_show(state, guid, record, cooldown_left) do
    now = now()

    with %{connection: connection} <- state.player_info[guid] do
      send_struct(connection, %ServerResurrectionShow{
        ghost_id: record.ghost_guid || 0,
        rez_cost: record.cost,
        time_until_rez_ms: max(record.countdown_until - now, 0),
        dead: true,
        show_rez_flags: record.options,
        has_caster_rez_request: record.caster_request != nil,
        time_until_wake_here_ms: cooldown_left,
        time_until_force_rez_ms: if(record.force_at, do: max(record.force_at - now, 0), else: 0)
      })
    end
  end

  defp send_struct(connection, %module{} = packet) do
    {:ok, writer} = module.write(packet, PacketWriter.new())
    Connection.send_packet(connection, module.opcode(), PacketWriter.to_binary(writer))
  end

  defp update_character(state, guid, fun) do
    case state.player_info[guid] do
      %{character: character} = info -> %{state | player_info: Map.put(state.player_info, guid, %{info | character: fun.(character)})}
      _ -> state
    end
  end

  defp credits(%{id: id}) when is_integer(id), do: safely(fn -> Wallet.credits(id) end) || 0
  defp credits(_), do: 0

  defp charge(_character, 0), do: {:ok, []}

  defp charge(%{id: id}, cost) when is_integer(id) do
    safely(fn -> Wallet.charge(id, cost) end) || {:error, :charge_failed}
  end

  defp charge(_, _), do: {:error, :no_character}

  defp spend_tokens(%{account_id: account_id}, cost) when is_integer(account_id) do
    case safely(fn ->
           BezgelorWorld.Account.Currencies.spend(account_id, BezgelorWorld.Account.Currencies.service_token(), cost, "wake_here")
         end) do
      {:ok, _balance, packets} -> {:ok, packets}
      {:error, reason} -> {:error, reason}
      _ -> {:error, :spend_failed}
    end
  end

  defp spend_tokens(_, _), do: {:error, :no_account}

  # Retail mode reads the account tier (Signature halves the cooldown); gentle does not.
  defp tier(character) do
    if Death.mode() == :retail and is_integer(Map.get(character, :account_id)),
      do: safely(fn -> BezgelorWorld.Account.Tier.of(character.account_id) end) || 0,
      else: 0
  end

  @doc false
  # Runs in the connection process (`{:run, ...}`): the session's character keeps the cooldown.
  def session_cooldown(%{session_data: %{character: %{} = character} = session} = state, ready_at),
    do: {:ok, [], %{state | session_data: %{session | character: Map.put(character, :wake_here_ready_at, ready_at)}}}

  def session_cooldown(state, _ready_at), do: {:ok, [], state}

  defp persist_cooldown(%{id: id}, ready_at) when is_integer(id) do
    Task.start(fn -> safely(fn -> BezgelorDb.CharacterServices.set_wake_here_ready_at(id, ready_at) end) end)
  end

  defp persist_cooldown(_, _), do: :ok

  defp safely(fun) do
    fun.()
  rescue
    error ->
      Logger.debug("[Death] #{Exception.message(error)}")
      nil
  catch
    :exit, reason ->
      Logger.debug("[Death] exit #{inspect(reason, limit: 3)}")
      nil
  end

  defp cid(%{character: character}), do: Map.get(character, :id)
  defp cid(_), do: nil

  defp character_name(%{character: %{name: name}}) when is_binary(name), do: name
  defp character_name(_), do: "player"

  defp now, do: System.monotonic_time(:millisecond)
end
