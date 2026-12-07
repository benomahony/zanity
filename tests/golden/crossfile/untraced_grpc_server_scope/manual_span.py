import grpc
from telemetry import tracer

from concurrent.futures import ThreadPoolExecutor


def read(request, context):
    with tracer.start_as_current_span("OrderRead"):
        return request


pool = ThreadPoolExecutor(max_workers=1)
server = grpc.server(pool)
server.add_generic_rpc_handlers((
    grpc.method_handlers_generic_handler("orders.Orders", {
        "Read": grpc.unary_unary_rpc_method_handler(read),
    }),
))
server.start()
