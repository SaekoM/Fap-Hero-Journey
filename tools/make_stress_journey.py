"""Generate (and check) a large synthetic journey for stress-testing the journey builder.

The journey is written in the builder's own on-disk format (journey.json, Format 2) with
tiny generated funscripts in content/, so it shows up in the catalogue like any saved
journey and can be opened in the builder. Everything in it is obviously synthetic:
"Round 0001", "Storyboard 0001", "Fork 0001" and so on.

Shape (proportions modelled on real journeys): rounds and storyboards (2-5 lines each),
forks with 2-4 named choices that branch and rejoin (player choice, random, and
game-decided conditional forks gated on flags and counters), Loop Start / Loop End pairs
wired the way the builder wires them, a few shops and checkpoints, one aftercare
sequence, group frames around each chapter column and some sticky-note comments.

Run from the repository root:

    python tools/make_stress_journey.py --out "G:/journeys/STRESS_TEST_2000"
    python tools/make_stress_journey.py --out "G:/journeys/STRESS_TEST_2000" --nodes 2000 --seed 2000
    python tools/make_stress_journey.py --check "G:/journeys/STRESS_TEST_2000"

The output folder's name should equal the builder's sanitized journey name (spaces become
underscores, case kept), otherwise re-saving from the builder reports a name collision with
the folder itself. With the default name "STRESS TEST <nodes>" that is STRESS_TEST_<nodes>.

To remove the journey, delete its folder.
"""

import argparse
import hashlib
import json
import random
import re
import shutil
import sys
from collections import Counter, deque
from pathlib import Path

# ── Builder constants mirrored from the GDScript sources ─────────────────────────
GRID = 24  # GraphLayout.GRID: the canvas snap grid
ROW_H = 144  # GraphLayout.ROW_H (140) rounded up to the grid
COL_W = 336  # GraphLayout.COL_W (320) rounded up to the grid
NODE_WIDTH = 200  # GraphView.NODE_WIDTH
NODE_HEIGHT = 64  # GraphView.NODE_HEIGHT
CHAPTER_PITCH = 70 * GRID  # horizontal distance between chapter columns
ROWS_PER_CHAPTER = 64  # a chapter column is closed once it is this many rows tall

GRAPH_FORMAT = 2  # JourneyGraph.FORMAT_GRAPH
APP_VERSION = "0.9.3"  # project.godot config/version (CreatedWith is informational)
MIN_VERSION = "0.6.0"  # JourneyData.JOURNEY_MIN_APP_VERSION (no mini-games, <= 4 choices)
EFFECT_COLOR_NEUTRAL = "#99bfff"  # JourneyData.EFFECT_COLOR_NEUTRAL
DEFAULT_BGM_VOLUME = 0.6  # JourneyData.DEFAULT_BGM_VOLUME
GROUP_COLOR = "1ad9e6ff"  # Color.to_html() spelling, as the builder writes it

AFTERCARE_NODE_COUNT = 2
NODE_ID_PATTERN = re.compile(r"^n_[0-9a-f]{16}$")

FLAG_NAMES = [f"stress_flag_{i:02d}" for i in range(1, 7)]
COUNTER_NAMES = ["stress_meter", "stress_tokens", "stress_hidden"]

# (stem, duration in seconds, half-stroke in milliseconds) for the shared funscripts.
FUNSCRIPT_SPECS = [
    ("stress_slow", 30, 900),
    ("stress_medium", 45, 500),
    ("stress_fast", 60, 280),
    ("stress_mixed", 90, 0),  # 0 = varying tempo
]

# Relative weights of the block kinds the main flow is built from.
BLOCK_WEIGHTS = {
    "round": 26,
    "storyboard": 24,
    "flag_storyboard": 4,
    "choice_fork": 14,
    "random_fork": 7,
    "conditional_fork": 6,
    "loop": 5,
    "shop": 2,
    "checkpoint": 2,
}


def sanitize_folder_name(name):
    """Python port of JourneyData.sanitize_folder_name."""
    result = "".join("_" if ch == " " else ch for ch in name.strip() if ch not in '\\/:*?"<>|')
    result = result.rstrip(". ").lstrip(".")
    return result or "Journey"


def snap(value):
    return int(round(value / GRID) * GRID)


# ── Funscripts ───────────────────────────────────────────────────────────────


def make_funscript_actions(rng, duration_s, half_stroke_ms):
    actions = []
    at = 0
    up = False
    end_ms = duration_s * 1000
    while at <= end_ms:
        actions.append({"at": at, "pos": 100 if up else 0})
        up = not up
        step = half_stroke_ms if half_stroke_ms > 0 else rng.choice([220, 350, 500, 800, 1200])
        at += step
    if actions[-1]["at"] != end_ms:
        actions.append({"at": end_ms, "pos": 50})
    return actions


