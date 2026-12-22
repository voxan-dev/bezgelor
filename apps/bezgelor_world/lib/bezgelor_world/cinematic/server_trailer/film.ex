defmodule BezgelorWorld.Cinematic.ServerTrailer.Film do
  @moduledoc """
  The whole server trailer as one cinematic. Played one after the other, the parts of `BezgelorWorld.Cinematic.ServerTrailer` show
  the game for a moment between any two; here a part's clock starts where the part before it is cut.

  A part's actors come when its clock starts and go when it is cut, its effects on the viewer (sky, sound) likewise. Its camera
  models are there from the beginning, so that a cut never waits for one to load.

  Chosen here: the order, the hard cuts, and that a landing's clock starts 4 s before the cut to it. The transports are not in the
  picture before that.
  """
  use BezgelorWorld.Cinematic

  alias BezgelorProtocol.Packets.World
  alias BezgelorWorld.Cinematic.ServerTrailer

  # `{part, how long its clock runs before the cut to it}` (ms).
  @parts [
    {ServerTrailer.ExileFleet, 0},
    {ServerTrailer.DominionFleet, 0},
    {ServerTrailer.ExileLanding, 4000},
    {ServerTrailer.DominionLanding, 4000},
    {ServerTrailer.Brawl, 0}
  ]

  @doc "The film's parts in order, each with how long its clock runs before the cut to it (ms)."
  def parts, do: @parts

  @impl true
  def build(viewer) do
    {scenes, duration} =
      Enum.map_reduce(@parts, 0, fn {module, lead}, cut ->
        part = module.build(viewer)
        {{part, cut - lead, cut}, cut - lead + part.duration}
      end)

    Enum.reduce(scenes, ServerTrailer.framed(duration, 500), &join/2)
  end

  defp join({part, start, cut}, film) do
    stop = start + part.duration

    attached =
      for %World.ServerCinematicCameraAttach{} = a <- List.flatten(part.cameras),
          do: a.parent_unit_id

    %{
      film
      | actors:
          film.actors ++
            Enum.map(part.actors, &actor_from(&1, start, stop, &1.unit_id in attached)),
        cameras:
          film.cameras ++
            Enum.map(part.cameras, fn camera ->
              Enum.map(camera, &%{&1 | delay: max(&1.delay + start, cut)})
            end),
        keyframes:
          film.keyframes ++ Enum.map(part.keyframes, &on_viewer(&1, start, part.duration))
    }
  end

  # The angle goes as a packet of its own: the one an actor sends by itself carries no delay.
  defp actor_from(actor, start, stop, camera?) do
    appears = if camera?, do: 0, else: actor.delay + start

    angle = %World.ServerCinematicActorAngle{
      delay: appears,
      unit_id: actor.unit_id,
      angle: actor.angle / 1
    }

    remove = %World.ServerCinematicActorRemove{delay: stop, unit_id: actor.unit_id}

    %{
      actor
      | delay: appears,
        angle: nil,
        visuals: Enum.map(actor.visuals, &%{&1 | delay: &1.delay + start}),
        extra: [angle | actor.extra],
        keyframes: actor.keyframes ++ [remove]
    }
  end

  defp on_viewer(%{kind: :visual_effect, duration: 0} = effect, start, duration),
    do: %{effect | delay: effect.delay + start, duration: duration - effect.delay}
end
