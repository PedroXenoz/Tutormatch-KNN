# TutorMatch A.I. — Evaluation

> Migration note: This is the preserved evaluation write-up from the original
> system. The Flask evaluator now reads PostgreSQL through `db.py`. Phase 3
> temporarily loaded the fictional fixture into `tutormatch_test`, confirmed
> the aggregate ranking metrics match the Dart regression, and removed the
> temporary demo rows. Phase 6 still performs the final `seed_demo.py --reset`.

**Phase:** 4 — Trust, safety, and evaluation  
**Last updated:** 2026-11-10

## 1. Purpose

This document explains how TutorMatch A.I. evaluates its search ranking for the capstone defense. The goal is not to claim a production-scale benchmark. The goal is a reproducible, honest comparison between the current weighted ranker and simple baselines on a small hand-labelled demo set, plus live product-interaction metrics.

## 2. Research question

> Does the current weighted TutorMatch ranker place relevant tutors or students above simple subject-only, popularity, and random baselines?

The current ranker combines subject/level fit, availability overlap, budget/rate fit, distance, style/goal overlap, and profile completeness. The baselines isolate one signal at a time.

## 3. Relevance labels

Labels live in
[`machine_learning/mock/evaluation_labels.json`](../../machine_learning/mock/evaluation_labels.json).

Each query defines:

- `id`: stable query name.
- `viewer`: the demo account performing the search.
- `role`: `student` or `tutor`.
- `subjectId`: the subject intent used by the ranker and the subject-only baseline.
- `level`: the requested level.
- `format`: optional format filter.
- `maxRateCentavos` for student viewers or `minBudgetCentavos` for tutor viewers.
- `maxDistanceMeters`: optional distance filter.
- `relevant`: demo accounts that a human labelled relevant.
- `note`: the reasoning behind the label.

Relevance is binary at the candidate level. A candidate is relevant when the demo profile can genuinely help with the requested subject at the requested level. The labels were written from the seeded demo profiles, not from the ranker’s output, to avoid circular labelling.

### Candidate pool

The evaluation calls the real ranker with `soft_subject=True`. This keeps the requested subject in the score but does **not** use it as a hard pre-filter. All models therefore rank the same compatible demo candidate pool, which makes the comparison fair. The API and web UI always use the normal hard subject filter; `soft_subject` is an offline evaluation aid only.

Only accounts with `@example.test` emails are included in the evaluation pool. Real accounts are never used as evaluation candidates or printed in the report.

## 4. Models compared

| Model | Ranking signal |
|---|---|
| `current_weighted` | The production weighted ranker: subject/level, availability, budget/rate, distance, style/goal, and completeness |
| `subject_only` | Matching subject and level, then verification and name |
| `popularity` | Number of requests involving the candidate, then profile completeness |
| `random` | Uniform shuffle with a fixed seed (`42`) for reproducibility |
| `knn_content_based` | Scikit-learn `KNeighborsClassifier` relevance prediction using five unweighted match-component features |

All models use the same candidate pools and relevance labels. KNN uses
leave-one-query-out evaluation: each query is ranked using labeled
query/candidate examples from the other queries, never its own labels. The
classifier predicts the probability of the positive (relevant) class. Its
default configuration is `k = 3`, uniform voting, and Euclidean distance
(Minkowski `p = 2`). Scikit-learn's configured neighbor count and vote
weighting are used; candidate ties preserve their original weighted-ranker
order.

The evaluator supports the main `KNeighborsClassifier` options:
`--knn-k`, `--knn-weights`, `--knn-algorithm`, `--knn-leaf-size`,
`--knn-metric`, `--knn-p`, and `--knn-jobs`. For example:

```powershell
py -m machine_learning.evaluation --knn-k 5 --knn-weights distance --knn-metric manhattan
```

The evaluator reconstructs the five raw 0–1 component scores from the
current ranker's weighted breakdown using `MATCH_WEIGHTS`, so the ranking
weights are not applied a second time inside the distance calculation. Since
the API breakdown rounds contributions to four decimal places, reconstructed
scores are approximate. These are still the current ranker's match
components, not independently engineered raw profile signals. KNN does not
yet learn feature weights or introduce new profile signals.

The `KNeighborsClassifier` result is an offline experiment only. Production
student-to-tutor search now uses the separate, unsupervised
`NearestNeighbors` algorithm on eligible PostgreSQL tutor profiles. It needs
no feedback labels. The existing weighted match score, band, and reasons are
still displayed as indicators, while nearest-neighbor distance controls the
default tutor result order.

The API response exposes the algorithm, number of fitted tutors, feature
count, and each result's Euclidean `knnDistance` so an execution can be
demonstrated and inspected.

## 4.1 Collecting real labels

Authenticated searches record one impression for each result shown. The
`search_impressions` table stores viewer/candidate IDs, role, displayed rank,
the ranker version, the match score, and the five raw match-component values.
It does not store the search text or private profile fields. A viewer can mark
an impression as **Good match** or **Not a match**; the latest explicit vote is
the label used for future training. Ignored, declined, or expired requests are
not treated as negative labels.

The schema is introduced by
[`004_search_match_labels.sql`](../../database/migrations/004_search_match_labels.sql).
Apply that migration to the target database before running the updated API.
The API and Flutter interface capture labels for future evaluation. The
production `NearestNeighbors` ranker does not depend on these votes.

## 5. Metrics

- **Precision@1** — fraction of queries where the first result is relevant.
- **Precision@3** — relevant results in the top three divided by three.
- **Precision@5** — relevant results in the top five divided by five.
- **MRR** — mean reciprocal rank of the first relevant result.

Because the demo pool is small, precision@3 and precision@5 use a fixed denominator. A query with one candidate can therefore score only `1/3` at P@3 and `1/5` at P@5 even when the single result is relevant. P@1 and MRR are the most informative metrics for this pilot dataset.

