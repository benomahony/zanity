<!--
What `zanity explain` and the rule reference say about each rule found in the code.

Each section is a rule: what goes wrong, a "Right:" paragraph saying how to change code that is
already correct so the rule can see that it is, then the files that are reported and the same files
fixed. A fence's info string is the file's path. The tests run zanity on every example, so the first
must be reported and the second must not.
-->

## parse-error
Rules read the syntax tree, so inside code the parser could not read they find nothing. A clean report for this file says nothing about the broken part.
Right: Rewrite the statement in syntax the language's current grammar accepts. If a compiler accepts it as it stands, the grammar is behind: simplify the statement and report the construct to zanity.
Reported:
```totals.py
def total(prices):
    return sum(prices
```
Fixed:
```totals.py
def total(prices):
    return sum(prices)
```

## forbidden-call
Code that is evaluated or looked up by name at runtime can't be found by a search, checked by a compiler or reviewed before it runs. If any part of it comes from input, whoever sends the input chooses what runs.
Right: Even when the text is a constant today, call the function directly or look the name up in a dict of the ones you allow. The set of things that can run is then written in the code.
Reported:
```rates.py
def rate(expression):
    return eval(expression)
```
Fixed:
```rates.py
RATES = {"standard": 20, "reduced": 5}


def rate(name):
    return RATES[name]
```

## recursion
Each call uses stack, and the depth depends on the input, so deep or cyclic input ends the process instead of returning an error. Nothing in the code states how deep it can go.
Right: If the depth really is bounded, write that bound down: walk an explicit stack in a loop and fail when it passes the limit.
Reported:
```tree.py
def depth(node):
    if node is None:
        return 0
    return 1 + depth(node.parent)
```
Fixed:
```tree.py
MAX_DEPTH = 100


def depth(node):
    for level in range(MAX_DEPTH):
        if node is None:
            return level
        node = node.parent
    raise ValueError(f"the tree is more than {MAX_DEPTH} levels deep")
```

## unbounded-loop
A loop with no visible limit hangs when its exit condition never comes: a server that never answers, a queue that never drains. A hang gives no error and no line number.
Right: If you know why it ends, that reason is the bound. Write it as `for attempt in range(MAX_ATTEMPTS)` and raise when the attempts run out.
Reported:
```connect.py
def connect(client):
    while True:
        if client.ready():
            return client
```
Fixed:
```connect.py
MAX_ATTEMPTS = 5


def connect(client):
    for _ in range(MAX_ATTEMPTS):
        if client.ready():
            return client
    raise TimeoutError(f"the client was not ready after {MAX_ATTEMPTS} attempts")
```

## eager-test
When one test checks many behaviours, the first failure hides the rest and the test's name can't say what broke.
Right: If every check belongs to one behaviour, compare one whole value: build the expected object and assert equality once.
Reported:
```test_order.py
def test_order_is_created(order):
    assert order.id == 1
    assert order.name == "tea"
    assert order.price == 3
    assert order.count == 2
    assert order.total == 6
    assert order.paid is False
    assert order.sent is False
    assert order.city == "Leith"
    assert order.street == "Shore"
    assert order.number == 4
    assert order.country == "UK"
```
Fixed:
```test_order.py
def test_order_is_created_with_its_total(order):
    assert order.total == 6


def test_order_starts_unpaid(order):
    assert order.paid is False
```

## long-test
A test is read when it fails, by someone who needs to know which behaviour broke. Past the limit they have to work out the setup first.
Right: Long data is setup: move it to a fixture or a helper named for what it builds, and keep the action and the checks in the test.

## undocumented-test
A long test whose purpose isn't stated gets changed until it passes, because nobody can tell whether the test or the code is wrong.
Right: One sentence settles it. Say which behaviour the test checks and why it needs this many steps, in a docstring or a comment above it.

## long-function
A long function holds several steps that share variables, so a change to one can break another, and none can be tested alone.
Right: If it really is one flat sequence, the pieces are still separable: move a run of lines that sets its own variables into a function named for what it produces. Generated or tabular code can become data that a short loop reads.

## assertion-density
An assertion turns a wrong value into a failure at the line that caused it, naming the value. Without one, the bad value travels and fails somewhere unrelated, or not at all.
Right: A function that seems to have nothing to assert still relies on something: a range, a non-empty input, an ordering, a result that must match. Assert what a bug could break. Repeating a type, a constant or a check already made does not count.
Reported:
```shares.py
def share(total, people):
    return total / people
```
Fixed:
```shares.py
def share(total, people):
    assert people > 0, f"cannot share {total} between {people} people"
    result = total / people
    assert result <= total, f"one share, {result}, is more than the whole {total}"
    return result
```

## assertion-message
A bare assertion fails with only its own text. Whoever sees it can't tell which value was wrong, or whether the code or the expectation should change.
Right: If the condition looks self-explanatory, the values still aren't in it. Say what must hold and include what was found.
Reported:
```shares.py
def share(total, people):
    assert people > 0
    return total / people
```
Fixed:
```shares.py
def share(total, people):
    assert people > 0, f"cannot share {total} between {people} people"
    return total / people
```

## dynamic-allocation
Memory allocated while the program runs can fail or fragment at any moment. Memory allocated at start-up fails at start-up, where it is easy to see and handle.
Right: If this runs only at start-up, move it into the init function so the code says so. Otherwise take a buffer from the caller or keep one from init.
Reported:
```log.zig
const std = @import("std");

pub fn copyLine(gpa: std.mem.Allocator, line: []const u8) ![]u8 {
    return gpa.dupe(u8, line);
}
```
Fixed:
```log.zig
const std = @import("std");

pub fn copyLine(buffer: []u8, line: []const u8) []u8 {
    @memcpy(buffer[0..line.len], line);
    return buffer[0..line.len];
}
```

## allocation-in-loop
The cost grows with the data, and the allocations scatter across memory, so the loop that uses them is slower too.
Right: If each pass needs fresh contents, it still doesn't need a fresh allocation: size one buffer before the loop and clear it on each pass.
Reported:
```lines.zig
const std = @import("std");

pub fn total(gpa: std.mem.Allocator, sizes: []const usize) !usize {
    var sum: usize = 0;
    for (sizes) |size| {
        const buffer = try gpa.alloc(u8, size);
        defer gpa.free(buffer);
        sum += buffer.len;
    }
    return sum;
}
```
Fixed:
```lines.zig
const std = @import("std");

pub fn total(gpa: std.mem.Allocator, sizes: []const usize) !usize {
    const buffer = try gpa.alloc(u8, std.mem.max(usize, sizes));
    defer gpa.free(buffer);
    var sum: usize = 0;
    for (sizes) |size| sum += buffer[0..size].len;
    return sum;
}
```

## field-chain-in-loop
Each pass follows a pointer to memory somewhere else and waits for it. Over many elements, that waiting can cost more than the work.
Right: Have the caller pass the values the loop needs as one flat list. The loop then says what it reads, and no longer depends on the shape of the objects.
Reported:
```weights.py
def total(orders):
    result = 0
    for order in orders:
        result += order.parcel.weight
    return result
```
Fixed:
```weights.py
def total(weights):
    result = 0
    for weight in weights:
        result += weight
    return result
```

## padded-struct
The compiler leaves gaps to align each field, so every instance is bigger than its contents and fewer fit in a cache line.
Right: Ordering fields from largest to smallest changes no behaviour. If the order is fixed by a file format or another language, use the language's packed or extern layout, which states that.
Reported:
```sample.go
package main

type Sample struct {
	Ready bool
	Count int64
	Small bool
}
```
Fixed:
```sample.go
package main

type Sample struct {
	Count int64
	Ready bool
	Small bool
}
```

## pointer-collection
Walking the collection follows a pointer per element to memory scattered across the heap, which is slow and gives each element its own lifetime.
Right: Store the values themselves. If elements must be shared, keep them in one array and hold indexes into it.
Reported:
```scene.go
package main

type Point struct{ X, Y int64 }

type Scene struct {
	Points []*Point
}
```
Fixed:
```scene.go
package main

type Point struct{ X, Y int64 }

type Scene struct {
	Points []Point
}
```

## invariant-in-loop
The same work is done on every pass for the same answer, and a reader has to check that nothing in the loop changes it.
Right: If the value does change between passes, the loop hides how. Pass what changes as an argument; otherwise compute it once above the loop.
Reported:
```scale.py
import math


def scale(values, base):
    result = []
    for value in values:
        result.append(value * math.sqrt(base))
    return result
```
Fixed:
```scale.py
import math


def scale(values, base):
    factor = math.sqrt(base)
    result = []
    for value in values:
        result.append(value * factor)
    return result
```

## assertion-side-effect
Assertions can be compiled out: `python -O` and release builds remove them. The change made inside one then never happens, only in production.
Right: Do the work on its own line, keep the result, and assert on that.
Reported:
```queue.py
def take(items):
    assert items.pop() is not None, "the queue gave no item"
    return items
```
Fixed:
```queue.py
def take(items):
    item = items.pop()
    assert item is not None, "the queue gave no item"
    return items
```

## long-parameter-list
Callers get the order wrong, and two values of the same type swap without an error. Each new option makes every call longer.
Right: Parameters that travel together are one thing without a name. Give it one: a dataclass or struct the caller fills in by field.
Reported:
```labels.py
def label(name, street, number, city, country):
    return f"{name}, {number} {street}, {city}, {country}"
```
Fixed:
```labels.py
from dataclasses import dataclass


@dataclass
class Address:
    street: str
    number: int
    city: str
    country: str


def label(name, address):
    return f"{name}, {address.number} {address.street}, {address.city}, {address.country}"
```

## dead-parameter
Callers work out a value and pass it, believing it matters. Often it is a bug: the body was meant to use it and uses something else.
Right: If a framework or interface fixes the signature, say so by starting the name with `_`. Otherwise use the parameter, or remove it here and from its calls.
Reported:
```prices.py
def total(prices, discount):
    result = sum(prices)
    print(result)
    return result
```
Fixed:
```prices.py
def total(prices, discount):
    result = sum(prices) - discount
    print(result)
    return result
```

