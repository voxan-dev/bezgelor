import Config

# Game modes (BezgelorWorld.GameModes): rule sets a character chooses with `/c mode <id> confirm`.
# A character may have several; every rule of each applies.
#
# Every mode is a name and the building blocks it uses; BezgelorWorld.GameModes.Mode lists them
# all with their defaults. A block left out changes nothing. A rule no block covers goes in a
# module named by `rules:` (BezgelorWorld.GameMode).
#
# None is offered unless `enabled` names it: `GAME_MODES=hardcore,slow_xp` in the environment
# (config/runtime.exs), or `enabled:` here. The world refuses to start when `enabled` names a mode
# that is not described here, or a mode uses a setting it does not know.
#
# Rewards for reaching a level, in any mode:
#   rewards: %{50 => [{:title, 123}, {:items, [{item_id, 1}]}, {:credits, 1_000_000}]}
# Titles are granted at once; items and credits come by system mail. Title and item ids are the
# client's (Title, Item2).
config :bezgelor_world, :game_modes,
  enabled: [],
  modes: [
    # Examples. To offer one, uncomment it (each ends with a comma, so any of them can be
    # uncommented on its own) and add its id to GAME_MODES.

    # Less experience from every source but GM grants.
    # slow_xp: [
    #   name: "Slow",
    #   description: "Slow: half the experience from kills, quests and everything else.",
    #   xp_rate: 0.5
    # ],

    # Each ordinary death costs a share of the experience the current level takes, never a level.
    # The client shows the lower total at the next login.
    # death_toll: [
    #   name: "Death Toll",
    #   description: "Death Toll: each death costs a tenth of a level's experience (never a level).",
    #   death_xp_loss: 0.1
    # ],

    # Only grey (1) and white (2) items can be equipped.
    # common_gear: [
    #   name: "Common Gear",
    #   description: "Common Gear: you can equip only grey and white items.",
    #   max_equip_quality: 2
    # ],

    # Always open to combat with open-PvP players of the other faction, anywhere. Untested with
    # the client: whether it lets a player target the other faction outside battlegrounds.
    # warmonger: [
    #   name: "Warmonger",
    #   description: "Warmonger: you can fight Warmonger players of the other faction anywhere.",
    #   open_pvp: true
    # ],

    # Self-found: everything earned alone.
    # self_found: [
    #   name: "Self-Found",
    #   description: "Self-Found: no trading, no exchange, no auction house, no items by mail.",
    #   forbid: [:trade, :mail_valuables, :market]
    # ],

    # One life. Trade, groups and mail with items or credits only among hardcore characters; no
    # exchange or auction house. Battlegrounds, arenas, duels and the Stuck window do not count.
    hardcore: [
      name: "Hardcore",
      description:
        "Hardcore: one life. A hardcore character that dies can never be played again. It trades, groups and mails items only with other hardcore characters, and cannot use the exchange or the auction house. Battlegrounds, arenas, duels and /c stuck do not count. Every ten levels brings a reward by mail.",
      join_max_level: 3,
      join_alone: true,
      permadeath: true,
      player_kills_count: true,
      separate: [:trade, :group, :mail_valuables],
      forbid: [:market],
      logout_delay_ms: 10_000,
      announce: true,
      # A reward every ten levels, by system mail (Item2 ids).
      rewards: %{
        # Tactical Whimfiber Rig (bag)
        10 => [{:items, [{29208, 1}]}],
        # "Attack of the Planet Reapers!" (decor)
        20 => [{:items, [{41244, 1}]}],
        # Blasted Landscape FABkit (housing)
        30 => [{:items, [{31379, 1}]}],
        # Lopp Snowpaw (pet)
        40 => [{:items, [{53847, 1}]}],
        # Road Render (Red) (mount)
        50 => [{:items, [{77729, 1}]}]
      }
    ]
  ]
