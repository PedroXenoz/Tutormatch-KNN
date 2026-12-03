"""KNN ranking for real tutor profiles loaded by the Flask search API."""

from collections.abc import Mapping, Sequence
from typing import Any

import numpy as np
from sklearn.feature_extraction import DictVectorizer
from sklearn.neighbors import NearestNeighbors
from sklearn.preprocessing import StandardScaler

NUMERIC_FEATURE_KEYS = (
    "subject",
    "availability",
    "budget",
    "distance",
    "styleGoal",
)


def nearest_tutor_order(results, viewer, params):
    """Return candidate indexes and Euclidean distances from student needs."""
    if not results:
        return [], 0

    query_categories = _preference_categories(viewer, params)
    active_categories = {
        key for key, values in query_categories.items() if values
    }
    candidate_categories = [
        {
            key: values
            for key, values in _profile_categories(result["profile"]).items()
            if key in active_categories
        }
        for result in results
    ]
    query_categories = {
        key: values
        for key, values in query_categories.items()
        if key in active_categories
    }
    vectorizer = DictVectorizer(sparse=False, dtype=float)
    vectorizer.fit([*candidate_categories, query_categories])
    candidate_categorical = vectorizer.transform(candidate_categories)
    query_categorical = vectorizer.transform([query_categories])

    candidate_numeric = np.asarray(
        [
            [
                _feature_value(result["_features"], key)
                for key in NUMERIC_FEATURE_KEYS
            ]
            for result in results
        ],
        dtype=float,
    )
    if not np.isfinite(candidate_numeric).all():
        raise ValueError("Tutor match features must be finite numbers.")

    scaler = StandardScaler()
    candidate_normalized = scaler.fit_transform(candidate_numeric)
    ideal_match = np.ones((1, len(NUMERIC_FEATURE_KEYS)), dtype=float)
    query_normalized = scaler.transform(ideal_match)
    candidate_matrix = np.hstack(
        (candidate_categorical, candidate_normalized),
    )
    query_matrix = np.hstack((query_categorical, query_normalized))

    knn = NearestNeighbors(
        n_neighbors=len(results),
        metric="euclidean",
        algorithm="brute",
    )
    knn.fit(candidate_matrix)
    distances, indexes = knn.kneighbors(query_matrix)
    ranked = [
        (int(index), float(distance))
        for index, distance in zip(indexes[0], distances[0])
    ]
    return ranked, int(candidate_matrix.shape[1])


def _profile_categories(profile: Mapping[str, Any]) -> dict[str, Any]:
    return {
        "format": _format_tokens(profile.get("format")),
        "subjects": _subject_tokens(profile.get("subjects")),
        "styleTags": _tokens(profile.get("styleTags")),
        "goalTags": _tokens(profile.get("goalTags")),
        "availability": _availability_tokens(profile.get("availability")),
    }


def _preference_categories(
    viewer: Mapping[str, Any],
    params: Mapping[str, Any],
) -> dict[str, Any]:
    subject_id = params.get("subject_id")
    if subject_id:
        subjects = [str(subject_id)]
    else:
        subjects = [
            str(subject["id"])
            for subject in viewer.get("subjects", [])
            if isinstance(subject, Mapping)
            and subject.get("id") is not None
            and subject.get("kind") in (None, "need")
        ]

    formats = params.get("format") or viewer.get("format")
    style_tags = params.get("style_filter") or viewer.get("styleTags")
    goal_tags = params.get("goal_filter") or viewer.get("goalTags")
    availability = (
        params.get("availability_slots")
        or viewer.get("availability")
    )
    return {
        "format": _format_tokens(formats),
        "subjects": sorted(set(subjects)),
        "styleTags": _tokens(style_tags),
        "goalTags": _tokens(goal_tags),
        "availability": _availability_tokens(availability),
    }


def _format_tokens(value: Any) -> list[str]:
    if value is None:
        return []
    values = _tokens(value)
    expanded = set()
    for item in values:
        if item == "both":
            expanded.update(("online", "in_person"))
        elif item in ("online", "in_person"):
            expanded.add(item)
    return sorted(expanded)


def _subject_tokens(values: Any) -> list[str]:
    if not isinstance(values, Sequence) or isinstance(values, (str, bytes)):
        return []
    return sorted({
        str(subject["id"])
        for subject in values
        if isinstance(subject, Mapping) and subject.get("id") is not None
    })


def _availability_tokens(values: Any) -> list[str]:
    if not isinstance(values, Sequence) or isinstance(values, (str, bytes)):
        return []
    tokens = set()
    for slot in values:
        if not isinstance(slot, Mapping):
            continue
        day = slot.get("day")
        start = slot.get("start")
        end = slot.get("end")
        if day and start and end:
            tokens.add(f"{day}:{start}-{end}")
    return sorted(tokens)


def _tokens(values: Any) -> list[str]:
    if values is None:
        items = []
    elif isinstance(values, str):
        items = [values]
    elif isinstance(values, Sequence):
        items = values
    else:
        items = [values]
    return sorted({
        str(item).strip().lower()
        for item in items
        if item is not None and str(item).strip()
    })


def _feature_value(features: Mapping[str, Any], key: str) -> float:
    try:
        return float(features[key])
    except (KeyError, TypeError, ValueError) as error:
        raise ValueError(f"Invalid tutor match feature: {key}") from error