def write_funscripts(rng, content_dir):
    """Writes the shared funscripts and returns [{rel, count, length_ms}]."""
    pooled = []
    for stem, duration_s, half_stroke_ms in FUNSCRIPT_SPECS:
        actions = make_funscript_actions(rng, duration_s, half_stroke_ms)
        script = {
            "version": "1.0",
            "inverted": False,
            "range": 100,
            "metadata": {"title": stem, "creator": "make_stress_journey.py"},
            "actions": actions,
        }
        text = json.dumps(script, separators=(",", ":"))
        fingerprint = hashlib.sha256(text.encode("utf-8")).hexdigest()[:16]
        rel = f"content/{stem}__{fingerprint}.funscript"
        (content_dir.parent / rel).write_text(text, encoding="utf-8")
        pooled.append({"rel": rel, "count": len(actions), "length_ms": actions[-1]["at"]})
    return pooled


# ── Journey generation ───────────────────────────────────────────────────────


class StressJourney:
    """Builds the node graph block by block, tracking ids, positions and the open tails."""

    def __init__(self, rng, node_total, funscripts):
        self.rng = rng
        self.node_total = node_total
        self.funscripts = funscripts
        self.nodes = {}  # id -> {type, data, out, pos, aftercare?}, in creation order
        self.start = ""
        self.type_counts = Counter()
        self.round_folder_counter = 0
        # Edges whose "to" is still blank: they are wired to the next block's entry node.
        self.open_edges = []
        self.chapter = 0
        self.row = 0
        self.chapter_first_rows = {0: 0}
        self.chapter_bounds = {}  # chapter -> [min_x, min_y, max_x, max_y] of node boxes
        self.flags_in_play = []  # flags that some earlier node or choice can set
        self.counters_in_play = []  # counters that some earlier node or choice raises
        self.rounds_on_main_line = []

    # ── ids, names, positions ──

    def new_id(self):
        while True:
            node_id = "n_%016x" % self.rng.getrandbits(64)
            if node_id not in self.nodes:
                return node_id

    def next_label(self, node_type):
        self.type_counts[node_type] += 1
        return self.type_counts[node_type]

    def chapter_x(self, chapter):
        return chapter * CHAPTER_PITCH

    def place(self, chapter, column_offset, row):
        x = snap(self.chapter_x(chapter) + column_offset)
        y = snap(row * ROW_H)
        bounds = self.chapter_bounds.setdefault(chapter, [x, y, x, y])
        bounds[0] = min(bounds[0], x)
        bounds[1] = min(bounds[1], y)
        bounds[2] = max(bounds[2], x + NODE_WIDTH)
        bounds[3] = max(bounds[3], y + NODE_HEIGHT)
        return [float(x), float(y)]

    def add_node(self, node_type, data, pos):
        node_id = self.new_id()
        self.nodes[node_id] = {"type": node_type, "data": data, "out": [], "pos": pos}
        return node_id

    # ── node payloads (the canonical on-disk field sets the builder's save writes) ──

    def round_data(self):
        number = self.next_label("round")
        self.round_folder_counter += 1
        script = self.rng.choice(self.funscripts)
        return {
            "name": f"Round {number:04d}",
            "funscript_path": script["rel"],
            "video_path": "",
            "action_count": script["count"],
            "length_ms": script["length_ms"],
            "folder": "r%03d" % self.round_folder_counter,
            "coins": self.rng.choice([0, 0, 2, 5, 10]),
            "award_item": "",
            "axis_scripts": {},
            "vib_scripts": {},
            "estim_scripts": {},
            "boss_image": "",
            "boss_modifiers": [],
            "boss_tagline": "",
            "is_warmup": False,
            "round_type": "normal",
            "effects": [],
            "effect_random": True,
            "resolvable": False,
            "cleanse_cost": 50,
            "endure_reward": 0,
            "frame_color": EFFECT_COLOR_NEUTRAL,
            "card_accent": EFFECT_COLOR_NEUTRAL,
            "card_header": "EFFECT",
            "card_icon": "\u2726",
            "show_border": False,
            "effect_overrides": {},
            "sensory": [],
            "sensory_in_pool": False,
            "sensory_intensity": {},
            "sensory_rate": {},
            "gift_item": "",
            "show_reveal": True,
        }

    def storyboard_data(self):
        number = self.next_label("storyboard")
        line_count = self.rng.randint(2, 5)
        lines = [
            {
                "image": "",
                "speaker": self.rng.choice(["Narrator", "Guide", "Rival"]),
                "text": f"Synthetic line {i + 1} of {line_count} in Storyboard {number:04d}.",
            }
            for i in range(line_count)
        ]
        return {
            "name": f"Storyboard {number:04d}",
            "coins": 0,
            "item": "",
            "image": "",
            "setting": "",
            "setting_bg": "",
            "lines": lines,
        }

    def fork_data(self, resolution, cond_metric="score", cond_counter=""):
        number = self.next_label("fork")
        return {
            "title": f"Fork {number:04d}",
            "description": "",
            "setting": "",
            "setting_bg": "",
            "resolution": resolution,
            "cond_metric": cond_metric,
            "cond_decider": "game",
            "cond_pick": "random",
            "default_path": 0,
            "timeout_path": -1,
            "after_order": 0,
            "cond_counter": cond_counter,
            "layout": {},
        }

    @staticmethod
    def fork_edge(name):
        return {
            "to": "",
            "name": name,
            "description": "",
            "image_path": "",
            "image_fit": "",
            "weight": 1,
            "threshold": 0,
            "required_item": "",
            "cost": 0,
            "required_flag": "",
            "cond_counter": "",
            "set_flags": [],
            "clear_flags": [],
            "set_counters": {},
            "remove_items": [],
        }

    def shop_data(self):
        number = self.next_label("shop")
        return {
            "title": f"Shop {number:02d}",
            "mode": "pool",
            "count": 3,
            "price_multiplier": 1.0,
            "items": [],
            "guaranteed": [],
            "excluded": [],
            "layout": {},
            "setting": "",
            "setting_bg": "",
        }

    def checkpoint_data(self):
        number = self.next_label("checkpoint")
        return {"name": f"Checkpoint {number:02d}", "setting": "", "setting_bg": "", "layout": {}}

    # ── wiring ──

    def connect_open_edges(self, target_id):
        if not self.start:
            self.start = target_id
        for edge in self.open_edges:
            edge["to"] = target_id
        self.open_edges = []

    def open_single_edge(self, node_id):
        edge = {"to": ""}
        self.nodes[node_id]["out"] = [edge]
        self.open_edges.append(edge)

    def start_block(self, rows_needed):
        """Moves to a new chapter column when this block would make the current one too tall."""
        if self.row > 0 and self.row + rows_needed > ROWS_PER_CHAPTER:
            self.chapter += 1
            self.row = 0
            self.chapter_first_rows[self.chapter] = 0

    def chain(self, kinds, column_offset, first_row):
        """Creates a linear chain of nodes in one column; returns (first_id, last_id)."""
        first_id = last_id = ""
        for i, kind in enumerate(kinds):
            data = self.round_data() if kind == "round" else self.storyboard_data()
            node_id = self.add_node(kind, data, self.place(self.chapter, column_offset, first_row + i))
            if last_id:
                self.nodes[last_id]["out"] = [{"to": node_id}]
            else:
                first_id = node_id
            last_id = node_id
        return first_id, last_id

    def random_content_kinds(self, count):
        return [self.rng.choice(["round", "round", "storyboard", "storyboard"]) for _ in range(count)]

    # ── blocks: each returns the number of nodes it created ──

    def block_linear(self, kind, data):
        self.start_block(1)
        node_id = self.add_node(kind, data, self.place(self.chapter, 0, self.row))
        self.row += 1
        self.connect_open_edges(node_id)
        self.open_single_edge(node_id)
        if kind == "round":
            self.rounds_on_main_line.append(node_id)
        return 1

    def block_flag_storyboard(self):
        """A storyboard that sets a flag (and sometimes bumps a counter) for later gates."""
        data = self.storyboard_data()
        flag = self.rng.choice(FLAG_NAMES)
        data["set_flags"] = [flag]
        data["clear_flags"] = []
        if flag not in self.flags_in_play:
            self.flags_in_play.append(flag)
        if self.rng.random() < 0.5:
            counter = self.rng.choice(COUNTER_NAMES[:2])
            data["set_counters"] = {counter: self.rng.choice([1, 2, 3])}
            if counter not in self.counters_in_play:
                self.counters_in_play.append(counter)
        return self.block_linear("storyboard", data)

    def fork_block(self, data, edges, budget):
        """Lays out a fork whose choices each lead into a short branch, all rejoining afterwards."""
        branch_lengths = []
        for _ in edges:
            # Now and then one choice skips straight to the rejoin (an empty branch); never two,
            # so no two choices of a fork lead to the same node.
            skip = 0 not in branch_lengths and self.rng.random() < 0.1
            branch_lengths.append(0 if skip else self.rng.randint(1, 3))
        # Keep within the node budget: trim the longest branches first, never below one each.
        while 1 + sum(branch_lengths) > budget and max(branch_lengths) > 1:
            longest = branch_lengths.index(max(branch_lengths))
            branch_lengths[longest] -= 1
        self.start_block(1 + max(branch_lengths))
        fork_id = self.add_node("fork", data, self.place(self.chapter, 0, self.row))
        self.connect_open_edges(fork_id)
        self.nodes[fork_id]["out"] = edges
        count = 1
        branch_count = len(edges)
        for i, (edge, length) in enumerate(zip(edges, branch_lengths)):
            offset = (i - (branch_count - 1) / 2) * COL_W
            if length == 0:
                self.open_edges.append(edge)
                continue
            first_id, last_id = self.chain(self.random_content_kinds(length), offset, self.row + 1)
            edge["to"] = first_id
            self.open_single_edge(last_id)
            count += length
        self.row += 1 + max(branch_lengths)
        return count

    def block_choice_fork(self, budget):
        choice_count = self.rng.choice([2, 2, 3, 3, 4])
        edges = [self.fork_edge(f"Choice {chr(65 + i)}") for i in range(choice_count)]
        # Choices carry state changes, the way authors use them: set a flag, bump a counter.
        for edge in edges:
            roll = self.rng.random()
            if roll < 0.25:
                flag = self.rng.choice(FLAG_NAMES)
                edge["set_flags"] = [flag]
                if flag not in self.flags_in_play:
                    self.flags_in_play.append(flag)
            elif roll < 0.5:
                counter = self.rng.choice(COUNTER_NAMES)
                edge["set_counters"] = {counter: self.rng.choice([1, 2, 3])}
                if counter not in self.counters_in_play:
                    self.counters_in_play.append(counter)
            elif roll < 0.55 and self.flags_in_play:
                edge["clear_flags"] = [self.rng.choice(self.flags_in_play)]
        return self.fork_block(self.fork_data("choice"), edges, budget)

    def block_random_fork(self, budget):
        choice_count = self.rng.choice([2, 3, 4])
        edges = [self.fork_edge(f"Outcome {i + 1}") for i in range(choice_count)]
        for edge in edges:
            edge["weight"] = self.rng.choice([1, 1, 2, 3])
        return self.fork_block(self.fork_data("random"), edges, budget)

    def block_conditional_fork(self, budget):
        """A game-decided conditional fork: path 0 is the requirement-free default."""
        use_flag = bool(self.flags_in_play) and (not self.counters_in_play or self.rng.random() < 0.5)
        choice_count = self.rng.choice([2, 2, 3])
        if use_flag:
            data = self.fork_data("conditional", "flag")
            edges = [self.fork_edge("Default")]
            for flag in self.rng.sample(self.flags_in_play, min(choice_count - 1, len(self.flags_in_play))):
                edge = self.fork_edge(f"If {flag}")
                edge["required_flag"] = flag
                edges.append(edge)
        else:
            counter = self.rng.choice(self.counters_in_play)
            data = self.fork_data("conditional", "counter", counter)
            data["cond_pick"] = "highest"
            edges = [self.fork_edge("Default")]
            edges[0]["cond_counter"] = counter
            for tier in range(1, choice_count):
                edge = self.fork_edge(f"{counter} >= {tier * 2}")
                edge["cond_counter"] = counter
                edge["threshold"] = tier * 2
                edges.append(edge)
        if len(edges) < 2:
            return 0
        return self.fork_block(data, edges, budget)

    def block_loop(self, budget):
        """Loop Start -> body -> Loop End, End's loop_to = Start (as _create_loop_pair wires it)."""
        body_length = min(self.rng.randint(2, 3), budget - 2)
        if body_length < 1:
            return 0
        self.start_block(2 + body_length)
        start_id = self.add_node("loop_start", {}, self.place(self.chapter, 0, self.row))
        self.connect_open_edges(start_id)
        first_id, last_id = self.chain(self.random_content_kinds(body_length), 0, self.row + 1)
        self.nodes[start_id]["out"] = [{"to": first_id}]
        conditions = [{"kind": "repeats", "count": self.rng.choice([2, 2, 3])}]
        if self.rng.random() < 0.3:
            # An early exit on a flag that the body itself sets, so the exit is satisfiable.
            flag = self.rng.choice(FLAG_NAMES)
            body_data = self.nodes[first_id]["data"]
            body_data["set_flags"] = [flag]
            body_data.setdefault("clear_flags", [])
            conditions.append({"kind": "flag", "flag": flag})
            if flag not in self.flags_in_play:
                self.flags_in_play.append(flag)
        end_data = {"loop_to": start_id, "loop_combine": "any", "loop_conditions": conditions}
        end_id = self.add_node("loop_end", end_data, self.place(self.chapter, 0, self.row + 1 + body_length))
        self.nodes[last_id]["out"] = [{"to": end_id}]
        self.open_single_edge(end_id)
        self.row += 2 + body_length
        return 2 + body_length

    # ── assembly ──

    def build_main_flow(self, node_budget):
        remaining = node_budget
        kinds = list(BLOCK_WEIGHTS)
        weights = [BLOCK_WEIGHTS[k] for k in kinds]
        while remaining > 12:
            kind = self.rng.choices(kinds, weights)[0]
            budget = remaining - 1  # always leave room for the closing round
            if kind == "round":
                made = self.block_linear("round", self.round_data())
            elif kind == "storyboard":
                made = self.block_linear("storyboard", self.storyboard_data())
            elif kind == "flag_storyboard":
                made = self.block_flag_storyboard()
            elif kind == "choice_fork":
                made = self.block_choice_fork(budget)
            elif kind == "random_fork":
                made = self.block_random_fork(budget)
            elif kind == "conditional_fork":
                made = self.block_conditional_fork(budget) if (self.flags_in_play or self.counters_in_play) else 0
            elif kind == "loop":
                made = self.block_loop(budget)
            elif kind == "shop":
                made = self.block_linear("shop", self.shop_data())
            else:
                made = self.block_linear("checkpoint", self.checkpoint_data())
            remaining -= made
        # Fill the rest linearly, ending on a round.
        while remaining > 1:
            self.block_linear("storyboard", self.storyboard_data())
            remaining -= 1
        self.block_linear("round", self.round_data())
        # The final node ends the journey: no out-edge.
        for edge in self.open_edges:
            for node in self.nodes.values():
                if node["out"] and node["out"][0] is edge and node["type"] != "fork":
                    node["out"] = []
        self.open_edges = []

    def build_aftercare(self):
        """A storyboard -> round ending off the main graph, linked from a few rounds' "I came"."""
        chapter = -1
        story = self.storyboard_data()
        story["name"] = f"{story['name']} (aftercare)"
        story_id = self.add_node("storyboard", story, self.place(chapter, 0, 0))
        round_data = self.round_data()
        round_data["name"] = f"{round_data['name']} (aftercare)"
        round_id = self.add_node("round", round_data, self.place(chapter, 0, 1))
        self.nodes[story_id]["out"] = [{"to": round_id}]
        self.chapter_first_rows[chapter] = 0
        for linked in self.rng.sample(self.rounds_on_main_line, min(5, len(self.rounds_on_main_line))):
            self.nodes[linked]["aftercare"] = story_id
        return story_id

    def build(self):
        self.build_main_flow(self.node_total - AFTERCARE_NODE_COUNT)
        self.build_aftercare()
        return self.nodes

    # ── editor overlays ──

    def groups(self):
        out = []
        for chapter in sorted(self.chapter_bounds):
            min_x, min_y, max_x, max_y = self.chapter_bounds[chapter]
            label = "Aftercare" if chapter < 0 else f"Chapter {chapter + 1:02d}"
            out.append(
                {
                    "Pos": [float(min_x - 2 * GRID), float(min_y - 3 * GRID)],
                    "Size": [float(max_x - min_x + 4 * GRID), float(max_y - min_y + 5 * GRID)],
                    "Label": label,
                    "Color": GROUP_COLOR,
                }
            )
        return out

    def comments(self):
        out = []
        for chapter in sorted(c for c in self.chapter_bounds if c >= 0)[::3]:
            _, min_y, max_x, _ = self.chapter_bounds[chapter]
            out.append(
                {
                    "Pos": [float(snap(max_x + 3 * GRID)), float(min_y)],
                    "Text": f"Stress test note: chapter {chapter + 1:02d} starts here.",
                }
            )
        forks = [nid for nid, n in self.nodes.items() if n["type"] == "fork"]
        for node_id in self.rng.sample(forks, min(4, len(forks))):
            x, y = self.nodes[node_id]["pos"]
            out.append(
                {
                    "Pos": [x + 10 * GRID, y - 2 * GRID],
                    "Text": f"Pinned note on {self.nodes[node_id]['data']['title']}.",
                    "Color": "ffe680ff",
                    "NodeId": node_id,
                }
            )
        return out


