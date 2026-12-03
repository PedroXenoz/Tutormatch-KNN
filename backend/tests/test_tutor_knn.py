from tutor_knn import nearest_tutor_order


def _result(features):
    return {
        "profile": {
            "format": "online",
            "subjects": [{"id": "math"}],
            "styleTags": ["visual"],
            "goalTags": ["exam_prep"],
            "availability": [
                {"day": "tue", "start": "18:00", "end": "20:00"},
            ],
        },
        "_features": features,
    }


def test_nearest_tutor_order_fits_and_returns_distances():
    viewer = {
        "format": "online",
        "subjects": [{"id": "math", "kind": "need"}],
        "styleTags": ["visual"],
        "goalTags": ["exam_prep"],
        "availability": [
            {"day": "tue", "start": "18:00", "end": "20:00"},
        ],
    }
    params = {
        "format": "online",
        "subject_id": "math",
        "style_filter": ["visual"],
        "goal_filter": ["exam_prep"],
        "availability_slots": [
            {"day": "tue", "start": "18:00", "end": "20:00"},
        ],
    }
    results = [
        _result({
            "subject": 0.95,
            "availability": 0.9,
            "budget": 0.9,
            "distance": 0.9,
            "styleGoal": 0.95,
        }),
        _result({
            "subject": 0.1,
            "availability": 0.2,
            "budget": 0.1,
            "distance": 0.2,
            "styleGoal": 0.1,
        }),
    ]

    ranked, feature_count = nearest_tutor_order(results, viewer, params)

    assert [index for index, _distance in ranked] == [0, 1]
    assert ranked[0][1] < ranked[1][1]
    assert feature_count > 5
