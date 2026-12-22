defmodule BezgelorWorld.KillExperienceTest do
  use ExUnit.Case, async: true

  alias BezgelorWorld.KillExperience

  # Famished Boreal Snowstalker: a Challenger (Creature2Difficulty 4, XpMultiplier 1.0).
  @snowstalker 11441
  # Yeti Frostclaw: a Grunt (XpMultiplier 0.5).
  @frostclaw 11948
  # Two level 6 creatures of the Dominion camp at Camp Icefury: a Superior with an XpMultiplier of its
  # own (0.4, Creature2OverrideProperties) and a Challenger without one.
  @ultrabot 12_526
  @swordsman 11_951
  # Target Practice: a Challenger whose own XpMultiplier is 0.
  @target_practice 50_868
  # B-819 "Brawler" (Fragment Zero): archetype 27, whose XpMultiplier is 0, with 0.04 of its own.
  @brawler 67_516

  # Creatures that carry the XpMultiplier of their rank.
  @fodder 38_077
  @minion 27_673
  @superior 61_899

  # {creature level, player level, XP multiplier of the rank, XP in the chat} of the recordings in
  # docs/research/2026-12-22-kill-xp-curve.md, without the ones under an XP bonus.
  @recorded [
    {5, 4, 1.0, 61},
    {5, 4, 0.3, 18},
    {5, 5, 1.0, 60},
    {5, 5, 0.2, 12},
    {5, 5, 1.75, 105},
    {4, 5, 1.0, 45},
    {4, 5, 0.2, 9},
    {5, 7, 1.0, 42},
    {4, 7, 1.0, 25},
    {6, 9, 1.0, 43},
    {6, 9, 0.5, 21},
    {6, 9, 0.3, 12},
    {6, 9, 1.75, 75},
    {7, 10, 1.0, 49},
    {7, 10, 0.3, 14},
    {7, 10, 1.75, 85},
    {8, 10, 1.0, 79},
    {8, 10, 0.3, 23},
    {12, 13, 1.0, 175},
    {12, 13, 0.3, 52},
    {11, 14, 1.0, 86},
    {11, 14, 0.5, 43},
    {17, 19, 1.0, 241},
    {17, 19, 0.5, 120},
    {17, 19, 1.75, 422},
    {20, 21, 1.0, 414},
    {20, 21, 0.5, 207},
    {21, 21, 1.0, 503},
    {21, 21, 0.5, 251},
    {21, 21, 0.3, 150},
    {22, 21, 1.0, 558},
    {22, 21, 0.5, 279},
    {22, 21, 0.3, 167},
    {22, 22, 0.3, 164},
    {38, 40, 1.0, 2451},
    {38, 40, 1.75, 4289},
    {38, 40, 0.3, 735},
    {39, 40, 1.0, 3301},
    {39, 40, 0.5, 1650},
    {39, 40, 0.3, 990},
    {40, 41, 1.0, 3455},
    {40, 41, 0.3, 1036},
    {41, 41, 1.0, 4022},
    {41, 41, 1.75, 7038},
    {41, 41, 0.5, 2011},
    {41, 41, 0.3, 1206},
    {42, 43, 1.0, 3792},
    {42, 43, 0.5, 1896},
    {41, 43, 0.3, 844},
    {44, 45, 0.5, 2080},
    {44, 45, 0.3, 1248},
    {44, 45, 1.75, 7282},
    {45, 45, 1.0, 4846},
    {45, 45, 0.5, 2423},
    {45, 45, 0.3, 1453},
    {46, 45, 0.5, 2587},
    {46, 45, 0.3, 1552},
    {46, 45, 0.2, 1034}
  ]

  # The same under a 50% XP bonus, which quests of the time show too (5472 for a table 3648).
  @recorded_boosted [
    {23, 23, 1.0, 894},
    {23, 23, 1.75, 1564},
    {23, 23, 0.5, 447},
    {23, 23, 0.3, 267},
    {24, 23, 1.0, 985},
    {22, 23, 0.3, 220},
    {22, 24, 1.0, 574},
    {23, 24, 0.5, 402},
    {23, 24, 0.3, 240},
    {24, 24, 1.0, 967},
    {25, 25, 1.0, 1126},
    {25, 25, 0.3, 337},
    {24, 25, 0.3, 261},
    {24, 27, 1.75, 846},
    {24, 27, 0.5, 241},
    {31, 32, 0.5, 1143},
    {31, 32, 0.3, 685},
    {30, 32, 0.5, 784},
    {30, 32, 0.3, 469},
    {34, 35, 0.5, 1629},
    {34, 35, 0.2, 651},
    {33, 35, 0.5, 1131},
    {33, 35, 0.2, 451},
    {37, 38, 1.75, 7911},
    {37, 38, 0.3, 1356},
    {36, 38, 1.75, 5533},
    {36, 38, 1.0, 3162},
    {36, 38, 0.5, 1581},
    {36, 38, 0.3, 948}
  ]

  defp creature_of(rank) do
    Map.fetch!(
      %{
        0.2 => @fodder,
        0.3 => @minion,
        0.5 => @frostclaw,
        1.0 => @snowstalker,
        1.75 => @superior
      },
      rank
    )
  end

  test "the XP of every kill read from the retail recordings" do
    for {creature, player, rank, xp} <- @recorded do
      assert {creature, player, rank,
              KillExperience.for_kill(creature_of(rank), creature, player)} ==
               {creature, player, rank, xp}
    end
  end

  test "the XP of the kills recorded under a 50% XP bonus" do
    for {creature, player, rank, xp} <- @recorded_boosted do
      plain = KillExperience.for_kill(creature_of(rank), creature, player)
      assert {creature, player, rank, trunc(plain * 1.5)} == {creature, player, rank, xp}
    end
  end

  test "the base follows the creature's level and rises with every level" do
    values = for level <- 1..50, do: KillExperience.base(level)
    assert values == Enum.sort(values)
    assert values == Enum.uniq(values)
    assert KillExperience.base(53) == KillExperience.base(50)

    # Not the player's level: a level 40 creature at level 41 is worth nine tenths of its own base.
    assert KillExperience.for_kill(@snowstalker, 40, 41) == trunc(0.9 * KillExperience.base(40))
  end

  test "a creature's own XpMultiplier replaces its rank's (retail: Dominion Ultrabot 48, Swordsman 120)" do
    # The recording pays a level 8 player twice the plain award, 48 and 120
    # (https://www.youtube.com/watch?v=oHHbHPAMOIE&t=1035); a Superior's 1.75 would be 210.
    assert KillExperience.for_kill(@swordsman, 6, 8) * 2 == 120
    assert KillExperience.for_kill(@ultrabot, 6, 8) * 2 == 48
  end

  test "an own XpMultiplier of 0 gives nothing, one above 0 gives XP where the archetype has none" do
    assert KillExperience.for_kill(@target_practice, 10, 10) == 0
    # A level 20 Challenger's 461 x 0.04.
    assert KillExperience.for_kill(@brawler, 20, 20) == 18
  end

  test "there is no kill XP at the level cap (the bar is Elder Points)" do
    assert KillExperience.level_span(50) == 0
    assert KillExperience.for_kill(@snowstalker, 50, 50) == 0
  end

  test "higher creatures are worth more, lower ones less, grey ones nothing" do
    same = KillExperience.for_kill(@snowstalker, 5, 5)
    assert KillExperience.for_kill(@snowstalker, 7, 5) > same
    assert KillExperience.for_kill(@snowstalker, 3, 5) < same
    assert KillExperience.for_kill(@snowstalker, 5, 11) == 0
    # The client's grey con starts four levels below.
    assert KillExperience.for_kill(@snowstalker, 5, 9) == 0
    assert KillExperience.for_kill(@snowstalker, 5, 8) > 0
  end

  test "the client's bands: -4 and below is \"No XP\", -3 is the smallest award, +4 the largest" do
    # Player level 10; creatures 10 + diff.
    xp = fn diff -> KillExperience.for_kill(@snowstalker, 10 + diff, 10) end

    assert xp.(-4) == 0
    assert xp.(-5) == 0
    assert xp.(-9) == 0
    assert xp.(-3) > 0
    assert KillExperience.grey?(-4)
    refute KillExperience.grey?(-3)

    # Strictly rising from -3 to +4 (the nine bands), then flat above the last.
    values = for diff <- -3..4, do: xp.(diff)
    assert values == Enum.sort(values)
    assert values == Enum.uniq(values)
    assert xp.(5) > 0
  end

  test "the modifier: 50% at -3, 70% at -2, 90% at -1, 100% at 0, +2% per level above to +4" do
    assert KillExperience.level_modifier(-4) == 0.0
    assert KillExperience.level_modifier(-3) == 0.5
    assert KillExperience.level_modifier(-2) == 0.7
    assert KillExperience.level_modifier(-1) == 0.9
    assert KillExperience.level_modifier(0) == 1.0
    assert_in_delta KillExperience.level_modifier(1), 1.02, 1.0e-9
    assert_in_delta KillExperience.level_modifier(4), 1.08, 1.0e-9
    assert_in_delta KillExperience.level_modifier(9), 1.08, 1.0e-9
  end

  test "a level 3 player gets nothing for level 3-4 creatures only above the grey line" do
    # A level 8 player killing level 4 creatures (-4): grey; level 5 (-3): small.
    assert KillExperience.for_kill(@snowstalker, 4, 8) == 0
    assert KillExperience.for_kill(@snowstalker, 5, 8) > 0
  end

  test "creatures without data are worth nothing" do
    assert KillExperience.for_kill(nil, 3, 3) == 0
    assert KillExperience.for_kill(999_999_999, 3, 3) == 0
  end
end