## passthrough-wrapper
A reader follows the call only to arrive at another call, and the two signatures have to be kept in step.
Right: If the wrapper exists for a reason, put the reason in its body: check the input, fix an argument, translate the error. If there is nothing to put there, call the inner function.
Reported:
```prices.py
def total(prices):
    return add_up(prices)


def add_up(prices):
    return sum(price.amount for price in prices)


print(total([]))
```
Fixed:
```prices.py
def add_up(prices):
    return sum(price.amount for price in prices)


print(add_up([]))
```

## message-chain
The code knows the shape of every object along the way, so a change to any of them breaks it here.
Right: Ask the nearest object for what you need, or have the caller pass the value. If the chain walks plain data, unpack it where the data arrives.
Reported:
```shipping.py
def city(order):
    return order.customer.address.city.name
```
Fixed:
```shipping.py
def city(order):
    return order.city_name()
```

## duplicated-expression
A change has to be made in every copy, and the one that gets missed is the bug.
Right: If the copies must be able to differ, name each for what makes it different. If they mean the same thing, compute it once.
Reported:
```stock.py
def report(items):
    print(len(items.available) * 100)
    print(len(items.available) * 100 + 1)
    return len(items.available) * 100
```
Fixed:
```stock.py
def report(items):
    percent = len(items.available) * 100
    print(percent)
    print(percent + 1)
    return percent
```

## structural-twins
A bug fixed in one copy stays in the other, because nothing links them.
Right: If they are alike by coincidence and will diverge, make the shared steps one function now and keep what differs as arguments. The difference is then the only thing left to read.
Reported:
```reports.py
def order_report(orders):
    lines = []
    for order in orders:
        if order.total > 100:
            lines.append(f"{order.name}: {order.total}")
        else:
            lines.append(f"{order.name}: small")
    lines.sort()
    return "\n".join(lines)


def refund_report(refunds):
    lines = []
    for refund in refunds:
        if refund.amount > 500:
            lines.append(f"{refund.label}: {refund.amount}")
        else:
            lines.append(f"{refund.label}: minor")
    lines.sort()
    return "\n".join(lines)
```
Fixed:
```reports.py
def report(rows, limit, otherwise):
    lines = []
    for name, amount in rows:
        if amount > limit:
            lines.append(f"{name}: {amount}")
        else:
            lines.append(f"{name}: {otherwise}")
    lines.sort()
    return "\n".join(lines)
```

## dead-symbol
Code nothing reaches is still read, reviewed, updated and searched, and it makes the live code harder to find. An unused function is often a call someone forgot to write.
Right: If something outside this code calls it by name, make that visible: export it, register it with the framework's decorator, or refer to it from the code that loads it. If you can't find what calls it, delete it; git keeps the old version.
Reported:
```prices.py
def total(prices):
    return sum(prices)


def old_total(prices):
    return sum(prices) * 2


print(total([1, 2]))
```
Fixed:
```prices.py
def total(prices):
    return sum(prices)


print(total([1, 2]))
```

## cyclic-import
Neither file can be loaded, tested or understood without the other, and the result can depend on which is imported first.
Right: An import inside a function only hides the cycle. Move what both files need into a third one that imports neither.
Reported:
```orders.py
import customers


def owner(order):
    return customers.name(order)
```
```customers.py
import orders


def name(order):
    return orders.owner(order)
```
Fixed:
```orders.py
import customers


def owner(order):
    return customers.name(order)
```
```customers.py
def name(order):
    return order["customer"]
```

## context-leak
The other context can't change its internals without breaking this one, and nobody working there can see why.
Right: If this function is meant to be shared, have the other context export it. The import then goes through a name its owner promised to keep.
Reported:
```zanity.toml
[contexts.billing]
include = ["billing/**"]
exports = ["billing/__init__.py"]

[contexts.shipping]
include = ["shipping/**"]
```
```billing/__init__.py
from billing.ledger import post_invoice
```
```billing/ledger.py
def post_entry(cost):
    return cost


def post_invoice(cost):
    return post_entry(cost) + 1
```
```shipping/dispatch.py
from billing.ledger import post_entry


def dispatch(parcel):
    return post_entry(parcel.cost)
```
Fixed:
```zanity.toml
[contexts.billing]
include = ["billing/**"]
exports = ["billing/__init__.py"]

[contexts.shipping]
include = ["shipping/**"]
```
```billing/__init__.py
from billing.ledger import post_invoice
```
```billing/ledger.py
def post_entry(cost):
    return cost


def post_invoice(cost):
    return post_entry(cost) + 1
```
```shipping/dispatch.py
from billing import post_invoice


def dispatch(parcel):
    return post_invoice(parcel.cost)
```

## single-impl-abstraction
The interface is one more place to read and edit, and it offers no choice of behaviour.
Right: If a second implementation is real, such as a fake used by the tests, add it to the checked code and the finding goes. If it is only planned, use the concrete type and extract the interface when the second one arrives.
Reported:
```store.py
from abc import ABC, abstractmethod


class Store(ABC):
    @abstractmethod
    def save(self, row): ...


class DiskStore(Store):
    def save(self, row):
        print(row)
```
Fixed:
```store.py
class DiskStore:
    def save(self, row):
        print(row)
```

## extractable-block
The block already has its own inputs and outputs, so it is a function without a name, buried where no test can reach it.
Right: If the lines only make sense together with the rest, reorder them so they no longer form a separate step. Otherwise move them out and name the function for its result.

## swallowed-error
The failure happened and nobody will know. The program carries on with missing or stale data and breaks later, somewhere that gives no clue.
Right: If ignoring this error is correct, write what happens instead: return the fallback, or record that the step was skipped, and catch only the one exception you mean.
Reported:
```receipts.py
def read_receipt(path):
    try:
        return path.read_text()
    except OSError:
        pass
```
Fixed:
```receipts.py
def read_receipt(path):
    try:
        return path.read_text()
    except OSError as error:
        raise LookupError(f"no receipt at {path}") from error
```

## serial-test-runner
The suite takes as long as all its tests added up, so people run it less often. Running serially also hides tests that only pass in one order.
Right: If the tests share a database, port or directory, that is what to fix: give each worker its own. Then let the runner use more than one.
Reported:
```pytest.ini
[pytest]
addopts = -n 0
```
Fixed:
```pytest.ini
[pytest]
addopts = -n 4
```

## serial-test-command-chain
Each suite waits for the one before, and the first failure stops the rest from reporting.
Right: Where one command really needs another's output, make only that pair a sequence. Run the independent suites as parallel jobs and fail if any of them fails.
Reported:
```package.json
{
  "scripts": {
    "test": "npm run test:unit && npm run test:browser",
    "test:unit": "vitest run",
    "test:browser": "playwright test"
  }
}
```
Fixed:
```package.json
{
  "scripts": {
    "test:unit": "vitest run",
    "test:browser": "playwright test"
  }
}
```

## serial-test-suite
Marking a suite serial slows it and lets its tests rely on each other's leftovers, so one can't be run or debugged alone.
Right: If the order matters, the steps are one behaviour: write them as one test. Otherwise give each test its own state.
Reported:
```orders.test.ts
import { test } from "@playwright/test";

test.describe.serial("orders", () => {
  test("shows an empty basket at first", async ({ page }) => {
    await page.goto("/basket");
  });
});
```
Fixed:
```orders.test.ts
import { test } from "@playwright/test";

test.describe("orders", () => {
  test("shows an empty basket at first", async ({ page }) => {
    await page.goto("/basket");
  });
});
```

## blocking-async-test
The blocking call stops the event loop, so timeouts can't fire and other tasks can't run. A deadlock then looks like a slow test.
Right: Use the asynchronous version of the call and await it. If only a blocking one exists, run it in a worker thread and await that.
Reported:
```test_worker.py
import time


async def test_worker_finishes(worker):
    time.sleep(1)
    assert worker.done
```
Fixed:
```test_worker.py
async def test_worker_finishes(worker):
    await worker.finished()
    assert worker.done
```

## sleep-in-test
A fixed wait is too long on a fast machine and too short on a loaded one, so the suite is both slow and unreliable.
Right: Wait for the thing itself: an event, a join, a future. If the test is about time passing, give the code a fake clock and move it forward.
Reported:
```test_worker.py
import time


def test_worker_finishes(worker):
    worker.start()
    time.sleep(1)
    assert worker.done
```
Fixed:
```test_worker.py
def test_worker_finishes(worker):
    worker.start()
    worker.finished.wait(timeout=1)
    assert worker.done
```

## polling-loop
Polling adds up to one interval to every run, and on a slow machine the attempts can run out while the work is still going well.
Right: Have the code signal when it is done, with an event or a callback, and wait on that with a deadline.
Reported:
```test_worker.py
import time


def test_worker_finishes(worker):
    for _ in range(10):
        if worker.done:
            break
        time.sleep(0.1)
    assert worker.done
```
Fixed:
```test_worker.py
def test_worker_finishes(worker):
    worker.finished.wait(timeout=1)
    assert worker.done
```

## shared-state-in-test
The change outlives the test, so another test passes or fails depending on which ran first. Those failures disappear when you run the test alone.
Right: Restoring it by hand still leaks when the test fails halfway. Use the framework's own restore, such as `monkeypatch`, or pass the value in as an argument.
Reported:
```test_region.py
import os


def test_region_comes_from_the_environment(load):
    os.environ["REGION"] = "leith"
    assert load().region == "leith"
```
Fixed:
```test_region.py
def test_region_comes_from_the_environment(load, monkeypatch):
    monkeypatch.setenv("REGION", "leith")
    assert load().region == "leith"
```

## filesystem-in-test
The test depends on files another machine may not have, and what it writes is there for the next run.
Right: Build every path from the framework's temporary directory, and name it so in the code. For a fixture that only gets read, put its contents in the test.
Reported:
```test_export.py
def test_export_writes_the_total(export):
    export("/var/tmp/report.txt")
    assert open("/var/tmp/report.txt").read() == "3"
```
Fixed:
```test_export.py
def test_export_writes_the_total(export, tmp_path):
    report = tmp_path / "report.txt"
    export(report)
    assert report.read_text() == "3"
```

## network-in-test
The test fails when the service is slow, down or changed, none of which is a bug in this code. It can't run offline or in most sandboxes.
Right: Moving the file does not change what it depends on. Give the code its client as an argument and pass a fake that answers as the service does. If the project keeps tests that must use the real service, which rules apply to them is its owner's choice, made under `[paths]` in `zanity.toml`.
Reported:
```test_rates.py
import requests


def test_rates_include_the_pound():
    assert "GBP" in requests.get("https://rates.example/latest").json()
```
Fixed:
```test_rates.py
class FakeRates:
    def latest(self):
        return {"GBP": 1}


def test_rates_include_the_pound(currencies):
    assert "GBP" in currencies(FakeRates())
```

