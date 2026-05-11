extends Node

# E2E smoke for the gold loop. Boots the real Main scene, stages a sellable
# inventory, exercises both surfaces (HUD SellBtn press + G hotkey via
# Input.action_press), and verifies that the credit lands in Stats.gold AND
# rerenders into the CharacterSheet overlay's gold row.
#
# Mirrors the human smoke test in 2026-05-10-gold-economy-v1.md Task 8 Step 5:
#   1. open sheet, see 0g
#   2. press sell button → log + gold credited
#   3. reopen sheet, see Ng
#   4. press G with new inventory → second credit
#   5. press G with empty inventory → no movement
#
# Run via ./run-e2e.sh. Exits 0 on pass, 1 on fail.

const MainScene = preload("res://scenes/Main.tscn")

var failures: Array[String] = []


func _ready() -> void:
	print("=" .repeat(50))
	print("e2e: gold loop (sell button + G hotkey + character sheet)")
	print("=" .repeat(50))
	call_deferred("_run")


func _run() -> void:
	var main := MainScene.instantiate()
	add_child(main)

	# Drain deferred wiring: HUD._wire_signals binds _player on a deferred
	# call, and CharacterSheet seeds its handlers in _ready. Two frames is
	# the same budget the forge e2e uses.
	await get_tree().process_frame
	await get_tree().process_frame

	var player: Node2D = get_tree().get_first_node_in_group("player")
	var hud: CanvasLayer = get_tree().get_first_node_in_group("hud")
	if player == null: _fail("no player in scene")
	if hud == null: _fail("no hud in scene")
	if not failures.is_empty():
		_finish(main)
		return

	var sheet: Control = hud.get_node_or_null("CharacterSheet")
	var sell_btn: Button = hud.get_node_or_null("BagPanel/VB/HeldRow/SellBtn")
	var gold_label: Label = null
	if sheet != null:
		gold_label = sheet.get_node_or_null("Panel/VB/IdentityHB/IdentityVB/GoldRow/Value")
	if sheet == null: _fail("hud has no CharacterSheet child")
	if sell_btn == null: _fail("hud has no SellBtn in held row")
	if gold_label == null: _fail("character sheet has no gold value label")
	if not failures.is_empty():
		_finish(main)
		return

	# Baseline: a fresh scene means Stats.gold=0 and the sheet's gold row
	# already reads "0g" because CharacterSheet._ready seeds via the handler.
	if Stats.gold != 0:
		_fail("baseline Stats.gold expected 0, got %d" % Stats.gold)
	if gold_label.text != "0g":
		_fail("baseline gold label expected '0g', got '%s'" % gold_label.text)

	# --- Surface 1: HUD sell button ---
	# Stage 22g of sellable inventory: rock(2)*3 + iron_ore(8)*2 = 22.
	player.inventory["rock"] = 3
	player.inventory["iron_ore"] = 2
	sell_btn.pressed.emit()
	await get_tree().process_frame

	if Stats.gold != 22:
		_fail("after SellBtn: expected Stats.gold=22, got %d" % Stats.gold)
	if int(player.inventory.get("rock", -1)) != 0:
		_fail("after SellBtn: expected rock=0, got %d" % int(player.inventory.get("rock", -1)))
	if int(player.inventory.get("iron_ore", -1)) != 0:
		_fail("after SellBtn: expected iron_ore=0, got %d" % int(player.inventory.get("iron_ore", -1)))
	if gold_label.text != "22g":
		_fail("after SellBtn: gold label expected '22g', got '%s'" % gold_label.text)

	# --- Surface 2: G hotkey via Input.action_press ---
	# Stage a second batch (crop * 5g/each + copper_ore * 12g = 5+12 = 17).
	player.inventory["crop"] = 1
	player.inventory["copper_ore"] = 1
	Input.action_press("bulk_sell")
	# Need _physics_process to see is_action_just_pressed == true. One
	# physics frame is enough; await the signal so we don't race.
	await get_tree().physics_frame
	Input.action_release("bulk_sell")
	await get_tree().process_frame

	var expected_after_g := 22 + 17  # accumulated total across both surfaces
	if Stats.gold != expected_after_g:
		_fail("after G key: expected Stats.gold=%d, got %d" % [expected_after_g, Stats.gold])
	if int(player.inventory.get("crop", -1)) != 0:
		_fail("after G key: expected crop=0, got %d" % int(player.inventory.get("crop", -1)))
	if int(player.inventory.get("copper_ore", -1)) != 0:
		_fail("after G key: expected copper_ore=0, got %d" % int(player.inventory.get("copper_ore", -1)))
	if gold_label.text != "%dg" % expected_after_g:
		_fail("after G key: gold label expected '%dg', got '%s'" % [expected_after_g, gold_label.text])

	# --- Empty-inventory press: nothing sellable, no movement ---
	# Inventory already drained by the two sells above.
	var gold_before_empty := Stats.gold
	sell_btn.pressed.emit()
	await get_tree().process_frame
	if Stats.gold != gold_before_empty:
		_fail("empty-sell mutated gold: %d → %d" % [gold_before_empty, Stats.gold])
	if gold_label.text != "%dg" % gold_before_empty:
		_fail("empty-sell mutated gold label: '%dg' → '%s'" % [gold_before_empty, gold_label.text])

	# --- Sheet visibility toggle works while gold is non-zero ---
	# (Smoke-checks the toggle path on a sheet whose gold row is non-stub.)
	var pre_toggle := sheet.visible
	hud._on_action("char")
	var after_open := sheet.visible
	hud._on_action("char")
	var after_close := sheet.visible
	if pre_toggle != false: _fail("sheet should start hidden, was visible")
	if after_open != true: _fail("_on_action('char') did not open sheet")
	if after_close != false: _fail("_on_action('char') did not close sheet on second call")

	_finish(main)


func _fail(msg: String) -> void:
	failures.append(msg)
	print("  ✗ %s" % msg)


func _finish(main: Node) -> void:
	main.queue_free()
	print()
	print("=" .repeat(50))
	if failures.is_empty():
		print("e2e: PASS")
		print("=" .repeat(50))
		get_tree().quit(0)
	else:
		print("e2e: FAIL — %d issue(s)" % failures.size())
		for f in failures:
			print("  - %s" % f)
		print("=" .repeat(50))
		get_tree().quit(1)
