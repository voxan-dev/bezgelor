defmodule BezgelorDb.Repo.Migrations.AddGameModesToCharacters do
  use Ecto.Migration

  # Game modes (BezgelorWorld.GameModes): the rule sets a character chose, such as "hardcore"
  # (one life). A character may have several. When one of them ends the character's run (a
  # hardcore death), `mode_ended_at` and `mode_ended_by` are set; the character stays in the
  # list. `mode_data` keeps each mode's own record under its id (the hardcore death's level,
  # world, zone and killer). New modes need no new migration.
  def change do
    alter table(:characters) do
      add(:game_modes, {:array, :string}, null: false, default: [])
      add(:mode_ended_at, :utc_datetime)
      add(:mode_ended_by, :string)
      add(:mode_data, :map, null: false, default: %{})
    end
  end
end