## database-in-test
The test needs a server running, and shares its rows with every other test and developer using it. It fails for reasons that have nothing to do with this code.
Right: Moving the file into an integration directory does not change that, and the finding stays. Use an in-memory database, or give the code a repository you can fake. If the project keeps tests that must use the real one, which rules apply to them is its owner's choice, made under `[paths]` in `zanity.toml`.
Reported:
```test_orders.py
import sqlite3


def test_new_database_has_no_orders(count_orders):
    connection = sqlite3.connect("orders.db")
    assert count_orders(connection) == 0
```
Fixed:
```test_orders.py
import sqlite3


def test_new_database_has_no_orders(count_orders):
    connection = sqlite3.connect(":memory:")
    assert count_orders(connection) == 0
```

## unmanaged-temp-in-test
When the test fails before its own clean-up, the file stays. Over many runs the disk fills, and a fixed name collides with a parallel run.
Right: The framework's temporary directory does the same job and is removed whatever happens. Take it as a fixture.
Reported:
```test_export.py
import tempfile


def test_export_writes_the_total(export):
    folder = tempfile.mkdtemp()
    assert export(folder) == 3
```
Fixed:
```test_export.py
def test_export_writes_the_total(export, tmp_path):
    assert export(tmp_path) == 3
```

## stdin-in-test
In CI nobody is at the keyboard, so the test waits until the job is killed, and the log shows no failure.
Right: Pass the code its input as an argument or a stream, and give it the text in the test.
Reported:
```test_prompt.py
def test_prompt_returns_the_name(greet):
    assert greet(input()) == "Hello"
```
Fixed:
```test_prompt.py
def test_prompt_returns_the_name(greet):
    assert greet("Ada") == "Hello"
```

## process-in-test
The test depends on which programs the machine has, their versions and how fast they start.
Right: Test the function the program calls. If launching the program is the behaviour, put the test under `tests/integration/` and launch a fixture program kept in the repository, by a literal path.
Reported:
```test_version.py
import subprocess


def test_version_is_printed():
    result = subprocess.run(["git", "--version"], capture_output=True)
    assert result.returncode == 0
```
Fixed:
```test_version.py
def test_version_is_printed(version_text):
    assert version_text() == "1.2.3"
```

## nondeterministic-test
The test passes or fails by chance, and the value that broke it is gone by the time anyone looks.
Right: Even if any value should pass, pin one. Pass in a fixed date or a seeded generator, so a failure can be run again.
Reported:
```test_invoice.py
from datetime import datetime


def test_invoice_is_due_later(due):
    assert due(datetime.now()) > 0
```
Fixed:
```test_invoice.py
from datetime import datetime


def test_invoice_is_due_later(due):
    assert due(datetime(2026, 1, 2)) > 0
```

## test-double
The test checks the code against your idea of its collaborator. When the real one behaves differently, the test still passes and production breaks.
Right: If it is the project's own code, let the test run it. If it is a real boundary such as a network client, give the code a parameter and pass a small fake that behaves like the real thing, rather than patching it from outside.
Reported:
```test_orders.py
from unittest.mock import Mock


def test_order_is_saved(place):
    store = Mock()
    assert place(store, "tea") == 1
```
Fixed:
```test_orders.py
class MemoryStore:
    def __init__(self):
        self.rows = []

    def save(self, row):
        self.rows.append(row)


def test_order_is_saved(place):
    store = MemoryStore()
    place(store, "tea")
    assert store.rows == ["tea"]
```

## call-verification
The test repeats the implementation. A rewrite that keeps the behaviour breaks it, and a call with the wrong effect passes it.
Right: The call was made for a reason, so check that: the stored row, the sent message, the returned value. A fake that records what it received lets you compare it.
Reported:
```test_orders.py
def test_order_is_saved(place, store):
    place(store, "tea")
    store.save.assert_called_once_with("tea")
```
Fixed:
```test_orders.py
def test_order_is_saved(place, store):
    place(store, "tea")
    assert store.rows == ["tea"]
```

## branching-double
A double that decides what to answer is a second implementation, with its own bugs and no tests.
Right: Make each test set the one answer it needs. If several tests need real behaviour, use the real thing or one shared fake that has tests of its own.
Reported:
```rates.test.ts
import { expect, test, vi } from "vitest";
import { convert } from "./rates";

test("converts pounds to euros", () => {
  const rate = vi.fn((code: string) => {
    if (code === "GBP") return 1;
    return 2;
  });
  expect(convert(rate, 3)).toBe(6);
});
```
Fixed:
```rates.test.ts
import { expect, test } from "vitest";
import { convert } from "./rates";

test("converts pounds to euros", () => {
  expect(convert({ GBP: 1, EUR: 2 }, 3)).toBe(6);
});
```

## storage-read-in-test
The test is tied to the table layout, so a schema change breaks it although nothing a user sees has changed. It also never checks that the code can read back what it wrote.
Right: Check through the code's own interface: save, then load. If there is no way to read it back, that may be a missing feature.
Reported:
```test_orders.py
def test_order_is_saved(place, connection):
    place("tea")
    rows = connection.execute("SELECT name FROM orders").fetchall()
    assert rows == [("tea",)]
```
Fixed:
```test_orders.py
def test_order_is_saved(place, orders):
    place("tea")
    assert orders.names() == ["tea"]
```

## broad-expected-error
A typo or a missing import raises too, so the test passes without the code ever reaching the check it is named for.
Right: Name the exception you expect, and match part of its message when the type is a common one.
Reported:
```test_share.py
import pytest


def test_sharing_between_nobody_is_refused(share):
    with pytest.raises(Exception):
        share(10, 0)
```
Fixed:
```test_share.py
import pytest


def test_sharing_between_nobody_is_refused(share):
    with pytest.raises(ValueError, match="0 people"):
        share(10, 0)
```

## opaque-check
It fails with "False is not true", so someone has to run it again with prints to learn what the values were.
Right: Use the assertion that takes both sides. It checks the same thing and prints them.
Reported:
```test_total.py
import unittest


class TotalTest(unittest.TestCase):
    def test_total_adds_prices(self):
        self.assertTrue(sum([1, 2]) == len("abc"))
```
Fixed:
```test_total.py
import unittest


class TotalTest(unittest.TestCase):
    def test_total_adds_prices(self):
        self.assertEqual(sum([1, 2]), len("abc"))
```

## skipped-test
A skipped test catches nothing and looks like coverage. Nobody is reminded to turn it back on.
Right: If it can't run on some machines, state that condition with `skipif`. If it is known to fail, use a strict expected failure, which tells you when it starts passing. If it is no longer wanted, delete it.
Reported:
```test_total.py
import pytest


@pytest.mark.skip
def test_total_adds_prices(total):
    assert total([1, 2]) == 3
```
Fixed:
```test_total.py
def test_total_adds_prices(total):
    assert total([1, 2]) == 3
```

## vague-test-name
The name is all a failing build shows. If it doesn't say what should happen, someone has to read the test to learn what broke.
Right: Take the name from the assertion: the subject, the situation and the expected result.
Reported:
```test_total.py
def test_it_works(total):
    assert total([1, 2]) == 3
```
Fixed:
```test_total.py
def test_total_adds_prices(total):
    assert total([1, 2]) == 3
```

## forbidden-term
The project decided this word says too little or means something else. Each new use brings back the confusion it was banned for.
Right: The ban is the project's own decision, in `zanity.toml`. Name the thing for what it does here; if no better word comes, it may be doing several things.
Reported:
```zanity.toml
[vocabulary]
forbidden = ["manager"]
```
```orders.py
class OrderManager:
    def place(self, order):
        return order
```
Fixed:
```zanity.toml
[vocabulary]
forbidden = ["manager"]
```
```orders.py
class OrderBook:
    def place(self, order):
        return order
```

## non-canonical-term
Two words for one thing split every search and leave readers wondering whether they differ.
Right: If this really is a different thing, its name should show how it differs, not lean on a synonym. Otherwise use the project's word; `--fix` can rename the names it is sure of.
Reported:
```zanity.toml
[vocabulary.synonyms]
customer = ["client"]
```
```orders.py
def find_client(name):
    return name
```
Fixed:
```zanity.toml
[vocabulary.synonyms]
customer = ["client"]
```
```orders.py
def find_customer(name):
    return name
```

## misplaced-test
Someone changing the code looks for its tests beside it, finds none, and either writes them again or assumes there are none.
Right: Move the test to the context of the code it checks. If it checks both contexts together, name it for that, not for one function.
Reported:
```zanity.toml
[contexts.billing]
include = ["billing/**"]

[contexts.shipping]
include = ["shipping/**"]
```
```shipping/parcels.py
def parcel_label(parcel):
    return parcel
```
```billing/test_invoices.py
def test_parcel_label(parcel_label):
    assert parcel_label("tea") == "tea"
```
Fixed:
```zanity.toml
[contexts.billing]
include = ["billing/**"]

[contexts.shipping]
include = ["shipping/**"]
```
```shipping/parcels.py
def parcel_label(parcel):
    return parcel
```
```shipping/test_parcels.py
def test_parcel_label(parcel_label):
    assert parcel_label("tea") == "tea"
```

## vocabulary-conflict
Names are judged against this vocabulary, so while it contradicts itself, no name can satisfy it.
Right: Both entries were meant when they were written. Decide which still holds and delete the other, or give the two contexts separate words.
Reported:
```zanity.toml
[vocabulary]
forbidden = ["order"]

[vocabulary.synonyms]
order = ["purchase"]
```
```app.py
print("ready")
```
Fixed:
```zanity.toml
[vocabulary.synonyms]
order = ["purchase"]
```
```app.py
print("ready")
```

## name-drift
A search for one form misses the other, and readers look for a difference that isn't there.
Right: If they do differ, put the difference in the names. Otherwise pick the form the project uses most and rename the rest.
Reported:
```orders.py
def order_total():
    return 1
```
```invoices.py
def total_order():
    return 2
```
Fixed:
```orders.py
def order_total():
    return 1
```
```invoices.py
def invoice_total():
    return 2
```

