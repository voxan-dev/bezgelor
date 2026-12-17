defmodule BezgelorWorld.Tutorial.DominionDataTest do
  @moduledoc """
  The Destiny (world 1634), the Dominion arkship tutorial, as `dominion-arkship.json`
  (`tools/research/npe/gen_dominion.py`): the data is self-consistent and the engine reads it as
  the Exile arkship's (`BezgelorWorld.Tutorial.Arkship`). The flow with a player is in
  `DominionFlowTest`.
  """
  use ExUnit.Case, async: true

  alias BezgelorWorld.Tutorial

  setup_all do
    {:ok, spec: Tutorial.spec(1634)}
  end

  test "world 1634 is a tutorial instance read by the arkship engine", %{spec: spec} do
    assert %{variant: "arkship", world_id: 1634} = spec
    assert BezgelorData.Instances.kind(BezgelorData.Instances.for_world(1634)) == :tutorial
  end

  test "every teleport and destination the chain names is a location of the map", %{spec: spec} do
    for {_objective, to} <- spec.objective_teleports, do: assert(Map.has_key?(spec.locations, to), "no location #{to}")
    for %{to: to} <- spec.quest_teleports, do: assert(Map.has_key?(spec.locations, to), "no location #{to}")
    for %{destination: d} <- spec.departures, do: assert(Map.has_key?(spec.destinations, d), "no destination #{d}")
  end

  test "the chain's steps nobody can do are credited after the step before them", %{spec: spec} do
    assert Enum.sort(Enum.map(spec.auto_objectives, &{&1.quest, &1.after, &1.objective})) ==
             [{6992, 19_190, 19_303}, {7013, 16_103, 16_104}, {7018, 19_187, 19_188}]
  end

  test "the departure waits for the briefing at Departures Terminal B", %{spec: spec} do
    assert spec.voyage == 7057
    # Quest 7057's objectives: 19189 (teleporter), 16131 (Artemis Zin), 19198 (the Chancellor): index 2.
    assert spec.departure_gate == 2
    assert Enum.sort(Enum.map(spec.departures, & &1.creature_id)) == [33_803, 51_014]
  end

  test "the Exile arkship keeps its defaults" do
    spec = Tutorial.spec(1537)
    assert spec.departure_gate == 0
    assert spec.auto_objectives == []
  end
end
