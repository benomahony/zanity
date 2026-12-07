from pydantic import BaseModel, Field


class Order(BaseModel):
    wrong: int = Field(default="3", validate_default=False)
    normalized: int = Field(default="3", validate_default=True)
    typed: int = Field(default=3, validate_default=False)
    untouched: str = Field(default="3", validate_default=False)
