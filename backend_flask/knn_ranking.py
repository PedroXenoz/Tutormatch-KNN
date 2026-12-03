"""Scikit-learn KNN helpers for offline search relevance evaluation."""

import math
from collections.abc import Mapping, Sequence
from dataclasses import dataclass
from typing import Any

from sklearn.neighbors import KNeighborsClassifier

FEATURE_KEYS = ("subject", "availability", "budget", "distance", "styleGoal")
DEFAULT_K = 3
_WEIGHTS = ("uniform", "distance")
_ALGORITHMS = ("auto", "ball_tree", "kd_tree", "brute")


@dataclass(frozen=True)
class KNNConfig:
    n_neighbors: int = DEFAULT_K
    weights: str = "uniform"
    algorithm: str = "auto"
    leaf_size: int = 30
    metric: str = "minkowski"
    p: float = 2
    n_jobs: int | None = None

    def __post_init__(self):
        if (
            not isinstance(self.n_neighbors, int)
            or isinstance(self.n_neighbors, bool)
            or self.n_neighbors < 1
        ):
            raise ValueError("n_neighbors must be a positive integer.")
        if self.weights not in _WEIGHTS:
            raise ValueError("weights must be 'uniform' or 'distance'.")
        if self.algorithm not in _ALGORITHMS:
            raise ValueError(
                "algorithm must be 'auto', 'ball_tree', 'kd_tree', or 'brute'."
            )
        if (
            not isinstance(self.leaf_size, int)
            or isinstance(self.leaf_size, bool)
            or self.leaf_size < 1
        ):
            raise ValueError("leaf_size must be a positive integer.")
        if not isinstance(self.metric, str) or not self.metric:
            raise ValueError("metric must be a non-empty metric name.")
        if (
            not isinstance(self.p, (int, float))
            or isinstance(self.p, bool)
            or not math.isfinite(self.p)
            or self.p <= 0
        ):
            raise ValueError("p must be a positive finite number.")
        if self.n_jobs is not None and (
            not isinstance(self.n_jobs, int)
            or isinstance(self.n_jobs, bool)
            or self.n_jobs == 0
        ):
            raise ValueError("n_jobs must be a non-zero integer or None.")


def match_features(
    match: Mapping[str, Any],
    feature_weights: Mapping[str, Any],
) -> tuple[float, ...]:
    """Reconstruct unweighted per-signal scores from the weighted breakdown."""
    breakdown = match.get("breakdown")
    if not isinstance(breakdown, Mapping):
        raise ValueError("Match breakdown must be a mapping.")

    features = []
    for key in FEATURE_KEYS:
        contribution = _feature_value(breakdown, key)
        weight = _feature_value(feature_weights, key)
        if weight <= 0:
            raise ValueError(f"Invalid match weight: {key}")
        features.append(contribution / weight)
    return _feature_vector(features)


def predict_relevance(
    features: Sequence[float],
    training_examples: Sequence[Mapping[str, Any]],
    k: int = DEFAULT_K,
    *,
    config: KNNConfig | None = None,
) -> float:
    """Predict the positive-class probability for one candidate."""
    settings = config or KNNConfig(n_neighbors=k)
    return _predict_relevance_batch([features], training_examples, settings)[0]


def rank_candidates(
    candidates: Sequence[Mapping[str, Any]],
    training_examples: Sequence[Mapping[str, Any]],
    k: int = DEFAULT_K,
    *,
    config: KNNConfig | None = None,
) -> list[Mapping[str, Any]]:
    """Rank candidates by KNN relevance, preserving order for score ties."""
    settings = config or KNNConfig(n_neighbors=k)
    features = [_feature_vector(candidate["features"]) for candidate in candidates]
    scores = _predict_relevance_batch(features, training_examples, settings)
    ranked = sorted(
        zip(scores, candidates),
        key=lambda item: -item[0],
    )
    return [item[1] for item in ranked]


def leave_one_query_out_rankings(
    queries: Sequence[Mapping[str, Any]],
    k: int = DEFAULT_K,
    *,
    config: KNNConfig | None = None,
) -> dict[str, list[Mapping[str, Any]]]:
    """Rank each query using labeled examples from other queries only."""
    settings = config or KNNConfig(n_neighbors=k)
    query_ids = [query["id"] for query in queries]
    if len(query_ids) != len(set(query_ids)):
        raise ValueError("Query IDs must be unique for cross-validation.")

    rankings = {}
    for index, query in enumerate(queries):
        training_examples = [
            example
            for other_index, other_query in enumerate(queries)
            if other_index != index
            for example in other_query["candidates"]
        ]
        rankings[query["id"]] = rank_candidates(
            query["candidates"],
            training_examples,
            config=settings,
        )
    return rankings


def _predict_relevance_batch(
    features: Sequence[Sequence[float]],
    training_examples: Sequence[Mapping[str, Any]],
    config: KNNConfig,
) -> list[float]:
    query_features = [_feature_vector(vector) for vector in features]
    if not query_features:
        return []
    if not training_examples:
        return [0.0] * len(query_features)

    training_features = [
        _feature_vector(example["features"]) for example in training_examples
    ]
    feature_count = len(training_features[0])
    if any(len(vector) != feature_count for vector in training_features):
        raise ValueError("KNN feature vectors must have the same length.")
    if any(len(vector) != feature_count for vector in query_features):
        raise ValueError("KNN feature vectors must have the same length.")

    labels = [example["relevant"] for example in training_examples]
    if any(not isinstance(label, bool) for label in labels):
        raise ValueError("Training relevance labels must be boolean.")

    model = KNeighborsClassifier(
        n_neighbors=min(config.n_neighbors, len(training_examples)),
        weights=config.weights,
        algorithm=config.algorithm,
        leaf_size=config.leaf_size,
        metric=config.metric,
        p=config.p,
        n_jobs=config.n_jobs,
    )
    model.fit(training_features, labels)
    positive_class = next(
        (
            index
            for index, label in enumerate(model.classes_)
            if bool(label)
        ),
        None,
    )
    if positive_class is None:
        return [0.0] * len(query_features)
    probabilities = model.predict_proba(query_features)
    return [float(row[positive_class]) for row in probabilities]


def _feature_vector(values: Sequence[float]) -> tuple[float, ...]:
    if isinstance(values, (str, bytes)):
        raise ValueError("KNN feature vectors must be numeric sequences.")
    try:
        vector = tuple(float(value) for value in values)
    except (TypeError, ValueError) as error:
        raise ValueError("KNN feature vectors must contain numbers.") from error
    if not vector or any(not math.isfinite(value) for value in vector):
        raise ValueError("KNN feature vectors must contain finite values.")
    return vector


def _feature_value(breakdown: Mapping[str, Any], key: str) -> float:
    try:
        value = float(breakdown[key])
    except (KeyError, TypeError, ValueError) as error:
        raise ValueError(f"Invalid match feature: {key}") from error
    if not math.isfinite(value):
        raise ValueError(f"Invalid match feature: {key}")
    return value
