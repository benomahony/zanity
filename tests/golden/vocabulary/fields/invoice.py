class Invoice(Base):
    client: str
    client_name = ""
    def __init__(self, client):
        self.client_id: int = 1
        self.client_ref = client
        self.a, self.b = 1, 2
