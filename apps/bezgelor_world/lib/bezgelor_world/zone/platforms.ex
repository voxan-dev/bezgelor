defmodule BezgelorWorld.Zone.Platforms do
  @moduledoc """
  Moving platforms: the captured Platform units (EntityType 11) that have a captured spline
  (`entity_splines.json`): elevators such as Exo-Site N22's and Walker's Bluff's, the Algoroc excavation's, the
  water geysers of Ellevar, Galeras's cargo lifters, Whitevale's ferry, tram and floating rocks, Grimvault's
  Eldan elevators and platforms. Player reports 1000, 1015, 1188, 1288, 1290: no lift at all, since the zone
  spawned Platform units only for the hand-written lift (`Zone.Lifts`).

  Each moves all the time along its spline. The client animates it from one SetPositionSpline command (spline,
  mode, speed, and where on it the unit is now, `BezgelorProtocol.CreatureMovement.platform_commands/2`), sent
  to each player the unit comes into view of; the server keeps the same clock, so its idea of where the unit is
  (who sees it, where a rider stands) holds.

  ## What is retail and what is ours

  The unit, its place, its spline and, for most, its mode are the capture's. A one-way spline (mode 0 or 3:
  Whitevale's ferry and the two skyboats) is run back and forth instead, since what restarted it in retail is
  not in the data. Platform units that are doors (`@doors`) are left out: a door swinging all day is not what
  their one-way spline is for. Where each platform is in its cycle starts at the point nearest its captured place
  when the zone loads (docs/design/designed-values.md, "Moving platforms").

  ## Parked platforms

  A Platform unit an instance's data spawns with `"platform": {"parked": true}` (`BezgelorData.Instances.spawns/2`)
  does not move: the Hycrest Insurrection's drop ship (Creature2 17722), where the run starts (designed: its spline,
  4643, circles the start, but a ship that flew from the moment the instance loaded would have left before the
  first player arrived on it). It is a platform all the same, so a player standing on it, whose client then sends
  positions relative to it, is placed in the zone's coordinates (`to_world/3`); its record has no spline and stays
  where it was spawned (`at`).

  A parked platform whose spawn also names a spline (`"spline": 4643`, with `"mode"` and `"speed"`, 0 and -1 when left
  out: once along it, at its nodes' own times) can be sent off later (`launch/3`, a script's `{:launch_platform, who}`):
  the drop ship stays in place until the group is aboard, then flies. From then on it is a moving platform like the
  others; its record keeps where it was parked (`at`) and the facings of its spline's nodes by time (`facings`), so a
  rider's relative position is turned by where the ship faces now (it turns a full circle on its loop) and a point
  of the parked ship can be found on the flying one (`carried/3`).

  Kept in the zone's state under `:platforms` (`%{guid => platform}`); the creature's state carries the same
  record under `:platform`.
  """

  alias BezgelorCore.Spline
  alias BezgelorData.Store
  alias BezgelorWorld.Zone.Creatures

  @platform 11
  # "Exanite Door - M3182 - Grimvault" (53573): a Platform unit that is a door.
  @doors [53_573]
  @one_way [0, 3]
  @back_and_forth 6

  @type vec :: {float(), float(), float()}
  @type t ::
          %{spline: Spline.t(), started: integer(), yaw: float()}
          | %{spline: nil, started: nil, yaw: float(), at: vec()}

  @doc """
  The spawn definitions of `world_id`'s moving platforms, from the world's object spawns (`zone_data`): plain
  objects kept at their captured height, carrying their captured spline under `:platform_spline`.
  """
  @spec spawn_defs(non_neg_integer(), map()) :: [map()]
  def spawn_defs(world_id, zone_data) do
    for %{entity_type: @platform, creature_id: creature_id, position: [x, y, z]} = s <-
          Map.get(zone_data, :object_spawns, []),
        creature_id not in @doors,
        {:ok, spline} <- [Store.find_entity_spline(world_id, creature_id, {x, y, z})] do
      Map.merge(s, %{
        plain: true,
        keep_height: true,
        platform_spline: spline,
        respawn_time_ms: 0,
        rotation: facing(spline, {x, y, z}) || Map.get(s, :rotation)
      })
    end
  end

  @doc """
  The rotation (`[yaw, 0, 0]`) the spline of `config` gives a unit at `position`: the yaw of the facing
  quaternion of its node nearest there, nil without nodes. The client turns the unit by these facings
  (SetRotationSpline); the capture's own rotation is 0 for every moving platform. The Arboretum's parked
  lift shows the convention: its capture's rotation is its spline's facing to the digit (`Zone.Lifts`).
  """
  @spec facing(map(), vec()) :: [float()] | nil
  def facing(%{spline_id: spline_id}, position) do
    with {:ok, %{nodes: [_ | _] = nodes}} <- Store.get_spline(spline_id),
         %{facing1: qy, facing3: qw} when is_number(qy) and is_number(qw) <-
           Enum.min_by(nodes, &distance(&1, position)) do
      yaw = 2 * :math.atan2(qy, qw)
      [:math.atan2(:math.sin(yaw), :math.cos(yaw)), 0.0, 0.0]
    else
      _ -> nil
    end
  end

  def facing(_config, _position), do: nil

  defp distance(%{position0: nx, position1: ny, position2: nz}, {x, y, z}),
    do: (nx - x) ** 2 + (ny - y) ** 2 + (nz - z) ** 2

  @doc """
  Start the zone's platforms at `now` (the zone clock, ms): `{creatures, platforms}`, each platform's creature
  state carrying its record under `:platform`.
  """
  @spec index(Creatures.t(), integer()) :: {Creatures.t(), %{non_neg_integer() => t()}}
  def index(%Creatures{} = creatures, now) do
    creatures
    |> Creatures.list()
    |> Enum.reduce({creatures, %{}}, fn creature, {creatures, platforms} ->
      with nil <- parked(creature),
           %{} = config <- get_in(creature, [:spawn_def, :platform_spline]),
           {:ok, spline} <- build(config) do
        position = creature.spawn_position

        platform = %{
          spline: spline,
          started: now - trunc(Spline.elapsed_nearest(spline, position)),
          yaw: yaw(creature)
        }

        guid = creature.entity.guid

        {Creatures.update(
           creatures,
           guid,
           &place(Map.put(&1, :platform, platform), position(platform, now))
         ), Map.put(platforms, guid, platform)}
      else
        %{} = platform ->
          guid = creature.entity.guid
          {Creatures.update(creatures, guid, &Map.put(&1, :platform, platform)), Map.put(platforms, guid, platform)}

        _ ->
          {creatures, platforms}
      end
    end)
  end

  # A parked platform (an instance spawn's `platform: %{parked: true}`): where it was spawned, for good.
  defp parked(%{spawn_def: %{platform_parked: true}, spawn_position: at} = creature),
    do: %{spline: nil, started: nil, yaw: yaw(creature), at: at}

  defp parked(_creature), do: nil

  @doc """
  Send the parked platform `guid` off along the spline its spawn names (`platform_spline`) at `now`: `{state,
  commands}`, the commands (`BezgelorProtocol.CreatureMovement.platform_commands/2`) to send to the players who see it,
  or `{state, nil}` when it is not a parked platform with a spline (or already flying).
  """
  @spec launch(map(), non_neg_integer(), integer()) :: {map(), [map()] | nil}
  def launch(state, guid, now) do
    with %{spline: nil, at: at, yaw: yaw} <- get(state, guid),
         %{spawn_def: %{platform_spline: %{} = config}} <- state.zone_creatures.creatures[guid],
         {:ok, spline} <- build(config) do
      platform = %{spline: spline, started: now, yaw: yaw, at: at, facings: facings(config.spline_id)}

      state = %{
        state
        | platforms: Map.put(state.platforms, guid, platform),
          zone_creatures: Creatures.update(state.zone_creatures, guid, &Map.put(&1, :platform, platform))
      }

      {state, BezgelorProtocol.CreatureMovement.platform_commands(spline, 0)}
    else
      _ -> {state, nil}
    end
  end

  # The yaw of each node of a spline at its time from the start (s): the facings the client turns the unit by.
  defp facings(spline_id) do
    case Store.get_spline(spline_id) do
      {:ok, %{nodes: [_ | _] = nodes}} ->
        for %{facing1: qy, facing3: qw} = n <- nodes, is_number(qy) and is_number(qw) do
          yaw = 2 * :math.atan2(qy, qw)
          {(n.frame_time || 0.0) / 1, :math.atan2(:math.sin(yaw), :math.cos(yaw))}
        end

      _ ->
        []
    end
  end

  @doc """
  Where the point `point` of the parked platform (a place on its deck, in the zone's coordinates while it was
  parked) is now that it flies: the same place on the ship (`:position`) and how much more the ship has turned
  (`:turned`, radians). A parked or captured platform: the point itself, turned 0.
  """
  @spec carried(t(), integer(), vec()) :: %{position: vec(), turned: float()}
  def carried(%{at: _, yaw: yaw0, spline: %Spline{}} = platform, now, point) do
    %{position: to_world(platform, now, relative(platform, point)), turned: yaw_at(platform, now) - yaw0}
  end

  def carried(_platform, _now, point), do: %{position: point, turned: 0.0}

  @doc """
  A point of the parked platform (a place on its deck, in the zone's coordinates while it was parked) relative to the
  platform: what a unit standing there tells the client after SetPlatform, and what `to_world/3` turns back.
  """
  @spec relative(t(), vec()) :: vec()
  def relative(%{at: {ax, ay, az}, yaw: yaw0}, {x, y, z}) do
    {dx, dy, dz} = {x - ax, y - ay, z - az}
    {sin, cos} = {:math.sin(yaw0), :math.cos(yaw0)}
    {dx * cos - dz * sin, dy, dx * sin + dz * cos}
  end

  @doc "The spline a captured platform moves on: its captured mode, a one-way one run back and forth (a launched one: as given)."
  @spec build(map()) :: {:ok, Spline.t()} | :error
  def build(%{spline_id: spline_id, mode: mode, speed: speed} = config) do
    mode = if mode in @one_way and config[:launched] != true, do: @back_and_forth, else: mode

    with {:ok, row} <- Store.get_spline(spline_id),
         nodes =
           Enum.map(row.nodes, fn n ->
             %{
               position: {n.position0, n.position1, n.position2},
               delay: n.delay || 0.0,
               frame_time: n.frame_time || 0.0
             }
           end),
         {:ok, spline} <- Spline.new(spline_id, nodes, row.spline_type || 1, mode, speed || -1.0) do
      {:ok, spline}
    else
      _ -> :error
    end
  end

  @doc "Where the platform is at `now`."
  @spec position(t(), integer()) :: vec()
  def position(%{spline: nil, at: at}, _now), do: at

  def position(%{spline: spline, started: started}, now),
    do: Spline.position_at(spline, max(0, now - started))

  @doc "A rider's position relative to the platform as the zone's (as `Zone.Lifts.to_world/3`)."
  @spec to_world(t(), integer(), vec()) :: vec()
  def to_world(platform, now, {rx, ry, rz}) do
    {px, py, pz} = position(platform, now)
    yaw = yaw_at(platform, now)
    {sin, cos} = {:math.sin(yaw), :math.cos(yaw)}
    {px + rx * cos + rz * sin, py + ry, pz - rx * sin + rz * cos}
  end

  # Where the platform faces at `now`: a launched one by its spline's node facings, between the two nodes it is
  # between (by the nodes' times; a terminating spline stays at its last); any other its fixed yaw.
  defp yaw_at(%{facings: [{_, first} | _] = facings, spline: %Spline{} = spline, started: started}, now) do
    {last_s, _} = List.last(facings)
    s = max(0, now - started) / 1000

    s =
      cond do
        last_s <= 0 -> 0.0
        Spline.terminates?(spline) -> min(s, last_s)
        true -> s - Float.floor(s / last_s) * last_s
      end

    facings
    |> Enum.chunk_every(2, 1, :discard)
    |> Enum.find_value(first, fn [{s0, y0}, {s1, y1}] ->
      if s >= s0 and s <= s1, do: lerp_angle(y0, y1, if(s1 > s0, do: (s - s0) / (s1 - s0), else: 1.0))
    end)
  end

  defp yaw_at(%{yaw: yaw}, _now), do: yaw

  defp lerp_angle(a, b, f) do
    d = :math.atan2(:math.sin(b - a), :math.cos(b - a))
    a + d * f
  end

  @doc """
  A unit to spawn on the platform `guid` at `point` (in the zone's coordinates of the parked platform) facing `yaw`:
  `{position, riding}`, where it stands now and the `riding` its spawn carries (`%{platform, relative, yaw}`, its place
  and facing relative to the platform), or nil when `guid` is no platform with a parked place.
  """
  @spec rider(map(), non_neg_integer(), vec(), float(), integer()) :: {vec(), map()} | nil
  def rider(state, guid, point, yaw, now) do
    case get(state, guid) do
      %{at: _, yaw: yaw0} = platform ->
        relative = relative(platform, point)
        {to_world(platform, now, relative), %{platform: guid, relative: relative, yaw: yaw - yaw0}}

      _ ->
        nil
    end
  end

  @doc "A position in the zone's coordinates relative to the platform at `now` (the inverse of `to_world/3`)."
  @spec to_relative(t(), integer(), vec()) :: vec()
  def to_relative(platform, now, {x, y, z}) do
    {px, py, pz} = position(platform, now)
    yaw = yaw_at(platform, now)
    {dx, dy, dz} = {x - px, y - py, z - pz}
    {sin, cos} = {:math.sin(yaw), :math.cos(yaw)}
    {dx * cos - dz * sin, dy, dx * sin + dz * cos}
  end

  @doc """
  A player who moved to `position` while standing on the flying platform its client last named (`Zone.FallDamage`'s
  `fall_platform_unit`): where it stands on it, kept in its info (`:on_platform`, `{unit, relative}`), so a player who
  comes later is shown it on the platform (the zone's own record of a rider who stands still stays where it last moved,
  while the platform flies on). Nothing for a player on no flying platform.
  """
  @spec note_rider(map(), non_neg_integer(), vec(), integer()) :: map()
  def note_rider(state, guid, position, now) do
    with %{fall_platform: true, fall_platform_unit: unit} = info <- state.player_info[guid],
         %{facings: _} = platform <- get(state, unit) do
      put_in(state.player_info[guid], Map.put(info, :on_platform, {unit, to_relative(platform, now, position)}))
    else
      %{} = info when is_map_key(info, :on_platform) -> put_in(state.player_info[guid], Map.delete(info, :on_platform))
      _ -> state
    end
  end

  @doc "The platform of unit `unit_id`, or nil."
  @spec get(map(), non_neg_integer()) :: t() | nil
  def get(state, unit_id), do: Map.get(Map.get(state, :platforms) || %{}, unit_id)

  @doc "One creature tick: the zone's record of each platform goes to where it now is (nobody about: left)."
  @spec tick(map(), integer()) :: map()
  def tick(%{platforms: platforms} = state, now) when map_size(platforms) > 0 do
    if MapSet.size(state.players) == 0 do
      state
    else
      zone_creatures =
        Enum.reduce(platforms, state.zone_creatures, fn {guid, platform}, creatures ->
          Creatures.update(creatures, guid, &place(&1, position(platform, now)))
        end)

      # (the units riding a flying platform go with it: a script's spawn with `ride`, `spawn_def.riding`)
      zone_creatures =
        if Enum.any?(platforms, fn {_, p} -> Map.has_key?(p, :facings) end) do
          for %{spawn_def: %{riding: %{platform: on, relative: relative}}, entity: %{guid: guid}} <- Creatures.list(zone_creatures),
              %{} = platform <- [platforms[on]],
              reduce: zone_creatures do
            creatures -> Creatures.update(creatures, guid, &place(&1, to_world(platform, now, relative)))
          end
        else
          zone_creatures
        end

      %{state | zone_creatures: zone_creatures}
    end
  end

  def tick(state, _now), do: state

  defp place(creature, position),
    do: %{creature | entity: %{creature.entity | position: position}}

  defp yaw(%{entity: %{rotation: {yaw, _, _}}}), do: yaw / 1
  defp yaw(_), do: 0.0
end
