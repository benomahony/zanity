import grpc
from opentelemetry.instrumentation.grpc import GrpcInstrumentorClient

from concurrent.futures import ThreadPoolExecutor


def read(request, context):
    return request


pool = ThreadPoolExecutor(max_workers=1)
GrpcInstrumentorClient().instrument()
server = grpc.server(pool)
server.start()
server.add_generic_rpc_handlers((
    grpc.method_handlers_generic_handler("orders.Orders", {
        "Read": grpc.unary_unary_rpc_method_handler(read),
    }),
))
