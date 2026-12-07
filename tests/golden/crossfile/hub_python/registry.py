from billing import handle as billing
from shipping import handle as shipping
from tax import handle as tax

HANDLERS = (billing, shipping, tax)
