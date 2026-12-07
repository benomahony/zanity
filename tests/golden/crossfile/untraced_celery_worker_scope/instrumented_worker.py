from celery import Celery
from celery.signals import worker_process_init
from opentelemetry.instrumentation.celery import CeleryInstrumentor

app = Celery("orders", broker="memory://")


@worker_process_init.connect(weak=False)
def configure_worker(**_):
    CeleryInstrumentor().instrument()


@app.task
def dispatch_order(order):
    return order
