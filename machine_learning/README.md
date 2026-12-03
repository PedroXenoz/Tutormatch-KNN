# TutorMatch machine learning

This package contains the offline KNN ranking implementation and evaluation
harness. The live Flask API currently uses its weighted search ranking; this
package supports offline comparison and experimentation.

## Tests

Run from the repository root:

```powershell
.\backend\.venv\Scripts\python.exe -m pytest machine_learning\tests
```

## Evaluation

Install the Flask API requirements and configure the backend environment
first. The evaluator reads from PostgreSQL and does not modify user data:

```powershell
.\backend\.venv\Scripts\python.exe -m pip install -r backend\requirements.txt
.\backend\.venv\Scripts\python.exe -m machine_learning.evaluation --help
.\backend\.venv\Scripts\python.exe -m machine_learning.evaluation
```

Hand-labeled queries are in `mock\evaluation_labels.json`. Results are
written only when an output file is explicitly requested.
