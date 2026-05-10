extends Node

# WorldClock — autoload. Single source of truth for in-game time.
#
# Cadence (per GDD §3):
#   - Day = Tuning.world_day_real_minutes real-minutes (default 12)
#   - Day rolls at in-game 06:00; the day boundary is when day_rollover fires
#   - Season = 7 days. Year = 4 seasons.
#   - Year/season tick silently at rollover; only `day_rollover` is public.
#
# Signals:
#   minute_tick(hour, minute) — fires whenever the in-game minute changes
#   hour_tick(hour)           — fires whenever the in-game hour changes
#   day_rollover(day)         — fires at the 06:00 boundary
#
# Persistence:
#   On quit, the current datetime + a real-time anchor are written to
#   user://save.json. On launch, that file is read; elapsed real-time
#   between then and now is converted to in-game time and applied. If
#   the catch-up crosses one or more 06:00 boundaries, exactly ONE
#   `day_rollover` is emitted (lump-sum — see GDD-aligned design).
#
# Test override:
#   `Tuning.world_day_real_minutes = 0.05` compresses a day into 3 real
#   seconds. `freeze()` / `thaw()` pauses ticking for deterministic tests.
#   `restart_at(year, season, day, hour, minute)` resets state without
#   touching disk.

signal minute_tick(hour: int, minute: int)
signal hour_tick(hour: int)
signal day_rollover(day: int)

const SAVE_PATH := "user://save.json"
const ROLLOVER_HOUR := 6
const MINS_PER_DAY := 24 * 60
const DAYS_PER_SEASON := 7
const SEASONS_PER_YEAR := 4

# In-game datetime. Day starts at 1 (not 0) for player-facing display.
var year: int = 1
var season: int = 0  # 0..3
var day: int = 1     # 1..DAYS_PER_SEASON
var hour: int = 6
var minute: int = 0

# Internal accumulator: fractional in-game minutes since last whole minute.
var _frac_minute: float = 0.0
var _frozen: bool = false


func _ready() -> void:
	_load_save()
	# Emit an initial minute_tick so HUD subscribers render immediately
	# rather than waiting for the first tick.
	call_deferred("emit_signal", "minute_tick", hour, minute)


func _process(delta: float) -> void:
	if _frozen:
		return
	tick(delta)


# Public tick — used by _process and by tests that want to drive the
# clock manually while frozen. delta is REAL seconds; conversion is:
# `world_day_real_minutes` real-minutes maps to one in-game day, so
# 1 real-sec = MINS_PER_DAY / (world_day_real_minutes * 60) in-game min.
# At the default 12-min day rate, 1 real-sec = 2 in-game minutes.
func tick(delta: float) -> void:
	var real_min: float = max(Tuning.world_day_real_minutes, 0.001)
	var ig_per_real: float = float(MINS_PER_DAY) / (real_min * 60.0)
	_frac_minute += delta * ig_per_real
	while _frac_minute >= 1.0:
		_frac_minute -= 1.0
		_advance_one_minute()


# Advance the clock by exactly N in-game minutes, firing minute_tick /
# hour_tick / day_rollover signals along the way. Bypasses the real-time
# conversion — useful for tests and dev cheats.
func advance_minutes(n: int) -> void:
	for _i in range(n):
		_advance_one_minute()


# Advance the clock by one in-game minute, firing tick signals + rollover
# at the 06:00 boundary. Wraps hour/day/season/year as needed.
func _advance_one_minute() -> void:
	minute += 1
	if minute < 60:
		minute_tick.emit(hour, minute)
		return
	minute = 0
	hour += 1
	if hour >= 24:
		hour = 0
	hour_tick.emit(hour)
	minute_tick.emit(hour, minute)
	if hour == ROLLOVER_HOUR:
		_advance_day()
		day_rollover.emit(day)


func _advance_day() -> void:
	day += 1
	if day > DAYS_PER_SEASON:
		day = 1
		season += 1
		if season >= SEASONS_PER_YEAR:
			season = 0
			year += 1


