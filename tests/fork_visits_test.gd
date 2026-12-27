extends GdUnitTestSuite

# The visits a journey's record keeps for each fork (ScoreboardService.count_fork_visit): what a Random fork
# with PLAYER CHOOSES AFTER goes by. A visit is a RUN that reached the fork, so the same run coming back to it
# (a loop, a resume from a save) adds nothing.

const JOURNEY: String = "_fork_visits_test_journey"
const FORK: String = "fork_a"
const OTHER_FORK: String = "fork_b"


func before_test() -> void:
	ScoreboardService.clear(JOURNEY)


func after_test() -> void:
	ScoreboardService.clear(JOURNEY)


func test_a_fork_no_run_reached_has_no_visits() -> void:
	assert_int(ScoreboardService.fork_visits_before(JOURNEY, FORK, "run 1")).is_equal(0)


func test_the_run_at_the_fork_is_not_one_of_its_earlier_visits() -> void:
	assert_bool(ScoreboardService.count_fork_visit(JOURNEY, FORK, "run 1")).is_true()
	assert_int(ScoreboardService.fork_visits_before(JOURNEY, FORK, "run 1")).is_equal(0)
	# The next run finds it there.
	assert_int(ScoreboardService.fork_visits_before(JOURNEY, FORK, "run 2")).is_equal(1)


func test_a_run_counts_once_however_often_it_reaches_the_fork() -> void:
	assert_bool(ScoreboardService.count_fork_visit(JOURNEY, FORK, "run 1")).is_true()
	assert_bool(ScoreboardService.count_fork_visit(JOURNEY, FORK, "run 1")).is_false()
	assert_bool(ScoreboardService.count_fork_visit(JOURNEY, FORK, "run 1")).is_false()
	assert_int(ScoreboardService.fork_visits_before(JOURNEY, FORK, "run 2")).is_equal(1)


func test_each_run_adds_a_visit() -> void:
	for run: int in 3:
		ScoreboardService.count_fork_visit(JOURNEY, FORK, "run %d" % run)
	assert_int(ScoreboardService.fork_visits_before(JOURNEY, FORK, "a later run")).is_equal(3)
	# The last of the three is at the fork: two came before it.
	assert_int(ScoreboardService.fork_visits_before(JOURNEY, FORK, "run 2")).is_equal(2)


func test_forks_are_counted_apart() -> void:
	ScoreboardService.count_fork_visit(JOURNEY, FORK, "run 1")
	ScoreboardService.count_fork_visit(JOURNEY, FORK, "run 2")
	ScoreboardService.count_fork_visit(JOURNEY, OTHER_FORK, "run 2")
	assert_int(ScoreboardService.fork_visits_before(JOURNEY, FORK, "run 3")).is_equal(2)
	assert_int(ScoreboardService.fork_visits_before(JOURNEY, OTHER_FORK, "run 3")).is_equal(1)


func test_nothing_is_counted_without_a_journey_or_a_fork() -> void:
	assert_bool(ScoreboardService.count_fork_visit("", FORK, "run 1")).is_false()
	assert_bool(ScoreboardService.count_fork_visit(JOURNEY, "", "run 1")).is_false()
	assert_int(ScoreboardService.fork_visits_before("", FORK, "run 1")).is_equal(0)


# The visits share the journey's record with its runs and its discovered nodes: none may write over another.
func test_visits_runs_and_discoveries_keep_each_other() -> void:
	ScoreboardService.count_fork_visit(JOURNEY, FORK, "run 1")
	ScoreboardService.merge_discovered(JOURNEY, ["node_a", FORK])
	ScoreboardService.add_run(
		JOURNEY, {"score": 120, "completed": true, "rounds_done": 3, "rounds_total": 3}
	)
	ScoreboardService.count_fork_visit(JOURNEY, FORK, "run 2")

	assert_int(ScoreboardService.fork_visits_before(JOURNEY, FORK, "run 3")).is_equal(2)
	assert_int(ScoreboardService.read_runs(JOURNEY).size()).is_equal(1)
	assert_array(ScoreboardService.read_discovered(JOURNEY)).contains(["node_a", FORK])


func test_clearing_the_run_history_sets_every_fork_back_to_rolling() -> void:
	ScoreboardService.count_fork_visit(JOURNEY, FORK, "run 1")
	ScoreboardService.count_fork_visit(JOURNEY, FORK, "run 2")
	var fork: Dictionary = {"resolution": "random", "choice_after_visits": 1}
	var visits: int = ScoreboardService.fork_visits_before(JOURNEY, FORK, "run 3")
	assert_bool(ForkResolver.player_may_choose(fork, visits)).is_true()

	ScoreboardService.clear(JOURNEY)

	visits = ScoreboardService.fork_visits_before(JOURNEY, FORK, "run 3")
	assert_int(visits).is_equal(0)
	assert_bool(ForkResolver.player_may_choose(fork, visits)).is_false()


func test_each_new_run_id_is_its_own() -> void:
	var ids: Dictionary = {}
	for attempt: int in 50:
		ids[ScoreboardService.new_run_id()] = true
	assert_int(ids.size()).is_equal(50)
