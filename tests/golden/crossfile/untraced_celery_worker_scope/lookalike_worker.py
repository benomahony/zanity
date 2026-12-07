from unrelated import Celery

app = Celery("orders", broker="memory://")


@app.task
def dispatch_order(order):
    return order