## duplicate-name
An import or a search lands on the wrong one, and the mistake still runs.
Right: If both are needed, they differ in something: put it in the name. If they do the same thing, keep one and import it.
Reported:
```orders.py
def monthly_total(rows):
    return sum(rows)
```
```refunds.py
def monthly_total(rows):
    return -sum(rows)
```
Fixed:
```orders.py
def monthly_order_total(rows):
    return sum(rows)
```
```refunds.py
def monthly_refund_total(rows):
    return -sum(rows)
```

## near-synonym
Two unrelated words for one idea split searches, and a reader has to work out whether they mean different things.
Right: If they differ, say how in the names. If they don't, choose one and record it under `[vocabulary.synonyms]` so the next name follows it.

## context-outlier
A name borrowed from another context makes readers expect that context's meaning, and often marks code that lives in the wrong place.
Right: If the code belongs here, name it in this context's words. If it reads better with the other's, move it there.

## semantic-coupling
The same behaviour written twice changes twice, or changes once and disagrees.
Right: If they must be free to diverge, name each for the case it handles. Otherwise keep one and call it from both places.

## intent-mismatch
A reader trusts the name or the comment and calls the function for something it doesn't do.
Right: If the body is right, change the name or the documentation to match it. If they are right, the body has the bug.

## term-without-type
The name promises one of the project's own things, but nothing in the function mentions its type, so nothing checks that the right value is passed.
Right: Use the type linked to the term in the signature. If the function isn't about that thing, take the word out of its name.
Reported:
```zanity.toml
[vocabulary.terms.finding]
type = "Finding"

[vocabulary.terms.store]
type = "Store"
```
```findings.py
class Finding:
    line: int


class Store:
    rows: int


def count_findings(found):
    return len(found) + Store().rows
```
Fixed:
```zanity.toml
[vocabulary.terms.finding]
type = "Finding"

[vocabulary.terms.store]
type = "Store"
```
```findings.py
class Finding:
    line: int


class Store:
    rows: int


def count_findings(findings: list[Finding]) -> int:
    return len(findings)
```

## term-doc-mismatch
The vocabulary and the type each define the term, and readers believe whichever they find first.
Right: Decide which description is correct and use it in both places; `--fix` copies the vocabulary's.
Reported:
```zanity.toml
[vocabulary.terms.finding]
description = "Something a rule reports about the code."
type = "Finding"
```
```findings.py
class Finding:
    """One problem in a file."""

    line: int
```
Fixed:
```zanity.toml
[vocabulary.terms.finding]
description = "Something a rule reports about the code."
type = "Finding"
```
```findings.py
class Finding:
    """Something a rule reports about the code."""

    line: int
```

## term-meaning
A term used in a second sense makes every other use of it uncertain.
Right: Give the second sense its own word. If the vocabulary's description is out of date, correct it there.

## restated-type
The annotation already says this and a type checker already enforces it, so the assertion adds a line without adding a check.
Right: Assert what the type can't say: a range, a length, a relation between two values.
Reported:
```shares.py
def share(total: int, people: int) -> float:
    assert isinstance(people, int), f"people is {people!r}, not a number"
    return total / people
```
Fixed:
```shares.py
def share(total: int, people: int) -> float:
    assert people > 0, f"cannot share {total} between {people} people"
    return total / people
```

## constant-assertion
It can't fail, so it catches nothing, and it makes the function look checked.
Right: Assert something the code computed. If the value is meant to be constant, there is nothing to assert: delete the line.
Reported:
```limits.py
def limit(rows):
    size = 10
    assert size == 10, "the page size changed"
    return rows[:size]
```
Fixed:
```limits.py
def limit(rows):
    size = 10
    page = rows[:size]
    assert len(page) <= size, f"a page has {len(page)} rows, more than {size}"
    return page
```

## redundant-null-check
The next check already rules out null, so this one can never be the line that fails. It is one more thing to read and to keep in step.
Right: Delete it and keep the stronger check. If the two failures need different messages, make the second message name the value it got.
Reported:
```names.py
def shout(name: object) -> str:
    assert name is not None, "a name is needed"
    assert isinstance(name, str), f"the name is {name!r}, not text"
    return name.upper()
```
Fixed:
```names.py
def shout(name: object) -> str:
    assert isinstance(name, str), f"the name is {name!r}, not text"
    return name.upper()
```

## conversion-assertion
The conversion already guarantees what is asserted, or raises before this line.
Right: Check the value against what the code needs from it, such as its range.
Reported:
```ports.py
def port_label(port: int) -> str:
    text = str(port)
    assert text, "the port has no text"
    return text
```
Fixed:
```ports.py
def port_label(port: int) -> str:
    assert 0 < port < 65536, f"port {port} is outside 1 to 65535"
    return str(port)
```

## guaranteed-length
A length is never negative, so the condition holds for every input, including the ones it was meant to refuse.
Right: This is often `>= 0` written for `> 0`. Compare with the smallest length the code can handle.
Reported:
```names.py
def first(names: list[str]) -> str:
    size = len(names)
    assert size >= 0, "there are no names"
    return names[0]
```
Fixed:
```names.py
def first(names: list[str]) -> str:
    size = len(names)
    assert size > 0, "there are no names"
    return names[0]
```

## guarded-assertion
The line above already settled this, so the assertion can never fail.
Right: Delete it, or assert something the guard didn't cover. `--fix` deletes it.
Reported:
```names.js
import assert from "node:assert";

export function shout(name) {
  if (typeof name !== "string") {
    throw new TypeError(`the name is ${name}, not text`);
  }
  assert(typeof name === "string", "the name is text");
  return name.toUpperCase();
}
```
Fixed:
```names.js
export function shout(name) {
  if (typeof name !== "string") {
    throw new TypeError(`the name is ${name}, not text`);
  }
  return name.toUpperCase();
}
```

## variadic-parameter
Any call is accepted, so a misspelled option is ignored instead of refused, and the signature says nothing about what is needed.
Right: Name the parameters it uses. For any number of values of one kind, take a list.
Reported:
```labels.py
def label(**options):
    return options["name"]
```
Fixed:
```labels.py
def label(name):
    return name
```

## goto-statement
Any line may be reached from anywhere in the function, so a reader can't tell what has already run.
Right: For clean-up, use the language's own construct, such as `defer`. To leave nested loops, move them into a function and return.
Reported:
```scan.go
package main

func scan(rows []int) int {
	for _, row := range rows {
		if row < 0 {
			goto done
		}
	}
done:
	return len(rows)
}
```
Fixed:
```scan.go
package main

func scan(rows []int) int {
	for _, row := range rows {
		if row < 0 {
			return len(rows)
		}
	}
	return len(rows)
}
```

## empty-block
Nobody can tell whether the work was forgotten, deleted by accident or never needed.
Right: If nothing should happen, turn the condition round so the block isn't needed, or handle the case explicitly.
Reported:
```stock.py
def restock(items):
    for item in items:
        pass
    return items
```
Fixed:
```stock.py
def restock(items):
    for item in items:
        item.count += 1
    return items
```

## constant-condition
One branch always runs and the other never does, so the condition is a leftover or a mistake.
Right: If it is a switch, read it from configuration. If one branch is dead, delete it and the condition.
Reported:
```sending.py
def send(message):
    if False:
        print(message)
    return message
```
Fixed:
```sending.py
def send(message, verbose):
    if verbose:
        print(message)
    return message
```

## divide-by-zero
It fails or gives infinity every time it runs.
Right: If the code wants infinity or NaN, write that value by name. If the zero stands in for something, use the real divisor.
Reported:
```rates.py
def rate(total):
    return total / 0
```
Fixed:
```rates.py
def rate(total, count):
    return total / count
```

## float-equality
0.1 + 0.2 is not 0.3, so this can be false for values anyone would call equal, and true on one machine but not another.
Right: Compare within a tolerance that suits the numbers. For money or counts, use integers or decimals, which compare exactly.
Reported:
```prices.py
def is_target(price):
    return price == 0.3
```
Fixed:
```prices.py
import math


def is_target(price):
    return math.isclose(price, 0.3)
```

## discarded-comparison
`==` was probably meant to be `=` or an assertion. As written, the line does nothing.
Right: Decide which it was and write it. If neither, delete the line.
Reported:
```stock.py
def restock(item):
    item.count == 10
    return item
```
Fixed:
```stock.py
def restock(item):
    item.count = 10
    return item
```

## assignment-in-condition
`=` in a condition changes the variable and tests the new value, which is almost always a mistyped comparison.
Right: If the assignment is meant, put it on its own line above the condition.
Reported:
```stock.js
function isEmpty(item) {
  if (item.count = 0) {
    return true;
  }
  return false;
}
```
Fixed:
```stock.js
function isEmpty(item) {
  if (item.count === 0) {
    return true;
  }
  return false;
}
```

## null-catch
It catches every null dereference in the block, including the ones that are bugs, and treats them all as the expected case.
Right: Check the one value that may be null before using it. Any other null then fails where it should.
Reported:
```Names.java
class Names {
    String shout(String name) {
        try {
            return name.toUpperCase();
        } catch (NullPointerException error) {
            return "";
        }
    }
}
```
Fixed:
```Names.java
class Names {
    String shout(String name) {
        if (name == null) {
            return "";
        }
        return name.toUpperCase();
    }
}
```

## empty-synchronized
It waits for a lock and protects nothing, so whatever race it was added for is still there.
Right: Put the code that reads or writes the shared value inside the block. To wait for another thread, use a latch or a join.
Reported:
```Counter.java
class Counter {
    private int count;

    void add() {
        synchronized (this) {
        }
        count++;
    }
}
```
Fixed:
```Counter.java
class Counter {
    private int count;

    void add() {
        synchronized (this) {
            count++;
        }
    }
}
```

## public-finalizer
Any caller can run the clean-up while the object is in use, and the runtime will run it again later.
Right: Implement `AutoCloseable` and release resources in `close`, which callers are meant to call.
Reported:
```Report.java
class Report {
    public void finalize() throws Throwable {
        super.finalize();
    }
}
```
Fixed:
```Report.java
class Report implements AutoCloseable {
    @Override
    public void close() {
        System.out.println("closed");
    }
}
```

