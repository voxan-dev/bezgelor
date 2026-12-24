defmodule BezgelorWorld.Scripts.NorthernWildsSadiePreload do
  @moduledoc """
  Test only: Sadie's death with its models already in the client's memory. `/c script signal sadie` stands every actor
  of the scene below the ground at its place, and plays the cinematic `wait_ms/0` later. `/c script signal sadie_off`
  takes them away again.
  """
  use BezgelorWorld.Script, map: 426

  alias BezgelorWorld.Cinematic.NorthernWildsSadiesDeath

  @below {4353.266, -807.386, -5594.562}
  @models Enum.to_list(70_271..70_280) ++ [70_283, 70_284, 71_761]
  @tag :sadie_preload
  @wait 10_000

  def models, do: @models
  def wait_ms, do: @wait

  @impl true
  def on_signal("sadie", %{gm: guid}, _ctx) do
    [{:despawn, {:spawned, @tag}}] ++
      Enum.map(@models, &{:spawn, &1, @below, tag: @tag, keep_height: true, only_for: guid}) ++
      [
        {:set_flags, {:spawned, @tag}, %{invulnerable: true, passive: true, stationary: true}},
        {:timer, :sadie, @wait, guid}
      ]
  end

  def on_signal("sadie_off", _data, _ctx),
    do: [{:cancel_timer, :sadie}, {:despawn, {:spawned, @tag}}]

  def on_signal(_name, _data, _ctx), do: :ok

  @impl true
  def on_timer(:sadie, guid, _ctx), do: [{:cinematic, guid, NorthernWildsSadiesDeath}]
  def on_timer(_name, _data, _ctx), do: :ok
end