def journey_meta(name, rng):
    return {
        "Name": name,
        "Author": "make_stress_journey.py",
        "Description": "Synthetic journey generated for stress-testing the builder. Safe to delete.",
        "Difficulty": "Medium",
        "Tags": [],
        "MapEnabled": True,
        "ShowForkCounts": True,
        "ShowLoopsOnMap": False,
        "MapBackdrops": [],
        "MapFog": False,
        "MapFogReveal": 1,
        "MysteryPreview": False,
        "AutoAdvanceEnabled": False,
        "AutoAdvanceStoryboardSecs": 20,
        "AutoAdvanceForkSecs": 45,
        "Counters": [
            {
                "Name": "stress_meter",
                "Label": "Stress meter",
                "Note": "Synthetic counter.",
                "HasMin": True,
                "Min": 0,
                "HasMax": True,
                "Max": 100,
                "Start": 0,
                "Shown": True,
            },
            {
                "Name": "stress_tokens",
                "Label": "Stress tokens",
                "Note": "Synthetic counter.",
                "HasMin": True,
                "Min": 0,
                "HasMax": False,
                "Max": 0,
                "Start": 1,
                "Shown": True,
            },
            {
                "Name": "stress_hidden",
                "Label": "",
                "Note": "Synthetic hidden counter.",
                "HasMin": False,
                "Min": 0,
                "HasMax": False,
                "Max": 0,
                "Start": 0,
                "Shown": False,
            },
        ],
        "Flags": [{"Name": f, "Label": f.replace("_", " ").title(), "Note": "Synthetic flag."} for f in FLAG_NAMES],
        "ShownCounters": ["stress_meter", "stress_tokens"],
        "AllowFinish": False,
        "FinishNode": "",
        "FinishLabel": "",
        "FinishHoldText": "",
        "Items": [],
        "Characters": [],
        "Settings": [],
        "MiniGames": [],
        "Bgm": [],
        "BgmVolume": DEFAULT_BGM_VOLUME,
        "JourneyId": "j_%032x" % rng.getrandbits(128),
        "CreatedWith": APP_VERSION,
        "MinVersion": MIN_VERSION,
    }