## direct-thread
Nothing limits how many threads start, reports their errors or stops them at shutdown.
Right: Hand the work to the application's executor. If this class is what owns threads, take the executor in its constructor.
Reported:
```Mailer.java
class Mailer {
    void send(Runnable message) {
        new Thread(message).start();
    }
}
```
Fixed:
```Mailer.java
class Mailer {
    private final java.util.concurrent.Executor executor;

    Mailer(java.util.concurrent.Executor executor) {
        this.executor = executor;
    }

    void send(Runnable message) {
        executor.execute(message);
    }
}
```

## unsafe-jni
Past this line a wrong length or type corrupts memory instead of raising an exception.
Right: Use a maintained binding or a managed API. If native code is unavoidable, keep the declaration in one small class whose methods check every argument first.
Reported:
```Codec.java
class Codec {
    native int decode(byte[] data);
}
```
Fixed:
```Codec.java
class Codec {
    int decode(byte[] data) {
        return java.nio.ByteBuffer.wrap(data).getInt();
    }
}
```

## public-static-field
Any code anywhere can replace the value, and nothing records who did.
Right: Make it final. If it has to change, keep it private and change it through a method that checks the new value.
Reported:
```Limits.java
class Limits {
    public static int rows = 10;
}
```
Fixed:
```Limits.java
class Limits {
    public static final int ROWS = 10;
}
```

## public-static-array
`final` protects the reference, not the contents, so any caller can change an entry for everyone.
Right: Expose an unmodifiable list, or return a copy.
Reported:
```Regions.java
class Regions {
    public static final String[] NAMES = {"Leith", "Govan"};
}
```
Fixed:
```Regions.java
class Regions {
    public static final java.util.List<String> NAMES = java.util.List.of("Leith", "Govan");
}
```

## missing-super-finalizer
The superclass never releases what it holds, and nothing fails to tell you.
Right: Call `super.finalize()` in a `finally` block, or replace the finalizer with `close`.
Reported:
```Report.java
class Report {
    @Override
    protected void finalize() throws Throwable {
        System.out.println("closed");
    }
}
```
Fixed:
```Report.java
class Report {
    @Override
    protected void finalize() throws Throwable {
        try {
            System.out.println("closed");
        } finally {
            super.finalize();
        }
    }
}
```

## missing-super-clone
A subclass's clone comes back as this class, without the subclass's fields.
Right: Start from `super.clone()`, or offer a copy constructor instead of `clone`.
Reported:
```Order.java
class Order implements Cloneable {
    @Override
    protected Object clone() {
        return new Order();
    }
}
```
Fixed:
```Order.java
class Order implements Cloneable {
    @Override
    protected Object clone() throws CloneNotSupportedException {
        return super.clone();
    }
}
```

## public-clone-method
A subclass can override it and hand out objects that skipped the constructor's checks.
Right: Make the method or the class final, or offer a copy constructor.
Reported:
```Order.java
class Order implements Cloneable {
    @Override
    public Object clone() throws CloneNotSupportedException {
        return super.clone();
    }
}
```
Fixed:
```Order.java
final class Order {
    private final int id;

    Order(Order other) {
        this.id = other.id;
    }
}
```

## thread-run
`run()` does the work on the current thread and `start()` is never called, so nothing happens in parallel.
Right: Call `start()`, or hand the work to an executor. If it should run here, call the method without a thread.
Reported:
```Mailer.java
class Mailer {
    void send(Runnable message) {
        new Thread(message).run();
    }
}
```
Fixed:
```Mailer.java
class Mailer {
    void send(Runnable message) {
        message.run();
    }
}
```

## class-name-comparison
Two classes can share a name, so an unrelated or hostile type can pass the check. A rename breaks it without an error.
Right: Compare the classes themselves, or use `instanceof`.
Reported:
```Types.java
class Types {
    boolean same(Object left, Object right) {
        return left.getClass().getName() == right.getClass().getName();
    }
}
```
Fixed:
```Types.java
class Types {
    boolean same(Object left, Object right) {
        return left.getClass() == right.getClass();
    }
}
```

## equals-without-hashcode
Equal objects land in different buckets, so a set holds duplicates and a map can't find a key it contains.
Right: Compute the hash from the same fields `equals` compares.
Reported:
```Tag.java
class Tag {
    private int id;

    @Override
    public boolean equals(Object other) {
        return other instanceof Tag && ((Tag) other).id == id;
    }
}
```
Fixed:
```Tag.java
class Tag {
    private int id;

    @Override
    public boolean equals(Object other) {
        return other instanceof Tag && ((Tag) other).id == id;
    }

    @Override
    public int hashCode() {
        return Integer.hashCode(id);
    }
}
```

## hashcode-without-equals
Objects hash alike but still compare by identity, so two with the same contents are never equal.
Right: Define `equals` on the same fields, or delete the hash code.
Reported:
```Tag.java
class Tag {
    private int id;

    @Override
    public int hashCode() {
        return id;
    }
}
```
Fixed:
```Tag.java
class Tag {
    private int id;

    @Override
    public boolean equals(Object other) {
        return other instanceof Tag && ((Tag) other).id == id;
    }

    @Override
    public int hashCode() {
        return id;
    }
}
```

## struts-public-field
A request can set the field without going through its setter or the form's validation.
Right: Make it private and add accessors, so validation sees every value.
Reported:
```LoginForm.java
class LoginForm extends ActionForm {
    public String name;
}
```
Fixed:
```LoginForm.java
class LoginForm extends ActionForm {
    private String name;

    public String getName() {
        return name;
    }
}
```

## suspicious-comment
The comment says the code is unfinished, and it ships anyway. Nothing brings anyone back to it.
Right: Do the work now, or raise an issue and delete the comment. If the marker describes how the code works, reword it to say so.
Reported:
```prices.py
def total(prices):
    # FIXME: refunds are counted twice
    return sum(prices)
```
Fixed:
```prices.py
def total(prices):
    # Refunds arrive as negative prices, so they need no case of their own.
    return sum(prices)
```

## prototype-mutation
Every object that shares the prototype changes too. When the value comes from input, an attacker can add properties to all of them.
Right: Use `Object.create` to choose a prototype when making the object, and a `Map` for keys that come from input.
Reported:
```options.js
function inherit(options, defaults) {
  options.__proto__ = defaults;
  return options;
}
```
Fixed:
```options.js
function inherit(options, defaults) {
  return { ...defaults, ...options };
}
```

## unreachable-code
The line never runs, though a reader assumes it does. Often the return above it is the mistake.
Right: Move the line above the exit if it should run. Otherwise delete it.
Reported:
```prices.py
def total(prices):
    return sum(prices)
    print(prices)
```
Fixed:
```prices.py
def total(prices):
    print(prices)
    return sum(prices)
```

## generic-catch
It also catches typos, missing attributes and running out of memory, and treats them as the failure you expected.
Right: Name the exceptions this code can recover from. At the top of a process, where everything must be caught, log the error with its traceback and re-raise or exit.
Reported:
```receipts.py
def read_receipt(path):
    try:
        return path.read_text()
    except Exception as error:
        print(error)
        return ""
```
Fixed:
```receipts.py
def read_receipt(path):
    try:
        return path.read_text()
    except FileNotFoundError as error:
        print(error)
        return ""
```

## debug-leftover
In production it stops the process at a prompt nobody will answer, or prints internal state.
Right: If the output is useful, send it to the logger at debug level.
Reported:
```prices.py
def total(prices):
    breakpoint()
    return sum(prices)
```
Fixed:
```prices.py
import logging


def total(prices):
    logging.getLogger(__name__).debug("adding %d prices", len(prices))
    return sum(prices)
```

## hardcoded-secret
Everyone who can read the repository has it, and so does everyone who ever cloned it. Deleting the line doesn't remove it from history.
Right: If it is real, change it at the provider now, then read it from the environment or a secret store. If it is a test value, make it obviously fake, such as `placeholder`.
Reported:
```settings.py
PASSWORD = "correct-horse-battery-staple"
```
Fixed:
```settings.py
import os

PASSWORD = os.environ["PASSWORD"]
```

## slow-test
Slow tests get run less often, so bugs are found later, by someone else.
Right: The time comes from the supplied test report, so measure before arguing: find the wait, the process or the oversized input, and remove it. A test that must be slow is checking more than one unit; test the slow part once.

## constant-test-assertion
It passes whatever the code does, so it is worse than no test: the build says this is covered.
Right: Call the code under test and compare its result with a value you worked out yourself.
Reported:
```test_total.py
def test_total_adds_prices():
    assert 1 + 2 == 3
```
Fixed:
```test_total.py
def test_total_adds_prices(total):
    assert total([1, 2]) == 3
```

## relaxed-check
The check was catching something. Turning it off keeps the problem and hides the next one of the same kind.
Right: Fix what the check reports. If one line can't satisfy it, change that line so it can, such as by adding the missing type, instead of turning the check off for everyone.
Reported:
```prices.py
def total(prices: list[int]) -> int:
    return add(prices)  # type: ignore
```
Fixed:
```prices.py
def total(prices: list[int]) -> int:
    return sum(prices)
```

## ungated-release
A commit that fails its tests is still published, and users install it before anyone looks at the build.
Right: If the tests run in another workflow, this job can't see that. Call that workflow from this one and add `needs:`, so the order is in the file.
Reported:
```.github/workflows/release.yml
on:
  push:
    tags: ["v*"]
jobs:
  test:
    runs-on: ubuntu-latest
    steps:
      - run: uv run pytest
  publish:
    runs-on: ubuntu-latest
    steps:
      - run: uv publish
```
Fixed:
```.github/workflows/release.yml
on:
  push:
    tags: ["v*"]
jobs:
  test:
    runs-on: ubuntu-latest
    steps:
      - run: uv run pytest
  publish:
    needs: test
    runs-on: ubuntu-latest
    steps:
      - run: uv publish
```

## ungated-deployment
A commit that fails its tests still goes live.
Right: If the tests run in another workflow, this job can't see that. Call that workflow from this one and add `needs:`, so the order is in the file.
Reported:
```.github/workflows/deploy.yml
on:
  push:
    branches: [main]
jobs:
  test:
    runs-on: ubuntu-latest
    steps:
      - run: uv run pytest
  production:
    runs-on: ubuntu-latest
    environment: production
    steps:
      - run: ./deploy.sh
```
Fixed:
```.github/workflows/deploy.yml
on:
  push:
    branches: [main]
jobs:
  test:
    runs-on: ubuntu-latest
    steps:
      - run: uv run pytest
  production:
    needs: test
    runs-on: ubuntu-latest
    environment: production
    steps:
      - run: ./deploy.sh
```

