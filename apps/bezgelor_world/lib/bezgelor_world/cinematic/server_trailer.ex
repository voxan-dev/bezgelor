defmodule BezgelorWorld.Cinematic.ServerTrailer do
  @moduledoc """
  A trailer for the server, played in the client and recorded there: the ships of the Exiles and of the Dominion reach Nexus by
  turns, then one fighter of each playable race. `/c script cinematic trailer` plays `parts/0` one after the other;
  `trailer_exile_fleet` and so on play one part. What happens to the picture afterwards (slow motion, black and white, the logo,
  the rewind) is the edit's: `tools/trailer/edit_trailer.py`.

  It copies no retail cinematic. The models, their sequences and their cameras are the client's:

    * the fleets are the actors of "GC101 - Exile Story Intro" and "GC102 - Dominion Story Intro" (Creature2), each with its own
      Nexus and sky. Their sequences "Cinematic_Misc_01" to "_05" are the shots, and the camera model carries the camera on its
      attachment 40, so a shot is one VisualEffect on every actor and needs no camera change;
    * the landings are "GC142" (Exile transport) and "GC141" (Dominion transport), 10 s, with the camera model all planet
      arrivals share.

  Chosen here: which shots, how long each is held, that the fleets are 20,000 units above the viewer (the client's space scene
  reaches 16,000 units around its origin, and the ground must stay outside it), and that the ships land where the viewer stands.
  """
  import BezgelorWorld.Cinematic

  alias BezgelorWorld.Cinematic.ServerTrailer

  @height 20_000.0
  @camera_attachment 40
  @mute_game_audio 21_853

  @doc "The trailer's parts, in order."
  def parts,
    do: [
      ServerTrailer.ExileFleet,
      ServerTrailer.DominionFleet,
      ServerTrailer.ExileLanding,
      ServerTrailer.DominionLanding,
      ServerTrailer.Brawl
    ]

  @doc """
  A fleet in space. `scene`: `:actors` (Creature2 ids, the camera first), `:shots` (`[{VisualEffect that plays the shot's sequence,
  how long it is held}]`), `:sky` and `:sound` (VisualEffects).
  """
  def fleet(%{position: {x, y, z}} = viewer, scene) do
    {shots, duration} =
      Enum.map_reduce(scene.shots, 0, fn {effect, held}, at -> {{effect, at, held}, at + held} end)

    keyframes = [
      visual_effect(scene.sky, viewer.guid),
      visual_effect(@mute_game_audio, viewer.guid),
      visual_effect(scene.sound, viewer.guid)
    ]

    ships(scene.actors, {x, y + @height, z}, duration, fn ->
      for {effect, at, held} <- shots, do: visual_effect(effect, 0, delay: at, duration: held)
    end)
    |> add_keyframes(keyframes)
  end

  @doc "A transport comes down over the viewer's place: `actors` are the camera and the ship."
  def landing(viewer, actors),
    do: ships(actors, viewer.position, 10_000, fn -> [visual_effect(45_237)] end)

  defp ships([camera | _] = actors, origin, duration, effects) do
    c =
      for creature <- actors, reduce: framed(duration, 500) do
        c -> add_actor(c, actor(creature, 0x6, 0.0, origin), effects.())
      end

    add_camera(
      c,
      []
      |> camera_attach(get_actor(c, camera), 0, @camera_attachment)
      |> camera_transition(0, 0, 0, 0, 0)
    )
  end

  @doc "An empty cinematic of `duration` ms that fades in from black and out to black within `fade` ms."
  def framed(duration, fade) do
    new(duration: duration, flags: 0x7, cancel: 2)
    |> start_transition(transition(0, 0x1, 2, fade, 0, fade))
    |> end_transition(transition(duration - fade, 0x0, 0, fade, 0, fade))
    |> scale_transition(2, fade, 0, fade)
  end
end

defmodule BezgelorWorld.Cinematic.ServerTrailer.ExileFleet do
  @moduledoc "The Exile fleet before Nexus: the ark ship from afar, then close by (see `BezgelorWorld.Cinematic.ServerTrailer`)."
  use BezgelorWorld.Cinematic

  # The first sequence is 13.4 s long, of which 6 are shown; the second is shown whole.
  @scene %{
    actors: [60_039] ++ Enum.to_list(60_040..60_053) ++ [63_250],
    shots: [{11_096, 6000}, {11_097, 3700}],
    sky: 40_240,
    sound: 38_966
  }

  @impl true
  def build(viewer), do: BezgelorWorld.Cinematic.ServerTrailer.fleet(viewer, @scene)
end

defmodule BezgelorWorld.Cinematic.ServerTrailer.DominionFleet do
  @moduledoc "The Dominion fleet over Nexus, in two shots (see `BezgelorWorld.Cinematic.ServerTrailer`)."
  use BezgelorWorld.Cinematic

  # 60106, the fifth ark ship, has no model in the client. The third sequence is 11.5 s long, the fourth 23.9 s.
  @scene %{
    actors: [60_100] ++ Enum.to_list(60_101..60_105) ++ Enum.to_list(60_107..60_119),
    shots: [{11_098, 6000}, {15_318, 4000}],
    sky: 39_028,
    sound: 38_970
  }

  @impl true
  def build(viewer), do: BezgelorWorld.Cinematic.ServerTrailer.fleet(viewer, @scene)
end

defmodule BezgelorWorld.Cinematic.ServerTrailer.ExileLanding do
  @moduledoc "An Exile transport passes over the camera and comes down (see `BezgelorWorld.Cinematic.ServerTrailer`)."
  use BezgelorWorld.Cinematic

  @impl true
  def build(viewer), do: BezgelorWorld.Cinematic.ServerTrailer.landing(viewer, [69_831, 69_832])
end

defmodule BezgelorWorld.Cinematic.ServerTrailer.DominionLanding do
  @moduledoc "A Dominion transport passes over the camera and comes down (see `BezgelorWorld.Cinematic.ServerTrailer`)."
  use BezgelorWorld.Cinematic

  @impl true
  def build(viewer), do: BezgelorWorld.Cinematic.ServerTrailer.landing(viewer, [69_782, 69_783])
end
