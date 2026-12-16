extends "res://_test_cs.gd"
# costs in bytes per character index; -1 = no cache yet
const GB = 1073741824
var costs = {0: GB, 1: GB, 2: -1, 3: GB, 4: GB / 4, 5: GB, 6: GB, 7: GB}
var budget_gb = 2.5
func _pl_job_cost(index):
	return costs.get(index, -1)
func _pl_setting(key, default):
	if key == "mode": return mode_override
	if key == "count": return 4
	if key == "budget_gb": return budget_gb
	return default
