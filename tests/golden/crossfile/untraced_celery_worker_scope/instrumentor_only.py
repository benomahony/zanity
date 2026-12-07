from celery import Celery
from opentelemetry.instrumentation.celery import CeleryInstrumentor

app = Celery("orders", broker="memory://")


@app.task
def dispatch_order(order):
    return order
