import grpc

from concurrent.futures import ThreadPoolExecutor


def read(request, context):
    return request


pool = ThreadPoolExecutor(max_workers=1)
server = grpc.server(pool, interceptors=provided_interceptors)
server.add_generic_rpc_handlers((
    grpc.method_handlers_generic_handler("orders.Orders", {
        "Read": grpc.unary_unary_rpc_method_handler(read),
    }),
))
server.start()
