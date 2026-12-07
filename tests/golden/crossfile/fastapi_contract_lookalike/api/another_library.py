class FastAPI:
    def post(self, route, status_code):
        def keep(handler):
            return handler

        return keep
