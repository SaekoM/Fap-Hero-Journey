extends Control

const OptionsScene = preload("res://scenes/options/Options.tscn")
const ForkScene = preload("res://scenes/fork_screen/ForkScreen.tscn")
const ShopScene = preload("res://scenes/shop_screen/ShopScreen.tscn")
const StoryboardScene = preload("res://scenes/storyboard_screen/StoryboardScreen.tscn")
# How far the styled map's panel is set in from the edges of the screen.
const MAP_PANEL_MARGIN: int = 6
# How far the map's title and hint move in on that panel, to clear what its frame draws in the corner.
const MAP_TITLE_INSET: float = 14.0
const InventoryPanelScene = preload("res://scenes/inventory/InventoryPanel.tscn")
const GraphViewScene = preload("res://scenes/graph_view/GraphView.tscn")

# ---------------------------------------------------------------------------
# GameLoop.gd  –  Round controller and video player
# Reads the active journey from GameState, loads each round's video and
# funscript in sequence, then transitions to EndScreen when all rounds finish.
#
# MP4 NOTE: Godot's built-in VideoStreamPlayer only decodes .ogv (Theora).
# Install EIRTeam.FFmpeg GDExtension for MP4 support, then replace the
# _load_video() body with that extension's API.
# ---------------------------------------------------------------------------

const HUD_BAR_HEIGHT: int = 60
const EFFECT_CHIP_PAD_X: int = 10
const EFFECT_CHIP_PAD_Y: int = 4
const EFFECT_CHIP_FONT_SIZE: int = 11
const EFFECT_CHIP_WASH: float = 0.12
const OVERRIDE_CHIP_WASH: float = 0.14
const TOAST_PAD_X: int = 20
const TOAST_PAD_Y: int = 8
const PAUSE_CARD_TITLE_FONT_SIZE: int = 14
const PAUSE_CARD_KEY_FONT_SIZE: int = 11
const MAP_HEADER_PAD_X: int = 28
const BOSS_CARD_EDGE_WIDTH: int = 2  # heavier than any other card's, as a boss is
const DEVICE_CARD_PAD_X: int = 40
const DEVICE_CARD_PAD_Y: int = 30
# The round's progress: a thin line across the whole screen, lying on the HUD bar's top edge.
const PROGRESS_LINE_HEIGHT: int = 4
const CHIPS_ROW_HEIGHT: int = 30
const HUD_RULE_HEIGHT: int = 22
# What parts the round's number from its name in the label's text ("ROUND 1 / 12  —  WARM UP").
const ROUND_NAME_DASH: String = "—"
# Minimum real cursor travel (px) for a mouse-motion event to count as "activity"
# that reveals the HUD / cursor. Windows and some touchpads emit phantom
# InputEventMouseMotion events with (near-)zero relative movement even when nothing
# is touched — those used to pop the HUD in at random during playback. Any deliberate
# movement is well above this; raise it if a jittery touchpad still triggers reveals.
const MOUSE_MOTION_DEADZONE_PX: float = 1.0
# Playback-capable formats. Intentionally distinct from JourneyData.VIDEO_EXTENSIONS
# (the import/transcode set): includes "ogv" (Godot-native, no FFmpeg needed) and
# omits container types that only matter at import time.
const VIDEO_EXTS: Array = ["mp4", "mkv", "webm", "avi", "mov", "ogv"]

# How long the cover between two nodes stays shut before the next node is loaded behind it. The cover's own
# closing and opening, and every fade of the clip's picture and sound, belong to NodeTransition.
const TRANSITION_HOLD_TIME: float = 0.30
# How long a clip's picture and sound take to die away at a round's tail: the tail fade starts this long before
# the clip ends, and a skip that lands inside it ends the round.
const CLIP_FADE_TIME: float = NodeTransition.CLIP_FADE_SECS
const END_SCREEN_SCENE: String = "res://scenes/end_screen/EndScreen.tscn"
# The rounds this run restarted, handed to the end screen across the scene change (EndScreen reads it once).
const RUN_RESTARTS_META: String = "_run_restarts"
# How far the [ ] and ; ' keys can take a device delay: as far as the delay sliders go.
const DELAY_HOTKEY_LIMIT_MS: int = 2000
const GAME_LOOP_SCENE: String = "res://scenes/game_loop/GameLoop.tscn"
# Process frames the transition keeps the black up after the video reports a texture — see
# _await_video_ready for why the texture alone isn't proof of a presented frame.
const VIDEO_READY_SETTLE_FRAMES: int = 4
# A playhead that moves further than this during the hold was MOVED (a start-of-clip region skipped),
# not played — ordinary playback covers ~0.07 s in the settle frames.
const VIDEO_READY_JUMP_SECS: float = 0.25

# Boss rounds: the red frame pulses during the round's final stretch.
const BOSS_CLIMAX_SECS: float = 30.0
# Boss forced-modifier kind → HUD chip label.
const BOSS_EFFECT_NAMES: Dictionary = {
	"scale": "SCALE",
	"clamp": "CLAMP",
	"reverse": "REVERSE",
	"axis_scale": "AXES SCALE",
	"axis_clamp": "AXES CLAMP",
	"axis_reverse": "AXES REVERSE",
	"axis_block": "AXES STILLED",
	"pose": "POSE",
	"vortex": "VORTEX",
	"blackout": "BLACKOUT",
	"score_multiplier": "SCORE ×",
}
# Every parameter a modifier can carry onto the device. Listed rather than copied wholesale (a catalog
# entry also holds name/desc/substitute bookkeeping), so a NEW parameter must be added here — the rotary
# ones were, after an axis curse's twist/roll/pitch values silently fell back to its surge/sway ones.
# `axes` is what JourneyData.express_effects stamps on a kept Pose or Vortex.
const BOSS_EFFECT_PARAMS: Array = [
	"factor",
	"min",
	"max",
	"rotary_factor",
	"rotary_min",
	"rotary_max",
	"factor_L1",
	"factor_L2",
	"factor_R0",
	"factor_R1",
	"factor_R2",
	"min_L1",
	"min_L2",
	"min_R0",
	"min_R1",
	"min_R2",
	"max_L1",
	"max_L2",
	"max_R0",
	"max_R1",
	"max_R2",
	"pitch",
	"roll",
	"gain",
	"axes",
]

@onready var _bg: ColorRect = $Background
@onready var _video: VideoStreamPlayer = $VideoPlayer
@onready var _hud: Control = $HUD
@onready var _hud_bar: PanelContainer = $HUD/HUDBar
@onready var _hud_layout: HBoxContainer = $HUD/HUDBar/HUDLayout
@onready var _round_lbl: Label = $HUD/HUDBar/HUDLayout/RoundLabel
@onready var _coin_lbl: Label = $HUD/HUDBar/HUDLayout/CoinLabel
@onready var _progress: ProgressBar = $HUD/ProgressBar
@onready var _score_lbl: Label = $HUD/HUDBar/HUDLayout/ScoreLabel
# Round timer (opt-in, Options → HUD). Built in code and added to the HUD bar, so it hides
# with the rest of the HUD when a Fog effect conceals it.
var _timer_lbl: Label = null
# The round's name, beside its number (_round_lbl) and quieter than it.
var _round_name_lbl: Label = null
# The thin upright line between the bar's counters and its buttons.
var _hud_rule: ColorRect = null
@onready var _pause_btn: Button = $HUD/HUDBar/HUDLayout/PauseBtn
@onready var _inv_btn: Button = $HUD/HUDBar/HUDLayout/InventoryBtn
@onready var _menu_btn: Button = $HUD/HUDBar/HUDLayout/MenuBtn
@onready var _options_btn: Button = $HUD/HUDBar/HUDLayout/OptionsBtn
@onready var _chips_row: HBoxContainer = $HUD/EffectChipsRow
@onready var _hide_timer: Timer = $HUD/HideTimer

# In-play "Quick Settings" drawer (stroke range + delay), toggled by the S key and mutually exclusive
# with the inventory drawer. Arrow keys nudge the range while it's open. STROKE_RANGE_STEP = per press.
var _session_panel: Control = null
const STROKE_RANGE_STEP: int = 5

# What the drawer's stroke meter draws. The round's script path is noted at load; both point arrays are
# built only if the drawer is actually opened (see _stroke_meter_points). The override's is cleared
# whenever a takeover begins, since the next one plays something else.
var _round_fs_path: String = ""
var _round_points: Array = []
var _override_points: Array = []

# Persistent banner shown at top of screen whenever the *currently selected*
# output device drops its connection during play. Built dynamically in
# _apply_layout so the scene file doesn't need a new node. Lives outside the
# auto-hiding HUD so it stays visible even when the rest of the HUD fades.
var _device_warning_banner: PanelContainer = null
var _device_warning_label: Label = null
# What is known of the devices this run is routed to: which is the stroker, and whether each is working
# or has dropped, and why (DeviceHealth). The services report to it; the banner and the notices read it.
var _device_health: DeviceHealth = DeviceHealth.new()
# The round is held because the stroker dropped: everything it drives is stopped, under _device_card. The
# game's own hold, not the player's pause: it costs no score and heals no boss.
var _device_hold: bool = false
var _device_card: Control = null
# The stroker the player chose to play on without, until it comes back: its present drop is not held for,
# and shows no second card.
var _playing_on_without: String = ""
# Options was opened from a held round, to reconnect the device: that visit costs no score either, even
# once the device is back and the hold is over.
var _options_open_over_a_hold: bool = false
# The hold is over a screen (a storyboard, shop, fork or game), not over a playing round: the screen stands
# still under the card, and nothing of a round is stopped or started for it.
var _hold_is_over_a_screen: bool = false
# Options was opened from a mini-game's screen: the game waits, and it is not the player resting either.
var _options_open_over_a_game: bool = false
# The script of the round that is playing, kept so that the Handy or the Autoblow can be started on it
# again from nothing when it comes back.
var _round_script_path: String = ""
# Getting the stroker back while the round is held: when the hold began, when to try next, how many tries,
# and whether one is under way.
var _device_hold_began_ms: int = 0
var _next_stroker_try_ms: int = 0
var _stroker_tries: int = 0
var _stroker_try_in_flight: bool = false
# Counts the holds, so that a try still under way from an earlier one is not taken for this one's.
var _device_hold_run: int = 0
# When Intiface was last asked to connect again: its handshake can take 10 s, and a second try started
# meanwhile would open a second connection alongside it.
var _last_intiface_connect_ms: int = -INTIFACE_CONNECT_GIVES_UP_MS
const INTIFACE_CONNECT_GIVES_UP_MS: int = 12000
# When Intiface was last asked to look for devices: a scan is not started on every try.
var _last_intiface_scan_ms: int = 0
const INTIFACE_SCAN_EVERY_MS: int = 10000
# The serial port the stroker was on, to open again: what the player connected, which may not be saved.
var _last_serial_port: String = ""
# The stroker is back and the card counts down before the round carries on: when it reaches 0. 0 while
# not counting.
var _count_in_ends_ms: int = 0
const COUNT_IN_SECS: int = 3
# What the round on screen began from, for RESTART ROUND (DEVICE_REMEDIATION_DESIGN.md section 4):
# {node_id, coins, bonus_score, inventory, run_state}. Taken as each round loads, before anything in it pays
# or rolls; {} before the first round.
var _round_start: Dictionary = {}
# What the round on screen rolled: {pool_entry, effects, variants}, each only when it rolled one.
var _round_rolls: Dictionary = {}
# The rolls a restarted round plays with again, in place of rolling; {} for a round played the first time.
var _rolls_to_replay: Dictionary = {}
# Rounds restarted in this run, for the scoreboard.
var _restarts_this_run: int = 0
# This run's id, the same through any checkpoint save: a fork counts one visit for it however often the run
# comes to the fork (ScoreboardService.count_fork_visit).
var _run_id: String = ""
# Rounds of this run that played, for any part of them, with the stroker dropped (PLAY ON WITHOUT IT, or the
# pause switched off in Options). The run is marked for it, as it is for restarts.
var _strokerless_rounds_this_run: int = 0
var _this_round_counted_as_strokerless: bool = false
# How often the round on screen has been restarted: logged with the round, so the end screen and the
# scoreboard record say which round it was.
var _restarts_of_this_round: int = 0
# The same count from a save made in the middle of a round (a Safe Word), for the round the resume begins.
var _restarts_resumed_into_round: int = 0
# Safe Words used since the round began: each made a save that stays, so a restart does not give it back.
var _safe_words_used_this_round: int = 0
# Seeds the choice of a boss's unruled branches (RoundTimelineScheduler), so a restarted round draws the
# same ones.
var _timeline_branch_seed: int = 0
# The card's parts that change: while it waits for the device, and while it counts in.
var _device_card_title: Label = null
var _device_card_advice: Label = null
var _device_card_status: Label = null
var _device_card_play_on: Button = null
var _device_card_resume_now: Button = null
var _device_card_restart: Button = null

const DELAY_STEP: int = 10  # [ ] ; ' nudge the per-backend delays by this many ms
var _delay_toast: Label = null  # transient "delay X ms" feedback for the delay hotkeys
var _delay_toast_tween: Tween = null
@onready var _end_timer: Timer = $EndTimer
@onready var _transition: ColorRect = $TransitionLayer/TransitionOverlay

var _paused: bool = false
var _inventory_panel: Control = null
# What the HUD bar, the sounds, the beat bar and the map were last styled for (a hash of the style in effect), so
# they are restyled only when play crosses into a part of the journey with a different style.
var _shared_display_styled_for: int = 0
# The stored style in effect at the node the journey is on: its place's look where it has one, else the journey's.
# The cover between nodes closes in the style of the node being left and opens in the style of the one arrived at.
var _style_at_this_node: Dictionary = {}
# The data of the node that style was worked out from ({} for a round, which is in the journey's style), kept so the
# style can be worked out again if the player turns JOURNEY STYLES on or off while the node is still up.
var _node_data_at_this_node: Dictionary = {}
# The cover between nodes and the clip's picture and sound under it: the one thing that moves any of the three.
var _node_transition: NodeTransition = null
var _leaving_for_the_end_screen: bool = false
# This run is a sequel gone straight into from the journey before it, and arrived under that journey's closed
# cover: it opens the cover over its first node (TransitionStyle.NEXT_PART_COVER_META).
var _arrived_under_a_cover: bool = false
var _map_layer: CanvasLayer = null
var _hud_map_btn: Button = null

# Pause penalty — score drains while the player has *actively* paused (the pause
# button or the Options menu). System pauses (boss intro, checkpoint banner,
# shops/forks/storyboards) don't count. _options_open tracks the Options overlay
# since it pauses without setting _paused.
const PAUSE_PENALTY_PER_SEC: int = 10
var _options_open: bool = false
var _pause_penalty_accum: float = 0.0

# The card shown while the player has paused: "PAUSED", plus "SCORE DRAINING" while the penalty above is
# actually taking points, over the keys that work in this round. GameLoop builds and frees it from
# _refresh_pause_card each frame, so it can never outlive the pause or show over a system pause.
var _pause_card: PanelContainer = null
var _pause_card_title: Label = null
const PAUSE_CARD_MARGIN: int = 24
const PAUSE_CARD_FADE_SECS: float = 0.2

# True while a full-screen overlay (shop / fork / storyboard) is active.
# Used to suppress gameplay hotkeys that should not fire through an overlay.
var _is_overlay_open: bool = false
# True only for the duration of _wait_for_baked_round (progressive baking). The wait image
# suppresses gameplay hotkeys like any other overlay, but the Esc exit-hold has to stay reachable
# there — the wait has no timeout, so the menu route is the player's only way out.
var _bake_waiting: bool = false
# The current full-screen overlay (storyboard / shop / fork), or null. It is
# freed by the transition (after the black covers it), not by itself — see
# _transition_swap.
var _current_overlay: Control = null

# Journey map (read-only GraphView of the authored graph + "you are here" marker).
# Opened on demand (HUD button / M / overlay buttons). Self-managed (NOT
# _current_overlay, which the transition frees). Availability is authored per
# journey (_map_enabled): an author can disable it to enforce surprise, in which
# case the map is never built and the buttons never appear.
var _map_enabled: bool = true  # journey-level: author allows the player map
var _show_fork_counts: bool = true  # journey-level: show the "N ROUNDS" tag on fork choices
var _show_loops_on_map: bool = false  # journey-level: show Loop markers on the player map (off = hide)
# "I came" — during rounds a HUD-bar button (and the F key) stops play at once and asks to confirm;
# confirming ends the run into aftercare before the end screen: the round's own aftercare link if it has
# one, else the journey's default aftercare. A round with neither doesn't offer the button at all.
# `_allow_finish` is the saved AllowFinish: the builder writes it as "a default is picked", and a journey
# saved by an older build with its toggle OFF keeps its (then-inactive) default inactive here.
var _allow_finish: bool = false
var _finish_node_id: String = ""  # the journey's DEFAULT aftercare entry
var _finish_label: String = JourneyData.DEFAULT_FINISH_LABEL  # the author's name for the button
# Auto-advance (journey-level opt-in): a countdown on storyboards (per line) and interactive forks
# so a player can't linger to "rest". Separate durations — a dialogue line needs far less time than a
# fork decision. Passed to those overlays; 0 secs = off (either the feature or that surface).
var _auto_advance_enabled: bool = false
var _auto_advance_storyboard_secs: int = 20
var _auto_advance_fork_secs: int = 45
# The fork choices ticked ONLY WITH A SEQUEL THAT CONTINUES FROM HERE that no installed sequel continues
# from, {fork id: [choice index, ...]}: hidden or locked on the fork screen and the map. Read once as the run
# starts or resumes, so a fork reads the same all run (SequelStart.choices_missing_their_sequel).
var _choices_missing_their_sequel: Dictionary = {}
# Counter names the author marked player-visible in the journey's counter registry. A change to one
# of these shows the transient top-right pop; the inventory panel lists them. Others stay hidden.
# The journey's declared counters (bounds live in GameState; these are for what to CALL one).
var _journey_counters: Array = []
var _shown_counters: Array = []
# Occupied vertical slots for counter pops (index -> true) so simultaneous pops stack rather than
# overlap. See _alloc_counter_pop_slot.
var _counter_pop_slots: Dictionary = {}
const COUNTER_POP_BASE_Y: float = 90.0  # first pop sits below the HUD bar
const COUNTER_POP_STEP: float = 46.0  # one single-row pop's height + gap
const COUNTER_POP_HOLD_SECS: float = 3.5  # how long a coin/item/counter chip stays fully on screen
var _map_fog: bool = false  # journey-level: fog of war — reveal the map as it's discovered
var _map_fog_reveal: int = 1  # ghost levels revealed ahead of the trail (< 0 = whole structure)
var _map_view: GraphView = null
var _map_overlay: Control = null  # full-screen host (backdrop + map + chrome)
var _map_close_btn: Button = null
var _map_open: bool = false
# True while the active full-screen overlay permits opening the journey map over it
# (shop, storyboard, and INTERACTIVE forks). Lets the map open even though
# _is_overlay_open is set. Auto-resolving forks (random / conditional) leave it false
# so the map can't interrupt their reveal; transient banners (checkpoint / reveal
# card) never set it. While the map is open the overlay's own input is suspended (see
# _set_overlay_input_enabled) so clicks/keys can't leak through to it.
var _overlay_map_allowed: bool = false

# True for the duration of a boss round (set when the round loads, cleared at
# round end). Drives item lockout, the red frame, and the climax pulse.
var _is_boss_round: bool = false

# What this round's boss damage / attempt counters are keyed by. The node id for an ordinary boss
# round; a pool round appends the drawn entry, since one node plays a different opponent each time.
# Set in _begin_round, so it is always the fight currently on screen.
var _boss_progress_id: String = ""
# Pool ("encounter") round: set when a picked entry still owes its mystery reveal card. The
# card is played in _start_round_after_gates (before any boss intro), not in _begin_round, so
# a rolled boss stays a surprise until the card slides away.
var _pending_encounter_card: bool = false
# The drawn pool entry's name as its author wrote it, shown on the card once "ENCOUNTER!" has held; "" when
# the entry has none (JourneyData.authored_encounter_name), and the card then plays as it always did.
var _pending_encounter_name: String = ""
var _boss_frame: Panel = null

# Cursed round: random negative effect(s) rolled at the start. Distinct from a
# boss round — items stay usable (the player can fight back), it hits mid-flow
# with no telegraph, and it has its own sickly "hex" identity (see below). Set
# when the round loads, cleared at round end.
# Effect round — the unified "twist" round (replaces the retired cursed/blessed
# types). Applies a mix of gameplay effects (hindrances and/or boons, from
# CURSE_CATALOG + BLESSING_CATALOG) plus an optional always-on sensory layer
# (SENSORY_CATALOG), framed by author-set visuals (border/accent colour, header, icon),
# with an optional "resolvable" layer (pay to cleanse / endure for a reward). Stroke
# effects are applied by
# FunscriptPlayer; the rest (coin/hud/sensory/boon behaviours) by GameLoop. All go
# into the boss-effects list so they surface as named HUD chips and lift together on
# cleanse. Set when the round loads, cleared at round end.
var _is_effect_round: bool = false
# What this round gives multi-axis modifiers to act on for this player (MULTIAXIS_DESIGN.md §3,
# JourneyData.axis_context). Decided once at round load — before the boss intro card names its effects —
# and read wherever an effect is installed, so a card, its round and its timeline windows all agree on
# what the player gets.
var _round_axis_context: Dictionary = {}
var _effect_resolvable: bool = false  # the round carries the cleanse/endure layer
# Effective length (ms) of the round currently playing. For a pool round this is
# the CHOSEN entry's length, not the round's own (empty) length_ms — read by the
# no-video timer and the play log so the end-screen recap shows the right duration.
var _active_round_length_ms: int = 0

# Chance a *random* effect round rolls TWO effects instead of one.
const DOUBLE_EFFECT_CHANCE: float = 0.22
const CLEANSE_COST_DEFAULT: int = 50

var _effect_frame: Panel = null  # optional coloured edge border (author-toggled per round)
var _effect_badge: Label = null  # the round's card icon, in the frame's top-left corner
const EFFECT_BADGE_INSET: float = 14.0
const EFFECT_BADGE_SIZE: int = 30
# The non-gameplay (visual/audio) modifier engine — overlays, video shader,
# audio bus, tremor, mute. Built in _build_effect_overlay; every hex routes
# through it first (see _apply_hex). Gameplay hexes below stay here.
var _sensory: SensoryFX = null
# This round's own sensory layer as [{roll, intensity}] — collected in _apply_hex, combined with any
# active ITEM sensory effects, and pushed to SensoryFX.reconcile by _reconcile_sensory. Cleared at
# round entry (rebuilt) and at round teardown (so the round's sensory fades out; item sensory stays).
var _round_sensory: Array = []
# Guards _apply_oneshot_item_effects against the re-entrant ActiveEffectsChanged that ConsumeEffects
# emits (so a one-shot toll/interest/flag/counter fires exactly once, not once per consume).
var _applying_oneshots: bool = false
# An open screen wants the HUD gone — a shop or a fork, whose bar sits over the bottom of the backdrop
# and whose own controls replace what it offers.
# Checked by _show_hud, because setting visibility alone loses to anything that reveals the HUD: the
# idle-fade timer, a hover, or _ready's own _show_hud() right after loading the first node.
var _hud_suppressed: bool = false
# Held from round teardown until the transition has the screen covered. _exit_boss_mode clears
# the Fog effect (and so un-hides the HUD) BEFORE _transition_swap starts its fade, so without
# this a fogged round showed its HUD again for the whole fade-out — the round ends by revealing
# exactly what it spent the round hiding. Cleared in _load_current_item, which runs under black.
var _hud_held_for_transition: bool = false
var _curse_hud_hidden: bool = false  # a "Fog" effect hid the HUD (round OR timed item), reconciled
var _curse_no_pause: bool = false  # a "Restless" effect disabled pausing this round
const TOLL_AMOUNT: int = 40  # coins a "Toll" effect takes immediately

var _effect_lingering: bool = false  # a "Lingering" boon froze the effect clock
const INTEREST_PCT: float = 0.25  # "Interest" boon pays this fraction of the coin balance
# Effects to show on the pre-round reveal card. Each: {name, desc, benefit:bool}.
# Empty = no card (normal/boss rounds).
var _reveal_effects: Array = []
var _resumed_from_save: bool = false  # true until the first item loads after a resume
# True for a run that began with state carried over from the journey this one continues. Kept in the
# checkpoint save and written to the scoreboard: its score does not compare with a run from nothing.
var _continued_run: bool = false
# The parts of the series this run went through before this journey (RunParts records, earliest first), for
# the end screen; [] for a run that began here.
var _earlier_parts: Array = []
const REVEAL_HOLD_SECS: float = 2.6
# Pool-round "ENCOUNTER!" card hold — punchier than the effect reveal (a mystery
# beat, not a modifier to read).
const ENCOUNTER_HOLD_SECS: float = 1.2
# A named encounter's name then fades in under "ENCOUNTER!" and holds long enough to read: 1.2 s more
# on the card in all. An unnamed encounter's card keeps the old timing exactly.
const ENCOUNTER_NAME_FADE_SECS: float = 0.2
const ENCOUNTER_NAME_HOLD_SECS: float = 1.0
# The name line's width, so a long name wraps inside the card rather than widening it off screen.
const ENCOUNTER_NAME_MIN_W: float = 420.0
# Cleanse / endure decision (only when the round is resolvable): pay to lift the
# effects mid-round, or endure to the end for the round's endure_reward bonus. Its
# own floating button (not in the HUD, so a Fog effect can't lock the player out).
var _effect_resolved: bool = false
var _effect_cleanse_btn: Button = null
var _warmup_skip_btn: Button = null  # free ⏭ skip on an author-marked warmup round
var _finish_btn: Button = null  # the HUD-bar "I came" button, shown during rounds when enabled
var _finish_hold_tween: Tween = null  # fills while "I came" is held; _finish_journey at completion
var _finish_hold_layer: CanvasLayer = null  # the hold card, while held
var _finish_hold_fill: Label = null
var _finish_hold_journey_text: String = ""  # the journey's authored hold text ("" = none written)
var _finish_btn_floating: bool = false  # moved out of the HUD bar to a screen corner while Fog hides it
var _finishing: bool = false  # set once "I came" is confirmed; hides the button for the aftercare rounds
var _finish_tearing_down: bool = false  # from "I came" confirmed until the aftercare node takes over
# Nodes of the played graph inside an aftercare sequence (and not in the journey itself) — asked of the
# GRAPH rather than remembered, so a run resumed or test-played inside aftercare still knows it's there.
var _aftercare_node_ids: Dictionary = {}
# Where the run stood when the player gave in — recorded on the scoreboard like a quit at that round.
var _finish_rounds_done: int = 0
var _finish_title: String = ""  # the end screen's title for a given-in run (see _mark_run_given_in)
var _finish_rounds_total: int = 0
# True only while an authored OUTCOME moment is holding. Deliberately NOT `_finishing`, which latches for
# the rest of the run: gating the round-end path on that flag would also block every aftercare round from
# ever ending. This one covers exactly the await and no more.
var _outcome_playing: bool = false
# The WIN moment holds while the round plays on, so the round can end underneath it: the clip finishes,
# or the player skips. _on_round_ended stands down during any outcome hold, and nothing fires it twice,
# so an end that arrives inside the win hold is kept here and carried out by _win_the_fight when the
# hold is over. Only the win hold does this: the defeat and "I came" holds end the round themselves.
var _win_hold_active: bool = false
var _round_end_held_back: bool = false
var _held_back_end_was_a_skip: bool = false

# ── Player state for the encounter's conditions ──────────────────────────────
# Stroke pace is derived by SAMPLING the running stroke count, not by counting strokes here: the
# counting happens inside FunscriptPlayer (C#), and pushing a signal across that boundary for every
# stroke — to feed a number read once a frame — would be a great deal of traffic for nothing.
const PACE_WINDOW_SECS: float = 20.0

# How often a sample is taken. Sampling every FRAME would hold ~1200 points and shift the whole array
# once per frame to retire the oldest — a lot of churn in the round loop for a number that changes far
# more slowly than the display does. Four a second is finer than any condition can meaningfully react to.
const PACE_SAMPLE_SECS: float = 0.25

var _pace_samples: Array = []  # [Vector2(elapsed_secs, strokes_so_far)] inside the window
# Advances only while the encounter is actually ticking, so a pause costs the player no apparent pace.
var _pace_clock: float = 0.0

# Item use THIS round, for the encounter's conditions. An item is the only signal the player chooses
# deliberately, which is what lets a boss react to intent rather than to effort.
var _items_used: int = 0
var _last_item_kind: String = ""
var _last_item_id: String = ""

# Whether the inventory is reachable in the round now playing. Resolved ONCE when the boss round starts
# rather than read live: _timeline_data can be dropped mid-round when nothing survives resolution, and
# the inventory blinking shut halfway through would be baffling.
var _items_allowed: bool = true

# ── The fight ───────────────────────────────────────────────────────────────
# Damage is ACCUMULATED rather than read live off the score. It looks like the same number today, and is
# not: score resets with the round, and a boss's wounds must not. Accumulating also leaves exactly one
# place for a damage MULTIPLIER to be applied later (§13.5) — read live, there would be nowhere to put it.
var _boss_attempt: int = 1
var _boss_damage_carried: int = 0  # what earlier passes did, read from the counter at round start
var _boss_pass_damage: float = 0.0  # what THIS pass has done
var _boss_score_mark: int = 0  # last score sampled, so each tick contributes only its delta
var _boss_won: bool = false
# id → the effect window it belongs to, for every window currently open that changes how hard the boss
# can be hit. Kept here rather than asked of the scheduler each tick, because a window that is easing
# out is still open as far as its effects are concerned and only the caller knows that.
var _boss_stance_windows: Dictionary = {}
# Which gated stretches of the clip have been answered this pass, and where the playhead owes a jump to.
# A verdict is kept so a seek back into a region does not ask again — the answer belongs to the arrival,
# not to the position.
var _region_verdicts: Dictionary = {}
var _pending_region_jump: int = RoundTimeline.NO_TIME
var _pause_regen_accum: float = 0.0  # sub-second carry, so a slow frame never loses a tick of healing
var _boss_stance_shown: String = ""  # what the bar was last told, so the per-frame push stays free

# The override source an authored ATTACK takes the device under. An item may not interrupt one — the
# encounter is the authored thing, and the engine replaces a running takeover with a later one, so an
# item allowed through would silently cut the boss's attack short.
const ATTACK_OVERRIDE_SOURCE: String = "boss_attack"
# Exit-to-menu is hold-to-confirm (Esc key held, or the MENU button held) so a stray press can't dump a
# run. A centered overlay fills while held; release cancels, completion leaves to the menu.
const EXIT_HOLD_SECS: float = 1.0
const FINISH_HOLD_SECS: float = 1.0  # "I came" — the same hold as exit
var _exit_hold_tween: Tween = null
var _exit_hold_layer: CanvasLayer = null
var _exit_hold_fill: Label = null
var _pop_layer: CanvasLayer = null  # high layer for reward pops so they clear full-screen overlays (shop)
var _exiting: bool = false  # guards _confirm_exit so a late key/button-up can't re-trigger
# _on_round_ended is bound to BOTH round-end signals (_video.finished / _end_timer.timeout) and is
# also called manually (FINISH / warmup skip). This guards its once-per-round side effects — counter
# bestowal, payout, advance — against a double-fire. Reset at the top of each _begin_round.
var _round_ended_guard: bool = false
# Guards the tail-of-clip audio/video fade (see _update_clip_end_fade) so it starts at most once
# per round — otherwise a round that dips under CLIP_FADE_TIME remaining on several consecutive
# frames would keep re-triggering it. Reset at the top of each _begin_round.
var _clip_fade_started: bool = false
# Set by _load_video the moment it hands the player a new clip; read and cleared by _await_video_ready,
# which then waits for that clip to really open rather than trusting whatever the player shows now.
var _awaiting_new_clip: bool = false
# Where the "I came" button floats while Fog hides the bar: the bar's own content corner (its right and
# bottom padding in _apply_theme), so it reads as staying put while the rest of the bar vanishes.
const FINISH_FLOAT_MARGIN: Vector2 = Vector2(20, 14)
var _effect_cleanse_cost: int = CLEANSE_COST_DEFAULT  # per-round, set on enter

# Optional beat-bar visualiser — created only when the setting is enabled.
var _beat_bar: Control = null

# Test-play mode: the journey was launched from the builder ("Save & Test from
# here") to preview a node in the real runtime. While true, the loop returns to
# the builder (not the menu/end screen) on exit, and real player saves are
# suppressed so a preview never writes or deletes a journey's run-save. The
# return journey is the catalogue-model dict the builder reloads on the way back.
var _test_mode: bool = false
var _test_return_journey: Dictionary = {}
# The Random forks (node ids) the author asked to pick at in this test play. A test play has no visits to
# go by, so a fork with PLAYER CHOOSES AFTER rolls in it unless it is named here.
var _test_forks_the_author_picks_at: Array = []
# Seeds applied before the first node loads in a test play, so Conditional /
# Sacrifice forks can be exercised from a chosen starting point.
var _test_seed_score: int = 0
var _test_seed_coins: int = 0
var _test_seed_flags: Array = []
var _test_seed_items: Array = []  # item ids to grant before the first node loads
var _test_seed_counters: Dictionary = {}  # counter name -> value to pre-set
# Set once this run's outcome has been logged to the scoreboard (on completion)
# or when leaving via Save & Quit (a resume, not an abandon) — so the menu exit
# doesn't also record an abandoned run.
var _run_accounted: bool = false


func _ready() -> void:
	MusicService.stop()
	_node_transition = NodeTransition.new()
	add_child(_node_transition)
	_node_transition.set_up(_transition, _video)
	# Shut from the first frame, so nothing shows between the journey left and this one's first node.
	_arrived_under_a_cover = GameState.has_meta(TransitionStyle.NEXT_PART_COVER_META)
	if _arrived_under_a_cover:
		GameState.remove_meta(TransitionStyle.NEXT_PART_COVER_META)
		_node_transition.dress(StyleInEffect.for_screen(StyleInEffect.in_effect()))
		_node_transition.shut_now()
		# Shut, it stops clicks reaching the HUD under it, as a closing cover does; open() lets them through.
		_transition.mouse_filter = Control.MOUSE_FILTER_STOP
	TransitionStyle.warm_up(_transition.get_parent())
	# Everything built below is styled for the journey's style; it is only restyled if the player turns
	# journey styles on or off.
	_shared_display_styled_for = StyleInEffect.in_effect().hash()
	_use_journey_sounds()
	_apply_layout()
	_apply_theme()
	# The HUD bar is built once per round; a colour mode picked mid-round in Options recolours it
	# here (the beat bar and boss bar follow the mode by themselves).
	UITheme.colour_mode_changed.connect(_on_colour_mode_changed)
	_build_boss_frame()
	_build_effect_overlay()
	_build_beat_bar()
	# Journey-level: the author can disable the player map to enforce surprise.
	_map_enabled = bool(GameState.Journey.get("map_enabled", true))
	_show_fork_counts = bool(GameState.Journey.get("show_fork_counts", true))
	_show_loops_on_map = bool(GameState.Journey.get("show_loops_on_map", false))
	_map_fog = bool(GameState.Journey.get("map_fog", false))
	# Journey-level: auto-advance countdown on storyboards / interactive forks.
	_allow_finish = bool(GameState.Journey.get("allow_finish", false))
	_finish_node_id = str(GameState.Journey.get("finish_node", ""))
	var finish_label: String = str(GameState.Journey.get("finish_label", "")).strip_edges()
	if finish_label != "":
		_finish_label = finish_label
	var hold_text: String = str(GameState.Journey.get("finish_hold_text", "")).strip_edges()
	if hold_text != "":
		_finish_hold_journey_text = hold_text
	_aftercare_node_ids = _played_aftercare_ids()
	_build_finish_button()  # after the set above: a round's own link may be the only reason it exists
	_auto_advance_enabled = bool(GameState.Journey.get("auto_advance_enabled", false))
	_auto_advance_storyboard_secs = int(GameState.Journey.get("auto_advance_storyboard_secs", 20))
	_auto_advance_fork_secs = int(GameState.Journey.get("auto_advance_fork_secs", 45))
	_map_fog_reveal = int(GameState.Journey.get("map_fog_reveal", 1))
	_journey_counters = (GameState.Journey.get("counters", []) as Array)
	_shown_counters = JourneyData.shown_counter_names(_journey_counters)
	# Before the map, which leaves off the choices hidden here. A test play from the builder reads the
	# installed sequels the same way.
	_choices_missing_their_sequel = SequelStart.choices_missing_their_sequel(
		GameState.Journey, SettingsService.get_journeys_dir()
	)
	# For this run's end screen, whose map of the route leaves them off too.
	GameState.set_meta(SequelStart.CHOICES_MISSING_META, _choices_missing_their_sequel)
	_build_map()
	_connect_signals()
	# Resume vs fresh start: when the player picked Resume from the catalogue,
	# JourneySelect already populated the run-state autoloads (coins, score,
	# inventory) from the save record and stashed _round_names on GameState.
	# Wiping them here would defeat the resume. The "_resuming" meta is the
	# handshake — JourneySelect sets it before the scene change, we honour
	# it once, then clear it so a subsequent play of the same journey from
	# this session doesn't pick it up by accident.
	# Test-play handshake — the builder sets these metas before the scene change.
	# Read once and clear so a later normal run of the same journey can't inherit
	# test mode by accident (same pattern as the "_resuming" handshake below).
	_test_mode = bool(GameState.get_meta("_test_mode", false))
	if _test_mode:
		_test_return_journey = GameState.get_meta("_test_return_journey", {})
		_test_seed_score = int(GameState.get_meta("_test_seed_score", 0))
		_test_seed_coins = int(GameState.get_meta("_test_seed_coins", 0))
		_test_seed_flags = GameState.get_meta("_test_seed_flags", [])
		_test_seed_items = GameState.get_meta("_test_seed_items", [])
		_test_seed_counters = GameState.get_meta("_test_seed_counters", {})
		GameState.remove_meta("_test_mode")
		GameState.remove_meta("_test_return_journey")
		GameState.remove_meta("_test_seed_score")
		GameState.remove_meta("_test_seed_coins")
		GameState.remove_meta("_test_seed_flags")
		GameState.remove_meta("_test_seed_items")
		GameState.remove_meta("_test_seed_counters")
		_test_forks_the_author_picks_at = GameState.get_meta(
			ForkResolver.TEST_FORKS_TO_PICK_AT_META, []
		)
		if GameState.has_meta(ForkResolver.TEST_FORKS_TO_PICK_AT_META):
			GameState.remove_meta(ForkResolver.TEST_FORKS_TO_PICK_AT_META)

	# Author-defined journey items — load into the inventory registry every run (fresh OR resumed),
	# since they're journey definitions, not run-state. Before Reset so a fresh run's registry is
	# populated when the first grant happens.
	InventoryService.LoadJourneyItems(GameState.Journey.get("items", []))

	var is_resuming: bool = bool(GameState.get_meta("_resuming", false))
	# A run resumed from a checkpoint save should skip that checkpoint's banner and go straight
	# on — the player already chose to stop there once. Consumed by the first _load_current_item.
	_resumed_from_save = is_resuming
	# A sequel continued from the earlier journey: what the run is given before its first node loads,
	# and the mark it carries on the scoreboard. Read once and cleared, like "_resuming".
	var carried_start: Dictionary = GameState.get_meta("_carried_start", {})
	if GameState.has_meta("_carried_start"):
		GameState.remove_meta("_carried_start")
	_continued_run = bool(GameState.get_meta("_continued_run", false))
	if GameState.has_meta("_continued_run"):
		GameState.remove_meta("_continued_run")
	_earlier_parts = RunParts.as_parts(GameState.get_meta(RunParts.GAME_LOOP_META, []))
	if GameState.has_meta(RunParts.GAME_LOOP_META):
		GameState.remove_meta(RunParts.GAME_LOOP_META)
	# Rounds restarted before a checkpoint save stay counted through the resume (set by JourneySelect).
	_restarts_this_run = int(GameState.get_meta("_restarts_so_far", 0))
	if GameState.has_meta("_restarts_so_far"):
		GameState.remove_meta("_restarts_so_far")
	# A resumed run keeps the id it started with (set by JourneySelect from the save).
	_run_id = str(GameState.get_meta(ScoreboardService.RUN_ID_SO_FAR_META, ""))
	if GameState.has_meta(ScoreboardService.RUN_ID_SO_FAR_META):
		GameState.remove_meta(ScoreboardService.RUN_ID_SO_FAR_META)
	if _run_id == "":
		_run_id = ScoreboardService.new_run_id()
	_strokerless_rounds_this_run = int(
		GameState.get_meta(ScoreboardService.STROKERLESS_ROUNDS_SO_FAR_META, 0)
	)
	if GameState.has_meta(ScoreboardService.STROKERLESS_ROUNDS_SO_FAR_META):
		GameState.remove_meta(ScoreboardService.STROKERLESS_ROUNDS_SO_FAR_META)
	_restarts_resumed_into_round = int(GameState.get_meta("_restarts_of_round_so_far", 0))
	if GameState.has_meta("_restarts_of_round_so_far"):
		GameState.remove_meta("_restarts_of_round_so_far")
	if is_resuming:
		GameState.remove_meta("_resuming")
	else:
		ScoreService.Reset()
		CoinService.Reset()
		InventoryService.Reset()
		# Pure-GDScript round-name log, read by EndScreen. Stored as meta on
		# GameState so it survives the scene change. Cleared here so a new
		# journey starts fresh.
		GameState.set_meta("_round_names", PackedStringArray())
		# Route trail (node ids in visit order) — drives the end-screen route
		# recap. Same meta pattern; restored from the save record on resume.
		GameState.set_meta("_route_trail", [])
		_give_the_run_its_carried_start(carried_start)
	# Apply test-play seeds after the run-state reset above (so they survive it),
	# before any node loads — a Conditional fork at the start node then sees them.
	if _test_mode:
		if _test_seed_coins > 0:
			CoinService.SetBalance(_test_seed_coins)
		if _test_seed_score > 0:
			ScoreService.SeedLastRoundScore(_test_seed_score)
		if not _test_seed_flags.is_empty():
			GameState.SeedFlags(_test_seed_flags)
		for seed_item_id: Variant in _test_seed_items:
			InventoryService.AddItem(str(seed_item_id))
		if not _test_seed_counters.is_empty():
			GameState.SeedCounters(_test_seed_counters)
	_build_round_timer()
	_refresh_coin_label(true)
	# Handy WiFi only: sync the device ONCE before the first round (behind a brief overlay) so round 1 isn't
	# the one that eats the ~9-call handshake, and so you can see + feel it's ready before play. No-op for
	# every other stroker, in test mode, or when already connected.
	await _handy_journey_sync_gate()
	await _autoblow_journey_check()
	_awaiting_new_clip = false  # only a clip the first node loads counts as new (see _transition_swap)
	_load_current_item()
	if _arrived_under_a_cover:
		_open_the_cover_over_the_first_node()
	if GameState.CurrentItemType() == "round":
		_begin_round_with_the_bar_away()
	else:
		_show_hud()
	if _test_mode:
		_show_test_banner()

	# Re-fit the video whenever the logical viewport changes. This fires on
	# window resize, fullscreen toggle, resolution change, AND UI-scale
	# (content_scale_factor) change — so the video tracks all of them, including
	# while paused.
	get_viewport().size_changed.connect(_fit_video_cover)


# Adds the round-timer label to the HUD bar, ahead of the buttons. Skipped entirely when the
# setting is off, so a disabled timer costs nothing per frame.
func _build_round_timer() -> void:
	if not SettingsService.get_round_timer_enabled():
		return
	_timer_lbl = Label.new()
	_timer_lbl.add_theme_color_override("font_color", _hud_text_colour())
	# Font size + shrink-center match the scene's stat labels (see _apply_theme): 13, not 16, so the
	# timer is the same size as the coins/points, and shrink-center so every stat box shares the row's
	# vertical midpoint with the buttons instead of the emoji glyph inflating its height.
	HudStyle.letter_bar_figure(_timer_lbl, _journey_look())
	_timer_lbl.uppercase = true
	_timer_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_timer_lbl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_hud_layout.add_child(_timer_lbl)
	_hud_layout.move_child(_timer_lbl, _score_lbl.get_index() + 1)
	_update_round_timer()
	ButtonLetters.centre_label(_timer_lbl)  # after its first text: the clock symbol is what shifts it


# Time LEFT in the round, which is what a player actually wants mid-round. Falls back to elapsed
# when the length is unknown (a funscript-only round with no stats, say) — counting up beats
# showing a wrong countdown.
func _update_round_timer(at_start: bool = false) -> void:
	if _timer_lbl == null:
		return
	# At a round start the video still holds the PREVIOUS clip's position (_load_video runs
	# later), so trust the length alone rather than flashing a wrong countdown for a frame.
	var elapsed_ms: int = 0 if at_start else int(_video.stream_position * 1000.0)
	var total_ms: int = _active_round_length_ms
	if total_ms > 0:
		_timer_lbl.text = "⏱ %s" % JourneyData.ms_to_mmss(maxi(0, total_ms - elapsed_ms))
	else:
		_timer_lbl.text = "⏱ %s" % JourneyData.ms_to_mmss(maxi(0, elapsed_ms))


func _process(delta: float) -> void:
	if _video.is_playing():
		var len: float = _video.get_stream_length()
		if len > 0.0:
			var fraction: float = _video.stream_position / len
			_progress.value = fraction
			# The same number read backwards: progress through the round IS damage dealt, so the boss's
			# health DRAINS as it advances.
			if _hp_bar_active and is_instance_valid(_boss_hud):
				_boss_hud.set_round_progress(_damage_fraction(fraction))
		# Re-fit every frame: cheap, and keeps the video covering the screen even
		# if the viewport or UI scale changes mid-playback.
		_fit_video_cover()
		if _override_session.is_active():
			_tick_override(delta)  # an override owns the device — drive its own clock, not the video's
		else:
			# Keep funscript in sync with the video clock (Handy tops up its HSP buffer too).
			FunscriptPlayer.SyncTo(_video.stream_position)
			_handy_feed()
		# After the device work, so an attack fired this frame starts against the round's settled
		# state. Runs during a takeover too — the timeline keeps advancing underneath one. Not while
		# the round is held for a device: parts of it go by the wall clock, and would run on.
		if not _device_hold:
			_tick_round_timeline(delta)
	_tick_device_hold()
	_tick_replacement_audio()
	_apply_pause_penalty(delta)
	_refresh_pause_card()
	_apply_pause_regen(delta)
	_push_boss_stance()
	_push_device_lock()
	_update_chip_countdowns()
	_update_clip_end_fade()
	if _is_boss_round:
		_update_boss_frame()
	elif _is_effect_round:
		_update_effect_frame()
	if _beat_bar != null:
		_beat_bar.set_time(FunscriptPlayer.PositionMs)
	_update_round_timer()


# Drains score while the player has actively paused (pause button or Options) —
# PAUSE_PENALTY_PER_SEC per whole second held. System pauses (boss intro,
# checkpoint banner, shops/forks/storyboards) don't set _paused / _options_open,
# so they're exempt. The accumulator resets the moment play resumes.
func _apply_pause_penalty(delta: float) -> void:
	if not _pause_penalty_applies():
		_pause_penalty_accum = 0.0
		return
	_pause_penalty_accum += delta
	while _pause_penalty_accum >= 1.0:
		_pause_penalty_accum -= 1.0
		ScoreService.PenalizeScore(PAUSE_PENALTY_PER_SEC)


# Whether the player is resting in a way the penalty counts. A round held for a dropped device is not the
# player resting, and neither is the visit to Options made from it to reconnect.
func _pause_penalty_applies() -> bool:
	var not_resting: bool = _device_hold or _options_open_over_a_hold or _options_open_over_a_game
	return not not_resting and (_paused or _options_open)


# Whether the penalty is taking points right now. PenalizeScore floors this round's score at zero, so a
# round with nothing scored yet loses nothing, and the card should not claim it does.
func _pause_penalty_draining() -> bool:
	return _pause_penalty_applies() and ScoreService.CurrentRoundScore > 0


# Shows the pause card while the player has paused, and only then. System pauses (boss intro, checkpoint
# gate, shops, forks, storyboards, mini-games, the device-drop hold, "I came") and the Options screen
# never show it. Built on the frame the pause starts, so its key list matches the round at that moment.
func _refresh_pause_card() -> void:
	var wanted: bool = (
		_paused
		and not _is_overlay_open
		and not _device_hold
		and not _finish_tearing_down
		and not _options_open
		and not _map_open
	)
	if not wanted:
		if is_instance_valid(_pause_card):
			_pause_card.queue_free()
		_pause_card = null
		_pause_card_title = null
		return
	if not is_instance_valid(_pause_card):
		_build_pause_card()
	var title: String = "PAUSED  ·  SCORE DRAINING" if _pause_penalty_draining() else "PAUSED"
	if _pause_card_title.text != title:
		_pause_card_title.text = title
		_pause_card_title.add_theme_color_override(
			"font_color", UITheme.ERROR_SOFT if title != "PAUSED" else UITheme.WHITE_SOFT
		)


# A compact card low on the left, clear of the middle of the video: the title line, then one
# row per key that works in this round (PauseKeys decides which). Ignores the mouse throughout, so it
# never swallows a click meant for the HUD or the video.
func _build_pause_card() -> void:
	_pause_card = PanelContainer.new()
	_pause_card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_pause_card.anchor_left = 0.0
	_pause_card.anchor_right = 0.0
	_pause_card.anchor_top = 1.0
	_pause_card.anchor_bottom = 1.0
	_pause_card.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_pause_card.offset_left = PAUSE_CARD_MARGIN
	# Above the HUD bar (and the effect chips that share its strip), so neither is covered while paused.
	_pause_card.offset_bottom = -(HUD_BAR_HEIGHT + PAUSE_CARD_MARGIN)
	_pause_card.add_theme_stylebox_override("panel", UITheme.overlay_card_box())

	var column: VBoxContainer = VBoxContainer.new()
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_theme_constant_override("separation", 8)
	_pause_card.add_child(column)

	_pause_card_title = Label.new()
	_pause_card_title.text = "PAUSED"
	UITheme.style_heading(_pause_card_title, PAUSE_CARD_TITLE_FONT_SIZE)
	_pause_card_title.uppercase = true
	column.add_child(_pause_card_title)

	var keys: GridContainer = GridContainer.new()
	keys.columns = 2
	keys.mouse_filter = Control.MOUSE_FILTER_IGNORE
	keys.add_theme_constant_override("h_separation", 14)
	keys.add_theme_constant_override("v_separation", 3)
	column.add_child(keys)
	var facts: Dictionary = {
		"map_enabled": _map_enabled,
		"items_allowed": _items_allowed,
		"finish_offered": _finish_available(),
		"finish_label": _finish_label,
		"serial_connected": SerialDeviceService.SerialConnected,
		"intiface_connected": ButtplugService.BpConnected,
		"delay_step_ms": DELAY_STEP,
	}
	for row: Dictionary in PauseKeys.rows(facts):
		var key_lbl: Label = Label.new()
		key_lbl.text = str(row["key"])
		UITheme.style_label(key_lbl, UITheme.CYAN, PAUSE_CARD_KEY_FONT_SIZE, true)
		key_lbl.add_theme_font_override("font", UITheme.button_font())
		keys.add_child(key_lbl)
		var action_lbl: Label = Label.new()
		action_lbl.text = str(row["action"])
		UITheme.style_label(action_lbl, UITheme.PURPLE_TEXT, PAUSE_CARD_KEY_FONT_SIZE, true)
		keys.add_child(action_lbl)

	add_child(_pause_card)
	_pause_card.modulate.a = 0.0
	create_tween().tween_property(_pause_card, "modulate:a", 1.0, PAUSE_CARD_FADE_SECS)


# Whether the boss is mid-move, by either route: the override engine driving an attack from the attack
# track, or an authored ATTACKING stance covering a move written into the round's own funscript.
#
# Both count, because the answer the player needs is the same one the bar is already showing. Only the
# first literally holds the device — an authored attack takes nothing, the round is simply playing — but
# "she is attacking, you cannot cut in" is one rule, and splitting it by implementation would make the
# same on-screen state behave two different ways.
func _attack_in_progress() -> bool:
	if _override_session != null and _override_session.is_active():
		if _override_session.source() == ATTACK_OVERRIDE_SOURCE:
			return true
	if _boss_stance_windows.is_empty():
		return false
	return (
		RoundTimeline.active_stance(_boss_stance_windows.values()) == RoundTimeline.STANCE_ATTACKING
	)


# Refuses override items while she is attacking. An item allowed through would replace a running
# takeover — the override engine holds ONE session — and silently cut the boss's move short.
#
# Derived every frame rather than raised and lowered around the attack itself: one expression reading
# the state cannot fall out of step with it. It used to be derived inside _tick_override, which only
# runs WHILE a session is active — so the flag was only ever recomputed while the answer was true, and
# stayed raised once the first attack had finished, refusing overrides for the rest of the run. Effect
# windows were blamed because they are open at the same time; they were never involved.
func _push_device_lock() -> void:
	InventoryService.DeviceHeldByAttack = _attack_in_progress()


# She recovers while the fight is paused. Pausing is the ONLY slowdown a player can actually perform —
# scoring runs off the script rather than the player (§13.7), so there is no "going easy" for a rule to
# read — which is what makes this the one regen that answers to a decision rather than to the clip.
#
# Rides the same per-second accumulator as the pause penalty, and shares its trigger, so the two can
# never disagree about whether the game is paused.
func _apply_pause_regen(delta: float) -> void:
	var for_the_device: bool = (
		_device_hold or _options_open_over_a_hold or _options_open_over_a_game
	)
	var resting: bool = (_paused or _options_open) and not for_the_device
	# Healing gives back damage, and only a SCORE bar is made of damage: a TIME bar is the clock.
	if not resting or not _hp_bar_active or not _is_score_fight():
		_pause_regen_accum = 0.0
		return
	var per_sec: int = int(_timeline_data.get("pause_regen_per_sec", 0))
	if per_sec <= 0:
		return
	_pause_regen_accum += delta
	while _pause_regen_accum >= 1.0:
		_pause_regen_accum -= 1.0
		_add_boss_damage(-float(per_sec))


# Starts the tail-of-clip audio/video fade once a round's remaining time drops to CLIP_FADE_TIME,
# so a clip dies out instead of cutting hard into the black transition. _round_time_left already
# unifies both ways a round can end — the video's own clock, or the no-video fallback's _end_timer —
# so this covers both without caring which one is driving. Skipped while paused (pause button /
# Options / an active overlay all set _video.paused) or behind a full-screen overlay, and guarded
# to fire once per round so pausing/resuming near the tail can't retrigger it.
func _update_clip_end_fade() -> void:
	if _clip_fade_started or _video.paused or _is_overlay_open:
		return
	var remaining: float = _round_time_left()
	if remaining < 0.0 or remaining > CLIP_FADE_TIME:
		return
	_clip_fade_started = true
	_colour_the_cover()  # the style at this node decides whether the picture fades or stays lit
	_node_transition.fade_clip_tail()


# ---------------------------------------------------------------------------
# Item loading (round or fork)
# ---------------------------------------------------------------------------


func _load_current_item() -> void:
	# Any HUD hold from the previous round's teardown ends here: this runs inside the
	# transition's swap callback, with black fully covering the screen.
	_hud_held_for_transition = false
	_record_trail_node()
	# A round is in the journey's style. A node with a screen of its own says so as it opens (_styled_for).
	_style_at_this_node = StyleInEffect.in_effect()
	_node_data_at_this_node = {}
	# Cleared on the FIRST item after a resume (whatever its type), so it only ever affects the
	# node the save landed on — a checkpoint there is skipped; later checkpoints show normally.
	var just_resumed: bool = _resumed_from_save
	_resumed_from_save = false
	if _aftercare_node_ids.has(GameState.CurrentNodeId()):
		_mark_run_given_in()  # a no-op after "I came"; catches a resume or test play landing in aftercare
	match GameState.CurrentItemType():
		"fork":
			var fork: Dictionary = GameState.CurrentFork()
			if JourneyData.fork_is_silent(fork):
				_resolve_silent_fork(fork)
				# The choice it took may be connected to nothing, which ends the run there.
				if GameState.IsSequenceDone():
					_transition_to_end_screen()
				else:
					_load_current_item()
			else:
				_show_fork_screen(fork)
		"shop":
			_show_shop_screen(GameState.CurrentShop())
		"storyboard":
			_show_storyboard_screen(GameState.CurrentStoryboard())
		"checkpoint":
			_arm_checkpoint_save()
			if just_resumed:
				_advance_from_checkpoint()  # resumed onto it → don't re-show its banner
			else:
				_show_checkpoint_gate()
		"minigame":
			_show_minigame_screen(GameState.CurrentMiniGame())
		"loop_start":
			# The top marker of a Loop pair — a no-media passthrough. Notes where this pass begins (the loop's
			# score rule counts from here) and moves on into the body it precedes.
			GameState.PassLoopStart()
			_load_the_next_item_or_end()
		"loop_end":
			# The bottom marker: bump/evaluate the loop, then replay from the paired Start or take the exit.
			GameState.ResolveLoop()
			_load_the_next_item_or_end()
		_:
			_load_current_round()


# After a node that moves on by itself (a Loop marker): the next node, or the end screen when its way on is
# connected to nothing, which ends the run there as a node with no way on does. Without this the empty
# node read as a round with no data, and the run went to the menu as if abandoned.
func _load_the_next_item_or_end() -> void:
	if GameState.IsSequenceDone():
		_transition_to_end_screen()
	else:
		_load_current_item()


# Appends the current node to the run's route trail (end-screen route recap).
# Consecutive duplicates are skipped — a resumed run re-enters its saved node.
func _record_trail_node() -> void:
	var node_id: String = GameState.CurrentNodeId()
	if node_id == "":
		return
	var trail: Array = GameState.get_meta("_route_trail", [])
	if not trail.is_empty() and str(trail[-1]) == node_id:
		return
	trail.append(node_id)
	GameState.set_meta("_route_trail", trail)


# The score under a non-playable node — a shop, a fork, a checkpoint. Storyboards do this per LINE from
# inside their own screen, because a line can change the place mid-scene.
#
# Safe to call on every such node: SettingMusic answers a request that matches what is already playing
# by doing nothing, so walking storyboard → shop → storyboard on one setting is one unbroken track.
func _apply_scene_music(node: Dictionary) -> void:
	var wanted: Dictionary = JourneyData.resolved_bgm(
		GameState.Journey.get("settings", []),
		node,
		{},
		GameState.Journey.get("bgm", []),
		float(GameState.Journey.get("bgm_volume", 0.6))
	)
	if wanted.is_empty():
		SettingMusic.stop()
		return
	SettingMusic.play_playlist(wanted.get("playlist", []), float(wanted.get("volume", 0.6)))


func _show_storyboard_screen(sb_data: Dictionary) -> void:
	_is_overlay_open = true
	_video.paused = true
	FunscriptPlayer.Pause()
	# An overlay can open with no prior input (e.g. a shop right after a round), so
	# actively restore the cursor — it may have been hidden mid-playback.
	_set_cursor_hidden(false)
	_start_storyboard_filler(sb_data)
	var storyboard: Control = StoryboardScene.instantiate()
	storyboard.show_map_button = _map_enabled
	storyboard.journey_style = _styled_for(sb_data)
	storyboard.auto_advance_secs = _auto_advance_storyboard_secs if _auto_advance_enabled else 0
	storyboard.completed.connect(_on_storyboard_completed)
	storyboard.map_requested.connect(_open_map_viewer)
	add_child(storyboard)
	_current_overlay = storyboard
	_overlay_map_allowed = true
	storyboard.setup(sb_data)


# The plain up/down stroke that keeps a device alive through a storyboard, which has no funscript of
# its own. The node's own filler wins when it has one: an author who tuned a scene knows what it is
# for in a way a global comfort setting cannot. It overrides the player's VALUES, not their
# consent — one switch refuses journey-set filler entirely, and then their own settings decide.
func _start_storyboard_filler(sb_data: Dictionary) -> void:
	var authored: Dictionary = sb_data.get("filler", {})
	if (
		authored is Dictionary
		and not JourneyData.storyboard_filler_is_empty(authored)
		and SettingsService.get_allow_journey_filler()
	):
		var f: Dictionary = JourneyData.normalize_storyboard_filler(authored)
		DeviceFiller.start(int(f["lo"]), int(f["hi"]), int(f["half_cycle_ms"]))
		return
	if not SettingsService.get_filler_enabled():
		return
	DeviceFiller.start(
		SettingsService.get_filler_lo(),
		SettingsService.get_filler_hi(),
		SettingsService.get_filler_half_cycle_ms()
	)


func _on_storyboard_completed(coins: int) -> void:
	DeviceFiller.stop()
	_is_overlay_open = false
	_overlay_map_allowed = false
	# Bestow the storyboard's counters at completion — the pop now fires as the overlay closes, so it
	# isn't buried under it the way an on-arrival pop was.
	GameState.ApplyCurrentNodeCounters()
	_grant_coins(coins)
	# Optional item reward — read before Advance() moves off the storyboard.
	_grant_item(str(GameState.CurrentStoryboard().get("item", "")))
	GameState.Advance()
	if GameState.IsSequenceDone():
		_transition_to_end_screen()
		return
	await _transition_swap(
		func() -> void:
			_video.paused = false
			FunscriptPlayer.Resume()
			_load_current_item()
	)


func _show_shop_screen(shop_data: Dictionary) -> void:
	_apply_scene_music(shop_data)
	_is_overlay_open = true
	_video.paused = true
	FunscriptPlayer.Pause()
	# An overlay can open with no prior input (e.g. a shop right after a round), so
	# actively restore the cursor — it may have been hidden mid-playback.
	_set_cursor_hidden(false)
	var shop: Control = ShopScene.instantiate()
	shop.show_map_button = _map_enabled
	shop.journey_style = _styled_for(shop_data)
	# Auto-advance also applies to shops (reuses the fork-decision duration — both are linger surfaces).
	shop.auto_advance_secs = _auto_advance_fork_secs if _auto_advance_enabled else 0
	shop.closed.connect(_on_shop_closed)
	shop.map_requested.connect(_open_map_viewer)
	add_child(shop)
	# The HUD goes away entirely rather than sitting over the shop: its bar occupies the bottom strip of
	# the screen, which is exactly where a shop's backdrop wants to be. Restored when the shop closes.
	_hud_suppressed = true
	_hud.visible = false
	_current_overlay = shop
	_overlay_map_allowed = true
	shop.setup(shop_data)


func _on_shop_closed() -> void:
	# Symmetric with the hide on open. Not left to the round transition: that only restores the HUD when
	# the NEXT node is a playable round, so a fork or checkpoint straight after a shop would have
	# inherited the hidden bar. A Fog curse still wins — it hides the HUD for the whole round.
	_hud_suppressed = false
	if not _curse_hud_hidden:
		_hud.visible = true
	_is_overlay_open = false
	_overlay_map_allowed = false
	GameState.ApplyCurrentNodeCounters()  # the shop's own set_counters, bestowed on close
	GameState.Advance()
	if GameState.IsSequenceDone():
		_transition_to_end_screen()
		return
	await _transition_swap(
		func() -> void:
			_video.paused = false
			FunscriptPlayer.Resume()
			_load_current_item()
	)


# ── Mini-game nodes ─────────────────────────────────────────────────────────


# Opens a mini-game node's screen. The game is a definition in the journey's library; a node pointing at
# one that is gone can't be saved, so the walk-through below only guards a hand-edited journey.
func _show_minigame_screen(node_data: Dictionary) -> void:
	var definition: Dictionary = MiniGameLibrary.find(
		GameState.Journey.get("minigames", []), str(node_data.get("game", ""))
	)
	if definition.is_empty():
		push_warning("GameLoop: mini-game node plays a game that isn't in the library — skipped")
		GameState.Advance()
		_load_current_item()
		return
	_apply_scene_music(node_data)
	_is_overlay_open = true
	_video.paused = true
	FunscriptPlayer.Pause()
	_set_cursor_hidden(false)
	var screen: MiniGameScreen = MiniGameScreen.new()
	screen.auto_advance_secs = _auto_advance_fork_secs if _auto_advance_enabled else 0
	screen.journey_style = _styled_for(node_data)
	screen.resolved.connect(_on_minigame_resolved.bind(definition))
	screen.answers_kept.connect(_apply_quiz_answers)
	screen.options_requested.connect(_on_options_pressed)
	add_child(screen)
	# Full-screen like a shop or a fork, so the HUD bar stays out of the way until it closes.
	_hud_suppressed = true
	_hud.visible = false
	_current_overlay = screen
	screen.setup(node_data, definition, _begin_minigame_attempt, _can_pay_retry, _pay_retry)


# Counts a new attempt at the mini-game on the current node and returns its seed. Run seed + where the game
# sits + the attempt number: every attempt gets its own layout, and since the attempt is also counted in
# the stored save, quitting and resuming can't replay a layout already seen.
func _begin_minigame_attempt() -> Dictionary:
	MiniGameAssist.note_game_started()
	var place: String = GameState.CurrentNodeId()
	var attempt: int = GameState.BeginMiniGameAttempt(place)
	if not _test_mode:
		JourneySaveService.record_minigame_attempt(
			str(GameState.Journey.get("folder_name", "")), place, attempt
		)
	return {
		"seed": MiniGameResolver.attempt_seed(GameState.RunSeed, place, attempt),
		"attempt": attempt,
	}


# A retry is payable when the player has the coins it costs; the rest of a cost (items taken, flags,
# counters) always applies.
func _can_pay_retry(cost: Dictionary) -> bool:
	return CoinService.CanAfford(int(cost.get("coins", 0)))


func _pay_retry(cost: Dictionary) -> void:
	var coins: int = int(cost.get("coins", 0))
	if coins > 0 and CoinService.SpendCoins(coins):
		_show_pop("COINS", "−♦ %d" % coins, "→ ♦ %d" % CoinService.Balance, UITheme.AMBER)
	GameState.ApplyRewardChanges(cost)


# The player kept a result (or left the screen to time out): pay the tier, then move on exactly as a shop
# does when it closes.
func _on_minigame_resolved(tier_id: String, definition: Dictionary) -> void:
	DeviceFiller.stop()
	_pay_minigame_tier(definition, tier_id)
	GameState.LogMiniGame(
		str(definition.get("name", "")), MiniGameResolver.tier_name(definition, tier_id)
	)
	_hud_suppressed = false
	if not _curse_hud_hidden:
		_hud.visible = true
	_is_overlay_open = false
	GameState.Advance()
	if GameState.IsSequenceDone():
		_transition_to_end_screen()
		return
	await _transition_swap(
		func() -> void:
			_video.paused = false
			FunscriptPlayer.Resume()
			_load_current_item()
	)


# What the player's answers in a Quiz change: the flags and counters its creator put on the answers they picked.
# It arrives just before the game resolves, so a fork after it can already turn on them.
func _apply_quiz_answers(changes: Array) -> void:
	for change: Variant in changes:
		if change is Dictionary:
			GameState.ApplyRewardChanges(change)


# What reaching a tier changes in the journey: its rewards, including any flags its creator set on it.
func _pay_minigame_tier(definition: Dictionary, tier_id: String) -> void:
	var rewards: Dictionary = {}
	for tier: Dictionary in definition.get("tiers", []):
		if str(tier["id"]) == tier_id:
			rewards = tier.get("rewards", {})
	_apply_minigame_rewards(rewards)


# A tier's rewards: coins either way, an item, score outside any round (so it never becomes the "last
# round score" a fork reads), then the flag / counter / item-removal changes through GameState.
func _apply_minigame_rewards(rewards: Dictionary) -> void:
	var coins: int = int(rewards.get("coins", 0))
	if coins > 0:
		_grant_coins(coins)
	elif coins < 0:
		var taken: int = mini(-coins, CoinService.Balance)
		if taken > 0 and CoinService.SpendCoins(taken):
			_show_pop("COINS", "−♦ %d" % taken, "→ ♦ %d" % CoinService.Balance, UITheme.AMBER)
	_grant_item(str(rewards.get("item", "")))
	var score: int = int(rewards.get("score", 0))
	if score > 0:
		ScoreService.AddBonusScore(score)
		_show_pop("SCORE", "+%d" % score, "", UITheme.PURPLE_BRIGHT)
	GameState.ApplyRewardChanges(rewards)


func _show_fork_screen(fork_data: Dictionary) -> void:
	_apply_scene_music(fork_data)
	_is_overlay_open = true
	_video.paused = true
	FunscriptPlayer.Pause()
	# An overlay can open with no prior input (e.g. a shop right after a round), so
	# actively restore the cursor — it may have been hidden mid-playback.
	_set_cursor_hidden(false)
	var fork_screen = ForkScene.instantiate()
	fork_screen.show_map_button = _map_enabled
	fork_screen.journey_style = _styled_for(fork_data)
	fork_screen.show_round_counts = _show_fork_counts
	fork_screen.auto_advance_secs = _auto_advance_fork_secs if _auto_advance_enabled else 0
	fork_screen.choices_missing_their_sequel = _choices_missing_their_sequel.get(
		GameState.CurrentNodeId(), []
	)
	var fork_id: String = GameState.CurrentNodeId()
	var player_picks_this_random_fork: bool = _player_picks_at_random_fork(fork_data, fork_id)
	_count_fork_visit(fork_data, fork_id)
	fork_screen.player_may_choose = player_picks_this_random_fork
	fork_screen.path_chosen.connect(_on_fork_path_chosen)
	fork_screen.map_requested.connect(_open_map_viewer)
	fork_screen.roll_requested.connect(_on_fork_roll_requested.bind(fork_screen, fork_data))
	add_child(fork_screen)
	# Same as a shop: the bar sits over the bottom of the backdrop, and a fork is a full-bleed screen
	# with its own map button. Suppressed rather than merely hidden, or the idle-fade timer and any
	# mouse movement would bring it straight back.
	_hud_suppressed = true
	_hud.visible = false
	_current_overlay = fork_screen
	fork_screen.setup(fork_data)

	# Auto-resolved fork types pick a path and play a reveal instead of waiting
	# for the player. (Sacrifice stays interactive — the player picks & pays.)
	var resolution: String = fork_data.get("resolution", "choice")
	# Conditional forks either auto-resolve (the game "spins" to the best match) or let the player pick
	# among the paths they've unlocked (cond_decider == "player") — the latter stays interactive.
	var auto_resolved: bool = (
		(resolution == "random" and not player_picks_this_random_fork)
		or (resolution == "conditional" and fork_data.get("cond_decider", "game") != "player")
	)
	# Interactive forks let the player consult the journey map mid-decision; the auto-resolving reveals
	# run on timers, so the map stays suppressed there.
	_overlay_map_allowed = not auto_resolved
	match resolution:
		"random":
			if auto_resolved:
				fork_screen.reveal(_weighted_random_path(fork_data.get("paths", [])))
		"conditional":
			if auto_resolved:
				fork_screen.reveal(_conditional_path(fork_data), _conditional_caption(fork_data))


# Whether the player picks the path at this Random fork themselves: its author's PLAYER CHOOSES AFTER, against
# the earlier runs of theirs that reached it. A test play has no runs behind it, so there the author says
# which forks to pick at (the fork editor's test switch).
func _player_picks_at_random_fork(fork_data: Dictionary, fork_id: String) -> bool:
	if ForkResolver.choice_after_visits(fork_data) <= 0:
		return false
	if _test_mode:
		return _test_forks_the_author_picks_at.has(fork_id)
	var folder: String = GameState.Journey.get("folder_name", "")
	var earlier_visits: int = ScoreboardService.fork_visits_before(folder, fork_id, _run_id)
	return ForkResolver.player_may_choose(fork_data, earlier_visits)


# Counts this run's visit to a Random fork, once for the run. Every Random fork that shows is counted, not
# only one that hands its choice over, so a journey updated to do so finds the visits already there. A test
# play counts nothing.
func _count_fork_visit(fork_data: Dictionary, fork_id: String) -> void:
	if _test_mode or str(fork_data.get("resolution", "choice")) != "random":
		return
	var folder: String = GameState.Journey.get("folder_name", "")
	ScoreboardService.count_fork_visit(folder, fork_id, _run_id)


# ROLL FOR ME on a Random fork the player picks at (or its auto-advance timer running out): the weighted draw
# and the reveal the fork made by itself on their first visits. The reveal runs on timers, so the map closes
# to it as it does on any fork that rolls.
func _on_fork_roll_requested(fork_screen: ForkScreen, fork_data: Dictionary) -> void:
	_overlay_map_allowed = false
	fork_screen.reveal(_weighted_random_path(fork_data.get("paths", [])))


# A fork the player never sees: resolve it here and walk straight on, the way a Loop marker does.
# No screen, no reveal, no music of its own — a silent fork is routing and nothing else, so its
# backdrop, title and audio accent are simply never used.
#
# Everything the choice DOES still happens: its set/clear flags, counter changes and item removals run
# in ResolveFork exactly as they would had the player picked it.
func _resolve_silent_fork(fork: Dictionary) -> void:
	var paths: Array = fork.get("paths", [])
	var index: int = 0
	match str(fork.get("resolution", "choice")):
		"random":
			index = _weighted_random_path(paths)
		"conditional":
			index = _conditional_path(fork)
		"sacrifice":
			index = _silent_sacrifice_path(paths, fork)
	GameState.ResolveFork(index)


# Which path an unseen sacrifice takes, and what it costs. Among those the player can afford, using
# the same rule an interactive sacrifice falls back on when its timer runs out.
#
# When NOTHING is affordable it takes the default path and charges nothing. The interactive screen
# can sit there until the player finds the coins; a silent fork has no such pause, and the one thing
# it must never do is strand the run or leave a balance it took without asking.
func _silent_sacrifice_path(paths: Array, fork: Dictionary) -> int:
	var selectable: Array = []
	for p: Dictionary in paths:
		selectable.append(
			ForkResolver.path_affordable(
				int(p.get("cost", 0)),
				str(p.get("required_item", "")),
				CoinService.Balance,
				Callable(InventoryService, "OwnsItem")
			)
		)
	var index: int = ForkResolver.timeout_pick(
		"sacrifice",
		selectable,
		int(fork.get("timeout_path", -1)),
		int(fork.get("default_path", 0)),
		randi()
	)
	if index < 0 or index >= paths.size():
		return clampi(int(fork.get("default_path", 0)), 0, maxi(0, paths.size() - 1))
	# Paid here rather than in ResolveFork, because that is where the interactive screen pays it too
	# (ForkScreen._on_path_chosen) — the cost has never belonged to the resolution itself.
	var chosen: Dictionary = paths[index]
	var cost: int = int(chosen.get("cost", 0))
	var req: String = str(chosen.get("required_item", ""))
	if cost > 0:
		CoinService.SpendCoins(cost)
	if req != "":
		InventoryService.ConsumeItem(req)
	return index


# Picks a path index by weight (per-path "weight", default 1). The weighting math
# lives in ForkResolver.weighted_pick (pure, tested); only the random draw stays
# here. If every weight is 0, all paths are equally likely.
func _weighted_random_path(paths: Array) -> int:
	if paths.is_empty():
		return 0
	var weights: Array = []
	var total: int = 0
	for p: Dictionary in paths:
		var w: int = maxi(0, int(p.get("weight", 1)))
		weights.append(w)
		total += w
	if total <= 0:
		return randi() % paths.size()
	return ForkResolver.weighted_pick(weights, randi() % total)


# Resolves a conditional fork to a path index: one of the paths whose condition is met (at random, or the
# highest when the fork says so), else the default. Items are checked, not consumed. The resolution logic
# lives in ForkResolver.conditional_path (pure, tested) — here we just gather the current score / coins /
# ownership and draw the random number.
func _conditional_path(fork_data: Dictionary) -> int:
	var metric: String = fork_data.get("cond_metric", "score")
	var pick: String = str(fork_data.get("cond_pick", ForkResolver.PICK_RANDOM))
	# Flag metric: the "ownership" check is a flag-set check against GameState's run flags.
	if metric == "flag":
		return ForkResolver.conditional_path(
			fork_data.get("paths", []),
			metric,
			int(fork_data.get("default_path", 0)),
			0,
			Callable(GameState, "HasFlag"),
			Callable(),
			randi(),
			pick
		)
	# Counter: each choice gates on its OWN counter (paths carry the effective cond_counter, already
	# resolved against the fork default in GameState.ParseFork), so it can't collapse to one scalar
	# like score/coins — ForkResolver reads each path's counter through this lookup instead.
	if metric == "counter":
		var counter_of: Callable = func(cn: String) -> int: return GameState.CounterValue(cn)
		return ForkResolver.conditional_path(
			fork_data.get("paths", []),
			metric,
			int(fork_data.get("default_path", 0)),
			0,
			Callable(InventoryService, "OwnsItem"),
			counter_of,
			randi(),
			pick
		)
	# score / coins resolve by threshold against one scalar — only the source of the value differs.
	var value: int
	match metric:
		"coins":
			value = CoinService.Balance
		_:
			value = ScoreService.LastRoundScore
	return ForkResolver.conditional_path(
		fork_data.get("paths", []),
		metric,
		int(fork_data.get("default_path", 0)),
		value,
		Callable(InventoryService, "OwnsItem"),
		Callable(),
		randi(),
		pick
	)


# Flavour text shown during a conditional fork's reveal, per metric.
func _conditional_caption(fork_data: Dictionary) -> String:
	match fork_data.get("cond_metric", "score"):
		"score":
			return "BY YOUR SCORE…"
		"coins":
			return "BY YOUR COINS…"
		"item":
			return "BY WHAT YOU CARRY…"
		"flag":
			return "BY WHERE YOU'VE BEEN…"
		"counter":
			var cn: String = str(fork_data.get("cond_counter", "")).strip_edges()
			return ("BY YOUR %s…" % cn.to_upper()) if cn != "" else "BY THE TALLY…"
	return "FATE DECIDES…"


func _on_fork_path_chosen(path_index: int) -> void:
	# Symmetric with the hide on open — the next node may be another gate, which the round transition
	# would not restore the HUD for. A Fog curse still wins.
	_hud_suppressed = false
	if not _curse_hud_hidden:
		_hud.visible = true
	_is_overlay_open = false
	_overlay_map_allowed = false
	GameState.ResolveFork(path_index)
	# A choice connected to nothing ends the run there, as a node with no way on does.
	if GameState.IsSequenceDone():
		_transition_to_end_screen()
		return
	await _transition_swap(
		func() -> void:
			_video.paused = false
			FunscriptPlayer.Resume()
			_load_current_item()
	)


func _load_current_round() -> void:
	# Progressive baking: this round's media may still be encoding, or may have failed for good.
	# Everything below assumes its files are on disk. Without an active baker (normal journeys,
	# kept runs) the answer is always READY and this block is an integer compare — no await, no
	# extra frame. Covers every route into a round: the first one, one after a shop / storyboard /
	# fork / checkpoint, and one after a skipped round.
	var bake_idx: int = GameState.RoundNumber - 1
	var bake_state: int = RandomizerBaker.round_state(bake_idx)
	if bake_state == RandomizerBaker.RoundState.PENDING:
		bake_state = await _wait_for_baked_round(bake_idx)
		if bake_state == RandomizerBaker.RoundState.PENDING:
			return  # session was cancelled while we waited — load nothing, the scene is going away
	if bake_state == RandomizerBaker.RoundState.FAILED:
		_skip_failed_round()
		return

	var round: Dictionary = GameState.CurrentRound().duplicate(true)
	if round.is_empty():
		push_error("GameLoop: GameState has no current round — returning to menu")
		_go_to_menu()
		return
	# A restarted round has just been given its start back, which is this same state: it is kept as it was.
	if _rolls_to_replay.is_empty():
		_take_the_round_start()
	_round_rolls = {}
	# Prewarm the Handy's HSP session now (script-agnostic /hsp/setup), so its round-trip overlaps the intro
	# card / mystery reveal / video load ahead — leaving only the anchored /hsp/play at the actual round
	# start. Handy WiFi only; fire-and-forget.
	if _handy_stroke_selected():
		HandyService.prewarm()
	# Migrate any legacy cursed/blessed round to the generic effect schema here, once,
	# so every downstream reader (label, enter mode, reveal card) sees generic fields.
	round.merge(JourneyData.normalize_effect_round(round), true)

	# Pool ("encounter") round: weighted-pick one entry NOW and fold its media + type onto this
	# round copy, so everything below (type flags, label, boss intro) sees the CHOSEN encounter's
	# type — a rolled boss telegraphs with its own intro card. The mystery reveal card is deferred
	# to _start_round_after_gates so it plays before that boss intro. Must run before the flags.
	_pending_encounter_card = false
	_pending_encounter_name = ""  # set by _resolve_pool_round for the drawn entry
	# Cleared per round, never carried: _resolve_pool_round narrows it to the drawn entry, and the
	# fallback below fills in the plain node id for every other kind of round.
	_boss_progress_id = ""
	if str(round.get("round_type", "normal")) == "pool":
		_resolve_pool_round(round)
		_pending_encounter_card = bool(round.get("show_encounter", true))

	var total: int = GameState.TotalRounds()
	var num: int = GameState.RoundNumber

	_progress.value = 0.0
	_paused = false
	_end_timer.paused = false
	_pause_btn.text = "⏸ PAUSE"
	_update_muffle()  # a new round never starts muffled (e.g. paused → next round)

	# A non-pool round's fight is the node's own; a pool round set this to the drawn entry above.
	if _boss_progress_id == "":
		_boss_progress_id = GameState.CurrentNodeId()
	# After the pool draw (the drawn entry's media is the round's now), before anything names an effect.
	_round_axis_context = _build_round_axis_context(round)
	# Item effects still running — used between rounds, or lasting from the last one — follow THIS round.
	InventoryService.ReexpressItemEffects()

	var rtype: String = round.get("round_type", "normal")
	_is_boss_round = rtype == "boss"
	_is_effect_round = rtype == "effect"
	# A pool round mid-mystery keeps a neutral "???" label until its card slides away, so the HUD
	# never flashes "BOSS" and spoils a rolled encounter; _start_round_after_gates reveals it.
	if _pending_encounter_card:
		_show_round_label(tr("ROUND  %d / %d  —  ???") % [num, total])
	else:
		_apply_round_label(round)

	# Checkpoints are their own node now (see _show_checkpoint_gate) — a round just starts.
	_start_round_after_gates(round)


# Starts a round once any checkpoint gate is cleared: a pool round plays its mystery reveal
# first (before any boss intro, so a rolled boss stays hidden until the card slides away),
# then boss rounds telegraph with their intro card (playback waits for BEGIN); everything
# else begins now.
func _start_round_after_gates(round: Dictionary) -> void:
	var enc_root: Control = null
	if _pending_encounter_card:
		_pending_encounter_card = false
		enc_root = await _show_encounter_card(_pending_encounter_name)
		_apply_round_label(round)  # reveal the real (possibly BOSS) label now the card is done
	# The intro card is a per-round toggle (BOSS_ROUND_DESIGN §7.1). Default ON, so every boss authored
	# before the switch existed still telegraphs exactly as it did; an author who opens cold into their
	# own authored telegraph turns it off.
	if _is_boss_round and bool(round.get("show_intro_card", true)) and not _is_boss_replay():
		# A rolled boss: fade the encounter card out, THEN telegraph with the boss intro card.
		if enc_root != null:
			await _fade_and_free_overlay(enc_root)
		_show_boss_intro(round)
	else:
		# Non-boss: keep the encounter card up over the video load, then fade it to reveal the round.
		_begin_round(round, enc_root)


# Sets the HUD round label from the round's resolved type. Split out so a pool round can defer
# it until after its mystery card (see _load_current_round / _start_round_after_gates).
func _apply_round_label(round: Dictionary) -> void:
	var total: int = GameState.TotalRounds()
	var num: int = GameState.RoundNumber
	if _is_boss_round:
		_show_round_label(
			(
				tr("⚔  BOSS  %d / %d  —  %s")
				% [num, total, (round.get("name", "") as String).to_upper()]
			)
		)
	else:
		var prefix: String = tr("ROUND")
		if _is_effect_round:
			var v: Dictionary = _effect_visuals(round)
			prefix = v["icon"] + "  " + tr(v["header"])
		_show_round_label(
			(
				tr("%s %d / %d  —  %s")
				% [prefix, num, total, (round.get("name", "") as String).to_upper()]
			)
		)


# Shows the round's label on the HUD bar: its number in the heading's letters, its name beside it and quieter.
# A label with no dash in it is shown whole.
func _show_round_label(text: String) -> void:
	var parts: PackedStringArray = text.split(ROUND_NAME_DASH, true, 1)
	_round_lbl.text = parts[0].strip_edges()
	_round_name_lbl.text = parts[1].strip_edges() if parts.size() > 1 else ""


# Loads the round's scripts + video and starts playback. For boss rounds this
# runs after the intro card's BEGIN; for normal rounds, immediately.
func _begin_round(round: Dictionary, cover: Control = null) -> void:
	# The round's own audio owns the space from here. PAUSED rather than stopped, so the journey's score
	# picks up mid-phrase at the next non-playable node instead of restarting its track every time a
	# round happens to sit between two scenes.
	SettingMusic.pause()
	_round_ended_guard = false  # a fresh round can end once again
	_win_hold_active = false
	_round_end_held_back = false
	_cancel_override()  # cut any override still playing from the previous round (cut-at-round-end)
	_clip_fade_started = false  # a fresh round can run its own tail-of-clip fade once again
	ScoreService.StartRound()
	# Clear any pause left by a pre-round gate (boss intro / checkpoint banner) —
	# _video.play() below doesn't reset the paused flag on its own.
	_video.paused = false

	# The round's effective length (a pool round already folded the chosen entry's media +
	# stats in during _load_current_round; everything else carries its own). Read at round end
	# for the play log.
	_active_round_length_ms = int(round.get("length_ms", 0))

	if bool(round.get("is_warmup", false)):
		_show_warmup_skip_button()

	var fs_path: String = _main_track_path(round)
	# The stroke meter reads these; cleared here so a round without a script can't show the last one's.
	_round_fs_path = ""
	_round_points = []
	if fs_path != "":
		FunscriptPlayer.LoadFunscript(fs_path)
		_round_fs_path = fs_path
		ScoreService.SetRoundActions(FunscriptPlayer.ActionCount)
		if _beat_bar != null:
			_beat_bar.set_beats(FunscriptPlayer.GetBeats())
	_update_round_timer(true)  # this round's full length, before the first frame ticks

	var channel_scripts: Dictionary = _round_channel_scripts(round, fs_path)
	var axis_scripts: Dictionary = channel_scripts["axis"]
	var estim_scripts: Dictionary = channel_scripts["estim"]

	# Load secondary axis scripts (serial + restim motion axes). Clear first so stale axes
	# from a prior round are never replayed.
	FunscriptPlayer.ClearAxisScripts()
	for axis: String in axis_scripts:
		var ax_path: String = axis_scripts[axis]
		if ax_path != "":
			FunscriptPlayer.LoadAxisScript(axis, ax_path)

	# Load vibrator-channel scripts (Buttplug vibrators only; ignored for linear
	# devices and serial output). Clear first so stale channels from a prior round
	# are never sent to the device.
	FunscriptPlayer.ClearVibScripts()
	var vib_scripts: Dictionary = round.get("vib_scripts", {})
	for ch_key: String in vib_scripts:
		var vib_path: String = vib_scripts[ch_key]
		if vib_path != "":
			var channel: int = 0 if ch_key == "vib1" else 1
			FunscriptPlayer.LoadVibScript(channel, vib_path)

	# Load restim (E-Stim Full) parameter scripts (restim output only; ignored when
	# restim isn't connected). Clear first so a prior round's params aren't replayed.
	FunscriptPlayer.ClearRestimScripts()
	for eax: String in estim_scripts:
		var estim_path: String = estim_scripts[eax]
		if estim_path != "":
			FunscriptPlayer.LoadRestimScript(eax, estim_path)

	# Boss / effect setup must run before _load_video → FunscriptPlayer.Play() so
	# the forced modifier is already active on the first dispatched stroke. Each
	# enter_*_mode populates _reveal_effects for the pre-round card.
	_reveal_effects = []
	# The authored encounter, if this round has one. Adopted before the video loads; the scheduler
	# builds itself once the stream length is known (see _tick_round_timeline).
	_load_round_timeline(round)
	if _is_boss_round:
		_enter_boss_mode(round)
	elif _is_effect_round:
		_enter_effect_mode(round)
	_rolls_to_replay = {}  # every roll of the round is made by now

	# Effect rounds get an animated intro card before playback starts (auto-advances; any
	# cleanse choice stays in-round) — whenever the author left it on, even with no effects
	# (a pure-visual round shows just the header). Normal/boss rounds never show it.
	var reveal_root: Control = null
	if _is_effect_round and bool(round.get("show_reveal", true)):
		reveal_root = await _show_reveal_card(round)

	# Prefer the explicit video_path (set by the scanner from VideoPath, or by
	# JourneyData._round_video); fall back to a folder-scan for pre-VideoPath
	# journeys that never recorded one.
	var video_path: String = round.get("video_path", "")
	if video_path == "":
		video_path = _find_video(round.get("folder", ""))
	_set_replacement_audio(str(round.get("replacement_audio", "")))
	_load_video(video_path)
	# _load_video returns at its first await — stream assigned, play() called, no frame consumed
	# yet. That is the one window in which a start-of-clip region can be skipped WITHOUT frame 0 ever
	# reaching the screen, so the landing is decided here rather than by the on-arrival gate.
	_settle_timeline_start()

	# The Handy (direct WiFi) plays the script itself — fire-and-forget the setup/synced-play chain. MUST run
	# AFTER _load_video (so the anchor reads THIS clip's position, not the previous round's stale one) and
	# after the boss/effect setup above (so forced modifiers are baked into the streamed script). The old
	# slow per-round handshake used to defer this by accident; now that ensure_ready is instant, the order is
	# explicit. Scoring + beat bar stay on FunscriptPlayer's clock regardless.
	#
	_round_script_path = fs_path
	_route_device_health()
	_handy_begin_round(fs_path)
	_autoblow_begin_round(fs_path)
	# "I came" appears only once playback has been started — a hold completed during the reveal card or the
	# clip load would stop a round that the rest of this function then starts.
	_show_finish_button()

	# The effect reveal card held over the (opaque) video load; now the round is playing, fade it out so
	# it reveals the round rather than hard-cutting from black.
	if reveal_root != null and is_instance_valid(reveal_root):
		_fade_and_free_overlay(reveal_root)
	# A pool encounter card (passed in as the cover) held over the same load — fade it out to reveal too.
	if cover != null and is_instance_valid(cover):
		_fade_and_free_overlay(cover)


# ---------------------------------------------------------------------------
# Progressive baking (randomizer runs)
#
# A randomizer run starts playing while RandomizerBaker is still encoding the
# rest of its clips. Overtaking the encoder is the rare edge case; when it
# happens the loop parks on a black frame until the round's media lands.
# ---------------------------------------------------------------------------


# Blocks until video round `index` is baked or has finally failed. Cuts hard to black with a
# plain line fed from RandomizerBaker.progress() and freezes video, funscript and Handy. No
# timeout — the player bails out over the existing menu route. Returns the resolved RoundState:
# READY or FAILED normally, PENDING when the session was cancelled mid-wait (abort signal, see
# the tail of this function).
func _wait_for_baked_round(index: int) -> int:
	# Hard cut instead of a fade: there is nothing left to fade out — the outgoing round is
	# already over (or never started), and its last frame must not sit under the wait line.
	# _transition is deliberately NOT touched here (neither modulate nor mouse_filter): its layer
	# is 100, i.e. ABOVE both the wait image and the exit-hold card, and on the _ready path nobody
	# would ever fade it back out. The black comes from this function's own ColorRect; black
	# continuity for a following swap is set by _on_round_ended after the wait returns.
	_node_transition.silence_clip()
	_hud.modulate.a = 0.0
	# Freeze the outputs and mute the gameplay hotkeys exactly like a pre-round gate does
	# (boss intro / checkpoint banner); _bake_waiting reopens the Esc exit alone.
	_halt_playback_for_gate()
	_handy_pause()
	_autoblow_pause()
	_is_overlay_open = true
	_bake_waiting = true

	# Own layer: the wait can happen INSIDE a swap_action, where _transition fades out from under
	# us. Layer 3 sits above the map (2) and below the exit-hold card (4), which has to stay
	# visible while the player holds Esc. The click blocker sits on this ColorRect — it dies
	# with the layer, unlike a mouse_filter left behind on _transition.
	var layer: CanvasLayer = CanvasLayer.new()
	layer.layer = 3
	add_child(layer)
	var backdrop: ColorRect = ColorRect.new()
	backdrop.color = Color(0, 0, 0, 1)
	backdrop.set_anchors_preset(Control.PRESET_FULL_RECT)
	backdrop.mouse_filter = Control.MOUSE_FILTER_STOP
	layer.add_child(backdrop)
	var card: Dictionary = _build_bake_card(layer)

	# Polled rather than wired to round_ready/progress_changed: no connect/disconnect pair on an
	# autoload signal that would have to survive a scene change mid-wait — this coroutine simply
	# dies with the node. One dictionary read per frame, in a state that normally never happens.
	while (
		is_inside_tree()
		and RandomizerBaker.round_state(index) == RandomizerBaker.RoundState.PENDING
	):
		_update_bake_card(card)
		await get_tree().process_frame

	_bake_waiting = false
	_is_overlay_open = false
	# Undo the hard cut ourselves. _transition_swap's own restore hangs off `if _video.is_playing()`
	# and does not run on the _ready path, nor mid-swap after a skip chain — without these three
	# lines the following round would play black and silent. On the round→round path they are safe:
	# the swap that follows resets volume/modulate and fades them in anyway.
	_node_transition.restore_clip()
	_hud.modulate.a = 1.0
	layer.queue_free()
	# Deliberately no Resume / _handy_resume / unpause here: both continuations rebuild that state
	# themselves — _begin_round clears the pause and reloads scripts + video, the skip path
	# re-dispatches through _load_current_item. Same shape as the boss intro's BEGIN handler.

	# The loop also ends when the session was cancelled mid-wait (Esc-hold → _go_to_menu →
	# session_ended), after which round_state() reports READY for every index and we would happily
	# start the next round under the running scene change. PENDING is the abort signal — a regular
	# wait never returns it, and both call sites bail out on it.
	if not RandomizerBaker.active():
		return RandomizerBaker.RoundState.PENDING
	return RandomizerBaker.round_state(index)


# The wait card: a framed panel with the round counter, the clip name, a live encode bar and an
# ETA. In the normal case it is never seen, but when the player overtakes the baker it turns the
# dead black frame into something that tells them how long the wait is. Returns the labels/bar the
# poll loop refreshes each frame. Deliberately NO beat-reactive motion — just a plain progress read.
func _build_bake_card(parent: Node) -> Dictionary:
	var center: CenterContainer = CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(center)

	var panel: PanelContainer = PanelContainer.new()
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var panel_style: StyleBoxFlat = StyleBoxFlat.new()
	panel_style.bg_color = UITheme.PANEL_BG_DEEP
	panel_style.border_color = UITheme.PURPLE_MID
	panel_style.set_border_width_all(1)
	panel_style.set_corner_radius_all(6)
	panel_style.set_content_margin_all(26)
	panel.add_theme_stylebox_override("panel", panel_style)
	center.add_child(panel)

	var vbox: VBoxContainer = VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 12)
	vbox.custom_minimum_size = Vector2(380, 0)
	panel.add_child(vbox)

	var title: Label = Label.new()
	title.text = "PREPARING NEXT ROUND"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	UITheme.style_label(title, UITheme.PURPLE_BRIGHT, 20, true)
	vbox.add_child(title)

	var round_lbl: Label = Label.new()
	round_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	UITheme.style_label(round_lbl, UITheme.WHITE_SOFT, 15, false)
	vbox.add_child(round_lbl)

	var name_lbl: Label = Label.new()
	name_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	name_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	name_lbl.custom_minimum_size = Vector2(380, 0)
	UITheme.style_label(name_lbl, UITheme.DARK_TEXT, 13, false)
	vbox.add_child(name_lbl)

	var bar: ProgressBar = ProgressBar.new()
	bar.min_value = 0.0
	bar.max_value = 100.0
	bar.show_percentage = false
	bar.custom_minimum_size = Vector2(380, 14)
	var bar_bg: StyleBoxFlat = StyleBoxFlat.new()
	bar_bg.bg_color = UITheme.CARD_BG_DIM
	bar_bg.border_color = UITheme.PURPLE_DARK
	bar_bg.set_border_width_all(1)
	bar_bg.set_corner_radius_all(4)
	var bar_fill: StyleBoxFlat = StyleBoxFlat.new()
	bar_fill.bg_color = UITheme.PURPLE_BRIGHT
	bar_fill.set_corner_radius_all(4)
	bar.add_theme_stylebox_override("background", bar_bg)
	bar.add_theme_stylebox_override("fill", bar_fill)
	vbox.add_child(bar)

	var eta_lbl: Label = Label.new()
	eta_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	UITheme.style_label(eta_lbl, UITheme.CYAN, 14, false)
	vbox.add_child(eta_lbl)

	return {"round": round_lbl, "name": name_lbl, "bar": bar, "eta": eta_lbl}


# One frame's refresh of the wait card from RandomizerBaker.progress().
func _update_bake_card(refs: Dictionary) -> void:
	var p: Dictionary = RandomizerBaker.progress()
	var total: int = int(p.get("total", 0))
	var done: int = int(p.get("done", 0))
	(refs["round"] as Label).text = (
		("Round %d of %d" % [done, total]) if total > 0 else "Almost there…"
	)
	(refs["name"] as Label).text = str(p.get("name", ""))
	var frac: float = clampf(float(p.get("clip_frac", 0.0)), 0.0, 1.0)
	(refs["bar"] as ProgressBar).value = frac * 100.0
	(refs["eta"] as Label).text = _bake_eta_text(float(p.get("eta_s", 0.0)), frac)


# ETA line. Before ffmpeg reports its first out_time the figure is unreliable, so say so rather
# than show a wild number; once it is moving, round up to whole seconds and tack on the percentage.
func _bake_eta_text(eta_s: float, frac: float) -> String:
	if eta_s <= 0.0 or frac <= 0.0:
		return "Estimating time remaining…"
	var secs: int = int(ceil(eta_s))
	var pct: int = int(round(frac * 100.0))
	if secs >= 60:
		return "~%dm %02ds remaining · %d%%" % [secs / 60, secs % 60, pct]
	return "~%ds remaining · %d%%" % [secs, pct]


# Skips a round whose media could not be baked: on to the next node, without comment. Same shape
# as the loop_start / loop_end passthrough in _load_current_item.
func _skip_failed_round() -> void:
	if GameState.IsLastRound():
		_transition_to_end_screen()
		return
	GameState.Advance()
	if GameState.IsSequenceDone():
		_transition_to_end_screen()
		return
	_load_current_item()


# ---------------------------------------------------------------------------
# Checkpoint rounds
# ---------------------------------------------------------------------------


# CHECKPOINT REACHED banner shown at the start of any round the author marked
# as a checkpoint. Two buttons: Save & Quit (writes a save + returns to
# catalogue) or Continue (dismisses the banner and starts the round normally).
# Pattern mirrors _show_boss_intro since both gate round start on user input.
# The checkpoint node's gate: a Save & Quit / Continue banner reached BETWEEN rounds (its own node now,
# not a round flag). Continue advances to the next item; Save & Quit exits. The save itself is already
# written by _arm_checkpoint_save on arrival, so the button is about LEAVING, not about saving — a
# player who closes the window instead keeps the same resume point. Dispatched from _load_current_item.
func _show_checkpoint_gate() -> void:
	var data: Dictionary = GameState.CurrentItem().get("data", {})
	_apply_scene_music(data)
	_is_overlay_open = true  # suppress gameplay hotkeys while the banner is up
	_halt_playback_for_gate()  # freeze any leftover playback so the score can't tick

	var parts: Dictionary = UITheme.build_centered_modal(
		"◆  CHECKPOINT REACHED  ◆", UITheme.AMBER, Vector2i(620, 320), 1.0  # opaque — sits over the video
	)
	var modal: Control = parts["modal"]
	# Behind the modal's own dim, which attach drops to a scrim when there is art worth seeing.
	var backdrop: JourneyImage = SettingBackdrop.attach(modal, modal.get_child(0), data)
	var vbox: VBoxContainer = parts["vbox"]
	vbox.add_theme_constant_override("separation", 18)
	vbox.alignment = BoxContainer.ALIGNMENT_CENTER  # the card is taller than its few lines
	# The style of the checkpoint's place, else the journey's.
	var style: JourneyStyle = StyleInEffect.for_screen(_styled_for(data))
	CheckpointStyle.dress_card(vbox.get_parent() as Control, parts["title"], style)

	# Optional author label. Omitted from the card when blank rather than showing an empty line.
	var label: String = str(data.get("name", "")).strip_edges()
	if label != "":
		var subtitle: Label = Label.new()
		subtitle.text = label.to_upper()
		UITheme.style_label(subtitle, UITheme.WHITE_SOFT, 14, true)
		subtitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		StylePanel.reletter(subtitle, style.text, style)
		StyleFiles.give_story_font(subtitle, style)
		vbox.add_child(subtitle)

	var hint: Label = Label.new()
	hint.text = "Your progress is saved here. Leave whenever you like and you'll come back to this point — or quit now and put it down properly."
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	UITheme.style_label(hint, UITheme.PURPLE_TEXT, 12, false)
	StylePanel.reletter(hint, style.text_dim, style)
	vbox.add_child(hint)

	var btn_row: HBoxContainer = HBoxContainer.new()
	btn_row.alignment = BoxContainer.ALIGNMENT_CENTER
	btn_row.add_theme_constant_override("separation", 16)
	vbox.add_child(btn_row)

	var take_save: Callable = func() -> void:
		modal.queue_free()
		_is_overlay_open = false
		_on_save_and_quit()
	var take_continue: Callable = func() -> void:
		modal.queue_free()
		_is_overlay_open = false
		_advance_from_checkpoint()

	var save_btn: Button = Button.new()
	save_btn.text = "💾  SAVE & QUIT"
	save_btn.custom_minimum_size = Vector2(200, 0)
	StylePanel.style_button(save_btn, style.apps_own_or(UITheme.AMBER, style.second), style)
	save_btn.pressed.connect(take_save)
	btn_row.add_child(save_btn)

	var continue_btn: Button = Button.new()
	continue_btn.text = "▶  CONTINUE"
	continue_btn.custom_minimum_size = Vector2(160, 0)
	StylePanel.style_button(
		continue_btn, style.apps_own_or(UITheme.PURPLE_BRIGHT, style.accent), style
	)
	continue_btn.pressed.connect(take_continue)
	btn_row.add_child(continue_btn)
	# In the app's own look going on is the one solid button, and leaving is the outline beside it.
	if style.is_apps_own:
		UITheme.style_button(save_btn, UITheme.PURPLE_BRIGHT)
		UITheme.style_button_primary(continue_btn)

	add_child(modal)

	# An arranged checkpoint hides the card entirely and puts its two choices on the picture instead.
	# Only the ELEMENTS the author actually placed move; anything left unplaced keeps the card, which is
	# why the card is built first and hidden after rather than skipped.
	_apply_checkpoint_layout(data, modal, backdrop, take_save, take_continue, style)


# ── The journey's style on the round's cards and the finish button ───────────


# Dresses a card shown over the video (a mystery round's reveal, an encounter, a boss's intro): `plain`, the
# app's own box for it, or under a style the style's panel with the room `plain` has. `keeps_its_edge` is for an
# edge whose colour means something: the boss's red. The card's words take their colours from the style as they
# are added.
func _dress_round_card(panel: PanelContainer, plain: StyleBoxFlat, keeps_its_edge: bool) -> void:
	var look: JourneyStyle = _journey_look()
	StylePanel.dress(panel, HudStyle.card_box(plain, look, keeps_its_edge), look)


# Styles the finish button, docked on the HUD bar or floating over the video. Under a journey's style it takes the
# style's surface and corners and keeps its own rose for its edge and its words, so a player still knows it on
# sight (the owner's choice).
func _style_finish_button(button: Button, on_the_hud_bar: bool) -> void:
	var look: JourneyStyle = _journey_look()
	if on_the_hud_bar:
		HudStyle.style_bar_button(button, UITheme.AFTERCARE_EDGE, look, UITheme.AFTERCARE_EDGE)
		_centre_bar_button_letters(button)
	else:
		HudStyle.style_card_button(button, UITheme.AFTERCARE_EDGE, look)


# The stored style of the node with `node_data`, for its screen to draw in: its place's look, else the journey's.
# Remembered as the style at this node, which is what the cover between nodes is coloured by.
func _styled_for(node_data: Dictionary) -> Dictionary:
	_node_data_at_this_node = node_data
	_style_at_this_node = StyleInEffect.in_effect_at(node_data)
	return _style_at_this_node


# Dresses the cover between nodes for the style at the node the journey is on: its colour and its kind of
# transition, and with the kind whether the clip's picture fades under the cover or stays lit (NodeTransition).
func _colour_the_cover() -> void:
	_node_transition.dress(StyleInEffect.for_screen(_style_at_this_node))


# The player may have turned JOURNEY STYLES on or off in Options. Everything that isn't opened fresh at each node
# follows at once, and so does the cover between nodes, where they used to wait for the next node and leave the
# rest of this one half in each look. A storyboard, fork or shop already open keeps the look it was built in.
func _follow_the_players_style_choice() -> void:
	_style_at_this_node = StyleInEffect.in_effect_at(_node_data_at_this_node)
	_restyle_the_shared_display_if_its_style_changed()


# Restyles the HUD bar, the sounds, the beat bar and the map when the style in effect is no longer the one they
# were last styled for: the player has changed their mind about journey styles.
func _restyle_the_shared_display_if_its_style_changed() -> void:
	var style_now: int = StyleInEffect.in_effect().hash()
	if style_now == _shared_display_styled_for:
		return
	_shared_display_styled_for = style_now
	_use_journey_sounds()
	_apply_theme()
	if _timer_lbl != null:
		_timer_lbl.add_theme_color_override("font_color", _hud_text_colour())
		HudStyle.letter_bar_figure(_timer_lbl, _journey_look())
		ButtonLetters.centre_label(_timer_lbl)
	_refresh_coin_label(true)
	if is_instance_valid(_beat_bar):
		_beat_bar.journey_look = _journey_look()
		_beat_bar.queue_redraw()
	_rebuild_map()


# Builds the map again in the style now in effect. The map is built once and kept, so a change of style has to
# replace it; what it shows (the fog, the marker) is set each time it is opened, so nothing is lost.
func _rebuild_map() -> void:
	if _map_layer == null:
		return
	if _map_open:
		_close_map_viewer()
	_map_layer.queue_free()
	_map_layer = null
	_map_view = null
	_map_overlay = null
	_map_close_btn = null
	if is_instance_valid(_hud_map_btn):
		_hud_map_btn.queue_free()
	_hud_map_btn = null
	_build_map()


# Has the app play the journey's own recordings in place of its sounds, where its style brings any.
func _use_journey_sounds() -> void:
	var look: JourneyStyle = _journey_look()
	UISound.use_journey_sounds(look.own_sound_paths, look.own_sound_levels)


# The style the round's own display is drawn in (HudStyle): the journey's, or the app's own where it brings no
# look. Asked each time rather than kept: a player can turn journey styles off in the options mid-journey, and
# that applies from the next thing drawn. A node's own screen asks StyleInEffect.for_screen_at with that node's
# data instead, never the node the journey happens to be on, which can be the one before.
func _journey_look() -> JourneyStyle:
	return StyleInEffect.for_shared_display()


# A colour that means something, for words on the HUD bar: itself, made readable on a styled bar.
func _meaning_on_hud_bar(colour: Color) -> Color:
	return HudStyle.on_bar(colour, _journey_look())


# The same for a plate over the video: a chip, a toast, a pop.
func _meaning_on_plate(colour: Color) -> Color:
	return HudStyle.on_plate(colour, _journey_look())


# Places a checkpoint's actions onto its backdrop, when the author arranged them. Neither is optional:
# an arranged checkpoint hides its card, and a player who could save but not continue would be stuck.
func _apply_checkpoint_layout(
	data: Dictionary,
	modal: Control,
	backdrop: JourneyImage,
	take_save: Callable,
	take_continue: Callable,
	style: JourneyStyle
) -> void:
	var label: String = str(data.get("name", "")).strip_edges()
	var elements: Array = [
		# The author's caption, when they wrote one and gave it a spot. No `run`: it is something to
		# read, not something to press.
		{
			"key": "name",
			"label": label.to_upper(),
			"optional": true,
			"run": null,
		},
		{
			"key": "save",
			"label": "💾  SAVE & QUIT",
			"accent": UITheme.AMBER,
			"run": take_save,
		},
		{
			"key": "continue",
			"label": "▶  CONTINUE",
			"accent": UITheme.PURPLE_BRIGHT,
			"run": take_continue,
		},
	]
	if label == "":
		elements.remove_at(0)  # nothing written, so nothing to place
	if not NodeLayout.apply(backdrop, data, elements, style).is_empty():
		NodeLayout.hide_card(modal)


# Writes the resume point the moment a checkpoint is REACHED, rather than only when the player chooses
# SAVE & QUIT. The word already promises this: losing a run because the window was closed instead of a
# particular button being pressed is a surprise, not a design.
#
# Called on a RESUME arrival too, not just a fresh pass. Resuming consumes the save, so without this the
# player who returned to a checkpoint and quit again would land back at the start — a worse trap than the
# one this removes, because by then they have learned to trust it. Every pass re-arms.
#
# SAVE & QUIT keeps its button: writing the save and leaving deliberately are still different things.
func _arm_checkpoint_save() -> void:
	if _test_mode:
		return  # a preview must never write a run-save (see _write_journey_save)
	if not _write_journey_save():
		push_warning("GameLoop: checkpoint reached but the save could not be written")


# Continue past a checkpoint node → advance to the next item (mirrors _on_shop_closed: a
# content-less node that just moves the sequence forward).
func _advance_from_checkpoint() -> void:
	GameState.ApplyCurrentNodeCounters()  # a checkpoint's own set_counters (rare, but authoring allows it)
	GameState.Advance()
	if GameState.IsSequenceDone():
		_transition_to_end_screen()
		return
	await _transition_swap(func() -> void: _load_current_item())


# ---------------------------------------------------------------------------
# Boss rounds
# ---------------------------------------------------------------------------


# Freezes playback while a pre-round modal (boss intro / checkpoint banner) is up.
# A round reached after a shop/storyboard/fork resumes the prior video+funscript
# before loading the next item; for a gated round that real start is deferred to
# BEGIN/Continue, so without this the leftover playback would keep dispatching
# strokes and tick the score up behind the modal. _begin_round restarts cleanly.
func _halt_playback_for_gate() -> void:
	_video.paused = true
	FunscriptPlayer.Pause()


# Telegraphed intro card. The round's scripts/video do not load and playback
# does not start until the player clicks BEGIN.
# Fades a full-screen intro-card overlay out (over the round video now playing beneath it) and frees it —
# the smooth exit once the round has started under the card, instead of a hard cut from black. Non-blocking.
func _fade_and_free_overlay(node: Control, dur: float = 0.4) -> void:
	if not is_instance_valid(node):
		return
	node.mouse_filter = Control.MOUSE_FILTER_IGNORE  # don't eat input while it fades
	var t: Tween = create_tween()
	t.tween_property(node, "modulate:a", 0.0, dur)
	await t.finished
	if is_instance_valid(node):
		node.queue_free()


# True when this load is a repeat pass at a boss the player has already fought. Read straight from the
# counter rather than from _boss_attempt, which is not populated until _load_round_timeline runs inside
# _begin_round — long after the intro card has been shown or skipped. The counter holds the attempt that
# just ended, so anything above zero means this is not the first arrival.
func _is_boss_replay() -> bool:
	# Keyed like the rest of this fight's progress — for a pool round that is the drawn entry, so a
	# second opponent at the same node still gets her own intro card.
	return GameState.CounterValue(RoundTimeline.attempt_counter_key(_boss_progress_id)) > 0


func _show_boss_intro(round: Dictionary) -> void:
	_is_overlay_open = true  # suppress gameplay hotkeys while the card is up
	_halt_playback_for_gate()  # don't let leftover playback tick the score behind the card

	var overlay: Control = Control.new()
	overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(overlay)

	var backdrop: ColorRect = ColorRect.new()
	backdrop.color = Color(0, 0, 0, 1.0)  # opaque — don't bleed the previous round's frozen frame
	backdrop.set_anchors_preset(Control.PRESET_FULL_RECT)
	overlay.add_child(backdrop)

	var center: CenterContainer = CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	overlay.add_child(center)

	var panel: PanelContainer = PanelContainer.new()
	var ps: StyleBoxFlat = UITheme.panel_box(UITheme.DANGER)
	ps.set_border_width_all(BOSS_CARD_EDGE_WIDTH)
	ps.content_margin_left = 48
	ps.content_margin_right = 48
	ps.content_margin_top = 36
	ps.content_margin_bottom = 36
	_dress_round_card(panel, ps, true)
	center.add_child(panel)
	var card_look: JourneyStyle = _journey_look()

	var col: VBoxContainer = VBoxContainer.new()
	col.add_theme_constant_override("separation", 16)
	col.custom_minimum_size = Vector2(440, 0)  # bounds scaled text so it wraps, not overflows
	panel.add_child(col)

	var banner: Label = Label.new()
	banner.text = "⚔   B O S S   R O U N D   ⚔"
	banner.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	banner.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	HudStyle.make_heading(banner, card_look.meaning_words(UITheme.DANGER), card_look)
	banner.add_theme_font_size_override("font_size", UITheme.story_font_size(28))
	col.add_child(banner)

	var boss_image: String = round.get("boss_image", "")
	if boss_image != "":
		# May be a still or a baked animation (JourneyImage decides from the path); same
		# expand/stretch either way, so an animated boss portrait frames exactly like a still one.
		var img_ctl: JourneyImage = JourneyImage.new()
		img_ctl.custom_minimum_size = Vector2(380, 240)
		col.add_child(img_ctl)
		var boss_fit: int = JourneyImage.stretch_for_fit(
			str(round.get("image_fit", "")), TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		)
		if not img_ctl.show_path(boss_image, TextureRect.EXPAND_IGNORE_SIZE, boss_fit):
			img_ctl.queue_free()  # nothing to show — don't leave a 380x240 hole in the card

	var name_lbl: Label = Label.new()
	name_lbl.text = (round.get("name", "") as String).to_upper()
	name_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	name_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	HudStyle.make_heading(name_lbl, card_look.text, card_look)
	name_lbl.add_theme_font_size_override("font_size", UITheme.story_font_size(22))
	col.add_child(name_lbl)

	var tagline: String = round.get("boss_tagline", "")
	if tagline.strip_edges() != "":
		var tag_lbl: Label = Label.new()
		tag_lbl.text = tagline
		tag_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		tag_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		tag_lbl.custom_minimum_size = Vector2(440, 0)
		tag_lbl.add_theme_color_override(
			"font_color", card_look.accent_words(UITheme.PURPLE_BRIGHT)
		)
		tag_lbl.add_theme_font_size_override("font_size", UITheme.story_font_size(14))
		col.add_child(tag_lbl)

	# Name the gameplay effects the boss carries so the player isn't blindsided — the boss
	# equivalent of the effect round's reveal card, folded onto the intro. Each coloured by
	# valence (the colour mode's ok / error) and signed ✦ boon / ☠ hindrance, so it never rests on
	# colour alone. Empty for a boss with only raw modifiers. Resolved
	# fresh here because the card is built before _enter_boss_mode applies them.
	var boss_fx: Array = _resolve_gameplay_effects(
		round, JourneyData.catalog_subset(JourneyData.gameplay_effects(), round.get("effects", []))
	)
	for fx: Dictionary in boss_fx:
		var fx_lbl: Label = Label.new()
		var benefit: bool = JourneyData.effect_is_benefit(str(fx.get("_ref", fx.get("name", ""))))
		fx_lbl.text = _effect_sign(benefit) + tr((fx.get("name", "") as String).to_upper())
		fx_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		fx_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		fx_lbl.add_theme_color_override(
			"font_color",
			card_look.meaning_words(UITheme.SUCCESS if benefit else UITheme.ERROR_SOFT)
		)
		fx_lbl.add_theme_font_size_override("font_size", UITheme.story_font_size(14))
		col.add_child(fx_lbl)

	# Only the rules that hold for THIS round. Read from the round's data, not _items_allowed_here(): the
	# card is up before _begin_round loads the timeline, so _timeline_data still belongs to the last round.
	var forced_count: int = (
		(round.get("boss_modifiers", []) as Array).size()
		+ boss_fx.size()
		+ JourneyData.catalog_subset(JourneyData.SENSORY_CATALOG, round.get("sensory", [])).size()
	)
	var rule_parts: Array[String] = RoundTimeline.intro_rule_parts(
		RoundTimeline.items_allowed_in(round.get("timeline", {})), forced_count
	)
	if not rule_parts.is_empty():
		var rules_lbl: Label = Label.new()
		rules_lbl.text = "  ·  ".join(PackedStringArray(rule_parts))
		rules_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		rules_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		rules_lbl.add_theme_color_override("font_color", card_look.quiet_words(UITheme.TEXT_HINT))
		rules_lbl.add_theme_font_size_override("font_size", UITheme.story_font_size(11))
		col.add_child(rules_lbl)

	# A fight that can be won or lost says how, so the player knows what the bar is for before BEGIN.
	var goal_line: String = RoundTimeline.intro_goal_line(round.get("timeline", {}))
	if goal_line != "":
		var goal_lbl: Label = Label.new()
		goal_lbl.text = goal_line
		goal_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		goal_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		goal_lbl.add_theme_color_override("font_color", card_look.text)
		goal_lbl.add_theme_font_size_override("font_size", UITheme.story_font_size(13))
		col.add_child(goal_lbl)

	var begin_btn: Button = Button.new()
	begin_btn.text = "⚔  BEGIN"
	begin_btn.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	HudStyle.style_card_button(begin_btn, UITheme.DANGER, card_look, 32, 14)
	col.add_child(begin_btn)
	begin_btn.pressed.connect(
		func() -> void:
			_is_overlay_open = false
			_begin_round(round)  # loads + plays the round's video under the card
			_fade_and_free_overlay(overlay)  # then fade the black card out, revealing it
	)


# Clean slate, forced modifiers, item lockout, red frame on.
func _enter_boss_mode(round: Dictionary) -> void:
	# Clean slate — drop any effects the player activated before the boss. Clear this round's sensory
	# list first so the ActiveEffectsChanged from ClearActiveEffects reconciles against an empty set.
	_round_sensory.clear()
	InventoryService.ClearActiveEffects()

	# Inject the designer's forced modifiers as boss effects.
	var boss_effects: Array = []
	for mod: Dictionary in JourneyData.express_effects(
		round.get("boss_modifiers", []), _round_axis_context
	):
		boss_effects.append(_make_boss_effect(mod))
	if not boss_effects.is_empty():
		InventoryService.AddBossEffects(boss_effects)

	# Forced gameplay effects (hindrances/boons) — a boss can carry the full effect catalog on
	# top of its raw stroke modifiers. All ticked effects apply: forced, no roll, no cleanse.
	_apply_gameplay_effects(
		round, JourneyData.catalog_subset(JourneyData.gameplay_effects(), round.get("effects", []))
	)

	# Optional non-gameplay (visual/audio) modifiers, explicitly authored — same hex
	# pipeline as a cursed round, but forced (no cleanse). Each surfaces as a red
	# HUD chip and is torn down by _clear_curse_hexes at round end (_exit_boss_mode).
	for roll: Dictionary in JourneyData.catalog_subset(
		JourneyData.SENSORY_CATALOG, round.get("sensory", [])
	):
		var hx: Dictionary = _make_boss_effect(roll)
		hx["name"] = roll.get("name", hx["name"])
		InventoryService.AddBossEffects([hx])
		_apply_hex(roll, SensoryFX.intensity_for(round, roll), SensoryFX.rate_for(round, roll))

	_reconcile_sensory()  # apply the round's collected sensory (plus any surviving item sensory)
	_reconcile_hud_hide()  # round Fog (or a surviving item Fog) → HUD hidden

	# Items are the player's own move. An authored encounter lets them keep it (see
	# _items_allowed_here); a legacy boss round, or one whose author sealed the room, does not.
	_items_allowed = _items_allowed_here()
	if not _items_allowed:
		if is_instance_valid(_inventory_panel):
			_inventory_panel.close()
	_inv_btn.disabled = not _items_allowed

	# The vignette is the other half of the chrome toggle: an author building their own atmosphere out of
	# cast and FX events wants a clean canvas, not a red border over it.
	if _boss_frame != null and bool(round.get("show_boss_frame", true)):
		_boss_frame.visible = true
		_boss_frame.modulate.a = 0.5


# Applies this round's effect(s) as boss effects — author-selected/fixed, or rolled
# from the merged pool. Unlike a boss round, items stay usable so the player can
# counter (or, when the round is resolvable, cleanse) them. Hindrances and boons mix
# freely; each effect's valence (its source catalog) colours its chip / card line.
func _enter_effect_mode(round: Dictionary) -> void:
	_effect_resolvable = bool(round.get("resolvable", false))
	_effect_cleanse_cost = int(round.get("cleanse_cost", CLEANSE_COST_DEFAULT))
	_round_sensory.clear()  # rebuilt below via _apply_hex; item sensory (if any) is folded in on reconcile

	var selected: Array = round.get("effects", [])
	var random_mode: bool = bool(round.get("effect_random", true))
	var sensory_in_pool: bool = bool(round.get("sensory_in_pool", false))

	# GAMEPLAY effects (hindrances + boons) come only from the author's ticked list. NONE
	# ticked = no gameplay effect — the round is then a pure visual (intro card + optional
	# border). Random rolls one from the ticked set; fixed applies them all.
	var to_apply: Array = []
	if not selected.is_empty():
		if random_mode:
			var pool: Array = JourneyData.catalog_subset(JourneyData.gameplay_effects(), selected)
			if sensory_in_pool:
				pool = pool + JourneyData.SENSORY_CATALOG
			to_apply = _rolled_effects(pool)
		else:
			to_apply = JourneyData.catalog_subset(JourneyData.gameplay_effects(), selected)

	# Ticked non-gameplay (sensory) modifiers always apply (deduped against the roll).
	for s: Dictionary in JourneyData.catalog_subset(
		JourneyData.SENSORY_CATALOG, round.get("sensory", [])
	):
		if s not in to_apply:
			to_apply.append(s)

	to_apply = _apply_gameplay_effects(round, to_apply)
	_reconcile_sensory()  # apply the round's collected sensory alongside any active item sensory
	_reconcile_hud_hide()  # round Fog (or a surviving item Fog) → HUD hidden

	# Optional coloured border (author-toggled); the resolvable cleanse layer when enabled.
	var v: Dictionary = _effect_visuals(round)
	_show_effect_overlay(v["frame"], bool(round.get("show_border", false)), str(v["icon"]))
	if _effect_resolvable:
		_effect_resolved = false
		_show_cleanse_button()
	_reveal_effects = _build_reveal_effects(to_apply)


# Resolves a round's ticked catalog entries against its per-effect overrides (tuned magnitude +
# custom name/flavor) — pure, no side effects. `_ref` is preserved so valence survives a rename;
# sensory entries pass through unchanged. The boss card resolves for DISPLAY before the round's
# effects are applied, so resolution is split out from application.
func _resolve_gameplay_effects(round: Dictionary, entries: Array) -> Array:
	var overrides: Dictionary = round.get("effect_overrides", {})
	var resolved: Array = []
	for e: Dictionary in entries:
		var r: Dictionary = JourneyData.resolved_effect(str(e.get("name", "")), overrides)
		if not r.is_empty():
			resolved.append(r)
	# As the player will get them: an axis curse they can't feel this round becomes its stroke twin —
	# on the card that names it as well as on the device.
	return JourneyData.express_effects(resolved, _round_axis_context)


# Applies already-resolved effects as boss effects: into the shared effect pipeline, chip
# coloured by valence, then its GameLoop-side behaviour. Shared by boss and effect rounds — a
# boss now surfaces gameplay effects exactly as an effect round does.
func _apply_gameplay_effects(round: Dictionary, entries: Array) -> Array:
	var resolved: Array = _resolve_gameplay_effects(round, entries)
	for roll: Dictionary in resolved:
		var fx: Dictionary = _make_boss_effect(roll)
		fx["name"] = roll.get("name", fx["name"])
		if JourneyData.effect_is_benefit(str(roll.get("_ref", roll.get("name", "")))):
			fx["benefit"] = true  # green chip; hindrances/sensory stay red
		InventoryService.AddBossEffects([fx])
		_apply_effect(roll, round)
	return resolved


# Dispatches an effect to its GameLoop-side behaviour. Stroke/economy modifiers
# (scale/clamp/reverse/block/score_multiplier/coin_jackpot/coin_penalty) are already
# live via the boss-effect pipeline and need nothing here; the boon behaviours
# (gift/interest/lingering) run in _apply_boon, everything else through _apply_hex
# (sensory + hud_hide/no_pause/toll). Both no-op on kinds they don't own.
func _apply_effect(roll: Dictionary, round: Dictionary) -> void:
	if String(roll.get("kind", "")) in ["gift", "interest", "lingering"]:
		_apply_boon(roll, round)
	else:
		_apply_hex(roll, SensoryFX.intensity_for(round, roll), SensoryFX.rate_for(round, roll))


# GameLoop-side boon behaviours (the ones not handled by an existing effect kind).
func _apply_boon(roll: Dictionary, round: Dictionary) -> void:
	match String(roll.get("kind", "")):
		"gift":
			_grant_item(str(round.get("gift_item", "")))
		"interest":
			_grant_coins(roundi(CoinService.Balance * float(roll.get("pct", INTEREST_PCT))))
		"lingering":
			_effect_lingering = true
			InventoryService.SetPaused(true)  # freeze the effect clock for the round


# Resolves the framing (icon, header, accent, border colour) for an effect round
# straight from its author-set fields. Colours are concrete (baked in at save / migration).
func _effect_visuals(round: Dictionary) -> Dictionary:
	return {
		"icon": _nonblank_str(str(round.get("card_icon", "")), "✦"),
		"header": _nonblank_str(str(round.get("card_header", "")), "EFFECT"),
		"accent":
		UITheme.effect_colour(
			_hex_color(round.get("card_accent", ""), JourneyData.EFFECT_COLOR_NEUTRAL)
		),
		"frame":
		UITheme.effect_colour(
			_hex_color(round.get("frame_color", ""), JourneyData.EFFECT_COLOR_NEUTRAL)
		),
	}


# The sign before an effect's name in the boss intro and the reveal card: ✦ a boon, ☠ a hindrance.
func _effect_sign(benefit: bool) -> String:
	return "✦  " if benefit else "☠  "


# Parses an "#rrggbb" string to a Color, falling back to `fallback_hex` when blank/invalid.
func _hex_color(value: Variant, fallback_hex: String) -> Color:
	var s: String = str(value)
	if s != "" and Color.html_is_valid(s):
		return Color.html(s)
	return Color.html(fallback_hex)


func _nonblank_str(value: String, fallback: String) -> String:
	return value if value != "" else fallback


# Animated pre-round reveal card naming the effect(s) and what they do. Fades + pops
# in, holds, fades out — then the round's video plays. Awaited by _begin_round so
# playback waits for it. Header / icon / accent come from the round's effect visuals.
func _show_reveal_card(round: Dictionary) -> Control:
	var v: Dictionary = _effect_visuals(round)
	var accent: Color = v["accent"]

	var root: Control = Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)

	var backdrop: ColorRect = ColorRect.new()
	backdrop.set_anchors_preset(Control.PRESET_FULL_RECT)
	backdrop.color = Color(0, 0, 0, 1.0)  # opaque — don't bleed the previous round's frozen frame
	backdrop.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(backdrop)

	var center: CenterContainer = CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(center)

	var panel: PanelContainer = PanelContainer.new()
	var ps: StyleBoxFlat = UITheme.panel_box(accent, UITheme.PANEL_BG_DEEP)
	ps.set_content_margin_all(28)
	_dress_round_card(panel, ps, false)
	center.add_child(panel)
	var card_look: JourneyStyle = _journey_look()

	var col: VBoxContainer = VBoxContainer.new()
	col.add_theme_constant_override("separation", 12)
	col.custom_minimum_size = Vector2(440, 0)
	panel.add_child(col)

	var header: Label = Label.new()
	header.text = v["icon"] + "  " + tr(v["header"])
	header.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	header.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	# The header's colour says what kind of round this is, so it is kept and only made readable.
	HudStyle.make_heading(header, card_look.meaning_words(accent), card_look)
	header.add_theme_font_size_override("font_size", UITheme.story_font_size(34))
	col.add_child(header)

	for fx: Dictionary in _reveal_effects:
		var name_lbl: Label = Label.new()
		name_lbl.text = (
			_effect_sign(bool(fx.get("benefit", false))) + (fx.get("name", "") as String).to_upper()
		)
		name_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		name_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		var fx_colour: Color = UITheme.SUCCESS if fx.get("benefit", false) else UITheme.ERROR_SOFT
		HudStyle.make_heading(name_lbl, card_look.meaning_words(fx_colour), card_look)
		name_lbl.add_theme_font_size_override("font_size", UITheme.story_font_size(20))
		col.add_child(name_lbl)
		var desc_lbl: Label = Label.new()
		desc_lbl.text = fx.get("desc", "")
		desc_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		desc_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		desc_lbl.add_theme_color_override("font_color", card_look.text)
		desc_lbl.add_theme_font_size_override("font_size", UITheme.story_font_size(13))
		col.add_child(desc_lbl)

	# Animate: fade + pop in, hold, fade out.
	await get_tree().process_frame  # let layout settle so the pivot is centered
	panel.pivot_offset = panel.size / 2.0
	panel.scale = Vector2(0.92, 0.92)
	root.modulate.a = 0.0
	var tin: Tween = create_tween().set_parallel(true)
	tin.tween_property(root, "modulate:a", 1.0, 0.3)
	tin.tween_property(panel, "scale", Vector2.ONE, 0.3).set_trans(Tween.TRANS_BACK).set_ease(
		Tween.EASE_OUT
	)
	await tin.finished
	await get_tree().create_timer(REVEAL_HOLD_SECS).timeout
	if not is_inside_tree():
		return null
	# Leave the card up and hand it back — the caller loads the video, then fades this out over it so the
	# card reveals the round instead of a hard cut to black.
	return root


# Pool round: weighted-pick one encounter entry and swap its resolved media into the
# round dict (a deep copy, safe to mutate) so the rest of _begin_round loads it like a
# normal round. No-op when the pool is empty (presave should have blocked that).
func _resolve_pool_round(round: Dictionary) -> void:
	var entries: Array = round.get("pool_entries", [])
	if entries.is_empty():
		return
	# No-repeat (opt-in): drop entries whose clip already played this run so two copies of the pool
	# don't show the same video. Falls back to the full set once every entry has been drawn.
	var no_repeat: bool = bool(round.get("no_repeat", false))
	var weights: Array = (
		JourneyData.pool_draw_weights(entries, GameState.PlayedPoolClips())
		if no_repeat
		else JourneyData.pool_entry_weights(entries)
	)
	var total_w: int = 0
	for w: int in weights:
		total_w += w
	# A restarted round draws the entry it drew the first time.
	var idx: int = int(_rolls_to_replay.get("pool_entry", -1))
	if idx < 0 or idx >= entries.size():
		idx = ForkResolver.weighted_pick(weights, randi() % maxi(1, total_w))
	_round_rolls["pool_entry"] = idx
	var e: Dictionary = entries[idx]
	if no_repeat:
		GameState.MarkPoolClipPlayed(str(e.get("video_path", "")))
	_pending_encounter_name = JourneyData.authored_encounter_name(e)
	round["video_path"] = str(e.get("video_path", ""))
	round["funscript_path"] = str(e.get("funscript_path", ""))
	round["axis_scripts"] = (e.get("axis_scripts", {}) as Dictionary).duplicate(true)
	round["vib_scripts"] = (e.get("vib_scripts", {}) as Dictionary).duplicate(true)
	# Carry the chosen entry's stats too, so round length + action count (HUD,
	# no-video timer, and the end-screen recap) reflect what actually played.
	round["length_ms"] = int(e.get("length_ms", 0))
	round["action_count"] = int(e.get("action_count", 0))
	# Adopt the chosen entry's TYPE so the round plays as that type. "pool" collapses to the
	# picked encounter's own type — normal, or boss (with its forced modifiers / intro card).
	var etype: String = str(e.get("round_type", "normal"))
	round["round_type"] = etype
	# Its own effects with it: an effect encounter's whole configuration, a boss encounter's forced effects.
	round.merge(JourneyData.pool_entry_effect_config(e).duplicate(true), true)
	if etype == "boss":
		round["boss_modifiers"] = (e.get("boss_modifiers", []) as Array).duplicate(true)
		round["boss_tagline"] = str(e.get("boss_tagline", ""))
		round["boss_image"] = str(e.get("boss_image", ""))
		round["sensory"] = (e.get("sensory", []) as Array).duplicate(true)
	# The drawn entry's OWN encounter, and only ever that one. Assigned unconditionally so a
	# round-level timeline left behind by a round that used to be a boss can never play for an entry
	# that never authored a fight.
	var e_timeline: Variant = e.get("timeline", {})
	round["timeline"] = e_timeline if e_timeline is Dictionary else {}
	# Each encounter's damage and attempts are ITS own. The progress counters are keyed by node, and
	# one pool node plays every entry — so without this, losing to one opponent would leave the next
	# one starting the fight already wounded and on attempt two.
	_boss_progress_id = "%s#%s" % [GameState.CurrentNodeId(), str(e.get("video_path", ""))]


# The mystery "ENCOUNTER!" reveal for a pool round: slides in from the right, holds,
# slides out to the left. Awaited by _begin_round before playback. When the drawn entry has a name its
# author wrote (`encounter_name`), the name fades in under "ENCOUNTER!" once that has held, and holds long
# enough to read; an unnamed entry's card is exactly the old one, and the video reveals which it is.
func _show_encounter_card(encounter_name: String = "") -> Control:
	var accent: Color = UITheme.MAGENTA

	var root: Control = Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)

	var backdrop: ColorRect = ColorRect.new()
	backdrop.set_anchors_preset(Control.PRESET_FULL_RECT)
	backdrop.color = Color(0, 0, 0, 1.0)  # opaque — don't bleed the previous round's frozen frame
	backdrop.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(backdrop)

	var panel: PanelContainer = PanelContainer.new()
	var ps: StyleBoxFlat = UITheme.panel_box(accent, UITheme.PANEL_BG_DEEP)
	ps.set_content_margin_all(30)
	_dress_round_card(panel, ps, false)
	root.add_child(panel)

	# A column, so a name can sit under the heading. Unnamed, it holds the heading alone and the card is
	# the same size as it always was.
	var column: VBoxContainer = VBoxContainer.new()
	column.add_theme_constant_override("separation", 10)
	panel.add_child(column)

	var label: Label = Label.new()
	label.text = "⚔  ENCOUNTER!"
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var card_look: JourneyStyle = _journey_look()
	HudStyle.make_heading(label, card_look.accent_words(accent), card_look)
	label.add_theme_font_size_override("font_size", 44)
	column.add_child(label)

	# Laid out from the start but see-through, so fading it in later does not resize and re-centre the
	# card under the player's eyes.
	var name_lbl: Label = null
	if encounter_name != "":
		name_lbl = Label.new()
		name_lbl.text = encounter_name.to_upper()
		name_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		name_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		name_lbl.custom_minimum_size = Vector2(ENCOUNTER_NAME_MIN_W, 0)  # autowrap needs a width
		HudStyle.make_heading(name_lbl, card_look.accent_words(accent), card_look)
		name_lbl.add_theme_font_size_override("font_size", UITheme.story_font_size(24))
		name_lbl.modulate.a = 0.0
		column.add_child(name_lbl)

	await get_tree().process_frame  # let the panel size itself before centering
	var target: Vector2 = (root.size - panel.size) / 2.0
	var off: Vector2 = Vector2(root.size.x, 0.0)
	panel.position = target + off
	root.modulate.a = 0.0
	var tin: Tween = create_tween().set_parallel(true)
	tin.tween_property(root, "modulate:a", 1.0, 0.35)
	tin.tween_property(panel, "position", target, 0.45).set_trans(Tween.TRANS_BACK).set_ease(
		Tween.EASE_OUT
	)
	await tin.finished
	await get_tree().create_timer(ENCOUNTER_HOLD_SECS).timeout
	if not is_inside_tree():
		return null
	if name_lbl != null:
		var name_in: Tween = create_tween()
		name_in.tween_property(name_lbl, "modulate:a", 1.0, ENCOUNTER_NAME_FADE_SECS)
		await name_in.finished
		await get_tree().create_timer(ENCOUNTER_NAME_HOLD_SECS).timeout
		if not is_inside_tree():
			return null
	# Hand the card back up — the caller fades it out after the round starts (video reveal), or before the
	# boss intro, instead of self-fading to black here.
	return root


# Slow drift on the effect-round frame — breathes rather than snaps. The colour is
# set per-round in _show_effect_overlay; here we only animate the alpha.
func _update_effect_frame() -> void:
	if _effect_frame == null:
		return
	var t: float = Time.get_ticks_msec() / 1000.0
	_effect_frame.modulate.a = 0.42 + 0.25 * sin(t * TAU * 0.37)


# Builds the reveal-card payload from a list of catalog entries. Each entry's benefit
# flag comes from its source catalog (boon → green, hindrance / sensory → red).
func _build_reveal_effects(entries: Array) -> Array:
	var out: Array = []
	for e: Dictionary in entries:
		(
			out
			. append(
				{
					"name": str(e.get("name", "")),
					"desc": str(e.get("desc", "")),
					"benefit": JourneyData.effect_is_benefit(str(e.get("_ref", e.get("name", "")))),
				}
			)
		)
	return out


# Rolls one entry from `pool`, or rarely two (the "double" chance).
# The effects an effect round rolls from `pool`: rolled afresh, or for a restarted round the ones it rolled
# the first time.
func _rolled_effects(pool: Array) -> Array:
	var rolled: Array = (
		(_rolls_to_replay["effects"] as Array).duplicate(true)
		if _rolls_to_replay.has("effects")
		else _roll_from(pool)
	)
	_round_rolls["effects"] = rolled.duplicate(true)
	return rolled


func _roll_from(pool: Array) -> Array:
	if pool.is_empty():
		return []
	var shuffled: Array = pool.duplicate()
	shuffled.shuffle()
	var count: int = 2 if (shuffled.size() >= 2 and randf() < DOUBLE_EFFECT_CHANCE) else 1
	return shuffled.slice(0, count)


# Floating "cleanse" button shown during a cursed round — outside the HUD so a
# Fog hex can't hide it. Pay the round's cleanse cost to lift the curse, or endure
# to the end for the round's bonus.
func _show_cleanse_button() -> void:
	_remove_cleanse_button()
	var btn: Button = Button.new()
	var has_item: bool = InventoryService.OwnsItem("cleanse")
	btn.text = (
		"✦ CLEANSE  (use Cleanse item)"
		if has_item
		else tr("✦ CLEANSE  (♦ %d)") % _effect_cleanse_cost
	)
	btn.tooltip_text = (
		tr("Lift the curse with a Cleanse item or %d coins — or endure it for the reward.")
		% _effect_cleanse_cost
	)
	UITheme.style_button(btn, Color(0.45, 0.95, 0.30))
	btn.anchor_left = 0.5
	btn.anchor_right = 0.5
	btn.anchor_top = 1.0
	btn.anchor_bottom = 1.0
	btn.offset_top = -96
	btn.offset_bottom = -56
	btn.offset_left = -110
	btn.offset_right = 110
	btn.pressed.connect(_on_cleanse_pressed)
	add_child(btn)
	_effect_cleanse_btn = btn


# Free skip offered on a warmup round. Deliberately OUTSIDE the HUD, like the cleanse button —
# an effect that hides the HUD must not be able to trap a player in a round they were told they
# could leave. Sits above the cleanse button so an effect round marked warmup shows both.
func _show_warmup_skip_button() -> void:
	_remove_warmup_skip_button()
	var btn: Button = Button.new()
	btn.text = "⏭ SKIP WARMUP"
	btn.tooltip_text = "Skip this warmup round. It pays no coins, score or reward."
	HudStyle.style_card_button(btn, _skip_warmup_colour(), _journey_look())
	btn.anchor_left = 0.5
	btn.anchor_right = 0.5
	btn.anchor_top = 1.0
	btn.anchor_bottom = 1.0
	btn.offset_top = -146
	btn.offset_bottom = -106
	btn.offset_left = -110
	btn.offset_right = 110
	btn.pressed.connect(_on_warmup_skip_pressed)
	add_child(btn)
	_warmup_skip_btn = btn
	# Match the HUD's current fade state so it FADES IN with the HUD (via the next _show_hud, which the
	# round-start transition always fires) instead of popping in solid over the transition black.
	# Deliberately not calling _show_hud here — that runs *under* the transition black and would start
	# the idle timer before the player can see anything.
	btn.modulate.a = 1.0 if _hud.visible else 0.0


# Fades the warmup skip in/out on the HUD's idle cycle so it doesn't sit over the video for the
# whole round. Kept *visible* (alpha only) rather than hidden, and never gated on the Fog curse —
# it stays clickable even at rest, so a player reaching for it mid-fade isn't punished.
func _fade_warmup_skip_button(shown: bool) -> void:
	if not is_instance_valid(_warmup_skip_btn):
		return
	var to: float = 1.0 if shown else 0.0
	if is_equal_approx(_warmup_skip_btn.modulate.a, to):
		return
	create_tween().tween_property(_warmup_skip_btn, "modulate:a", to, 0.3)


func _remove_warmup_skip_button() -> void:
	if is_instance_valid(_warmup_skip_btn):
		_warmup_skip_btn.queue_free()
	_warmup_skip_btn = null


# The "I came" button — a HUD-bar button beside MENU, built once when the journey has any aftercare to
# offer and shown only in rounds that have one. Hold-to-confirm, like MENU / Esc: holding it (or F) fills
# a centred card, and letting go early cancels. Play carries on during the hold — nothing pauses — and
# stops only once the hold completes (see _finish_journey).
func _build_finish_button() -> void:
	# Needed only if "I came" can lead somewhere: a journey default aftercare or a round's own link
	# (exactly what _aftercare_node_ids holds — see _played_aftercare_ids).
	if _aftercare_node_ids.is_empty():
		return
	var btn: Button = Button.new()
	btn.text = "💧 %s" % _finish_label.to_upper()
	btn.focus_mode = Control.FOCUS_NONE
	btn.tooltip_text = UITheme.wrap_tip("Hold to end the run (or hold F).")
	_style_finish_button(btn, true)
	btn.visible = false
	_hud_layout.add_child(btn)
	_hud_layout.move_child(btn, _menu_btn.get_index())
	btn.button_down.connect(_begin_finish_hold)
	btn.button_up.connect(_cancel_finish_hold)
	btn.mouse_entered.connect(_show_hud)
	_finish_btn = btn


# Offered only where "I came" leads to aftercare: a round that links its own, or any round when the journey
# has a default aftercare. Never as a bare "end the run" — with no aftercare to play, there's no button.
func _show_finish_button() -> void:
	if is_instance_valid(_finish_btn):
		_finish_btn.visible = _aftercare_entry() != "" and not _finishing


# Fog hides the whole HUD bar, but "I came" must always be reachable — so while Fog is up the SAME button
# moves out of the bar to the bottom-right corner (roughly where it sat in the bar), and moves back when
# Fog lifts. Only its parent and placement change; its handlers and the F key don't.
func _set_finish_button_floating(floating: bool) -> void:
	if not is_instance_valid(_finish_btn) or floating == _finish_btn_floating:
		return
	_finish_btn_floating = floating
	_finish_btn.get_parent().remove_child(_finish_btn)
	if floating:
		add_child(_finish_btn)
		# Zero-size anchor at the corner, growing up and left to the button's own size.
		_finish_btn.anchor_left = 1.0
		_finish_btn.anchor_right = 1.0
		_finish_btn.anchor_top = 1.0
		_finish_btn.anchor_bottom = 1.0
		_finish_btn.offset_left = -FINISH_FLOAT_MARGIN.x
		_finish_btn.offset_right = -FINISH_FLOAT_MARGIN.x
		_finish_btn.offset_top = -FINISH_FLOAT_MARGIN.y
		_finish_btn.offset_bottom = -FINISH_FLOAT_MARGIN.y
		_finish_btn.grow_horizontal = Control.GROW_DIRECTION_BEGIN
		_finish_btn.grow_vertical = Control.GROW_DIRECTION_BEGIN
		# Solid over the video; the bar's subtle style relies on the bar behind it.
		_style_finish_button(_finish_btn, false)
		_finish_btn.modulate.a = 1.0
	else:
		_hud_layout.add_child(_finish_btn)
		_hud_layout.move_child(_finish_btn, _menu_btn.get_index())
		_style_finish_button(_finish_btn, true)
		_finish_btn.modulate.a = 1.0


# While floating, the button fades on the HUD's idle cycle like the warmup skip: alpha only, never gated
# on Fog, and clickable even faded so a player reaching for it mid-fade isn't refused. Docked in the bar,
# it simply goes with the bar.
func _fade_finish_button(shown: bool) -> void:
	if not _finish_btn_floating or not is_instance_valid(_finish_btn):
		return
	var to: float = 1.0 if shown else 0.0
	if is_equal_approx(_finish_btn.modulate.a, to):
		return
	create_tween().tween_property(_finish_btn, "modulate:a", to, 0.3)


# Round over (or "I came" confirmed): the button is a during-round affordance and doesn't carry into
# overlays. A hold still in progress goes with it.
func _hide_finish_button() -> void:
	if is_instance_valid(_finish_btn):
		_finish_btn.visible = false
	_cancel_finish_hold()


# Whether an "I came" hold may start right now. Never while Options is up (its text fields take an "f"),
# while an authored outcome moment holds, or once the round has started ending — each of those runs its
# own teardown, and a second one racing it would play the wrong node.
func _finish_available() -> bool:
	return (
		is_instance_valid(_finish_btn)
		and _finish_btn.visible
		and not _finishing
		and not _device_hold
		and not _options_open
		and not _outcome_playing
		and not _round_ended_guard
	)


# Hold started (button down / F down). Not alongside the exit hold — the two would race to end the run.
func _begin_finish_hold() -> void:
	if not _finish_available() or _finish_hold_tween != null or _exit_hold_tween != null:
		return
	var parts: Dictionary = _make_hold_card(_finish_hold_text(), UITheme.AFTERCARE_EDGE)
	_finish_hold_layer = parts["layer"]
	_finish_hold_fill = parts["fill"]
	_finish_hold_tween = create_tween()
	_finish_hold_tween.tween_method(
		func(t: float) -> void: _set_hold_fill(_finish_hold_fill, t), 0.0, 1.0, FINISH_HOLD_SECS
	)
	_finish_hold_tween.finished.connect(_complete_finish_hold)


# Released early (button up / F up), or the round moved on underneath it: nothing happens.
func _cancel_finish_hold() -> void:
	if _finish_hold_tween != null and _finish_hold_tween.is_valid():
		_finish_hold_tween.kill()
	_finish_hold_tween = null
	_hide_finish_hold_card()


func _complete_finish_hold() -> void:
	_finish_hold_tween = null
	_hide_finish_hold_card()
	# Re-checked: Options opening or the round starting to end during the hold voids it.
	if _finish_available():
		_finish_journey()


func _hide_finish_hold_card() -> void:
	if is_instance_valid(_finish_hold_layer):
		_finish_hold_layer.queue_free()
	_finish_hold_layer = null
	_finish_hold_fill = null


# What the hold card says this round: the round's own aftercare link's text, else the journey's hold text,
# else the stock line.
func _finish_hold_text() -> String:
	var text: String = _authored_hold_text()
	return (text if text != "" else JourneyData.DEFAULT_FINISH_HOLD_TEXT).to_upper()


# The hold text an author actually wrote for the current round — its own link's, else the journey's —
# or "" when neither did. The end screen titles a given-in run with it (falling back to the button label,
# since the stock "HOLD TO FINISH" makes no sense as a title).
func _authored_hold_text() -> String:
	var item: Dictionary = GameState.CurrentItem()
	var text: String = ""
	if str(item.get(JourneyGraph.AFTERCARE_KEY, "")) == _aftercare_entry():
		text = str(item.get(JourneyGraph.AFTERCARE_TEXT_KEY, "")).strip_edges()
	return text if text != "" else _finish_hold_journey_text


# Where "I came" leads from the current round: its own aftercare link, else the journey's default
# aftercare, else "" — no button in that round. Only real aftercare entries count, so a stale link falls
# through to the default rather than nowhere.
func _aftercare_entry() -> String:
	var own: String = str(GameState.CurrentItem().get(JourneyGraph.AFTERCARE_KEY, ""))
	for entry: String in [own, _finish_node_id]:
		# Only a real aftercare entry: a link that points into the journey itself (a hand-edited
		# file) would otherwise turn "I came" into a jump to any node.
		if entry != "" and _aftercare_node_ids.has(entry):
			return entry
	return ""


# The played graph's aftercare nodes, minus anything the journey itself reaches — so an entry that sits on
# the main path never makes journey rounds count as aftercare. The default aftercare counts only when the
# saved journey has it active (`_allow_finish`); otherwise rounds' own links are the only way in.
func _played_aftercare_ids() -> Dictionary:
	var nodes: Dictionary = GameState.Journey.get("nodes", {})
	var graph: Dictionary = {"start": str(GameState.Journey.get("start", "")), "nodes": nodes}
	var journey: Dictionary = {}
	if nodes.has(graph["start"]):
		journey = JourneyGraph.reachable_ids(graph, graph["start"])
	var ids: Dictionary = {}
	var default_entry: String = _finish_node_id if _allow_finish else ""
	for id: String in JourneyGraph.aftercare_ids(graph, default_entry):
		if not journey.has(id):
			ids[id] = true
	return ids


# The run is over by the player's own hand: from here no "I came" button, aftercare banks no score, and the
# run records like a quit at this round. Entered by completing the hold, or by loading a node that is
# aftercare (a resume or a test play landing inside it) — the latter can't know the round given in at, so
# it records where the run stands.
func _mark_run_given_in() -> void:
	if _finishing:
		return
	_finishing = true
	# Read now, while the round given in at is still current — its own link's text names the ending.
	var authored: String = _authored_hold_text()
	_finish_title = authored if authored != "" else _finish_label
	_finish_rounds_total = GameState.TotalRounds()
	_finish_rounds_done = clampi(GameState.RoundNumber, 0, _finish_rounds_total)


# "I came" held through: stop the round FIRST, one way — the clip freezes on its frame, the script and the
# device stop now — then play the authored gave-in moment over it, discard the round (no payout, the skip
# semantic), tear down its effects, and JUMP to the aftercare entry (see _aftercare_entry). That node is the
# ENTRY to an off-graph aftercare SEQUENCE — its out-edges advance through the chain like any node, until
# a node with no exit reaches "done" → the end screen. Nothing ever resumes the stopped round, so there is
# no pause state to keep. `_finishing` guards a re-trigger (and hides the button in aftercare).
func _finish_journey() -> void:
	if _finishing:
		return
	var entry: String = _aftercare_entry()  # read while the round is still the current node
	_mark_run_given_in()
	_finish_tearing_down = true
	# A natural end (clip finish / end timer) must not run alongside this teardown.
	_round_ended_guard = true
	_hide_finish_button()
	_video.paused = true
	_end_timer.stop()
	FunscriptPlayer.Stop()
	_handy_stop()
	_autoblow_stop()
	# The effect clock runs again for whatever plays next, and a pause the player was already in doesn't
	# muffle the gave-in moment (see _update_muffle).
	InventoryService.SetPaused(_effect_lingering)
	_update_muffle()
	await _play_outcome(RoundTimeline.ON_GAVE_IN)
	# Same flag as running out of attempts raises: losing is losing, however it happened.
	_apply_outcome_flag("lost_flag")
	_finish_round_timeline()  # this path never reaches _on_round_ended, so the encounter is dropped here
	_video.stop()
	ScoreService.DiscardRound()  # the in-progress round banks nothing (same as a skip)
	# Same hold as the natural round end: this clears a Fog effect, and the restore belongs
	# under the transition rather than in front of the player.
	_hud_held_for_transition = true
	_exit_boss_mode()  # drop any active round effects / frames before leaving
	if entry != "" and GameState.JumpToFinish(entry):
		await _transition_swap(_load_current_item)  # fade into the aftercare node
		_finish_tearing_down = false  # the aftercare node owns pausing now
	else:
		_transition_to_end_screen()


# Exit-to-menu hold-to-confirm. Begins on Esc-key-down or MENU-button-down; a centered overlay fills over
# EXIT_HOLD_SECS and leaves to the menu at completion. Releasing (key / button up) cancels before then.
# The open screen leaves Esc to the hold-to-exit. A storyboard and a mini-game always do: a game can be long,
# or lost, and a player must be able to leave the journey from it. A fork does only in a test play, so the test
# banner's "ESC TO EXIT" holds there too; in a real run a fork has no way out but a choice.
func _overlay_exits_by_hold() -> bool:
	if _current_overlay is StoryboardScreen or _current_overlay is MiniGameScreen:
		return true
	return _test_mode and _current_overlay is ForkScreen


func _begin_exit_hold() -> void:
	if _exiting:
		return
	_cancel_finish_hold()  # one hold at a time — both would end the run
	_cancel_exit_hold()
	_show_exit_hold_overlay()
	_exit_hold_tween = create_tween()
	_exit_hold_tween.tween_method(_set_exit_hold_fill, 0.0, 1.0, EXIT_HOLD_SECS)
	_exit_hold_tween.finished.connect(_confirm_exit)


func _cancel_exit_hold() -> void:
	if _exit_hold_tween != null and _exit_hold_tween.is_valid():
		_exit_hold_tween.kill()
	_exit_hold_tween = null
	_hide_exit_hold_overlay()


func _confirm_exit() -> void:
	if _exiting:
		return
	_exiting = true
	_exit_hold_tween = null
	_hide_exit_hold_overlay()
	_go_to_menu()


# A centered "keep holding to exit" card with a filling bar, on its own layer above the HUD.
func _show_exit_hold_overlay() -> void:
	_hide_exit_hold_overlay()
	var parts: Dictionary = _make_hold_card("HOLD TO EXIT TO MENU", UITheme.MAGENTA)
	_exit_hold_layer = parts["layer"]
	_exit_hold_fill = parts["fill"]


# The centred hold-to-confirm card both holds share (exit, "I came"): a line of text over a filling bar,
# on its own layer above the HUD, ignoring the mouse so it never eats the release. Returns {layer, fill}.
func _make_hold_card(text: String, accent: Color) -> Dictionary:
	var layer: CanvasLayer = CanvasLayer.new()
	layer.layer = 4
	add_child(layer)
	var center: CenterContainer = CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(center)
	var card: PanelContainer = PanelContainer.new()
	card.add_theme_stylebox_override("panel", UITheme.overlay_card_box(accent))
	center.add_child(card)
	var vb: VBoxContainer = VBoxContainer.new()
	vb.add_theme_constant_override("separation", 10)
	card.add_child(vb)
	var lbl: Label = Label.new()
	lbl.text = text
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	UITheme.style_heading(lbl, 15, accent)
	lbl.uppercase = true
	vb.add_child(lbl)
	var fill: Label = Label.new()
	fill.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	UITheme.style_label(fill, UITheme.WHITE_SOFT, 18, false)
	vb.add_child(fill)
	_set_hold_fill(fill, 0.0)
	return {"layer": layer, "fill": fill}


func _hide_exit_hold_overlay() -> void:
	if is_instance_valid(_exit_hold_layer):
		_exit_hold_layer.queue_free()
	_exit_hold_layer = null
	_exit_hold_fill = null


func _set_exit_hold_fill(t: float) -> void:
	_set_hold_fill(_exit_hold_fill, t)


# Draws a hold card's progress (0..1) as a small filling bar.
func _set_hold_fill(fill: Label, t: float) -> void:
	if not is_instance_valid(fill):
		return
	var filled: int = clampi(int(round(t * 8.0)), 0, 8)
	fill.text = "%s%s" % ["▰".repeat(filled), "▱".repeat(8 - filled)]


# Same exit as the Bail Out item: no payout, marked on the route. One skip semantic, not two.
func _on_warmup_skip_pressed() -> void:
	_video.stop()
	_end_timer.stop()
	_show_toast("⏭  WARMUP SKIPPED")
	_on_round_ended(true)


func _remove_cleanse_button() -> void:
	if is_instance_valid(_effect_cleanse_btn):
		_effect_cleanse_btn.queue_free()
	_effect_cleanse_btn = null


func _on_cleanse_pressed() -> void:
	# Prefer a held Cleanse item (free); fall back to coins.
	if InventoryService.OwnsItem("cleanse"):
		InventoryService.ConsumeItem("cleanse")
	elif not CoinService.SpendCoins(_effect_cleanse_cost):
		_show_toast("✕  NEED ♦ %d OR A CLEANSE ITEM" % _effect_cleanse_cost)
		return
	_cleanse_curse()


# Lifts the active curse(s) mid-round: clears the effects, undoes hex side-effects,
# drops the overlay. Marks the round cleansed so it pays no endure reward.
func _cleanse_curse() -> void:
	_effect_resolved = true
	InventoryService.ClearBossEffects()
	_clear_curse_hexes()
	_show_hud()  # bring the HUD straight back if a Fog hex hid it
	_hide_effect_overlay()
	_remove_cleanse_button()
	_show_toast("✦  CLEANSED")


# Undoes every hex side-effect — sensory ones via SensoryFX, gameplay ones
# (HUD/pause/blackout) here. Safe to call when none are active (boss rounds,
# plain rounds) — each branch no-ops.
func _clear_curse_hexes() -> void:
	if _curse_no_pause:
		_curse_no_pause = false
		_pause_btn.disabled = false
	_video.visible = true  # undo a Blinded (blackout) hex
	# Drop THIS round's sensory and reconcile: the round's kinds ease out (they left the desired set),
	# while any active ITEM sensory persists until its own timer expires. (Full teardown on scene exit
	# is handled by SensoryFX._exit_tree, not here.)
	_round_sensory.clear()
	_reconcile_sensory()
	# Fog (hud_hide) is active-list-driven: round Fog clears once its boss effects are removed, while a
	# timed item Fog persists until its own timer expires — so reconcile rather than force the HUD back.
	_reconcile_hud_hide()


# Applies a "hex" curse — effects beyond the stroke (which FunscriptPlayer can't
# do). Sensory (visual/audio) kinds are handled by SensoryFX, with `intensity`
# (0–1) mapped through the catalog's imin/imax; the gameplay kinds are handled
# here. coin_penalty is read at round end, not applied here.
func _apply_hex(roll: Dictionary, intensity: float = 1.0, rate: float = -1.0) -> void:
	var kind: String = String(roll.get("kind", ""))
	# Sensory (visual/audio) kinds are collected for the reconcile pass, not applied here — so the
	# round's sensory shares one engine state with any active item sensory. "blackout" (Blinded) is a
	# sensory catalog entry SensoryFX does NOT own (the HUD hides the video for it), so it's excluded.
	# `rate` (< 0 = catalog default) is the beat of the effects that have one.
	if kind != "blackout" and JourneyData.is_sensory_kind(kind):
		_round_sensory.append({"roll": roll, "intensity": intensity, "rate": rate})
		return
	# hud_hide (Fog) is reconciled from the active list in _reconcile_hud_hide (so round + item Fog share
	# one state), not applied here.
	match kind:
		"toll":
			var take: int = mini(int(roll.get("amount", TOLL_AMOUNT)), CoinService.Balance)
			if take > 0:
				CoinService.SpendCoins(take)
		"no_pause":
			_curse_no_pause = true
			_pause_btn.disabled = true


# Pushes the combined desired sensory set to SensoryFX: this round's own sensory (_round_sensory) plus
# every active ITEM sensory effect (timed — identified by start_time_ms, as the chips are). The engine
# applies additions, updates intensities, and fades out anything that left the set. Item sensory that
# outlives the round therefore keeps running until its timer expires. Cheap; safe to call often.
func _reconcile_sensory() -> void:
	if _sensory == null:
		return
	var requests: Array = _round_sensory.duplicate()
	for fx: Dictionary in InventoryService.GetActiveEffects():
		var kind: String = String(fx.get("kind", ""))
		if fx.has("start_time_ms") and kind != "blackout" and JourneyData.is_sensory_kind(kind):
			(
				requests
				. append(
					{
						"roll": JourneyData.sensory_entry_by_kind(kind),
						"intensity": float(fx.get("intensity", 1.0)),
					}
				)
			)
	_sensory.reconcile(requests)


# Applies one-shot ITEM effects (toll / interest / flag / counter) the moment they enter the active list
# from an activation, then consumes each so it fires exactly once. Only player-activated effects
# (start_time_ms) are handled — round versions apply at their own boundaries. Re-entrancy-guarded
# because ConsumeEffects re-emits ActiveEffectsChanged.
func _apply_oneshot_item_effects() -> void:
	if _applying_oneshots:
		return
	_applying_oneshots = true
	var applied: Dictionary = {}  # kinds actually present, consumed once each below
	for fx: Dictionary in InventoryService.GetActiveEffects():
		if not fx.has("start_time_ms"):
			continue
		match String(fx.get("kind", "")):
			"toll":
				var take: int = mini(int(fx.get("amount", TOLL_AMOUNT)), CoinService.Balance)
				if take > 0:
					CoinService.SpendCoins(take)
					_show_pop(
						"TOLL", "-♦ %d" % take, "→ ♦ %d" % CoinService.Balance, UITheme.MAGENTA
					)
				applied["toll"] = true
			"interest":
				_grant_coins(roundi(CoinService.Balance * float(fx.get("pct", INTEREST_PCT))))
				applied["interest"] = true
			"flag":
				var fname: String = str(fx.get("flag", "")).strip_edges()
				if fname != "":
					GameState.ApplyItemFlagsCounters({"set_flags": [fname]})
				applied["flag"] = true
			"counter":
				var cname: String = str(fx.get("counter", "")).strip_edges()
				if cname != "":
					GameState.ApplyItemFlagsCounters(
						{"set_counters": {cname: int(fx.get("delta", 1))}}
					)
				applied["counter"] = true
	for kind: String in applied:
		InventoryService.ConsumeEffects(kind)
	_applying_oneshots = false


# Hides the HUD while any active effect (round Fog OR a timed item Fog) is `hud_hide`, else restores it.
# Driven off the active list so round + item Fog share one state and item Fog persists across rounds.
func _reconcile_hud_hide() -> void:
	var want_hidden: bool = false
	for fx: Dictionary in InventoryService.GetActiveEffects():
		if String(fx.get("kind", "")) == "hud_hide":
			want_hidden = true
			break
	if want_hidden == _curse_hud_hidden:
		return
	_curse_hud_hidden = want_hidden
	_set_finish_button_floating(want_hidden)  # "I came" stays reachable through Fog
	if want_hidden:
		_hud.visible = false
		_hide_timer.start(SettingsService.get_hud_hide_delay())  # the floating button's idle fade
	else:
		_show_hud()  # restore + rejoin the idle-fade cycle


# Tears down boss / effect state at round end. Safe to call on plain rounds.
func _exit_boss_mode() -> void:
	if not _is_boss_round and not _is_effect_round:
		return
	# Undo any hex side-effects before clearing the flags.
	_clear_curse_hexes()
	_hide_effect_overlay()
	_remove_cleanse_button()
	# A "Lingering" boon un-freezes the effect clock at round end.
	if _effect_lingering:
		_effect_lingering = false
		InventoryService.SetPaused(_paused)
	_is_boss_round = false
	_is_effect_round = false
	InventoryService.ClearBossEffects()
	_items_allowed = true
	# _push_device_lock derives this every frame and owns it; this is a teardown guarantee, for the case
	# where the round is torn down without another frame running. Not a second opinion about the state.
	InventoryService.DeviceHeldByAttack = false
	_inv_btn.disabled = false
	if _boss_frame != null:
		_boss_frame.visible = false


# The words on a boss modifier's HUD chip. A score multiplier names its number ("SCORE ×1.5"): the
# chip is the only place a player sees how much the round's score is worth.
func _boss_chip_name(mod: Dictionary) -> String:
	var kind: String = mod.get("kind", "")
	var chip_name: String = BOSS_EFFECT_NAMES.get(kind, kind.to_upper())
	if kind == "score_multiplier" and mod.has("factor"):
		chip_name += String.num(float(mod["factor"]), 2).trim_suffix("0").trim_suffix(".")
	return chip_name


# Converts a saved boss modifier ({kind, factor?, min?, max?}) into a full
# effect dict the active-effects pipeline understands.
func _make_boss_effect(mod: Dictionary) -> Dictionary:
	var kind: String = mod.get("kind", "")
	var effect: Dictionary = {
		"id": "boss_" + kind,
		"name": _boss_chip_name(mod),
		"kind": kind,
		"boss": true,
	}
	for key: String in BOSS_EFFECT_PARAMS:
		if mod.has(key):
			effect[key] = mod[key]
	return effect


func _build_beat_bar() -> void:
	if not SettingsService.get_beat_bar_enabled():
		return
	_beat_bar = BeatBar.new()
	_beat_bar.journey_look = _journey_look()
	_beat_bar.anchor_left = 0.0
	_beat_bar.anchor_right = 1.0
	_beat_bar.anchor_top = 1.0
	_beat_bar.anchor_bottom = 1.0
	_beat_bar.offset_left = 0.0
	_beat_bar.offset_right = 0.0
	_beat_bar.offset_top = -120.0
	_beat_bar.offset_bottom = -56.0
	add_child(_beat_bar)


# Brings the beat bar into sync with the current setting. Called after the
# Options overlay closes so toggling "Beat Bar" mid-game takes effect on the
# active round instead of requiring the user to exit and re-enter.
func _refresh_beat_bar_visibility() -> void:
	var should_show: bool = SettingsService.get_beat_bar_enabled()
	if should_show and _beat_bar == null:
		_build_beat_bar()
		# Seed the new bar with the current round's beats if a round is loaded
		# so it doesn't start blank.
		if _beat_bar != null and FunscriptPlayer.ActionCount > 0:
			_beat_bar.set_beats(FunscriptPlayer.GetBeats())
	elif not should_show and _beat_bar != null:
		_beat_bar.queue_free()
		_beat_bar = null


func _build_boss_frame() -> void:
	_boss_frame = Panel.new()
	_boss_frame.set_anchors_preset(Control.PRESET_FULL_RECT)
	_boss_frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_boss_frame.visible = false
	var s: StyleBoxFlat = StyleBoxFlat.new()
	s.bg_color = Color(0, 0, 0, 0)
	s.border_color = UITheme.DANGER
	s.border_width_left = 6
	s.border_width_right = 6
	s.border_width_top = 6
	s.border_width_bottom = 6
	_boss_frame.add_theme_stylebox_override("panel", s)
	add_child(_boss_frame)
	_send_frame_behind_hud(_boss_frame)


# Decorative round frames (boss/curse/blessing borders) must draw BEHIND the HUD
# so their edge border doesn't sit on top of the progress bar / HUD bar. Call
# right after the frame is added to the game-loop root.
func _send_frame_behind_hud(frame: Control) -> void:
	if is_instance_valid(_hud):
		move_child(frame, _hud.get_index())


# Builds the effect-round overlay — an optional coloured edge border (author-toggled,
# no screen tint) — and the SensoryFX engine, whose overlay stack (Murk/Tunnel/Bloodshot/
# Static/Flicker/Strobe) slots below the frame, preserving the original draw order. The
# border colour is set per-round in _show_effect_overlay. Hidden until used.
func _build_effect_overlay() -> void:
	# Non-gameplay (sensory) modifier engine — owns its overlays, the composable
	# video shader, the VideoFX audio bus, tremor, and mute.
	_sensory = SensoryFX.new()
	add_child(_sensory)
	_sensory.setup(_video, self)

	_effect_frame = Panel.new()
	_effect_frame.set_anchors_preset(Control.PRESET_FULL_RECT)
	_effect_frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_effect_frame.visible = false
	var s: StyleBoxFlat = StyleBoxFlat.new()
	s.bg_color = Color(0, 0, 0, 0)
	s.set_border_width_all(5)
	_effect_frame.add_theme_stylebox_override("panel", s)
	# The round's card icon (☠, ✦ or the author's own) in the frame's corner, so a curse frame and a
	# boon frame differ by more than their colour.
	_effect_badge = Label.new()
	_effect_badge.position = Vector2(EFFECT_BADGE_INSET, EFFECT_BADGE_INSET)
	_effect_badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_effect_badge.add_theme_font_size_override("font_size", EFFECT_BADGE_SIZE)
	_effect_badge.add_theme_color_override("font_outline_color", UITheme.BG)
	_effect_badge.add_theme_constant_override("outline_size", 6)
	_effect_frame.add_child(_effect_badge)
	add_child(_effect_frame)
	_send_frame_behind_hud(_effect_frame)


# Shows the coloured edge border for this round — but only when the author enabled it — with the
# round's card icon in its corner.
func _show_effect_overlay(frame_color: Color, show_border: bool, icon: String) -> void:
	if _effect_frame == null:
		return
	if not show_border:
		_effect_frame.visible = false
		return
	var s: StyleBox = _effect_frame.get_theme_stylebox("panel")
	if s is StyleBoxFlat:
		(s as StyleBoxFlat).border_color = frame_color
	_effect_badge.text = icon
	_effect_badge.add_theme_color_override("font_color", frame_color)
	_effect_frame.visible = true


func _hide_effect_overlay() -> void:
	if _effect_frame != null:
		_effect_frame.visible = false


# Holds the boss frame at a subtle level, then pulses it in the final stretch.
func _update_boss_frame() -> void:
	if _boss_frame == null:
		return
	var remaining: float = _round_time_left()
	if remaining > 0.0 and remaining <= BOSS_CLIMAX_SECS:
		var t: float = Time.get_ticks_msec() / 1000.0
		_boss_frame.modulate.a = 0.55 + 0.45 * (0.5 + 0.5 * sin(t * TAU * 1.5))
	else:
		_boss_frame.modulate.a = 0.5


# Seconds left in the current round — from the video clock, or the no-video
# fallback timer. Returns -1 when unknown.
func _round_time_left() -> float:
	if _video.is_playing():
		var vlen: float = _video.get_stream_length()
		if vlen > 0.0:
			return vlen - _video.stream_position
	if not _end_timer.is_stopped():
		return _end_timer.time_left
	return -1.0


func _fit_video_cover() -> void:
	var texture := _video.get_video_texture()
	if texture == null:
		return
	var video_size := texture.get_size()
	if video_size.x <= 0.0 or video_size.y <= 0.0:
		return
	var screen := get_viewport_rect().size
	var video_ar := video_size.x / video_size.y
	var screen_ar := screen.x / screen.y
	var scaled: Vector2
	if video_ar > screen_ar:
		# Wider than screen — fit width, letterbox top/bottom
		scaled = Vector2(screen.x, screen.x / video_ar)
	else:
		# Taller than screen — fit height, letterbox sides
		scaled = Vector2(screen.y * video_ar, screen.y)
	_video.position = (screen - scaled) / 2.0
	_video.size = scaled

	# Tremor hex — per-frame jitter (zero when inactive). _fit_video_cover runs
	# every frame from _process, so this re-applies on top of the clean fit.
	if _sensory != null:
		_video.position += _sensory.tremor_offset()


func _find_video(folder: String) -> String:
	if folder == "":
		return ""
	var dir: DirAccess = DirAccess.open(folder)
	if dir == null:
		return ""
	dir.list_dir_begin()
	var fname: String = dir.get_next()
	while fname != "":
		if not dir.current_is_dir() and fname.get_extension().to_lower() in VIDEO_EXTS:
			dir.list_dir_end()
			return folder + "/" + fname
		fname = dir.get_next()
	dir.list_dir_end()
	return ""


# Lifts a clip that some earlier jump left dark, at the first moment a new one is genuinely ready.
#
# _transition_swap has a head-of-clip fade of its own, but it cannot serve this: on a boss replay the
# swap action returns at its first await, so playback has not begun when it checks is_playing() and it
# skips the fade entirely — which is how a jump-darkened clip reached the next attempt still black and
# muted. Here the stream is loaded and playing, so "ready" is not a guess.
#
# A no-op for the ordinary case: nothing but a jump leaves the clip dark, so this only ever fires when
# there is darkness to lift.
func _fade_in_darkened_clip() -> void:
	_colour_the_cover()  # in the style of the node this clip belongs to
	_node_transition.lift_darkened_clip()


func _load_video(path: String) -> void:
	_video.position = Vector2.ZERO
	_video.size = get_viewport_rect().size
	if path == "":
		push_warning("GameLoop: no video found for this round — funscript-only fallback")
		_start_no_video_fallback()
		return

	var ext: String = path.get_extension().to_lower()

	if ext == "ogv":
		var stream: Resource = ResourceLoader.load(path)
		if stream and stream is VideoStream:
			_video.stream = stream as VideoStream
			_video.play()
			_awaiting_new_clip = true
			_fade_in_darkened_clip()
			FunscriptPlayer.Play()
			return
		push_warning("GameLoop: could not load .ogv at %s" % path)
		_start_no_video_fallback()
		return

	# MP4/MKV/WebM — requires EIRTeam.FFmpeg GDExtension.
	# Install: https://github.com/EIRTeam/EIRTeam.FFmpeg/releases
	# Drop the addons/ folder into the project root and reopen Godot.
	if not ClassDB.class_exists("FFmpegVideoStream"):
		push_warning(
			"GameLoop: FFmpegVideoStream not found — install EIRTeam.FFmpeg for MP4 support. Running funscript-only."
		)
		_start_no_video_fallback()
		return

	var abs_path: String = ProjectSettings.globalize_path(path)
	var stream: Resource = ClassDB.instantiate("FFmpegVideoStream")
	stream.set("file", abs_path)
	_video.stream = stream as VideoStream
	_video.play()
	_awaiting_new_clip = true
	_fade_in_darkened_clip()

	# EIRTeam.FFmpeg surfaces open/decode failures as C++-level push_errors
	# rather than a catchable GDScript return value. Give the player one frame
	# to settle: if the file couldn't be opened the player will have stopped
	# itself, and is_playing() returns false. In that case wipe the stream and
	# fall back to the funscript-only timer so the round still advances.
	await get_tree().process_frame
	if not _video.is_playing():
		push_warning("GameLoop: video failed to open '%s' — funscript-only fallback." % abs_path)
		_video.stream = null
		_start_no_video_fallback()
		return
	FunscriptPlayer.Play()
	if _paused or _device_hold:
		FunscriptPlayer.Pause()  # paused during that frame — the script must not start behind it


# The round's main (L0 / position) track: a sibling ".alpha" funscript when one exists — the true alpha
# of an alpha/beta pair — else the round's own funscript. "" for a round with none.
func _main_track_path(round: Dictionary) -> String:
	var fs_path: String = str(round.get("funscript_path", ""))
	if fs_path == "":
		return ""
	var a_dir: String = fs_path.get_base_dir()
	var a_base: String = ImportScanner.strip_script_suffix(fs_path)
	var a_ext: String = fs_path.get_extension()
	for a_cand: String in [
		"%s/%s.alpha.%s" % [a_dir, a_base, a_ext],
		"%s/%s_alpha.%s" % [a_dir, a_base, a_ext],
	]:
		if FileAccess.file_exists(a_cand):
			return a_cand
	return fs_path


# The round's axis and e-stim scripts, {axis: {axis: path}, estim: {axis: path}}: its journey.json
# entries plus any sibling files sitting next to the main track on disk — e.g. a per-round folder
# holding <name>.beta / <name>.carrier_frequency next to <name>.funscript. That lets EXISTING journeys
# (whose journey.json has empty AxisScripts) drive restim and multi-axis devices without a re-import.
# Explicit entries always win over an auto-detected sibling.
func _round_channel_scripts(round: Dictionary, main_track: String) -> Dictionary:
	var axis_scripts: Dictionary = (round.get("axis_scripts", {}) as Dictionary).duplicate()
	var estim_scripts: Dictionary = (round.get("estim_scripts", {}) as Dictionary).duplicate()
	if main_track != "":
		var sib: Dictionary = ImportScanner.find_sibling_scripts(
			main_track.get_base_dir(), ImportScanner.strip_script_suffix(main_track)
		)
		for ax: String in sib["axis"]:
			if not axis_scripts.has(ax):
				axis_scripts[ax] = sib["axis"][ax]
		for eax: String in sib["estim"]:
			if not estim_scripts.has(eax):
				estim_scripts[eax] = sib["estim"][eax]
	return {"axis": axis_scripts, "estim": estim_scripts}


# What multi-axis modifiers can act on this round, for this player (JourneyData.axis_context): scripts on
# axes their device has, Auto Twist moving the twist, and the axes Pose and Vortex would drive. An
# e-stim alpha main track is no stroke to follow, so it runs neither Auto Twist nor Vortex.
func _build_round_axis_context(round: Dictionary) -> Dictionary:
	var main_track: String = _main_track_path(round)
	var scripted: Array = []
	var axis_scripts: Dictionary = _round_channel_scripts(round, main_track)["axis"]
	for axis: Variant in axis_scripts:
		if str(axis_scripts[axis]) != "":
			scripted.append(str(axis))
	var main_is_alpha: bool = main_track != str(round.get("funscript_path", ""))
	var auto_twist_on: bool = SettingsService.get_auto_twist_gain() > 0.0 and not main_is_alpha
	return JourneyData.axis_context(
		SettingsService.get_device_axes(), scripted, auto_twist_on, not main_is_alpha
	)


func _start_no_video_fallback() -> void:
	_awaiting_new_clip = false  # nothing is coming for a transition to wait on
	# No video: use funscript length to drive a timer so the round still advances.
	FunscriptPlayer.Play()
	if _paused or _device_hold:
		FunscriptPlayer.Pause()  # paused while the clip was failing to open
	var dur_ms: int = _active_round_length_ms
	if dur_ms > 0:
		_end_timer.wait_time = dur_ms / 1000.0
		_end_timer.start()
	else:
		# Unknown length — let the player advance manually (pause button becomes skip)
		_pause_btn.text = "> SKIP"


# ---------------------------------------------------------------------------
# Round / scene transitions
# ---------------------------------------------------------------------------


func _on_round_ended(skipped: bool = false) -> void:
	# The defeat moment AWAITS its hold while the round plays on behind it, so a FINISH pressed near the
	# end of a clip would see the video's own `finished` land mid-hold — and this function would clear
	# the cue layer and stop the audio out from under the ending the author wrote. The FINISH path owns
	# its own teardown (see _finish_journey), so while it is holding the natural end must stand down.
	if _round_ended_guard:
		return
	if _outcome_playing:
		if _win_hold_active:
			_round_end_held_back = true
			_held_back_end_was_a_skip = skipped
		return
	_round_ended_guard = true
	# Before the defeat moment below, not after it: during that hold "I came" would start a second
	# teardown racing this one. (_finish_available also refuses once the guard is up.)
	_hide_finish_button()

	# The fight's verdict is read HERE, before anything is torn down. _finish_round_timeline() below
	# drops the timeline and the scheduler, and _exit_boss_mode() clears _is_boss_round — so asking
	# further down would be asking about state that no longer exists, and the replay would never fire.
	var replaying: bool = _should_replay_fight()
	var fight_lost: bool = _fight_is_lost() and not replaying
	if fight_lost:
		await _play_outcome(RoundTimeline.ON_GAVE_IN)
		_apply_outcome_flag("lost_flag")
		_clear_boss_progress()
	if replaying:
		_bank_boss_progress()

	_remove_warmup_skip_button()
	_finish_round_timeline()  # drop anything the authored encounter still holds
	_handy_stop()  # the device would otherwise keep playing into the transition
	_autoblow_stop()
	# Extract the name here in GDScript where Dictionary access is reliable,
	# then pass it explicitly so C# never needs to look up the key itself.
	var _cur: Dictionary = GameState.CurrentRound()
	var _cur_name: String = _cur.get("name", "") as String
	# Use the effective length captured at round start — a pool round's own
	# length_ms is 0 (its media lives in entries; the chosen one was swapped in).
	GameState.LogRound(_cur, _cur_name, _active_round_length_ms, skipped, _restarts_of_this_round)
	_restarts_of_this_round = 0  # logged: no longer a round under way
	_this_round_counted_as_strokerless = false

	# Append to the GDScript-side round-name log (see _ready). EndScreen reads
	# this directly, avoiding any potential C#→GDScript Dictionary marshalling
	# quirks for the name string.
	var _names: PackedStringArray = (
		GameState.get_meta("_round_names", PackedStringArray()) as PackedStringArray
	)
	_names.append(_cur_name)
	GameState.set_meta("_round_names", _names)
	# A skipped round banks nothing: the partial score is discarded rather than added, so
	# LastRoundScore still reports the last round actually played (score-based forks read it).
	# Neither does an aftercare round: the score froze when the player gave in.
	if skipped or _finishing:
		ScoreService.DiscardRound()
	else:
		ScoreService.EndRound()
	FunscriptPlayer.Stop()
	# Capture coin modifiers BEFORE _exit_boss_mode clears the boss-effect list:
	# a "Fortune" boon (coin_jackpot) and a "Greed"/"Pauper" curse (coin_penalty)
	# both live there, alongside any active shop jackpot.
	var jackpot_factor: float = 1.0
	var penalty_factor: float = 1.0
	for fx: Dictionary in InventoryService.GetActiveEffects():
		match fx.get("kind", ""):
			"coin_jackpot":
				jackpot_factor *= float(fx.get("factor", 1.0))
			"coin_penalty":
				penalty_factor *= float(fx.get("factor", 1.0))
	# Endure-payout: a resolvable effect round carried to the end without cleansing
	# pays its endure_reward bonus. Captured before _exit_boss_mode clears the flag.
	var endure_reward: int = 0
	if _effect_resolvable and not _effect_resolved:
		var nr: Dictionary = JourneyData.normalize_effect_round(GameState.CurrentRound())
		endure_reward = int(nr.get("endure_reward", 0))
	# Tear down boss / effect state (modifiers, lockout, frames) if active. Hold the HUD first:
	# this clears a Fog effect, and the restore must land under the transition rather than in
	# front of the player.
	_hud_held_for_transition = true
	_exit_boss_mode()

	var coins: int = GameState.CurrentRound().get("coins", 0)
	coins = roundi(coins * jackpot_factor)
	# Greed/Pauper curse: coins reduced (captured above, before effects cleared).
	coins = roundi(coins * penalty_factor)
	# Consume the item coin effects so each activation settles exactly one round's payout (they don't
	# expire on a timer — see InventoryService._MakeActiveEffect). Boss-round Fortune/Greed already went
	# with _exit_boss_mode above; ConsumeEffects only touches the player-activated _active list.
	InventoryService.ConsumeEffects("coin_jackpot")
	InventoryService.ConsumeEffects("coin_penalty")
	# Endure reward: bonus for carrying a curse to the end (on top of the round
	# coins, so it survives a Greed penalty).
	coins += endure_reward
	# Skipping forfeits everything the round would have paid: coins, the endure bonus, and the
	# item reward. _exit_boss_mode still ran above, so no effect leaks into the next round.
	#
	# A pass that is about to be REPLAYED forfeits the same things, for a different reason: the strokes
	# were real and still count toward the run's score (banked above), but paying a node out once per
	# attempt would make a five-attempt boss the most lucrative thing in a journey to keep losing to.
	# The pass that ends the fight — won or lost — pays.
	if not skipped and not replaying:
		# Bestow the round's counters at its END (see GameState.EnterCurrent) — the node is still
		# current here (Advance runs inside the transition below). A skipped/finished round banks
		# nothing, so its counters are forfeited alongside the coins and item reward.
		GameState.ApplyCurrentNodeCounters()
		_grant_coins(coins)
		if endure_reward > 0:
			_show_toast("✦  CURSE ENDURED  +♦ %d" % endure_reward)
		# Optional item reward — granted when the round ends (parity with storyboards). Read
		# from `_cur` (still current — Advance happens inside the transition).
		_grant_item(str(_cur.get("award_item", "")))

	# A boss still standing with attempts left replays this same node — reloading WITHOUT Advance(),
	# which is the path a resume already takes, so every pass is a clean round load rather than a seek
	# back through a clip that is already playing (§13.2). Decided at the top of this function.
	#
	# Ahead of the end-screen gate: a boss on the journey's LAST node with attempts left is still an
	# unfinished fight, and ending the run there made the final boss the one boss that could never be
	# fought twice.
	if replaying:
		await _transition_swap(_load_current_item)
		return

	if GameState.IsLastRound():
		_transition_to_end_screen()
		return
	# Progressive baking: if the NEXT video round is still PENDING, the swap must not even start —
	# its fade-out would expose the dead still frame behind the wait image. Cut hard to black, wait
	# there, and only then swap normally. Index without -1: we are still ON the old round, so the
	# next video round carries exactly GameState.RoundNumber. Only the abort signal is acted on — a
	# round that FAILS while we wait is entered by Advance() and skipped by the gate in
	# _load_current_round.
	if RandomizerBaker.round_state(GameState.RoundNumber) == RandomizerBaker.RoundState.PENDING:
		var next_state: int = await _wait_for_baked_round(GameState.RoundNumber)
		if next_state == RandomizerBaker.RoundState.PENDING:
			return  # session was cancelled while we waited — no swap, the scene is going away
		# Black continuity: the wait image is gone, and the old (faded-out) frame must not flash
		# before the swap has built its own black. This line lives at the call site, NOT in
		# _wait_for_baked_round — there it would never be taken back on the _ready path, because
		# nothing else drives the transition overlay (layer 100) there.
		_node_transition.shut_now()
	await _transition_swap(
		func() -> void:
			GameState.Advance()
			_load_current_item()
	)


# Fade-to-black → hold → run swap → fade-from-black. Used at every sequence
# boundary so transitions feel intentional instead of jump-cut. The transition
# overlay lives on a high-layer CanvasLayer, so it always sits above shop /
# storyboard / fork screens that may be added/removed during the swap.
func _transition_swap(swap_action: Callable) -> void:
	_colour_the_cover()  # in the style of the node being left

	# The cover closes, and the clip's sound dies away under it: the safety net for round-end paths that never
	# ran their own tail fade (skipped, FINISHed, routed off by a checkpoint). Under a fade the picture goes to
	# black in step with the cover, which is indistinguishable from the cover alone; under a wipe, an iris or a
	# dissolve the cover closes over the picture as it is. Either way the clip is dark and silent once it is
	# shut, so nothing but black is underneath from here on.
	await _node_transition.close()

	# The cover now hides the whole screen — including any overlay we're leaving.
	# Overlays deliberately don't free themselves (see _show_*_screen), so they
	# stay visible and go under the cover instead of vanishing and flashing the
	# play area behind them. Free it now, unseen.
	_free_current_overlay()

	# Hide the HUD under the cover so it can't flash in at full opacity when the
	# cover opens; it's faded back in below once we land on a round.
	_hud.modulate.a = 0.0

	# Hold shut, then run the swap so the next round's video loads behind the cover. The clip flag is
	# cleared first so only a clip THIS swap loads counts as new — one started outside a transition
	# (a boss intro's BEGIN) would otherwise make the next fork or shop wait out the full cap.
	await get_tree().create_timer(TRANSITION_HOLD_TIME).timeout
	_awaiting_new_clip = false
	swap_action.call()
	# The screen is fully covered, so the cover can change to the style of the node arrived at unseen.
	_colour_the_cover()

	# Hold the cover shut until the next round's video actually has a frame, so opening
	# never reveals the bare background between rounds.
	await _await_video_ready()

	# The cover opens. Only when the swap actually landed on a playing video (a fresh round's clip) is the
	# clip brought up with it — a no-video round or a fork/shop/storyboard leaves _video idle/silent, and
	# nothing should move properties nobody is watching or listening to. This is the ONE place that both
	# resets the incoming clip to its silent starting point and brings it back up, so _begin_round /
	# _load_video never need their own copy of this logic.
	await _node_transition.open(_video.is_playing())

	# A round opens with the bar away. The gates (fork / shop / storyboard / checkpoint) cover the
	# screen and own their own UI.
	if not (
		GameState.CurrentItemType()
		in ["fork", "shop", "storyboard", "checkpoint", "loop_start", "loop_end"]
	):
		_begin_round_with_the_bar_away()


# Waits until the video player has produced a frame (or a short cap elapses), so
# a round transition doesn't reveal the background before the video renders.
# Returns immediately when no video is playing and none was just loaded (no-video rounds / overlays).
#
# The texture size is a weak signal for the FFmpeg decoder: its output texture is allocated (and
# cleared) at load, before any frame exists, so the check passes at once and the black used to lift
# onto an empty or not-yet-current picture. GDScript can't see the decoder's frame count, so once the
# texture reports a size the hold continues for a few process frames: enough for the decode threads to
# present the first frame at the (possibly just seeked) position on any clip that isn't stalled. The
# head-of-clip fade then rises from black over it, so anything still catching up is hidden under the
# ramp rather than shown.
#
# A clip _load_video has JUST handed over is waited for until it has really opened. On a boss replay
# the swap returns before playback has begun, and this used to see "not playing" and return at once:
# the black lifted onto the previous attempt's last frame (the player still draws it until the new
# decoder presents one), and a start-of-clip region then skipped with a visible dip because the black
# was already going. So a new clip must be playing and, on a round with a timeline, know its length —
# the scheduler builds on the length, and its first tick is what decides a start-of-clip region. With
# the black still opaque that skip is instant (see _jump_playhead_to), and a landing it moved to gets
# its own settle frames before anything is shown.
func _await_video_ready() -> void:
	var new_clip: bool = _awaiting_new_clip
	_awaiting_new_clip = false
	if not new_clip and not _video.is_playing():
		return
	for _i in 90:  # ~1.5s cap so a stalled or failed decode never hangs the fade
		if _video_has_opened(new_clip):
			break
		await get_tree().process_frame
	var before_settle: float = _video.stream_position
	for _i in VIDEO_READY_SETTLE_FRAMES:
		await get_tree().process_frame
	if new_clip and _video.stream_position - before_settle > VIDEO_READY_JUMP_SECS:
		for _i in VIDEO_READY_SETTLE_FRAMES:
			await get_tree().process_frame


func _video_has_opened(new_clip: bool) -> bool:
	var tex: Texture2D = _video.get_video_texture()
	if tex == null or tex.get_size().x <= 0.0:
		return false
	if not new_clip:
		return true
	if not _video.is_playing():
		return false
	return _timeline_data.is_empty() or _video.get_stream_length() > 0.0


# Frees the overlay we're transitioning away from. Called from _transition_swap
# once the black is opaque, so the overlay dims into the black instead of
# vanishing and exposing the play area. No-op for round-to-round transitions.
func _free_current_overlay() -> void:
	if is_instance_valid(_current_overlay):
		_current_overlay.queue_free()
	_current_overlay = null


# ---------------------------------------------------------------------------
# Journey map — read-only GraphView of the authored graph with a "you are here"
# marker. Opened on demand: the HUD ◇ MAP button, the M key, or the map button on
# a shop / storyboard / interactive-fork overlay. Availability is authored per
# journey (_map_enabled); a journey can hide it to keep its layout a surprise.
# ---------------------------------------------------------------------------


# Builds the persistent map (hidden) on its own CanvasLayer, plus the HUD map
# button. Self-contained: reads the journey accent locally. Skipped entirely when
# the author has disabled the map for this journey — _map_view stays null, so
# _open_map_viewer no-ops and the overlay map buttons aren't shown.
# Pushes the journey's map backdrop STACK (if any) onto a map GraphView — always fully visible beneath the
# (possibly fogged) nodes, layered in order. Placement rides GameState.Journey, matching the editor exactly.
func _apply_map_backdrop_to(view: Node) -> void:
	var stack: Array = GameState.Journey.get("map_backdrops", [])
	if stack.is_empty():
		return
	var render: Array = []
	for e: Variant in stack:
		var b: Dictionary = e
		var img: Image = JourneyData.load_image_smart(str(b.get("path", "")))
		if img == null:
			continue
		(
			render
			. append(
				{
					"texture": ImageTexture.create_from_image(img),
					"offset": b.get("offset", Vector2.ZERO),
					"scale": float(b.get("scale", 1.0)),
					"opacity": float(b.get("opacity", 0.6)),
					"rotation": float(b.get("rotation", 0.0)),
				}
			)
		)
	view.set_backdrops(render)


func _build_map() -> void:
	if not _map_enabled:
		return
	var accent: Color = UITheme.PURPLE_BRIGHT

	var layer: CanvasLayer = CanvasLayer.new()
	layer.layer = 2  # above TransitionLayer (1) and the overlays, so the map sits on top
	add_child(layer)
	_map_layer = layer

	_map_overlay = Control.new()
	_map_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	_map_overlay.visible = false
	layer.add_child(_map_overlay)

	var backdrop: ColorRect = ColorRect.new()
	backdrop.set_anchors_preset(Control.PRESET_FULL_RECT)
	backdrop.color = Color(0.0, 0.0, 0.0, 0.85)
	backdrop.mouse_filter = Control.MOUSE_FILTER_STOP  # block clicks reaching the game
	_map_overlay.add_child(backdrop)

	# Under a journey's style the map sits in a panel of it. Resolved once, when the journey's map is built.
	var look: JourneyStyle = _journey_look()
	var in_a_panel: bool = MapStyle.sits_in_a_panel(look)
	accent = MapStyle.marker_colour(look, accent)
	if in_a_panel:
		_map_overlay.add_child(_make_map_panel(look, false))

	_map_view = GraphViewScene.instantiate()
	_map_view.map_mode = true
	_map_view.journey_look = look
	_map_view.set_anchors_preset(Control.PRESET_FULL_RECT)
	_map_view.offset_top = 56
	_map_view.offset_bottom = -16
	_map_view.offset_left = 16
	_map_view.offset_right = -16
	_map_overlay.add_child(_map_view)
	_map_view.set_marker_color(accent)
	# Render the map from the journey GRAPH (the same DAG the runtime walks). Edges show the real
	# flow — including authored skips / converges / islands the old nested render couldn't draw —
	# so there's no separate redirect overlay any more. Format-2 journeys carry the author's node
	# positions; legacy (migrated) ones don't, so seed the layout the same way the editor does.
	# Copy the nodes first so seeding never mutates GameState.Journey.
	var map_graph: Dictionary = {
		"start": str(GameState.Journey.get("start", "")),
		"nodes": (GameState.Journey.get("nodes", {}) as Dictionary).duplicate(true),
	}
	# A choice only for players with a sequel they don't have: left off when hidden, marked when locked.
	JourneySequel.map_without_missing_choices(map_graph, _choices_missing_their_sequel)
	# Loops are hidden on the player map by default — splice the markers out so the flow reads clean.
	# The author opts in per journey to reveal them.
	if not _show_loops_on_map:
		JourneyGraph.strip_loop_markers(map_graph)
	for nid: String in map_graph["nodes"]:
		if not (map_graph["nodes"][nid] as Dictionary).has("pos"):
			GraphLayout.seed_positions(map_graph)  # any node missing a pos → seed the whole graph
			break
	_map_view.minigame_lookup = MiniGameLibrary.name_lookup(GameState.Journey.get("minigames", []))
	_map_view.set_graph(map_graph)
	_apply_map_backdrop_to(_map_view)

	var title: Label = Label.new()
	title.text = "◇  JOURNEY MAP"
	HudStyle.make_heading(title, MapStyle.title_colour(look, accent), look)
	title.add_theme_font_size_override("font_size", 18)
	title.position = Vector2(22, 16)
	title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if in_a_panel:
		title.position.x += MAP_TITLE_INSET
	if not look.is_apps_own:
		_map_overlay.add_child(title)

	var hint: Label = Label.new()
	hint.text = "DRAG TO PAN  ·  SCROLL TO ZOOM  ·  ESC TO CLOSE"
	hint.add_theme_color_override(
		"font_color", HudStyle.on_plate(look.quiet_words(UITheme.DARK_TEXT), look)
	)
	hint.add_theme_font_size_override("font_size", 11)
	hint.position = Vector2(24, 39)
	hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if in_a_panel:
		hint.position.x += MAP_TITLE_INSET
		# The frame is drawn over the map, so a node panned to the panel's edge passes under it.
		_map_overlay.add_child(_make_map_panel(look, true))
	if not look.is_apps_own:
		_map_overlay.add_child(hint)

	_map_close_btn = Button.new()
	_map_close_btn.text = "✕ CLOSE"
	_map_close_btn.focus_mode = Control.FOCUS_NONE
	_map_close_btn.pressed.connect(_close_map_viewer)
	if look.is_apps_own:
		_map_view.offset_top = UITheme.HEADER_HEIGHT
		_map_overlay.add_child(_make_map_header(title, hint))
	else:
		HudStyle.style_bar_button(_map_close_btn, look.second, look, UITheme.MAGENTA)
		_map_close_btn.anchor_left = 1.0
		_map_close_btn.anchor_right = 1.0
		_map_close_btn.offset_left = -132
		_map_close_btn.offset_right = -16
		_map_close_btn.offset_top = 14
		_map_close_btn.offset_bottom = 48
		_map_overlay.add_child(_map_close_btn)

	# HUD map button, inserted before the inventory button.
	var map_btn: Button = Button.new()
	map_btn.text = "◇ MAP"
	map_btn.focus_mode = Control.FOCUS_NONE
	map_btn.tooltip_text = "View the journey map (M)"
	HudStyle.style_bar_button(map_btn, look.second, look, UITheme.PURPLE_BRIGHT)
	_centre_bar_button_letters(map_btn)
	_hud_map_btn = map_btn
	_hud_layout.add_child(map_btn)
	_hud_layout.move_child(map_btn, _inv_btn.get_index())
	map_btn.pressed.connect(_on_map_pressed)
	map_btn.mouse_entered.connect(_show_hud)


func _on_map_pressed() -> void:
	if _map_open:
		_close_map_viewer()
	else:
		_open_map_viewer()


func _open_map_viewer() -> void:
	if _map_open or _map_view == null:
		return
	_map_open = true
	# Suspend the underlying overlay's input so a click/key meant for the map can't
	# leak through to it (shop/storyboard handle raw _input, which a backdrop's
	# mouse_filter does NOT block). The map's own modal handling stays in GameLoop.
	_set_overlay_input_enabled(false)
	_map_close_btn.visible = true
	if _map_fog:
		# Fog of war (author opt-in): re-render the map for the current discovery (refreshed each open so
		# newly-played nodes appear). set_fog defers its relayout — and that relayout frees the marker —
		# so place the marker / centre AFTER it settles. Overlay stays hidden until then, so no flash.
		_map_view.set_fog(true, GameState.DiscoveredNodes(), _map_fog_reveal)
		call_deferred("_finish_open_map_viewer")
	else:
		_finish_open_map_viewer()


# The app's own map has the header every app screen has: its name, how to move about it, and CLOSE in plain
# words. A journey's style keeps the map's name and CLOSE on the map itself, inside its frame.
func _make_map_header(title: Label, hint: Label) -> Control:
	var strip: PanelContainer = PanelContainer.new()
	var strip_box: StyleBoxFlat = UITheme.header_box()
	strip_box.content_margin_left = MAP_HEADER_PAD_X
	strip_box.content_margin_right = MAP_HEADER_PAD_X
	strip.add_theme_stylebox_override("panel", strip_box)
	strip.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	strip.custom_minimum_size.y = UITheme.HEADER_HEIGHT
	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 16)
	strip.add_child(row)
	UITheme.style_heading(title, 20)
	UITheme.style_label(hint, UITheme.TEXT_HINT, 12, true)
	hint.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for words: Label in [title, hint]:
		words.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(words)
	UITheme.style_button_quiet(_map_close_btn)
	_map_close_btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(_map_close_btn)
	return strip


# Marker + centre + fade-in for the open map. Split out so the fog path can run it after its relayout.
func _finish_open_map_viewer() -> void:
	if not _map_open or _map_view == null:
		return
	# The graph map highlights the current node by its stable id (GameState walks the DAG by id).
	var node_id: String = GameState.CurrentNodeId()
	_map_view.set_marker_at(node_id)
	_map_view.center_on(node_id)
	_map_overlay.modulate.a = 0.0
	_map_overlay.visible = true
	create_tween().tween_property(_map_overlay, "modulate:a", 1.0, 0.18)


func _close_map_viewer() -> void:
	if not _map_open:
		return
	_map_open = false
	# Hand input back to the overlay (shop / storyboard / fork) underneath.
	_set_overlay_input_enabled(true)
	var t: Tween = create_tween()
	t.tween_property(_map_overlay, "modulate:a", 0.0, 0.15)
	await t.finished
	_map_overlay.visible = false


# Suspends or restores the active overlay's input callbacks while the map is open.
# No-op outside an overlay (plain in-round map open) — _current_overlay is null then.
# Also toggles _process so a storyboard/fork auto-advance countdown pauses under the map viewer.
func _set_overlay_input_enabled(enabled: bool) -> void:
	if is_instance_valid(_current_overlay):
		_current_overlay.set_process_input(enabled)
		_current_overlay.set_process_unhandled_input(enabled)
		_current_overlay.set_process(enabled)


func _go_to_menu() -> void:
	_video.stop()
	FunscriptPlayer.Stop()
	_handy_stop()
	_autoblow_stop()
	# In a test play, "back to menu" (button or Esc) returns to the builder the
	# preview was launched from, not the main menu.
	if _test_mode:
		_exit_test_to_builder()
		return
	# Progressive baking: the session is over — stop the background bake. The run folder stays put
	# (marker included) and is cleared by the next generate or the next app start.
	if RandomizerBaker.active():
		RandomizerBaker.session_ended()
	# Quitting mid-journey is an abandoned run — unless we already accounted for
	# this run (completed it, or left via Save & Quit to resume later).
	if not _run_accounted:
		if _finishing:
			_record_run(false, _finish_rounds_done, _finish_rounds_total)  # left during aftercare
		else:
			_record_run(false)
	Transition.change_scene("res://scenes/main/Main.tscn")


# Called from every "journey finished" exit site. Wipes the save file so the
# next time the player opens the journey it offers a fresh start instead of
# a stale Resume button pointing at a completed run.
func _transition_to_end_screen() -> void:
	# A test play has no results screen — reaching the end just returns to the
	# builder. Crucially, skip the save delete: a preview must never touch a
	# real player's run-save for this journey.
	if _test_mode:
		_exit_test_to_builder()
		return
	# Progressive baking: the session is over — stop the background bake. The run folder stays put
	# (marker included) and is cleared by the next generate or the next app start.
	if RandomizerBaker.active():
		RandomizerBaker.session_ended()
	if _finishing:
		# "I came" ended this run, whatever aftercare played since: it records like a quit at the round
		# given in at — never a completion — and leaves the finished run a sequel continues from alone,
		# so giving up cannot replace it.
		_record_run(false, _finish_rounds_done, _finish_rounds_total)
		GameState.set_meta(
			"_run_gave_in",
			{"title": _finish_title, "round": _finish_rounds_done, "total": _finish_rounds_total}
		)
	else:
		_record_run(true)  # completed run → scoreboard
		_capture_completion_carryover()  # the finished run a sequel can continue from
	JourneySaveService.delete_save(GameState.Journey.get("folder_name", ""))
	if not _finishing:
		var next_part: Dictionary = _sequel_to_go_straight_into()
		if not next_part.is_empty():
			_go_straight_into(next_part)
			return
	_leave_for_the_end_screen()


# The sequel a finished run goes straight into (SequelStart.sequel_that_goes_straight_on), or {}. Not when the
# player has a run saved in it: going on would replace that run, so the end screen offers ▶ CONTINUE TO instead,
# which asks first (the owner's call, 2026-11-20). Only a sequel that continues from the ending this run reached:
# the run's record, just kept (_capture_completion_carryover), says which.
func _sequel_to_go_straight_into() -> Dictionary:
	var finished_id: String = str(GameState.Journey.get("journey_id", ""))
	var sequel: Dictionary = SequelStart.sequel_that_goes_straight_on(
		finished_id,
		SettingsService.get_journeys_dir(),
		JourneySaveService.read_carryover(finished_id),
		GameState.Journey
	)
	if sequel.is_empty() or JourneySaveService.has_save(str(sequel.get("folder_name", ""))):
		return {}
	return sequel


# GO STRAIGHT ON: the sequel follows as the next node would, with no end screen between (this run is already
# recorded). The cover closes over this journey's last node in its look, the sequel's run starts behind it
# (SequelStart.start_continued), and the sequel opens the cover over its first node (_arrived_under_a_cover).
func _go_straight_into(sequel: Dictionary) -> void:
	if _leaving_for_the_end_screen:
		return
	_leaving_for_the_end_screen = true
	# Read before the sequel's run starts: from then on the journey in effect is the sequel.
	var cover_colour: Color = TransitionStyle.cover_colour(
		StyleInEffect.for_screen(_style_at_this_node)
	)
	_colour_the_cover()
	await _node_transition.close()
	# This run's scoreboard rank is for its end screen, which is skipped: left behind, a later end screen
	# (the sequel's, or any journey's after the player leaves for the menu) would celebrate it.
	var run_rank: Variant = GameState.get_meta("_run_rank", null)
	if GameState.has_meta("_run_rank"):
		GameState.remove_meta("_run_rank")
	# The player held Esc through the close: they are on their way to the menu, and the sequel must not start
	# (its handshake would be left for whatever journey is played next).
	if _exiting or not is_inside_tree():
		return
	if not SequelStart.start_continued(sequel, GameState.Journey):
		# The sequel's file can't be read (its page says why): this journey's end screen, as without it,
		# rank and all.
		if run_rank != null:
			GameState.set_meta("_run_rank", run_rank)
		_hand_the_end_screen_its_run()
		GameState.set_meta(TransitionStyle.END_SCREEN_COVER_META, true)
		Transition.change_scene_under_a_cover(END_SCREEN_SCENE, cover_colour)
		return
	GameState.set_meta(TransitionStyle.NEXT_PART_COVER_META, true)
	Transition.change_scene_under_a_cover(GAME_LOOP_SCENE, cover_colour)


# The sequel's side of going straight on: opens the cover it arrived under over its first node, as
# _transition_swap opens it over the node it lands on.
func _open_the_cover_over_the_first_node() -> void:
	_colour_the_cover()  # in the style of the node arrived at
	await _await_video_ready()
	await _node_transition.open(_video.is_playing())


# Hands the screen over to the end screen. Under a style the cover closes over the last node as it does between
# nodes, in the look of the place being left, and the end screen opens one in its place
# (EndScreen._open_the_cover_the_run_closed). With no style in effect it is the app's own fade, as it always was.
func _leave_for_the_end_screen() -> void:
	if _leaving_for_the_end_screen:
		return
	_leaving_for_the_end_screen = true
	_hand_the_end_screen_its_run()
	var look: JourneyStyle = StyleInEffect.for_screen(_style_at_this_node)
	if look.is_apps_own:
		Transition.change_scene(END_SCREEN_SCENE)
		return
	_colour_the_cover()
	await _node_transition.close()
	GameState.set_meta(TransitionStyle.END_SCREEN_COVER_META, true)
	Transition.change_scene_under_a_cover(END_SCREEN_SCENE, TransitionStyle.cover_colour(look))


# Gives a run that continues from the earlier journey what its author chose to carry over
# (JourneySequel.carried_start): coins, score, flags, counters and items. Called after the run's state has
# been reset and before its first node loads, so a fork at the start already sees them. The carried score
# is added as a bonus, not as a round, so the end screen's round-by-round list is the sequel's own.
func _give_the_run_its_carried_start(carried_start: Dictionary) -> void:
	if carried_start.is_empty():
		return
	if carried_start.has("coins"):
		CoinService.SetBalance(int(carried_start["coins"]))
	if int(carried_start.get("score", 0)) > 0:
		ScoreService.AddBonusScore(int(carried_start["score"]))
	var flags: Array = carried_start.get("flags", [])
	if not flags.is_empty():
		GameState.SeedFlags(flags)
	var counters: Dictionary = carried_start.get("counters", {})
	if not counters.is_empty():
		GameState.SeedCounters(counters)
	for owned: Variant in carried_start.get("inventory", []):
		if owned is Dictionary:
			InventoryService.AddItem(str((owned as Dictionary).get("id", "")))


# On finishing a journey, keeps its end state under the journey's id, so a sequel can continue from it
# with coins, score, items, flags and counters (JourneySequel). A later finished run replaces it. Skipped
# for a journey with no id to keep it under. The payload is the run-state part of a save, plus where the
# run ended (JourneySequel.finished_on): `reached_node`, its title, and the journey's revision.
func _capture_completion_carryover() -> void:
	# A test play from the builder is not a finished run a sequel could continue from.
	if _test_mode:
		return
	var journey: Dictionary = GameState.Journey
	var base_id: String = str(journey.get("journey_id", ""))
	if base_id == "":
		return
	var score_data: Dictionary = ScoreService.CaptureSaveData()
	var payload: Dictionary = {
		"coins": CoinService.Balance,
		"score": score_data.get("score", 0),
		"total_actions": score_data.get("strokes", 0),
		"inventory": InventoryService.CaptureSaveData(),
	}
	payload.merge(GameState.CaptureSaveData())  # current_node, flags, counters, discovered, pool clips
	# The node the run ended on. Not `current_node`: that is "" once a storyboard, shop or open fork
	# choice ends the run, and a sequel starts according to this (JourneySequel.start_node_for).
	payload.merge(
		JourneySequel.finished_on(
			journey, str(GameState.ReachedNode), int(GameState.ReachedChoice)
		),
		true
	)
	# Every part of the series this run went through, this one last: a sequel continued from this finished
	# run lists them on its end screen.
	payload[RunParts.CARRYOVER_KEY] = _earlier_parts + [_this_part_as_played()]
	JourneySaveService.write_carryover(base_id, payload)


# This journey's part of the run, as its end screen shows it (RunParts.record). A run that began here takes
# its part number from the journeys installed; a continued run is the part after the one it continued.
func _this_part_as_played() -> Dictionary:
	var journey: Dictionary = GameState.Journey
	var part: int = RunParts.next_part_number(_earlier_parts)
	if _earlier_parts.is_empty():
		var own_link: Variant = journey.get("sequel_link", {})
		part = RunParts.part_number(
			own_link if own_link is Dictionary else {},
			SequelStart.installed_links(SettingsService.get_journeys_dir())
		)
	return RunParts.record(
		part,
		journey,
		GameState.CapturePlayLog(),
		ScoreService.GetRoundBreakdowns(),
		Array(GameState.get_meta("_round_names", PackedStringArray()) as PackedStringArray),
		GameState.get_meta("_route_trail", []) as Array
	)


# What the end screen is handed across the scene change, on both ways to it: the rounds this run restarted
# and the parts of the series it went through before this journey.
func _hand_the_end_screen_its_run() -> void:
	GameState.set_meta(RUN_RESTARTS_META, _restarts_this_run)
	GameState.set_meta(ScoreboardService.RUN_STROKERLESS_ROUNDS_META, _strokerless_rounds_this_run)
	GameState.set_meta(RunParts.END_SCREEN_META, _earlier_parts)


# Records this run's outcome to the journey's local scoreboard. `completed` is
# true when the journey reached the end screen, false for an abandoned (quit)
# run — which logs the score-so-far and how far the player got. No-op in test
# mode; sets _run_accounted so a later menu exit can't double-record. `rounds_done` / `rounds_total`
# (≥ 0) override where the run is said to have stopped — "I came" records the round it was pressed in,
# not wherever its aftercare ended up.
func _record_run(completed: bool, rounds_done: int = -1, rounds_total: int = -1) -> void:
	_run_accounted = true
	if _test_mode:
		return
	var folder: String = GameState.Journey.get("folder_name", "")
	if folder.is_empty():
		return
	# Persist the nodes reached this run into the journey's permanent discovered set (drives the mystery
	# preview's reveal). Accumulates across every run, completed or abandoned.
	ScoreboardService.merge_discovered(folder, GameState.DiscoveredNodes())
	var total: int = rounds_total if rounds_total >= 0 else GameState.TotalRounds()
	var reached: int = total
	if not completed:
		reached = clampi(rounds_done if rounds_done >= 0 else GameState.RoundNumber, 0, total)
	var rank: int = (
		ScoreboardService
		. add_run(
			folder,
			{
				"score": ScoreService.TotalScore,
				"completed": completed,
				"rounds_done": reached,
				"rounds_total": total,
				"assisted": GameState.MiniGameAssisted,
				"continued": _continued_run,
				# Rounds played again after a device dropped (RESTART ROUND), and what the run was played
				# on: runs compare only on the same app and the same journey.
				"restarts": _restarts_this_run,
				"strokerless_rounds": _strokerless_rounds_this_run,
				"restarted_rounds":
				ScoreboardService.restarted_rounds(
					GameState.GetPlayLog(), _restarts_of_this_round, _name_of_the_round_under_way()
				),
				"app_version": UpdateService.current_version(),
				"journey_revision": _journey_revision(),
			}
		)
	)
	# The end screen's high-score flash reads this (completed runs only —
	# an abandoned run's rank is never celebrated).
	if completed:
		GameState.set_meta("_run_rank", rank)


# The name of the round on screen, for a run that ends before the round is logged.
func _name_of_the_round_under_way() -> String:
	return str(GameState.CurrentRound().get("name", ""))


# The revision of the journey being played (JourneyRelease), or 0 for one never given a revision.
func _journey_revision() -> int:
	var release: Variant = GameState.Journey.get("release", {})
	if release is Dictionary:
		return int((release as Dictionary).get("revision", 0))
	return 0


# Returns from a test play to the builder, reloading the same journey so the
# author lands back on the graph they launched from. The journey was saved
# before the test started, so the on-disk state the builder reloads is exactly
# what was being edited — no in-memory state needs to be carried across.
func _exit_test_to_builder() -> void:
	_video.stop()
	FunscriptPlayer.Stop()
	JourneyBuilder.edit_journey = _test_return_journey
	JourneyBuilder.returning_from_a_test = true
	Transition.change_scene("res://scenes/journey_builder/JourneyBuilder.tscn")


# Top-center "TEST MODE" indicator shown for the duration of a test play, so the
# author always knows this is a preview and how to leave it.
func _show_test_banner() -> void:
	var text: String = "▶  TEST MODE  —  →  SKIP ROUND (KEEP REWARDS)  ·  ESC TO EXIT"
	if _test_seed_score > 0 or _test_seed_coins > 0:
		text += "    (SEED  %d PTS / ♦ %d)" % [_test_seed_score, _test_seed_coins]
	var banner: Label = Label.new()
	banner.text = text
	banner.add_theme_color_override("font_color", UITheme.AMBER)
	banner.add_theme_font_size_override("font_size", 16)
	banner.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	banner.anchor_left = 0.0
	banner.anchor_right = 1.0
	banner.offset_top = 12
	banner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(banner)


# ---------------------------------------------------------------------------
# Save / Resume
# ---------------------------------------------------------------------------


# Writes a save for the current journey at the start of the current round.
# Used by both the checkpoint banner's "Save & Quit" button and the save_now
# inventory item. Returns true on success.
#
# Save point semantics: whatever round the player is *currently in* is the
# resume point. We don't preserve mid-round position — the player restarts
# the current round from action 0 on resume. This keeps the save model
# simple and predictable (you replay the round you were doing).
func _write_journey_save() -> bool:
	# Real saves are disabled during a test play — a preview must never write a
	# run-save (the Safe Word item and checkpoint Save & Quit both route here).
	if _test_mode:
		return false
	var journey: Dictionary = GameState.Journey
	var folder_name: String = journey.get("folder_name", "")
	if folder_name == "":
		push_warning("GameLoop: cannot save — journey has no folder_name")
		return false

	# Stitch together one payload from each service that owns part of the run.
	# Inventory carries through; active effects do NOT (clean modifier slate
	# on resume — see InventoryService.LoadFromSave for the rationale).
	var score_data: Dictionary = ScoreService.CaptureSaveData()
	var payload: Dictionary = {
		"coins": CoinService.Balance,
		"score": score_data.get("score", 0),
		"total_actions": score_data.get("strokes", 0),
		"inventory": InventoryService.CaptureSaveData(),
		"round_names": GameState.get_meta("_round_names", PackedStringArray()) as PackedStringArray,
		"route_trail": GameState.get_meta("_route_trail", []),
		# Every finished round and the log of what was played, so the end screen of the resumed run
		# lists the whole run with each round's own numbers.
		"score_record": score_data,
		"play_log": GameState.CapturePlayLog(),
		"continued": _continued_run,
		"restarts": _restarts_this_run,
		"run_id": _run_id,
		"strokerless_rounds": _strokerless_rounds_this_run,
		"restarts_of_round": _restarts_of_this_round,
		"earlier_parts": _earlier_parts,
	}
	# GameState owns the graph-native position fields (current_node,
	# rounds_entered, flags, discovered) — merge them in under their own names so
	# LoadFromSave finds them. (Re-keying these through the old tree-model names
	# sequence_index/sequence/fork_depth silently dropped them, which reset every
	# resume to the journey start and lost pre-save flags + fog discovery.)
	payload.merge(GameState.CaptureSaveData())
	# Persist discovery on Save & Quit too, so a run left mid-way still reveals what it reached.
	ScoreboardService.merge_discovered(folder_name, GameState.DiscoveredNodes())
	return JourneySaveService.write_save(folder_name, payload)


# Triggered by the checkpoint banner's "Save & Quit" button (also by the
# save_now item — both flow through here). Writes the save, then returns to
# the catalogue with the same cleanup as a regular Back-to-Menu.
func _on_save_and_quit() -> void:
	# In test mode there's no real save to write; just leave (back to the builder).
	if _test_mode:
		_go_to_menu()
		return
	var ok: bool = _write_journey_save()
	if not ok:
		push_warning("GameLoop: save failed — returning to menu without saving")
	# Saved for resume — this isn't an abandoned run, so don't let the menu exit
	# log it to the scoreboard.
	_run_accounted = true
	_go_to_menu()


# Triggered when the save_now utility item is consumed. Unlike the checkpoint
# banner's Save & Quit, the run keeps going — the item just writes a save the
# player can return to later. Boss-round lockout is enforced by the inventory
# panel which disables item use during bosses, so we don't need to check
# round type here.
# skip_round item: end this round here, paying nothing. Routed through the normal round-end so
# every teardown still happens (boss/effect state, funscript stop, the Handy stop, the play log
# and the transition) — only the payouts are skipped. Guarded against firing while a non-round
# item is on screen: the inventory is reachable from shops and storyboards too.
func _on_skip_item_used() -> void:
	if str(GameState.CurrentItemType()) != "round":
		_show_toast("✕  NOTHING TO SKIP")
		return
	_video.stop()
	# A funscript-only round is driven by _end_timer, not the video clock — leave it running and
	# it would end the NEXT round early.
	_end_timer.stop()
	_show_toast("⏭  ROUND SKIPPED")
	_on_round_ended(true)


# Test mode only: finish the current round NOW and pay out its rewards (coins / items / counters), then
# advance — so QCing a long journey doesn't mean watching every video end to end. Unlike the Bail Out
# skip (no payout), this ends the round as if COMPLETED so downstream nodes see the grants.
func _on_test_skip_round() -> void:
	if not _test_mode or _round_ended_guard:
		return
	if str(GameState.CurrentItemType()) != "round":
		return
	_video.stop()
	_end_timer.stop()  # funscript-only rounds run on the end timer, not the video clock
	_show_toast("⏭  ROUND COMPLETED (TEST)")
	_on_round_ended(false)  # false = completed → grants this round's rewards


func _on_save_item_used() -> void:
	if _test_mode:
		_show_toast("✕  SAVING DISABLED IN TEST")
		return
	var ok: bool = _write_journey_save()
	_safe_words_used_this_round += 1
	if ok:
		_show_toast("✓  PROGRESS SAVED")
	else:
		_show_toast("✕  SAVE FAILED")


# A player-visible counter changed → transient top-right pop. A counter the journey never marked
# shown — including every undeclared one — fires the signal and displays nothing: it gates
# silently. The persistent value list lives in the inventory panel.
func _on_counter_changed(name: String, value: int, delta: int) -> void:
	if name in _shown_counters:
		_show_counter_pop(name, value, delta)


# Lowest free vertical slot for a counter pop, so simultaneous changes STACK instead of overlapping.
# A slot is held for the pop's lifetime and released in _show_pop; freeing the lowest means a
# vanished pop's row is reused top-down (no reflow of the survivors — they hold their place).
func _alloc_counter_pop_slot() -> int:
	var i: int = 0
	while _counter_pop_slots.has(i):
		i += 1
	_counter_pop_slots[i] = true
	return i


# A counter changed: "BELT  +1  → 3". The colour mode's gain colour for a gain, its loss colour for a
# loss (green and magenta when no mode is set); the sign says which either way.
func _show_counter_pop(name: String, value: int, delta: int) -> void:
	_show_pop(
		JourneyData.counter_display_name(_journey_counters, name),
		"%+d" % delta,
		"→ %d" % value,
		UITheme.PAIR_GAIN if delta >= 0 else UITheme.PAIR_LOSS
	)


# Coins awarded: "COINS  +♦ 25  → ♦ 140". Rewards used to land silently, so the only clue was
# the HUD number ticking — easy to miss mid-round.
func _grant_coins(amount: int) -> void:
	if amount <= 0:
		return
	CoinService.AddCoins(amount)
	_show_pop("COINS", "+♦ %d" % amount, "→ ♦ %d" % CoinService.Balance, UITheme.AMBER)


# Grants an item and announces it. Returns false when the id no longer resolves (deleted from
# the registry after authoring) — the caller stays silent rather than showing a misleading pop.
func _grant_item(item_id: String) -> bool:
	if item_id == "":
		return false
	var data: Dictionary = InventoryService.GetItemData(item_id)
	if data.is_empty():
		return false
	InventoryService.AddItem(item_id)
	_show_pop("✦ RECEIVED", str(data.get("name", item_id)).to_upper(), "", UITheme.CYAN)
	return true


# The high CanvasLayer that carries reward pops above full-screen overlays (shop / intro cards, all on
# layer 0) so a chip is never hidden behind one. Layer 3 — above the transition (1) and map (2), below
# the exit-hold (4). Created lazily.
func _ensure_pop_layer() -> CanvasLayer:
	if _pop_layer == null or not is_instance_valid(_pop_layer):
		_pop_layer = CanvasLayer.new()
		_pop_layer.layer = 3
		add_child(_pop_layer)
	return _pop_layer


# Slides a chip in from the right, holds, slides out. Non-blocking. Parented to a high CanvasLayer so it
# stays above full-screen overlays (the HUD hides during play). `tail` may be "" for a two-part chip.
func _show_pop(title: String, detail: String, tail: String, accent: Color) -> void:
	var slot: int = _alloc_counter_pop_slot()

	var pop: PanelContainer = PanelContainer.new()
	pop.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var s: StyleBoxFlat = StyleBoxFlat.new()
	s.bg_color = Color(
		UITheme.PANEL_BG_DEEP.r, UITheme.PANEL_BG_DEEP.g, UITheme.PANEL_BG_DEEP.b, 0.92
	)
	s.border_color = accent
	s.set_border_width_all(1)
	s.set_corner_radius_all(UITheme.PANEL_RADIUS)
	s.set_content_margin_all(10)
	var look: JourneyStyle = _journey_look()
	pop.add_theme_stylebox_override("panel", HudStyle.pop_box(accent, look, s))
	# What the pop is about, what happened, and what it comes to: the style's text, the accent of what happened
	# and its quiet text, each readable on the plate. In the app's own look: white, the accent and grey.
	var title_colour: Color = HudStyle.on_plate(look.text, look)
	var detail_colour: Color = HudStyle.on_plate(accent, look)
	var tail_colour: Color = HudStyle.on_plate(look.quiet_words(UITheme.DARK_TEXT), look)

	# One RichTextLabel, not a row of separate Labels. The title carries a symbol glyph (✦/♦) that
	# resolves through a taller fallback font, so as sibling Labels the title and the item name
	# centred on different baselines and looked misaligned. A single line shares one baseline;
	# BBCode colours the spans. "[" in a dynamic string is escaped so an item name can't be read
	# as markup.
	var text_lbl: RichTextLabel = RichTextLabel.new()
	text_lbl.bbcode_enabled = true
	text_lbl.fit_content = true
	text_lbl.scroll_active = false
	text_lbl.autowrap_mode = TextServer.AUTOWRAP_OFF
	text_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	text_lbl.add_theme_font_size_override("normal_font_size", 13)
	var bb: String = (
		"[color=#%s]%s[/color]  [color=#%s]%s[/color]"
		% [
			title_colour.to_html(false),
			title.to_upper().replace("[", "[lb]"),
			detail_colour.to_html(false),
			detail.to_upper().replace("[", "[lb]"),
		]
	)
	if tail != "":
		bb += (
			"  [color=#%s]%s[/color]"
			% [tail_colour.to_html(false), tail.to_upper().replace("[", "[lb]")]
		)
	text_lbl.text = bb
	pop.add_child(text_lbl)

	_ensure_pop_layer().add_child(pop)
	await get_tree().process_frame  # let it size before we place it
	if not is_instance_valid(pop):
		_counter_pop_slots.erase(slot)
		return
	var screen_w: float = get_viewport_rect().size.x
	var off_x: float = screen_w + 8.0  # off-screen right
	var target_x: float = screen_w - pop.size.x - 16.0
	# Stack downward from below the HUD bar, one row per slot.
	pop.position = Vector2(off_x, COUNTER_POP_BASE_Y + slot * COUNTER_POP_STEP)
	pop.modulate.a = 0.0

	var tin: Tween = create_tween().set_parallel(true)
	tin.tween_property(pop, "position:x", target_x, 0.35).set_trans(Tween.TRANS_BACK).set_ease(
		Tween.EASE_OUT
	)
	tin.tween_property(pop, "modulate:a", 1.0, 0.25)
	await tin.finished
	await get_tree().create_timer(COUNTER_POP_HOLD_SECS).timeout
	if not is_instance_valid(pop):
		_counter_pop_slots.erase(slot)
		return
	var tout: Tween = create_tween().set_parallel(true)
	tout.tween_property(pop, "position:x", off_x, 0.3).set_ease(Tween.EASE_IN)
	tout.tween_property(pop, "modulate:a", 0.0, 0.3)
	await tout.finished
	_counter_pop_slots.erase(slot)
	if is_instance_valid(pop):
		pop.queue_free()


# Brief auto-dismissing notification used after the save_now item fires. Keeps
# the player in the round instead of pulling them into a modal.
func _show_toast(text: String, hold: float = 1.6) -> void:
	var toast: PanelContainer = PanelContainer.new()
	toast.mouse_filter = Control.MOUSE_FILTER_IGNORE
	toast.anchor_left = 0.5
	toast.anchor_right = 0.5
	toast.anchor_top = 0.0
	toast.anchor_bottom = 0.0
	toast.grow_horizontal = Control.GROW_DIRECTION_BOTH
	toast.offset_top = 70  # below the device-warning banner

	# In the app's own look: the dark card every notice over the video sits on, inside an amber line.
	var plain: StyleBoxFlat = UITheme.overlay_card_box(UITheme.AMBER)
	plain.content_margin_left = TOAST_PAD_X
	plain.content_margin_right = TOAST_PAD_X
	plain.content_margin_top = TOAST_PAD_Y
	plain.content_margin_bottom = TOAST_PAD_Y
	var look: JourneyStyle = _journey_look()
	toast.add_theme_stylebox_override("panel", HudStyle.toast_box(look, plain))

	var lbl: Label = Label.new()
	lbl.text = text
	UITheme.style_label(lbl, UITheme.WHITE_SOFT, 13, true)
	if look.is_apps_own:
		lbl.add_theme_font_override("font", UITheme.button_font())
	StylePanel.reletter(lbl, HudStyle.on_plate(look.text, look), look)
	toast.add_child(lbl)
	add_child(toast)

	# Hold, then fade out (default ~2s total; callers with an actionable message pass a longer hold).
	var tween: Tween = create_tween()
	tween.tween_interval(hold)
	tween.tween_property(toast, "modulate:a", 0.0, 0.4)
	tween.finished.connect(func() -> void: toast.queue_free())


func _on_options_pressed() -> void:
	if _options_open:
		return
	_options_open_over_a_hold = _device_hold
	# From the device card over a game, it is the hold that has stopped the game, and the hold that lets it go.
	_options_open_over_a_game = _current_overlay is MiniGameScreen and not _device_hold
	if _options_open_over_a_game:
		(_current_overlay as MiniGameScreen).stand_still()
	_count_in_ends_ms = 0  # a count under way starts again, whole, when Options closes
	_video.paused = true
	FunscriptPlayer.Pause()
	_options_open = true  # counts as an active pause for the score penalty
	# Freeze the active-effect clock while the Options overlay is open.
	InventoryService.SetPaused(true)
	_handy_pause()
	_autoblow_pause()
	_update_muffle()  # before add_child so the overlay sits above the dim
	var opts: Control = OptionsScene.instantiate()
	opts.overlay_mode = true
	opts.tree_exiting.connect(_on_options_closed)
	add_child(opts)


func _on_options_closed() -> void:
	_options_open = false
	_options_open_over_a_hold = false
	var was_over_a_game: bool = _options_open_over_a_game
	_options_open_over_a_game = false
	_update_muffle()
	# Only resume if the round was not separately paused via the pause button —
	# in that case the effect clock must stay frozen until the player resumes. Nor while the round is
	# held for a dropped device: that hold resumes it, when the device is back.
	if was_over_a_game:
		# The round's video and script stay stopped under the game, as they were; only the game carries on.
		InventoryService.SetPaused(false)
		if _current_overlay is MiniGameScreen:
			(_current_overlay as MiniGameScreen).carry_on()
	elif not _paused and not _device_hold:
		_video.paused = false
		FunscriptPlayer.Resume()
		InventoryService.SetPaused(false)
		_handy_resume()
		_autoblow_resume()
	# The routing may have changed in Options, or a device been reconnected there: work out again which
	# devices this run is routed to, and the banner follows.
	_route_device_health()
	if _device_hold:
		_next_stroker_try_ms = 0  # try at once: it may have been reconnected in Options
	# Beat-bar visibility setting may have toggled — create or destroy the bar
	# to match the new state without requiring the user to exit the journey.
	_refresh_beat_bar_visibility()
	# JOURNEY STYLES may have been turned on or off in Options. Not while the journey itself is closing, which
	# also takes the Options overlay with it: there is nothing left to restyle then.
	if not is_queued_for_deletion():
		_follow_the_players_style_choice()
	# Stroke range / delay may have changed in Options — re-sync the Quick Settings drawer if open.
	if is_instance_valid(_session_panel):
		_session_panel.resync()


# ---------------------------------------------------------------------------
# Pause / HUD
# ---------------------------------------------------------------------------


func _toggle_pause() -> void:
	# The round "I came" ended is past pausing, and one held for a device is stopped already.
	if _finish_tearing_down or _device_hold:
		return
	# A "Restless" curse forbids pausing this round.
	if _curse_no_pause and not _paused:
		_show_toast("✕  RESTLESS — CAN'T PAUSE")
		return
	_set_paused(not _paused)


# Pauses or resumes everything the round drives — video, end timer, scripts, device, effect clock —
# with no curse check: the "I came" card stops play through here too, and it isn't a rest.
func _set_paused(on: bool) -> void:
	if on == _paused:
		return
	_paused = on
	_video.paused = _paused
	_end_timer.paused = _paused  # funscript-only rounds end on this timer, not the video clock
	# Freeze the active-effect clock while paused — or for the whole round under a
	# Lingering boon, so unpausing doesn't restart the countdown.
	InventoryService.SetPaused(_paused or _effect_lingering)
	if _paused:
		FunscriptPlayer.Pause()
		_pause_btn.text = "> RESUME"
		_handy_pause()
		_autoblow_pause()
	else:
		FunscriptPlayer.Resume()
		_pause_btn.text = "⏸ PAUSE"
		_handy_resume()
		_autoblow_resume()
	_update_muffle()


# ---------------------------------------------------------------------------
# The Handy (direct WiFi stroke)
# ---------------------------------------------------------------------------

# The Handy plays the round's script via Handy's v3 HSP streaming API — see
# HandyService. GameLoop feeds the point buffer ahead of the video clock and
# starts/pauses/resumes/stops around it; FunscriptPlayer keeps running
# deviceless for scoring, the beat bar, and any routed vibes. Stroke-modifying
# effects therefore never reach this device (disclosed in Options + run-start toast).
var _handy_active: bool = false  # stroke target is the Handy (evaluated per round)
var _handy_ready: bool = false  # this round's HSP session is live


func _handy_stroke_selected() -> bool:
	return SettingsService.get_stroke_target() == DeviceRouting.HANDY_TARGET


# One-time journey-start sync for Handy WiFi: run the full clock handshake up front (behind a themed
# overlay) so round 1 starts clean, confirm the device is live with a quick stroke, and only then let the
# journey begin. No-op unless the Handy is the stroker with a key and isn't already synced; never BLOCKS
# play — an unreachable device just falls through to deviceless, same as a round would. Skipped in test mode.
func _handy_journey_sync_gate() -> void:
	if _test_mode or not _handy_stroke_selected() or not HandyService.has_key():
		return
	if HandyService.is_connected_ok():
		return  # already synced (e.g. CONNECT pressed in Options) — nothing to wait for

	var overlay: ColorRect = ColorRect.new()
	overlay.color = Color(0.0, 0.0, 0.0, 0.82)
	overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	overlay.mouse_filter = Control.MOUSE_FILTER_STOP  # swallow clicks while we sync
	add_child(overlay)

	var center: CenterContainer = CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	overlay.add_child(center)

	var vb: VBoxContainer = VBoxContainer.new()
	vb.add_theme_constant_override("separation", 14)
	center.add_child(vb)

	var title: Label = Label.new()
	title.text = "GETTING THE HANDY READY"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	UITheme.style_label(title, UITheme.CYAN, 22, true)
	vb.add_child(title)

	var status: Label = Label.new()
	status.text = "● Syncing with the device…"
	status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	UITheme.style_label(status, UITheme.WHITE_SOFT, 14, false)
	vb.add_child(status)

	var ok: bool = await HandyService.connect_and_sync()
	if ok:
		status.text = "✓ Connected"
		status.add_theme_color_override("font_color", UITheme.SUCCESS)
		await HandyService.test_stroke()  # a quick buzz so you can feel it's live
		await get_tree().create_timer(0.7).timeout
	else:
		status.text = "✕ Not reachable — playing without the Handy"
		status.add_theme_color_override("font_color", UITheme.STATUS_ERROR)
		await get_tree().create_timer(1.4).timeout
	overlay.queue_free()


# Per-round setup: reachability/clock sync → load the script as HSP points →
# open a session and start streaming at the current video position → apply the
# stroke range. Any failure drops to a toast; the round plays without the device.
func _handy_begin_round(fs_path: String) -> void:
	_handy_active = _handy_stroke_selected()
	_handy_ready = false
	if not _handy_active or fs_path == "":
		return
	# ensure_ready reuses the cached session clock-sync — only the FIRST round (or after a long gap) pays the
	# full ~9-call handshake; later rounds skip straight to setup+play, so the device starts near-instantly.
	if not await HandyService.ensure_ready():
		_show_toast("✕  THE HANDY IS UNREACHABLE — CHECK KEYS / WIFI", 5.0)
		_device_dropped(DeviceHealth.HANDY_ID, HandyService.why_unreachable())
		return
	HandyService.load_actions(JourneyData.read_funscript_actions(fs_path))
	# Bake in this round's active stroke effects (boss/curse modifiers are added
	# synchronously before this await resolves, so they're present here).
	HandyService.set_effects(
		InventoryService.GetActiveEffects(), SettingsService.get_home_position()
	)
	# Pass a live position source (not a snapshot): HandyService reads it AFTER /hsp/setup so the anchor and
	# server_time line up — the video keeps advancing during the setup round-trip, and a stale snapshot here
	# is what left the device ~1s behind for the round.
	if not await HandyService.start(_handy_video_ms):
		# Not counted as a drop: this also happens for a round whose script is empty or unreadable.
		_show_toast("✕  HANDY SYNC FAILED — ROUND PLAYS WITHOUT IT", 5.0)
		return
	_handy_ready = true
	_device_heard_from(DeviceHealth.HANDY_ID)
	# The setup above takes network round-trips; a pause that landed meanwhile found _handy_ready false
	# and couldn't reach the device, so honour it now rather than leave the Handy stroking behind it.
	if _paused or _device_hold:
		_handy_pause()
	await HandyService.set_slider(SettingsService.get_range_min(), SettingsService.get_range_max())


# The live video clock in ms — passed to HandyService.start so it can read the anchor at play-send time.
func _handy_video_ms() -> int:
	return int(_video.stream_position * 1000.0)


# Active stroke effects changed mid-round (item activated / expired, cleanse,
# boss add) — rebuild the transformed stream and flush-refeed the device from
# the current position so the change reaches the Handy (lands a fraction of a
# second later via the flush). No-op unless the Handy is the live stroker.
func _handy_effects_changed() -> void:
	if not _handy_ready:
		return
	HandyService.set_effects(
		InventoryService.GetActiveEffects(), SettingsService.get_home_position()
	)
	HandyService.seek(int(_video.stream_position * 1000.0))


# Tops up the HSP buffer ahead of the video clock — called from _process while
# the Handy drives this round. Fire-and-forget + self-throttled in HandyService.
func _handy_feed() -> void:
	if _handy_ready and _video.is_playing() and not _video.paused:
		HandyService.feed(int(_video.stream_position * 1000.0))


func _handy_pause() -> void:
	if _handy_ready:
		HandyService.pause()


func _handy_resume() -> void:
	# Re-anchor to the video clock rather than a bare /hsp/resume. Pause/resume aren't
	# simultaneous with the device (each command is a network round-trip), so a plain resume
	# leaves the device drifted by that latency; seeking to the current position wipes it.
	if not _handy_ready:
		return
	if HandyService.is_override_active() and _override_bundle != null:
		# An override owns the device — seek() is suppressed, so re-anchor its OWN stream to the
		# override clock instead (start_override is replace-safe: it keeps the round stash).
		HandyService.start_override(_override_bundle.main, _override_immune, _override_ms)
	else:
		HandyService.seek(int(_video.stream_position * 1000.0))


func _handy_stop() -> void:
	# Always call stop(): it clears any prewarmed-but-unused session flag and only sends /hsp/stop when the
	# device is actually playing, so it's safe even on a round that never engaged the Handy.
	HandyService.stop()


# ---------------------------------------------------------------------------
# Autoblow Ultra / Vacuglide (cloud stroke)
# ---------------------------------------------------------------------------

# AutoblowService plays the round's whole script, uploaded at round start and started on the video clock.
# Pause / resume / seek re-anchor it to the video; effects and the stroke range re-upload it. FunscriptPlayer
# keeps running deviceless for scoring and the beat bar, as with the Handy. Only offered where
# AutoblowService.available() (the editor, or the experimental project setting).
var _autoblow_ready: bool = false  # this round's script is playing on the device
var _autoblow_beginning: bool = false  # the round is being started on it now (an upload takes seconds)


func _autoblow_stroke_selected() -> bool:
	return (
		SettingsService.get_stroke_target() == DeviceRouting.AUTOBLOW_TARGET
		and AutoblowService.available()
	)


# Checks the device once before the journey starts, so round 1 doesn't pay for finding its cluster. Never blocks
# play: an unreachable device just leaves the journey deviceless, with a toast.
func _autoblow_journey_check() -> void:
	if _test_mode or not _autoblow_stroke_selected() or not AutoblowService.has_token():
		return
	if not await AutoblowService.ensure_ready():
		_show_toast("✕  THE AUTOBLOW IS UNREACHABLE — CHECK THE TOKEN / WIFI", 5.0)
		return
	# It answered as the journey opened: it has worked in this run, so a drop from here on is held for,
	# also when the journey opens on a storyboard or a game and a round is a long way off.
	if is_inside_tree():
		_device_heard_from(DeviceHealth.AUTOBLOW_ID)


# Per round: upload the script (effects and range baked in) and start it where the video is by then. Any failure
# drops to a toast and the round plays without the device.
func _autoblow_begin_round(fs_path: String) -> void:
	_autoblow_ready = false
	if not _autoblow_stroke_selected() or fs_path == "" or _autoblow_beginning:
		return
	_autoblow_beginning = true
	await _autoblow_start_the_round(fs_path)
	_autoblow_beginning = false


func _autoblow_start_the_round(fs_path: String) -> void:
	AutoblowService.load_actions(JourneyData.read_funscript_actions(fs_path))
	AutoblowService.set_effects(
		InventoryService.GetActiveEffects(), SettingsService.get_home_position()
	)
	if not await AutoblowService.start(_handy_video_ms):
		_show_toast("✕  AUTOBLOW SYNC FAILED — ROUND PLAYS WITHOUT IT", 5.0)
		_device_dropped(DeviceHealth.AUTOBLOW_ID, DeviceHealth.REASON_UNKNOWN)
		return
	_autoblow_ready = true
	if _paused or _device_hold:  # a pause that landed during the upload couldn't reach the device yet
		_autoblow_pause()


func _autoblow_effects_changed() -> void:
	if not _autoblow_ready:
		return
	AutoblowService.set_effects(
		InventoryService.GetActiveEffects(), SettingsService.get_home_position()
	)
	AutoblowService.reload()


func _autoblow_pause() -> void:
	if _autoblow_ready:
		AutoblowService.pause()


# Starts the script again where the video is (or where the override is, while one owns the device).
func _autoblow_resume() -> void:
	if not _autoblow_ready:
		# The round began without it, or it dropped, and it has been connected again since (in Options,
		# say): the round is started on it from nothing, as a round's start does.
		if AutoblowService.is_connected_ok() and not AutoblowService.is_override_active():
			_autoblow_begin_round(_round_script_path)
		return
	if AutoblowService.is_override_active() and _override_bundle != null:
		AutoblowService.start_override(_override_bundle.main, _override_immune, _override_ms)
	else:
		AutoblowService.seek(int(_video.stream_position * 1000.0))


func _autoblow_stop() -> void:
	_autoblow_ready = false
	AutoblowService.stop()


# ---------------------------------------------------------------------------
# Override items — device takeover coordinator
# ---------------------------------------------------------------------------
# Owns the source-agnostic OverrideSession (see OVERRIDE_ITEMS_DESIGN.md): when an override item is
# activated, load its funscript bundle, seize both device paths (FunscriptPlayer + HandyService), tick
# the session each frame on its OWN clock, and hand control back — re-anchoring to the live video
# position — when it completes. Replace-on-reactivate; cut at round end.

var _override_session: OverrideSession = OverrideSession.new()
var _override_bundle: OverrideBundle = null
var _override_immune: bool = false
var _override_item_name: String = ""  # shown on the HUD override chip while active


# The override's own elapsed-ms clock — passed to HandyService.start_override so its stream stays ahead
# of the OVERRIDE position (not the video), and fed each frame while active.
func _override_ms() -> int:
	return _override_session.position_ms()


# An override item was activated. Load its bundle and seize the device on its own clock; a second
# activation REPLACES the running one (the device paths keep their round stash). No-op if the item or
# its funscript is missing.
func _on_override_activated(item_id: String) -> void:
	var item: Dictionary = InventoryService.GetItemData(item_id)
	if item.is_empty():
		return
	var bundle: OverrideBundle = _load_override_bundle(item)
	if bundle == null or bundle.is_empty():
		return
	_begin_override(
		bundle, bool(item.get("immune_to_effects", false)), str(item.get("name", "")), "item"
	)


# Seizes the device with `bundle` on its own clock. The takeover is source-agnostic by design — an
# inventory item and a boss-timeline ATTACK differ only in what they pass here — so both triggers share
# this one path and any future one gets it for free. A second call REPLACES the running takeover (the
# device paths keep their round stash).
func _begin_override(
	bundle: OverrideBundle, immune: bool, display_name: String, source: String
) -> void:
	_override_bundle = bundle
	_override_immune = immune
	_override_item_name = display_name  # names the HUD override chip while it runs
	_override_session.begin(bundle, _override_immune, source)
	_override_points = []  # the stroke meter rebuilds these from the new bundle on its next frame
	FunscriptPlayer.BeginOverride(bundle.main, bundle.axes, bundle.vibes, _override_immune)
	if _handy_ready:
		HandyService.start_override(bundle.main, _override_immune, _override_ms)
	if _autoblow_ready:
		AutoblowService.start_override(bundle.main, _override_immune, _override_ms)


# Loads an override item's funscript bundle from its `scripts` map ({main, axes{name:path},
# vibes{ch:path}}). Paths are read as-is (absolute / res:// / already resolved by the scanner); a
# missing file yields an empty channel, so a bad reference degrades to a shorter/empty bundle.
func _load_override_bundle(item: Dictionary) -> OverrideBundle:
	var scripts: Dictionary = item.get("scripts", {})
	# The trim window (if any) lifts the same section out of every channel, so an author can reuse a slice
	# of a favourite script; an untrimmed override passes through unchanged.
	var trim: Dictionary = item.get("trim", {})
	var main: Array = JourneyData.apply_override_trim(
		JourneyData.read_funscript_actions(str(scripts.get("main", ""))), trim
	)
	var axes: Dictionary = {}
	for axis_name: Variant in scripts.get("axes", {}):
		var pts: Array = JourneyData.apply_override_trim(
			JourneyData.read_funscript_actions(str(scripts["axes"][axis_name])), trim
		)
		if not pts.is_empty():
			axes[str(axis_name)] = pts
	var vibes: Dictionary = {}
	for channel: Variant in scripts.get("vibes", {}):
		var pts: Array = JourneyData.apply_override_trim(
			JourneyData.read_funscript_actions(str(scripts["vibes"][channel])), trim
		)
		if not pts.is_empty():
			vibes[int(channel)] = pts
	# How long it plays: longer than the (trimmed) script repeats it, shorter cuts it off, none plays it
	# once as it always did.
	return OverrideBundle.from_channels(main, axes, vibes).played_for(int(item.get("play_ms", 0)))


# Per-frame while an override owns the device: advance its clock, keep the Handy buffer fed on that
# clock, and hand control back when the bundle finishes.
func _tick_override(delta: float) -> void:
	# is_playing() stays true while the video is PAUSED, so gate the clock on _video.paused — the
	# override freezes with the game (in lockstep with the C# free-run, which Pause() also halts).
	_override_session.set_paused(_video.paused)
	var event: String = _override_session.tick(int(delta * 1000.0))
	if _handy_ready and not _video.paused:
		HandyService.feed(_override_session.position_ms())
	if event == OverrideSession.EVENT_COMPLETED:
		_end_override()


# The override finished: restore both device paths to the round and re-anchor to where the video is
# NOW (it kept playing underneath).
func _end_override() -> void:
	var live_sec: float = _video.stream_position
	FunscriptPlayer.EndOverride(live_sec)
	if _handy_ready:
		HandyService.stop_override(int(live_sec * 1000.0))
	if _autoblow_ready:
		AutoblowService.stop_override(int(live_sec * 1000.0))
	_override_bundle = null
	_override_item_name = ""


# Cuts any override in progress at a round boundary (the "cut at round end" rule). The device paths
# also self-clean on the next round's load/stop, but resetting the session here keeps state tidy.
func _cancel_override() -> void:
	if _override_session.is_active():
		_override_session.cut()
		_end_override()


# ---------------------------------------------------------------------------
# Boss timeline — the authored encounter (BOSS_ROUND_DESIGN)
#
# A round may carry an authored `timeline`: events placed on the video's clock. The rules for WHAT
# fires when live in RoundTimelineScheduler (pure, unit-tested); this section only applies what it
# decides. A round without one behaves exactly as it always has — the whole subsystem stays asleep.
# ---------------------------------------------------------------------------

# The round's authored timeline ({} = none, which is the normal case).
var _timeline_data: Dictionary = {}

# Built lazily on the first frame the video's length is known — end-anchored events cannot resolve
# without it. Null while there is nothing to drive.
var _timeline_scheduler: RoundTimelineScheduler = null

# Presentation for the encounter, created on demand and torn down with the round.
var _cue_layer: BossCueLayer = null
var _audio_cues: BossAudioCues = null


# The cue layer sits between the video and the HUD: over the picture, under the bar, so a portrait or a
# full-screen flash never buries the round's own readouts.
func _ensure_cue_layer() -> BossCueLayer:
	if is_instance_valid(_cue_layer):
		return _cue_layer
	_cue_layer = BossCueLayer.new()
	add_child(_cue_layer)
	move_child(_cue_layer, _hud.get_index())
	return _cue_layer


func _ensure_audio_cues() -> BossAudioCues:
	if is_instance_valid(_audio_cues):
		return _audio_cues
	_audio_cues = BossAudioCues.new()
	add_child(_audio_cues)
	# The node never writes the video's volume itself — the GameLoop owns that property (clip fades,
	# pause muffle, the override handover all move it), so a second writer would fight them. It asks,
	# and this applies the request on top of whatever the round is already doing.
	_audio_cues.duck_changed.connect(_on_cue_duck_changed)
	return _audio_cues


# ── Replacement audio (a round's own sound in place of the video's) ──

# A muted bus the video's sound is sent to while a replacement plays. The video's volume is left alone, so
# everything that moves it (fades, the Silence modifier, a narration duck) still does, and the replacement
# copies it.
const SILENCED_VIDEO_BUS: String = "VideoSilenced"
# How far the replacement may be from where the video is before it is put back, in seconds. Wide enough
# that the audio clock's own steps never trip it, narrow enough that a seek is followed at once.
const REPLACEMENT_AUDIO_DRIFT_SECS: float = 0.25
var _replacement_audio: AudioStreamPlayer = null


# Plays the file at `path` in place of the round video's sound; "" (or a file that cannot be read) goes
# back to the video's own sound. Called for every round before its video loads.
func _set_replacement_audio(path: String) -> void:
	var stream: AudioStream = JourneyAudio.load_from_file(path)
	if stream == null:
		if path != "":
			push_warning("GameLoop: could not read the replacement audio at %s" % path)
		if _replacement_audio != null:
			_replacement_audio.stop()
			_replacement_audio.stream = null
		if _video.bus == SILENCED_VIDEO_BUS:
			_video.bus = SensoryFX.VIDEO_FX_BUS
		return
	# Looped by the stream itself, so a track shorter than the video repeats without a gap.
	JourneyAudio.set_loop(stream, true)
	if _replacement_audio == null:
		_replacement_audio = AudioStreamPlayer.new()
		# The bus the video's sound normally uses, so the audio modifiers and the video volume act on it.
		_replacement_audio.bus = SensoryFX.VIDEO_FX_BUS
		add_child(_replacement_audio)
	_replacement_audio.stop()
	_replacement_audio.stream = stream
	if AudioServer.get_bus_index(SILENCED_VIDEO_BUS) == -1:
		var index: int = AudioServer.bus_count
		AudioServer.add_bus(index)
		AudioServer.set_bus_name(index, SILENCED_VIDEO_BUS)
		AudioServer.set_bus_mute(index, true)
	_video.bus = SILENCED_VIDEO_BUS


# Keeps the replacement with the video: paused whenever the video is, as loud as the video is, and at the
# video's place (wrapped round the track's length), so a pause, a seek, a loop or a restart needs no call of
# its own.
func _tick_replacement_audio() -> void:
	if _replacement_audio == null or _replacement_audio.stream == null:
		return
	if not _video.is_playing() or _video.paused:
		_replacement_audio.stream_paused = true
		return
	_replacement_audio.volume_db = _video.volume_db
	var length: float = _replacement_audio.stream.get_length()
	var wanted: float = _video.stream_position
	if length > 0.0:
		wanted = fposmod(wanted, length)
	if not _replacement_audio.playing:
		_replacement_audio.play(wanted)
	_replacement_audio.stream_paused = false
	var drift: float = absf(_replacement_audio.get_playback_position() - wanted)
	if length > 0.0:
		drift = minf(drift, length - drift)  # either way round the loop
	if drift > REPLACEMENT_AUDIO_DRIFT_SECS:
		_replacement_audio.seek(wanted)


# A narration cue asked the rest of the mix to step back (or released it). Applied as an offset from
# the round's normal level rather than an absolute, so a fade or a muffle already in progress survives.
func _on_cue_duck_changed(factor: float) -> void:
	_cue_duck_db = BossAudioCues.duck_db(factor)
	if _video.is_playing() and not _video.paused:
		_video.volume_db = _cue_duck_db


# Current ducking offset in dB (0 = no duck). Kept so the level can be re-applied after anything else
# rewrites the video's volume.
var _cue_duck_db: float = 0.0

# ── Encounter framing (BOSS_ROUND_DESIGN §3.5) ───────────────────────────────
#
# Three cheap dressings that carry most of the "this is a FIGHT" feeling without any reactive state:
# the round's progress bar re-skinned as a draining HP bar, a phase banner, and a per-phase tint on the
# boss frame. The HP bar is PURELY COSMETIC — it shows the same number the progress bar always showed,
# just inverted and dressed, because round progress already IS damage dealt.


# Where each phase cuts the health bar, as the 0..1 damage fraction the HUD draws its divisions from.
# Taken straight from the phase's health point, so a division marks exactly the moment its banner fires
# — the bar and the fight cannot drift apart the way they did when phases ran on the clock.
func _phase_fractions(full_ms: int) -> Array:
	if full_ms <= 0 or not bool(_timeline_data.get("phase_ticks", true)):
		return []
	var out: Array = []
	for phase: Dictionary in RoundTimeline.resolved_phases(_timeline_data, full_ms):
		out.append(1.0 - float(phase["resolved_hp_at"]))
	return out


# The boss HUD: a named, draining health bar under the HUD bar, with the phase line beneath it. Built
# only for a timeline round that asks for it, and freed with the round.
var _hp_bar_active: bool = false
# The encounter's name / health / phase chrome. Lives in BossHud so the timeline editor's preview can
# show the author the SAME chrome their cues have to sit around, rather than a lookalike.
var _boss_hud: BossHud = null


# The encounter's own bar colour, or the default red. A phase without a tint returns HERE rather than to
# the theme's red, so an author who coloured the whole boss green does not get a red stage back the
# moment a phase declines to say anything about colour.
func _boss_bar_color() -> Color:
	return RoundTimeline.bar_color(_timeline_data, UITheme.DANGER)


# Builds the boss HUD and hides the ordinary progress bar — the health bar IS the round's progress,
# shown backwards, so having both would be the same number twice.
func _enable_hp_bar(boss_name: String, phase_marks: Array = [], y: float = -1.0) -> void:
	if _hp_bar_active:
		return
	_hp_bar_active = true
	_progress.visible = false

	_boss_hud = BossHud.new()
	_boss_hud.journey_look = _journey_look()
	# Parented to the ROOT, not the HUD: the HUD fades itself out on idle, and a boss's health has to
	# stay readable for the whole encounter. Added last, so it draws over everything below the
	# transition layer.
	add_child(_boss_hud)
	# A negative y means "whatever the HUD's own default is" — the caller has no encounter to ask.
	var at: float = (
		y if y >= 0.0 else float(_timeline_data.get("hp_bar_y", RoundTimeline.DEFAULT_HP_BAR_Y))
	)
	_boss_hud.setup(boss_name, phase_marks, at, _boss_bar_color())
	_boss_hud.set_attempts(_boss_attempt, RoundTimeline.attempts_shown(_timeline_data))


# Drops the boss HUD and gives the ordinary progress bar back.
func _disable_hp_bar() -> void:
	if not _hp_bar_active:
		return
	_hp_bar_active = false
	_progress.visible = true
	if is_instance_valid(_boss_hud):
		_boss_hud.kill_phase_tween()
		_boss_hud.queue_free()
	_boss_hud = null


# Announces a phase and, when the author gave it one, shifts the boss frame's colour. The banner reuses
# the cue layer so it fades and tears down like any other cue — one presentation path, not two.
func _enter_timeline_phase(phase: Dictionary) -> void:
	if phase.is_empty():
		return
	var label: String = str(phase.get("name", "")).strip_edges()
	if bool(phase.get("banner", false)) and label != "" and is_instance_valid(_boss_hud):
		_boss_hud.show_phase(label)
	# The bar takes the phase's colour too, so a fight that changes character shows it where the player
	# is already watching. A phase with no tint resets to the default rather than inheriting the last
	# one — otherwise a single tinted phase would recolour the whole rest of the round.
	if _hp_bar_active and is_instance_valid(_boss_hud):
		_boss_hud.set_base_tint(RoundTimeline.phase_tint(phase, _boss_bar_color()))
	# The tint rides the existing boss frame rather than adding a second overlay, so the vignette's
	# own climax pulse (_update_boss_frame) keeps working underneath it.
	if phase.has("tint") and _boss_frame != null:
		var tint: Color = RoundTimeline.phase_tint(phase, UITheme.DANGER)
		var style: StyleBox = _boss_frame.get_theme_stylebox("panel")
		if style is StyleBoxFlat:
			(style as StyleBoxFlat).border_color = tint


# Called as a round begins: adopt its timeline, if any. The scheduler itself waits for the video.
func _load_round_timeline(round: Dictionary) -> void:
	_timeline_scheduler = null
	# Pace and item use are per-ROUND, so the previous encounter's must not colour this one's opening.
	_pace_samples.clear()
	_pace_clock = 0.0
	_items_used = 0
	_last_item_kind = ""
	_last_item_id = ""
	_reset_boss_fight()
	# BOSS rounds only. The encounter is authored from the boss panel, so a round switched back to
	# normal/effect should stop playing one — but its timeline is deliberately LEFT ON THE DATA rather
	# than erased, so switching back to boss restores the author's work instead of silently destroying
	# it. (When the editor is surfaced for other round types — §10 — this gate is what widens.)
	if not _is_boss_round:
		_timeline_data = {}
		return
	# Type-checked rather than trusted: the graph loader normalizes a timeline on the way in, but a
	# hand-written journey.json can put anything under the key, and a wrong type here would crash the
	# round rather than degrade to "no encounter".
	var raw: Variant = round.get("timeline", {})
	_timeline_data = raw if raw is Dictionary else {}
	# AFTER the timeline is assigned. Read at the top of this function it saw the PREVIOUS round's data,
	# so a boss being fought again loaded no carried damage and never left attempt one.
	_load_boss_counters()
	# Alternatives are chosen ONCE, here, and baked into the events — so the scheduler, the cue layer,
	# the audio and the device all see ordinary events and none of them needs to know variants exist.
	# The picks are deliberately NOT persisted: a resume replays the current round from the start (see
	# _write_journey_save), so re-rolling is what matches how the rest of the round already resumes.
	if not _timeline_data.is_empty():
		var rng: RandomNumberGenerator = RandomNumberGenerator.new()
		rng.randomize()
		# SEGMENTS are deliberately NOT resolved here. A fork decides the first moment one of its events
		# wants to happen (RoundTimelineScheduler._branch_allows), because a branch chosen at round start
		# would be judging conditions against a player who has not done anything yet — which is the whole
		# point of having conditions. Alternatives are content-only and carry no conditions, so those are
		# still rolled and baked once, here.
		# A restarted round plays the variants it rolled the first time.
		var picks: Dictionary = (
			(_rolls_to_replay["variants"] as Dictionary).duplicate(true)
			if _rolls_to_replay.has("variants")
			else RoundTimeline.roll_variants(_timeline_data, rng)
		)
		_round_rolls["variants"] = picks.duplicate(true)
		_timeline_data = RoundTimeline.apply_variants(_timeline_data, picks)
		# Branches without a rule are drawn as the fight reaches them, from this seed: one draw per round,
		# kept, so a restarted round meets the same ones.
		_timeline_branch_seed = int(_rolls_to_replay.get("branch_seed", rng.randi()))
		_round_rolls["branch_seed"] = _timeline_branch_seed


# Records where the stroke count is now, and forgets anything older than the window.
func _sample_pace(delta: float) -> void:
	_pace_clock += delta
	if (
		not _pace_samples.is_empty()
		and _pace_clock - (_pace_samples[_pace_samples.size() - 1] as Vector2).x < PACE_SAMPLE_SECS
	):
		return
	_pace_samples.append(Vector2(_pace_clock, float(ScoreService.CurrentRoundStrokes)))
	while (
		_pace_samples.size() > 1
		and _pace_clock - (_pace_samples[0] as Vector2).x > PACE_WINDOW_SECS
	):
		_pace_samples.remove_at(0)


# Strokes per minute across the trailing window. Measured over whatever has ACTUALLY elapsed rather
# than against a full window that has not happened yet — otherwise every encounter would open by
# reading the player as motionless and any "they have stopped" branch would fire on the first second.
func _strokes_per_minute() -> float:
	if _pace_samples.size() < 2:
		return 0.0
	var oldest: Vector2 = _pace_samples[0]
	var newest: Vector2 = _pace_samples[_pace_samples.size() - 1]
	var span: float = newest.x - oldest.x
	if span <= 0.05:
		return 0.0
	return (newest.y - oldest.y) / span * 60.0


## What the encounter's conditions read. Sampled fresh each tick and handed INTO the scheduler, which
## never reaches for a service itself — that separation is what keeps the timing rules unit-testable.
##
## Scores and stroke counts are the CURRENT ROUND's, not the run's: a fork asking "are they struggling?"
## means struggling in this fight, and a running total carrying every earlier round answers a different
## question entirely.
func _round_player_state() -> Dictionary:
	var state: Dictionary = RoundTimeline.empty_state()
	state[RoundTimeline.SIGNAL_SCORE] = ScoreService.CurrentRoundScore
	state[RoundTimeline.SIGNAL_SPM] = _strokes_per_minute()
	state[RoundTimeline.SIGNAL_SMALL] = ScoreService.CurrentRoundSmallStrokes
	state[RoundTimeline.SIGNAL_MEDIUM] = ScoreService.CurrentRoundMediumStrokes
	state[RoundTimeline.SIGNAL_LARGE] = ScoreService.CurrentRoundLargeStrokes
	state[RoundTimeline.SIGNAL_ITEMS_USED] = _items_used
	state[RoundTimeline.SIGNAL_LAST_ITEM] = _last_item_kind
	state[RoundTimeline.SIGNAL_LAST_ITEM_ID] = _last_item_id
	state[RoundTimeline.SIGNAL_BOSS_HP] = _boss_health_left()
	state[RoundTimeline.SIGNAL_ATTEMPT] = _boss_attempt
	return state


# How full the boss bar should read. TIME is the original behaviour — round progress inverted, the same
# number the ordinary progress bar shows — and stays the default. SCORE points it at the player instead,
# so the bar empties as they earn, and "empty" becomes something an author hangs a condition on rather
# than a mechanic of its own.
func _damage_fraction(elapsed_fraction: float) -> float:
	if str(_timeline_data.get("hp_source", RoundTimeline.HP_TIME)) != RoundTimeline.HP_SCORE:
		return elapsed_fraction
	return RoundTimeline.damage_fraction(_timeline_data, _boss_damage_total())


# The boss went down. Its authored moment plays over the round that is still on screen, then the round
# ends the ordinary way — it does NOT cut short. The video is the content here; stopping it early as a
# reward would be backwards, and the remaining clip reads as aftermath.
func _win_the_fight() -> void:
	_clear_boss_progress()
	_win_hold_active = true
	await _play_outcome(RoundTimeline.ON_WON)
	_win_hold_active = false
	_apply_outcome_flag("won_flag")
	if _round_end_held_back:
		# The round ended while the win moment was holding. End it now, the way it asked to end; there
		# is no clip left to jump ahead in.
		_round_end_held_back = false
		_on_round_ended(_held_back_end_was_a_skip)
		return
	_jump_after_win()
	# The round is deliberately NOT ended here. The video is the content, and cutting it short as a
	# reward would be backwards — the remaining clip plays as aftermath and the round finishes on its own
	# clock, exactly as it would have if there had been no fight at all. An author who wants the ending
	# sooner says so with a win jump rather than by having the round vanish under the player.


# Skips the clip to wherever the author said a win should land. Optional, and FORWARD ONLY.
#
# A backward jump would re-fire a stretch the encounter has already played and re-anchor the device
# against a clip it has passed — the very thing the fight loop replays whole ROUNDS to avoid (§13.2). The
# funscript re-syncs on its own next frame (see _process); the device and the scheduler are told here.
func _jump_after_win() -> void:
	if _timeline_data.is_empty() or _video == null or _video.stream == null:
		return
	var target: int = RoundTimeline.win_jump_at_ms(
		_timeline_data, int(_video.get_stream_length() * 1000.0)
	)
	if target == RoundTimeline.NO_TIME:
		return
	_jump_playhead_to(target)


# Moves the round's playhead FORWARD, taking the device and the scheduler with it. Shared by the win
# jump and by a region whose rule failed, because both are the same move for different reasons.
#
# Forward only. A backward jump would re-fire a stretch the encounter has already played and re-anchor
# the device against a clip it has passed — which is why the fight loop replays whole ROUNDS (§13.2).
func _jump_playhead_to(target: int) -> void:
	if _video == null or _video.stream == null:
		return
	if target <= int(_video.stream_position * 1000.0):
		return
	# Fade the PICTURE down and move while it is dark. Only the clip: the HUD belongs to the round, and
	# the round is not what is cutting here.
	#
	# The fade back up is queued but abandoned by _move_playhead_to when the jump ended the round —
	# there is nothing to come back to, and lifting the black would show the frames the region existed
	# to hide. The clip then stays dark until the next one starts, where _load_video lifts it.
	#
	# Nothing to fade when nothing is visible: under an opaque transition, or with the clip already
	# black, the 0.4 s fade-down is pure delay — and at round start it was a window in which the
	# transition could clear and show the frame this jump exists to skip. Move immediately instead;
	# the transition's own head-of-clip fade puts the picture back. A skip mid-scene keeps the dip.
	#
	# A landing at (or within a tail fade of) the clip's end ENDS the round instead of resuming it, so
	# it never fades back up. That can't be left to _move_playhead_to's check: the clip does not always
	# report finished inside the seek — landing PAST the end, it reports a frame later — and the fade
	# back up then ran, lifting the clip's last frame into view just before the round transition faded
	# it out again.
	var ends_clip: bool = _landing_ends_clip(target)
	if _node_transition.is_shut() or _node_transition.clip_is_dark():
		if ends_clip:
			_hold_clip_dark()
		_move_playhead_to(target)
		return
	_node_transition.dip_clip(_move_playhead_to.bind(target), not ends_clip)


# Whether a jump to `target` leaves nothing worth showing: at or past the clip's end, or so close to it
# that the tail fade would take the picture straight back down. Unknown length → assume it resumes.
func _landing_ends_clip(target: int) -> bool:
	var length_ms: int = int(_video.get_stream_length() * 1000.0)
	return length_ms > 0 and target >= length_ms - int(CLIP_FADE_TIME * 1000.0)


# Keeps the clip dark from here to the round's end — a fade back up already in flight (from an
# earlier skip in a chain) would otherwise carry on over the landing.
func _hold_clip_dark() -> void:
	_node_transition.cut_clip_dark()


func _move_playhead_to(target: int) -> void:
	if _video == null or _video.stream == null:
		return
	var now: int = int(_video.stream_position * 1000.0)
	if target <= now:
		return
	# The VIDEO moves LAST, and that order is load-bearing.
	#
	# Landing on the end of a clip makes `finished` fire SYNCHRONOUSLY, which runs _on_round_ended to
	# completion right here — teardown, replay decision, transition and the next round's load, all inside
	# this assignment. Anything after it would then be operating on a round that no longer exists: the
	# scheduler seek below ran against the REPLAYED round's scheduler and drove the fresh attempt
	# straight to the old round's end position, so a boss with attempts left appeared to skip its second
	# pass entirely and advance.
	#
	# Telling the scheduler and the device first means the re-entrant end has nothing left to corrupt.
	if _timeline_scheduler != null:
		# seek(), not tick(): everything skipped over counts as already past rather than firing in one
		# burst on the far side of the jump.
		_apply_timeline_decisions(_timeline_scheduler.seek(target, _round_player_state()))
	# The funscript needs the same treatment for the same reason: SyncTo moves only the clock, leaving
	# the keyframe cursor behind, and the next frame would then score every stroke the jump passed over.
	FunscriptPlayer.SeekTo(target / 1000.0)
	HandyService.seek(target)
	if _autoblow_ready:
		AutoblowService.seek(target)
	_video.stream_position = target / 1000.0
	# The round ended inside the line above — the jump landed on the clip's end. Drop the queued fade
	# back up: it would lift the black off exactly the frames the region was gating, and the round
	# transition owns the screen from here. The next clip start puts the picture back.
	if _round_ended_guard:
		_node_transition.keep_clip_from_rising()


# Clears the fight down to a standing start. Safe to call before the round's timeline is known, which is
# exactly why it does not touch the counters.
func _reset_boss_fight() -> void:
	_boss_pass_damage = 0.0
	_boss_score_mark = 0
	_boss_won = false
	_boss_damage_carried = 0
	_boss_attempt = 1
	# Windows do not survive a pass: the round reloads and re-opens whatever its timeline says.
	_boss_stance_windows.clear()
	# Nor do region verdicts: a replay asks again, against whatever the player has done by then.
	_region_verdicts.clear()
	_pending_region_jump = RoundTimeline.NO_TIME
	_boss_stance_shown = ""  # a fresh bar has been told nothing, so the next push must land


# Reads back what earlier passes at this boss achieved. Split from the reset above because it needs the
# round's timeline, and the reset runs before that is known. A fresh boss reads zeros; one being fought
# again reads its wounds back out of the counter, which is what makes a replay a continuation rather
# than a do-over. Kept per NODE so two bosses in a journey never share a health pool.
func _load_boss_counters() -> void:
	if _timeline_data.is_empty():
		return
	_boss_damage_carried = GameState.CounterValue(
		RoundTimeline.damage_counter_key(_boss_progress_id)
	)
	_boss_attempt = maxi(
		1, GameState.CounterValue(RoundTimeline.attempt_counter_key(_boss_progress_id)) + 1
	)
	# She recovers some of the bar between attempts, so a replay can escalate rather than only grind
	# down whatever is left. Applied on LOAD rather than when banking: the counter still records exactly
	# what the player achieved, and only the fight they walk back into is softened.
	var regen: float = clampf(float(_timeline_data.get("attempt_regen_pct", 0.0)), 0.0, 1.0)
	if regen > 0.0 and _boss_attempt > 1:
		var target: int = maxi(1, int(_timeline_data.get("damage_target", 1)))
		_boss_damage_carried = maxi(0, _boss_damage_carried - roundi(regen * float(target)))


# Banks this pass into the counters so the next one starts where it left off, and marks the attempt as
# spent. Called on the way out of a pass that did NOT win.
func _bank_boss_progress() -> void:
	if _timeline_data.is_empty():
		return
	GameState.SetCounterValue(
		RoundTimeline.damage_counter_key(_boss_progress_id), _boss_damage_total()
	)
	GameState.SetCounterValue(RoundTimeline.attempt_counter_key(_boss_progress_id), _boss_attempt)


# Wipes a beaten boss's bookkeeping. Without this a journey that loops back to the same node would find
# it already dead — the counters outlive the fight unless something clears them.
func _clear_boss_progress() -> void:
	if _timeline_data.is_empty():
		return
	GameState.SetCounterValue(RoundTimeline.damage_counter_key(_boss_progress_id), 0)
	GameState.SetCounterValue(RoundTimeline.attempt_counter_key(_boss_progress_id), 0)


# Sets the flag an author hung on this outcome, if they named one. Advancing past a boss no longer tells
# a journey whether it was BEATEN — with replays a player can leave having lost — so the two exits carry
# their own flags rather than the node's blanket set_flags standing in for a result.
func _apply_outcome_flag(key: String) -> void:
	var flag: String = str(_timeline_data.get(key, "")).strip_edges()
	if flag != "":
		GameState.SetFlag(flag)


# Whether this pass should hand the player another go: the encounter allows replays, the boss is still
# standing, and there are attempts left.
func _should_replay_fight() -> bool:
	if _boss_won or _timeline_data.is_empty() or not _is_boss_round:
		return false
	if not RoundTimeline.allows_replay(_timeline_data):
		return false
	return _boss_attempt < int(_timeline_data.get("max_attempts", 1))


# The attempts are spent and the boss is still up. Asked only while the fight's state is still intact —
# see the top of _on_round_ended.
func _fight_is_lost() -> bool:
	if _boss_won or not _is_boss_round or _timeline_data.is_empty():
		return false
	return RoundTimeline.allows_replay(_timeline_data)


# How hard the boss can be hit right now — every open window's multiplier, combined.
func _boss_stance() -> String:
	# Pause is the outermost state: nothing else is happening, and if she is clawing health back the bar
	# must say so rather than sit on whatever stance the clip was inside when the player stopped.
	var heals_while_paused: bool = (
		_is_score_fight() and int(_timeline_data.get("pause_regen_per_sec", 0)) > 0
	)
	if (_paused or _options_open) and heals_while_paused:
		return RoundTimeline.STANCE_RECOVERING
	# An attack outranks anything else authored. During one the script being played is HERS, so the
	# score it deals is hers rather than the player's (§13.7) — counting it would have the boss damaging
	# herself with her own attack. Named rather than folded into IMMUNE because "she is doing something
	# to you" and "she is turtling" are different things for a player to learn.
	if _attack_in_progress():
		return RoundTimeline.STANCE_ATTACKING
	if _boss_stance_windows.is_empty():
		return RoundTimeline.STANCE_NORMAL
	return RoundTimeline.active_stance(_boss_stance_windows.values())


# Tells the bar which way it currently is, so the player can see a guard or an opening rather than being
# expected to infer it from a number that stopped moving.
#
# Idempotent and called EVERY frame, rather than from each place a stance could change. Some of the
# inputs are not events at all — pausing is a flag nobody signals — and pushing only from the places
# that looked like transitions left the bar reading RECOVERING for the rest of the round after a pause,
# because unpausing had nowhere to announce itself from.
func _push_boss_stance() -> void:
	if not (_hp_bar_active and is_instance_valid(_boss_hud)):
		return
	var stance: String = _boss_stance()
	if stance == _boss_stance_shown:
		return
	_boss_stance_shown = stance
	_boss_hud.set_stance(stance)


# Everything this boss has taken, across every pass including the one in progress.
func _boss_damage_total() -> int:
	return _boss_damage_carried + int(_boss_pass_damage)


# What the bar has left, 0..1 — and what a rule reads as `boss_hp`.
func _boss_health_left() -> float:
	if _timeline_data.is_empty():
		return 1.0
	# What the bar shows, by the same rule it is drawn with (_damage_fraction): score against the
	# target on SCORE, the clip's progress on TIME. A rule reading `boss_hp` then sees the bar the
	# player sees, which is also what the editor's preview tests it against.
	return 1.0 - _damage_fraction(_round_elapsed_fraction())


# How far through the clip the round is, 0..1: the number the progress bar and a TIME health bar show.
# Zero while the length is not known yet.
func _round_elapsed_fraction() -> float:
	if _video == null:
		return 0.0
	var length_s: float = _video.get_stream_length()
	if length_s <= 0.0:
		return 0.0
	return clampf(_video.stream_position / length_s, 0.0, 1.0)


# Adds this tick's earnings to the pass. The DELTA, not the total: the score is cumulative and adding it
# whole every frame would kill any boss in about a second.
# The single door into the damage pool, so the floor lives in ONE place. Healing is just damage with
# the sign flipped, and the total is clamped at zero: a boss recovering past full health would leave the
# bar pinned while she quietly banked a buffer the player could never see or spend.
func _add_boss_damage(amount: float) -> void:
	_boss_pass_damage = maxf(_boss_pass_damage + amount, -float(_boss_damage_carried))


func _accumulate_boss_damage() -> void:
	var score: int = ScoreService.CurrentRoundScore
	var delta: int = maxi(0, score - _boss_score_mark)
	_boss_score_mark = score
	# The one place the stance applies (§13.5, §15.1): guarding scales this down, an opening multiplies
	# it, immune and attacking erase it, and recovering turns it negative so she heals. Nothing else in
	# the fight has to know any of that happened.
	_add_boss_damage(float(delta) * RoundTimeline.stance_mult(_boss_stance()))


# Whether the boss just went down. Latched, so the win fires once rather than every tick after it.
func _boss_just_fell() -> bool:
	if _boss_won or _timeline_data.is_empty():
		return false
	if str(_timeline_data.get("hp_source", RoundTimeline.HP_TIME)) != RoundTimeline.HP_SCORE:
		return false
	return _boss_damage_total() >= int(_timeline_data.get("damage_target", 1))


# Whether the player may open the inventory in the round now starting.
#
# A boss round with an authored encounter allows items unless the author sealed the room — the player
# needs a move of their own in the one round that most wants one. A boss round with NO encounter keeps
# the original lockout: un-gating those would change how every journey built before this feature plays,
# which is not a decision this build gets to make on their authors' behalf.
func _items_allowed_here() -> bool:
	if not _is_boss_round:
		return true
	return RoundTimeline.items_allowed_in(_timeline_data)


# One item was used. Counted for the conditions and remembered by kind AND id, because "they cleansed"
# and "they used the Silver Key" are different questions an encounter might want to ask.
func _on_item_activated(item_id: String, item_kind: String) -> void:
	_items_used += 1
	_last_item_id = item_id
	_last_item_kind = item_kind


# The parts of a use that happen AT ONCE — points awarded and the item's own sound — as opposed to the
# effects that run for a duration.
#
# The score goes in as SCORE rather than as boss damage, which is what makes one item work everywhere:
# in an ordinary round it is simply points, and in a boss round with a score bar the damage accumulator
# picks the delta up on the next frame and scales it by her stance. So a thrown punch lands, glances off
# a guard, or is swallowed whole by an attack — none of which this has to know about.
func _on_item_used(use: Dictionary) -> void:
	var points: int = int(use.get("score_add", 0))
	if points > 0:
		ScoreService.AddScore(points)
		_show_toast("✦  +%d" % points)
	var clip: String = str(use.get("sound", "")).strip_edges()
	if clip == "":
		return
	# Reuses the encounter's cue player rather than adding a second one: it is a pooled one-shot player
	# with nothing boss-specific in it, and items are used in ordinary rounds too.
	(
		_ensure_audio_cues()
		. play_cue(
			{
				"clip": clip,
				"volume": clampf(float(use.get("sound_volume", 1.0)), 0.0, 1.0),
				"kind": RoundTimeline.AUDIO_SFX,
			}
		)
	)


# An activation was refused for a reason the player deserves to see — otherwise the click looks ignored
# and the item looks broken.
func _on_item_refused(reason: String) -> void:
	_show_toast("✕  " + reason)


# Per-frame while the round plays. Deliberately runs even while an override owns the device: windows
# and phases keep advancing underneath a takeover, and a later attack is allowed to replace an earlier.
func _tick_round_timeline(delta: float) -> void:
	# Stops dispatching while the defeat moment holds. The timeline would otherwise keep firing through
	# it, and an attack landing there would seize a device that is already on its way out — the very
	# thing the defeat track is restricted to cast and audio to avoid.
	if _timeline_data.is_empty() or _outcome_playing:
		_abandon_qtes()  # the fight is over: a ring left frozen on screen would be asking for nothing
		return
	# Ramps advance even while nothing else changes, and freeze with the round like everything else.
	_tick_window_fades(delta)
	_sample_pace(delta)
	_accumulate_boss_damage()
	if _boss_just_fell():
		_boss_won = true
		_win_the_fight()
		return
	if _timeline_scheduler == null:
		var length_s: float = _video.get_stream_length()
		if length_s <= 0.0:
			return  # duration not known yet — resolving end-anchored events would be a guess
		var branch_rng: RandomNumberGenerator = RandomNumberGenerator.new()
		branch_rng.seed = _timeline_branch_seed
		_timeline_scheduler = RoundTimelineScheduler.new(
			RoundTimeline.with_attack_dodges(
				_timeline_data, GameState.Journey.get("minigames", []), int(length_s * 1000.0)
			),
			int(length_s * 1000.0),
			branch_rng
		)
		# The encounter's music starts with the round, not on an event, and loops underneath it.
		var bgm: Dictionary = _timeline_data.get("bgm", {})
		if str(bgm.get("clip", "")) != "":
			_ensure_audio_cues().play_bgm(bgm)
		# A fight with no events can still have a job: a health bar to show, or a SCORE bar to empty for
		# the win. Dropping it for an empty track would take the bar, the win and the attempts with it.
		var bar_only_fight: bool = bool(_timeline_data.get("hp_bar", true)) or _is_score_fight()
		if _timeline_scheduler.is_idle() and not bar_only_fight:
			# Nothing survived resolution (e.g. only unresolvable anchors). Drop the whole subsystem
			# rather than tick it every frame for the rest of the round.
			_timeline_data = {}
			_timeline_scheduler = null
			return
		if bool(_timeline_data.get("hp_bar", true)):
			var boss_name: String = str(_timeline_data.get("boss_name", "")).strip_edges()
			if boss_name == "":
				boss_name = str(GameState.CurrentRound().get("name", ""))
			_enable_hp_bar(boss_name, _phase_fractions(int(length_s * 1000.0)))
			# A replayed pass says so. Without it the same clip starting over reads as a playback
			# glitch rather than as the fight continuing — and the bar, already part-drained from the
			# previous pass, would look like a bug rather than progress. Reuses the phase banner: it
			# already fades in, holds and fades out in exactly the right place under the bar.
			if _boss_attempt > 1:
				_boss_hud.show_phase("ATTEMPT %d" % _boss_attempt, BossHud.KEY_BANNER_HOLD_SECS)
			# The bar is created on the first tick, which may be after a window has already opened.
			_push_boss_stance()
	_apply_timeline_decisions(
		_timeline_scheduler.tick(int(_video.stream_position * 1000.0), _round_player_state())
	)
	_tick_qtes()
	# After the decisions, never during them: _gate_region only records where to land, because seeking
	# from inside _apply_timeline_decisions would re-enter the scheduler mid-tick.
	if _pending_region_jump != RoundTimeline.NO_TIME:
		var target: int = _pending_region_jump
		_pending_region_jump = RoundTimeline.NO_TIME
		_jump_playhead_to(target)


# Applies one tick's decisions. Order matters: tear windows down before building new ones up, so an
# effect ending and another starting on the same frame settle in the right order.
func _apply_timeline_decisions(decisions: Dictionary) -> void:
	for event: Dictionary in decisions["stop"] as Array:
		_end_timeline_window(event)
	for event: Dictionary in decisions["start"] as Array:
		_begin_timeline_window(event)
	for event: Dictionary in decisions["fire"] as Array:
		_fire_timeline_event(event)
	if bool(decisions["phase_changed"]):
		_enter_timeline_phase(decisions["phase"] as Dictionary)


# A one-shot event came due.
func _fire_timeline_event(event: Dictionary) -> void:
	match str(event.get("track", "")):
		RoundTimeline.TRACK_ATTACK:
			_begin_timeline_attack(event)
		RoundTimeline.TRACK_QTE:
			_begin_qte(event)
		RoundTimeline.TRACK_CAST:
			_ensure_cue_layer().show_cue(event, _cue_image_path(event), true)
		RoundTimeline.TRACK_AUDIO:
			_ensure_audio_cues().play_cue(event)


# The art a cast cue should draw: a character's portrait when it names one (falling back to that
# character's default expression), otherwise its own loose image. Resolved here rather than in the cue
# layer so the journey's cast roster stays the GameLoop's business and the renderer stays dumb.
func _cue_image_path(cue: Dictionary) -> String:
	var character_id: String = str(cue.get("character_id", ""))
	if character_id == "":
		return str(cue.get("image", ""))
	for raw: Variant in GameState.Journey.get("characters", []):
		if not (raw is Dictionary):
			continue
		var character: Dictionary = raw
		if str(character.get("id", "")) != character_id:
			continue
		var portrait: String = JourneyData.character_portrait_path(
			character, str(cue.get("portrait", ""))
		)
		return portrait if portrait != "" else str(cue.get("image", ""))
	# The cue names a character the journey no longer has: fall back to its own image rather than
	# drawing nothing, so a renamed roster degrades instead of blanking the encounter.
	return str(cue.get("image", ""))


# A boss ATTACK: the same device takeover an override item performs, triggered by the timeline instead
# of the inventory. The event carries an override request in the item's own shape (scripts + trim), so
# the existing loader reads it as-is.
func _begin_timeline_attack(event: Dictionary) -> void:
	if _dodged_attacks.erase(str(event.get("id", ""))):
		return  # a dodge completely negates the attack
	var definition: Dictionary = _qte_definition(
		str((event.get("dodge", {}) as Dictionary).get("game", ""))
	)
	if not definition.is_empty() and bool(definition["knobs"]["pause_video"]):
		_begin_held_qte(event, definition)  # the attack waits for the verdict
		return
	_launch_timeline_attack(event)


func _launch_timeline_attack(event: Dictionary) -> void:
	var bundle: OverrideBundle = _load_override_bundle(event)
	if bundle == null or bundle.is_empty():
		return
	_begin_override(
		bundle,
		bool(event.get("immune_to_effects", false)),
		str(event.get("name", "")),
		ATTACK_OVERRIDE_SOURCE
	)


# A windowed EFFECT opened: apply its bundle for as long as the window lasts. Everything goes into the
# effect registry tagged with the event's id (so it surfaces as a HUD chip and drives the stroke exactly
# like a boss modifier, and so closing the window lifts precisely these and nothing else); sensory kinds
# ALSO join this round's sensory set for their visual, mirroring what _enter_boss_mode does for a
# whole-round sensory effect.
func _begin_timeline_window(event: Dictionary) -> void:
	# A cast cue can also be windowed — a portrait that stays up for a stretch rather than flashing.
	# It holds until _end_timeline_window drops it, so it takes no hold time of its own.
	if str(event.get("track", "")) == RoundTimeline.TRACK_CAST:
		_ensure_cue_layer().show_cue(event, _cue_image_path(event), false)
		return
	if str(event.get("track", "")) == RoundTimeline.TRACK_STANCE:
		_boss_stance_windows[str(event.get("id", ""))] = event
		_push_boss_stance()
		return  # a stance carries nothing else: no effects, no sensory, no ramp
	if str(event.get("track", "")) == RoundTimeline.TRACK_REGION:
		_gate_region(event)
		return
	if str(event.get("track", "")) == RoundTimeline.TRACK_QTE:
		_begin_qte(event)
		return
	var effects: Array = JourneyData.express_effects(event.get("effects", []), _round_axis_context)
	if effects.is_empty():
		return
	var source_id: String = str(event.get("id", ""))
	var installed: Array = []
	for raw: Variant in effects:
		if not (raw is Dictionary):
			continue
		var roll: Dictionary = raw
		installed.append(_make_boss_effect(roll))
		var kind: String = str(roll.get("kind", ""))
		# "blackout" is excluded for the same reason _reconcile_sensory excludes it: it is driven by the
		# effect itself, not by the sensory layer.
		if kind != "blackout" and JourneyData.is_sensory_kind(kind):
			(
				_round_sensory
				. append(
					{
						"roll": JourneyData.sensory_entry_by_kind(kind),
						# `intensity` is what the engine reads and is scaled by the window's ease
						# factor each frame; `_base_intensity` is the authored value it ramps toward.
						"intensity": float(roll.get("intensity", 1.0)),
						"_base_intensity": float(roll.get("intensity", 1.0)),
						"rate": float(roll.get("rate", -1.0)),  # the window's beat; absent → default
						"_source_id": source_id,
					}
				)
			)
	if not installed.is_empty():
		InventoryService.AddBossEffectsFrom(source_id, installed)
	_window_fades.begin(source_id, event)
	_apply_window_factor(source_id, _window_fades.factor(source_id))
	_reconcile_sensory()


# Front-runs _gate_region for regions that begin at the very start of the clip. The gate decides on
# ARRIVAL, one tick in — by which time frame 0 has been presented, and a region at 0 ms exists
# precisely to keep that frame off the screen ("play this opening on attempt 1 only"). Called
# synchronously after play(): the decoder has opened the file (so the length is known) but no frame
# has been consumed, and a seek here empties the decoder's queue — so frame 0 is never shown at all.
#
# Chains: a skipped region can land exactly on the start of another, which is then asked in turn.
# Verdicts are recorded the same way the gate records them, so the scheduler's first tick (which
# baselines just behind the landed position) finds them already answered and treats everything
# skipped as past. The funscript needs no seek of its own: Play() has not run yet and its first sync
# snaps to the video position.
func _settle_timeline_start() -> void:
	if _timeline_data.is_empty() or _video == null or _video.stream == null:
		return
	var length_ms: int = int(_video.get_stream_length() * 1000.0)
	if length_ms <= 0:
		return  # length not known this early for this format; the on-arrival gate still covers it
	var state: Dictionary = _round_player_state()
	var regions: Array = []
	for e: Dictionary in RoundTimeline.resolved_events(_timeline_data, length_ms):
		if str(e.get("track", "")) == RoundTimeline.TRACK_REGION:
			regions.append(e)
	var landing: int = 0
	var moved: bool = true
	while moved:
		moved = false
		for region: Dictionary in regions:
			if int(region.get("resolved_at_ms", RoundTimeline.NO_TIME)) != landing:
				continue
			var id: String = str(region.get("id", ""))
			if not _region_verdicts.has(id):
				_region_verdicts[id] = RoundTimeline.evaluate_condition(
					region.get("condition", []), state
				)
			if bool(_region_verdicts[id]):
				continue
			var dur: int = int(region.get("duration_ms", 0))
			if dur <= 0:
				continue  # a zero-length region skips nothing, and would otherwise loop forever here
			landing += dur
			moved = true
			break
	if landing <= 0 or landing >= length_ms:
		return  # nothing skipped, or the skip would swallow the whole clip — let the round run
	_video.stream_position = landing / 1000.0


# The playhead reached a gated stretch of the clip. If its rule holds the region simply plays; if not,
# the round jumps over it.
#
# Decided ON ARRIVAL and then remembered, exactly as an event's own condition is (see the scheduler's
# `_gated`). A region re-tested while it played could eject the player halfway through a scene the
# moment regeneration nudged the boss's health back over a threshold — and a video that stops midway for
# no visible reason is a worse outcome than either answer.
#
# The jump is DEFERRED to the end of the frame: this runs inside _apply_timeline_decisions, and seeking
# from in there would re-enter the scheduler while it is still handing out this tick's decisions.
func _gate_region(region: Dictionary) -> void:
	var id: String = str(region.get("id", ""))
	if _region_verdicts.has(id):
		return  # already answered this round; a re-entry is a seek, not a second arrival
	var plays: bool = RoundTimeline.evaluate_condition(
		region.get("condition", []), _round_player_state()
	)
	_region_verdicts[id] = plays
	if plays:
		return
	var at: int = RoundTimeline.resolve_at_ms(region, int(_video.get_stream_length() * 1000.0))
	if at == RoundTimeline.NO_TIME:
		return
	_pending_region_jump = maxi(_pending_region_jump, at + int(region.get("duration_ms", 0)))


# The window closed: lift exactly what it installed. The round's own forced effects are untagged, so
# they are never disturbed; SensoryFX fades out whatever left the set on the next reconcile.
func _end_timeline_window(event: Dictionary) -> void:
	var source_id: String = str(event.get("id", ""))
	if str(event.get("track", "")) == RoundTimeline.TRACK_CAST:
		if is_instance_valid(_cue_layer):
			_cue_layer.clear(source_id)
		return
	if _boss_stance_windows.erase(source_id):
		_push_boss_stance()
		return
	if str(event.get("track", "")) == RoundTimeline.TRACK_QTE:
		_end_qte(event)
		return
	# The registry side goes immediately: a stroke or score modifier has no meaningful "half applied"
	# state, so easing it would just make the window's end fuzzy. Only the VISUAL eases out.
	InventoryService.RemoveBossEffectsFrom(source_id)
	if _window_fades.end(source_id, event):
		return  # the ramp drops the sensory entries when it reaches zero
	_drop_window_sensory(source_id)


# ── Quick-Time Event ─────────────────────────────────────────────────────────
#
# Runs one of two ways, as its creator chooses.
#
# OVER THE VIDEO: a window on the timeline, so pause, seeks and replays work as they do for every other window. It
# reads the video's position, never the frame clock. One dodging an attack closes as the attack comes due, and the
# scheduler stops windows before firing events, so the verdict is in by the time _begin_timeline_attack asks.
#
# HOLDING THE ROUND: the video pauses and dims where the event falls, it runs on its own clock, and the round carries
# on after it, with the attack it guarded landing then. So the player never misses any of the video for it. This is
# a system pause, like a shop or a fork: it costs no score, and it isn't the player's to lift.
var _qte_views: Dictionary = {}  # QTE event id → QuickTimeEventView, for those over the video
var _dodged_attacks: Dictionary = {}  # attack event id → true, for attacks the player has dodged
var _held_qte: QuickTimeEventView = null
var _waiting_held_qtes: Array = []  # [{event, definition}] due while another held the round


# The Quick-Time Event `game_id` in the journey's library, or {} when it isn't one.
func _qte_definition(game_id: String) -> Dictionary:
	var definition: Dictionary = MiniGameLibrary.find(
		GameState.Journey.get("minigames", []), game_id
	)
	return definition if str(definition.get("kind", "")) == QuickTimeEventGame.KIND else {}


# Counted but not written to the stored save, unlike a node's game: a resume replays the round from the start, and
# a disk write here could hitch the video the player is timing against.
func _new_qte_game(event: Dictionary, knobs: Dictionary, duration_ms: int) -> QuickTimeEventGame:
	MiniGameAssist.note_game_started()
	var place: String = "%s/%s" % [GameState.CurrentNodeId(), event["id"]]
	return QuickTimeEventGame.new(
		knobs,
		duration_ms,
		MiniGameResolver.attempt_seed(
			GameState.RunSeed, place, GameState.BeginMiniGameAttempt(place)
		),
		MiniGameAssist.time_scale()
	)


# A Quick-Time Event has no panel, but its bursts and sounds follow the game's style.
func _qte_style(definition: Dictionary) -> JourneyStyle:
	# A Quick-Time Event plays over a round, which is in no one place: the journey's style.
	return StyleInEffect.for_game(StyleInEffect.in_effect(), definition)


func _begin_qte(event: Dictionary) -> void:
	var definition: Dictionary = _qte_definition(str(event.get("game", "")))
	if definition.is_empty():
		return  # no such game any more: an attack it was guarding simply lands
	if bool(definition["knobs"]["pause_video"]):
		_begin_held_qte(event, definition)
		return
	if int(event.get("duration_ms", 0)) <= 0:
		return  # over the video it needs a length to play in; the editor flags this one
	_dodged_attacks.erase(str(event.get("attack_id", "")))
	var view: QuickTimeEventView = QuickTimeEventView.new()
	view.style = _qte_style(definition)
	view.words = definition.get("words", {})
	add_child(view)
	view.setup(
		_new_qte_game(event, definition["knobs"], int(event["duration_ms"])),
		definition["knobs"],
		int(event["resolved_at_ms"])
	)
	_qte_views[str(event["id"])] = view


func _end_qte(event: Dictionary) -> void:
	var id: String = str(event.get("id", ""))
	var view: QuickTimeEventView = _qte_views.get(id)
	if view == null:
		return  # one that held the round finished long ago
	_qte_views.erase(id)
	var position_ms: int = int(_video.stream_position * 1000.0)
	if not view.played_through_to(position_ms):
		view.queue_free()  # a seek or a replay took the round away from it: it wasn't really played
		return
	view.advance_to(position_ms)
	var definition: Dictionary = _qte_definition(str(event.get("game", "")))
	var tier_id: String = MiniGameResolver.tier_for_score(definition["tiers"], view.score())
	_pay_minigame_tier(definition, tier_id)
	var attack_id: String = str(event.get("attack_id", ""))
	if attack_id == "":
		_show_qte_tier(view, definition, tier_id)
		return
	var dodged: bool = view.score() >= int(event.get("pass_score", 0))
	if dodged:
		_dodged_attacks[attack_id] = true
	_show_dodge_result(view, dodged, MiniGameResolver.tier_result_text(definition, tier_id))


func _show_dodge_result(view: QuickTimeEventView, dodged: bool, detail: String) -> void:
	view.show_dodge_result(dodged, detail)


# A QTE on its own has no attack to speak of, so it announces the tier it reached.
func _show_qte_tier(view: QuickTimeEventView, definition: Dictionary, tier_id: String) -> void:
	var tier_name: String = "%d%%" % view.score()
	for tier: Dictionary in definition.get("tiers", []):
		if str(tier["id"]) == tier_id and str(tier.get("name", "")) != "":
			tier_name = str(tier["name"]).to_upper()
	view.show_result(
		tier_name, UITheme.AMBER, MiniGameResolver.tier_result_text(definition, tier_id)
	)


# Holding the round for `event`: a QTE of its own, or an attack that has come due with a dodge.
func _begin_held_qte(event: Dictionary, definition: Dictionary) -> void:
	if _held_qte != null:
		_waiting_held_qtes.append({"event": event, "definition": definition})
		return
	_hold_round(true)
	var knobs: Dictionary = definition["knobs"]
	_held_qte = QuickTimeEventView.new()
	_held_qte.style = _qte_style(definition)
	_held_qte.words = definition.get("words", {})
	add_child(_held_qte)
	_held_qte.setup_held(
		_new_qte_game(
			event, knobs, QuickTimeEventGame.held_duration_ms(knobs, MiniGameAssist.time_scale())
		),
		knobs
	)
	_held_qte.game_over.connect(_on_held_qte_over.bind(event, definition))


func _on_held_qte_over(event: Dictionary, definition: Dictionary) -> void:
	var score: int = _held_qte.score()
	var tier_id: String = MiniGameResolver.tier_for_score(definition["tiers"], score)
	_pay_minigame_tier(definition, tier_id)
	var is_attack: bool = str(event.get("track", "")) == RoundTimeline.TRACK_ATTACK
	var lands: bool = false
	if is_attack:
		var dodge: Dictionary = event["dodge"]
		lands = score < int(dodge.get("pass_score", RoundTimeline.DEFAULT_DODGE_PASS_SCORE))
		_show_dodge_result(
			_held_qte, not lands, MiniGameResolver.tier_result_text(definition, tier_id)
		)
	else:
		_show_qte_tier(_held_qte, definition, tier_id)
	_held_qte.released.connect(_on_held_qte_released.bind(event if lands else {}))


# The result has been shown, so the round carries on. `landing_attack` is the attack the player failed to dodge.
func _on_held_qte_released(landing_attack: Dictionary) -> void:
	_held_qte = null
	if _waiting_held_qtes.is_empty():
		_hold_round(false)
	else:
		var next: Dictionary = _waiting_held_qtes.pop_front()
		_begin_held_qte(next["event"], next["definition"])
	if not landing_attack.is_empty():
		_launch_timeline_attack(landing_attack)


# Stops everything the round drives, and hides the HUD. _is_overlay_open mutes the hotkeys, as it does for a shop.
func _hold_round(on: bool) -> void:
	_is_overlay_open = on
	_video.paused = on
	_end_timer.paused = on
	InventoryService.SetPaused(on or _effect_lingering)
	_hud_suppressed = on
	if is_instance_valid(_audio_cues):
		_audio_cues.set_paused(on)
	if on:
		_hud.visible = false
		FunscriptPlayer.Pause()
		_handy_pause()
		_autoblow_pause()
	else:
		if not _curse_hud_hidden:
			_hud.visible = true
		FunscriptPlayer.Resume()
		_handy_resume()
		_autoblow_resume()


func _tick_qtes() -> void:
	if _qte_views.is_empty():
		return
	var position_ms: int = int(_video.stream_position * 1000.0)
	for view: QuickTimeEventView in _qte_views.values():
		view.advance_to(position_ms)


# The name a Quick-Time Event knows a key by. A numpad digit counts as the same digit on the top row.
func _qte_key_name(keycode: Key) -> String:
	if keycode >= KEY_KP_0 and keycode <= KEY_KP_9:
		return str(keycode - KEY_KP_0)
	return OS.get_keycode_string(keycode)


# A key press. Returns whether it landed on a prompt. One over the video reads the video's time, so a press can't
# count while the round is held up behind a pause or an overlay.
func _press_qte(key: String) -> bool:
	if _paused:
		return false
	if _held_qte != null:
		return _held_qte.press_held(key)
	if _is_overlay_open:
		return false
	var position_ms: int = int(_video.stream_position * 1000.0)
	for view: QuickTimeEventView in _qte_views.values():
		if view.press(position_ms, key):
			return true
	return false


# A key let go. Returns whether it ended a hold. Like a press, it reads the video's time over the video.
func _release_qte(key: String) -> bool:
	if _held_qte != null:
		return _held_qte.release_held(key)
	var position_ms: int = int(_video.stream_position * 1000.0)
	for view: QuickTimeEventView in _qte_views.values():
		if view.release(position_ms, key):
			return true
	return false


func _abandon_qtes() -> void:
	for view: QuickTimeEventView in _qte_views.values():
		view.queue_free()
	_qte_views.clear()
	_dodged_attacks.clear()
	_waiting_held_qtes.clear()
	if _held_qte != null:
		_held_qte.queue_free()
		_held_qte = null
		_hold_round(false)


# ── Effect-window easing ─────────────────────────────────────────────────────
#
# The ramp itself lives in EffectWindowFades, shared with the encounter editor's preview stage — the
# fade an author tunes is then the fade they preview AND the fade that plays, because there is only one
# implementation. Everything below is just applying its factor to this round's sensory entries.
var _window_fades: EffectWindowFades = EffectWindowFades.new()


# Advances every ramp and re-applies what moved. Called from the timeline tick, so fades freeze with the
# round exactly as the rest of the encounter does.
func _tick_window_fades(delta: float) -> void:
	if not _window_fades.is_active():
		return
	var result: Dictionary = _window_fades.tick(delta)
	for id: String in result["changed"] as Array:
		_apply_window_factor(id, _window_fades.factor(id))
	for id: String in result["finished"] as Array:
		_drop_window_sensory(id)


# Scales one window's sensory entries to `factor` of their authored intensity and pushes the result.
func _apply_window_factor(source_id: String, factor: float) -> void:
	var touched: bool = false
	for entry: Dictionary in _round_sensory:
		if str(entry.get("_source_id", "")) == source_id:
			entry["intensity"] = float(entry.get("_base_intensity", 1.0)) * factor
			touched = true
	if touched:
		_reconcile_sensory()


# Removes a window's sensory entries for good — the end of an ease-out, or a window with no ease at all.
func _drop_window_sensory(source_id: String) -> void:
	var kept: Array = []
	for entry: Dictionary in _round_sensory:
		if str(entry.get("_source_id", "")) != source_id:
			kept.append(entry)
	_round_sensory = kept
	_reconcile_sensory()


# An authored OUTCOME moment: the events for whichever way the round is ending play in place of the
# timeline's own outro (BOSS_ROUND_DESIGN §3.3, §13.4). Cast and audio only — an attack or an effect
# window would seize a device and a screen that are already on their way out.
#
# Takes the mode rather than assuming one, so the win and loss exits (§13) route through this same hold
# instead of each growing their own copy of it.
func _play_outcome(on_mode: String) -> void:
	if _timeline_scheduler == null:
		return
	var events: Array = _timeline_scheduler.outcome_events(on_mode)
	if events.is_empty():
		# Nothing authored for this ending. A SCORE fight was won or lost, and saying nothing leaves the
		# player unsure the fight even ended, so it gets the built-in banner and the same hold a cue gets.
		# A TIME bar only runs out with the clip, so it has no verdict to announce and stays silent.
		if not _is_score_fight():
			return
		_show_outcome_banner("VICTORY" if on_mode == RoundTimeline.ON_WON else "DEFEATED")
		# A win plays on as aftermath, so its banner needs no hold: it fades by itself over the clip.
		# Holding would also raise _outcome_playing, and _on_round_ended stands down while that is up,
		# so a clip that ended inside the hold would never end the round. A defeat is followed by
		# teardown, which would take the banner with it, so that one does hold.
		if on_mode == RoundTimeline.ON_WON:
			return
	_outcome_playing = true
	for event: Dictionary in events:
		match str(event.get("track", "")):
			RoundTimeline.TRACK_CAST:
				_ensure_cue_layer().show_cue(event, _cue_image_path(event), true)
			RoundTimeline.TRACK_AUDIO:
				_ensure_audio_cues().play_cue(event)
	var hold_ms: int = int(
		_timeline_data.get("outcome_hold_ms", RoundTimeline.DEFAULT_OUTCOME_HOLD_MS)
	)
	if hold_ms > 0:
		await get_tree().create_timer(hold_ms / 1000.0).timeout
	_outcome_playing = false


# Whether this round's fight can be won or lost: its health bar follows SCORE. A TIME bar only drains with
# the clip, so it has no verdict.
func _is_score_fight() -> bool:
	return str(_timeline_data.get("hp_source", RoundTimeline.HP_TIME)) == RoundTimeline.HP_SCORE


# The built-in VICTORY / DEFEATED line for an ending the author left without cues. It goes where the
# fight's own banners go (under the health bar, like ATTEMPT n), held longer than a phase banner. With
# the bar switched off there is no boss HUD to hold it, so it falls back to the round's toast.
func _show_outcome_banner(text: String) -> void:
	if _hp_bar_active and is_instance_valid(_boss_hud):
		_boss_hud.show_verdict(text)
	else:
		_show_toast(text, BossHud.KEY_BANNER_HOLD_SECS)


# The round is over: drop anything the timeline still holds. The attack itself is cut by
# _cancel_override on the round boundary (the "cut at round end" rule).
func _finish_round_timeline() -> void:
	_abandon_qtes()  # first, so the windows closing below don't pay out for a game nobody finished
	if _timeline_scheduler != null:
		_apply_timeline_decisions(_timeline_scheduler.finish())
	_timeline_scheduler = null
	_timeline_data = {}
	if is_instance_valid(_cue_layer):
		_cue_layer.clear_all()
	if is_instance_valid(_audio_cues):
		_audio_cues.stop_all()  # also releases any duck, handing the mix back at full volume
	_cue_duck_db = 0.0
	# Ramps are abandoned rather than played out — the round is over, and _round_sensory is rebuilt by
	# whatever comes next.
	_window_fades.clear()
	_disable_hp_bar()


# ---------------------------------------------------------------------------
# Pause muffle — "stepping out of the room"
# ---------------------------------------------------------------------------

# An ACTIVE pause (pause button / Options overlay) low-passes and gently dips
# the audio and dims the screen, tweened both ways. System gates (shops / forks
# / storyboards / boss intros) set neither _paused nor _options_open, so they
# keep their normal ambiance. The dip is a bus EFFECT (AudioEffectAmplify), not
# a bus-volume write — the user's Master volume slider (live in the very
# Options overlay that triggers this) must never be stomped. Both effects are
# removed from the Master bus on scene exit so nothing leaks past the run.
const MUFFLE_CUTOFF_HZ: float = 700.0
const MUFFLE_OPEN_HZ: float = 20500.0
const MUFFLE_DIP_DB: float = -6.0
const MUFFLE_DIM_ALPHA: float = 0.22
const MUFFLE_TWEEN_S: float = 0.22

var _muffle_on: bool = false
var _muffle_lp: AudioEffectLowPassFilter = null
var _muffle_amp: AudioEffectAmplify = null
var _muffle_dim: ColorRect = null
var _muffle_tween: Tween = null


func _update_muffle() -> void:
	# Not while "I came" tears its round down: that round is held paused, but the gave-in moment plays
	# over it and must be heard.
	var want: bool = (_paused or _options_open) and not _finish_tearing_down
	if want == _muffle_on:
		return
	_muffle_on = want
	_ensure_muffle_rig()
	var master: int = AudioServer.get_bus_index("Master")
	if want:
		_set_muffle_fx_enabled(master, true)
		_muffle_dim.visible = true
	if _muffle_tween and _muffle_tween.is_valid():
		_muffle_tween.kill()
	_muffle_tween = create_tween().set_parallel(true)
	(
		_muffle_tween
		. tween_property(
			_muffle_lp, "cutoff_hz", MUFFLE_CUTOFF_HZ if want else MUFFLE_OPEN_HZ, MUFFLE_TWEEN_S
		)
		. set_trans(Tween.TRANS_SINE)
	)
	_muffle_tween.tween_property(
		_muffle_amp, "volume_db", MUFFLE_DIP_DB if want else 0.0, MUFFLE_TWEEN_S
	)
	_muffle_tween.tween_property(
		_muffle_dim, "color:a", MUFFLE_DIM_ALPHA if want else 0.0, MUFFLE_TWEEN_S
	)
	if not want:
		# Fully open again — disable the effects so the bus is bit-identical to
		# the pre-muffle state (a fully-open low-pass still costs DSP).
		_muffle_tween.chain().tween_callback(
			func() -> void:
				_set_muffle_fx_enabled(AudioServer.get_bus_index("Master"), false)
				_muffle_dim.visible = false
		)


# Lazily creates the two Master-bus effects (disabled) and the dim overlay.
func _ensure_muffle_rig() -> void:
	if _muffle_lp != null:
		return
	var master: int = AudioServer.get_bus_index("Master")
	_muffle_lp = AudioEffectLowPassFilter.new()
	_muffle_lp.cutoff_hz = MUFFLE_OPEN_HZ
	_muffle_amp = AudioEffectAmplify.new()
	_muffle_amp.volume_db = 0.0
	AudioServer.add_bus_effect(master, _muffle_lp)
	AudioServer.add_bus_effect(master, _muffle_amp)
	_set_muffle_fx_enabled(master, false)
	_muffle_dim = ColorRect.new()
	_muffle_dim.color = Color(0, 0, 0, 0)
	_muffle_dim.anchor_right = 1.0
	_muffle_dim.anchor_bottom = 1.0
	_muffle_dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_muffle_dim.visible = false
	add_child(_muffle_dim)


# Toggles OUR two effects by identity — index-safe even if something else has
# added effects to the Master bus.
func _set_muffle_fx_enabled(master: int, on: bool) -> void:
	for i: int in AudioServer.get_bus_effect_count(master):
		var fx: AudioEffect = AudioServer.get_bus_effect(master, i)
		if fx == _muffle_lp or fx == _muffle_amp:
			AudioServer.set_bus_effect_enabled(master, i, on)


# The Master bus is global — strip our effects when the run scene goes away so
# the menu (or the next run) starts clean. Mirrors SensoryFX's bus hygiene.
func _exit_tree() -> void:
	InventoryService.SetEffectExpresser(Callable())  # this run's axis context leaves with it
	# The journey's own sounds leave with it too; the end screen asks for them again for itself.
	UISound.use_the_apps_own_sounds()
	# The journey's score is an autoload and would otherwise follow the player out to the menu, playing
	# under music that belongs to a different owner. It ends with the run that authored it.
	SettingMusic.stop()
	# Input.mouse_mode is global and survives scene changes, so always hand the
	# cursor back visible when the run scene goes away (menu / end screen / builder),
	# no matter which exit path got us here.
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_handy_stop()  # the Handy is external and would keep stroking without this stop
	_autoblow_stop()
	if _muffle_lp == null:
		return
	var master: int = AudioServer.get_bus_index("Master")
	for i: int in range(AudioServer.get_bus_effect_count(master) - 1, -1, -1):
		var fx: AudioEffect = AudioServer.get_bus_effect(master, i)
		if fx == _muffle_lp or fx == _muffle_amp:
			AudioServer.remove_bus_effect(master, i)
	_muffle_lp = null
	_muffle_amp = null


# An item's effects as this player gets them in the current round: a multi-axis effect they can't feel
# becomes its stroke twin, exactly as a round's own effects do (_resolve_gameplay_effects). Effects used
# between rounds are expressed against the last round here, then again when the next one loads.
func _express_item_effects(effects: Array) -> Array:
	return JourneyData.express_effects(effects, _round_axis_context)


# A round opens on its video alone: the bar used to fade in and then idle away again, a flash over the
# first seconds of every round. It is one mouse move away (_show_hud). What floats outside the bar and
# tells the player they can leave (warmup skip, "I came" under Fog) still shows, then idles away with
# the cursor.
func _begin_round_with_the_bar_away() -> void:
	_hud.visible = false
	_hud.modulate = Color(1, 1, 1, 1)
	_fade_warmup_skip_button(true)
	_fade_finish_button(true)
	_hide_timer.start(SettingsService.get_hud_hide_delay())


func _show_hud() -> void:
	# Bringing the HUD back always brings the cursor back with it — real activity
	# reveals both together.
	_set_cursor_hidden(false)
	# The warmup skip fades in and out with the HUD, but is NOT subject to the curse below: a
	# player told they can leave a round must always be able to.
	_fade_warmup_skip_button(true)
	_fade_finish_button(true)  # only acts while Fog has it floating — likewise never Fog-gated
	# A "Fog" curse hides the HUD for the whole round — don't let hover / timers
	# reveal it. A shop does the same for as long as it is open, and round teardown does
	# until the transition is opaque.
	if _curse_hud_hidden or _hud_suppressed or _hud_held_for_transition:
		_hud.visible = false
		# Under Fog the idle timer still runs, so what floats outside the bar (warmup skip, "I came")
		# and the cursor fade back out after activity instead of staying up for the rest of the round.
		if _curse_hud_hidden:
			_hide_timer.start(SettingsService.get_hud_hide_delay())
		return
	_hud.visible = true
	_hud.modulate = Color(1, 1, 1, 1)
	_hide_timer.start(SettingsService.get_hud_hide_delay())


func _on_hide_timer_timeout() -> void:
	_hud.visible = false
	_fade_warmup_skip_button(false)
	_fade_finish_button(false)
	# Hide the mouse cursor during uninterrupted playback so it stops covering the
	# video — but only when there's nothing the player might need to click. If a
	# menu/overlay/panel/map is up or the round is paused, keep it visible.
	if _can_hide_cursor():
		_set_cursor_hidden(true)


# True only during active, unobstructed playback — the one state where hiding the
# cursor is safe (nothing to click). Any interactive surface keeps it visible.
func _can_hide_cursor() -> bool:
	if _paused or _is_overlay_open or _map_open:
		return false
	if is_instance_valid(_session_panel) or is_instance_valid(_inventory_panel):
		return false
	return true


func _set_cursor_hidden(hidden: bool) -> void:
	var want: int = Input.MOUSE_MODE_HIDDEN if hidden else Input.MOUSE_MODE_VISIBLE
	if Input.mouse_mode != want:
		Input.mouse_mode = want


# Toggles the in-play Quick Settings drawer (stroke range + delay). Mutually exclusive with the
# inventory drawer — opening one closes the other.
func _on_session_settings_pressed() -> void:
	if is_instance_valid(_session_panel):
		_session_panel.close()
		return
	if is_instance_valid(_inventory_panel):
		_inventory_panel.close()
	_session_panel = SessionSettingsPanel.new()
	_session_panel.closed.connect(_on_session_settings_closed)
	add_child(_session_panel)
	_session_panel.set_stroke_source(_stroke_meter_points, _round_clock_ms)
	_show_hud()


func _on_session_settings_closed() -> void:
	_session_panel = null


# What the device is being driven with right now, as HSP points, for the Quick Settings stroke meter.
# Read every frame, so a takeover that seizes the device mid-round changes the picture rather than
# leaving the round's script on screen under a stroke that is no longer playing it.
#
# Both are built on first ask rather than at load: most rounds are played without the drawer ever being
# opened, and this would otherwise re-read a funscript off disk for nobody.
func _stroke_meter_points() -> Array:
	if _override_session.is_active() and _override_bundle != null:
		if _override_points.is_empty():
			_override_points = HandyPoints.actions_to_points(_override_bundle.main)
		return _override_points
	if _round_points.is_empty() and _round_fs_path != "":
		_round_points = HandyPoints.actions_to_points(
			JourneyData.read_funscript_actions(_round_fs_path)
		)
	return _round_points


# The clock those points are stamped against — a takeover runs on its own, starting from zero, which is
# why this follows the same branch as the points above.
#
# Deliberately the RAW clock, not FunscriptPlayer.PositionMs, which already has the delay taken out of
# it: the meter draws where the script says the device should be, and the delay is what moves the DEVICE
# against that. Feeding it a delay-compensated clock would move the picture instead, and the slider would
# appear to do nothing.
func _round_clock_ms() -> int:
	if _override_session.is_active():
		return _override_session.position_ms()
	if is_instance_valid(_video) and _video.stream != null:
		return int(_video.stream_position * 1000.0)
	return int(FunscriptPlayer.PositionMs)  # a funscript-only round runs on the player's own clock


# ---------------------------------------------------------------------------
# Input
# ---------------------------------------------------------------------------


func _input(event: InputEvent) -> void:
	# Any *real* activity shows the HUD. Mouse-motion is filtered through a deadzone
	# because the OS/touchpad can emit InputEventMouseMotion with (near-)zero relative
	# movement when the user isn't touching anything — those phantom events used to
	# reveal the HUD at random during playback.
	if event is InputEventMouseButton or event is InputEventKey:
		_show_hud()
	elif event is InputEventMouseMotion:
		if (event as InputEventMouseMotion).relative.length() >= MOUSE_MOTION_DEADZONE_PX:
			_show_hud()

	# Options (opened mid-round) has the keyboard to itself: Tab, Space, arrows and Esc move through
	# and close it, and must not also pause, open the inventory or start the exit hold underneath.
	if _options_open:
		return

	# Keyboard hotkeys — evaluated in order of specificity.
	if event is InputEventKey:
		var key_event := event as InputEventKey
		if key_event.pressed and not key_event.echo:
			# Map viewer is modal while open: Esc / M close it; swallow the rest.
			if _map_open:
				if key_event.keycode == KEY_ESCAPE or key_event.keycode == KEY_M:
					_close_map_viewer()
				get_viewport().set_input_as_handled()
				return
			# A key a Quick-Time Event is asking for. Its keys never clash with the hotkeys below.
			if _press_qte(_qte_key_name(key_event.keycode)):
				get_viewport().set_input_as_handled()
				return
			match key_event.keycode:
				KEY_M:
					# M: open the journey map (when the author enabled it). Blocked while a
					# full-screen overlay is up, except shops / storyboards / interactive
					# forks, which allow it.
					if _map_enabled and (not _is_overlay_open or _overlay_map_allowed):
						_open_map_viewer()
						get_viewport().set_input_as_handled()
				KEY_SPACE:
					# Space: pause / resume — blocked while a full-screen overlay is open
					# (shop / fork / storyboard handles its own input first).
					if not _is_overlay_open:
						_toggle_pause()
						get_viewport().set_input_as_handled()
				KEY_F:
					# F: hold for "I came" (rounds that offer it) — released early, it cancels (key-up below).
					if not _is_overlay_open and _finish_available():
						_begin_finish_hold()
						get_viewport().set_input_as_handled()
				KEY_TAB:
					# Tab: toggle inventory panel. Boss rounds allow it once they carry an authored
					# encounter that permits it — see _items_allowed_here.
					if not _is_overlay_open and _items_allowed:
						_on_inventory_pressed()
						get_viewport().set_input_as_handled()
				KEY_RIGHT:
					# Two meanings, and the drawer decides which. It was bound TWICE — the second branch,
					# the one that nudges the range, was simply never reached, so → did nothing in the
					# drawer while ← worked and the comment below claimed both did.
					#
					# The drawer wins when it is open: an author who has it up is adjusting the stroke, and
					# skipping the round out from under them would be a surprise. Closed, test mode
					# completes this round now (granting its rewards) so a long journey can be QC'd
					# without watching each video through.
					if is_instance_valid(_session_panel):
						_session_panel.nudge_range(STROKE_RANGE_STEP, 0)
						get_viewport().set_input_as_handled()
					elif _test_mode and not _is_overlay_open:
						_on_test_skip_round()
						get_viewport().set_input_as_handled()
				KEY_ESCAPE:
					# Esc: close the Quick Settings drawer or inventory if open, otherwise begin the
					# hold-to-exit (a stray tap can't dump the run; releasing cancels — see the key-up
					# branch below). The shop captures Esc itself (it continues) before it reaches here; a
					# storyboard leaves it to this hold; as does a mini-game; the fork screen intentionally does not (no escape in
					# real play). The bake
					# wait mutes the hotkeys through _is_overlay_open too, but it has no timeout —
					# Esc stays open there so the menu route is always reachable. So it does through a QTE
					# holding the round, and for an author testing a fork or a mini-game, whose screens
					# have no way out of their own.
					if (
						not _is_overlay_open
						or _bake_waiting
						or _held_qte != null
						or _device_hold
						or _overlay_exits_by_hold()
					):
						if is_instance_valid(_session_panel):
							_session_panel.close()
						elif is_instance_valid(_inventory_panel):
							_inventory_panel.close()
						else:
							_begin_exit_hold()
						get_viewport().set_input_as_handled()
				KEY_S:
					# S: toggle the in-play Quick Settings drawer (stroke range + delay).
					if not _is_overlay_open:
						_on_session_settings_pressed()
						get_viewport().set_input_as_handled()
				# Arrow keys nudge the stroke range, but only while the drawer is open: ↑/↓ max, →/← min.
				KEY_UP:
					if is_instance_valid(_session_panel):
						_session_panel.nudge_range(0, STROKE_RANGE_STEP)
						get_viewport().set_input_as_handled()
				KEY_DOWN:
					if is_instance_valid(_session_panel):
						_session_panel.nudge_range(0, -STROKE_RANGE_STEP)
						get_viewport().set_input_as_handled()
				KEY_LEFT:
					if is_instance_valid(_session_panel):
						_session_panel.nudge_range(-STROKE_RANGE_STEP, 0)
						get_viewport().set_input_as_handled()
				# Live delay nudges (±10 ms) during play: [ / ] = serial, ; / ' = intiface.
				KEY_BRACKETLEFT:
					if not _is_overlay_open:
						_nudge_serial_delay(-DELAY_STEP)
						get_viewport().set_input_as_handled()
				KEY_BRACKETRIGHT:
					if not _is_overlay_open:
						_nudge_serial_delay(DELAY_STEP)
						get_viewport().set_input_as_handled()
				KEY_SEMICOLON:
					if not _is_overlay_open:
						_nudge_intiface_delay(-DELAY_STEP)
						get_viewport().set_input_as_handled()
				KEY_APOSTROPHE:
					if not _is_overlay_open:
						_nudge_intiface_delay(DELAY_STEP)
						get_viewport().set_input_as_handled()
		elif not key_event.pressed and _release_qte(_qte_key_name(key_event.keycode)):
			get_viewport().set_input_as_handled()  # the end of a Quick-Time Event hold
		elif not key_event.pressed and key_event.keycode == KEY_ESCAPE:
			# Esc released — abort an in-progress hold-to-exit (a no-op when none is running).
			_cancel_exit_hold()
		elif not key_event.pressed and key_event.keycode == KEY_F:
			_cancel_finish_hold()  # F released before the "I came" hold filled


# ---------------------------------------------------------------------------
# Signals
# ---------------------------------------------------------------------------

# Animated HUD counters: the score/coin labels count up (or down) to their new
# value and flash a colour + scale pulse — green for a gain, red for a loss — so
# rewards feel earned and the pause-penalty drain is actually visible.
const COUNTER_DURATION: float = 0.45
const PULSE_DURATION: float = 0.35

var _score_shown: int = 0
var _coin_shown: int = 0
# Per-label [count, scale, colour] tweens, killed/replaced on each change so
# rapid score ticks chase the target instead of stacking.
var _counter_tweens: Dictionary = {}


func _on_score_changed(total: int) -> void:
	if _finishing:
		return  # frozen at "I came": aftercare strokes score nothing, so the HUD mustn't count them up
	_animate_counter(_score_lbl, _score_shown, total, "%d PTS", _score_colour(), false)
	_score_shown = total


# Rolls `lbl` from from_val→to_val with a count-up tween and a gain/loss pulse.
# `fmt` is a printf format taking one int (e.g. "%d PTS"). `instant` snaps with
# no animation (used for the initial fill so the HUD doesn't pulse on round start).
func _animate_counter(
	lbl: Label, from_val: int, to_val: int, fmt: String, base_color: Color, instant: bool
) -> void:
	for tw: Tween in _counter_tweens.get(lbl, []):
		if tw != null and tw.is_running():
			tw.kill()

	if instant or from_val == to_val:
		lbl.text = fmt % to_val
		lbl.scale = Vector2.ONE
		lbl.add_theme_color_override("font_color", base_color)
		_counter_tweens[lbl] = []
		return

	var pulse_color: Color = _meaning_on_hud_bar(
		UITheme.PAIR_GAIN if to_val > from_val else UITheme.PAIR_LOSS
	)

	var count_tw: Tween = create_tween()
	(
		count_tw
		. tween_method(
			_set_counter_text.bind(lbl, fmt), float(from_val), float(to_val), COUNTER_DURATION
		)
		. set_trans(Tween.TRANS_CUBIC)
		. set_ease(Tween.EASE_OUT)
	)

	lbl.pivot_offset = lbl.size / 2.0
	var scale_tw: Tween = create_tween()
	(
		scale_tw
		. tween_property(lbl, "scale", Vector2(1.12, 1.12), 0.10)
		. set_trans(Tween.TRANS_BACK)
		. set_ease(Tween.EASE_OUT)
	)
	(
		scale_tw
		. tween_property(lbl, "scale", Vector2.ONE, PULSE_DURATION - 0.10)
		. set_trans(Tween.TRANS_CUBIC)
		. set_ease(Tween.EASE_IN)
	)

	lbl.add_theme_color_override("font_color", pulse_color)
	var color_tw: Tween = create_tween()
	color_tw.tween_method(_set_counter_color.bind(lbl), pulse_color, base_color, PULSE_DURATION)

	_counter_tweens[lbl] = [count_tw, scale_tw, color_tw]


func _set_counter_text(value: float, lbl: Label, fmt: String) -> void:
	lbl.text = fmt % int(round(value))


func _set_counter_color(c: Color, lbl: Label) -> void:
	lbl.add_theme_color_override("font_color", c)


func _connect_signals() -> void:
	_video.finished.connect(_on_round_ended)
	_end_timer.timeout.connect(_on_round_ended)
	_pause_btn.pressed.connect(_toggle_pause)
	# MENU is hold-to-confirm too (matches Esc), so a misclick can't drop the run mid-play.
	_menu_btn.button_down.connect(_begin_exit_hold)
	_menu_btn.button_up.connect(_cancel_exit_hold)
	_menu_btn.tooltip_text = "Hold to exit to the main menu (or hold Esc)"
	# The other HUD buttons name their key too, the way MAP does.
	_pause_btn.tooltip_text = "Pause or resume (Space)"
	_inv_btn.tooltip_text = "Open your items (Tab)"
	# Options itself has no key; S is the nearer thing a player reaching for it usually wants.
	_options_btn.tooltip_text = "Open Options. Press S for Quick Settings (stroke range and delay)"
	_hide_timer.timeout.connect(_on_hide_timer_timeout)
	_pause_btn.mouse_entered.connect(_show_hud)
	_menu_btn.mouse_entered.connect(_show_hud)
	_options_btn.pressed.connect(_on_options_pressed)
	_options_btn.mouse_entered.connect(_show_hud)
	_inv_btn.pressed.connect(_on_inventory_pressed)
	_inv_btn.mouse_entered.connect(_show_hud)
	ScoreService.ScoreChanged.connect(_on_score_changed)
	CoinService.BalanceChanged.connect(_on_coin_balance_changed)
	GameState.CounterChanged.connect(_on_counter_changed)
	# One-shots first: they apply + consume before the chips render, so a fire-once item effect
	# (toll/interest/flag/counter) never flashes a chip.
	InventoryService.ActiveEffectsChanged.connect(_apply_oneshot_item_effects)
	InventoryService.ActiveEffectsChanged.connect(_refresh_effect_chips)
	InventoryService.ActiveEffectsChanged.connect(_handy_effects_changed)
	InventoryService.ActiveEffectsChanged.connect(_autoblow_effects_changed)
	InventoryService.ActiveEffectsChanged.connect(_reconcile_sensory)
	InventoryService.ActiveEffectsChanged.connect(_reconcile_hud_hide)
	# Override items don't join the effect list — they seize the device via the takeover coordinator.
	InventoryService.OverrideActivated.connect(_on_override_activated)
	# Item effects go through the same per-round, per-device substitution as the round's own.
	InventoryService.SetEffectExpresser(_express_item_effects)
	# Every successful activation, for the encounter conditions that count item use.
	InventoryService.connect("ItemActivated", _on_item_activated)
	InventoryService.connect("ItemUsed", _on_item_used)
	# ...and the refusals worth explaining, so a blocked click does not look like a broken item.
	InventoryService.connect("ItemRefused", _on_item_refused)
	# save_now utility item: writes a save mid-round so the player can resume
	# from the start of this round if they quit later. Doesn't end the run.
	InventoryService.connect("SaveRequested", _on_save_item_used)
	# skip_round utility item: ends the round here, paying nothing.
	InventoryService.connect("SkipRoundRequested", _on_skip_item_used)

	# Device-connection signals — surface a banner when the currently selected
	# output device drops its connection, and clear it on reconnect. We watch
	# both backends so an output-mode change in Options mid-game picks up the
	# correct state via _refresh_device_warning(). DeviceAdded / DeviceRemoved
	# matter independently of Connected/Disconnected: a device can drop
	# (battery, Bluetooth, USB unplug) while Intiface itself stays running.
	ButtplugService.connect("Connected", _on_intiface_changed)
	ButtplugService.connect("Disconnected", _on_intiface_changed)
	ButtplugService.connect(
		"DeviceAdded", func(_n: String, _i: int) -> void: _on_intiface_changed()
	)
	ButtplugService.connect("DeviceRemoved", func(_i: int) -> void: _on_intiface_changed())
	ButtplugService.connect("ErrorOccurred", _on_intiface_error)
	SerialDeviceService.connect(
		"Connected", func() -> void: _device_heard_from(DeviceHealth.SERIAL_ID)
	)
	SerialDeviceService.connect(
		"Disconnected",
		func() -> void: _device_dropped(DeviceHealth.SERIAL_ID, DeviceHealth.REASON_DEVICE)
	)
	RestimService.connect("Connected", func() -> void: _device_heard_from(DeviceHealth.RESTIM_ID))
	RestimService.connect(
		"Disconnected",
		func() -> void: _device_dropped(DeviceHealth.RESTIM_ID, DeviceHealth.REASON_UNKNOWN)
	)
	HandyService.dropped.connect(
		func(reason: String) -> void: _device_dropped(DeviceHealth.HANDY_ID, reason)
	)
	HandyService.came_back.connect(_on_handy_came_back)
	AutoblowService.answered.connect(_on_autoblow_answered)
	_route_device_health()


# ---------------------------------------------------------------------------
# Device connection state
# ---------------------------------------------------------------------------


# The banner at the top of a round: the stroker that has dropped and what to check, or else an extra that
# has (DeviceHealth.banner_text). Only for a device that was working earlier in this run, so a session
# with no toy never nags; it clears itself when the device is back.
func _refresh_device_warning() -> void:
	if _device_warning_banner == null:
		return
	var warning: String = _device_health.banner_text()
	_device_warning_banner.visible = warning != ""
	if warning != "":
		_device_warning_label.text = warning


# Works out again which devices this run is routed to, from the player's saved routing, and what is
# known of each right now. Called as the scene opens, as each round begins and when Options closes: the
# routing can only have changed there.
#
# A device is marked as working here only on what is true this moment (an open serial port, restim's open
# socket, a device Intiface lists). The Handy and the Autoblow keep a "connected" from their last sync,
# which says nothing of now: they are marked when a round actually starts on them.
func _route_device_health() -> void:
	var stroke_target: String = SettingsService.get_stroke_target()
	var vibration_routes: Dictionary = SettingsService.get_vibration_routes()
	var oscillate_routes: Dictionary = SettingsService.get_oscillate_routes()
	# restim is driven whenever it is connected, so once it has been seen it stays one of the devices:
	# dropped, it is still what dropped.
	var restim_in_use: bool = (
		RestimService.RestimConnected or _device_health.has_device(DeviceHealth.RESTIM_ID)
	)
	var routed: Array = DeviceHealth.routed_devices(
		stroke_target,
		vibration_routes,
		SettingsService.get_constrict_routes(),
		oscillate_routes,
		restim_in_use
	)
	# The script player falls back to the old output setting on exactly this (FunscriptPlayer
	# .BuildRoutingPlan): no stroke target, and no vibration or oscillate route.
	if stroke_target == "" and vibration_routes.is_empty() and oscillate_routes.is_empty():
		var old_stroker: Dictionary = _stroker_of_the_old_output_setting()
		if old_stroker.is_empty():
			# Its device is not there to be found now: the one tracked so far is still the stroker.
			old_stroker = _device_health.stroker()
		if not old_stroker.is_empty():
			routed = routed.filter(
				func(device: Dictionary) -> bool: return device["id"] != old_stroker["id"]
			)
			(
				routed
				. push_front(
					{
						"id": old_stroker["id"],
						"name": old_stroker["name"],
						"role": DeviceHealth.ROLE_STROKER,
					}
				)
			)
	_device_health.set_devices(routed)
	if SerialDeviceService.SerialConnected:
		_device_health.heard_from(DeviceHealth.SERIAL_ID)
		_last_serial_port = SerialDeviceService.ConnectedPortName
	if RestimService.RestimConnected:
		_device_health.heard_from(DeviceHealth.RESTIM_ID)
	_reconcile_intiface_devices()
	if _playing_on_without != "" and not _device_health.is_dropped(_playing_on_without):
		_playing_on_without = ""  # it is back, or no longer routed: a later drop is held for
	_refresh_device_warning()


# A player who never set up routing is driven by the old output setting (FunscriptPlayer
# .BuildLegacyPlan): the serial device, or the device selected in Intiface. That one device is tracked as
# the stroker. {} when the setting is Intiface and its device is not listed now.
func _stroker_of_the_old_output_setting() -> Dictionary:
	if SettingsService.get_output_mode() == "serial":
		return {
			"id": DeviceHealth.SERIAL_ID,
			"name": DeviceHealth.name_of(DeviceHealth.SERIAL_ID),
			"role": DeviceHealth.ROLE_STROKER,
		}
	var active_name: String = ButtplugService.GetActiveDeviceName()
	if active_name == "":
		return {}
	for entry: Variant in ButtplugService.GetDeviceCatalog():
		var device_id: String = str((entry as Dictionary).get("id", ""))
		if DeviceHealth.name_of(device_id) == active_name:
			return {"id": device_id, "name": active_name, "role": DeviceHealth.ROLE_STROKER}
	return {}


# A service says a device is working (a command went through, or it connected).
func _device_heard_from(id: String) -> void:
	_on_device_event(id, _device_health.heard_from(id))


# A service says a device has disconnected.
func _device_dropped(id: String, reason: String) -> void:
	_on_device_event(id, _device_health.dropped(id, reason))


# What a report about a device changed: a notice for a device that dropped or came back after working in
# this run, and the banner follows.
func _on_device_event(id: String, event: String) -> void:
	if event == DeviceHealth.EVENT_NONE:
		return
	var known: Dictionary = _device_health.device(id)
	print(
		(
			"GameLoop: %s %s (%s)"
			% [
				str(known.get("name", id)),
				"is back" if event == DeviceHealth.EVENT_BACK else "dropped",
				str(known.get("reason", "")) if event == DeviceHealth.EVENT_DROPPED else "",
			]
		)
	)
	if event == DeviceHealth.EVENT_BACK and id == _playing_on_without:
		_playing_on_without = ""  # a later drop of it is a new one, and is held for
	if bool(known.get("was_working", false)):
		var device_name: String = str(known.get("name", id))
		if event == DeviceHealth.EVENT_BACK:
			_show_toast("✓  %s IS BACK" % device_name.to_upper(), 3.0)
		elif str(known.get("role", "")) == DeviceHealth.ROLE_EXTRA:
			_show_toast("✕  %s" % DeviceHealth.title_of(device_name), 4.0)
	_refresh_device_warning()


# ── The round held for a dropped stroker (DEVICE_REMEDIATION_DESIGN.md section 3) ──


# Every frame: begins the hold when the stroker has dropped and the round can be held, and ends it when
# the stroker is back (or is no longer the stroker).
func _tick_device_hold() -> void:
	if not _device_hold:
		if _round_should_be_held_for_the_stroker():
			_begin_device_hold()
		else:
			_count_a_round_played_without_the_stroker()
		return
	if _round_is_ending():
		_drop_device_hold()  # the round went on its way under the card: nothing is left to resume
		return
	if _options_open:
		return  # the player is reconnecting it there: nothing is tried behind them, and nothing counts
	if not SettingsService.get_pause_on_stroker_drop():
		_play_on_without_the_stroker()  # "Keep playing" was picked in Options, opened from the card
		return
	if _device_health.stroker().is_empty():
		_end_device_hold(false)  # no stroker is routed any more (changed in Options): nothing to wait for
		return
	if _device_health.stroker_needs_the_round_held():
		if _count_in_ends_ms != 0:
			_stop_counting_in()  # it dropped again before the count was out
		_try_to_get_the_stroker_back_when_due()
		return
	# The stroker is back: count in, then carry on.
	if _count_in_ends_ms == 0:
		_begin_counting_in()
	elif Time.get_ticks_msec() >= _count_in_ends_ms:
		_end_device_hold(true)
	else:
		_show_the_count()


# The round is finished or on its way out: ended, "I came" confirmed, its outcome playing, or the player
# leaving.
func _round_is_ending() -> bool:
	return (
		_round_ended_guard
		or _finish_tearing_down
		or _outcome_playing
		or _leaving_for_the_end_screen
		or _exiting
	)


# A round that plays on while the stroker is dropped (the player chose to, on the card or in Options) is counted
# once, however long the stroker stays away, and the run is marked for it: it is not the run a stroker played.
func _count_a_round_played_without_the_stroker() -> void:
	if _this_round_counted_as_strokerless or not _device_health.stroker_needs_the_round_held():
		return
	if _round_is_ending() or _is_overlay_open or not _video.is_playing():
		return
	_this_round_counted_as_strokerless = true
	_strokerless_rounds_this_run += 1
	print(
		"GameLoop: round played without the stroker (%d in this run)" % _strokerless_rounds_this_run
	)


func _round_should_be_held_for_the_stroker() -> bool:
	if not _device_health.stroker_needs_the_round_held():
		return false
	if str(_device_health.stroker()["id"]) == _playing_on_without:
		return false
	if not SettingsService.get_pause_on_stroker_drop():
		return false
	# Not a round on its way out; and the player's own pause, Options and the map are left alone.
	if _round_is_ending() or _paused or _options_open or _map_open:
		return false
	# A storyboard, shop, fork or game is held where it stands: a device can drop there as well as in a round.
	if _screen_to_hold() != null:
		return true
	# Otherwise only a round that is playing, with nothing else over it (a quick-time event is answered first).
	return _video.is_playing() and not _is_overlay_open


# The screen that is up between rounds, if one is: what a hold there makes stand still.
func _screen_to_hold() -> Control:
	if not _is_overlay_open or _bake_waiting or _held_qte != null:
		return null
	if not is_instance_valid(_current_overlay) or _current_overlay.is_queued_for_deletion():
		return null
	return _current_overlay


# Stops everything the round drives, as a quick-time event's hold does, and shows the card. Not the
# player's pause: _paused stays false, so there is no pause penalty and a boss does not heal, and the
# Restless curse, which forbids the player pausing, does not come into it.
func _begin_device_hold() -> void:
	var screen: Control = _screen_to_hold()
	_hold_is_over_a_screen = screen != null
	_device_hold = true
	_device_hold_began_ms = Time.get_ticks_msec()
	_device_hold_run += 1
	_stroker_try_in_flight = false
	_next_stroker_try_ms = _device_hold_began_ms + int(DeviceHealth.RETRY_EVERY_SECS * 1000.0)
	_stroker_tries = 0
	_count_in_ends_ms = 0
	if screen != null:
		# The round's video, script and effects are stopped already under a screen. The screen itself stands
		# still: its clocks, its auto-advance and its keys.
		screen.process_mode = Node.PROCESS_MODE_DISABLED
		_show_device_card()
		return
	_is_overlay_open = true  # mutes the round's hotkeys, as a shop does
	# The HUD goes, as under a quick-time event's hold: the card stops the mouse, but a HUD button that
	# kept the keyboard's focus would still take Space and Enter from under it.
	_hud_suppressed = true
	_hud.visible = false
	_video.paused = true
	_end_timer.paused = true
	InventoryService.SetPaused(true)
	if is_instance_valid(_audio_cues):
		_audio_cues.set_paused(true)
	FunscriptPlayer.Pause()
	_handy_pause()
	_autoblow_pause()
	_show_device_card()


# Takes the card away and lets the round carry on. `stroker_is_back`: the device answered again (the round
# is started on it afresh), as against the player playing on without it.
func _end_device_hold(stroker_is_back: bool) -> void:
	var was_over_a_screen: bool = _hold_is_over_a_screen
	_drop_device_hold()
	if was_over_a_screen:
		return  # nothing of a round was stopped for it: the next round starts on the device as any round does
	# With the player's own pause or Options still up, that is what resumes the round, when it ends.
	if _paused or _options_open:
		return
	_video.paused = false
	InventoryService.SetPaused(_effect_lingering)
	FunscriptPlayer.Resume()
	if stroker_is_back:
		_start_the_stroker_again()
	elif str(_device_health.stroker().get("id", "")) == DeviceHealth.AUTOBLOW_ID:
		# Playing on without it: an Autoblow that was tried has forgotten the round's script (the check
		# clears it), so it is started on the round from nothing; if it is still gone, that just fails.
		_handy_resume()
		if not AutoblowService.is_override_active():
			_autoblow_begin_round(_round_script_path)
	else:
		_handy_resume()
		_autoblow_resume()


# Takes the hold and its card away without resuming anything, and puts back what only the hold stopped:
# the HUD, the boss's sounds and the end timer, which neither the player's pause nor Options touch.
func _drop_device_hold() -> void:
	_device_hold = false
	_count_in_ends_ms = 0
	if is_instance_valid(_device_card):
		_device_card.queue_free()
	_device_card = null
	_device_card_title = null
	_device_card_advice = null
	_device_card_status = null
	_device_card_play_on = null
	_device_card_resume_now = null
	_device_card_restart = null
	if _hold_is_over_a_screen:
		_hold_is_over_a_screen = false
		_let_the_held_screen_go()
		return
	_is_overlay_open = false
	_hud_suppressed = false
	if not _curse_hud_hidden and not _hud_held_for_transition:
		_hud.visible = true
	_end_timer.paused = _paused
	if is_instance_valid(_audio_cues):
		_audio_cues.set_paused(false)


# The screen a hold made stand still has the keys and its clocks again.
func _let_the_held_screen_go() -> void:
	if not is_instance_valid(_current_overlay):
		return
	if _current_overlay is MiniGameScreen:
		(_current_overlay as MiniGameScreen).carry_on()
	else:
		_current_overlay.process_mode = Node.PROCESS_MODE_INHERIT


# The stroker is back after a hold. A serial or Intiface device follows the video the moment the script
# player resumes. The Handy and the Autoblow are started on the round from nothing, as a round's start
# does: the session it had is stale, and a round that began without it never had one. Not while an
# override item owns the device, which seats its own stream.
#
# A Handy that cannot be started on it after all has dropped again (it answered, then went before the count
# was out): that is reported, so the round is held for it again rather than played on without a word. A
# failed Autoblow start reports itself (_autoblow_begin_round).
func _start_the_stroker_again() -> void:
	var stroker_id: String = str(_device_health.stroker().get("id", ""))
	if stroker_id == DeviceHealth.HANDY_ID and not HandyService.is_override_active():
		await _handy_begin_round(_round_script_path)
		if is_inside_tree() and not _handy_ready and _round_script_path != "":
			_device_dropped(DeviceHealth.HANDY_ID, HandyService.why_unreachable())
	elif stroker_id == DeviceHealth.AUTOBLOW_ID and not AutoblowService.is_override_active():
		_autoblow_begin_round(_round_script_path)
	else:
		_handy_resume()
		_autoblow_resume()


# The card over a held round: which device dropped and what to check, and the ways on.
func _show_device_card() -> void:
	var the_stroker: Dictionary = _device_health.stroker()
	var overlay: ColorRect = ColorRect.new()
	overlay.color = Color(0.0, 0.0, 0.0, 0.82)
	overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(overlay)
	_device_card = overlay

	var center: CenterContainer = CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	overlay.add_child(center)
	# A card of its own, so the words read over a bright picture as well as a dark one.
	var card: PanelContainer = PanelContainer.new()
	var card_box: StyleBoxFlat = UITheme.panel_box(UITheme.AMBER)
	card_box.content_margin_left = DEVICE_CARD_PAD_X
	card_box.content_margin_right = DEVICE_CARD_PAD_X
	card_box.content_margin_top = DEVICE_CARD_PAD_Y
	card_box.content_margin_bottom = DEVICE_CARD_PAD_Y
	card.add_theme_stylebox_override("panel", card_box)
	center.add_child(card)
	var column: VBoxContainer = VBoxContainer.new()
	column.add_theme_constant_override("separation", 14)
	card.add_child(column)

	_device_card_title = Label.new()
	_device_card_title.text = DeviceHealth.title_of(str(the_stroker.get("name", "")))
	_device_card_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	UITheme.style_heading(_device_card_title, 22, UITheme.AMBER)
	column.add_child(_device_card_title)

	_device_card_advice = Label.new()
	_device_card_advice.text = DeviceHealth.advice_for(str(the_stroker.get("reason", "")))
	_device_card_advice.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	UITheme.style_label(_device_card_advice, UITheme.WHITE_SOFT, 14, false)
	column.add_child(_device_card_advice)

	_device_card_status = Label.new()
	_device_card_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	UITheme.style_label(_device_card_status, UITheme.TEXT_HINT, 12, false)
	column.add_child(_device_card_status)
	_show_the_tries()

	var buttons: HBoxContainer = HBoxContainer.new()
	buttons.alignment = BoxContainer.ALIGNMENT_CENTER
	buttons.add_theme_constant_override("separation", 12)
	column.add_child(buttons)
	var play_on: Button = Button.new()
	play_on.text = "PLAY ON WITHOUT IT"
	play_on.tooltip_text = UITheme.wrap_tip(
		"Carry on with no stroker. If the device comes back it rejoins by itself."
	)
	UITheme.style_button(play_on, UITheme.PURPLE_MID)
	play_on.pressed.connect(_play_on_without_the_stroker)
	buttons.add_child(play_on)
	_device_card_play_on = play_on
	var resume_now: Button = Button.new()
	resume_now.text = "RESUME NOW"
	resume_now.tooltip_text = UITheme.wrap_tip("Carry on without waiting for the count.")
	UITheme.style_button_primary(resume_now, 16, 10)  # going on is the card's one solid button
	resume_now.pressed.connect(_end_device_hold.bind(true))
	resume_now.visible = false  # only while counting in
	buttons.add_child(resume_now)
	_device_card_resume_now = resume_now
	var restart: Button = Button.new()
	restart.text = "RESTART ROUND"
	restart.tooltip_text = (
		UITheme
		. wrap_tip(
			"Play this round again from its start, exactly as it began: the same clip and the same twists, with your coins and items as they were. What you scored in it is taken back."
		)
	)
	UITheme.style_button(restart, UITheme.PURPLE_MID)
	restart.pressed.connect(_restart_round)
	restart.visible = _can_restart_round()
	buttons.add_child(restart)
	_device_card_restart = restart
	var options: Button = Button.new()
	options.text = "OPTIONS"
	options.tooltip_text = UITheme.wrap_tip("Open the connection settings to reconnect the device.")
	UITheme.style_button(options, UITheme.PURPLE_MID)
	options.pressed.connect(_on_options_pressed)
	buttons.add_child(options)
	play_on.grab_focus()  # the keyboard is the card's, not a HUD button's under it
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE  # hidden while a round plays


# ── RESTART ROUND (DEVICE_REMEDIATION_DESIGN.md section 4) ──


# Keeps what the round about to load begins from: coins, bonus score, owned items and running effects, and
# the run's flags, counters, pool clips and mini-game attempts. Before its opening gift, interest or toll,
# which RESTART ROUND then pays once, against this state.
func _take_the_round_start() -> void:
	_safe_words_used_this_round = 0
	_restarts_of_this_round = _restarts_resumed_into_round
	_restarts_resumed_into_round = 0
	_round_start = {
		"node_id": GameState.CurrentNodeId(),
		"coins": CoinService.Balance,
		"bonus_score": ScoreService.BonusScore,
		"inventory": InventoryService.CaptureRoundStart(),
		"run_state": GameState.CaptureRoundStart(),
	}


# Whether the round on screen can be restarted: its start is known, and it is playing, not ending, and not
# a round played after "I came".
func _can_restart_round() -> bool:
	if _round_start.is_empty() or _finishing or _round_is_ending():
		return false
	return str(_round_start.get("node_id", "")) == GameState.CurrentNodeId()


# RESTART ROUND: the round is ended without being played out (no score banked, nothing paid, nothing
# logged), everything it began from is put back, and it is loaded again with the rolls it had. Not a new
# round: the round's number stays as it is. If the stroker is still gone, the round is held again at its
# first frame, under the same card.
func _restart_round() -> void:
	if not _can_restart_round():
		return
	_round_ended_guard = true  # nothing else ends this pass
	_device_hold_run += 1  # a try at the device still under way is not answered for this round
	_hud_held_for_transition = true  # the HUD comes back under the cover, not in front of the player
	_hide_finish_button()
	_drop_device_hold()
	_remove_warmup_skip_button()
	_end_timer.stop()  # a round without video ends on this timer, which must not end the next pass
	_finish_round_timeline()
	_handy_stop()
	_autoblow_stop()
	ScoreService.DiscardRound()
	FunscriptPlayer.Stop()
	# Stopped, not left paused: the round as it reloads un-pauses the player before its new clip is loaded,
	# and an effect round shows its reveal card in between, over whatever clip is still there.
	_video.stop()
	_exit_boss_mode()
	# The effect clock stays stopped through the fade: what the round began from goes back under the cover,
	# clock and all, as the round is loaded again.
	InventoryService.SetPaused(true)
	_rolls_to_replay = _round_rolls.duplicate(true)
	# Never empty, so a round that rolled nothing still reads as a restart when it is loaded again and keeps
	# the start (and the restart count) it has.
	_rolls_to_replay["restarted"] = true
	_restarts_this_run += 1
	_restarts_of_this_round += 1
	print("GameLoop: round restarted (%d in this run)" % _restarts_this_run)
	await _transition_swap(_reload_the_restarted_round)


# Under the cover of the restart's transition: what the round began from is put back, and it is loaded again.
func _reload_the_restarted_round() -> void:
	_put_back_the_round_start()
	InventoryService.SetPaused(false)
	_load_current_item()


func _put_back_the_round_start() -> void:
	CoinService.SetBalance(int(_round_start.get("coins", CoinService.Balance)))
	ScoreService.RestoreBonusScore(int(_round_start.get("bonus_score", ScoreService.BonusScore)))
	InventoryService.RestoreRoundStart(_round_start.get("inventory", {}))
	GameState.RestoreRoundStart(_round_start.get("run_state", {}))
	# A Safe Word used in the round made a save, which stays: the word is spent, as it would be without the
	# restart. Given back, it would be a save for nothing.
	for _used: int in _safe_words_used_this_round:
		_take_one_safe_word()


func _take_one_safe_word() -> void:
	for owned: Variant in InventoryService.GetItems():
		if owned is Dictionary and str((owned as Dictionary).get("kind", "")) == "save_now":
			InventoryService.ConsumeItem(str((owned as Dictionary).get("id", "")))
			return


# PLAY ON WITHOUT IT: the round resumes with no stroker, and this drop is not held for again.
func _play_on_without_the_stroker() -> void:
	_playing_on_without = str(_device_health.stroker().get("id", ""))
	_end_device_hold(false)


# The card while it waits: that the round is held at no cost, and that FHJ is trying to get the device back.
func _show_the_tries() -> void:
	if _device_card_status == null:
		return
	var trying: String = (
		"Trying to reconnect…"
		if _stroker_tries == 0
		else "Trying to reconnect… (tried %d times)" % _stroker_tries
	)
	var what_waits: String = (
		"This screen is waiting" if _hold_is_over_a_screen else "The round is paused"
	)
	_device_card_status.text = (
		"%s, at no cost to your score. %s It carries on when the device is back."
		% [what_waits, trying]
	)


func _try_to_get_the_stroker_back_when_due() -> void:
	if _stroker_try_in_flight or Time.get_ticks_msec() < _next_stroker_try_ms:
		return
	_try_to_get_the_stroker_back()


# One try at getting the stroker back, in the way that suits it. Nothing it does moves the device: the round
# starts on it again only when the count-in is over.
# - Serial: the port it was on is opened again, once the system lists it.
# - Intiface: connect to Intiface again if it closed, else ask it now and then to look for devices.
# - The Handy and the Autoblow: asked whether the device itself answers.
# A serial or Intiface device that is back reports it through its own signals; the other two through this.
func _try_to_get_the_stroker_back() -> void:
	_stroker_try_in_flight = true
	_stroker_tries += 1
	var hold_run: int = _device_hold_run
	var stroker_id: String = str(_device_health.stroker().get("id", ""))
	var answered: bool = false
	if stroker_id == DeviceHealth.HANDY_ID:
		answered = await HandyService.device_answers()
	elif stroker_id == DeviceHealth.AUTOBLOW_ID:
		answered = await AutoblowService.connect_and_check()
	elif stroker_id == DeviceHealth.SERIAL_ID:
		_open_the_serial_port_again()
	elif DeviceHealth.is_intiface_id(stroker_id):
		_reach_the_intiface_device()
	if not is_inside_tree() or hold_run != _device_hold_run:
		return  # the scene is gone, or another hold has begun: its own tries answer for it
	_stroker_try_in_flight = false
	var still_the_stroker: bool = str(_device_health.stroker().get("id", "")) == stroker_id
	if not _device_hold:
		# PLAY ON was pressed while this try was under way, and the device answered: the answer set a new
		# session up on it, so the round is started on it again there and then.
		if answered and still_the_stroker and not _round_is_ending():
			_device_heard_from(stroker_id)
			if not (_paused or _options_open):
				_start_the_stroker_again()
		return
	if answered and still_the_stroker:
		_device_heard_from(stroker_id)
	var now: int = Time.get_ticks_msec()
	var gone_for_secs: float = (now - _device_hold_began_ms) / 1000.0
	_next_stroker_try_ms = now + int(DeviceHealth.retry_delay_secs(gone_for_secs) * 1000.0)
	if _count_in_ends_ms == 0:
		_show_the_tries()  # not over the count


func _open_the_serial_port_again() -> void:
	var port: String = _last_serial_port
	if port == "":
		port = SettingsService.get_serial_port()
	if port == "":
		return
	for listed: String in SerialDeviceService.GetAvailablePorts():
		if listed.nocasecmp_to(port) == 0:
			SerialDeviceService.Connect(listed, SettingsService.get_serial_baud())
			return
	# Not listed: not plugged in yet.


# Connects to Intiface afresh, as CONNECT in Options does, and between connections asks it to look for
# devices. A fresh connection is made when Intiface reads as closed, and also after a look found nothing: a
# connection that Intiface closed (it was stopped and started again) can still read as open here, and every
# command on it then fails without a word (seen 2026-12-04). One connection attempt at a time.
func _reach_the_intiface_device() -> void:
	var now: int = Time.get_ticks_msec()
	if now - _last_intiface_connect_ms < INTIFACE_CONNECT_GIVES_UP_MS:
		return  # the last attempt may still be under way
	var looked_since_connecting: bool = _last_intiface_scan_ms > _last_intiface_connect_ms
	var looked_long_enough: bool = now - _last_intiface_scan_ms >= INTIFACE_SCAN_EVERY_MS
	if not ButtplugService.BpConnected or (looked_since_connecting and looked_long_enough):
		var address: String = SettingsService.get_intiface_address()
		if address == "":
			return
		_last_intiface_connect_ms = now
		print("GameLoop: connecting to Intiface again at %s" % address)
		ButtplugService.ConnectToIntiface(address)
	elif looked_long_enough:
		_last_intiface_scan_ms = now
		print("GameLoop: asking Intiface to look for devices")
		ButtplugService.StartScan()


# The stroker is back: the card says so and counts down, and the round carries on when the count is out.
func _begin_counting_in() -> void:
	_count_in_ends_ms = Time.get_ticks_msec() + COUNT_IN_SECS * 1000
	if _device_card_title != null:
		_device_card_title.text = (
			"%s IS BACK" % str(_device_health.stroker().get("name", "")).to_upper()
		)
		UITheme.style_label(_device_card_title, UITheme.SUCCESS, 22, true)
	if _device_card_status != null:
		_device_card_status.text = (
			"It carries on from here."
			if _hold_is_over_a_screen
			else "The round carries on where it stopped."
		)
	if _device_card_play_on != null:
		_device_card_play_on.visible = false
	if _device_card_resume_now != null:
		_device_card_resume_now.visible = true
		_device_card_resume_now.grab_focus()
	_show_the_count()


func _show_the_count() -> void:
	if _device_card_advice == null:
		return
	var secs_left: int = ceili((_count_in_ends_ms - Time.get_ticks_msec()) / 1000.0)
	_device_card_advice.text = "Carrying on in %d…" % maxi(1, secs_left)


# It dropped again during the count: the card goes back to waiting for it.
func _stop_counting_in() -> void:
	_count_in_ends_ms = 0
	var the_stroker: Dictionary = _device_health.stroker()
	if _device_card_title != null:
		_device_card_title.text = DeviceHealth.title_of(str(the_stroker.get("name", "")))
		UITheme.style_label(_device_card_title, UITheme.AMBER, 22, true)
	if _device_card_advice != null:
		_device_card_advice.text = DeviceHealth.advice_for(str(the_stroker.get("reason", "")))
	if _device_card_resume_now != null:
		_device_card_resume_now.visible = false
	if _device_card_play_on != null:
		_device_card_play_on.visible = true
		_device_card_play_on.grab_focus()
	_show_the_tries()


# Intiface connected or closed, or one of its devices came or went. Each routed Intiface device is
# working or dropped according to whether Intiface lists it now, and when one of them has just turned up,
# perhaps under another number, the round's routing is worked out again at once so that it moves.
func _on_intiface_changed() -> void:
	if _reconcile_intiface_devices():
		FunscriptPlayer.ResolveOutputAgain()
	_refresh_device_warning()


# Intiface refused or failed something. Written down while a round is held for a device, when FHJ is the
# one asking: Options shows its own errors.
func _on_intiface_error(message: String) -> void:
	if _device_hold:
		print("GameLoop: Intiface: %s" % message)


# Marks each routed Intiface device by whether Intiface lists it. True when one that was not listed is.
func _reconcile_intiface_devices() -> bool:
	var listed: Dictionary = {}
	for entry: Variant in ButtplugService.GetDeviceCatalog():
		listed[str((entry as Dictionary).get("id", ""))] = true
	var reason: String = (
		DeviceHealth.REASON_DEVICE if ButtplugService.BpConnected else DeviceHealth.REASON_SERVER
	)
	var one_turned_up: bool = false
	for id: String in _device_health.ids():
		if not DeviceHealth.is_intiface_id(id):
			continue
		if not listed.has(id):
			_device_dropped(id, reason)
		elif str(_device_health.device(id)["state"]) != DeviceHealth.STATE_WORKING:
			one_turned_up = true
			_device_heard_from(id)
	return one_turned_up


# The Handy's stream is taking points again after a drop. When it came back on a top-up, it is seated
# again where the video is: what was sent while it took nothing was lost, and the device is somewhere else.
func _on_handy_came_back(needs_reseating: bool) -> void:
	_device_heard_from(DeviceHealth.HANDY_ID)
	if needs_reseating and _handy_ready and not (_paused or _options_open or _device_hold):
		_handy_resume()


# The Autoblow was asked to start or stop its script and did, or did not, answer: the only moments a drop
# of it can be seen, with the service's own check every few seconds while the script plays.
func _on_autoblow_answered(ok: bool) -> void:
	if ok:
		_device_heard_from(DeviceHealth.AUTOBLOW_ID)
	else:
		_autoblow_ready = false  # whatever it was playing, it is not playing it now
		_device_dropped(DeviceHealth.AUTOBLOW_ID, DeviceHealth.REASON_UNKNOWN)


func _nudge_serial_delay(delta: int) -> void:
	var v: int = clampi(
		SettingsService.get_serial_delay_ms() + delta, -DELAY_HOTKEY_LIMIT_MS, DELAY_HOTKEY_LIMIT_MS
	)
	SettingsService.set_serial_delay_ms(v)
	SettingsService.save()
	FunscriptPlayer.SetSerialDelay(v)
	_show_delay_toast("Serial delay  %d ms" % v)
	if is_instance_valid(_session_panel):
		_session_panel.resync()


func _nudge_intiface_delay(delta: int) -> void:
	var v: int = clampi(
		SettingsService.get_intiface_delay_ms() + delta,
		-DELAY_HOTKEY_LIMIT_MS,
		DELAY_HOTKEY_LIMIT_MS
	)
	SettingsService.set_intiface_delay_ms(v)
	SettingsService.save()
	FunscriptPlayer.SetIntifaceDelay(v)
	_show_delay_toast("Intiface delay  %d ms" % v)
	if is_instance_valid(_session_panel):
		_session_panel.resync()


# Brief, reusable on-screen readout for the delay hotkeys (no label spam on rapid presses).
func _show_delay_toast(text: String) -> void:
	if not is_instance_valid(_delay_toast):
		_delay_toast = Label.new()
		_delay_toast.add_theme_font_size_override("font_size", 20)
		_delay_toast.add_theme_color_override("font_color", UITheme.CYAN)
		_delay_toast.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_delay_toast.anchor_left = 0.0
		_delay_toast.anchor_right = 1.0
		_delay_toast.anchor_top = 0.12
		_delay_toast.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(_delay_toast)
	_delay_toast.text = text
	_delay_toast.modulate.a = 1.0
	if _delay_toast_tween != null and _delay_toast_tween.is_valid():
		_delay_toast_tween.kill()
	_delay_toast_tween = create_tween()
	_delay_toast_tween.tween_interval(0.8)
	_delay_toast_tween.tween_property(_delay_toast, "modulate:a", 0.0, 0.4)


# ---------------------------------------------------------------------------
# Inventory / coins / effect chips
# ---------------------------------------------------------------------------


func _on_inventory_pressed() -> void:
	if is_instance_valid(_inventory_panel):
		_inventory_panel.close()
		return
	# Mutually exclusive with the Quick Settings drawer.
	if is_instance_valid(_session_panel):
		_session_panel.close()
	_inventory_panel = InventoryPanelScene.instantiate()
	_inventory_panel.journey_style = StyleInEffect.in_effect()
	_inventory_panel.closed.connect(_on_inventory_closed)
	add_child(_inventory_panel)


func _on_inventory_closed() -> void:
	_inventory_panel = null


func _on_coin_balance_changed(_balance: int) -> void:
	_refresh_coin_label()


# `instant` snaps to the balance with no count-up/pulse — used for the initial
# HUD fill during setup so the coins don't pulse before the run begins.
func _refresh_coin_label(instant: bool = false) -> void:
	var balance: int = CoinService.Balance
	_animate_counter(
		_coin_lbl, _coin_shown, balance, "♦ %d", _meaning_on_hud_bar(UITheme.AMBER), instant
	)
	_coin_shown = balance


func _refresh_effect_chips() -> void:
	for child in _chips_row.get_children():
		child.queue_free()
	# Blackout is decided over EVERY active effect; chips render the consolidated view so a multi-
	# effect item shows one chip, not one identical chip per bundled effect.
	var has_blackout: bool = false
	for effect: Dictionary in InventoryService.GetActiveEffects():
		if effect.get("kind", "") == "blackout":
			has_blackout = true
	# The override chip leads the row while a takeover is active (overrides aren't in the effect list).
	if _override_session.is_active():
		_chips_row.add_child(_make_override_chip())
	for effect: Dictionary in _visible_effects():
		_chips_row.add_child(_make_chip(effect))
	_video.visible = not has_blackout


# One representative effect per HUD chip. Effects from the same item activation (a shared non-empty
# id + start time) collapse to a single chip — a multi-effect modifier item is one item to the player,
# so it reads as one chip with the item's name. Boss / effect-round effects carry no start_time_ms and
# are never grouped, so each keeps its own chip.
func _visible_effects() -> Array:
	var out: Array = []
	var seen: Dictionary = {}
	for fx: Dictionary in InventoryService.GetActiveEffects():
		var id: String = str(fx.get("id", ""))
		if id != "" and fx.has("start_time_ms"):
			var key: String = "%s|%s" % [id, str(fx.get("start_time_ms"))]
			if seen.has(key):
				continue
			seen[key] = true
		out.append(fx)
	return out


func _make_chip(effect: Dictionary) -> Control:
	# Boons green, curses / boss modifiers red, player-activated shop items amber.
	var accent: Color
	if effect.get("benefit", false):
		accent = UITheme.SUCCESS
	elif effect.get("boss", false):
		accent = UITheme.DANGER
	else:
		accent = UITheme.AMBER
	var chip: PanelContainer = PanelContainer.new()
	chip.add_theme_stylebox_override(
		"panel", _chip_box(accent, _plain_chip_box(accent, EFFECT_CHIP_WASH))
	)

	var lbl: Label = _make_chip_label(accent)
	lbl.set_meta("effect_id", effect.get("id", ""))
	_update_chip_text(lbl, effect)
	chip.add_child(lbl)
	chip.set_meta("chip_label", lbl)
	return chip


func _update_chip_text(lbl: Label, effect: Dictionary) -> void:
	var name_str: String = (effect.get("name", "") as String).to_upper()
	# Boss forced modifiers last the whole round, and coin effects settle at round end (they don't run
	# on a wall clock) — neither shows a countdown.
	if (
		effect.get("boss", false)
		or String(effect.get("kind", "")) in ["coin_jackpot", "coin_penalty"]
	):
		lbl.text = name_str
		return
	var remaining: float = InventoryService.GetRemainingSeconds(effect)
	lbl.text = "%s  %ds" % [name_str, int(ceil(remaining))]


func _update_chip_countdowns() -> void:
	var effects: Array = _visible_effects()
	var override_on: bool = _override_session.is_active()
	# The override chip (when active) leads the row; a count mismatch (an override began/ended, or an
	# effect changed) triggers a full rebuild so the row re-forms with the right chips.
	if effects.size() + (1 if override_on else 0) != _chips_row.get_child_count():
		_refresh_effect_chips()
		return
	var offset: int = 0
	if override_on:
		var olbl: Label = _chips_row.get_child(0).get_meta("chip_label", null)
		if olbl != null:
			olbl.text = _override_chip_text()
		offset = 1
	for i in effects.size():
		var chip: Node = _chips_row.get_child(i + offset)
		var lbl: Label = chip.get_meta("chip_label", null)
		if lbl != null:
			_update_chip_text(lbl, effects[i])


# The HUD chip shown while an override owns the device. Toxic-green to match the override visual
# language; counts down the remaining bundle time like an effect chip.
# A chip's box: under a style, a plate of it edged in what the effect means; otherwise `plain`, as ever.
func _chip_box(meaning: Color, plain: StyleBoxFlat) -> StyleBoxFlat:
	return HudStyle.chip_box(meaning, _journey_look(), plain)


# A chip in the app's own look: a faint wash of `accent` inside a thin line of it, with rounded ends.
func _plain_chip_box(accent: Color, wash: float) -> StyleBoxFlat:
	var box: StyleBoxFlat = StyleBoxFlat.new()
	box.bg_color = Color(accent, wash)
	box.border_color = accent
	box.set_border_width_all(1)
	box.set_corner_radius_all(UITheme.PANEL_RADIUS)
	box.content_margin_left = EFFECT_CHIP_PAD_X
	box.content_margin_right = EFFECT_CHIP_PAD_X
	box.content_margin_top = EFFECT_CHIP_PAD_Y
	box.content_margin_bottom = EFFECT_CHIP_PAD_Y
	return box


# The words on a chip, in the colour that says what kind of effect it is. The app's own look letters them in the
# button font, like every other small label that names something.
func _make_chip_label(accent: Color) -> Label:
	var label: Label = Label.new()
	label.add_theme_color_override("font_color", _meaning_on_plate(accent))
	label.add_theme_font_size_override("font_size", EFFECT_CHIP_FONT_SIZE)
	if _journey_look().is_apps_own:
		label.add_theme_font_override("font", UITheme.button_font())
	return label


func _make_override_chip() -> Control:
	var accent: Color = UITheme.TOXIC_GREEN
	var chip: PanelContainer = PanelContainer.new()
	chip.add_theme_stylebox_override(
		"panel", _chip_box(accent, _plain_chip_box(accent, OVERRIDE_CHIP_WASH))
	)
	var lbl: Label = _make_chip_label(accent)
	lbl.text = _override_chip_text()
	chip.add_child(lbl)
	chip.set_meta("chip_label", lbl)
	return chip


func _override_chip_text() -> String:
	var title: String = (
		("▶ " + _override_item_name.to_upper()) if _override_item_name != "" else "▶ OVERRIDE"
	)
	return "%s  %ds" % [title, int(ceil(_override_session.remaining_ms() / 1000.0))]


# ---------------------------------------------------------------------------
# Layout
# ---------------------------------------------------------------------------


func _apply_layout() -> void:
	anchor_right = 1.0
	anchor_bottom = 1.0

	_bg.anchor_right = 1.0
	_bg.anchor_bottom = 1.0
	_bg.offset_left = 0
	_bg.offset_top = 0
	_bg.offset_right = 0
	_bg.offset_bottom = 0

	_video.anchor_left = 0.0
	_video.anchor_top = 0.0
	_video.anchor_right = 0.0
	_video.anchor_bottom = 0.0
	_video.offset_left = 0
	_video.offset_top = 0
	_video.offset_right = 0
	_video.offset_bottom = 0
	_video.position = Vector2.ZERO
	_video.size = get_viewport_rect().size

	_hud.anchor_right = 1.0
	_hud.anchor_bottom = 1.0

	_hud_bar.anchor_left = 0.0
	_hud_bar.anchor_right = 1.0
	_hud_bar.anchor_top = 1.0
	_hud_bar.anchor_bottom = 1.0
	_hud_bar.offset_top = -HUD_BAR_HEIGHT
	_hud_bar.offset_bottom = 0

	_hud_layout.add_theme_constant_override("separation", 16)
	_build_round_name_and_rule()

	# Progress: a thin line across the whole screen, on the bar's top edge.
	_progress.anchor_left = 0.0
	_progress.anchor_right = 1.0
	_progress.anchor_top = 1.0
	_progress.anchor_bottom = 1.0
	_progress.offset_left = 0
	_progress.offset_right = 0
	_progress.offset_top = -(HUD_BAR_HEIGHT + PROGRESS_LINE_HEIGHT)
	_progress.offset_bottom = -HUD_BAR_HEIGHT
	_progress.mouse_filter = Control.MOUSE_FILTER_IGNORE

	# Effect chips: a row across the middle of the bar, centred.
	_chips_row.anchor_left = 0.0
	_chips_row.anchor_right = 1.0
	_chips_row.anchor_top = 1.0
	_chips_row.anchor_bottom = 1.0
	_chips_row.offset_top = -(HUD_BAR_HEIGHT + CHIPS_ROW_HEIGHT) / 2.0
	_chips_row.offset_bottom = -(HUD_BAR_HEIGHT - CHIPS_ROW_HEIGHT) / 2.0
	_chips_row.alignment = BoxContainer.ALIGNMENT_CENTER
	_chips_row.add_theme_constant_override("separation", 8)
	_chips_row.mouse_filter = Control.MOUSE_FILTER_IGNORE

	# Device-disconnected banner — pinned to the top edge of the viewport,
	# centred horizontally, hidden by default. Lives outside _hud so the
	# auto-hide timer doesn't fade it away.
	_device_warning_banner = PanelContainer.new()
	_device_warning_banner.anchor_left = 0.5
	_device_warning_banner.anchor_right = 0.5
	_device_warning_banner.anchor_top = 0.0
	_device_warning_banner.anchor_bottom = 0.0
	_device_warning_banner.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_device_warning_banner.offset_top = 12
	_device_warning_banner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_device_warning_banner.visible = false
	add_child(_device_warning_banner)

	var banner_style: StyleBoxFlat = StyleBoxFlat.new()
	banner_style.bg_color = Color(
		UITheme.ERROR_SOFT.r, UITheme.ERROR_SOFT.g, UITheme.ERROR_SOFT.b, 0.92
	)
	banner_style.border_color = UITheme.ERROR_SOFT
	banner_style.border_width_left = 2
	banner_style.border_width_right = 2
	banner_style.border_width_top = 2
	banner_style.border_width_bottom = 2
	banner_style.content_margin_left = 18
	banner_style.content_margin_right = 18
	banner_style.content_margin_top = 8
	banner_style.content_margin_bottom = 8
	banner_style.corner_radius_top_left = 6
	banner_style.corner_radius_top_right = 6
	banner_style.corner_radius_bottom_left = 6
	banner_style.corner_radius_bottom_right = 6
	_device_warning_banner.add_theme_stylebox_override("panel", banner_style)

	_device_warning_label = Label.new()
	_device_warning_label.add_theme_color_override("font_color", UITheme.WHITE_SOFT)
	_device_warning_label.add_theme_font_size_override("font_size", 13)
	_device_warning_label.uppercase = true
	_device_warning_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_device_warning_banner.add_child(_device_warning_label)


# The HUD bar reads left to right: the round's number, its name (which takes the room left over), the
# counters together, a thin rule, then the buttons.
func _build_round_name_and_rule() -> void:
	_round_name_lbl = Label.new()
	_round_name_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_round_name_lbl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_round_name_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_round_name_lbl.clip_text = true
	_round_name_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_hud_layout.add_child(_round_name_lbl)
	_hud_layout.move_child(_round_name_lbl, _round_lbl.get_index() + 1)

	_hud_rule = ColorRect.new()
	_hud_rule.custom_minimum_size = Vector2(1, HUD_RULE_HEIGHT)
	_hud_rule.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_hud_rule.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hud_layout.add_child(_hud_rule)
	_hud_layout.move_child(_hud_rule, _pause_btn.get_index())


# ---------------------------------------------------------------------------
# Theme
# ---------------------------------------------------------------------------


func _on_colour_mode_changed(_mode: String) -> void:
	_apply_theme()


func _apply_theme() -> void:
	_bg.color = UITheme.BG

	var bar_style: StyleBoxFlat = StyleBoxFlat.new()
	bar_style.bg_color = UITheme.PANEL_BG_GAME
	bar_style.border_color = UITheme.PURPLE_BRIGHT
	bar_style.border_width_top = 1
	bar_style.content_margin_left = 20
	bar_style.content_margin_right = 20
	bar_style.content_margin_top = HudStyle.BAR_PAD_Y
	bar_style.content_margin_bottom = HudStyle.BAR_PAD_Y
	var look: JourneyStyle = _journey_look()
	_hud_bar.add_theme_stylebox_override("panel", HudStyle.bar_box(look, bar_style))
	# Connected once, however often the HUD is restyled; it draws nothing for a style with no picture.
	if not _hud_bar.draw.is_connected(_draw_hud_bar_picture):
		_hud_bar.draw.connect(_draw_hud_bar_picture)
	_hud_bar.queue_redraw()

	_round_lbl.add_theme_font_size_override("font_size", HudStyle.BAR_ROUND_FONT_SIZE)
	_round_lbl.uppercase = true
	HudStyle.make_heading(_round_lbl, _hud_text_colour(), look)
	_round_name_lbl.add_theme_color_override("font_color", look.quiet_words(UITheme.PURPLE_TEXT))
	_round_name_lbl.add_theme_font_size_override("font_size", HudStyle.BAR_ROUND_FONT_SIZE)
	_round_name_lbl.uppercase = true
	_hud_rule.color = look.apps_own_or(UITheme.BORDER, look.edge)

	_score_lbl.add_theme_color_override("font_color", _score_colour())
	_score_lbl.uppercase = true
	_coin_lbl.add_theme_color_override("font_color", _meaning_on_hud_bar(UITheme.COIN))
	_coin_lbl.uppercase = true
	for figure: Label in [_coin_lbl, _score_lbl]:
		HudStyle.letter_bar_figure(figure, look)
		ButtonLetters.centre_label(figure)

	_style_progress()
	# A typeface a style gave these the last time the HUD was styled doesn't outlive that style.
	for bar_button: Button in [_pause_btn, _inv_btn, _menu_btn, _options_btn]:
		bar_button.remove_theme_font_override("font")
	# Under a style PAUSE and INVENTORY are what a player reaches for, so they take the accent, and the two ways
	# out are quieter. The app's own look gives every button one rank, and leaves MENU as words only.
	HudStyle.style_bar_button(_pause_btn, look.accent, look, UITheme.PURPLE_BRIGHT)
	HudStyle.style_bar_button(_inv_btn, look.accent, look, UITheme.PURPLE_BRIGHT)
	HudStyle.style_bar_button(_options_btn, look.second, look, UITheme.PURPLE_BRIGHT)
	HudStyle.style_bar_leave_button(_menu_btn, look)
	for bar_button: Button in [_pause_btn, _inv_btn, _menu_btn, _options_btn]:
		_centre_bar_button_letters(bar_button)


# The panel the styled map sits in, edge to edge of the screen but for MAP_PANEL_MARGIN. It comes in two layers:
# the panel's surface under the map (`frame_only` false), and its frame's own lines over it (`frame_only` true).
func _make_map_panel(look: JourneyStyle, frame_only: bool) -> Panel:
	var panel: Panel = Panel.new()
	panel.set_anchors_preset(Control.PRESET_FULL_RECT)
	panel.offset_left = MAP_PANEL_MARGIN
	panel.offset_top = MAP_PANEL_MARGIN
	panel.offset_right = -MAP_PANEL_MARGIN
	panel.offset_bottom = -MAP_PANEL_MARGIN
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if frame_only:
		panel.add_theme_stylebox_override("panel", StyleBoxEmpty.new())
		panel.draw.connect(func() -> void: StylePanel.draw_frame(panel, look))
	else:
		panel.add_theme_stylebox_override("panel", MapStyle.panel_box(look))
		panel.draw.connect(
			func() -> void:
				StylePanel.draw_picture_in(panel, StylePanel.picture_area(panel.size, look), look)
		)
	return panel


# Puts a HUD bar button's letters on the same line as its neighbours', whatever symbol its label carries
# (ButtonLetters). Under the app's own look as well: the symbols are the same there.
func _centre_bar_button_letters(button: Button) -> void:
	ButtonLetters.centre(button, HudStyle.BAR_BUTTON_PAD_Y, HudStyle.BAR_BUTTON_PAD_Y)


# SKIP WARMUP: cyan in the app's own look, a style's accent under one.
func _skip_warmup_colour() -> Color:
	var look: JourneyStyle = _journey_look()
	return look.apps_own_or(UITheme.CYAN, look.accent)


# The style's picture along the HUD bar. Docked edge to edge, so it runs the bar's whole length, under its top
# edge.
func _draw_hud_bar_picture() -> void:
	StylePanel.draw_picture_in(
		_hud_bar, Rect2(Vector2.ZERO, _hud_bar.size).grow_side(SIDE_TOP, -1.0), _journey_look()
	)


# The round's name and the timer on the HUD bar.
func _hud_text_colour() -> Color:
	return _journey_look().text


# The score on the HUD bar: the style's accent, where the app's own is magenta.
func _score_colour() -> Color:
	return _journey_look().accent_words(UITheme.MAGENTA)


func _style_progress() -> void:
	# A line across the whole screen has no ends to round.
	var bg: StyleBoxFlat = StyleBoxFlat.new()
	bg.bg_color = Color(UITheme.PURPLE_DARK, 0.85)
	var fill: StyleBoxFlat = StyleBoxFlat.new()
	fill.bg_color = UITheme.PURPLE_BRIGHT

	var look: JourneyStyle = _journey_look()
	_progress.add_theme_stylebox_override("background", HudStyle.progress_track_box(look, bg))
	_progress.add_theme_stylebox_override("fill", HudStyle.progress_fill_box(look, fill))
	_progress.min_value = 0.0
	_progress.max_value = 1.0
	_progress.show_percentage = false
