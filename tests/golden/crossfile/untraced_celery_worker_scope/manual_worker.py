from celery import Celery
from telemetry import tracer

app = Celery("orders", broker="memory://")


@app.task
def dispatch_order(order):
    with tracer.start_as_current_span("dispatch_order"):
        return order
