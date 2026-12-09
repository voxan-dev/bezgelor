defmodule BezgelorWorld.Security.EquipRequirementsTest do
  @moduledoc """
  Sicherheits-Nachweis (Befund 5 der Analyse "Was glaubt der Server dem Client?").

  Zeigt, dass der Server ein Item anlegt, ohne Stufe, Klasse, Rasse oder Fraktion
  zu pruefen. `ItemMoveHandler.move/3` (die Umsetzung von ClientItemMove) prueft in
  `BezgelorWorld.Inventory.can_move_one/5` nur, ob das Item in den Zielslot passt
  (`slot_flags`). Die Pruefung "erst ab Stufe X" oder "nur fuer Klasse Y" macht
  allein der Client.

  Die Regel, die der Server dafuer schon besitzt, ist
  `BezgelorWorld.Marketplace.Rules.equippable_by?/5` (genau die Spalten, die auch
  der Client liest). Dieser Test zeigt: `equippable_by?` sagt NEIN, der Move
  gelingt trotzdem.

  Ausnutzbar per Archiv? Teilweise. Der Client blockt das Anlegen eines zu hohen
  Items zum Teil in der exe, nicht nur im Lua-UI. Ob eine reine Archiv-Aenderung
  genuegt, muss am Client getestet werden. Unabhaengig davon fehlt die
  Server-Pruefung, und ein eigener Paket-Sender (oder exe-Patch) kann die Luecke
  immer ausnutzen.

  Erwartung nach einem Fix: der Move wird abgelehnt (ServerItemError), dann schlaegt
  die erste Assertion fehl und ist umzudrehen.
  """
  use ExUnit.Case, async: true

  import Bitwise

  alias BezgelorWorld.Handler.ItemMoveHandler
  alias BezgelorWorld.Inventory
  alias BezgelorWorld.Marketplace.Rules
  alias BezgelorData.Store

  @equipped 0
  @inventory 1

  # Ein echtes Item mit Stufenanforderung 20..30 und ohne Klassen-/Rassen-/
  # Fraktionssperre, das in einen normalen Ausruestungsslot passt (kein Taschen-
  # oder Bankslot). Dynamisch gesucht, damit der Test nicht an einer festen Id haengt.
  defp high_level_item do
    Store.list(:items)
    |> Enum.find(fn row ->
      Map.get(row, :required_level, 0) in 20..30 and
        Map.get(row, :class_required, 0) == 0 and
        Map.get(row, :race_required, 0) == 0 and
        Map.get(row, :faction_required, 0) == 0 and
        equip_slot(row.id) != nil
    end)
  end

  # Der niedrigste gesetzte slot_flags-Bit = der Ausruestungsslot des Items;
  # nil, wenn das Item nichts ist, das man anlegt, oder nur in Taschen-/Bankslots
  # passt (Equipped-Indizes 17..20 Taschen, 21..30 Bank-Taschen; inventory.ex).
  defp equip_slot(item_id) do
    flags = Inventory.item_info(item_id).slot_flags

    index = Enum.find(0..63, fn i -> band(flags, bsl(1, i)) != 0 end)

    if index != nil and index not in 17..20 and index not in 21..30,
      do: index,
      else: nil
  end

  defp stored(id, item_id, container_type, slot) do
    %{
      id: id,
      item_id: item_id,
      container_type: container_type,
      slot: slot,
      quantity: 1,
      max_stack: 1,
      durability: 100,
      bound: false
    }
  end

  defp loc(location, bag_index), do: %{location: location, bag_index: bag_index}

  test "der Server legt ein Item an, das die Stufe nicht erlaubt" do
    item = high_level_item()

    if item == nil do
      # Kein passendes Item in den Daten: nichts zu zeigen, Test uebersprungen.
      assert true
    else
      slot = equip_slot(item.id)

      # Ein Charakter der Stufe 3, egal welche Rasse/Klasse/Fraktion, duerfte das Item
      # nicht tragen: die Server-eigene Regel sagt NEIN.
      refute Rules.equippable_by?(item.id, _race = 0, _class = 0, _faction = 0, _level = 3),
             "Testdaten passen nicht: #{item.id} sollte ab Stufe #{item.required_level} sein"

      # Das Item liegt in der Tasche (Slot 0). Wir legen es in seinen Ausruestungsslot.
      model = Inventory.new(1, [stored(10, item.id, :bag, 0)])

      # LUECKE: Der Move gelingt, obwohl die Stufe nicht reicht. Ein Fix muss hier
      # {:error, %ServerItemError{...}} liefern; dann ist diese Assertion umzudrehen.
      assert {:ok, moved} =
               ItemMoveHandler.move(model, loc(@inventory, 0), loc(@equipped, slot)),
             "Luecke geschlossen? Dann liefert move jetzt einen Fehler und der Test ist anzupassen."

      # Beleg: das Item sitzt jetzt wirklich im Ausruestungsslot.
      assert %{item_id: id} = Inventory.get_item(moved, @equipped, slot)
      assert id == item.id
    end
  end

  test "der Server legt ein klassengebundenes Item fuer jede Klasse an" do
    # Ein Item, das nur eine bestimmte Klasse tragen darf (class_required != 0),
    # niedrige Stufe, keine weiteren Sperren.
    item =
      Store.list(:items)
      |> Enum.find(fn row ->
        Map.get(row, :class_required, 0) != 0 and
          Map.get(row, :required_level, 0) <= 3 and
          Map.get(row, :race_required, 0) == 0 and
          Map.get(row, :faction_required, 0) == 0 and
          equip_slot(row.id) != nil
      end)

    if item == nil do
      assert true
    else
      slot = equip_slot(item.id)
      wrong_class = if item.class_required == 1, do: 2, else: 1

      refute Rules.equippable_by?(item.id, 0, wrong_class, 0, 50),
             "Testdaten: #{item.id} sollte nur Klasse #{item.class_required} erlauben"

      model = Inventory.new(1, [stored(11, item.id, :bag, 0)])

      # LUECKE: angelegt, obwohl die Klasse falsch ist.
      assert {:ok, moved} =
               ItemMoveHandler.move(model, loc(@inventory, 0), loc(@equipped, slot))

      assert %{item_id: id} = Inventory.get_item(moved, @equipped, slot)
      assert id == item.id
    end
  end
end
