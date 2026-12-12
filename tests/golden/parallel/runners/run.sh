pytest -n 0 tests
uv run pytest --numprocesses=1 tests
npx jest --runInBand
npx jest --maxWorkers 1
vitest run --no-file-parallelism
npx playwright test --workers=1
cargo test -- --test-threads=1
go test -parallel 1 ./...
pytest tests/unit && pytest tests/integration
jest --maxWorkers=12
pytest -n auto tests
vitest run --fileParallelism=true
playwright test --workers=10
cargo test -- --test-threads=16
go test -parallel 8 ./...
pytest tests/unit & pytest tests/integration & wait
echo 'jest --runInBand'
pytest tests # --numprocesses=1
jest --maxWorkers=1%
node service.js --workers=1
echo 'pytest unit && jest --runInBand'
echo 'pytest unit; pytest integration'
