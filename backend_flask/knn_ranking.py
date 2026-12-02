"""Content-based KNN ranking helpers for offline search evaluation."""

import math


FEATURE_KEYS = ("subject", "availability", "budget", "distance", "styleGoal")
DEFAULT_K = 3


def match_features(match):
    """Return the existing weighted match breakdown as a KNN feature vector."""
    breakdown = match.get("breakdown")
    if not isinstance(breakdown, dict):
        raise ValueError("Match breakdown must be a mapping.")

    features = []
    for key in FEATURE_KEYS:
        try:
            value = float(breakdown[key])
        except (KeyError, TypeError, ValueError) as error:
            raise ValueError(f"Invalid match feature: {key}") from error
        if not math.isfinite(value):
            raise ValueError(f"Invalid match feature: {key}")
        features.append(value)
    return tuple(features)


def _distance(left, right):
    if len(left) != len(right):
        raise ValueError("KNN feature vectors must have the same length.")
    if not left:
        raise ValueError("KNN feature vectors cannot be empty.")
    return math.sqrt(sum((a - b) ** 2 for a, b in zip(left, right)))


def predict_relevance(features, training_examples, k=DEFAULT_K):
    """Estimate relevance from the mean label of the k nearest examples."""
    if not isinstance(k, int) or isinstance(k, bool) or k < 1:
        raise ValueError("k must be a positive integer.")
    if not training_examples:
        return 0.0

    neighbors = []
    for example in training_examples:
        relevant = example["relevant"]
        if not isinstance(relevant, bool):
            raise ValueError("Training relevance labels must be boolean.")
        neighbors.append((
            _distance(features, example["features"]),
            int(relevant),
        ))
    neighbors.sort(key=lambda neighbor: neighbor[0])

    boundary = neighbors[min(k, len(neighbors)) - 1][0]
    labels = [
        label for distance, label in neighbors if distance <= boundary
    ]
    return sum(labels) / len(labels)


def rank_candidates(candidates, training_examples, k=DEFAULT_K):
    """Rank candidates by KNN relevance, preserving input order for ties."""
    scored = [
        (
            predict_relevance(candidate["features"], training_examples, k),
            index,
            candidate,
        )
        for index, candidate in enumerate(candidates)
    ]
    scored.sort(key=lambda item: (-item[0], item[1]))
    return [item[2] for item in scored]


def leave_one_query_out_rankings(queries, k=DEFAULT_K):
    """Rank each query using labeled examples from other queries only."""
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
            k,
        )
    return rankings