def generate(out_dir, node_total, seed, name, force):
    if node_total < 20:
        sys.exit("--nodes must be at least 20")
    if out_dir.exists():
        existing = out_dir / "journey.json"
        is_ours = False
        if existing.is_file():
            try:
                is_ours = json.loads(existing.read_text(encoding="utf-8")).get("Author") == "make_stress_journey.py"
            except (OSError, ValueError):
                is_ours = False
        if not (force and is_ours):
            sys.exit(f"{out_dir} already exists; pass --force to replace a previously generated stress journey")
        shutil.rmtree(out_dir)
    if out_dir.name != sanitize_folder_name(name):
        print(
            f"warning: folder name '{out_dir.name}' differs from the sanitized journey name "
            f"'{sanitize_folder_name(name)}'; a builder re-save would report a name collision"
        )

    rng = random.Random(seed)
    (out_dir / "content").mkdir(parents=True)
    (out_dir / "media").mkdir()
    funscripts = write_funscripts(rng, out_dir / "content")

    journey = StressJourney(rng, node_total, funscripts)
    nodes = journey.build()

    data = journey_meta(name, rng)
    data["Format"] = GRAPH_FORMAT
    data["Start"] = journey.start
    data["Nodes"] = [{"id": node_id, **node} for node_id, node in nodes.items()]
    data["Comments"] = journey.comments()
    data["Groups"] = journey.groups()
    (out_dir / "journey.json").write_text(json.dumps(data, indent="\t", ensure_ascii=False), encoding="utf-8")
    print(f"wrote {out_dir} ({len(nodes)} nodes, seed {seed})")