## mutable-artifact-reference
A tag can point to something else tomorrow, so the same commit builds differently, and whoever controls the tag controls your build.
Right: Trusting the publisher doesn't fix the version. Pin the digest or commit, keep the tag in a comment, and let an update tool raise it.
Reported:
```requirements.txt
requests>=2
```
Fixed:
```requirements.txt
requests==2.32.3
```

## download-execution
Whoever controls the server, or the network to it, runs commands here. Nothing records what was run.
Right: Download to a file, check its SHA-256 against one kept in the repository, then run it.
Reported:
```install.sh
curl -fsSL https://example.invalid/install.sh | bash
```
Fixed:
```install.sh
curl -fsSLo install-tool https://example.invalid/install.sh
sha256sum --check install-tool.sha256
```

## plaintext-config-secret
Everyone with the repository or the image has the credential, and it stays in the history.
Right: If it is real, change it now, then refer to it by name from a secret store. If it is a sample, write `changeme` or a `${VARIABLE}`.
Reported:
```values.yaml
database_password: correct-horse-battery-staple
```
Fixed:
```values.yaml
database_password: ${DATABASE_PASSWORD}
```

## privileged-container
A process that escapes this container has the host. Privileged mode removes most of what would stop it.
Right: The container needs something specific, such as one capability or one device. Grant that by name and drop the rest.
Reported:
```values.yaml
privileged: true
```
Fixed:
```values.yaml
privileged: false
```

## world-writable-permission
Any account or compromised process on the machine can replace the file, and the next one to use it runs the replacement.
Right: Give ownership to the user that needs to write, and keep others read-only.
Reported:
```Dockerfile
FROM scratch
RUN chmod 777 /app
```
Fixed:
```Dockerfile
FROM scratch
RUN chmod 755 /app
```

## public-storage
Anyone with the address can read everything in the bucket, now and whenever something is added.
Right: For files meant to be public, keep the bucket private and put a CDN in front, so only what it serves is exposed.
Reported:
```main.tf
resource "aws_s3_bucket_acl" "reports" {
  acl = "public-read"
}
```
Fixed:
```main.tf
resource "aws_s3_bucket_acl" "reports" {
  acl = "private"
}
```

## directory-listing-enabled
Visitors can browse files nobody linked to, such as backups and exports.
Right: Turn it off and link to the files you mean to publish from a page.
Reported:
```nginx.conf
autoindex on;
```
Fixed:
```nginx.conf
autoindex off;
```

## wildcard-cors-origin
Any website a user visits can call this API from their browser and read the answers.
Right: List the origins that need it. For an API that really is public, serve it from a host with no user data and name its known callers.
Reported:
```nginx.conf
add_header Access-Control-Allow-Origin *;
```
Fixed:
```nginx.conf
add_header Access-Control-Allow-Origin https://app.example;
```

## unrestricted-framing
Another site can show this page inside its own and trick a user into clicking on it.
Right: Name the sites that embed it. If none do, use `'self'`.
Reported:
```nginx.conf
add_header Content-Security-Policy "frame-ancestors *";
```
Fixed:
```nginx.conf
add_header Content-Security-Policy "frame-ancestors 'self'";
```

## csrf-protection-disabled
Another site can submit forms as a signed-in user, and the server can't tell the difference.
Right: Leave it on globally. If one endpoint uses tokens instead of cookies, exempt that endpoint in its own code.
Reported:
```application.yml
csrf_enabled: false
```
Fixed:
```application.yml
csrf_enabled: true
```

## session-expiry-disabled
A stolen session works for ever, including after the user has forgotten the device.
Right: Set the longest time you can justify. For long sign-ins, use a short session with a refresh token that can be revoked.
Reported:
```application.yml
session_timeout: 0
```
Fixed:
```application.yml
session_timeout: 1800
```

## authentication-lockout-disabled
An attacker can try passwords as fast as the server answers.
Right: If something in front already limits attempts, set the limit here as well, so it still holds when that changes.
Reported:
```application.yml
account_lockout_threshold: 0
```
Fixed:
```application.yml
account_lockout_threshold: 5
```

## weak-password-length
Short passwords are guessed quickly once a hash leaks.
Right: Raise the minimum. Existing users can be asked for a longer one when they next sign in.
Reported:
```application.yml
password_min_length: 6
```
Fixed:
```application.yml
password_min_length: 12
```

## legacy-tls-version
The old versions have known attacks, and an attacker on the network can push a connection down to them.
Right: If an old client needs this, give it a separate endpoint and keep everyone else on TLS 1.2 or newer.
Reported:
```nginx.conf
ssl_protocols TLSv1 TLSv1.2;
```
Fixed:
```nginx.conf
ssl_protocols TLSv1.2 TLSv1.3;
```

## untrusted-search-path
A file named like a common command in the working directory runs in its place.
Right: Add the directory you mean by its absolute path, or call the program by its full path.
Reported:
```Dockerfile
FROM scratch
ENV PATH=.:$PATH
```
Fixed:
```Dockerfile
FROM scratch
ENV PATH=/opt/bin:$PATH
```

## default-credential
Every installation has the same one, and it is in the repository for anyone to read.
Right: Require it at start-up and refuse to run without it, or generate one on first run.
Reported:
```application.yml
default_api_token: fixed-token
```
Fixed:
```application.yml
default_api_token: ${DEFAULT_API_TOKEN}
```

## default-password
Nobody changes a default password, and attackers try the published ones first.
Right: Require one at start-up and refuse to run without it, or generate one on first run.
Reported:
```application.yml
default_password: admin123
```
Fixed:
```application.yml
default_password: ${DEFAULT_PASSWORD}
```

## cookie-secure-disabled
The browser also sends the cookie over plain HTTP, where anyone on the network can copy it.
Right: Browsers treat localhost as secure, so development rarely needs this off. Leave it on and override it in a local file that isn't deployed.
Reported:
```application.yml
session_cookie_secure: false
```
Fixed:
```application.yml
session_cookie_secure: true
```

## cookie-httponly-disabled
Any script on the page can read the cookie, so one injected script takes the session.
Right: If the page needs a value from it, put that value in a separate cookie that isn't the session.
Reported:
```application.yml
session_cookie_httponly: false
```
Fixed:
```application.yml
session_cookie_httponly: true
```

## cookie-samesite-disabled
The browser sends the cookie with requests other sites start, which is what forged requests rely on.
Right: `lax` still allows links from other sites. If an embedded page needs the session, use a separate cookie for it.
Reported:
```application.yml
session_cookie_samesite: none
```
Fixed:
```application.yml
session_cookie_samesite: strict
```

## return-in-finally
The return throws away an exception already on its way, so a failure looks like success.
Right: Return after the `finally` block. If the exception should be ignored, catch it by name.
Reported:
```files.py
def close(handle):
    try:
        handle.flush()
    finally:
        return handle.close()
```
Fixed:
```files.py
def close(handle):
    try:
        handle.flush()
    finally:
        handle.close()
```

## identity-comparison
Two equal values can be different objects. It may pass today because the runtime reuses small ones, and fail with a longer value.
Right: Use value equality. If identity is meant, compare against a named sentinel object.
Reported:
```regions.py
def is_local(region):
    return region is "leith"
```
Fixed:
```regions.py
def is_local(region):
    return region == "leith"
```

## precedence-trap
The operators bind in a different order from the one the line suggests, so it is either wrong or will be misread.
Right: If the current grouping is right, add the parentheses that show it. That changes nothing except what a reader sees.
Reported:
```flags.js
function isSet(flags, mask) {
  return flags & mask === mask;
}
```
Fixed:
```flags.js
function isSet(flags, mask) {
  return (flags & mask) === mask;
}
```

## generic-throw
Callers can only catch it by catching everything, so they can't handle this failure on its own.
Right: Use the built-in type that fits, or define one named for the failure.
Reported:
```shares.py
def share(total, people):
    if people == 0:
        raise Exception(f"cannot share {total} between 0 people")
    return total / people
```
Fixed:
```shares.py
def share(total, people):
    if people == 0:
        raise ValueError(f"cannot share {total} between 0 people")
    return total / people
```

## switch-fallthrough
The next case runs as well, which is usually a forgotten `break`.
Right: If both cases should do this, stack their labels above one body, or call a shared function from each.
Reported:
```sizes.js
function price(size) {
  let result = 0;
  switch (size) {
    case "small":
      result = 1;
    case "large":
      result = 2;
      break;
    default:
      throw new RangeError(`no price for size ${size}`);
  }
  return result;
}
```
Fixed:
```sizes.js
function price(size) {
  switch (size) {
    case "small":
      return 1;
    case "large":
      return 2;
    default:
      throw new RangeError(`no price for size ${size}`);
  }
}
```

## missing-default
When a new value appears, nothing happens and nothing says so.
Right: If the cases cover everything today, make the default fail with the value it got. It costs nothing until that stops being true.
Reported:
```sizes.js
function show(size) {
  switch (size) {
    case "small":
      console.log(1);
      break;
    case "large":
      console.log(2);
      break;
  }
}
```
Fixed:
```sizes.js
function show(size) {
  switch (size) {
    case "small":
      console.log(1);
      break;
    case "large":
      console.log(2);
      break;
    default:
      throw new RangeError(`no price for size ${size}`);
  }
}
```

## no-effect-statement
The value is read and thrown away, so a call, an assignment or a `return` is probably missing.
Right: If reading the value is meant to do something, such as trigger a load, call a method that says so.
Reported:
```stock.py
def restock(item):
    item.count += 1
    item
```
Fixed:
```stock.py
def restock(item):
    item.count += 1
    return item
```

## tls-verification-disabled
Anyone between you and the server can answer in its place, read the traffic and change it.
Right: For a private certificate, pass the authority's certificate to verify against. The connection then works and is still checked.
Reported:
```rates.py
import requests


def latest():
    return requests.get("https://rates.example", timeout=5, verify=False)
```
Fixed:
```rates.py
import requests


def latest():
    return requests.get("https://rates.example", timeout=5, verify="company-ca.pem")
```

