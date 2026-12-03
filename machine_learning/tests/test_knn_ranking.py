import pytest

from machine_learning.knn_ranking import (
    KNNConfig,
    leave_one_query_out_rankings,
    match_features,
    predict_relevance,
    rank_candidates,
)


def test_match_features_uses_fixed_breakdown_order():
    features = match_features({
        "breakdown": {
            "styleGoal": 0.03,
            "distance": 0.06,
            "budget": 0.075,
            "availability": 0.10,
            "subject": 0.35,
        }
    }, {
        "subject": 0.35,
        "availability": 0.20,
        "budget": 0.15,
        "distance": 0.15,
        "styleGoal": 0.15,
    })

    assert features == (1.0, 0.5, 0.5, 0.4, 0.2)


def test_knn_classifier_ranks_relevant_nearest_candidate_first():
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


def test_distance_weights_give_exact_match_the_vote():
    training = [
        {"features": (0.0,), "relevant": True},
        {"features": (1.0,), "relevant": False},
        {"features": (10.0,), "relevant": False},
    ]

    uniform = predict_relevance((0.0,), training, k=3)
    distance = predict_relevance(
        (0.0,),
        training,
        config=KNNConfig(n_neighbors=3, weights="distance"),
    )

    assert uniform == pytest.approx(1 / 3)
    assert distance == pytest.approx(1.0)


@pytest.mark.parametrize(
    ("label", "expected"),
    [(False, 0.0), (True, 1.0)],
)
def test_single_class_training_data_returns_its_relevance(label, expected):
    training = [{"features": (0.0,), "relevant": label}]

    assert predict_relevance((0.0,), training) == expected


def test_knn_clamps_neighbor_count_to_available_training_examples():
    training = [
        {"features": (0.0,), "relevant": True},
        {"features": (1.0,), "relevant": False},
    ]

    assert predict_relevance((0.0,), training, k=10) == pytest.approx(0.5)


def test_candidate_order_is_stable_when_predictions_tie():
    candidates = [
        {"user_id": 2, "features": (0.0,)},
        {"user_id": 1, "features": (0.0,)},
    ]
    training = [{"features": (0.0,), "relevant": True}]

    ranked = rank_candidates(candidates, training)

    assert [candidate["user_id"] for candidate in ranked] == [2, 1]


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


def test_knn_rejects_non_positive_neighbor_count():
    with pytest.raises(ValueError, match="n_neighbors must be a positive integer"):
        KNNConfig(n_neighbors=0)


def test_knn_rejects_unsupported_vote_weights():
    with pytest.raises(ValueError, match="weights must be"):
        KNNConfig(weights="distance_weighted")


def test_knn_rejects_mismatched_feature_dimensions():
    training = [{"features": (0.0, 1.0), "relevant": True}]

    with pytest.raises(ValueError, match="same length"):
        predict_relevance((0.0,), training)


def test_knn_rejects_non_finite_features():
    with pytest.raises(ValueError, match="finite values"):
        predict_relevance((float("nan"),), [])


def test_match_features_rejects_missing_breakdown_feature():
    with pytest.raises(ValueError, match="Invalid match feature: subject"):
        match_features(
            {"breakdown": {}},
            {
                "subject": 0.35,
                "availability": 0.20,
                "budget": 0.15,
                "distance": 0.15,
                "styleGoal": 0.15,
            },
        )


def test_match_features_rejects_non_positive_match_weights():
    with pytest.raises(ValueError, match="Invalid match weight: subject"):
        match_features(
            {"breakdown": {"subject": 0.35}},
            {"subject": 0},
        )
