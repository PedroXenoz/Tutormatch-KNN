import pytest

from knn_ranking import (
    leave_one_query_out_rankings,
    match_features,
    predict_relevance,
    rank_candidates,
)


def test_match_features_uses_fixed_breakdown_order():
    features = match_features({
        "breakdown": {
            "styleGoal": 0.03,
            "distance": 0.15,
            "budget": 0.10,
            "availability": 0.20,
            "subject": 0.35,
        }
    })

    assert features == (0.35, 0.20, 0.10, 0.15, 0.03)


def test_knn_ranks_the_nearest_relevant_candidate_first():
    candidates = [
        {"user_id": 2, "features": (1.0, 1.0)},
        {"user_id": 1, "features": (0.0, 0.0)},
    ]
    training = [
        {"features": (0.0, 0.0), "relevant": True},
        {"features": (1.0, 1.0), "relevant": False},
    ]

    ranked = rank_candidates(candidates, training, k=1)

    assert [candidate["user_id"] for candidate in ranked] == [1, 2]


def test_knn_includes_all_examples_tied_at_neighbor_boundary():
    training = [
        {"features": (1.0, 0.0), "relevant": True},
        {"features": (-1.0, 0.0), "relevant": False},
        {"features": (5.0, 0.0), "relevant": True},
    ]

    assert predict_relevance((0.0, 0.0), training, k=1) == 0.5


def test_leave_one_query_out_excludes_each_queries_labels():
    queries = [
        {
            "id": "first",
            "candidates": [
                {"user_id": 1, "features": (0.0,), "relevant": True},
                {"user_id": 2, "features": (10.0,), "relevant": False},
            ],
        },
        {
            "id": "second",
            "candidates": [
                {"user_id": 3, "features": (0.0,), "relevant": False},
                {"user_id": 4, "features": (10.0,), "relevant": True},
            ],
        },
    ]

    rankings = leave_one_query_out_rankings(queries, k=1)

    assert [item["user_id"] for item in rankings["first"]] == [2, 1]
    assert [item["user_id"] for item in rankings["second"]] == [3, 4]


def test_knn_rejects_non_positive_k():
    with pytest.raises(ValueError, match="positive integer"):
        predict_relevance((0.0,), [], k=0)


def test_match_features_rejects_missing_breakdown_feature():
    with pytest.raises(ValueError, match="Invalid match feature: subject"):
        match_features({"breakdown": {}})
