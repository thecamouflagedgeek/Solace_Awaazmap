from services import accessibility_service as acc


def edge(**kw):
    base = {"highway": "footway", "length": 20.0}
    base.update(kw)
    return acc.classify_edge(base)


def test_steps_excluded_when_step_free():
    c = edge(highway="steps")
    assert c["stairs"] is True
    assert not acc.is_allowed(c, {"step_free": True})
    assert acc.is_allowed(c, {})  # allowed for users without the constraint


def test_survey_stairs_override():
    assert not acc.is_allowed(edge(survey_stairs_present="True"), {"step_free": True})


def test_wheelchair_width_hard_constraint_and_unknown_width_is_not_excluded():
    req = {"wheelchair_accessible": True}
    assert not acc.is_allowed(edge(survey_width_cm="70"), req)
    assert acc.is_allowed(edge(survey_width_cm="150"), req)
    unknown = edge()
    assert unknown["width_cm"] is None
    assert acc.is_allowed(unknown, req)           # not excluded...
    assert acc.unknown_attributes(unknown, req) > 0  # ...but flagged unknown


def test_unknown_costs_more_than_verified():
    req = {"wheelchair_accessible": True}
    verified = edge(survey_width_cm="150", survey_ramp_slope_percent="2", wheelchair="yes", survey_source="field")
    unknown = edge()
    assert acc.edge_cost(unknown, req) > acc.edge_cost(verified, req)


def test_slope_constraint():
    assert not acc.is_allowed(edge(incline="12%"), {"avoid_steep_slopes": True, "max_slope_percent": 8})
    assert acc.is_allowed(edge(incline="5%"), {"avoid_steep_slopes": True, "max_slope_percent": 8})
    assert acc.parse_incline_percent("up") is None


def test_wheelchair_no_tag_excluded():
    assert not acc.is_allowed(edge(wheelchair="no"), {"wheelchair_accessible": True})