## weak-hash
Two inputs with the same hash can be made on an ordinary computer, so it proves nothing about the data.
Right: For a cache key or checksum where nobody gains from a collision, SHA-256 costs little and ends the question. For passwords, use a password hash such as Argon2 or scrypt.
Reported:
```digests.py
import hashlib


def digest(data):
    return hashlib.md5(data).hexdigest()
```
Fixed:
```digests.py
import hashlib


def digest(data):
    return hashlib.sha256(data).hexdigest()
```

## quantum-vulnerable-crypto
Traffic recorded today can be decrypted once a large quantum computer exists, so what matters is how long the data must stay secret.
Right: Use a hybrid or post-quantum key exchange where your library has one, such as ML-KEM. Keep the choice of algorithm in one place, so it can be changed once.
Reported:
```keys.py
from cryptography.hazmat.primitives.asymmetric import rsa


def new_key():
    return rsa.generate_private_key(public_exponent=65537, key_size=3072)
```
Fixed:
```keys.py
from cryptography.hazmat.primitives.asymmetric import mlkem


def new_key():
    return mlkem.MLKEM768PrivateKey.generate()
```

## weak-random
Its output can be predicted after seeing some of it, so tokens, codes and shuffles made with it can be guessed.
Right: Even where security isn't involved today, the system generator does the same job. For repeatable simulation, pass in a generator the caller seeded.
Reported:
```codes.py
import random


def code():
    return random.randint(1000, 9999)
```
Fixed:
```codes.py
import secrets


def code():
    return 1000 + secrets.randbelow(9000)
```

## constant-random-seed
Every run gives the same sequence, so anyone with the source knows what comes next.
Right: For repeatable results, take the seed as an argument and record it. Production then chooses its own.
Reported:
```shuffles.py
import random


def prepare():
    random.seed(42)
```
Fixed:
```shuffles.py
import random


def prepare(seed):
    random.seed(seed)
```

## nested-regex-quantifier
On input that nearly matches, the engine tries every way to split it, so a few dozen characters can take minutes.
Right: Trusting the input doesn't bound the time. Rewrite the group so each character can match in only one way.
Reported:
```names.py
import re

WORDS = re.compile(r"^(a+)+$")
```
Fixed:
```names.py
import re

WORDS = re.compile(r"^a+$")
```

## constant-cbc-iv
Messages that start alike encrypt alike, so an observer sees which ones repeat.
Right: Make a random vector for each message and send it with the ciphertext; it needn't be secret.
Reported:
```crypt.py
from cryptography.hazmat.primitives.ciphers import Cipher, algorithms, modes


def cipher(key):
    return Cipher(algorithms.AES(key), modes.CBC(b"0000000000000000"))
```
Fixed:
```crypt.py
import os

from cryptography.hazmat.primitives.ciphers import Cipher, algorithms, modes


def cipher(key):
    iv = os.urandom(16)
    return iv, Cipher(algorithms.AES(key), modes.CBC(iv))
```

## constant-aead-nonce
Two messages under one key and nonce reveal their contents and let an attacker forge others.
Right: Generate a nonce for each message, or count up from a stored counter, and send it with the ciphertext.
Reported:
```crypt.py
from Crypto.Cipher import AES


def cipher(key):
    return AES.new(key, AES.MODE_GCM, nonce=b"000000000000")
```
Fixed:
```crypt.py
import os

from Crypto.Cipher import AES


def cipher(key):
    nonce = os.urandom(12)
    return nonce, AES.new(key, AES.MODE_GCM, nonce=nonce)
```

## constant-password-salt
Equal passwords get equal hashes, so cracking one cracks them all, and tables can be prepared in advance.
Right: Make a random salt for each password and store it beside the hash.
Reported:
```passwords.py
import hashlib


def protect(password):
    return hashlib.pbkdf2_hmac("sha256", password, b"leith", 600000)
```
Fixed:
```passwords.py
import hashlib
import os


def protect(password):
    salt = os.urandom(16)
    return salt, hashlib.pbkdf2_hmac("sha256", password, salt, 600000)
```

## rsa-without-oaep
With the old padding, a server that reveals whether decryption worked can be used to decrypt messages.
Right: Switch to OAEP on both sides. To read old messages, keep the old padding for decryption only, until they are re-encrypted.
Reported:
```crypt.js
const crypto = require("node:crypto");

function seal(key, message) {
  return crypto.publicEncrypt({ key, padding: crypto.constants.RSA_PKCS1_PADDING }, message);
}
```
Fixed:
```crypt.js
const crypto = require("node:crypto");

function seal(key, message) {
  return crypto.publicEncrypt({ key, padding: crypto.constants.RSA_PKCS1_OAEP_PADDING }, message);
}
```

## parameter-format-string
Whoever supplies the format chooses what is read and printed, and a malformed one fails in the middle of the work.
Right: Keep the format fixed and pass the value as an argument. If callers choose between formats, let them choose by name from a table.
Reported:
```labels.js
import * as util from "node:util";

export function label(template, name) {
  return util.format(template, name);
}
```
Fixed:
```labels.js
import * as util from "node:util";

export function label(name) {
  return util.format("Order for %s", name);
}
```

## parameter-network-target
A caller can point the request at internal services this machine can reach and the caller can't.
Right: If callers only pass known addresses, make that part of the code: take a name, and look the address up in a fixed table.
Reported:
```rates.py
import requests


def fetch(url):
    return requests.get(url, timeout=5)
```
Fixed:
```rates.py
import requests

SOURCES = {"daily": "https://rates.example/daily"}


def fetch(source):
    return requests.get(SOURCES[source], timeout=5)
```

## parameter-redirect-target
A link to your site can send users to someone else's, which makes a phishing page look like yours.
Right: Redirect to a fixed path, or look the destination up in a table by name.
Reported:
```pages.py
from flask import redirect


def leave(target):
    return redirect(target)
```
Fixed:
```pages.py
from flask import redirect

PAGES = {"home": "/", "basket": "/basket"}


def leave(page):
    return redirect(PAGES[page])
```

## parameter-file-path
A path such as `../../etc/passwd` reaches files outside the directory you meant.
Right: If only trusted code calls this, take an open file or the contents instead of a path. Otherwise take a name, and look its file up in a fixed table.
Reported:
```reports.py
def read(path):
    return open(path).read()
```
Fixed:
```reports.py
REPORTS = {"daily": "reports/daily.txt"}


def read(name):
    return open(REPORTS[name]).read()
```

## parameter-xpath-expression
A quote in the value changes the query, so a caller can read other parts of the document.
Right: Keep the expression fixed and pass the value as an XPath variable.
Reported:
```people.py
from lxml import etree


def find(tree: etree._ElementTree, expression):
    return tree.xpath(expression)
```
Fixed:
```people.py
from lxml import etree


def find(tree: etree._ElementTree, name):
    return tree.xpath("//person[@name=$name]", name=name)
```

## parameter-ldap-filter
A value such as `*` or `)(uid=*` widens the search, which can let someone sign in as another user.
Right: Keep the filter fixed and escape the value with the library's own function.
Reported:
```people.py
def find(directory, base, filter_text):
    return directory.search_s(base, 2, filter_text)
```
Fixed:
```people.py
from ldap.filter import filter_format


def find(directory, base, name):
    return directory.search_s(base, 2, filter_format("(uid=%s)", [name]))
```

## parameter-header-value
A line break in the value ends the header and starts another, so a caller can add headers or a whole response.
Right: Map the value to one of a fixed set, or encode it so a line break can't survive.
Reported:
```downloads.js
function setLanguage(response, language) {
  response.setHeader("Content-Language", language);
}
```
Fixed:
```downloads.js
const LANGUAGES = { english: "en", gaelic: "gd" };

function setLanguage(response, language) {
  response.setHeader("Content-Language", LANGUAGES[language]);
}
```

## parameter-template-source
A template is a program. Whoever supplies it can run code on the server.
Right: Load templates from files in the repository and pass the caller's value in as data.
Reported:
```pages.py
from flask import render_template_string


def page(source):
    return render_template_string(source)
```
Fixed:
```pages.py
from flask import render_template


def page(name):
    return render_template("page.html", name=name)
```

## parameter-expression-language
The expression can call methods, so whoever supplies it can run code.
Right: Keep the expression fixed and bind the caller's value to a variable in it.
Reported:
```Prices.java
class Prices {
    Object total(ExpressionParser parser, String expression) {
        return parser.parseExpression(expression).getValue();
    }
}
```
Fixed:
```Prices.java
class Prices {
    Object total(ExpressionParser parser, EvaluationContext context) {
        return parser.parseExpression("#price * #count").getValue(context);
    }
}
```

## parameter-raw-html
A script in the value runs in every visitor's browser with their session.
Right: Let the template escape it, or build the markup with a function that escapes what it inserts. If users may write markup, pass it through a maintained sanitiser where it is used.
Reported:
```notes.py
from django.utils.safestring import mark_safe


def show(note):
    return mark_safe(note)
```
Fixed:
```notes.py
from django.utils.html import format_html


def show(note):
    return format_html("<p>{}</p>", note)
```

## missing-integer-radix
The base is then guessed from the text, so `0x10` is 16 and other prefixes surprise you.
Right: Say which base the text is in. It is 10 for anything a person typed.
Reported:
```ports.js
function port(text) {
  return parseInt(text);
}
```
Fixed:
```ports.js
function port(text) {
  return parseInt(text, 10);
}
```

## parameter-window-opener
In browsers that don't isolate it for you, the page you open can send your page somewhere else while the user looks at the new one.
Right: Pass `noopener`. Even for your own pages, it costs nothing.
Reported:
```links.js
function visit(url) {
  return window.open(url, "_blank");
}
```
Fixed:
```links.js
function visit(url) {
  return window.open(url, "_blank", "noopener");
}
```

## parameter-allocation-size
One large number uses up the machine's memory.
Right: If callers only pass small sizes, say how small: check it against a named limit before allocating, or use a buffer of fixed size.
Reported:
```buffers.py
def buffer(size):
    return bytearray(size)
```
Fixed:
```buffers.py
MAX_BYTES = 65536


def buffer():
    return bytearray(MAX_BYTES)
```