# Returns total minutes since (year=1, season=0, day=1, hour=0, minute=0).
# Used for elapsed-time math during catch-up.
func _total_minutes() -> int:
	var d := (year - 1) * SEASONS_PER_YEAR * DAYS_PER_SEASON + season * DAYS_PER_SEASON + (day - 1)
	return d * MINS_PER_DAY + hour * 60 + minute


# Test/dev: jump the clock to an exact datetime without firing rollovers.
func restart_at(y: int, s: int, d: int, h: int, m: int) -> void:
	year = y; season = s; day = d; hour = h; minute = m
	_frac_minute = 0.0


func freeze() -> void:
	_frozen = true


func thaw() -> void:
	_frozen = false


# ── Persistence ──────────────────────────────────────────────────────

func _save_state() -> Dictionary:
	return {
		"year": year, "season": season, "day": day,
		"hour": hour, "minute": minute,
		"real_ts": Time.get_unix_time_from_system(),
	}


func save_to_disk() -> void:
	var f := FileAccess.open(SAVE_PATH, FileAccess.WRITE)
	if f == null:
		push_warning("WorldClock: failed to open %s for write" % SAVE_PATH)
		return
	f.store_string(JSON.stringify(_save_state()))
	f.close()


func _load_save() -> void:
	if not FileAccess.file_exists(SAVE_PATH):
		return
	var f := FileAccess.open(SAVE_PATH, FileAccess.READ)
	if f == null:
		return
	var text := f.get_as_text()
	f.close()
	var parsed = JSON.parse_string(text)
	if typeof(parsed) != TYPE_DICTIONARY:
		push_warning("WorldClock: %s did not parse" % SAVE_PATH)
		return
	year = int(parsed.get("year", year))
	season = int(parsed.get("season", season))
	day = int(parsed.get("day", day))
	hour = int(parsed.get("hour", hour))
	minute = int(parsed.get("minute", minute))
	var saved_ts: float = float(parsed.get("real_ts", Time.get_unix_time_from_system()))
	apply_offline_catchup(Time.get_unix_time_from_system() - saved_ts)


# Lump-sum catch-up: advance the clock by `real_seconds_elapsed` worth of
# in-game time. If one or more 06:00 boundaries are crossed, fire exactly
# ONE `day_rollover` (matches design pick Q3=2). Negative/zero deltas are
# no-ops (clock skew shouldn't rewind time).
func apply_offline_catchup(real_seconds_elapsed: float) -> void:
	if real_seconds_elapsed <= 0.0:
		return
	var real_min: float = max(Tuning.world_day_real_minutes, 0.001)
	var ig_minutes_to_add: int = int(real_seconds_elapsed * float(MINS_PER_DAY) / (real_min * 60.0))
	if ig_minutes_to_add <= 0:
		return
	var pre_total := _total_minutes()
	# Apply minutes in bulk: convert to absolute datetime, no per-minute signals.
	var post_total := pre_total + ig_minutes_to_add
	_set_from_total_minutes(post_total)
	# Did we cross at least one 06:00 boundary?
	if _crossed_rollover(pre_total, post_total):
		Log.system("offline catch-up: %d in-game minutes elapsed" % ig_minutes_to_add)
		day_rollover.emit(day)


func _set_from_total_minutes(total: int) -> void:
	minute = total % 60
	hour = (total / 60) % 24
	var total_days: int = total / MINS_PER_DAY
	day = (total_days % DAYS_PER_SEASON) + 1
	var total_seasons: int = total_days / DAYS_PER_SEASON
	season = total_seasons % SEASONS_PER_YEAR
	year = (total_seasons / SEASONS_PER_YEAR) + 1


# True iff the [pre, post] interval contains at least one minute X where
# X corresponds to in-game 06:00 of any day. Equivalent to: floor((post -
# rollover_offset)/MINS_PER_DAY) > floor((pre - rollover_offset)/MINS_PER_DAY).
func _crossed_rollover(pre_total: int, post_total: int) -> bool:
	var offset := ROLLOVER_HOUR * 60
	var pre_day := (pre_total - offset) / MINS_PER_DAY if pre_total >= offset else -1
	var post_day := (post_total - offset) / MINS_PER_DAY if post_total >= offset else -1
	return post_day > pre_day


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST or what == NOTIFICATION_PREDELETE:
		save_to_disk()
