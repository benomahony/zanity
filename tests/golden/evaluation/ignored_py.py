def test_report_is_dropped(cases, run_case):
    from pydantic_evals import Dataset

    dataset = Dataset(name="arithmetic", cases=cases)
    dataset.evaluate_sync(run_case)


async def test_awaited_report_is_dropped(cases, run_case):
    from pydantic_evals import Dataset

    dataset = Dataset(name="arithmetic", cases=cases)
    await dataset.evaluate(run_case)


def test_report_assertion(cases, run_case):
    from pydantic_evals import Dataset

    dataset = Dataset(name="arithmetic", cases=cases)
    report = dataset.evaluate_sync(run_case)
    assert all(all(assertion.value for assertion in case.assertions.values()) for case in report.cases)


def pass_report_to_gate(cases, run_case, gate_report):
    from pydantic_evals import Dataset

    dataset = Dataset(name="arithmetic", cases=cases)
    gate_report(dataset.evaluate_sync(run_case))


def return_report(cases, run_case):
    from pydantic_evals import Dataset

    dataset = Dataset(name="arithmetic", cases=cases)
    return dataset.evaluate_sync(run_case)


def run_similar_method(cases, run_case):
    from another_evaluation_tool import Dataset

    dataset = Dataset(name="arithmetic", cases=cases)
    dataset.evaluate_sync(run_case)


def run_rebound_dataset(cases, run_case, different_dataset):
    from pydantic_evals import Dataset

    dataset = Dataset(name="arithmetic", cases=cases)
    dataset = different_dataset
    dataset.evaluate_sync(run_case)


def run_ambiguous_import(cases, run_case):
    from pydantic_evals import Dataset, Case as Dataset

    dataset = Dataset(name="arithmetic", cases=cases)
    dataset.evaluate_sync(run_case)