# ── Checking ─────────────────────────────────────────────────────────────────


def reachable(nodes, from_id):
    seen = set()
    stack = [from_id]
    while stack:
        node_id = stack.pop()
        if not node_id or node_id in seen or node_id not in nodes:
            continue
        seen.add(node_id)
        stack.extend(edge.get("to", "") for edge in nodes[node_id]["out"])
    return seen


def check(folder):
    """Re-reads a generated journey and asserts the invariants the builder and runtime rely on."""
    problems = []
    data = json.loads((folder / "journey.json").read_text(encoding="utf-8"))

    def problem(message):
        problems.append(message)

    if data.get("Format") != GRAPH_FORMAT:
        problem(f"Format is {data.get('Format')!r}, expected {GRAPH_FORMAT}")
    for key in ("Name", "Start", "Nodes", "Comments", "Groups", "Counters", "Flags", "JourneyId", "MinVersion"):
        if key not in data:
            problem(f"missing journey key {key}")

    nodes = {}
    for raw in data.get("Nodes", []):
        node_id = raw.get("id", "")
        if node_id in nodes:
            problem(f"duplicate node id {node_id}")
        if not NODE_ID_PATTERN.match(node_id):
            problem(f"node id {node_id!r} is not in the builder's n_<16 hex> format")
        for key, kind in (("type", str), ("data", dict), ("out", list), ("pos", list)):
            if not isinstance(raw.get(key), kind):
                problem(f"{node_id}: '{key}' missing or not a {kind.__name__}")
        nodes[node_id] = raw

    start = data.get("Start", "")
    if start not in nodes:
        problem(f"Start {start!r} is not a node")

    # Edges: every target exists; regular nodes have at most one edge; forks have 2-4 named choices.
    edge_count = 0
    for node_id, node in nodes.items():
        out = node["out"]
        for edge in out:
            target = edge.get("to", "")
            if target == "" or target not in nodes:
                problem(f"{node_id}: edge to missing node {target!r}")
            edge_count += 1
        if node["type"] == "fork":
            if not 2 <= len(out) <= 4:
                problem(f"{node_id}: fork has {len(out)} choices")
            for edge in out:
                if not str(edge.get("name", "")).strip():
                    problem(f"{node_id}: fork choice without a name")
        elif len(out) > 1:
            problem(f"{node_id}: {node['type']} has {len(out)} out-edges")

    # DAG (Kahn's algorithm over out-edges; loop_to is data, not an edge).
    indegree = {node_id: 0 for node_id in nodes}
    for node in nodes.values():
        for edge in node["out"]:
            if edge.get("to") in indegree:
                indegree[edge["to"]] += 1
    queue = deque(node_id for node_id, d in indegree.items() if d == 0)
    visited = 0
    while queue:
        node_id = queue.popleft()
        visited += 1
        for edge in nodes[node_id]["out"]:
            target = edge.get("to")
            if target in indegree:
                indegree[target] -= 1
                if indegree[target] == 0:
                    queue.append(target)
    if visited != len(nodes):
        problem(f"graph has a cycle ({len(nodes) - visited} nodes on or behind one)")

    # Reachability: main flow from Start, plus aftercare sequences (which must stay apart from it).
    main = reachable(nodes, start)
    aftercare_entries = {n["aftercare"] for n in nodes.values() if n.get("aftercare")}
    aftercare = set()
    for entry in aftercare_entries:
        if entry not in nodes:
            problem(f"aftercare link to missing node {entry}")
        elif entry in main:
            problem(f"aftercare entry {entry} is played by the main journey")
        aftercare |= reachable(nodes, entry)
    for node_id in aftercare - main:
        for edge in nodes[node_id]["out"]:
            if edge.get("to") in main:
                problem(f"aftercare node {node_id} leads back into the journey")
    for node_id, node in nodes.items():
        if node.get("aftercare") and node["type"] != "round":
            problem(f"{node_id}: aftercare link on a {node['type']}")
    unreachable = set(nodes) - main - aftercare
    if unreachable:
        problem(f"{len(unreachable)} nodes unreachable from Start, e.g. {sorted(unreachable)[:3]}")

    # Loop pairs: each End points at a Start, each Start has exactly one End, and the Start reaches it.
    ends_by_start = Counter()
    for node_id, node in nodes.items():
        if node["type"] != "loop_end":
            continue
        loop_to = node["data"].get("loop_to", "")
        if nodes.get(loop_to, {}).get("type") != "loop_start":
            problem(f"{node_id}: loop_end.loop_to {loop_to!r} is not a loop_start")
            continue
        ends_by_start[loop_to] += 1
        if node_id not in reachable(nodes, loop_to):
            problem(f"{node_id}: its loop_start {loop_to} does not reach it")
        if not node["data"].get("loop_conditions"):
            problem(f"{node_id}: loop_end without exit conditions")
    for node_id, node in nodes.items():
        if node["type"] == "loop_start" and ends_by_start[node_id] != 1:
            problem(f"{node_id}: loop_start paired with {ends_by_start[node_id]} loop_ends")

    # Media: every referenced file exists; every round has a funscript.
    for node_id, node in nodes.items():
        d = node["data"]
        paths = []
        if node["type"] == "round":
            if not d.get("funscript_path"):
                problem(f"{node_id}: round without a funscript")
            paths += [d.get("funscript_path", ""), d.get("video_path", ""), d.get("boss_image", "")]
        elif node["type"] == "storyboard":
            if not d.get("lines"):
                problem(f"{node_id}: storyboard without lines")
            paths += [d.get("image", "")] + [line.get("image", "") for line in d.get("lines", [])]
        for edge in node["out"]:
            paths.append(edge.get("image_path", ""))
        for rel in paths:
            if rel and not (folder / rel).is_file():
                problem(f"{node_id}: missing media file {rel}")

    # State: gates only reference flags/counters something sets; conditional defaults carry no requirement.
    flags_set = set()
    counters_set = set()
    for node in nodes.values():
        sources = [node["data"]] + (node["out"] if node["type"] == "fork" else [])
        for src in sources:
            flags_set.update(src.get("set_flags", []))
            counters_set.update(k for k, v in src.get("set_counters", {}).items() if v > 0)
    declared_counters = {c["Name"] for c in data.get("Counters", [])}
    declared_flags = {f["Name"] for f in data.get("Flags", [])}
    for node_id, node in nodes.items():
        if node["type"] == "fork" and node["data"].get("resolution") == "conditional":
            metric = node["data"].get("cond_metric")
            default = node["out"][node["data"].get("default_path", 0)]
            if default.get("required_flag") or default.get("threshold", 0) > 0:
                problem(f"{node_id}: conditional fork's default choice has a requirement")
            for edge in node["out"]:
                if metric == "flag" and edge.get("required_flag") and edge["required_flag"] not in flags_set:
                    problem(f"{node_id}: gate on flag {edge['required_flag']} that nothing sets")
                if metric == "counter" and edge.get("cond_counter") not in counters_set:
                    problem(f"{node_id}: gate on counter {edge.get('cond_counter')} that nothing raises")
        if node["type"] == "loop_end":
            for cond in node["data"].get("loop_conditions", []):
                if cond.get("kind") == "flag" and cond.get("flag") not in flags_set:
                    problem(f"{node_id}: loop exit on flag {cond.get('flag')} that nothing sets")
    undeclared = (flags_set - declared_flags) | (counters_set - declared_counters)
    if undeclared:
        problem(f"undeclared flags/counters: {sorted(undeclared)}")

    # Layout: every node on the grid, no two nodes on the same spot.
    seen_positions = {}
    for node_id, node in nodes.items():
        pos = node["pos"]
        if len(pos) != 2 or any(float(v) % GRID for v in pos):
            problem(f"{node_id}: pos {pos} is not on the {GRID}px grid")
        key = tuple(pos)
        if key in seen_positions:
            problem(f"{node_id} and {seen_positions[key]} share pos {pos}")
        seen_positions[key] = node_id
    for comment in data.get("Comments", []):
        if comment.get("NodeId") and comment["NodeId"] not in nodes:
            problem(f"comment pinned to missing node {comment['NodeId']}")

    types = Counter(node["type"] for node in nodes.values())
    print(f"{folder}: {len(nodes)} nodes, {edge_count} edges")
    print("  by type: " + ", ".join(f"{t} {n}" for t, n in types.most_common()))
    fork_kinds = Counter(
        (n["data"]["resolution"], n["data"]["cond_metric"]) if n["data"]["resolution"] == "conditional"
        else (n["data"]["resolution"],)
        for n in nodes.values() if n["type"] == "fork"
    )
    print("  forks: " + ", ".join(f"{'/'.join(k)} {v}" for k, v in sorted(fork_kinds.items())))
    choices = Counter(len(n["out"]) for n in nodes.values() if n["type"] == "fork")
    print("  fork choices: " + ", ".join(f"{k}-way {v}" for k, v in sorted(choices.items())))
    print(f"  main flow {len(main)} nodes, aftercare {len(aftercare - main)} nodes")
    print(f"  groups {len(data.get('Groups', []))}, comments {len(data.get('Comments', []))}")
    if problems:
        print(f"FAILED: {len(problems)} problem(s)")
        for message in problems[:50]:
            print("  - " + message)
        return 1
    print("OK")
    return 0


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--out", type=Path, help="journey folder to create (inside the journeys library)")
    parser.add_argument("--nodes", type=int, default=2000, help="total node count (default 2000)")
    parser.add_argument("--seed", type=int, default=2000, help="random seed (default 2000)")
    parser.add_argument("--name", help='journey name (default "STRESS TEST <nodes>")')
    parser.add_argument("--force", action="store_true", help="replace an earlier generated stress journey")
    parser.add_argument("--check", type=Path, metavar="FOLDER", help="validate a generated journey and exit")
    args = parser.parse_args()

    if args.check:
        return check(args.check)
    if not args.out:
        parser.error("--out (or --check) is required")
    name = args.name or f"STRESS TEST {args.nodes}"
    generate(args.out, args.nodes, args.seed, name, args.force)
    return check(args.out)


if __name__ == "__main__":
    sys.exit(main())