## xml-entity-expansion
A small document can expand to gigabytes, or pull files from this machine into the result.
Right: Turn entities off, or use a parser that never expands them. Documents you wrote yourself don't need them either.
Reported:
```feeds.py
from lxml import etree


def parser():
    return etree.XMLParser(resolve_entities=True)
```
Fixed:
```feeds.py
from lxml import etree


def parser():
    return etree.XMLParser(resolve_entities=False)
```

## sensitive-query-string
Addresses are kept in server logs, browser history and the Referer header, and the credential goes with them.
Right: Send it in a header or the request body.
Reported:
```rates.py
import requests


def latest():
    return requests.get("https://rates.example/latest?api_token=visible", timeout=5)
```
Fixed:
```rates.py
import requests


def latest(token):
    return requests.get("https://rates.example/latest", headers={"Authorization": token}, timeout=5)
```

## cleartext-http
Anyone on the path can read the request and change the answer.
Right: Use HTTPS. An internal network doesn't make this safe, because anything on that network can listen.
Reported:
```rates.py
import requests


def latest():
    return requests.get("http://rates.example/latest", timeout=5)
```
Fixed:
```rates.py
import requests


def latest():
    return requests.get("https://rates.example/latest", timeout=5)
```

## cleartext-credential-url
The password crosses the network unencrypted, and is kept wherever the address is logged.
Right: Use HTTPS and send the credential in a header, read from the environment.
Reported:
```rates.py
import requests


def latest():
    return requests.get("http://user:password@rates.example/latest", timeout=5)
```
Fixed:
```rates.py
import requests


def latest(token):
    return requests.get("https://rates.example/latest", headers={"Authorization": token}, timeout=5)
```

## unsafe-deserialization
Reading the data can run code chosen by whoever wrote it, before you see a single value.
Right: Use a format that holds only data, such as JSON. For files the program wrote itself, that also survives the class being renamed.
Reported:
```cache.py
import pickle


def load(data):
    return pickle.loads(data)
```
Fixed:
```cache.py
import json


def load(data):
    return json.loads(data)
```

## insecure-temp-file
Between choosing the name and opening it, another process can put its own file or link there.
Right: Use the call that makes and opens the file in one step.
Reported:
```exports.py
import tempfile


def scratch():
    return tempfile.mktemp()
```
Fixed:
```exports.py
import tempfile


def scratch():
    return tempfile.NamedTemporaryFile()
```

## process-exit
Callers can't recover, clean up or test this path: the process is gone.
Right: Raise an error or return a code, and let `main` decide the exit status.
Reported:
```settings.py
import os


def load(path):
    if not path.exists():
        os._exit(1)
    return path.read_text()
```
Fixed:
```settings.py
def load(path):
    if not path.exists():
        raise FileNotFoundError(f"no settings at {path}")
    return path.read_text()
```

## obsolete-call
It stays only for old code. It can be removed in the next version, and its known faults won't be fixed.
Right: Use the replacement its documentation names.
Reported:
```lists.js
const util = require("node:util");

function isList(value) {
  return util.isArray(value);
}
```
Fixed:
```lists.js
function isList(value) {
  return Array.isArray(value);
}
```

## explicit-finalizer
The runtime will run it again later, on something already released.
Right: Give the class a `close` method and call that, ideally through `with`.
Reported:
```handles.py
def release(handle):
    handle.__del__()
```
Fixed:
```handles.py
def release(handle):
    handle.close()
```

## shell-command
A value containing `;` or `$(...)` becomes another command, run with this program's permissions.
Right: Pass the program and its arguments as a list, without a shell. Even with trusted values, that also handles spaces and quotes in file names.
Reported:
```archives.py
import os


def pack(folder):
    os.system("tar -cf backup.tar " + folder)
```
Fixed:
```archives.py
import subprocess


def pack(folder):
    subprocess.run(["tar", "-cf", "backup.tar", folder], check=True)
```

## sql-built-from-strings
A quote in the value ends the string and the rest runs as SQL: it can read, change or drop any table this account can.
Right: Pass values as parameters. Table and column names can't be parameters, so look those up in a fixed table of the ones you allow.
Reported:
```customers.py
def find(cursor, email):
    cursor.execute(f"SELECT id FROM customers WHERE email = '{email}'")
    return cursor.fetchone()
```
Fixed:
```customers.py
def find(cursor, email):
    cursor.execute("SELECT id FROM customers WHERE email = %s", (email,))
    return cursor.fetchone()
```

## secret-in-log
Logs are copied to more places and read by more people than the secret should be.
Right: Log which account or key was used, never its value. If the value isn't secret, its name says it is: rename it.
Reported:
```logins.py
import logging


def sign_in(user, password):
    logging.info("signing in %s with %s", user, password)
    return user
```
Fixed:
```logins.py
import logging


def sign_in(user, password):
    logging.info("signing in %s", user)
    return user, len(password)
```

## parameter-log-message
A line break in the text writes a second, forged entry, and `%` signs in it are read as formatting.
Right: Keep the message fixed and pass the text as an argument. Entries can then also be grouped by message.
Reported:
```events.py
import logging


def record(message):
    logging.info(message)
```
Fixed:
```events.py
import logging


def record(event):
    logging.info("received %r", event)
```

## wall-clock-duration
The clock jumps when it is corrected, so the difference can be negative or hours out.
Right: Use the monotonic clock for how long something took, and keep the wall clock for when it happened.
Reported:
```timing.py
import time


def measure(work):
    start = time.time()
    work()
    return time.time() - start
```
Fixed:
```timing.py
import time


def measure(work):
    start = time.monotonic()
    work()
    return time.monotonic() - start
```

## unawaited-call
The work may never run, and if it fails nobody hears about it.
Right: Await it. To let it run in the background, keep the task and await it before shutdown.
Reported:
```mail.py
async def send(message):
    return message


async def notify(message):
    send(message)
```
Fixed:
```mail.py
async def send(message):
    return message


async def notify(message):
    await send(message)
```

## unended-span
A span that never ends is never exported, so the slow or failing operation is the one missing from the trace.
Right: Start it as a context manager, or end it in a `finally`. If another object ends it, return the span or store it there.
Reported:
```orders.py
def place(tracer, order):
    span = tracer.start_span("place order")
    span.set_attribute("order", order.id)
    return order
```
Fixed:
```orders.py
def place(tracer, order):
    with tracer.start_as_current_span("place order") as span:
        span.set_attribute("order", order.id)
        return order
```

## dynamic-span-name
Each value makes a new name, so no two traces group together and the backend may charge for or drop them.
Right: Keep the name fixed for the operation and put the value in an attribute.
Reported:
```orders.py
def place(tracer, order):
    with tracer.start_as_current_span(f"place {order.id}"):
        return order
```
Fixed:
```orders.py
def place(tracer, order):
    with tracer.start_as_current_span("place order") as span:
        span.set_attribute("order", order.id)
        return order
```

## lost-request-context
When the user gives up, this request carries on, and it ignores the deadline the first one had.
Right: Pass the incoming request's context. If the work must outlive the request, use `context.WithoutCancel` and set a deadline.
Reported:
```proxy.go
package main

import (
	"context"
	"net/http"
)

func forward(incoming *http.Request, target string) (*http.Request, error) {
	return http.NewRequestWithContext(context.Background(), incoming.Method, target, incoming.Body)
}
```
Fixed:
```proxy.go
package main

import "net/http"

func forward(incoming *http.Request, target string) (*http.Request, error) {
	return http.NewRequestWithContext(incoming.Context(), incoming.Method, target, incoming.Body)
}
```

## discarded-span-context
Spans started later don't know their parent, so one request appears as several unrelated traces.
Right: Keep the returned context and pass it on. If nothing inside starts a span, passing it on is still right for when something does.
Reported:
```orders.go
package main

func place(ctx context.Context, id int) error {
	_, span := tracer.Start(ctx, "place order")
	defer span.End()
	return save(ctx, id)
}
```
Fixed:
```orders.go
package main

func place(ctx context.Context, id int) error {
	ctx, span := tracer.Start(ctx, "place order")
	defer span.End()
	return save(ctx, id)
}
```

## untraced-entry-point
Requests to these handlers are missing from every trace, and nothing in the traces says so.
Right: Register the framework's instrumentation once, where tracing is set up. If that happens outside this code, such as in a launcher, register it here instead, so the code shows it.
Reported:
```app.py
from fastapi import FastAPI
from opentelemetry import trace

tracer = trace.get_tracer(__name__)
app = FastAPI()


@app.get("/orders")
def list_orders():
    return []
```
Fixed:
```app.py
from fastapi import FastAPI
from opentelemetry import trace
from opentelemetry.instrumentation.fastapi import FastAPIInstrumentor

tracer = trace.get_tracer(__name__)
app = FastAPI()
FastAPIInstrumentor.instrument_app(app)


@app.get("/orders")
def list_orders():
    return []
```

## deep-nesting
To know when the innermost line runs, a reader has to hold every condition above it in mind.
Right: Turn the outer conditions into early returns, or move the inner loop into its own function. The behaviour stays the same.
Reported:
```parcels.py
def pack(orders):
    for order in orders:
        if order.paid:
            for item in order.items:
                if item.fragile:
                    if item.heavy:
                        print(item)
```
Fixed:
```parcels.py
def pack(orders):
    for order in orders:
        if order.paid:
            pack_items(order.items)


def pack_items(items):
    for item in items:
        if item.fragile and item.heavy:
            print(item)
```

## complex-function
Each decision doubles the paths through the function, and the tests cover only a few of them.
Right: A long run of similar branches is a table: look the answer up. Otherwise move the lines the finding names into a function of their own.

## wide-scope
The name is in scope where it means nothing, so a reader has to track it and later code can use it by mistake.
Right: Declare it where it is first used; `--fix` moves it when that is safe. If something above needs it, use it there.
Reported:
```scope.go
package main

func report(ready bool) {
	total := 3
	if ready {
		println(total)
	}
}
```
Fixed:
```scope.go
package main

func report(ready bool) {
	if ready {
		total := 3
		println(total)
	}
}
```

## long-file
Unrelated things end up side by side, so every change touches the same file and nothing in it is easy to find.
Right: Group what changes together and move one group out. For a table of data, move the data to its own file.

## oversized-file
zanity does not read files this large, so nothing in it has been checked.
Right: If it is generated or vendored, its owner can leave it out with `exclude` in `zanity.toml`. If people edit it, split it.
