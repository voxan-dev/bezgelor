for hour <- [0, 6, 18, 21] do
  defmodule Module.concat(BezgelorWorld.Cinematic, "NorthernWildsSadiesDeathHour#{hour}") do
    @moduledoc "Test only: Sadie's death at #{hour} o'clock in the game (the player's clock stays there until a relog)."
    use BezgelorWorld.Cinematic

    alias BezgelorProtocol.Packets.World.ServerTimeOfDay
    alias BezgelorWorld.Cinematic.NorthernWildsSadiesDeath

    @impl true
    def build(viewer) do
      NorthernWildsSadiesDeath.build(viewer)
      |> add_keyframes([%ServerTimeOfDay{time_of_day: unquote(hour) * 3600}])
    end
  end
end