## 6. Current results

The table below is a historical snapshot from 2026-11-10, before the KNN
baseline was added. Fresh runs include `knn_content_based`; compare it with
the other models from the same run rather than with this frozen snapshot.

Run:

```powershell
py -m machine_learning.evaluation
```

Latest run on 2026-11-10:

```text
Per-query precision@1
query                     | pool | relevant | current | subject | popular | random
--------------------------+------+----------+---------+---------+---------+-------
student_calculus          | 1    | 1        | 1.0     | 1.0     | 1.0     | 1.0
student_physics           | 2    | 1        | 1.0     | 1.0     | 0.0     | 0.0
student_programming       | 2    | 1        | 1.0     | 1.0     | 0.0     | 0.0
student_math_senior_high  | 3    | 2        | 1.0     | 1.0     | 1.0     | 1.0
student_english           | 1    | 1        | 1.0     | 1.0     | 1.0     | 1.0
tutor_calculus            | 1    | 1        | 1.0     | 1.0     | 1.0     | 1.0
tutor_programming         | 2    | 1        | 1.0     | 1.0     | 1.0     | 0.0
tutor_chemistry           | 2    | 1        | 1.0     | 1.0     | 1.0     | 0.0
tutor_english_high_school | 2    | 1        | 1.0     | 1.0     | 0.0     | 0.0

Aggregate ranking quality
model            | P@1    | P@3    | P@5    | MRR
-----------------+--------+--------+--------+-------
current_weighted | 1.0    | 0.3703 | 0.2222 | 1.0
subject_only     | 1.0    | 0.3703 | 0.2222 | 1.0
popularity       | 0.6667 | 0.3703 | 0.2222 | 0.8333
random           | 0.4444 | 0.3703 | 0.2222 | 0.7222
```

### Interpretation

- The current weighted ranker places a relevant result first on every label.
- The subject-only baseline also places a relevant result first on every label, which is expected: the labels are subject-driven and the candidate pools are small.
- Popularity and random baselines fail on several two-candidate queries, so their P@1 and MRR are lower.
- P@3 and P@5 are identical across models because every relevant candidate already appears in the top three. With four demo profiles per role, most pools contain only one to three compatible candidates.
- These results are a sanity check, not evidence of superiority over a large-scale search system. The strongest defensible claim is that the current ranker preserves subject relevance while adding the other product signals.

### Scikit-learn KNN run (2026-12-02)

The default leave-one-query-out classifier (`k = 3`, uniform weights,
Minkowski `p = 2`) scored P@1 `1.0`, P@3 `0.3703`, P@5 `0.2222`, and MRR
`1.0` on the current nine-query demo set. A second run with `k = 5`, distance
weights, Manhattan distance, and brute-force neighbor search produced the
same aggregate metrics. The current weighted ranker scored the same, so KNN
has not improved ranking quality on this small set. Treat these runs as
pipeline checks, not evidence to replace the production ranker.

## 7. Live interaction metrics

The same script prints live MySQL metrics:

- Request counts by status and acceptance rate.
- Session counts by status and completion rate.
- Message count.
- Report count by status.
- Analytics events in the database.

The evaluator intentionally does not seed fake interactions. Run the demo flow first (send requests, accept some, chat, propose sessions, complete sessions) and then rerun `py -m machine_learning.evaluation` to populate these numbers. After the Phase 4 regression cleanup, the transactional demo data is removed again, so a fresh run may show zeros. This is expected and keeps the demo database free of stale test conversations.

## 8. Reproducing the evaluation

1. Start MySQL and Flask.
2. Ensure the demo accounts exist:
   - `ana@example.test`
   - `maria@example.test`
   - `johnpaul@example.test`
   - `angelica@example.test`
   - `kevin@example.test`
   - `mark@example.test`
   - `shaira@example.test`
   - `reymart@example.test`
3. Run `py -m machine_learning.evaluation`.
4. Optionally write a machine-readable report:

```powershell
py -m machine_learning.evaluation --json machine_learning/mock/evaluation_results.json
```

Do not commit generated result files unless the defense requires a frozen snapshot. The script is read-only by default.

## 9. Threats to validity

- **Small label set.** Nine queries and eight demo profiles are enough for a capstone sanity check, not for statistical significance.
- **Small candidate pools.** Most pools contain one or two compatible candidates, so P@3 and P@5 saturate or use fixed denominators.
- **Single labeller.** Labels reflect one student’s judgment. A second labeller and Cohen’s kappa would strengthen the study.
- **Demo profiles only.** The pilot uses fictional `@example.test` profiles, not real Cabadbaran users.
- **Limited real labels.** Search impressions and explicit feedback now provide a path to live labels, but the dataset will remain small until users complete searches and submit votes.
- **Popularity is sparse.** With no request history, the popularity baseline falls back to profile completeness, which is a weak proxy.

## 10. Privacy and ethics

- Evaluation only uses demo accounts with `@example.test` emails.
- Real accounts are excluded from the candidate pool.
- The script prints aggregate metrics and query IDs, not emails.
- Analytics payloads are sanitized server-side and never store emails, passwords, message bodies, or exact locations.
- Reports and blocks are private to their owner and server-side moderation code.
- No human subjects were recruited for this pilot; all profiles are fictional.

## 11. Future work

- Expand to 20–30 labelled queries and a larger tutor pool.
- Add a second independent labeller and report inter-rater agreement.
- Add nDCG with graded relevance (for example, `2 = strong fit`, `1 = acceptable`, `0 = not relevant`).
- Compare against a collaborative-filtering or learning-to-rank baseline once enough interaction data exists.
- Track search-to-request and request-to-session completion funnels over time.
