from celery import Celery

app = Celery("orders", broker="memory://")
app = different_service


@app.task
def dispatch_order(order):
    return order
