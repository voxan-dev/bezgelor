defmodule BezgelorWorld.KillExperience do
  @moduledoc """
  Experience for killing a creature.

  Neither NexusForever ("TODO: Reward XP" in `UnitEntity.OnDeath`) nor the
  client tables give the amount of a kill. It is measured in recordings of the
  retail servers of 2018, whose chat shows the XP of each kill
  (docs/research/2026-12-22-kill-xp-curve.md):

      xp = what a Challenger of the CREATURE's level is worth (`base/1`)
           x the creature's XpMultiplier (UnitProperty2 131, from its
             Creature2Difficulty, Tier and ArcheType: Fodder 0.2, Minion 0.3,
             Grunt 0.5, Challenger 1.0, Superior 1.75, Prime 3.2, ..., or
             its own value in Creature2OverrideProperties when it has one:
             most named quest bosses, Superiors, have 0.4)
           x level difference (creature level minus player level, the
             client's `GetLevelDifferential`): 90% at -1, 70% at -2, 50% at
             -3, nothing at -4 or lower (the target frame's "Trivial" con,
             "No XP", TargetFrame.lua `karConInfo`); 102% at +1
      rounded down

  This gives the 87 kills read from the recordings, of 28 creature levels (4 to
  46), to the point.

  Not measured: the base of levels 1, 2, 9, 10, 13, 16, 18, 19, 26 to 29, 32,
  35 and 47 up (taken from the curve through their neighbours), and the level
  difference from +2 up (+2% per level, to the client's last band, +4).

  A Carbine developer ("CRB_Beepz", 2014) on the ranks: "A Fodder is worth about
  20% of a regular creature, both in difficulty and XP reward ... Superiors are
  worth about 75% more XP than Challengers", and "a bit of a boost in XP for
  tackling higher level creatures".
  """

  alias BezgelorData.Store

  # What a Challenger (XpMultiplier 1.0) is worth to a player of its own level, by creature level
  # from 1. Three curves that meet at 24 and 37; the middle one is 0.401% of the level's
  # XpPerLevel span; above 50 the last value.
  @base {29, 36, 43, 51, 60, 86, 98, 113, 131, 150, 172, 195, 221, 248, 278, 310, 345, 381, 420,
         461, 503, 548, 596, 645, 751, 870, 1003, 1150, 1314, 1495, 1695, 1913, 2155, 2414, 2701,
         3012, 3349, 3502, 3668, 3839, 4022, 4214, 4415, 4624, 4846, 5073, 5312, 5560, 5817, 6083}
  # The client's nine bands (LevelDifferentialAttribute.tbl): -4 and below give no XP.
  @grey_diff -4
  @max_diff 4
  # UnitProperty2 131
  @xp_multiplier 131

  @doc "Experience a player at `player_level` earns for killing `creature_id` at `creature_level`."
  @spec for_kill(non_neg_integer() | nil, pos_integer(), pos_integer()) :: non_neg_integer()
  def for_kill(nil, _creature_level, _player_level), do: 0

  def for_kill(creature_id, creature_level, player_level) do
    diff = creature_level - player_level

    with true <- diff > @grey_diff,
         true <- level_span(player_level) > 0,
         weight when weight > 0 <- xp_weight(creature_id, creature_level) do
      # The addend keeps a product that is whole on paper from falling below it in floats.
      trunc(base(creature_level) * weight * level_modifier(diff) + 1.0e-6)
    else
      _ -> 0
    end
  end

  @doc "What a Challenger of this level is worth to a player of the same level."
  @spec base(pos_integer()) :: pos_integer()
  def base(creature_level),
    do: elem(@base, min(max(creature_level, 1), tuple_size(@base)) - 1)

  @doc false
  def level_modifier(-1), do: 0.9
  def level_modifier(-2), do: 0.7
  def level_modifier(-3), do: 0.5
  def level_modifier(diff) when diff >= 0, do: 1.0 + 0.02 * min(diff, @max_diff)
  def level_modifier(_diff), do: 0.0

  @doc "Does a kill at this level difference (creature minus player) give no XP (the client's grey con)?"
  @spec grey?(integer()) :: boolean()
  def grey?(diff), do: diff <= @grey_diff

  @doc "The XP a level needs to reach the next (XpPerLevel.MinXpForLevel); 0 at the cap (50)."
  @spec level_span(pos_integer()) :: non_neg_integer()
  def level_span(level) when level >= 50, do: 0

  def level_span(level) do
    with {:ok, this} <- Store.get_xp_per_level(level),
         {:ok, next} <- Store.get_xp_per_level(level + 1) do
      max(next.minXpForLevel - this.minXpForLevel, 0)
    else
      _ -> 0
    end
  end

  # The creature's XpMultiplier (its own, else Creature2Difficulty x Tier x ArcheType); 0 when
  # the creature is unknown (nothing to kill).
  defp xp_weight(creature_id, level) do
    case Store.get(:creatures, creature_id) do
      {:ok, _} -> BezgelorWorld.CreatureProperties.property(creature_id, level, @xp_multiplier)
      _ -> 0.0
    end
  end
end
