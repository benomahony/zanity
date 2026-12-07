from celery import Celery
from opentelemetry.instrumentation.requests import RequestsInstrumentor

RequestsInstrumentor().instrument()

app = Celery("orders", broker="memory://")


@app.task
def dispatch_order(order):
    return order

@app.task()
def restore_order(order):
    return order
