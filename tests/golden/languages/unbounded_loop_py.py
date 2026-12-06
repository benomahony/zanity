def retry_without_bound(step):
    while True:
        step()


def retry_with_bound(step, attempts):
    for attempt in range(attempts):
        if step(attempt):
            return True
    return False


def run_while_pending(queue):
    while queue:
        queue.pop()
